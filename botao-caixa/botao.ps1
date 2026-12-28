# Roda NO COMPUTADOR DO CAIXA quando o operador clica no ícone "Arrumar TV".
# Pede pro Raspberry se consertar (arrumar-tv.sh) e explica o resultado.
param(
    [string]$Ip = '192.168.0.113',
    [string]$Usuario = 'host',
    [int]$EsperaReinicio = 240   # segundos esperando o Raspberry voltar
)

$Chave = Join-Path $env:LOCALAPPDATA 'ArrumarTV/chave'

function Escrever($texto, $cor = 'White') { Write-Host "  $texto" -ForegroundColor $cor }

function Titulo($texto, $cor) {
    Write-Host ''
    Write-Host "  $texto" -ForegroundColor $cor
    Write-Host ''
}

# o Raspberry está ligado e na rede? (porta 22 = SSH)
function Responde {
    $c = New-Object System.Net.Sockets.TcpClient
    try { return ($c.ConnectAsync($Ip, 22).Wait(3000) -and $c.Connected) }
    catch { return $false }
    finally { $c.Close() }
}

function MostrarTomada {
    Escrever '1. Veja se este computador está com internet.'
    Escrever '2. Ache a caixinha ligada na TV pelo cabo HDMI e tire ela da TOMADA.'
    Escrever '3. Conte até 10 e ligue de novo.'
    Escrever '4. Espere 2 minutos olhando a TV.'
    Write-Host ''
    Escrever 'Se não voltar, chame o Renan.'
}

function MostrarAvisos($avisos) {
    $textos = @{
        SEM_INTERNET     = 'O aparelho da TV está sem internet. Confira o Wi-Fi do restaurante.'
        FONTE_FRACA      = 'Avise o Renan: a fonte de energia do aparelho da TV está fraca.'
        TV_NAO_DETECTADA = 'O aparelho não enxerga a TV. Ela está ligada? O cabo HDMI está firme?'
        RESOLUCAO_FALHOU = 'Avise o Renan: não consegui ajustar a resolução da TV.'
    }
    $lista = @($avisos | Where-Object { $textos.ContainsKey($_) })
    if ($lista.Count -eq 0) { return }
    Write-Host ''
    foreach ($a in $lista) { Escrever "ATENÇÃO: $($textos[$a])" 'Yellow' }
}

function EsperarReinicio {
    # primeiro espera ele cair de verdade; se nunca cair, não reiniciou
    $limite = (Get-Date).AddSeconds(100)
    while (Responde) {
        if ((Get-Date) -gt $limite) { return $false }
        Write-Host -NoNewline '.'
        Start-Sleep -Seconds 2
    }
    $limite = (Get-Date).AddSeconds($EsperaReinicio)
    while ((Get-Date) -lt $limite) {
        if (Responde) { return $true }
        Write-Host -NoNewline '.'
        Start-Sleep -Seconds 3
    }
    return $false
}

function Arrumar {
    Titulo 'ARRUMANDO A TV...' 'Cyan'
    Escrever 'Leva até 1 minuto. Não feche esta janela.'

    $ligado = $false
    foreach ($i in 1..3) { if (Responde) { $ligado = $true; break }; Start-Sleep -Seconds 2 }
    if (-not $ligado) {
        Titulo 'O APARELHO DA TV NÃO RESPONDEU. Faça assim:' 'Red'
        MostrarTomada
        return
    }

    $linhas = @(& ssh -i $Chave -o IdentitiesOnly=yes -o BatchMode=yes -o ConnectTimeout=10 `
        -o ServerAliveInterval=5 -o ServerAliveCountMax=6 "$Usuario@$Ip" arrumar 2>$null)
    # as aspas garantem um texto: sem resposta vira '' e cai no "default" abaixo
    $resultado = "$($linhas | Where-Object { $_ -match '^RESULTADO=' } | Select-Object -Last 1)" -replace '^RESULTADO=', ''
    $avisos = @($linhas | Where-Object { $_ -match '^AVISO=' } | ForEach-Object { $_ -replace '^AVISO=', '' })

    switch ($resultado) {
        'ok' {
            Titulo 'PRONTO! Olhe a TV.' 'Green'
            Escrever 'Voltou ao normal? Pode fechar esta janela.'
            Escrever 'Continua com problema? Clique no ícone DE NOVO: o aparelho vai reiniciar.'
            Escrever 'Aparece "sem sinal"? Confira a entrada HDMI no controle da TV.'
        }
        'reiniciando' {
            Titulo 'REINICIANDO O APARELHO DA TV...' 'Yellow'
            Escrever 'Leva uns 2 minutos. A TV vai ficar preta, é normal.'
            Write-Host -NoNewline '  '
            $voltou = EsperarReinicio
            Write-Host ''
            if ($voltou) {
                Titulo 'O APARELHO VOLTOU.' 'Green'
                Escrever 'A TV deve aparecer em até 1 minuto.'
                Escrever 'Se não aparecer, chame o Renan.'
            } else {
                Titulo 'O APARELHO NÃO VOLTOU SOZINHO. Faça assim:' 'Red'
                MostrarTomada
            }
        }
        'ligando' {
            Titulo 'O APARELHO ACABOU DE LIGAR.' 'Yellow'
            Escrever 'Espere 2 minutos olhando a TV. Se não aparecer, clique no ícone de novo.'
        }
        'ocupado' {
            Titulo 'JÁ ESTOU ARRUMANDO.' 'Yellow'
            Escrever 'Outra janela já está cuidando disso. Espere ela terminar.'
        }
        default {
            Titulo 'NÃO CONSEGUI ARRUMAR DAQUI. Faça assim:' 'Red'
            MostrarTomada
            Write-Host ''
            Escrever 'Avise o Renan que o botão "Arrumar TV" precisa ser reinstalado.' 'Yellow'
        }
    }
    MostrarAvisos $avisos
}

try { $Host.UI.RawUI.WindowTitle = 'Arrumar TV' } catch { }
Arrumar
Write-Host ''
Read-Host '  Aperte ENTER para fechar' | Out-Null
