<#
.SYNOPSIS
    Clean - Limpeza profunda e segura de disco para Windows 10/11.

.DESCRIPTION
    Executa uma lista de módulos de limpeza classificados por risco (Low, Medium, High)
    e agrupados em três modos (Safe, Standard, Deep). Todo módulo respeita -DryRun.

    - Safe     : somente caches e temporários (risco baixo, sem perguntas).
    - Standard : Safe + itens que pedem confirmação (Lixeira, histórico, Windows.old, Docker...).
    - Deep     : Standard + manutenção pesada (DISM, SFC, Defender, WinSxS, rede, logs...).

.PARAMETER Mode
    Safe, Standard (padrão) ou Deep.

.PARAMETER Only
    Executa apenas os módulos listados (aceita vários, separados por vírgula),
    independentemente do modo. Use -List para ver os nomes.

.PARAMETER Skip
    Módulos que NÃO devem rodar.

.PARAMETER DryRun
    Simula tudo: calcula o que seria removido, sem alterar nada.

.PARAMETER Yes
    Responde "sim" às confirmações normais (risco Medium). Confirmações de risco
    High nunca são aceitas automaticamente, a menos que o módulo seja citado em -Only.

.PARAMETER CloseApps
    Fecha os navegadores abertos antes de limpá-los (sem isso, arquivos em uso são ignorados).

.PARAMETER NoRestorePoint
    Não cria ponto de restauração antes de executar.

.PARAMETER Reboot
    Reinicia o computador ao final sem perguntar (com -Yes, nunca reinicia sem este parâmetro).

.PARAMETER List
    Lista os módulos disponíveis e sai.

.PARAMETER LogDir
    Pasta dos logs. Padrão: %ProgramData%\Clean\logs

.EXAMPLE
    .\Clean.ps1 -DryRun
    Mostra quanto espaço seria liberado no modo Standard, sem apagar nada.

.EXAMPLE
    .\Clean.ps1 -Mode Safe -Yes
    Limpeza automática e sem risco (adequada para tarefas agendadas).

.EXAMPLE
    .\Clean.ps1 -Only Docker,Wsl
    Executa somente a limpeza de Docker e a compactação do WSL.

.LINK
    https://github.com/herbertkildery/Clean
#>
[CmdletBinding()]
param(
    [ValidateSet('Safe', 'Standard', 'Deep')]
    [string]$Mode = 'Standard',
    [string[]]$Only,
    [string[]]$Skip,
    [switch]$DryRun,
    [switch]$Yes,
    [switch]$CloseApps,
    [switch]$NoRestorePoint,
    [switch]$Reboot,
    [switch]$List,
    [string]$LogDir,
    [Parameter(DontShow)]
    [switch]$ElevatedChild
)

$script:Version = '4.0.3'
$script:ModeRank = @{ Safe = 1; Standard = 2; Deep = 3 }

$script:Cfg = @{
    Mode      = 'Standard'
    DryRun    = $false
    Yes       = $false
    CloseApps = $false
    Only      = @()
    Skip      = @()
    LogFile   = $null
}

$script:Registry          = New-Object 'System.Collections.Generic.List[object]'
$script:Results           = New-Object 'System.Collections.Generic.List[object]'
$script:ModuleFreed       = 0L
$script:ModuleLocked      = 0
$script:RebootRecommended = $false
$script:BrowserHandled    = $false

$script:TempExclude = @('CleanTool-*', 'remoteIpMoProxy_*', 'PSGetModuleInfo*')
$script:BrowserProcesses = @('chrome', 'msedge', 'firefox', 'opera', 'brave', 'vivaldi')

#region ---------- Infraestrutura: configuração, log, formatação ----------

function Set-CleanConfig {
    [CmdletBinding()]
    param(
        [string]$Mode,
        [Nullable[bool]]$DryRun,
        [Nullable[bool]]$Yes,
        [Nullable[bool]]$CloseApps,
        [string[]]$Only,
        [string[]]$Skip
    )
    if ($Mode) { $script:Cfg.Mode = $Mode }
    if ($null -ne $DryRun) { $script:Cfg.DryRun = [bool]$DryRun }
    if ($null -ne $Yes) { $script:Cfg.Yes = [bool]$Yes }
    if ($null -ne $CloseApps) { $script:Cfg.CloseApps = [bool]$CloseApps }
    # [string[]] converte $null em @('') ao receber uma lista vazia: descarta entradas vazias.
    if ($PSBoundParameters.ContainsKey('Only')) { $script:Cfg.Only = @($Only | Where-Object { $_ -and $_.Trim() }) }
    if ($PSBoundParameters.ContainsKey('Skip')) { $script:Cfg.Skip = @($Skip | Where-Object { $_ -and $_.Trim() }) }
}

function Write-Log {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Message,
        [ValidateSet('INFO', 'OK', 'WARN', 'ERR', 'CMD', 'DRY')][string]$Level = 'INFO'
    )
    $color = switch ($Level) {
        'OK'    { 'Green' }
        'WARN'  { 'Yellow' }
        'ERR'   { 'Red' }
        'CMD'   { 'Cyan' }
        'DRY'   { 'Magenta' }
        default { 'White' }
    }
    $line = '[{0}][{1}] {2}' -f (Get-Date -Format 'HH:mm:ss'), $Level, $Message
    Write-Host $line -ForegroundColor $color
    Write-LogFile -Line $line
}

function Write-LogFile {
    [CmdletBinding()]
    param([string]$Line)
    if ($script:Cfg.LogFile) {
        try { Add-Content -LiteralPath $script:Cfg.LogFile -Value $Line -Encoding UTF8 -ErrorAction Stop } catch { $null = $_ }
    }
}

function Write-Section {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Title)
    Write-Host ''
    Write-Log ('======== {0} ========' -f $Title.ToUpper()) 'INFO'
}

function Format-Size {
    [CmdletBinding()]
    param([long]$Bytes)
    if ($Bytes -ge 1GB) { return ('{0:N2} GB' -f ($Bytes / 1GB)) }
    if ($Bytes -ge 1MB) { return ('{0:N1} MB' -f ($Bytes / 1MB)) }
    if ($Bytes -ge 1KB) { return ('{0:N0} KB' -f ($Bytes / 1KB)) }
    return ('{0} B' -f $Bytes)
}

function Test-NameMatch {
    [CmdletBinding()]
    param([string]$Name, [string[]]$Pattern)
    foreach ($p in $Pattern) {
        if ($Name -like $p) { return $true }
    }
    return $false
}

function Get-SystemFreeBytes {
    [CmdletBinding()]
    param()
    try {
        $drive = New-Object System.IO.DriveInfo ($env:SystemDrive.Substring(0, 1))
        return [long]$drive.AvailableFreeSpace
    } catch { return 0L }
}

#endregion

#region ---------- Confirmações ----------

function Confirm-Action {
    <#
      Risk Medium: S/N (aceito automaticamente com -Yes).
      Risk High  : exige digitar SIM; com -Yes só é aceito se o módulo foi citado em -Only (Explicit).
      Em -DryRun nunca pergunta: tudo é simulado.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Prompt,
        [ValidateSet('Medium', 'High')][string]$Risk = 'Medium',
        [switch]$Explicit
    )
    if ($script:Cfg.DryRun) { return $true }

    if ($Risk -eq 'High') {
        if ($script:Cfg.Yes) {
            if ($Explicit) { return $true }
            Write-Log 'Ação de risco alto: requer confirmação digitada ou -Only explícito. Ignorada.' 'WARN'
            return $false
        }
        $answer = Read-Host ('{0}  Digite SIM para confirmar' -f $Prompt)
        return ($answer.Trim() -eq 'SIM')
    }

    if ($script:Cfg.Yes) { return $true }
    $answer = Read-Host ('{0} (S/N)' -f $Prompt)
    return ($answer.Trim() -match '^(s|sim|y|yes)$')
}

#endregion

#region ---------- Remoção de arquivos (com contagem de bytes e DryRun) ----------

