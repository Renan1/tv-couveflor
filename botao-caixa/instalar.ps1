# Instala o ícone "Arrumar TV" neste computador e o conserto no Raspberry.
# Rodar UMA vez, no computador do Caixa, com o usuário do Windows que o
# operador usa. Se o IP ou o usuário do Raspberry mudar, troque aqui e reinstale.
param(
    [string]$Ip = '192.168.0.113',
    [string]$Usuario = 'host'
)

$Pasta = Join-Path $env:LOCALAPPDATA 'ArrumarTV'
$Chave = Join-Path $Pasta 'chave'

function Parar($texto) {
    Write-Host ''
    Write-Host "NÃO INSTALOU: $texto" -ForegroundColor Red
    exit 1
}

function Base64($texto) { [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes($texto)) }

Write-Host "Instalando o botão Arrumar TV (Raspberry: $Usuario@$Ip)" -ForegroundColor Cyan

# 1. o que precisa existir
if (-not (Get-Command ssh -ErrorAction SilentlyContinue)) {
    Parar 'este Windows está sem o "Cliente OpenSSH". Instale em Configurações > Aplicativos > Recursos opcionais.'
}
foreach ($f in 'botao.ps1', 'arrumar-tv.sh', 'tv.ico') {
    if (-not (Test-Path (Join-Path $PSScriptRoot $f))) { Parar "faltou o arquivo $f. Extraia o ZIP inteiro antes de instalar." }
}
$c = New-Object System.Net.Sockets.TcpClient
try { $ligado = $c.ConnectAsync($Ip, 22).Wait(5000) -and $c.Connected } catch { $ligado = $false } finally { $c.Close() }
if (-not $ligado) { Parar "o Raspberry ($Ip) não respondeu. Ele está ligado? Este computador está na mesma rede que ele?" }

# 2. chave só deste computador (não é a senha do Raspberry)
New-Item -ItemType Directory -Force -Path $Pasta | Out-Null
if (-not (Test-Path $Chave)) {
    Start-Process ssh-keygen -Wait -NoNewWindow -ArgumentList "-q -t ed25519 -N `"`" -C arrumar-tv -f `"$Chave`""
}
if (-not (Test-Path "$Chave.pub")) { Parar 'não consegui criar a chave.' }

# 3. manda o conserto pro Raspberry e libera a chave
$script = Base64 ([IO.File]::ReadAllText((Join-Path $PSScriptRoot 'arrumar-tv.sh')).Replace("`r", ''))
$publica = Base64 ([IO.File]::ReadAllText("$Chave.pub").Trim())
$comando = "mkdir -p ~/tv && echo $script | base64 -d > ~/tv/arrumar-tv.sh && chmod 755 ~/tv/arrumar-tv.sh && ~/tv/arrumar-tv.sh instalar $publica"

Write-Host ''
Write-Host 'Digite a SENHA DO RASPBERRY (ela não aparece enquanto digita):' -ForegroundColor Yellow
& ssh -t -o StrictHostKeyChecking=accept-new -o PubkeyAuthentication=no "$Usuario@$Ip" $comando
if ($LASTEXITCODE -ne 0) {
    Write-Host ''
    Write-Host "Se apareceu 'HOST IDENTIFICATION HAS CHANGED' (cartão do Raspberry regravado), rode: ssh-keygen -R $Ip"
    Parar 'o Raspberry recusou. Leia a mensagem acima.'
}

# 4. confere se a chave funciona sozinha, sem senha (não mexe na TV)
$linhas = @(& ssh -i $Chave -o IdentitiesOnly=yes -o BatchMode=yes -o ConnectTimeout=10 "$Usuario@$Ip" teste 2>$null)
if ($linhas -notcontains 'RESULTADO=teste') { Parar 'a chave foi instalada, mas o Raspberry não aceitou entrar com ela.' }
$avisos = @($linhas | Where-Object { $_ -match '^AVISO=' })

# 5. ícone na área de trabalho
Copy-Item -Force (Join-Path $PSScriptRoot 'botao.ps1'), (Join-Path $PSScriptRoot 'tv.ico') $Pasta
$icone = Join-Path ([Environment]::GetFolderPath('Desktop')) 'Arrumar TV.lnk'
$atalho = (New-Object -ComObject WScript.Shell).CreateShortcut($icone)
$atalho.TargetPath = 'powershell.exe'
$atalho.Arguments = "-NoProfile -ExecutionPolicy Bypass -File `"$(Join-Path $Pasta 'botao.ps1')`" -Ip $Ip -Usuario $Usuario"
$atalho.IconLocation = (Join-Path $Pasta 'tv.ico')
$atalho.Description = 'Conserta a TV do restaurante'
$atalho.Save()
if (-not (Test-Path $icone)) { Parar 'está tudo pronto, menos o ícone: o Windows não deixou criar na área de trabalho.' }

Write-Host ''
Write-Host 'INSTALADO. O ícone "Arrumar TV" está na área de trabalho.' -ForegroundColor Green
if ($avisos.Count -gt 0) { Write-Host "O Raspberry avisou: $($avisos -join ', ')" -ForegroundColor Yellow }
Write-Host 'Agora clique nele uma vez, olhando a TV, pra testar.'
