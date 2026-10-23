# ================================
#  LIMPEZA COMPLETA - By Kildery (v3.0)
# ================================
chcp 65001 | Out-Null
$PSDefaultParameterValues['Out-File:Encoding'] = 'utf8'
Clear-Host
$Host.UI.RawUI.WindowTitle = "Script de Limpeza, Verificação e Otimização Completa v3.0-Kildery"

# Verificar se está executando como administrador
if (-NOT ([Security.Principal.WindowsPrincipal] [Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole] "Administrator")) {
    Write-Host "Este script precisa ser executado como Administrador." -ForegroundColor Red
    Write-Host "Tentando elevar privilégios..." -ForegroundColor Yellow
    Start-Process powershell -Verb RunAs -ArgumentList "-File `"$PSCommandPath`""
    exit
}
$Host.UI.RawUI.BackgroundColor = "Black"; cls

# ========================================
# FUNÇÕES AUXILIARES
# ========================================

function Write-Log {
    param(
        [string]$Message,
        [string]$Type = "INFO"
    )
    $timestamp = Get-Date -Format "HH:mm:ss"
    $color = switch ($Type) {
        "OK"    { "Green" }
        "WARN"  { "Yellow" }
        "ERR"   { "Red" }
        "CMD"   { "Cyan" }
        default { "White" }
    }
    Write-Host "[$timestamp][$Type] $Message" -ForegroundColor $color
}

function Get-FolderSize {
    param([string]$Path)
    if (-not (Test-Path $Path)) { return 0 }
    if (Test-Path $Path -PathType Leaf) {
        return [math]::Round((Get-Item $Path -Force).Length / 1MB, 2)
    }
    $size = (Get-ChildItem $Path -Recurse -Force -ErrorAction SilentlyContinue |
        Measure-Object -Property Length -Sum -ErrorAction SilentlyContinue).Sum
    return [math]::Round($size / 1MB, 2)
}

function Stop-Browsers {
    $browsers = @("chrome","msedge","firefox","opera","brave","vivaldi")
    foreach ($browser in $browsers) {
        $procs = Get-Process -Name $browser -ErrorAction SilentlyContinue
        if ($procs) {
            $procs | Stop-Process -Force -ErrorAction SilentlyContinue
            Write-Log "Processo(s) '$browser' encerrado(s)" "OK"
        }
    }
}

function Remove-ItemSafe {
    param(
        [string]$Path,
        [switch]$Recurse
    )
    try {
        if (Test-Path $Path) {
            if ($Recurse) {
                Remove-Item $Path -Recurse -Force -ErrorAction Stop
            } else {
                Remove-Item $Path -Force -ErrorAction Stop
            }
            return $true
        }
    } catch {
        $script:errosRemocao++
    }
    return $false
}

# ---------------------------------------------------------------
# NOVO: Verifica se o Copilot já está completamente desativado
# Retorna $true se TODAS as condições de "desativado" estiverem
# presentes (políticas HKCU + HKLM ativas E pacotes ausentes).
# ---------------------------------------------------------------
function Test-CopilotJaDesativado {
    $politicaHKCU = $false
    $politicaHKLM = $false
    $pacotesRemovidos = $false

    try {
        $hklm = Get-ItemProperty -Path "HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsCopilot" -Name "TurnOffWindowsCopilot" -ErrorAction SilentlyContinue
        $politicaHKLM = ($hklm.TurnOffWindowsCopilot -eq 1)
    } catch { }

    try {
        $hkcu = Get-ItemProperty -Path "HKCU:\Software\Policies\Microsoft\Windows\WindowsCopilot" -Name "TurnOffWindowsCopilot" -ErrorAction SilentlyContinue
        $politicaHKCU = ($hkcu.TurnOffWindowsCopilot -eq 1)
    } catch { }

    $pacotesInstalados = @()
    $pacotesInstalados += Get-AppxPackage -AllUsers -Name "Microsoft.Windows.Ai.Copilot.Provider" -ErrorAction SilentlyContinue
    $pacotesInstalados += Get-AppxPackage -AllUsers -Name "Microsoft.Windows.Copilot" -ErrorAction SilentlyContinue
    $pacotesInstalados += Get-AppxPackage -AllUsers -Name "Microsoft.Copilot" -ErrorAction SilentlyContinue
    $pacotesRemovidos = ($pacotesInstalados.Count -eq 0)

    return ($politicaHKCU -and $politicaHKLM -and $pacotesRemovidos)
}

# ---------------------------------------------------------------
# NOVO: Verifica se a hibernação está ativa
# ---------------------------------------------------------------
function Test-HibernacaoAtiva {
    $hib = (Get-ItemProperty -Path "HKLM:\SYSTEM\CurrentControlSet\Control\Power" -Name "HibernateEnabled" -ErrorAction SilentlyContinue).HibernateEnabled
    return ($hib -eq 1)
}

# ========================================
# VERIFICAÇÃO DE PRIVILÉGIOS
# ========================================

$isAdmin = ([Security.Principal.WindowsPrincipal] [Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole(
    [Security.Principal.WindowsBuiltInRole]::Administrator
)

if (-not $isAdmin) {
    Write-Log "Este script precisa ser executado como Administrador!" "ERR"
    Write-Log "Clique com botão direito > Executar como Administrador" "WARN"
    pause
    exit 1
}

# ========================================
# CABEÇALHO
# ========================================

Write-Host ""
Write-Host "##############################################" -ForegroundColor Green
Write-Host "############    Limpeza Completa   ###########" -ForegroundColor Green
Write-Host "############   By Kildery (v3.0)   ###########" -ForegroundColor Green
Write-Host "##############################################" -ForegroundColor Green
Write-Host ""

$totalLiberado = 0
$script:errosRemocao = 0

# ========================================
# CRIAR PONTO DE RESTAURAÇÃO
# ========================================

Write-Log "Criando ponto de restauração do sistema..." "CMD"
try {
    Checkpoint-Computer -Description "Antes da Limpeza Completa v3.0" -RestorePointType MODIFY_SETTINGS -ErrorAction Stop
    Write-Log "Ponto de restauração criado com sucesso" "OK"
} catch {
    Write-Log "Não foi possível criar ponto de restauração: $($_.Exception.Message)" "WARN"
}

# ========================================
# FINALIZANDO PROCESSOS
# ========================================

Write-Host ""
Write-Log "═══════ FINALIZANDO PROCESSOS ═══════" "INFO"

$processos = @(
    "chrome","msedge","msedgewebview2","firefox","opera","brave","vivaldi",
    "steam","steamwebhelper","ms-teams"
)

foreach ($proc in $processos) {
    $running = Get-Process -Name $proc -ErrorAction SilentlyContinue
    if ($running) {
        $count = ($running | Measure-Object).Count
        $running | ForEach-Object { Stop-Process -Id $_.Id -Force -ErrorAction SilentlyContinue }
        Write-Log "$count processo(s) '$proc' encerrado(s)" "OK"
    }
}

# ========================================
# PARANDO SERVIÇOS
# ========================================

Write-Host ""
Write-Log "═══════ PARANDO SERVIÇOS ═══════" "INFO"

$servicos = @("wslservice","Steam Client Service","wuauserv")

foreach ($servico in $servicos) {
    $svc = Get-Service -Name $servico -ErrorAction SilentlyContinue
    if ($svc) {
        if ($svc.Status -ne "Stopped") {
            Stop-Service -Name $svc.Name -Force -ErrorAction SilentlyContinue
            Write-Log "Serviço '$($svc.Name)' parado" "OK"
        } else {
            Write-Log "Serviço '$($svc.Name)' já estava parado" "INFO"
        }
    } else {
        Write-Log "Serviço '$servico' não encontrado (ignorado)" "WARN"
    }
}

# ========================================
# REINICIANDO EXPLORER
# ========================================

Write-Host ""
Write-Log "═══════ REINICIANDO EXPLORER ═══════" "INFO"

$explorer = Get-Process explorer -ErrorAction SilentlyContinue
if ($explorer) {
    Write-Log "Encerrando explorer.exe" "CMD"
    Stop-Process -Name explorer -Force
    Start-Sleep 2
    Start-Process explorer.exe
    Write-Log "Explorer reiniciado com sucesso" "OK"
}

# ========================================
# WINDOWS UPDATE
# ========================================

Write-Host ""
Write-Log "═══════ WINDOWS UPDATE ═══════" "INFO"

Restart-Service -Name wuauserv -Force -ErrorAction SilentlyContinue

if (Get-Command UsoClient -ErrorAction SilentlyContinue) {
    Write-Log "Iniciando verificação de atualizações..." "CMD"
    Start-Process UsoClient "StartScan" -Wait -ErrorAction SilentlyContinue
    Write-Log "Scan concluído" "OK"
    Start-Sleep 3
    Start-Process UsoClient "StartDownload" -Wait -ErrorAction SilentlyContinue
    Write-Log "Download iniciado" "OK"
    Start-Sleep 3
    Start-Process UsoClient "StartInstall" -Wait -ErrorAction SilentlyContinue
    Write-Log "Instalação iniciada" "OK"
} else {
    Write-Log "UsoClient não encontrado. Usando wuauclt..." "WARN"
    Start-Process "wuauclt.exe" "/detectnow" -ErrorAction SilentlyContinue
    Start-Process "wuauclt.exe" "/updatenow" -ErrorAction SilentlyContinue
}

Start-Sleep 3

# ========================================
# LIMPEZA DE TEMPORÁRIOS E CACHES/NAVEGADORES
# ========================================

Write-Host ""
Write-Log "═══════ LIMPANDO TEMPORÁRIOS, CACHES E HISTÓRICO ═══════" "INFO"

$usuarios = Get-ChildItem "$env:SystemDrive\Users" -Directory -ErrorAction SilentlyContinue

foreach ($user in $usuarios) {
    $base = $user.FullName
    Write-Log "Limpando perfil: $($user.Name)" "CMD"

    # --- Temporários do usuário (PRESERVANDO proxies do PowerShell) ---
    $tempPath = "$base\AppData\Local\Temp"
    if (Test-Path $tempPath) {
        $sizeBefore = Get-FolderSize $tempPath
        Get-ChildItem "$tempPath\*" -Force -ErrorAction SilentlyContinue |
            Where-Object { $_.Name -notlike 'remoteIpMoProxy_*' -and $_.Name -notlike 'PSGetModuleInfo*' } |
            Remove-Item -Recurse -Force -ErrorAction SilentlyContinue
        $sizeAfter = Get-FolderSize $tempPath
        $freed = [math]::Max(0, $sizeBefore - $sizeAfter)
        $totalLiberado += $freed
        Write-Log "  Temp: $freed MB liberados" "OK"
    }

    # --- Cookies e Recentes ---
    Remove-Item "$base\AppData\Roaming\Microsoft\Windows\Cookies\*" -Recurse -Force -ErrorAction SilentlyContinue
    Remove-Item "$base\AppData\Roaming\Microsoft\Windows\Recent\*" -Recurse -Force -ErrorAction SilentlyContinue
    Remove-Item "$base\AppData\Local\Microsoft\Windows\Temporary Internet Files\*" -Recurse -Force -ErrorAction SilentlyContinue

    # --- Chrome ---
    $chromePaths = @(
        "$base\AppData\Local\Google\Chrome\User Data\Default\Cache",
        "$base\AppData\Local\Google\Chrome\User Data\Default\Code Cache",
        "$base\AppData\Local\Google\Chrome\User Data\Default\History",
        "$base\AppData\Local\Google\Chrome\User Data\Default\Visited Links",
        "$base\AppData\Local\Google\Chrome\User Data\Default\Web Data"
    )
    foreach ($path in $chromePaths) {
        if (Test-Path $path) {
            $sizeBefore = Get-FolderSize $path
            Remove-Item $path -Recurse -Force -ErrorAction SilentlyContinue
            $sizeAfter = Get-FolderSize $path
            $freed = [math]::Max(0, $sizeBefore - $sizeAfter)
            $totalLiberado += $freed
        }
    }
    if (Test-Path "$base\AppData\Local\Google\Chrome\User Data\Default") {
        Write-Log "  Chrome: cache e histórico limpos" "OK"
    }

    # --- Edge ---
    $edgePaths = @(
        "$base\AppData\Local\Microsoft\Edge\User Data\Default\Cache",
        "$base\AppData\Local\Microsoft\Edge\User Data\Default\Code Cache",
        "$base\AppData\Local\Microsoft\Edge\User Data\Default\History",
        "$base\AppData\Local\Microsoft\Edge\User Data\Default\Visited Links",
        "$base\AppData\Local\Microsoft\Edge\User Data\Default\Web Data"
    )
    foreach ($path in $edgePaths) {
        if (Test-Path $path) {
            $sizeBefore = Get-FolderSize $path
            Remove-Item $path -Recurse -Force -ErrorAction SilentlyContinue
            $sizeAfter = Get-FolderSize $path
            $freed = [math]::Max(0, $sizeBefore - $sizeAfter)
            $totalLiberado += $freed
        }
    }
    if (Test-Path "$base\AppData\Local\Microsoft\Edge\User Data\Default") {
        Write-Log "  Edge: cache e histórico limpos" "OK"
    }

    # --- Firefox ---
    $firefoxProfiles = Get-ChildItem "$base\AppData\Roaming\Mozilla\Firefox\Profiles" -Directory -ErrorAction SilentlyContinue
    foreach ($profile in $firefoxProfiles) {
        $profilePath = $profile.FullName
        $cachePaths = @(
            "$profilePath\cache2",
            "$profilePath\thumbnails",
            "$profilePath\places.sqlite",
            "$profilePath\favicons.sqlite",
            "$profilePath\cookies.sqlite"
        )
        foreach ($path in $cachePaths) {
            if (Test-Path $path) {
                $sizeBefore = Get-FolderSize $path
                Remove-Item $path -Recurse -Force -ErrorAction SilentlyContinue
                $sizeAfter = Get-FolderSize $path
                $freed = [math]::Max(0, $sizeBefore - $sizeAfter)
                $totalLiberado += $freed
            }
        }
        Write-Log "  Firefox: cache e histórico limpos" "OK"
    }

    # --- Opera ---
    $operaPaths = @(
        "$base\AppData\Local\Opera Software\Opera Stable\Cache",
        "$base\AppData\Local\Opera Software\Opera Stable\History",
        "$base\AppData\Local\Opera Software\Opera Stable\Visited Links",
        "$base\AppData\Local\Opera Software\Opera Stable\Web Data"
    )
    foreach ($path in $operaPaths) {
        if (Test-Path $path) {
            $sizeBefore = Get-FolderSize $path
            Remove-Item $path -Recurse -Force -ErrorAction SilentlyContinue
            $sizeAfter = Get-FolderSize $path
            $freed = [math]::Max(0, $sizeBefore - $sizeAfter)
            $totalLiberado += $freed
        }
    }
    if (Test-Path "$base\AppData\Local\Opera Software\Opera Stable") {
        Write-Log "  Opera: cache e histórico limpos" "OK"
    }

    # --- Brave ---
    $bravePaths = @(
        "$base\AppData\Local\BraveSoftware\Brave-Browser\User Data\Default\Cache",
        "$base\AppData\Local\BraveSoftware\Brave-Browser\User Data\Default\Code Cache",
        "$base\AppData\Local\BraveSoftware\Brave-Browser\User Data\Default\History",
        "$base\AppData\Local\BraveSoftware\Brave-Browser\User Data\Default\Visited Links",
        "$base\AppData\Local\BraveSoftware\Brave-Browser\User Data\Default\Web Data"
    )
    foreach ($path in $bravePaths) {
        if (Test-Path $path) {
            $sizeBefore = Get-FolderSize $path
            Remove-Item $path -Recurse -Force -ErrorAction SilentlyContinue
            $sizeAfter = Get-FolderSize $path
            $freed = [math]::Max(0, $sizeBefore - $sizeAfter)
            $totalLiberado += $freed
        }
    }
    if (Test-Path "$base\AppData\Local\BraveSoftware\Brave-Browser\User Data\Default") {
        Write-Log "  Brave: cache e histórico limpos" "OK"
    }

    # --- Vivaldi ---
    $vivaldiPaths = @(
        "$base\AppData\Local\Vivaldi\User Data\Default\Cache",
        "$base\AppData\Local\Vivaldi\User Data\Default\Code Cache",
        "$base\AppData\Local\Vivaldi\User Data\Default\History",
        "$base\AppData\Local\Vivaldi\User Data\Default\Visited Links",
        "$base\AppData\Local\Vivaldi\User Data\Default\Web Data"
    )
    foreach ($path in $vivaldiPaths) {
        if (Test-Path $path) {
            $sizeBefore = Get-FolderSize $path
            Remove-Item $path -Recurse -Force -ErrorAction SilentlyContinue
            $sizeAfter = Get-FolderSize $path
            $freed = [math]::Max(0, $sizeBefore - $sizeAfter)
            $totalLiberado += $freed
        }
    }
    if (Test-Path "$base\AppData\Local\Vivaldi\User Data\Default") {
        Write-Log "  Vivaldi: cache e histórico limpos" "OK"
    }

    # --- WhatsApp ---
    $whatsappPath = "$base\AppData\Local\Packages\5319275A.WhatsAppDesktop_cv1g1gvanyjgm\LocalCache"
    if (Test-Path $whatsappPath) {
        $sizeBefore = Get-FolderSize $whatsappPath
        Get-ChildItem -Path $whatsappPath -Recurse | Remove-Item -Force -Recurse -ErrorAction SilentlyContinue
        $sizeAfter = Get-FolderSize $whatsappPath
        $freed = [math]::Max(0, $sizeBefore - $sizeAfter)
        $totalLiberado += $freed
    }
}

# ========================================
# REMOÇÃO DE SENHAS — COM CONFIRMAÇÃO
# ========================================

Write-Host ""
Write-Host "════════════════════════════════════════════════════════" -ForegroundColor Yellow
Write-Host "  ATENÇÃO: A próxima etapa remove TODAS as senhas"      -ForegroundColor Yellow
Write-Host "  salvas nos navegadores (Chrome, Edge, Firefox, Opera," -ForegroundColor Yellow
Write-Host "  Brave, Vivaldi). Esta ação NÃO pode ser desfeita!"    -ForegroundColor Yellow
Write-Host "════════════════════════════════════════════════════════" -ForegroundColor Yellow
Write-Host ""

$resposta = Read-Host "Deseja remover as senhas salvas dos navegadores? (S/N)"

if ($resposta -eq "S" -or $resposta -eq "s") {
    Write-Log "═══════ REMOVENDO SENHAS SALVAS ═══════" "WARN"
    Stop-Browsers

    $backupDir = "$env:SystemDrive\Backup_LoginData_$(Get-Date -Format 'yyyyMMdd_HHmmss')"
    New-Item -ItemType Directory -Path $backupDir -Force | Out-Null
    Write-Log "Backup será salvo em: $backupDir" "INFO"

    foreach ($user in $usuarios) {
        $base = $user.FullName
        $loginPaths = @{
            "Chrome"  = "$base\AppData\Local\Google\Chrome\User Data\Default\Login Data"
            "Edge"    = "$base\AppData\Local\Microsoft\Edge\User Data\Default\Login Data"
            "Opera"   = "$base\AppData\Local\Opera Software\Opera Stable\Login Data"
            "Vivaldi" = "$base\AppData\Local\Vivaldi\User Data\Default\Login Data"
            "Brave"   = "$base\AppData\Local\BraveSoftware\Brave-Browser\User Data\Default\Login Data"
        }
        foreach ($browser in $loginPaths.Keys) {
            $path = $loginPaths[$browser]
            if (Test-Path $path) {
                $backupFile = "$backupDir\$($user.Name)_$($browser)_LoginData"
                Copy-Item $path $backupFile -Force -ErrorAction SilentlyContinue
                Remove-Item $path -Force -ErrorAction SilentlyContinue
                Write-Log "  $browser ($($user.Name)): senhas removidas (backup criado)" "OK"
            }
        }

        $firefoxProfiles = Get-ChildItem "$base\AppData\Roaming\Mozilla\Firefox\Profiles" -Directory -ErrorAction SilentlyContinue
        foreach ($profile in $firefoxProfiles) {
            $loginsFile = "$($profile.FullName)\logins.json"
            $keyDb = "$($profile.FullName)\key4.db"
            if (Test-Path $loginsFile) {
                Copy-Item $loginsFile "$backupDir\$($user.Name)_Firefox_logins.json" -Force -ErrorAction SilentlyContinue
                Remove-Item $loginsFile -Force -ErrorAction SilentlyContinue
            }
            if (Test-Path $keyDb) {
                Copy-Item $keyDb "$backupDir\$($user.Name)_Firefox_key4.db" -Force -ErrorAction SilentlyContinue
                Remove-Item $keyDb -Force -ErrorAction SilentlyContinue
            }
            Write-Log "  Firefox ($($user.Name)): senhas removidas (backup criado)" "OK"
        }
    }
    Write-Log "Senhas removidas. Backup em: $backupDir" "WARN"
} else {
    Write-Log "Remoção de senhas IGNORADA pelo usuário" "INFO"
}

# ========================================
# LIMPEZA DO SISTEMA (TEMP + SoftwareDistribution + Logs)
# ========================================

Write-Host ""
Write-Log "═══════ LIMPEZA DO SISTEMA ═══════" "INFO"

Stop-Service -Name wuauserv -Force -ErrorAction SilentlyContinue

$systemPaths = @(
    "C:\Windows\Temp",
    "C:\ProgramData\Temp",
    "$env:WINDIR\SoftwareDistribution\Download",
    "$env:WINDIR\ccmcache"
)

foreach ($sysPath in $systemPaths) {
    if (Test-Path $sysPath) {
        $sizeBefore = Get-FolderSize $sysPath
        Remove-Item "$sysPath\*" -Recurse -Force -ErrorAction SilentlyContinue
        $sizeAfter = Get-FolderSize $sysPath
        $freed = [math]::Max(0, $sizeBefore - $sizeAfter)
        $totalLiberado += $freed
        Write-Log "  $(Split-Path $sysPath -Leaf): $freed MB liberados" "OK"
    }
}

Write-Log "Limpando Prefetch..." "CMD"
$sizeBefore = Get-FolderSize "C:\Windows\Prefetch"
Remove-Item "C:\Windows\Prefetch\*" -Recurse -Force -ErrorAction SilentlyContinue
$sizeAfter = Get-FolderSize "C:\Windows\Prefetch"
$freed = [math]::Max(0, $sizeBefore - $sizeAfter)
$totalLiberado += $freed
Write-Log "  Prefetch: $freed MB liberados" "OK"

Write-Log "Limpando logs de eventos..." "CMD"
wevtutil el | ForEach-Object { wevtutil cl "$_" 2>$null }
Write-Log "  Logs de eventos limpos" "OK"

# ========================================
# NOVO: CRASH DUMPS, WER, SPOOLER, THUMBNAILS E LIXEIRA
# ========================================

Write-Host ""
Write-Log "═══════ CRASH DUMPS, WER, SPOOLER, THUMBNAILS E LIXEIRA ═══════" "INFO"

# Crash dumps
if (Test-Path "C:\Windows\Minidump") {
    $sizeBefore = Get-FolderSize "C:\Windows\Minidump"
    Remove-Item "C:\Windows\Minidump\*" -Recurse -Force -ErrorAction SilentlyContinue
    $sizeAfter = Get-FolderSize "C:\Windows\Minidump"
    $freed = [math]::Max(0, $sizeBefore - $sizeAfter)
    $totalLiberado += $freed
    Write-Log "  Minidump: $freed MB liberados" "OK"
}
if (Test-Path "C:\Windows\memory.dmp") {
    $sizeBefore = Get-FolderSize "C:\Windows\memory.dmp"
    Remove-Item "C:\Windows\memory.dmp" -Force -ErrorAction SilentlyContinue
    $totalLiberado += $sizeBefore
    Write-Log "  memory.dmp: $sizeBefore MB liberados" "OK"
}

# Windows Error Reporting
if (Test-Path "C:\ProgramData\Microsoft\Windows\WER") {
    $sizeBefore = Get-FolderSize "C:\ProgramData\Microsoft\Windows\WER"
    Remove-Item "C:\ProgramData\Microsoft\Windows\WER\*" -Recurse -Force -ErrorAction SilentlyContinue
    $sizeAfter = Get-FolderSize "C:\ProgramData\Microsoft\Windows\WER"
    $freed = [math]::Max(0, $sizeBefore - $sizeAfter)
    $totalLiberado += $freed
    Write-Log "  WER: $freed MB liberados" "OK"
}

# Fila de impressão
Stop-Service Spooler -Force -ErrorAction SilentlyContinue
if (Test-Path "C:\Windows\System32\spool\PRINTERS") {
    Remove-Item "C:\Windows\System32\spool\PRINTERS\*" -Recurse -Force -ErrorAction SilentlyContinue
    Write-Log "  Fila de impressão limpa" "OK"
}
Start-Service Spooler -ErrorAction SilentlyContinue

# Thumbnail cache
$thumbCache = "$env:LOCALAPPDATA\Microsoft\Windows\Explorer\thumbcache_*.db"
if (Test-Path $thumbCache) {
    Remove-Item $thumbCache -Force -ErrorAction SilentlyContinue
    Write-Log "  Thumbnail cache limpo" "OK"
}

# Lixeira
Write-Log "Esvaziando Lixeira..." "CMD"
try {
    Clear-RecycleBin -Force -ErrorAction Stop
    Write-Log "  Lixeira esvaziada" "OK"
} catch {
    Write-Log "  Lixeira já estava vazia ou inacessível" "INFO"
}

# ========================================
# NOVO: CACHE DE OTIMIZAÇÃO DE ENTREGA
# ========================================

Write-Host ""
Write-Log "═══════ CACHE DE OTIMIZAÇÃO DE ENTREGA ═══════" "INFO"

try {
    Get-DeliveryOptimizationStatus -ErrorAction SilentlyContinue | Out-Null
    Get-DeliveryOptimizationStatus -ErrorAction SilentlyContinue | Clear-DeliveryOptimizationCache -ErrorAction SilentlyContinue
    Write-Log "Cache de Delivery Optimization limpo (cmdlet)" "OK"
} catch {
    Write-Log "Cmdlet indisponível, usando fallback via serviço..." "WARN"
    Stop-Service DoSvc -Force -ErrorAction SilentlyContinue
    $doCache = "C:\Windows\ServiceProfiles\NetworkService\AppData\Local\Microsoft\Windows\DeliveryOptimization\Cache"
    if (Test-Path $doCache) {
        $sizeBefore = Get-FolderSize $doCache
        Remove-Item "$doCache\*" -Recurse -Force -ErrorAction SilentlyContinue
        $sizeAfter = Get-FolderSize $doCache
        $freed = [math]::Max(0, $sizeBefore - $sizeAfter)
        $totalLiberado += $freed
        Write-Log "  Delivery Optimization (fallback): $freed MB liberados" "OK"
    }
    Start-Service DoSvc -ErrorAction SilentlyContinue
}

# ========================================
# NOVO: WINDOWS.OLD
# ========================================

Write-Host ""
Write-Log "═══════ WINDOWS.OLD ═══════" "INFO"

if (Test-Path "C:\Windows.old") {
    $sizeOld = Get-FolderSize "C:\Windows.old"
    Write-Host ""
    Write-Host "  Windows.old detectado: ~$sizeOld MB" -ForegroundColor Yellow
    Write-Host "  Remover impede downgrade de versão do Windows." -ForegroundColor Yellow
    $removerOld = Read-Host "Remover Windows.old? (S/N)"
    if ($removerOld -in @("S","s")) {
        Write-Log "Removendo Windows.old (pode demorar)..." "CMD"
        takeown /f "C:\Windows.old" /r /d y 2>$null | Out-Null
        icacls "C:\Windows.old" /grant Administrators:F /t /q 2>$null | Out-Null
        Remove-Item "C:\Windows.old" -Recurse -Force -ErrorAction SilentlyContinue
        $sizeAfter = Get-FolderSize "C:\Windows.old"
        $freed = [math]::Max(0, $sizeOld - $sizeAfter)
        $totalLiberado += $freed
        Write-Log "  Windows.old: $freed MB liberados" "OK"
    } else {
        Write-Log "  Remoção de Windows.old IGNORADA" "INFO"
    }
} else {
    Write-Log "  Windows.old não encontrado" "INFO"
}

# ========================================
# NOVO: PONTOS DE RESTAURAÇÃO ANTIGOS (>30 DIAS)
# ========================================

Write-Host ""
Write-Log "═══════ PONTOS DE RESTAURAÇÃO ANTIGOS ═══════" "INFO"

try {
    $pontosAntigos = Get-CimInstance -ClassName SystemRestore -ErrorAction SilentlyContinue |
        Where-Object { $_.CreationTime -lt (Get-Date).AddDays(-30) }
    if ($pontosAntigos) {
        $removerPontos = Read-Host "Remover pontos de restauração com mais de 30 dias? (S/N)"
        if ($removerPontos -in @("S","s")) {
            $pontosAntigos | ForEach-Object {
                Remove-ComputerRestorePoint -RestorePoint $_.SequenceNumber -ErrorAction SilentlyContinue
            }
            Write-Log "  $($pontosAntigos.Count) ponto(s) antigo(s) removido(s)" "OK"
        } else {
            Write-Log "  Remoção de pontos antigos IGNORADA" "INFO"
        }
    } else {
        Write-Log "  Nenhum ponto de restauração com mais de 30 dias" "INFO"
    }
} catch {
    Write-Log "  Não foi possível enumerar pontos de restauração" "WARN"
}

# ========================================
# NOVO: CACHES DE DESENVOLVEDOR (WSL, Docker, npm, pip, NuGet)
# ========================================

Write-Host ""
Write-Log "═══════ CACHES DE DESENVOLVEDOR ═══════" "INFO"

# WSL2
$wslInstalled = $false
try {
    $wslList = wsl --list --quiet 2>$null
    if ($LASTEXITCODE -eq 0 -and $wslList) { $wslInstalled = $true }
} catch { }

if ($wslInstalled) {
    Write-Host ""
    Write-Host "  WSL2 detectado. O .vhdx não encolhe sozinho!" -ForegroundColor Yellow
    $limparWsl = Read-Host "Limpar caches WSL e compactar .vhdx? (S/N)"
    if ($limparWsl -in @("S","s")) {
        Write-Log "Desligando WSL..." "CMD"
        wsl --shutdown 2>$null
        Start-Sleep 3

        $vhdxFiles = Get-ChildItem -Path "$env:LOCALAPPDATA\Packages" -Filter "ext4.vhdx" -Recurse -ErrorAction SilentlyContinue
        foreach ($vhdx in $vhdxFiles) {
            $sizeBefore = [math]::Round($vhdx.Length / 1MB, 2)
            Write-Log "  Compactando: $($vhdx.FullName) ($sizeBefore MB)" "CMD"
            $diskpartScript = @"
select vdisk file="$($vhdx.FullName)"
attach vdisk readonly
compact vdisk
detach vdisk
exit
"@
            $diskpartScript | diskpart 2>$null | Out-Null
            $vhdx.Refresh()
            $sizeAfter = [math]::Round((Get-Item $vhdx.FullName).Length / 1MB, 2)
            $freed = [math]::Max(0, $sizeBefore - $sizeAfter)
            $totalLiberado += $freed
            Write-Log "  VHDX compactado: $freed MB liberados" "OK"
        }
    } else {
        Write-Log "  Limpeza WSL IGNORADA" "INFO"
    }
}

# Docker
$dockerInstalled = Get-Command docker -ErrorAction SilentlyContinue
if ($dockerInstalled) {
    $limparDocker = Read-Host "Limpar cache do Docker (docker system prune -af)? (S/N)"
    if ($limparDocker -in @("S","s")) {
        Write-Log "Executando docker system prune..." "CMD"
        docker system prune -af 2>$null | Out-Null
        Write-Log "  Docker prune concluído" "OK"
        $limparBuilder = Read-Host "Limpar cache de build do Docker? (S/N)"
        if ($limparBuilder -in @("S","s")) {
            docker builder prune -af 2>$null | Out-Null
            Write-Log "  Docker builder cache limpo" "OK"
        }
    } else {
        Write-Log "  Limpeza Docker IGNORADA" "INFO"
    }
}

# npm
if (Get-Command npm -ErrorAction SilentlyContinue) {
    Write-Log "Limpando cache npm..." "CMD"
    npm cache clean --force 2>$null | Out-Null
    Write-Log "  npm cache limpo" "OK"
}

# pip
if (Get-Command pip -ErrorAction SilentlyContinue) {
    Write-Log "Limpando cache pip..." "CMD"
    pip cache purge 2>$null | Out-Null
    Write-Log "  pip cache limpo" "OK"
}

# NuGet
if (Get-Command dotnet -ErrorAction SilentlyContinue) {
    Write-Log "Limpando cache NuGet..." "CMD"
    dotnet nuget locals all --clear 2>$null | Out-Null
    Write-Log "  NuGet cache limpo" "OK"
}

# ========================================
# NOVO: DESATIVAÇÃO DO COPILOT (COM VERIFICAÇÃO PRÉVIA)
# ========================================

Write-Host ""
Write-Log "═══════ DESATIVAÇÃO DO COPILOT ═══════" "INFO"

if (Test-CopilotJaDesativado) {
    Write-Log "Copilot JÁ ESTÁ completamente desativado. Nenhuma ação necessária." "OK"
} else {
    Write-Log "Copilot ainda está ativo ou parcialmente configurado." "WARN"
    $desativarCopilot = Read-Host "Deseja desativar completamente o Copilot? (S/N)"
    if ($desativarCopilot -in @("S","s")) {
        Write-Log "Iniciando remoção do Copilot..." "WARN"

        # 1. Desinstalar pacotes Appx
        Write-Log "Removendo pacotes do aplicativo Copilot..." "CMD"
        $copilotPackages = @(
            "Microsoft.Windows.Ai.Copilot.Provider",
            "Microsoft.Windows.Copilot",
            "Microsoft.Copilot"
        )
        foreach ($pkgName in $copilotPackages) {
            Get-AppxPackage -AllUsers -Name $pkgName -ErrorAction SilentlyContinue | ForEach-Object {
                Remove-AppxPackage -Package $_.PackageFullName -AllUsers -ErrorAction SilentlyContinue
                Write-Log "  Pacote '$pkgName' removido." "OK"
            }
        }

        # 2. Políticas de Registro
        Write-Log "Aplicando políticas de registro..." "CMD"
        $regPaths = @(
            "HKCU:\Software\Policies\Microsoft\Windows\WindowsCopilot",
            "HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsCopilot"
        )
        foreach ($path in $regPaths) {
            if (-not (Test-Path $path)) { New-Item -Path $path -Force | Out-Null }
            Set-ItemProperty -Path $path -Name "TurnOffWindowsCopilot" -Value 1 -Type DWord -Force
        }
        Write-Log "  Políticas 'TurnOffWindowsCopilot' aplicadas" "OK"

        # 3. Edge
        $edgePath = "HKLM:\SOFTWARE\Policies\Microsoft\Edge"
        if (-not (Test-Path $edgePath)) { New-Item -Path $edgePath -Force | Out-Null }
        Set-ItemProperty -Path $edgePath -Name "HubsSidebarEnabled" -Value 0 -Type DWord -Force
        Write-Log "  Copilot no Edge desativado" "OK"

        # 4. Remover política WindowsAI (impede reinstalação em versões novas)
        $aiPolicyPath = "HKCU:\Software\Policies\Microsoft\Windows\WindowsAI"
        if (Test-Path $aiPolicyPath) {
            Remove-Item -Path $aiPolicyPath -Recurse -Force -ErrorAction SilentlyContinue
            Write-Log "  Política WindowsAI removida" "OK"
        }

        # 5. Tarefas agendadas
        Write-Log "Desabilitando tarefas agendadas do Copilot..." "CMD"
        $taskPaths = @("\Microsoft\Windows\Copilot\*", "\Microsoft\Windows\WindowsAI\*")
        foreach ($taskPath in $taskPaths) {
            Get-ScheduledTask -TaskPath $taskPath -ErrorAction SilentlyContinue | ForEach-Object {
                Disable-ScheduledTask -TaskName $_.TaskName -TaskPath $_.TaskPath -ErrorAction SilentlyContinue | Out-Null
                Write-Log "  Tarefa '$($_.TaskName)' desabilitada" "OK"
            }
        }

        # 6. Serviço de elevação
        $copilotService = Get-Service -Name "CopilotElevationService" -ErrorAction SilentlyContinue
        if ($copilotService) {
            Stop-Service -Name $copilotService.Name -Force -ErrorAction SilentlyContinue
            Set-Service -Name $copilotService.Name -StartupType Disabled -ErrorAction SilentlyContinue
            Write-Log "  Serviço 'CopilotElevationService' desabilitado" "OK"
        }

        Write-Log "Desativação do Copilot concluída. Reinicie para aplicar." "WARN"
    } else {
        Write-Log "Desativação do Copilot IGNORADA pelo usuário." "INFO"
    }
}

# ========================================
# NOVO: DESATIVAÇÃO DA HIBERNAÇÃO
# ========================================

Write-Host ""
Write-Log "═══════ HIBERNAÇÃO ═══════" "INFO"

if (Test-HibernacaoAtiva) {
    $hibFile = "C:\hiberfil.sys"
    $tamanhoHib = if (Test-Path $hibFile) { [math]::Round((Get-Item $hibFile -Force).Length / 1GB, 2) } else { 0 }
    Write-Host ""
    Write-Host "  Hibernação ATIVA. hiberfil.sys ocupa ~$tamanhoHib GB." -ForegroundColor Yellow
    Write-Host "  Desativar remove hiberfil.sys e o Fast Startup." -ForegroundColor Yellow
    $desativarHib = Read-Host "Desativar hibernação e liberar espaço? (S/N)"
    if ($desativarHib -in @("S","s")) {
        powercfg.exe /hibernate off
        $totalLiberado += ($tamanhoHib * 1024)
        Write-Log "  Hibernação desativada (~$tamanhoHib GB liberados)" "OK"
    } else {
        Write-Log "  Desativação da hibernação IGNORADA" "INFO"
    }
} else {
    Write-Log "  Hibernação já está desativada" "INFO"
}

# ========================================
# VERIFICAÇÃO DO SISTEMA + WINSXS
# ========================================

Write-Host ""
Write-Log "═══════ VERIFICAÇÃO DO SISTEMA E WINSXS ═══════" "INFO"

Write-Log "Executando DISM /RestoreHealth (15-30 min)..." "CMD"
Start-Process "DISM.exe" -ArgumentList "/Online","/Cleanup-Image","/RestoreHealth" -Wait -NoNewWindow
Write-Log "DISM /RestoreHealth concluído" "OK"

Write-Log "Executando SFC /scannow (10-20 min)..." "CMD"
Start-Process "sfc.exe" -ArgumentList "/scannow" -Wait -NoNewWindow
Write-Log "SFC concluído" "OK"

# WinSxS cleanup
Write-Host ""
Write-Log "Analisando Component Store (WinSxS)..." "CMD"
DISM.exe /Online /Cleanup-Image /AnalyzeComponentStore | Out-Host

$limparWinSxS = Read-Host "Executar limpeza do WinSxS (StartComponentCleanup)? (S/N)"
if ($limparWinSxS -in @("S","s")) {
    Write-Log "Executando StartComponentCleanup..." "CMD"
    DISM.exe /Online /Cleanup-Image /StartComponentCleanup | Out-Host
    Write-Log "StartComponentCleanup concluído" "OK"

    Write-Host ""
    Write-Host "  /ResetBase remove TODAS as versões antigas (2-10 GB)," -ForegroundColor Yellow
    Write-Host "  mas IMPEDE desinstalar atualizações anteriores." -ForegroundColor Yellow
    $resetBase = Read-Host "Executar /ResetBase? (S/N)"
    if ($resetBase -in @("S","s")) {
        Write-Log "Executando ResetBase..." "WARN"
        DISM.exe /Online /Cleanup-Image /StartComponentCleanup /ResetBase | Out-Host
        Write-Log "ResetBase concluído" "OK"
    } else {
        Write-Log "ResetBase IGNORADO" "INFO"
    }
} else {
    Write-Log "Limpeza do WinSxS IGNORADA" "INFO"
}

# ========================================
# WINDOWS DEFENDER
# ========================================

Write-Host ""
Write-Log "═══════ WINDOWS DEFENDER ═══════" "INFO"

$defenderBase = "$env:ProgramData\Microsoft\Windows Defender\Platform"

if (Test-Path $defenderBase) {
    $defenderPath = Get-ChildItem $defenderBase -Directory |
        Sort-Object Name -Descending |
        Select-Object -First 1 |
        ForEach-Object { Join-Path $_.FullName "MpCmdRun.exe" }

    if (Test-Path $defenderPath) {
        Write-Log "Atualizando definições de vírus..." "CMD"
        Start-Process -FilePath $defenderPath -ArgumentList "-SignatureUpdate" -Wait -NoNewWindow -ErrorAction SilentlyContinue
        Write-Log "Definições atualizadas" "OK"

        Write-Log "Iniciando varredura completa (pode demorar)..." "CMD"
        Start-Process -FilePath $defenderPath -ArgumentList "-Scan","-ScanType","1" -Wait -NoNewWindow -ErrorAction SilentlyContinue
        Write-Log "Varredura concluída" "OK"
    } else {
        Write-Log "MpCmdRun.exe não encontrado" "WARN"
    }
} else {
    Write-Log "Pasta do Windows Defender não localizada" "WARN"
}

# ========================================
# CACHE DE REDE (ÚLTIMA ETAPA)
# ========================================

Write-Host ""
Write-Log "═══════ CACHE DE REDE (ÚLTIMA ETAPA) ═══════" "INFO"
Write-Log "A conexão será temporariamente interrompida..." "WARN"

# Método robusto - NÃO depende de módulos CIM
$currentIP = $null
try {
    $currentIP = [System.Net.Dns]::GetHostAddresses([System.Net.Dns]::GetHostName()) |
        Where-Object { $_.AddressFamily -eq 'InterNetwork' -and $_.IPAddressToString -notlike '127.*' } |
        Select-Object -First 1 |
        ForEach-Object { $_.IPAddressToString }
} catch { }
if (-not $currentIP) {
    try {
        $currentIP = (ipconfig |
            Select-String "IPv4.*: (\d+\.\d+\.\d+\.\d+)" |
            ForEach-Object { $_.Matches[0].Groups[1].Value } |
            Select-Object -First 1)
    } catch { $currentIP = "desconhecido" }
}
if (-not $currentIP) { $currentIP = "desconhecido" }
Write-Log "IP atual: $currentIP" "INFO"

ipconfig /flushdns | Out-Null
Write-Log "Cache DNS limpo" "OK"
ipconfig /registerdns | Out-Null
Write-Log "DNS registrado" "OK"
ipconfig /release | Out-Null
Start-Sleep 2
ipconfig /renew | Out-Null
Write-Log "IP renovado" "OK"
netsh int ip reset | Out-Null
Write-Log "TCP/IP resetado" "OK"
netsh winsock reset | Out-Null
Write-Log "Winsock resetado" "OK"

Restart-Service Dnscache -Force -ErrorAction SilentlyContinue
Restart-Service Dhcp -Force -ErrorAction SilentlyContinue
Write-Log "Serviços de rede reiniciados" "OK"

# ========================================
# RELATÓRIO FINAL
# ========================================

Write-Host ""
Write-Host "══════════════════════════════════════════" -ForegroundColor Green
Write-Host "           LIMPEZA CONCLUÍDA!             " -ForegroundColor Green
Write-Host "══════════════════════════════════════════" -ForegroundColor Green
Write-Host ""
Write-Log "Espaço total liberado: ~$totalLiberado MB" "OK"
if ($script:errosRemocao -gt 0) {
    Write-Log "Itens não removidos (em uso/bloqueados): $($script:errosRemocao)" "WARN"
}
Write-Log "Recomendação: Reiniciar o computador" "INFO"
Write-Host ""

$reiniciar = Read-Host "Deseja reiniciar o computador agora? (S/N)"
if ($reiniciar -eq "S" -or $reiniciar -eq "s") {
    Write-Log "Reiniciando em 10 segundos..." "WARN"
    shutdown /r /t 10 /c "Reinicialização pós-limpeza"
} else {
    Write-Log "Reinicialização manual recomendada" "INFO"
}

pause