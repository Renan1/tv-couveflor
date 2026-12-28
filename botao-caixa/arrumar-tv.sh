#!/usr/bin/env bash
# Roda NO RASPBERRY. É chamado pelo ícone "Arrumar TV" do computador do Caixa.
#
#   1º clique: reaplica a resolução, fecha o Chromium e espera ele reabrir.
#   2º clique em até 10 min: reinicia o Raspberry (o 1º não resolveu).
#
# Responde só em códigos (RESULTADO=... e AVISO=...). Quem traduz pro operador
# é o botao.ps1. Cada clique fica anotado em ~/tv/arrumar.log.
#
# A resolução e a saída HDMI são lidas do próprio autostart, então mudou lá,
# mudou aqui.

set -u
export LC_ALL=C

AUTOSTART="$HOME/.config/labwc/autostart"
PASTA="$HOME/tv"
LOG="$PASTA/arrumar.log"
REBOOT=/usr/sbin/reboot

JANELA_2O_CLIQUE=600   # segundos em que um novo clique vira reinício
TEMPO_DE_BOOT=120      # ligado há menos que isso = ainda abrindo, não mexe
ESPERA_CHROMIUM=20     # segundos esperando o autostart reabrir o Chromium

export XDG_RUNTIME_DIR="${XDG_RUNTIME_DIR:-/run/user/$(id -u)}"
ULTIMO="$XDG_RUNTIME_DIR/arrumar-tv.ultimo"   # fica na memória: some ao reiniciar

do_autostart() { grep -v '^[[:space:]]*#' "$AUTOSTART" 2>/dev/null | grep -oP -- "$1" | tail -1; }
MODO="$(do_autostart '--mode[ =]+\K[^\s;&|]+')"
SAIDA="$(do_autostart '--output[ =]+\K[^\s;&|]+')"
MODO_LIDO="${MODO:+sim}"
MODO="${MODO:-1920x1080@60Hz}"
SAIDA="${SAIDA:-HDMI-A-1}"

# segundos desde que ligou (o Pi não tem relógio próprio, então a hora pula)
ligado_ha() { cut -d. -f1 /proc/uptime; }

avisos=""
avisar() { avisos="$avisos $1"; echo "AVISO=$1"; }

terminar() {
  echo "RESULTADO=$1"
  mkdir -p "$PASTA"
  echo "$(date '+%Y-%m-%d %H:%M:%S') $1 ${2:-}${avisos:+ | avisos:$avisos}" >> "$LOG"
  if [ "$(wc -l < "$LOG")" -gt 1000 ]; then
    tail -500 "$LOG" > "$LOG.novo" && mv "$LOG.novo" "$LOG"
  fi
  exit 0
}

reiniciar() {
  sudo -n -l "$REBOOT" >/dev/null 2>&1 || terminar erro_reinicio "($1)"
  # espera 2 s pra resposta chegar no Caixa antes de a conexão cair
  setsid bash -c "sleep 2; sudo -n $REBOOT" >/dev/null 2>&1 </dev/null 9>&- &
  terminar reiniciando "($1)"
}

achar_tela() {
  local s
  for s in "$XDG_RUNTIME_DIR"/wayland-*; do
    if [ -S "$s" ]; then export WAYLAND_DISPLAY="${s##*/}"; return 0; fi
  done
  return 1
}

diagnostico() {
  ping -c1 -W2 8.8.8.8 >/dev/null 2>&1 || avisar SEM_INTERNET
  local t
  t="$(vcgencmd get_throttled 2>/dev/null | grep -oP '0x[0-9a-fA-F]+')"
  # bit 0 = tensão baixa agora; bit 16 = aconteceu desde que ligou
  [ -n "$t" ] && (( t & 0x10001 )) && avisar FONTE_FRACA
  return 0
}

arrumar_resolucao() {
  if ! wlr-randr 2>/dev/null | grep -q "^$SAIDA "; then avisar TV_NAO_DETECTADA; return; fi
  wlr-randr --output "$SAIDA" --mode "$MODO" >/dev/null 2>&1 || avisar RESOLUCAO_FALHOU
}

reabrir_chromium() {
  local i perfil="$HOME/.config/chromium"
  # pede pra fechar; se em 4 s não fechou, força
  pkill chromium 2>/dev/null
  for ((i = 0; i < 20; i++)); do pgrep chromium >/dev/null || break; sleep 0.2; done
  if pgrep chromium >/dev/null; then
    pkill -9 chromium 2>/dev/null
    # evita o balão "Restaurar páginas?" que aparece depois de fechar à força
    sed -i 's/"exit_type":"Crashed"/"exit_type":"Normal"/; s/"exited_cleanly":false/"exited_cleanly":true/' \
      "$perfil/Default/Preferences" 2>/dev/null
  fi
  rm -f "$perfil"/Singleton* 2>/dev/null

  # quem reabre é o "while true" do autostart
  for ((i = 0; i < ESPERA_CHROMIUM; i++)); do
    sleep 1
    if pgrep chromium >/dev/null; then
      sleep 5                       # não basta abrir, tem que continuar aberto
      pgrep chromium >/dev/null && return 0
    fi
  done
  return 1
}