function Get-TreeEntry {
    <# Enumera arquivos e pastas sem seguir junctions/symlinks. Nunca lança exceção. #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Path,
        [string[]]$ExcludeName = @()
    )
    $files = New-Object 'System.Collections.Generic.List[System.IO.FileInfo]'
    $dirs = New-Object 'System.Collections.Generic.List[string]'
    $errors = 0
    $reparse = [System.IO.FileAttributes]::ReparsePoint
    $stack = New-Object 'System.Collections.Generic.Stack[string]'

    if (Test-Path -LiteralPath $Path -PathType Container) {
        try {
            $root = New-Object System.IO.DirectoryInfo $Path
            foreach ($entry in $root.GetFileSystemInfos()) {
                if (Test-NameMatch -Name $entry.Name -Pattern $ExcludeName) { continue }
                if ($entry -is [System.IO.DirectoryInfo]) {
                    if ($entry.Attributes -band $reparse) { continue }
                    $stack.Push($entry.FullName)
                    $dirs.Add($entry.FullName)
                } else {
                    $files.Add([System.IO.FileInfo]$entry)
                }
            }
        } catch { $errors++ }

        while ($stack.Count -gt 0) {
            $current = $stack.Pop()
            try {
                $di = New-Object System.IO.DirectoryInfo $current
                foreach ($f in $di.EnumerateFiles()) { $files.Add($f) }
                foreach ($d in $di.EnumerateDirectories()) {
                    if ($d.Attributes -band $reparse) { continue }
                    $stack.Push($d.FullName)
                    $dirs.Add($d.FullName)
                }
            } catch { $errors++ }
        }
    }
    return [pscustomobject]@{ Files = $files; Dirs = $dirs; Errors = $errors }
}

function Get-FolderSizeBytes {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Path)
    $tree = Get-TreeEntry -Path $Path
    $total = 0L
    foreach ($f in $tree.Files) { $total += $f.Length }
    return $total
}

function Remove-FolderContent {
    <#
      Remove o CONTEÚDO de uma pasta (a pasta raiz é preservada).
      Soma os bytes realmente removidos. Arquivos em uso são contados em Locked.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Path,
        [int]$OlderThanDays = 0,
        [string[]]$ExcludeName = @()
    )
    $result = [pscustomobject]@{ Freed = 0L; Files = 0; Locked = 0 }
    if (-not (Test-Path -LiteralPath $Path -PathType Container)) { return $result }

    $cutoff = $null
    if ($OlderThanDays -gt 0) { $cutoff = (Get-Date).AddDays(-$OlderThanDays) }
    $tree = Get-TreeEntry -Path $Path -ExcludeName $ExcludeName
    $result.Locked += $tree.Errors

    foreach ($file in $tree.Files) {
        if ($cutoff -and $file.LastWriteTime -gt $cutoff) { continue }
        $size = $file.Length
        if ($script:Cfg.DryRun) {
            $result.Freed += $size; $result.Files++
            continue
        }
        try {
            if ($file.IsReadOnly) { $file.IsReadOnly = $false }
            [System.IO.File]::Delete($file.FullName)
            $result.Freed += $size; $result.Files++
        } catch { $result.Locked++ }
    }

    if (-not $script:Cfg.DryRun) {
        # Remove apenas pastas que ficaram vazias (Directory.Delete não-recursivo falha se houver conteúdo).
        $ordered = $tree.Dirs | Sort-Object -Property Length -Descending
        foreach ($d in $ordered) {
            try { [System.IO.Directory]::Delete($d) } catch { $null = $_ }
        }
    }

    $script:ModuleFreed += $result.Freed
    $script:ModuleLocked += $result.Locked
    return $result
}

function Remove-FileSafe {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Path)
    $result = [pscustomobject]@{ Freed = 0L; Files = 0; Locked = 0 }
    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { return $result }
    try {
        $fi = New-Object System.IO.FileInfo $Path
        $size = $fi.Length
        if (-not $script:Cfg.DryRun) {
            if ($fi.IsReadOnly) { $fi.IsReadOnly = $false }
            [System.IO.File]::Delete($fi.FullName)
        }
        $result.Freed = $size; $result.Files = 1
    } catch { $result.Locked = 1 }
    $script:ModuleFreed += $result.Freed
    $script:ModuleLocked += $result.Locked
    return $result
}

function Write-FolderResult {
    [CmdletBinding()]
    param([string]$Label, $Result)
    $verb = if ($script:Cfg.DryRun) { 'seriam liberados' } else { 'liberados' }
    $suffix = ''
    if ($Result.Locked -gt 0) { $suffix = " ($($Result.Locked) em uso/ignorados)" }
    $level = if ($script:Cfg.DryRun) { 'DRY' } else { 'OK' }
    Write-Log ('  {0}: {1} {2}{3}' -f $Label, (Format-Size $Result.Freed), $verb, $suffix) $level
}

#endregion

#region ---------- Execução de programas externos ----------

function ConvertTo-QuotedArgument {
    [CmdletBinding()]
    param([string[]]$ArgumentList)
    $quoted = foreach ($a in $ArgumentList) {
        if ($a -match '[\s"]') { '"' + ($a -replace '"', '\"') + '"' } else { $a }
    }
    return ($quoted -join ' ')
}

function Invoke-Native {
    <# Executa um programa capturando a saída. -ReadOnly ignora o DryRun (comandos de consulta). #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$FilePath,
        [string[]]$ArgumentList = @(),
        [switch]$ReadOnly
    )
    $display = ('{0} {1}' -f $FilePath, ($ArgumentList -join ' ')).Trim()
    if ($script:Cfg.DryRun -and -not $ReadOnly) {
        Write-Log "Executaria: $display" 'DRY'
        return [pscustomobject]@{ ExitCode = 0; Output = @() }
    }
    if (-not $ReadOnly) { Write-Log $display 'CMD' }
    try {
        $out = & $FilePath @ArgumentList 2>&1
        $code = $LASTEXITCODE
        if ($null -eq $code) { $code = 0 }
        return [pscustomobject]@{ ExitCode = $code; Output = @($out | ForEach-Object { "$_" }) }
    } catch {
        Write-Log ('Falha ao executar {0}: {1}' -f $FilePath, $_.Exception.Message) 'ERR'
        return [pscustomobject]@{ ExitCode = -1; Output = @() }
    }
}

function Invoke-NativeLive {
    <# Executa mostrando a saída ao vivo no console (DISM, SFC). #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$FilePath,
        [string[]]$ArgumentList = @()
    )
    $display = ('{0} {1}' -f $FilePath, ($ArgumentList -join ' ')).Trim()
    if ($script:Cfg.DryRun) {
        Write-Log "Executaria: $display" 'DRY'
        return 0
    }
    Write-Log $display 'CMD'
    try {
        $p = Start-Process -FilePath $FilePath -ArgumentList (ConvertTo-QuotedArgument $ArgumentList) -Wait -NoNewWindow -PassThru -ErrorAction Stop
        return $p.ExitCode
    } catch {
        Write-Log ('Falha ao executar {0}: {1}' -f $FilePath, $_.Exception.Message) 'ERR'
        return -1
    }
}

#endregion

#region ---------- Usuários, navegadores ----------

function Get-UserProfilePath {
    <# Perfis reais (locais, de domínio e Entra ID), lidos do registro. #>
    [CmdletBinding()]
    param()
    $list = 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\ProfileList'
    $paths = foreach ($key in (Get-ChildItem -LiteralPath $list -ErrorAction SilentlyContinue)) {
        if ($key.PSChildName -notmatch '^S-1-(5-21|12-1)-') { continue }
        $raw = (Get-ItemProperty -LiteralPath $key.PSPath -ErrorAction SilentlyContinue).ProfileImagePath
        if (-not $raw) { continue }
        $expanded = [Environment]::ExpandEnvironmentVariables($raw)
        if (Test-Path -LiteralPath (Join-Path $expanded 'AppData\Local')) { $expanded }
    }
    return @($paths | Select-Object -Unique)
}

