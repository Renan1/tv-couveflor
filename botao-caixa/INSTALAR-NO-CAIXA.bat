@echo off
cd /d "%~dp0"
if not exist "instalar.ps1" (
  echo Voce abriu de dentro do ZIP.
  echo Clique com o botao direito no ZIP, escolha "Extrair tudo" e abra de novo.
  pause
  exit /b 1
)
powershell -NoProfile -ExecutionPolicy Bypass -File "instalar.ps1"
pause
