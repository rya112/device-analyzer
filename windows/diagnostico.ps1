<#
.SYNOPSIS
Coleta dados do computador Windows (somente leitura) e gera um relatório HTML.
.PARAMETER Saida
Pasta onde o relatório será criado.
.PARAMETER SemAtualizacoes
Pula a consulta ao Windows Update, que pode levar alguns minutos.
.PARAMETER NaoAbrir
Não abre o relatório no navegador.
.PARAMETER PedirAdmin
Pede permissão de administrador ao Windows; se for recusada, continua sem ela.
.PARAMETER Pausar
Espera Enter antes de fechar a janela.
#>
param(
    [string]$Saida = (Join-Path $PSScriptRoot 'relatorios'),
    [switch]$SemAtualizacoes,
    [switch]$NaoAbrir,
    [switch]$PedirAdmin,
    [switch]$Pausar
)
# Compatível com o Windows PowerShell 5.1. Este arquivo precisa ficar em UTF-8 com BOM por causa dos acentos.
$ErrorActionPreference = 'Stop'
trap { Write-Host "A análise falhou: $_" -ForegroundColor Red; if ($Pausar) { $null = Read-Host 'Pressione Enter para fechar' }; exit 1 }

# Executa um bloco; se falhar, devolve $null, que o relatório mostra como "não verificado".
function Tentar([scriptblock]$Bloco) {
    try { & $Bloco } catch { Write-Verbose "$_"; $null }
}
function Buscar-Arquivo([string]$Nome, [string]$Alternativa) {
    foreach ($c in @((Join-Path $PSScriptRoot $Nome), (Join-Path (Split-Path $PSScriptRoot) $Alternativa))) {
        if (Test-Path -LiteralPath $c) { return $c }
    }
    throw "Arquivo $Nome não encontrado. Extraia o pacote completo e tente de novo."
}
function Ler-Registro([string]$Chave, [string]$Nome) {
    Tentar { (Get-ItemProperty -LiteralPath $Chave -Name $Nome).$Nome }
}
function Converter-GB($Bytes) { if ($null -eq $Bytes) { $null } else { [math]::Round([double]$Bytes / 1GB, 1) } }

$modelo = [IO.File]::ReadAllText((Buscar-Arquivo 'modelo.html' 'comum/modelo.html'))
$versao = [IO.File]::ReadAllText((Buscar-Arquivo 'VERSION' 'VERSION')).Trim()
$admin = [bool](Tentar { ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator) })

if ($PedirAdmin -and -not $admin) {
    $opcoes = "-NoProfile -ExecutionPolicy Bypass -File `"$PSCommandPath`" -Pausar -Saida `"$($Saida.TrimEnd('\'))`""
    if ($SemAtualizacoes) { $opcoes += ' -SemAtualizacoes' }
    if ($NaoAbrir) { $opcoes += ' -NaoAbrir' }
    try {
        Start-Process -FilePath "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe" -ArgumentList $opcoes -Verb RunAs
        exit 0
    } catch { Write-Host 'Continuando sem administrador: alguns itens não serão verificados.' }
}

Write-Host 'Coletando dados do equipamento...'
$so = Tentar { Get-CimInstance Win32_OperatingSystem }
$pc = Tentar { Get-CimInstance Win32_ComputerSystem }
$bios = Tentar { Get-CimInstance Win32_BIOS }
$placa = Tentar { Get-CimInstance Win32_BaseBoard | Select-Object -First 1 }
$cpu = @(Tentar { Get-CimInstance Win32_Processor })
$video = @(Tentar { Get-CimInstance Win32_VideoController })
$modulos = @(Tentar { Get-CimInstance Win32_PhysicalMemory })
$build = if ($so) { [int]$so.BuildNumber } else { $null }
$cliente = $so -and $so.ProductType -eq 1

$volumes = @(Tentar { Get-CimInstance Win32_LogicalDisk -Filter 'DriveType=3' } | Where-Object { $_.Size -gt 0 } | ForEach-Object {
    [ordered]@{ nome = $_.DeviceID; tipo = $_.FileSystem; totalGB = Converter-GB $_.Size; livreGB = Converter-GB $_.FreeSpace; livrePct = [int][math]::Round(100 * $_.FreeSpace / $_.Size) }
})

