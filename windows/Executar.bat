@echo off
rem Clique em Sim quando o Windows pedir permissao; com Nao, a analise continua com menos dados.
"%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -ExecutionPolicy Bypass -File "%~dp0diagnostico.ps1" -PedirAdmin -Pausar %*
