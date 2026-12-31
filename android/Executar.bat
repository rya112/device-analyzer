@echo off
rem Conecte o celular por USB com a Depuracao USB ativada.
"%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -ExecutionPolicy Bypass -File "%~dp0diagnostico.ps1" %*
if errorlevel 1 echo A analise falhou. Veja a mensagem acima.
pause