$discos = @(Tentar { Get-PhysicalDisk } | Where-Object { $_ } | ForEach-Object {
    $d = $_
    $c = if ($admin) { Tentar { $d | Get-StorageReliabilityCounter } }
    [ordered]@{
        modelo = $d.FriendlyName; tipo = "$($d.MediaType)"; conexao = "$($d.BusType)"; tamanhoGB = Converter-GB $d.Size
        saudavel = switch ("$($d.HealthStatus)") { 'Healthy' { $true } 'Warning' { $false } 'Unhealthy' { $false } default { $null } }
        desgastePct = if ($c -and $null -ne $c.Wear) { [int]$c.Wear } else { $null }
        tempC = if ($c -and $c.Temperature -gt 0) { [int]$c.Temperature } else { $null }
    }
})

$bateria = [ordered]@{ presente = [bool](Tentar { Get-CimInstance Win32_Battery }); saudePct = $null; ciclos = $null }
if ($bateria.presente) {
    $tmp = Join-Path ([IO.Path]::GetTempPath()) ("bateria-{0}.xml" -f [guid]::NewGuid())
    Tentar {
        $null = & "$env:SystemRoot\System32\powercfg.exe" /batteryreport /xml /output $tmp
        $n = ([xml][IO.File]::ReadAllText($tmp)).SelectSingleNode("//*[local-name()='Battery'][*[local-name()='DesignCapacity']]")
        if ([double]$n.DesignCapacity -gt 0) {
            $bateria.saudePct = [int][math]::Min(100, [math]::Round(100 * [double]$n.FullChargeCapacity / [double]$n.DesignCapacity))
        }
        if ([int]$n.CycleCount -gt 0) { $bateria.ciclos = [int]$n.CycleCount }
    }
    Remove-Item -LiteralPath $tmp -ErrorAction SilentlyContinue
}

Write-Host 'Verificando segurança e eventos...'
# productState: 0x1000 = proteção ativa; 0x10 = definições desatualizadas.
$avs = Tentar { ,@(Get-CimInstance -Namespace root/SecurityCenter2 -ClassName AntiVirusProduct) }
$avAtivos = @($avs | Where-Object { $_ -and ($_.productState -band 0x1000) })
# Lista vazia não prova que falta antivírus (é o normal no Windows Server); nesse caso pergunta direto ao Defender.
$antivirus = if (@($avs | Where-Object { $_ }).Count) { $avAtivos.Count -gt 0 } elseif (Tentar { (Get-MpComputerStatus).RealTimeProtectionEnabled }) { $true } else { $null }
$avAtualizado = if ($avAtivos.Count) { @($avAtivos | Where-Object { -not ($_.productState -band 0x10) }).Count -gt 0 } else { $null }
$firewall = Tentar { @(Get-NetFirewallProfile -PolicyStore ActiveStore | Where-Object { "$($_.Enabled)" -ne 'True' }).Count -eq 0 }
# Propriedade do Explorer: dispensa administrador. 1 = protegido, 2 = sem proteção; os demais são estados intermediários.
$bitlocker = Tentar { (New-Object -ComObject Shell.Application).NameSpace($env:SystemDrive).Self.ExtendedProperty('System.Volume.BitLockerProtection') }
$criptografia = switch ($bitlocker) { 1 { $true } 2 { $false } default { $null } }
$sb = Ler-Registro 'HKLM:\SYSTEM\CurrentControlSet\Control\SecureBoot\State' 'UEFISecureBootEnabled'
$uac = Ler-Registro 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\System' 'EnableLUA'
$rdp = Ler-Registro 'HKLM:\SYSTEM\CurrentControlSet\Control\Terminal Server' 'fDenyTSConnections'