arrumar() {
  exec 9>"/tmp/arrumar-tv-$(id -u).trava"
  flock -n 9 || { echo "RESULTADO=ocupado"; exit 0; }

  local agora ultimo
  agora="$(ligado_ha)"
  [ "$agora" -lt "$TEMPO_DE_BOOT" ] && terminar ligando

  diagnostico
  achar_tela || reiniciar "area de trabalho nao esta aberta"

  ultimo="$(cat "$ULTIMO" 2>/dev/null)"
  if [[ "$ultimo" =~ ^[0-9]+$ ]] && [ $((agora - ultimo)) -lt "$JANELA_2O_CLIQUE" ]; then
    reiniciar "segundo clique"
  fi

  arrumar_resolucao
  reabrir_chromium || reiniciar "chromium nao reabriu"
  ligado_ha > "$ULTIMO"
  terminar ok
}

instalar() {
  local chave corpo auth="$HOME/.ssh/authorized_keys" regra tmp
  if [ "$(id -u)" = 0 ]; then echo "ERRO: instale com o usuario da TV, nao com o root."; exit 1; fi
  if [ "$(findmnt -n -o FSTYPE /)" = overlay ]; then
    echo "ERRO: o Raspberry esta em modo somente leitura e a instalacao sumiria ao reiniciar."
    echo "Desative em: sudo raspi-config > Performance > Overlay File System. Reinicie e instale de novo."
    exit 1
  fi
  chave="$(base64 -d <<< "${1:-}" 2>/dev/null)"
  if ! [[ "$chave" =~ ^ssh-ed25519\ ([A-Za-z0-9+/=]+)\ [A-Za-z0-9._-]+$ ]]; then echo "ERRO: chave invalida."; exit 1; fi
  corpo="${BASH_REMATCH[1]}"

  # O Raspberry só precisa pedir a senha se o sudo dele estiver configurado assim.
  echo "- Permissao para reiniciar (se pedir senha, e a mesma do Raspberry)"
  regra="$(id -un) ALL=(root) NOPASSWD: $REBOOT"
  tmp="$(mktemp)"; echo "$regra" > "$tmp"
  if ! sudo sh -c "visudo -cqf '$tmp' && install -o root -g root -m 0440 '$tmp' /etc/sudoers.d/arrumar-tv"; then
    rm -f "$tmp"; echo "ERRO: nao consegui liberar o reinicio."; exit 1
  fi
  rm -f "$tmp"

  # "restrict,command=": esta chave SÓ consegue rodar este script. Ninguém no
  # computador do Caixa abre terminal nem copia arquivo do Raspberry com ela.
  echo "- Chave do computador do Caixa"
  mkdir -p "$HOME/.ssh" && chmod 700 "$HOME/.ssh"
  touch "$auth" && cp -p "$auth" "$auth.novo"
  grep -vF "$corpo" "$auth" > "$auth.novo"
  echo "restrict,command=\"$PASTA/arrumar-tv.sh\" $chave" >> "$auth.novo"
  chmod 600 "$auth.novo" && mv "$auth.novo" "$auth"

  echo "- Resolucao que o botao vai aplicar: $MODO em $SAIDA"
  [ -n "$MODO_LIDO" ] || echo "  ATENCAO: nao achei a resolucao no autostart, usei a padrao."
  if ! grep -v '^[[:space:]]*#' "$AUTOSTART" 2>/dev/null | grep -q 'while true'; then
    echo "  ATENCAO: o autostart nao reabre o Chromium sozinho (falta o 'while true')."
    echo "  O botao funciona, mas todo clique vai reiniciar o Raspberry."
  fi
  echo "INSTALADO"
}

# Pela chave do Caixa, o comando pedido chega em SSH_ORIGINAL_COMMAND e só
# "teste" é aceito; qualquer outra coisa cai no conserto normal.
if [ "${SSH_ORIGINAL_COMMAND:-}" = teste ]; then
  diagnostico
  achar_tela || avisar SEM_AREA_DE_TRABALHO
  sudo -n -l "$REBOOT" >/dev/null 2>&1 || avisar NAO_PODE_REINICIAR
  echo "RESULTADO=teste"
elif [ "${1:-}" = instalar ]; then
  instalar "${2:-}"
else
  arrumar
fi