function Get-ChromiumProfile {
    <# Retorna todos os perfis (Default, Profile N...) de cada navegador baseado em Chromium. #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$UserPath)

    $userDataLayout = @(
        @{ Name = 'Chrome';  Path = 'AppData\Local\Google\Chrome\User Data' },
        @{ Name = 'Edge';    Path = 'AppData\Local\Microsoft\Edge\User Data' },
        @{ Name = 'Brave';   Path = 'AppData\Local\BraveSoftware\Brave-Browser\User Data' },
        @{ Name = 'Vivaldi'; Path = 'AppData\Local\Vivaldi\User Data' }
    )
    foreach ($b in $userDataLayout) {
        $root = Join-Path $UserPath $b.Path
        if (-not (Test-Path -LiteralPath $root)) { continue }
        $profiles = Get-ChildItem -LiteralPath $root -Directory -ErrorAction SilentlyContinue |
            Where-Object { $_.Name -match '^(Default|Profile \d+|Guest Profile)$' }
        foreach ($p in $profiles) {
            [pscustomobject]@{ Browser = $b.Name; Data = $p.FullName; Cache = $p.FullName }
        }
    }

    # Opera mantém dados em Roaming e cache em Local.
    $operaLayout = @(
        @{ Name = 'Opera';    Dir = 'Opera Stable' },
        @{ Name = 'Opera GX'; Dir = 'Opera GX Stable' }
    )
    foreach ($o in $operaLayout) {
        $data = Join-Path $UserPath ('AppData\Roaming\Opera Software\' + $o.Dir)
        $cache = Join-Path $UserPath ('AppData\Local\Opera Software\' + $o.Dir)
        if (Test-Path -LiteralPath $data) {
            [pscustomobject]@{ Browser = $o.Name; Data = $data; Cache = $cache }
        }
    }
}

function Get-FirefoxProfile {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$UserPath)
    $roaming = Join-Path $UserPath 'AppData\Roaming\Mozilla\Firefox\Profiles'
    $local = Join-Path $UserPath 'AppData\Local\Mozilla\Firefox\Profiles'
    if (-not (Test-Path -LiteralPath $roaming)) { return }
    foreach ($p in (Get-ChildItem -LiteralPath $roaming -Directory -ErrorAction SilentlyContinue)) {
        [pscustomobject]@{ Data = $p.FullName; Cache = (Join-Path $local $p.Name) }
    }
}

function Initialize-BrowserState {
    <# Avisa (ou fecha, se permitido) navegadores abertos. Executa uma única vez por execução. #>
    [CmdletBinding()]
    param()
    if ($script:BrowserHandled) { return }
    $script:BrowserHandled = $true

    $running = @(Get-Process -Name $script:BrowserProcesses -ErrorAction SilentlyContinue)
    if ($running.Count -eq 0) { return }

    $names = ($running | Select-Object -ExpandProperty ProcessName -Unique) -join ', '
    $close = $false
    if ($script:Cfg.CloseApps) {
        $close = $true
    } elseif (-not $script:Cfg.Yes -and -not $script:Cfg.DryRun) {
        $close = Confirm-Action -Prompt "Navegadores abertos ($names). Fechar para limpar melhor? Abas não salvas podem ser perdidas." -Risk Medium
    }

    if (-not $close) {
        Write-Log "Navegadores abertos ($names): arquivos em uso serão ignorados. Use -CloseApps para fechá-los." 'WARN'
        return
    }
    if ($script:Cfg.DryRun) { Write-Log "Fecharia: $names" 'DRY'; return }

    foreach ($p in $running) { try { [void]$p.CloseMainWindow() } catch { $null = $_ } }
    Start-Sleep -Seconds 5
    $left = @(Get-Process -Name $script:BrowserProcesses -ErrorAction SilentlyContinue)
    foreach ($p in $left) { try { Stop-Process -Id $p.Id -Force -ErrorAction Stop } catch { $null = $_ } }
    Write-Log "Navegadores encerrados: $names" 'OK'
}

#endregion

#region ---------- Registro de módulos ----------

function Register-CleanModule {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Name,
        [Parameter(Mandatory)][string]$Title,
        [Parameter(Mandatory)][ValidateSet('Low', 'Medium', 'High')][string]$Risk,
        [Parameter(Mandatory)][ValidateSet('Safe', 'Standard', 'Deep')][string]$MinMode,
        [Parameter(Mandatory)][scriptblock]$Run,
        [scriptblock]$Test,
        [string]$Warning = '',
        [switch]$Slow
    )
    $script:Registry.Add([pscustomobject]@{
            Name = $Name; Title = $Title; Risk = $Risk; MinMode = $MinMode
            Run = $Run; Test = $Test; Warning = $Warning; Slow = [bool]$Slow
        })
}

function Get-SelectedModule {
    [CmdletBinding()]
    param()
    $only = @($script:Cfg.Only)
    $skip = @($script:Cfg.Skip)
    $modeRank = $script:ModeRank[$script:Cfg.Mode]
    foreach ($m in $script:Registry) {
        if ($skip -contains $m.Name) { continue }
        if ($only.Count -gt 0) {
            if ($only -contains $m.Name) { $m }
        } elseif ($script:ModeRank[$m.MinMode] -le $modeRank) {
            $m
        }
    }
}

function Add-ModuleResult {
    [CmdletBinding()]
    param($Module, [string]$Status, [long]$Freed = 0, [TimeSpan]$Duration = [TimeSpan]::Zero)
    $script:Results.Add([pscustomobject]@{
            Name = $Module.Name; Status = $Status; Freed = $Freed; Duration = $Duration
        })
}

function Invoke-CleanModule {
    [CmdletBinding()]
    param([Parameter(Mandatory)]$Module)

    Write-Section $Module.Title
    $explicit = @($script:Cfg.Only) -contains $Module.Name

    if ($Module.Test) {
        $applicable = $true
        try { $applicable = [bool](& $Module.Test) } catch { $applicable = $true }
        if (-not $applicable) {
            Write-Log 'Nada a fazer neste computador (não aplicável).' 'INFO'
            Add-ModuleResult -Module $Module -Status 'N/A'
            return
        }
    }

    if ($Module.Risk -ne 'Low' -or $Module.Slow) {
        $riskLevel = if ($Module.Risk -eq 'High') { 'High' } else { 'Medium' }
        if ($Module.Warning) { Write-Host ('  ' + $Module.Warning) -ForegroundColor Yellow }
        $prompt = 'Executar "{0}"?' -f $Module.Title
        if ($Module.Slow) { $prompt += ' (pode demorar)' }
        if (-not (Confirm-Action -Prompt $prompt -Risk $riskLevel -Explicit:$explicit)) {
            Write-Log 'Ignorado.' 'INFO'
            Add-ModuleResult -Module $Module -Status 'Ignorado'
            return
        }
    }

    $script:ModuleFreed = 0L
    $script:ModuleLocked = 0
    $sw = [System.Diagnostics.Stopwatch]::StartNew()
    $status = 'OK'
    try {
        $null = & $Module.Run
        if ($script:Cfg.DryRun) { $status = 'Simulado' }
    } catch {
        $status = 'Falha'
        Write-Log ('Erro em {0}: {1}' -f $Module.Name, $_.Exception.Message) 'ERR'
    }
    $sw.Stop()
    Add-ModuleResult -Module $Module -Status $status -Freed $script:ModuleFreed -Duration $sw.Elapsed
}

#endregion

#region ---------- Módulos: SAFE (risco baixo) ----------

Register-CleanModule -Name 'UserTemp' -Title 'Temporários dos usuários' -Risk Low -MinMode Safe -Run {
    $age = if ($script:Cfg.Mode -eq 'Safe') { 2 } else { 0 }
    foreach ($u in Get-UserProfilePath) {
        $label = Split-Path $u -Leaf
        $r = Remove-FolderContent -Path (Join-Path $u 'AppData\Local\Temp') -OlderThanDays $age -ExcludeName $script:TempExclude
        Write-FolderResult -Label "$label\Temp" -Result $r
        $r = Remove-FolderContent -Path (Join-Path $u 'AppData\Local\Microsoft\Windows\INetCache') -OlderThanDays $age
        Write-FolderResult -Label "$label\INetCache" -Result $r
    }
}

Register-CleanModule -Name 'SystemTemp' -Title 'Temporários do sistema' -Risk Low -MinMode Safe -Run {
    $age = if ($script:Cfg.Mode -eq 'Safe') { 2 } else { 0 }
    $r = Remove-FolderContent -Path (Join-Path $env:WINDIR 'Temp') -OlderThanDays $age -ExcludeName $script:TempExclude
    Write-FolderResult -Label 'Windows\Temp' -Result $r
}

Register-CleanModule -Name 'BrowserCache' -Title 'Cache dos navegadores' -Risk Low -MinMode Safe -Run {
    Initialize-BrowserState
    $cacheDirs = @('Cache', 'Code Cache', 'GPUCache', 'Service Worker\CacheStorage')
    foreach ($u in Get-UserProfilePath) {
        foreach ($p in Get-ChromiumProfile -UserPath $u) {
            $total = 0L
            foreach ($c in $cacheDirs) {
                $r = Remove-FolderContent -Path (Join-Path $p.Cache $c)
                $total += $r.Freed
            }
            if ($total -gt 0) {
                $leaf = Split-Path $p.Data -Leaf
                Write-Log ('  {0} ({1}/{2}): {3}' -f $p.Browser, (Split-Path $u -Leaf), $leaf, (Format-Size $total)) 'OK'
            }
        }
        foreach ($p in Get-FirefoxProfile -UserPath $u) {
            $total = 0L
            foreach ($c in @('cache2', 'startupCache')) {
                $r = Remove-FolderContent -Path (Join-Path $p.Cache $c)
                $total += $r.Freed
            }
            if ($total -gt 0) { Write-Log ('  Firefox ({0}): {1}' -f (Split-Path $u -Leaf), (Format-Size $total)) 'OK' }
        }
    }
}