$inicio = (Get-Date).AddDays(-30)
# Get-WinEvent gera erro quando não há eventos; nesse caso a contagem correta é zero.
function Contar-Eventos([hashtable]$Filtro) {
    try { @(Get-WinEvent -FilterHashtable $Filtro).Count }
    catch { if ($_.FullyQualifiedErrorId -like 'NoMatchingEventsFound*') { 0 } else { $null } }
}
$desligamentos = Contar-Eventos @{ LogName = 'System'; ProviderName = 'Microsoft-Windows-Kernel-Power'; Id = 41; StartTime = $inicio }
$errosHw = Contar-Eventos @{ LogName = 'System'; ProviderName = 'Microsoft-Windows-WHEA-Logger'; Level = 1, 2; StartTime = $inicio }
$eventos = @(Tentar { Get-WinEvent -FilterHashtable @{ LogName = 'System'; Level = 1, 2; StartTime = $inicio } -MaxEvents 2000 } | Where-Object { $_ } |
    Group-Object ProviderName, Id | Sort-Object Count -Descending | Select-Object -First 15 | ForEach-Object {
        [ordered]@{ Origem = $_.Group[0].ProviderName; Código = $_.Group[0].Id; Ocorrências = $_.Count; Último = $_.Group[0].TimeCreated.ToString('dd/MM/yyyy HH:mm') }
    })

# 22 = desativado pelo usuário; 45 = desconectado no momento. Nenhum dos dois é defeito.
$comErro = @(Tentar { Get-CimInstance Win32_PnPEntity -Filter 'ConfigManagerErrorCode<>0' } | Where-Object { $_ -and $_.ConfigManagerErrorCode -notin 22, 45 } |
    ForEach-Object { "$(if ("$($_.PNPDeviceID)" -match '^(BTH|SWD\\(WPDBUSENUM|MMDEVAPI))') { 'Dispositivo Bluetooth ou removível' } elseif ($_.Name) { $_.Name } else { 'Dispositivo desconhecido' }) (código $($_.ConfigManagerErrorCode))" })

$inicializacao = @(Tentar { Get-CimInstance Win32_StartupCommand } | Where-Object { $_ } | ForEach-Object { [ordered]@{ Programa = $_.Name } })
$chaves = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*', 'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*', 'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*'
$programas = @($chaves | ForEach-Object { $k = $_; Tentar { Get-ItemProperty -Path $k -ErrorAction SilentlyContinue } } |
    Where-Object { $_.DisplayName -and $_.SystemComponent -ne 1 } | Sort-Object DisplayName, DisplayVersion -Unique |
    ForEach-Object { [ordered]@{ Programa = $_.DisplayName; Versão = $_.DisplayVersion; Fabricante = $_.Publisher } })

