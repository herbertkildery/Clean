<#
.SYNOPSIS
    Instalador/launcher oficial do Clean. Baixa, verifica (SHA-256) e executa o Clean.ps1.

.DESCRIPTION
    Uso rapido (PowerShell):
        irm https://get.clean.win | iex

    Com parametros:
        & ([scriptblock]::Create((irm https://get.clean.win))) -Mode Safe -DryRun

    Nas versoes publicadas (GitHub Releases) este arquivo ja contem a tag e o hash SHA-256
    exatos do Clean.ps1 daquela versao. O download e abortado se o hash nao conferir.

    Este arquivo e propositalmente 100% ASCII para funcionar com "irm | iex" em qualquer
    versao do PowerShell, sem problemas de codificacao.
#>
# Tudo roda dentro de um scriptblock isolado: nada vaza para a sessao do usuario
# (importante com `irm | iex`, que executa no escopo atual).
& {
    [CmdletBinding()]
    param(
        [ValidateSet('Safe', 'Standard', 'Deep')]
        [string]$Mode,
        [string[]]$Only,
        [string[]]$Skip,
        [switch]$DryRun,
        [switch]$Yes,
        [switch]$CloseApps,
        [switch]$NoRestorePoint,
        [switch]$Reboot,
        [switch]$List,
        [string]$LogDir
    )

    $ErrorActionPreference = 'Stop'
    $ProgressPreference = 'SilentlyContinue'

    # --- Valores carimbados pelo workflow de release (nao edite manualmente) ---
    $Repo = 'herbertkildery/Clean'
    $Tag = '__CLEAN_TAG__'
    $ExpectedSha256 = '__CLEAN_SHA256__'
    # ---------------------------------------------------------------------------

    function Write-Step([string]$Text, [string]$Color = 'Cyan') { Write-Host "[Clean] $Text" -ForegroundColor $Color }

    if ($env:OS -ne 'Windows_NT') { Write-Step 'O Clean so funciona no Windows.' 'Red'; return }
    if ($PSVersionTable.PSVersion -lt [version]'5.1') { Write-Step 'Requer PowerShell 5.1 ou superior.' 'Red'; return }

    # TLS 1.2 (necessario no Windows PowerShell 5.1)
    try { [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12 } catch { $null = $_ }

    $isDev = $Tag -like '__*'
    if ($isDev) {
        $url = "https://raw.githubusercontent.com/$Repo/main/Clean.ps1"
        Write-Step 'Versao de desenvolvimento (branch main): SEM verificacao de integridade.' 'Yellow'
    } else {
        $url = "https://github.com/$Repo/releases/download/$Tag/Clean.ps1"
        Write-Step "Versao $Tag"
    }

    $workDir = Join-Path ([IO.Path]::GetTempPath()) ('CleanTool-' + [guid]::NewGuid().ToString('N'))
    $script = Join-Path $workDir 'Clean.ps1'
    $exitCode = 1

    try {
        New-Item -ItemType Directory -Path $workDir -Force | Out-Null
        Write-Step 'Baixando...'
        Invoke-WebRequest -Uri $url -OutFile $script -UseBasicParsing -Headers @{ 'User-Agent' = 'Clean-Bootstrap' }

        if (-not $isDev) {
            $actual = (Get-FileHash -LiteralPath $script -Algorithm SHA256).Hash
            if ($actual -ne $ExpectedSha256) {
                Write-Step 'FALHA DE INTEGRIDADE: o hash SHA-256 nao confere. Execucao abortada.' 'Red'
                Write-Step "  esperado: $ExpectedSha256" 'Red'
                Write-Step "  obtido  : $actual" 'Red'
                $exitCode = 4
                return
            }
            Write-Step 'Integridade verificada (SHA-256).' 'Green'
        }

        # Repassa os parametros recebidos ao Clean.ps1
        $forward = New-Object 'System.Collections.Generic.List[string]'
        foreach ($key in $PSBoundParameters.Keys) {
            $value = $PSBoundParameters[$key]
            if ($value -is [switch]) {
                if ($value.IsPresent) { $forward.Add("-$key") }
            } elseif ($value -is [array]) {
                $forward.Add("-$key"); $forward.Add('"' + (($value | ForEach-Object { "$_" }) -join ',') + '"')
            } else {
                $forward.Add("-$key"); $forward.Add('"' + "$value" + '"')
            }
        }

        # Sempre o Windows PowerShell 5.1 (melhor compatibilidade com Appx, Defender, DISM etc.)
        $psExe = Join-Path $env:WINDIR 'System32\WindowsPowerShell\v1.0\powershell.exe'
        if (-not (Test-Path -LiteralPath $psExe)) { $psExe = (Get-Process -Id $PID).Path }

        $argList = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', ('"{0}"' -f $script)) + $forward.ToArray()
        Write-Step 'Iniciando...'
        $proc = Start-Process -FilePath $psExe -ArgumentList $argList -Wait -PassThru -NoNewWindow
        $exitCode = $proc.ExitCode
    } catch {
        Write-Step ('Erro: ' + $_.Exception.Message) 'Red'
        $exitCode = 1
    } finally {
        Remove-Item -LiteralPath $workDir -Recurse -Force -ErrorAction SilentlyContinue
        # Em iex nao ha como "sair" com codigo; expomos em $LASTEXITCODE.
        $global:LASTEXITCODE = $exitCode
    }
} @args