Register-CleanModule -Name 'CrashDumps' -Title 'Crash dumps e relatórios de erro (WER)' -Risk Low -MinMode Safe -Run {
    $targets = @(
        (Join-Path $env:WINDIR 'Minidump'),
        (Join-Path $env:WINDIR 'LiveKernelReports'),
        (Join-Path $env:ProgramData 'Microsoft\Windows\WER\ReportArchive'),
        (Join-Path $env:ProgramData 'Microsoft\Windows\WER\ReportQueue'),
        (Join-Path $env:ProgramData 'Microsoft\Windows\WER\Temp')
    )
    foreach ($u in Get-UserProfilePath) {
        $targets += (Join-Path $u 'AppData\Local\CrashDumps')
        $targets += (Join-Path $u 'AppData\Local\Microsoft\Windows\WER')
    }
    foreach ($t in $targets) {
        $r = Remove-FolderContent -Path $t
        if ($r.Freed -gt 0) { Write-FolderResult -Label $t -Result $r }
    }
    $r = Remove-FileSafe -Path (Join-Path $env:WINDIR 'MEMORY.DMP')
    if ($r.Freed -gt 0) { Write-FolderResult -Label 'MEMORY.DMP' -Result $r }
}

Register-CleanModule -Name 'Thumbnails' -Title 'Cache de miniaturas e ícones' -Risk Low -MinMode Safe -Run {
    foreach ($u in Get-UserProfilePath) {
        $dir = Join-Path $u 'AppData\Local\Microsoft\Windows\Explorer'
        if (-not (Test-Path -LiteralPath $dir)) { continue }
        $total = 0L
        foreach ($f in (Get-ChildItem -LiteralPath $dir -File -Force -ErrorAction SilentlyContinue |
                    Where-Object { $_.Name -match '^(thumbcache|iconcache)_.*\.db$' })) {
            $r = Remove-FileSafe -Path $f.FullName
            $total += $r.Freed
        }
        Write-Log ('  {0}: {1}' -f (Split-Path $u -Leaf), (Format-Size $total)) 'OK'
    }
    if ($script:ModuleLocked -gt 0) {
        Write-Log '  Arquivos em uso pelo Explorer serão recriados/limpos após novo logon.' 'INFO'
    }
}

Register-CleanModule -Name 'WindowsUpdateCache' -Title 'Cache de download do Windows Update' -Risk Low -MinMode Safe -Run {
    $services = 'wuauserv', 'bits'
    $wasRunning = @()
    foreach ($s in $services) {
        $svc = Get-Service -Name $s -ErrorAction SilentlyContinue
        if ($svc -and $svc.Status -eq 'Running') {
            $wasRunning += $s
            if (-not $script:Cfg.DryRun) { Stop-Service -Name $s -Force -ErrorAction SilentlyContinue }
        }
    }
    try {
        $r = Remove-FolderContent -Path (Join-Path $env:WINDIR 'SoftwareDistribution\Download')
        Write-FolderResult -Label 'SoftwareDistribution\Download' -Result $r
    } finally {
        foreach ($s in $wasRunning) {
            if (-not $script:Cfg.DryRun) { Start-Service -Name $s -ErrorAction SilentlyContinue }
        }
    }
}

Register-CleanModule -Name 'DeliveryOptimization' -Title 'Cache de Otimização de Entrega' -Risk Low -MinMode Safe -Run {
    $cache = Join-Path $env:WINDIR 'ServiceProfiles\NetworkService\AppData\Local\Microsoft\Windows\DeliveryOptimization\Cache'
    $before = Get-FolderSizeBytes -Path $cache
    if ($script:Cfg.DryRun) {
        $script:ModuleFreed += $before
        Write-Log ('  Seriam liberados: {0}' -f (Format-Size $before)) 'DRY'
        return
    }
    $done = $false
    if (Get-Command -Name 'Delete-DeliveryOptimizationCache' -ErrorAction SilentlyContinue) {
        try { Delete-DeliveryOptimizationCache -Force -ErrorAction Stop; $done = $true } catch { $null = $_ }
    }
    if (-not $done) {
        Stop-Service -Name DoSvc -Force -ErrorAction SilentlyContinue
        $null = Remove-FolderContent -Path $cache
        Start-Service -Name DoSvc -ErrorAction SilentlyContinue
    } else {
        $after = Get-FolderSizeBytes -Path $cache
        $script:ModuleFreed += [math]::Max(0, $before - $after)
    }
    Write-Log ('  Liberados: {0}' -f (Format-Size $script:ModuleFreed)) 'OK'
}

Register-CleanModule -Name 'DevCaches' -Title 'Caches de desenvolvimento (npm, pip, NuGet)' -Risk Low -MinMode Safe -Run {
    if (Get-Command -Name npm -ErrorAction SilentlyContinue) {
        $dir = (Invoke-Native -FilePath 'npm' -ArgumentList @('config', 'get', 'cache') -ReadOnly).Output | Select-Object -First 1
        $before = if ($dir -and (Test-Path -LiteralPath $dir)) { Get-FolderSizeBytes -Path $dir } else { 0L }
        $null = Invoke-Native -FilePath 'npm' -ArgumentList @('cache', 'clean', '--force')
        $after = if ($dir -and (Test-Path -LiteralPath $dir)) { Get-FolderSizeBytes -Path $dir } else { 0L }
        $freed = if ($script:Cfg.DryRun) { $before } else { [math]::Max(0, $before - $after) }
        $script:ModuleFreed += $freed
        Write-Log ('  npm: {0}' -f (Format-Size $freed)) 'OK'
    }
    if (Get-Command -Name pip -ErrorAction SilentlyContinue) {
        $dir = (Invoke-Native -FilePath 'pip' -ArgumentList @('cache', 'dir') -ReadOnly).Output | Select-Object -First 1
        $before = if ($dir -and (Test-Path -LiteralPath $dir)) { Get-FolderSizeBytes -Path $dir } else { 0L }
        $null = Invoke-Native -FilePath 'pip' -ArgumentList @('cache', 'purge')
        $after = if ($dir -and (Test-Path -LiteralPath $dir)) { Get-FolderSizeBytes -Path $dir } else { 0L }
        $freed = if ($script:Cfg.DryRun) { $before } else { [math]::Max(0, $before - $after) }
        $script:ModuleFreed += $freed
        Write-Log ('  pip: {0}' -f (Format-Size $freed)) 'OK'
    }
    if (Get-Command -Name dotnet -ErrorAction SilentlyContinue) {
        $nuget = Join-Path $env:LOCALAPPDATA 'NuGet\v3-cache'
        $before = Get-FolderSizeBytes -Path $nuget
        $null = Invoke-Native -FilePath 'dotnet' -ArgumentList @('nuget', 'locals', 'all', '--clear')
        $after = Get-FolderSizeBytes -Path $nuget
        $freed = if ($script:Cfg.DryRun) { $before } else { [math]::Max(0, $before - $after) }
        $script:ModuleFreed += $freed
        Write-Log ('  NuGet: {0}' -f (Format-Size $freed)) 'OK'
    }
} -Test {
    [bool](Get-Command npm, pip, dotnet -ErrorAction SilentlyContinue)
}

Register-CleanModule -Name 'DnsCache' -Title 'Cache DNS' -Risk Low -MinMode Safe -Run {
    $null = Invoke-Native -FilePath 'ipconfig' -ArgumentList @('/flushdns')
}

#endregion

#region ---------- Módulos: STANDARD (pedem confirmação) ----------