$pendentes = $null
if (-not $SemAtualizacoes) {
    Write-Host 'Consultando o Windows Update (pode levar alguns minutos)...'
    $pendentes = Tentar { [int](New-Object -ComObject Microsoft.Update.Session).CreateUpdateSearcher().Search("IsInstalled=0 and IsHidden=0 and Type='Software'").Updates.Count }
}
$reinicio = Tentar {
    (Test-Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\WindowsUpdate\Auto Update\RebootRequired') -or
    (Test-Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Component Based Servicing\RebootPending')
}
$dias = if ($so) { [int][math]::Floor(((Get-Date) - $so.LastBootUpTime).TotalDays) } else { $null }
$totalMem = if ($pc) { Converter-GB $pc.TotalPhysicalMemory } else { $null }

$fatos = [ordered]@{
    # Todas as versões de cliente anteriores ao Windows 11 (compilação 22000) já saíram do suporte regular.
    sistema = [ordered]@{ nome = if ($so) { $so.Caption.Trim() } else { 'Windows' }; semSuporte = if ($build) { $cliente -and $build -lt 22000 } else { $null }; pendentes = $pendentes; reinicioPendente = $reinicio; ligadoDias = $dias }
    memoria = [ordered]@{ totalGB = $totalMem; usoPct = if ($so) { [int][math]::Round(100 * (1 - $so.FreePhysicalMemory / $so.TotalVisibleMemorySize)) } else { $null } }
    volumes = $volumes; discos = $discos; bateria = $bateria
    dispositivosComErro = $comErro; desligamentos = $desligamentos; errosHardware = $errosHw; inicializacao = $inicializacao.Count
    seguranca = [ordered]@{
        antivirus = $antivirus; antivirusAtualizado = $avAtualizado; firewall = $firewall; criptografia = $criptografia
        secureBoot = if ($null -eq $sb) { $null } else { $sb -eq 1 }
        uac = if ($null -eq $uac) { $null } else { $uac -eq 1 }
        areaRemota = if ($null -eq $rdp) { $null } else { $rdp -eq 0 }
    }
}
# No PowerShell 5.1, um "if" sem "else" no fim da linha dentro de @{ } é erro de sintaxe.
$secoes = @(
    [ordered]@{ titulo = 'Equipamento'; dados = [ordered]@{
        Fabricante = $pc.Manufacturer; Modelo = $pc.Model; 'Placa-mãe' = "$($placa.Manufacturer) $($placa.Product)".Trim()
        BIOS = $bios.SMBIOSBIOSVersion; Processador = (@($cpu | Where-Object { $_ } | ForEach-Object { "$($_.Name)".Trim() }) -join '; ')
        'Memória (GB)' = $totalMem; 'Módulos de memória' = (@($modulos | Where-Object { $_ } | ForEach-Object { "$(Converter-GB $_.Capacity) GB a $($_.Speed) MT/s" }) -join '; ')
        Vídeo = (@($video | Where-Object { $_ } | ForEach-Object { "$($_.Name) (driver $($_.DriverVersion))" }) -join '; ') } }
    [ordered]@{ titulo = 'Sistema'; dados = [ordered]@{ Edição = $so.Caption; Versão = Ler-Registro 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion' 'DisplayVersion'; Compilação = $build; 'Dias ligado' = $dias
        Antivírus = (@($avs | Where-Object { $_ } | ForEach-Object { $_.displayName }) -join '; ') } }
    if ($bateria.presente) { [ordered]@{ titulo = 'Bateria'; dados = [ordered]@{ 'Capacidade atual (%)' = $bateria.saudePct; Ciclos = $bateria.ciclos } } }
    [ordered]@{ titulo = 'Discos físicos'; linhas = @($discos | ForEach-Object { [ordered]@{ Modelo = $_.modelo; Tipo = $_.tipo; Conexão = $_.conexao; 'Tamanho (GB)' = $_.tamanhoGB; 'Desgaste (%)' = $_.desgastePct; 'Temperatura (°C)' = $_.tempC } }) }
    [ordered]@{ titulo = 'Volumes'; linhas = @($volumes | ForEach-Object { [ordered]@{ Volume = $_.nome; Formato = $_.tipo; 'Total (GB)' = $_.totalGB; 'Livre (GB)' = $_.livreGB } }) }
    [ordered]@{ titulo = 'Erros do sistema em 30 dias (mais frequentes)'; linhas = $eventos }
    [ordered]@{ titulo = 'Iniciam com o Windows'; linhas = $inicializacao }
    [ordered]@{ titulo = 'Programas instalados'; longa = $true; linhas = $programas }
)
$agora = Get-Date
$dados = [ordered]@{ plataforma = 'windows'; versao = $versao; geradoEm = $agora.ToString('dd/MM/yyyy HH:mm'); aviso = if ($admin) { '' } else { 'Coleta sem administrador: alguns itens não puderam ser verificados.' }; fatos = $fatos; secoes = $secoes }

$json = (ConvertTo-Json -InputObject $dados -Depth 8 -Compress).Replace('<', '\u003c')
$null = New-Item -ItemType Directory -Force -Path $Saida
$destino = Join-Path (Resolve-Path -LiteralPath $Saida).ProviderPath ("diagnostico-windows-{0:yyyyMMdd-HHmmss}.html" -f $agora)
[IO.File]::WriteAllText($destino, $modelo.Replace('__DADOS__', $json), (New-Object Text.UTF8Encoding $false))
Write-Host "Relatório criado: $destino"
if (-not $NaoAbrir) {
    # O Explorer abre o navegador com o usuário comum, mesmo quando a coleta roda como administrador.
    if ($admin) { & "$env:SystemRoot\explorer.exe" $destino } else { Invoke-Item -LiteralPath $destino }
}
if ($Pausar) { $null = Read-Host 'Pressione Enter para fechar' }
