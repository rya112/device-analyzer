<#
.SYNOPSIS
Analisa um celular Android conectado por USB a um computador Windows.
.PARAMETER Id
Identificador do aparelho (adb devices), quando houver mais de um.
#>
param([string]$Saida = (Join-Path $PSScriptRoot 'relatorios'), [string]$Id, [switch]$NaoAbrir)
# Compatível com o Windows PowerShell 5.1. Este arquivo precisa ficar em UTF-8 com BOM por causa dos acentos.
# "Continue" evita que o PowerShell 5.1 trate avisos do adb como erro fatal.
$ErrorActionPreference = 'Continue'
function Parar([string]$Texto) { Write-Host $Texto -ForegroundColor Red; exit 1 }
function Buscar-Arquivo([string]$Nome, [string]$Alternativa) {
    foreach ($c in @((Join-Path $PSScriptRoot $Nome), (Join-Path (Split-Path $PSScriptRoot) $Alternativa))) {
        if (Test-Path -LiteralPath $c) { return $c }
    }
    Parar "Arquivo $Nome não encontrado. Extraia o pacote completo e tente de novo."
}
$modelo = [IO.File]::ReadAllText((Buscar-Arquivo 'modelo.html' 'comum/modelo.html'))
$versao = [IO.File]::ReadAllText((Buscar-Arquivo 'VERSION' 'VERSION')).Trim()

$adb = Join-Path $PSScriptRoot 'platform-tools/adb.exe'
if (-not (Test-Path -LiteralPath $adb)) {
    $cmd = Get-Command adb -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    if (-not $cmd) { Parar 'adb não encontrado. Instale com: winget install Google.PlatformTools (depois abra uma nova janela).' }
    $adb = $cmd.Source
}
if (-not $Id) {
    $lista = @(& $adb devices | Select-Object -Skip 1 | Where-Object { $_ -match '\S+\s+\S+' })
    if ($lista -match 'unauthorized') { Parar 'Desbloqueie o celular, aceite a autorização de depuração USB e tente de novo.' }
    $prontos = @($lista | Where-Object { $_ -match '\sdevice\s*$' } | ForEach-Object { ($_ -split '\s+')[0] })
    if ($prontos.Count -eq 0) { Parar 'Nenhum celular encontrado. Confira o cabo e a opção Depuração USB.' }
    if ($prontos.Count -gt 1) { Parar 'Há mais de um aparelho conectado. Escolha um com -Id (veja: adb devices).' }
    $Id = $prontos[0]
}

Write-Host 'Coletando dados do celular (pode levar alguns minutos)...'
try { [Console]::OutputEncoding = New-Object Text.UTF8Encoding $false } catch { Write-Verbose "$_" }
$remoto = '/data/local/tmp/diagnostico-coletor.sh'
$null = & $adb -s $Id push (Join-Path $PSScriptRoot 'coletor.sh') $remoto
$bruto = (& $adb -s $Id shell sh $remoto) -join "`n"
$null = & $adb -s $Id shell rm -f $remoto
if ($bruto -notmatch '(?m)^@@fim') { Parar 'A coleta foi interrompida. Mantenha o celular conectado e tente de novo.' }

$agora = Get-Date
$dados = [ordered]@{ plataforma = 'android'; versao = $versao; geradoEm = $agora.ToString('dd/MM/yyyy HH:mm'); bruto = $bruto }
$json = (ConvertTo-Json -InputObject $dados -Compress).Replace('<', '\u003c')
$null = New-Item -ItemType Directory -Force -Path $Saida
$destino = Join-Path (Resolve-Path -LiteralPath $Saida).ProviderPath ("diagnostico-android-{0:yyyyMMdd-HHmmss}.html" -f $agora)
[IO.File]::WriteAllText($destino, $modelo.Replace('__DADOS__', $json), (New-Object Text.UTF8Encoding $false))
Write-Host "Relatório criado: $destino"
if (-not $NaoAbrir) { Invoke-Item -LiteralPath $destino }