Register-CleanModule -Name 'RecycleBin' -Title 'Esvaziar a Lixeira' -Risk Medium -MinMode Standard `
    -Warning 'Os arquivos da Lixeira serão removidos permanentemente.' -Run {
    $bin = Join-Path $env:SystemDrive '$Recycle.Bin'
    $size = Get-FolderSizeBytes -Path $bin
    if ($script:Cfg.DryRun) {
        $script:ModuleFreed += $size
        Write-Log ('  Seriam liberados: {0}' -f (Format-Size $size)) 'DRY'
        return
    }
    try {
        Clear-RecycleBin -Force -ErrorAction Stop
        $script:ModuleFreed += $size
        Write-Log ('  Lixeira esvaziada: {0}' -f (Format-Size $size)) 'OK'
    } catch {
        Write-Log '  Lixeira já estava vazia ou inacessível.' 'INFO'
    }
}

Register-CleanModule -Name 'BrowserHistory' -Title 'Histórico de navegação (Chrome, Edge, Brave, Vivaldi, Opera)' -Risk Medium -MinMode Standard `
    -Warning 'Remove histórico e sites mais visitados. Favoritos, senhas, cookies e autopreenchimento NÃO são tocados.' -Run {
    Initialize-BrowserState
    $files = @('History', 'History-journal', 'Visited Links', 'Top Sites', 'Top Sites-journal', 'Network Action Predictor')
    foreach ($u in Get-UserProfilePath) {
        foreach ($p in Get-ChromiumProfile -UserPath $u) {
            $total = 0L
            foreach ($f in $files) {
                $r = Remove-FileSafe -Path (Join-Path $p.Data $f)
                $total += $r.Freed
            }
            Write-Log ('  {0} ({1}/{2}): histórico removido ({3})' -f $p.Browser, (Split-Path $u -Leaf), (Split-Path $p.Data -Leaf), (Format-Size $total)) 'OK'
        }
    }
    Write-Log '  Firefox: o histórico fica no mesmo banco dos favoritos (places.sqlite); limpe pelo próprio navegador.' 'INFO'
}

Register-CleanModule -Name 'Docker' -Title 'Docker: remover imagens, containers e cache de build não utilizados' -Risk Medium -MinMode Standard `
    -Warning 'Remove TODAS as imagens sem container associado e containers parados (volumes são preservados).' -Run {
    $r = Invoke-Native -FilePath 'docker' -ArgumentList @('system', 'prune', '-af')
    $r.Output | Where-Object { $_ -match 'reclaimed|recuperado' } | ForEach-Object { Write-Log "  $_" 'OK' }
    $r = Invoke-Native -FilePath 'docker' -ArgumentList @('builder', 'prune', '-af')
    $r.Output | Where-Object { $_ -match 'reclaimed|recuperado' } | ForEach-Object { Write-Log "  $_" 'OK' }
} -Test {
    if (-not (Get-Command -Name docker -ErrorAction SilentlyContinue)) { return $false }
    (Invoke-Native -FilePath 'docker' -ArgumentList @('info') -ReadOnly).ExitCode -eq 0
}

function Get-WslDisk {
    <# Localiza discos virtuais do WSL (distros registradas, Store e Docker Desktop). #>
    [CmdletBinding()]
    param()
    $found = New-Object 'System.Collections.Generic.List[string]'
    $lxss = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Lxss'
    foreach ($k in (Get-ChildItem -LiteralPath $lxss -ErrorAction SilentlyContinue)) {
        $base = (Get-ItemProperty -LiteralPath $k.PSPath -ErrorAction SilentlyContinue).BasePath
        if ($base) {
            $base = $base -replace '^\\\\\?\\', ''
            $vhdx = Join-Path $base 'ext4.vhdx'
            if (Test-Path -LiteralPath $vhdx) { $found.Add($vhdx) }
        }
    }
    $docker = Join-Path $env:LOCALAPPDATA 'Docker\wsl'
    if (Test-Path -LiteralPath $docker) {
        foreach ($f in (Get-ChildItem -LiteralPath $docker -Filter '*.vhdx' -Recurse -File -ErrorAction SilentlyContinue)) { $found.Add($f.FullName) }
    }
    return @($found | Select-Object -Unique)
}

Register-CleanModule -Name 'Wsl' -Title 'Compactar discos virtuais do WSL (.vhdx)' -Risk Medium -MinMode Standard `
    -Warning 'O WSL será desligado (wsl --shutdown). Processos dentro das distros serão encerrados.' -Run {
    $null = Invoke-Native -FilePath 'wsl' -ArgumentList @('--shutdown')
    if (-not $script:Cfg.DryRun) { Start-Sleep -Seconds 3 }
    foreach ($disk in Get-WslDisk) {
        $before = (Get-Item -LiteralPath $disk -Force).Length
        Write-Log ('  Compactando {0} ({1})' -f $disk, (Format-Size $before)) 'CMD'
        if ($script:Cfg.DryRun) { Write-Log '  Executaria: diskpart compact vdisk' 'DRY'; continue }
        $script = Join-Path ([IO.Path]::GetTempPath()) ('CleanTool-diskpart-{0}.txt' -f [guid]::NewGuid().ToString('N'))
        try {
            Set-Content -LiteralPath $script -Encoding ASCII -Value @(
                "select vdisk file=`"$disk`"", 'attach vdisk readonly', 'compact vdisk', 'detach vdisk', 'exit')
            $null = Invoke-Native -FilePath 'diskpart' -ArgumentList @('/s', $script)
        } finally { Remove-Item -LiteralPath $script -Force -ErrorAction SilentlyContinue }
        $after = (Get-Item -LiteralPath $disk -Force).Length
        $freed = [math]::Max(0, $before - $after)
        $script:ModuleFreed += $freed
        Write-Log ('  Liberados: {0}' -f (Format-Size $freed)) 'OK'
    }
} -Test { (Get-WslDisk).Count -gt 0 }

Register-CleanModule -Name 'WindowsOld' -Title 'Remover Windows.old' -Risk Medium -MinMode Standard `
    -Warning 'Remover impede voltar para a versão anterior do Windows.' -Run {
    $old = Join-Path $env:SystemDrive 'Windows.old'
    $size = Get-FolderSizeBytes -Path $old
    Write-Log ('  Windows.old: {0}' -f (Format-Size $size)) 'INFO'
    if ($script:Cfg.DryRun) { $script:ModuleFreed += $size; Write-Log '  Executaria: takeown + icacls + rd /s /q' 'DRY'; return }

    # takeown /d aceita a letra "sim" do idioma do Windows (Y, S, J, O...).
    foreach ($yesLetter in @('Y', 'S', 'J', 'O')) {
        $r = Invoke-Native -FilePath 'takeown' -ArgumentList @('/f', $old, '/r', '/d', $yesLetter)
        if ($r.ExitCode -eq 0) { break }
    }
    # SID S-1-5-32-544 = Administradores (independe do idioma).
    $null = Invoke-Native -FilePath 'icacls' -ArgumentList @($old, '/grant', '*S-1-5-32-544:F', '/t', '/c', '/q')
    $null = Invoke-Native -FilePath 'cmd.exe' -ArgumentList @('/c', 'rd', '/s', '/q', $old)
    $left = if (Test-Path -LiteralPath $old) { Get-FolderSizeBytes -Path $old } else { 0L }
    $script:ModuleFreed += [math]::Max(0, $size - $left)
    Write-Log ('  Liberados: {0}' -f (Format-Size $script:ModuleFreed)) 'OK'
} -Test { Test-Path -LiteralPath (Join-Path $env:SystemDrive 'Windows.old') }

Register-CleanModule -Name 'RestorePoints' -Title 'Pontos de restauração com mais de 30 dias' -Risk Medium -MinMode Standard `
    -Warning 'Remove também as cópias de "versões anteriores" associadas a esses pontos.' -Run {
    $cutoff = (Get-Date).AddDays(-30)
    $old = @(Get-CimInstance -ClassName Win32_ShadowCopy -ErrorAction SilentlyContinue |
            Where-Object { $_.ClientAccessible -and $_.InstallDate -lt $cutoff })
    foreach ($s in $old) {
        Write-Log ('  Ponto de {0:dd/MM/yyyy}' -f $s.InstallDate) 'CMD'
        if (-not $script:Cfg.DryRun) { Remove-CimInstance -InputObject $s -ErrorAction SilentlyContinue }
    }
    Write-Log ('  {0} ponto(s) {1}' -f $old.Count, $(if ($script:Cfg.DryRun) { 'seriam removidos' } else { 'removido(s)' })) 'OK'
} -Test {
    $cutoff = (Get-Date).AddDays(-30)
    @(Get-CimInstance -ClassName Win32_ShadowCopy -ErrorAction SilentlyContinue |
            Where-Object { $_.ClientAccessible -and $_.InstallDate -lt $cutoff }).Count -gt 0
}

#endregion

#region ---------- Módulos: DEEP ----------

Register-CleanModule -Name 'BrowserPasswords' -Title 'Remover senhas salvas dos navegadores' -Risk High -MinMode Deep `
    -Warning 'ATENÇÃO: apaga TODAS as senhas salvas (Chrome, Edge, Brave, Vivaldi, Opera, Firefox). Um backup protegido é criado.' -Run {
    Initialize-BrowserState
    $backup = Join-Path $env:ProgramData ('Clean\Backups\Senhas_{0:yyyyMMdd_HHmmss}' -f (Get-Date))
    if (-not $script:Cfg.DryRun) {
        New-Item -ItemType Directory -Path $backup -Force | Out-Null
        # Somente SYSTEM e Administradores (SIDs, independentes de idioma).
        $acl = Invoke-Native -FilePath 'icacls' -ArgumentList @($backup, '/inheritance:r', '/grant:r', '*S-1-5-18:(OI)(CI)F', '*S-1-5-32-544:(OI)(CI)F')
        if ($acl.ExitCode -ne 0) {
            Remove-Item -LiteralPath $backup -Recurse -Force -ErrorAction SilentlyContinue
            throw 'Não foi possível restringir o acesso à pasta de backup. Abortado para não expor as senhas.'
        }
    }
    Write-Log "  Backup (acesso restrito): $backup" 'INFO'
    foreach ($u in Get-UserProfilePath) {
        $name = Split-Path $u -Leaf
        foreach ($p in Get-ChromiumProfile -UserPath $u) {
            foreach ($f in @('Login Data', 'Login Data-journal', 'Login Data For Account', 'Login Data For Account-journal')) {
                $src = Join-Path $p.Data $f
                if (-not (Test-Path -LiteralPath $src)) { continue }
                $tag = '{0}_{1}_{2}_{3}' -f $name, $p.Browser, (Split-Path $p.Data -Leaf), $f
                if (-not $script:Cfg.DryRun) { Copy-Item -LiteralPath $src -Destination (Join-Path $backup ($tag -replace '\s', '_')) -Force -ErrorAction SilentlyContinue }
                $null = Remove-FileSafe -Path $src
            }
            Write-Log ('  {0} ({1}): senhas removidas' -f $p.Browser, $name) 'OK'
        }
        foreach ($p in Get-FirefoxProfile -UserPath $u) {
            foreach ($f in @('logins.json', 'key4.db')) {
                $src = Join-Path $p.Data $f
                if (-not (Test-Path -LiteralPath $src)) { continue }
                if (-not $script:Cfg.DryRun) { Copy-Item -LiteralPath $src -Destination (Join-Path $backup ('{0}_Firefox_{1}_{2}' -f $name, (Split-Path $p.Data -Leaf), $f)) -Force -ErrorAction SilentlyContinue }
                $null = Remove-FileSafe -Path $src
            }
            Write-Log ('  Firefox ({0}): senhas removidas' -f $name) 'OK'
        }
    }
    $hasBackup = (Test-Path -LiteralPath $backup) -and (@(Get-ChildItem -LiteralPath $backup -Force -ErrorAction SilentlyContinue).Count -gt 0)
    if ($hasBackup) {
        Write-Log "  Apague o backup quando não precisar mais dele: $backup" 'WARN'
    } elseif (-not $script:Cfg.DryRun) {
        Remove-Item -LiteralPath $backup -Recurse -Force -ErrorAction SilentlyContinue
        Write-Log '  Nenhuma senha salva encontrada.' 'INFO'
    }
}

Register-CleanModule -Name 'Spooler' -Title 'Fila de impressão' -Risk Medium -MinMode Deep `
    -Warning 'Trabalhos de impressão pendentes serão cancelados.' -Run {
    $dir = Join-Path $env:WINDIR 'System32\spool\PRINTERS'
    $wasRunning = (Get-Service -Name Spooler -ErrorAction SilentlyContinue).Status -eq 'Running'
    if ($wasRunning -and -not $script:Cfg.DryRun) { Stop-Service -Name Spooler -Force -ErrorAction SilentlyContinue }
    try {
        $r = Remove-FolderContent -Path $dir
        Write-FolderResult -Label 'Fila de impressão' -Result $r
    } finally {
        if ($wasRunning -and -not $script:Cfg.DryRun) { Start-Service -Name Spooler -ErrorAction SilentlyContinue }
    }
} -Test { (Get-FolderSizeBytes -Path (Join-Path $env:WINDIR 'System32\spool\PRINTERS')) -gt 0 }

Register-CleanModule -Name 'Hibernation' -Title 'Desativar hibernação (remove hiberfil.sys)' -Risk Medium -MinMode Deep `
    -Warning 'Também desativa a Inicialização Rápida. Reative com: powercfg /hibernate on' -Run {
    $file = Join-Path $env:SystemDrive 'hiberfil.sys'
    $size = if (Test-Path -LiteralPath $file) { (Get-Item -LiteralPath $file -Force).Length } else { 0L }
    $null = Invoke-Native -FilePath 'powercfg.exe' -ArgumentList @('/hibernate', 'off')
    $script:ModuleFreed += $size
    Write-Log ('  hiberfil.sys: {0}' -f (Format-Size $size)) 'OK'
} -Test {
    $v = (Get-ItemProperty -LiteralPath 'HKLM:\SYSTEM\CurrentControlSet\Control\Power' -Name 'HibernateEnabled' -ErrorAction SilentlyContinue).HibernateEnabled
    $v -eq 1
}

function Test-CopilotDisabled {
    [CmdletBinding()]
    param()
    $hklm = (Get-ItemProperty -LiteralPath 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsCopilot' -Name 'TurnOffWindowsCopilot' -ErrorAction SilentlyContinue).TurnOffWindowsCopilot
    $hkcu = (Get-ItemProperty -LiteralPath 'HKCU:\Software\Policies\Microsoft\Windows\WindowsCopilot' -Name 'TurnOffWindowsCopilot' -ErrorAction SilentlyContinue).TurnOffWindowsCopilot
    $pkgs = @()
    foreach ($n in @('Microsoft.Windows.Ai.Copilot.Provider', 'Microsoft.Windows.Copilot', 'Microsoft.Copilot')) {
        $pkgs += @(Get-AppxPackage -AllUsers -Name $n -ErrorAction SilentlyContinue)
    }
    return (($hklm -eq 1) -and ($hkcu -eq 1) -and ($pkgs.Count -eq 0))
}

Register-CleanModule -Name 'Copilot' -Title 'Desativar o Microsoft Copilot' -Risk Medium -MinMode Deep `
    -Warning 'Remove os pacotes do Copilot e aplica políticas de bloqueio. O efeito varia conforme a versão do Windows.' -Run {
    foreach ($pkgName in @('Microsoft.Windows.Ai.Copilot.Provider', 'Microsoft.Windows.Copilot', 'Microsoft.Copilot')) {
        foreach ($pkg in @(Get-AppxPackage -AllUsers -Name $pkgName -ErrorAction SilentlyContinue)) {
            Write-Log "  Removendo pacote $pkgName" 'CMD'
            if (-not $script:Cfg.DryRun) { Remove-AppxPackage -Package $pkg.PackageFullName -AllUsers -ErrorAction SilentlyContinue }
        }
        foreach ($prov in @(Get-AppxProvisionedPackage -Online -ErrorAction SilentlyContinue | Where-Object { $_.DisplayName -eq $pkgName })) {
            if (-not $script:Cfg.DryRun) { Remove-AppxProvisionedPackage -Online -PackageName $prov.PackageName -ErrorAction SilentlyContinue | Out-Null }
        }
    }
    $policies = @(
        @{ Path = 'HKCU:\Software\Policies\Microsoft\Windows\WindowsCopilot'; Name = 'TurnOffWindowsCopilot' },
        @{ Path = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsCopilot'; Name = 'TurnOffWindowsCopilot' },
        @{ Path = 'HKLM:\SOFTWARE\Policies\Microsoft\Edge'; Name = 'HubsSidebarEnabled' }
    )
    foreach ($p in $policies) {
        Write-Log ('  Política {0}\{1} = 1/0' -f $p.Path, $p.Name) 'CMD'
        if ($script:Cfg.DryRun) { continue }
        if (-not (Test-Path -LiteralPath $p.Path)) { New-Item -Path $p.Path -Force | Out-Null }
        $value = if ($p.Name -eq 'HubsSidebarEnabled') { 0 } else { 1 }
        Set-ItemProperty -LiteralPath $p.Path -Name $p.Name -Value $value -Type DWord -Force
    }
    foreach ($taskPath in @('\Microsoft\Windows\Copilot\', '\Microsoft\Windows\WindowsAI\')) {
        foreach ($t in @(Get-ScheduledTask -TaskPath "$taskPath*" -ErrorAction SilentlyContinue)) {
            Write-Log "  Desabilitando tarefa $($t.TaskName)" 'CMD'
            if (-not $script:Cfg.DryRun) { Disable-ScheduledTask -TaskName $t.TaskName -TaskPath $t.TaskPath -ErrorAction SilentlyContinue | Out-Null }
        }
    }
    $svc = Get-Service -Name 'CopilotElevationService' -ErrorAction SilentlyContinue
    if ($svc -and -not $script:Cfg.DryRun) {
        Stop-Service -Name $svc.Name -Force -ErrorAction SilentlyContinue
        Set-Service -Name $svc.Name -StartupType Disabled -ErrorAction SilentlyContinue
    }
    $script:RebootRecommended = $true
} -Test { -not (Test-CopilotDisabled) }

Register-CleanModule -Name 'EventLogs' -Title 'Limpar logs de eventos do Windows' -Risk Medium -MinMode Deep `
    -Warning 'Apaga o histórico de auditoria (inclusive Segurança). Dificulta diagnósticos e investigações futuras.' -Run {
    $logs = @((& wevtutil.exe el 2>$null))
    $count = 0
    foreach ($l in $logs) {
        if ($script:Cfg.DryRun) { $count++; continue }
        & wevtutil.exe cl $l 2>$null
        if ($LASTEXITCODE -eq 0) { $count++ }
    }
    Write-Log ('  {0} log(s) {1}' -f $count, $(if ($script:Cfg.DryRun) { 'seriam limpos' } else { 'limpo(s)' })) 'OK'
}

Register-CleanModule -Name 'Prefetch' -Title 'Limpar Prefetch' -Risk Medium -MinMode Deep `
    -Warning 'O Windows recria o Prefetch; os primeiros aplicativos abertos podem iniciar um pouco mais devagar.' -Run {
    $r = Remove-FolderContent -Path (Join-Path $env:WINDIR 'Prefetch')
    Write-FolderResult -Label 'Prefetch' -Result $r
}

Register-CleanModule -Name 'Dism' -Title 'Reparar imagem do Windows (DISM /RestoreHealth)' -Risk Low -MinMode Deep -Slow -Run {
    $code = Invoke-NativeLive -FilePath 'DISM.exe' -ArgumentList @('/Online', '/Cleanup-Image', '/RestoreHealth')
    $level = if ($code -eq 0) { 'OK' } else { 'WARN' }
    Write-Log "  DISM finalizado (código $code)" $level
}

Register-CleanModule -Name 'Sfc' -Title 'Verificar arquivos do sistema (SFC /scannow)' -Risk Low -MinMode Deep -Slow -Run {
    $code = Invoke-NativeLive -FilePath 'sfc.exe' -ArgumentList @('/scannow')
    $level = if ($code -eq 0) { 'OK' } else { 'WARN' }
    Write-Log "  SFC finalizado (código $code)" $level
}

Register-CleanModule -Name 'ComponentCleanup' -Title 'Limpeza do Component Store (WinSxS)' -Risk Medium -MinMode Deep -Slow `
    -Warning 'Operação segura e suportada pela Microsoft; pode levar vários minutos.' -Run {
    $null = Invoke-NativeLive -FilePath 'DISM.exe' -ArgumentList @('/Online', '/Cleanup-Image', '/AnalyzeComponentStore')
    $null = Invoke-NativeLive -FilePath 'DISM.exe' -ArgumentList @('/Online', '/Cleanup-Image', '/StartComponentCleanup')
}

Register-CleanModule -Name 'ResetBase' -Title 'WinSxS /ResetBase (irreversível)' -Risk High -MinMode Deep -Slow `
    -Warning 'Remove TODAS as versões antigas de componentes (2-10 GB), mas IMPEDE desinstalar atualizações já instaladas.' -Run {
    $null = Invoke-NativeLive -FilePath 'DISM.exe' -ArgumentList @('/Online', '/Cleanup-Image', '/StartComponentCleanup', '/ResetBase')
}

Register-CleanModule -Name 'WindowsUpdate' -Title 'Buscar e instalar atualizações do Windows' -Risk Medium -MinMode Deep `
    -Warning 'Pode baixar e instalar atualizações e exigir reinicialização.' -Run {
    $uso = Get-Command -Name UsoClient.exe -ErrorAction SilentlyContinue
    if (-not $uso) { Write-Log '  UsoClient não encontrado neste Windows.' 'WARN'; return }
    foreach ($step in @('StartScan', 'StartDownload', 'StartInstall')) {
        $null = Invoke-NativeLive -FilePath $uso.Source -ArgumentList @($step)
        if (-not $script:Cfg.DryRun) { Start-Sleep -Seconds 3 }
    }
    $script:RebootRecommended = $true
}

Register-CleanModule -Name 'Defender' -Title 'Windows Defender: atualizar definições e varredura completa' -Risk Low -MinMode Deep -Slow -Run {
    if ($script:Cfg.DryRun) { Write-Log '  Executaria: Update-MpSignature + Start-MpScan -ScanType FullScan' 'DRY'; return }
    Write-Log '  Atualizando definições...' 'CMD'
    Update-MpSignature -ErrorAction Stop
    Write-Log '  Varredura completa em andamento (pode demorar bastante)...' 'CMD'
    Start-MpScan -ScanType FullScan -ErrorAction Stop
    Write-Log '  Varredura concluída.' 'OK'
} -Test {
    $s = Get-MpComputerStatus -ErrorAction SilentlyContinue
    [bool]($s -and $s.AMServiceEnabled)
}

Register-CleanModule -Name 'NetworkReset' -Title 'Resetar pilha de rede (Winsock e TCP/IP)' -Risk Medium -MinMode Deep `
    -Warning 'Pode remover configurações personalizadas de rede/VPN. Exige reinicialização.' -Run {
    $null = Invoke-Native -FilePath 'ipconfig' -ArgumentList @('/registerdns')
    $null = Invoke-Native -FilePath 'netsh' -ArgumentList @('winsock', 'reset')
    $null = Invoke-Native -FilePath 'netsh' -ArgumentList @('int', 'ip', 'reset')
    $script:RebootRecommended = $true
}

#endregion

#region ---------- Orquestração ----------

function Test-Admin {
    [CmdletBinding()]
    param()
    $id = [Security.Principal.WindowsIdentity]::GetCurrent()
    return (New-Object Security.Principal.WindowsPrincipal $id).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

function ConvertTo-ArgumentList {
    <# Reconstrói a linha de comando a partir de $PSBoundParameters (para reexecução elevada). #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][System.Collections.IDictionary]$BoundParameter)
    $out = New-Object 'System.Collections.Generic.List[string]'
    foreach ($key in $BoundParameter.Keys) {
        if ($key -eq 'ElevatedChild') { continue }
        $value = $BoundParameter[$key]
        if ($value -is [switch]) {
            if ($value.IsPresent) { $out.Add("-$key") }
        } elseif ($value -is [array]) {
            $out.Add("-$key"); $out.Add('"' + (($value | ForEach-Object { "$_" }) -join ',') + '"')
        } else {
            $out.Add("-$key"); $out.Add('"' + "$value" + '"')
        }
    }
    return , $out.ToArray()
}

function Split-NameList {
    [CmdletBinding()]
    param([string[]]$Value)
    if (-not $Value) { return @() }
    return @($Value | ForEach-Object { $_ -split ',' } | ForEach-Object { $_.Trim() } | Where-Object { $_ })
}

function Show-ModuleList {
    [CmdletBinding()]
    param()
    Write-Host ''
    Write-Host ('Clean v{0} - módulos disponíveis' -f $script:Version) -ForegroundColor Green
    Write-Host ''
    $script:Registry | ForEach-Object {
        [pscustomobject]@{
            Nome   = $_.Name
            Modo   = $_.MinMode
            Risco  = $_.Risk
            Lento  = if ($_.Slow) { 'sim' } else { '' }
            Titulo = $_.Title
        }
    } | Format-Table -AutoSize | Out-String -Width 160 | Write-Host
    Write-Host 'Safe = só Low | Standard = Safe + confirmações | Deep = Standard + manutenção pesada' -ForegroundColor DarkGray
}

function New-SafetyRestorePoint {
    [CmdletBinding()]
    param()
    Write-Log 'Criando ponto de restauração do sistema...' 'CMD'
    try {
        Checkpoint-Computer -Description ('Clean v{0}' -f $script:Version) -RestorePointType MODIFY_SETTINGS -ErrorAction Stop
        Write-Log 'Ponto de restauração criado.' 'OK'
    } catch {
        Write-Log ('Não foi possível criar ponto de restauração (o Windows limita a 1 a cada 24h, ou a proteção está desativada): {0}' -f $_.Exception.Message) 'WARN'
    }
}

function Initialize-Logging {
    [CmdletBinding()]
    param([string]$Directory)
    if (-not $Directory) { $Directory = Join-Path $env:ProgramData 'Clean\logs' }
    try {
        New-Item -ItemType Directory -Path $Directory -Force -ErrorAction Stop | Out-Null
        $script:Cfg.LogFile = Join-Path $Directory ('clean-{0:yyyyMMdd-HHmmss}.log' -f (Get-Date))
        Get-ChildItem -LiteralPath $Directory -Filter 'clean-*.log' -File -ErrorAction SilentlyContinue |
            Sort-Object LastWriteTime -Descending | Select-Object -Skip 20 |
            Remove-Item -Force -ErrorAction SilentlyContinue
    } catch {
        $script:Cfg.LogFile = $null
    }
}

function Write-Banner {
    [CmdletBinding()]
    param()
    Write-Host ''
    Write-Host '  ==============================================' -ForegroundColor Green
    Write-Host ('    CLEAN v{0}  |  Limpeza profunda p/ Windows' -f $script:Version) -ForegroundColor Green
    Write-Host '    By Kildery' -ForegroundColor Green
    Write-Host '  ==============================================' -ForegroundColor Green
    Write-Host ''
}

function Write-Summary {
    [CmdletBinding()]
    param([long]$FreeBefore, [long]$FreeAfter, [TimeSpan]$Elapsed)
    Write-Host ''
    Write-Host '  ==============================================' -ForegroundColor Green
    Write-Host '                    RESUMO' -ForegroundColor Green
    Write-Host '  ==============================================' -ForegroundColor Green
    $table = $script:Results | Select-Object `
    @{ n = 'Módulo'; e = { $_.Name } },
    @{ n = 'Status'; e = { $_.Status } },
    @{ n = 'Liberado'; e = { Format-Size $_.Freed } },
    @{ n = 'Tempo'; e = { '{0:mm\:ss}' -f $_.Duration } } | Format-Table -AutoSize | Out-String -Width 160
    Write-Host $table
    Write-LogFile -Line $table

    $sum = 0L
    foreach ($r in $script:Results) { $sum += $r.Freed }
    $delta = [math]::Max(0, $FreeAfter - $FreeBefore)
    $prefix = if ($script:Cfg.DryRun) { 'SIMULAÇÃO - ' } else { '' }
    $level = if ($script:Cfg.DryRun) { 'DRY' } else { 'OK' }
    Write-Log ('{0}Estimado pelos módulos : {1}' -f $prefix, (Format-Size $sum)) $level
    if (-not $script:Cfg.DryRun) {
        Write-Log ('Variação real de espaço livre em {0}: {1}' -f $env:SystemDrive, (Format-Size $delta)) $level
    }
    $locked = ($script:Results | Where-Object { $_.Status -eq 'Falha' } | Measure-Object).Count
    if ($locked -gt 0) { Write-Log "$locked módulo(s) falharam. Veja o log." 'WARN' }
    Write-Log ('Duração total: {0:hh\:mm\:ss}' -f $Elapsed) 'INFO'
    if ($script:Cfg.LogFile) { Write-Log "Log: $($script:Cfg.LogFile)" 'INFO' }
}

function Invoke-CleanMain {
    [CmdletBinding()]
    param([Parameter(Mandatory)][System.Collections.IDictionary]$BoundParameter)

    $p = $BoundParameter
    $modeValue = if ($p.ContainsKey('Mode')) { $p['Mode'] } else { 'Standard' }
    Set-CleanConfig -Mode $modeValue `
        -DryRun ([bool]($p['DryRun'])) -Yes ([bool]($p['Yes'])) -CloseApps ([bool]($p['CloseApps'])) `
        -Only (Split-NameList $p['Only']) -Skip (Split-NameList $p['Skip'])

    if ($p['List']) { Show-ModuleList; return 0 }

    if ($env:OS -ne 'Windows_NT') {
        Write-Host 'Clean só funciona no Windows.' -ForegroundColor Red
        return 3
    }
    if ([Environment]::OSVersion.Version.Major -lt 10) {
        Write-Host 'Clean requer Windows 10 ou superior.' -ForegroundColor Red
        return 3
    }

    if (-not (Test-Admin)) {
        if (-not $PSCommandPath) {
            Write-Host 'Execute em um PowerShell como Administrador, ou use o comando de instalação oficial (get.ps1).' -ForegroundColor Red
            return 2
        }
        Write-Host 'Solicitando privilégios de administrador...' -ForegroundColor Yellow
        try {
            $exe = (Get-Process -Id $PID).Path
            $argList = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', ('"{0}"' -f $PSCommandPath)) +
            (ConvertTo-ArgumentList -BoundParameter $p) + @('-ElevatedChild')
            $proc = Start-Process -FilePath $exe -ArgumentList $argList -Verb RunAs -Wait -PassThru -ErrorAction Stop
            return $proc.ExitCode
        } catch {
            Write-Host 'Elevação cancelada ou negada.' -ForegroundColor Red
            return 2
        }
    }

    $created = $false
    $mutex = New-Object System.Threading.Mutex($true, 'Global\Clean-Tool-Mutex', [ref]$created)
    if (-not $created) {
        Write-Host 'Outra instância do Clean já está em execução.' -ForegroundColor Red
        return 1
    }

    $oldEncoding = $null
    try {
        try { $oldEncoding = [Console]::OutputEncoding; [Console]::OutputEncoding = [System.Text.Encoding]::UTF8 } catch { $null = $_ }
        $host.UI.RawUI.WindowTitle = 'Clean v{0}' -f $script:Version

        Initialize-Logging -Directory $p['LogDir']
        Write-Banner
        $os = (Get-CimInstance -ClassName Win32_OperatingSystem -ErrorAction SilentlyContinue)
        Write-Log ('Sistema : {0} (build {1})' -f $os.Caption, $os.BuildNumber) 'INFO'
        Write-Log ('Modo    : {0}{1}' -f $script:Cfg.Mode, $(if ($script:Cfg.DryRun) { '  [SIMULAÇÃO: nada será alterado]' } else { '' })) 'INFO'

        $known = $script:Registry | Select-Object -ExpandProperty Name
        foreach ($n in (@($script:Cfg.Only) + @($script:Cfg.Skip))) {
            if ($known -notcontains $n) { Write-Log "Módulo desconhecido: '$n' (use -List)" 'WARN' }
        }

        $selected = @(Get-SelectedModule)
        if ($selected.Count -eq 0) { Write-Log 'Nenhum módulo selecionado.' 'WARN'; return 0 }

        $freeBefore = Get-SystemFreeBytes
        Write-Log ('Espaço livre em {0}: {1}' -f $env:SystemDrive, (Format-Size $freeBefore)) 'INFO'

        $needsRestorePoint = (@($selected | Where-Object { $_.Risk -ne 'Low' }).Count -gt 0)
        if ($needsRestorePoint -and -not $p['NoRestorePoint'] -and -not $script:Cfg.DryRun) { New-SafetyRestorePoint }

        $total = [System.Diagnostics.Stopwatch]::StartNew()
        foreach ($m in $selected) { Invoke-CleanModule -Module $m }
        $total.Stop()

        Write-Summary -FreeBefore $freeBefore -FreeAfter (Get-SystemFreeBytes) -Elapsed $total.Elapsed

        if ($script:RebootRecommended -and -not $script:Cfg.DryRun) {
            Write-Log 'Reinicialização recomendada para concluir algumas alterações.' 'WARN'
        }
        if (-not $script:Cfg.DryRun) {
            $doReboot = $false
            if ($p['Reboot']) { $doReboot = $true }
            elseif (-not $script:Cfg.Yes) { $doReboot = Confirm-Action -Prompt 'Reiniciar o computador agora?' -Risk Medium }
            if ($doReboot) {
                Write-Log 'Reiniciando em 15 segundos...' 'WARN'
                & shutdown.exe /r /t 15 /c 'Reinicialização pós-limpeza (Clean)'
            }
        }
        if ($p['ElevatedChild'] -and -not $script:Cfg.Yes) { [void](Read-Host 'Pressione Enter para fechar') }
        return 0
    } catch {
        Write-Log ('Erro fatal: {0}' -f $_.Exception.Message) 'ERR'
        if ($p['ElevatedChild'] -and -not $script:Cfg.Yes) { [void](Read-Host 'Pressione Enter para fechar') }
        return 1
    } finally {
        if ($oldEncoding) { try { [Console]::OutputEncoding = $oldEncoding } catch { $null = $_ } }
        try { $mutex.ReleaseMutex() } catch { $null = $_ }
        $mutex.Dispose()
    }
}

#endregion

# Quando o arquivo é "dot-sourced" (testes), apenas carrega as funções.
if ($MyInvocation.InvocationName -ne '.') {
    $exitCode = @(Invoke-CleanMain -BoundParameter $PSBoundParameters) | Select-Object -Last 1
    exit ([int]$exitCode)
}
