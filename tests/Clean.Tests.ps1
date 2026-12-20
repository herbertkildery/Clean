#Requires -Modules @{ ModuleName = 'Pester'; ModuleVersion = '5.0.0' }

BeforeAll {
    $script:Root = Split-Path -Parent $PSScriptRoot
    . (Join-Path $script:Root 'Clean.ps1')

    function New-TestTree {
        $base = Join-Path ([IO.Path]::GetTempPath()) ('clean-test-' + [guid]::NewGuid().ToString('N'))
        New-Item -ItemType Directory -Path (Join-Path $base 'sub\deep') -Force | Out-Null
        [IO.File]::WriteAllBytes((Join-Path $base 'a.tmp'), (New-Object byte[] 1000))
        [IO.File]::WriteAllBytes((Join-Path $base 'sub\b.tmp'), (New-Object byte[] 2000))
        [IO.File]::WriteAllBytes((Join-Path $base 'sub\deep\c.tmp'), (New-Object byte[] 3000))
        [IO.File]::WriteAllBytes((Join-Path $base 'keep-me.txt'), (New-Object byte[] 500))
        return $base
    }
}

Describe 'Arquivos do repositório' {
    It 'Clean.ps1 e get.ps1 não têm erros de sintaxe' {
        foreach ($f in 'Clean.ps1', 'get.ps1') {
            $errors = $null; $tokens = $null
            [void][System.Management.Automation.Language.Parser]::ParseFile((Join-Path $script:Root $f), [ref]$tokens, [ref]$errors)
            $errors.Count | Should -Be 0
        }
    }
    It 'get.ps1 contém apenas caracteres ASCII (seguro para irm | iex)' {
        $bytes = [IO.File]::ReadAllBytes((Join-Path $script:Root 'get.ps1'))
        ($bytes | Where-Object { $_ -gt 127 }).Count | Should -Be 0
    }
    It 'Clean.ps1 está em UTF-8 com BOM (necessário para PowerShell 5.1)' {
        $bytes = [IO.File]::ReadAllBytes((Join-Path $script:Root 'Clean.ps1'))
        ($bytes[0..2] -join ',') | Should -Be '239,187,191'
    }
}

Describe 'Format-Size' {
    It 'formata unidades' {
        Format-Size 512 | Should -Be '512 B'
        (Format-Size 2MB) | Should -Match '^2[.,]0 MB$'
        (Format-Size 3GB) | Should -Match '^3[.,]00 GB$'
    }
}

Describe 'Test-NameMatch' {
    It 'respeita curingas' {
        Test-NameMatch -Name 'CleanTool-123' -Pattern @('CleanTool-*') | Should -BeTrue
        Test-NameMatch -Name 'outra' -Pattern @('CleanTool-*') | Should -BeFalse
        Test-NameMatch -Name 'x' -Pattern @() | Should -BeFalse
    }
}

Describe 'Remove-FolderContent' {
    BeforeEach { Set-CleanConfig -DryRun $false; $script:tree = New-TestTree }
    AfterEach { Remove-Item -LiteralPath $script:tree -Recurse -Force -ErrorAction SilentlyContinue }

    It 'remove o conteúdo, preserva a raiz e soma os bytes' {
        $r = Remove-FolderContent -Path $script:tree
        $r.Freed | Should -Be 6500
        $r.Files | Should -Be 4
        $script:tree | Should -Exist
        @(Get-ChildItem -LiteralPath $script:tree -Force).Count | Should -Be 0
    }
    It 'não apaga nada em DryRun, mas informa o tamanho' {
        Set-CleanConfig -DryRun $true
        $r = Remove-FolderContent -Path $script:tree
        $r.Freed | Should -Be 6500
        (Join-Path $script:tree 'sub\deep\c.tmp') | Should -Exist
    }
    It 'respeita ExcludeName' {
        $r = Remove-FolderContent -Path $script:tree -ExcludeName @('keep-me*')
        $r.Freed | Should -Be 6000
        (Join-Path $script:tree 'keep-me.txt') | Should -Exist
    }
    It 'respeita o filtro de idade' {
        (Get-Item (Join-Path $script:tree 'a.tmp')).LastWriteTime = (Get-Date).AddDays(-10)
        $r = Remove-FolderContent -Path $script:tree -OlderThanDays 5
        $r.Freed | Should -Be 1000
        (Join-Path $script:tree 'sub\b.tmp') | Should -Exist
    }
    It 'ignora caminho inexistente' {
        (Remove-FolderContent -Path (Join-Path $script:tree 'nao-existe')).Freed | Should -Be 0
    }
    It 'não segue links simbólicos' -Skip:($env:OS -eq 'Windows_NT') {
        $outside = New-TestTree
        New-Item -ItemType SymbolicLink -Path (Join-Path $script:tree 'link') -Target $outside | Out-Null
        [void](Remove-FolderContent -Path $script:tree)
        (Join-Path $outside 'a.tmp') | Should -Exist
        Remove-Item -LiteralPath $outside -Recurse -Force
    }
}

Describe 'Remove-FileSafe' {
    It 'conta bytes e respeita DryRun' {
        $f = Join-Path ([IO.Path]::GetTempPath()) ('clean-file-' + [guid]::NewGuid().ToString('N'))
        [IO.File]::WriteAllBytes($f, (New-Object byte[] 123))
        Set-CleanConfig -DryRun $true
        (Remove-FileSafe -Path $f).Freed | Should -Be 123
        $f | Should -Exist
        Set-CleanConfig -DryRun $false
        (Remove-FileSafe -Path $f).Freed | Should -Be 123
        $f | Should -Not -Exist
    }
}

Describe 'Confirm-Action' {
    BeforeEach { Set-CleanConfig -DryRun $false -Yes $false }
    It 'DryRun sempre aprova sem perguntar' {
        Set-CleanConfig -DryRun $true
        Confirm-Action -Prompt 'x' -Risk High | Should -BeTrue
    }
    It '-Yes aprova risco Medium' {
        Set-CleanConfig -Yes $true
        Confirm-Action -Prompt 'x' -Risk Medium | Should -BeTrue
    }
    It '-Yes NÃO aprova risco High sem -Only explícito' {
        Set-CleanConfig -Yes $true
        Confirm-Action -Prompt 'x' -Risk High | Should -BeFalse
    }
    It '-Yes aprova risco High quando o módulo foi citado em -Only' {
        Set-CleanConfig -Yes $true
        Confirm-Action -Prompt 'x' -Risk High -Explicit | Should -BeTrue
    }
    It 'interativo: High exige digitar SIM' {
        Mock Read-Host { 'S' }
        Confirm-Action -Prompt 'x' -Risk High | Should -BeFalse
        Mock Read-Host { 'SIM' }
        Confirm-Action -Prompt 'x' -Risk High | Should -BeTrue
    }
    It 'interativo: Medium aceita S/sim e recusa o resto' {
        Mock Read-Host { 's' }
        Confirm-Action -Prompt 'x' | Should -BeTrue
        Mock Read-Host { 'n' }
        Confirm-Action -Prompt 'x' | Should -BeFalse
        Mock Read-Host { '' }
        Confirm-Action -Prompt 'x' | Should -BeFalse
    }
}

Describe 'Argumentos' {
    It 'Split-NameList aceita vírgulas e espaços' {
        (Split-NameList @('Docker, Wsl', 'Sfc')) -join '|' | Should -Be 'Docker|Wsl|Sfc'
        @(Split-NameList $null).Count | Should -Be 0
    }
    It 'ConvertTo-ArgumentList reconstrói a linha de comando' {
        $bound = [ordered]@{ Mode = 'Deep'; DryRun = [switch]$true; Yes = [switch]$false; Only = @('Docker', 'Wsl'); ElevatedChild = [switch]$true }
        $args1 = ConvertTo-ArgumentList -BoundParameter $bound
        ($args1 -join ' ') | Should -Be '-Mode "Deep" -DryRun -Only "Docker,Wsl"'
    }
}

Describe 'Registro de módulos' {
    It 'nomes são únicos' {
        $names = $script:Registry | Select-Object -ExpandProperty Name
        ($names | Select-Object -Unique).Count | Should -Be $names.Count
    }
    It 'módulos de risco High só existem no modo Deep' {
        @($script:Registry | Where-Object { $_.Risk -eq 'High' -and $_.MinMode -ne 'Deep' }).Count | Should -Be 0
    }
    It 'o modo Safe contém apenas risco Low e nunca é lento' {
        $safe = $script:Registry | Where-Object { $_.MinMode -eq 'Safe' }
        @($safe | Where-Object { $_.Risk -ne 'Low' -or $_.Slow }).Count | Should -Be 0
    }
    It 'Docker roda antes do WSL (o disco do Docker vive no WSL)' {
        $names = @($script:Registry | Select-Object -ExpandProperty Name)
        [array]::IndexOf($names, 'Docker') | Should -BeLessThan ([array]::IndexOf($names, 'Wsl'))
    }
    It 'rede é a última etapa' {
        ($script:Registry | Select-Object -Last 1).Name | Should -Be 'NetworkReset'
    }
    It 'sem -Only/-Skip (lista vazia vira $null) o modo Deep seleciona todos os módulos' {
        # Regressão 4.0.2: Split-NameList $null -> $null -> @('') fazia nenhum módulo ser selecionado.
        Set-CleanConfig -Mode 'Deep' -Only (Split-NameList $null) -Skip (Split-NameList $null)
        @($script:Cfg.Only).Count | Should -Be 0
        @($script:Cfg.Skip).Count | Should -Be 0
        @(Get-SelectedModule).Count | Should -Be $script:Registry.Count
        Set-CleanConfig -Mode 'Standard' -Only @() -Skip @()
    }
    It 'Get-SelectedModule respeita modo, -Only e -Skip' {
        Set-CleanConfig -Mode 'Safe' -Only @() -Skip @()
        @(Get-SelectedModule | Where-Object { $_.MinMode -ne 'Safe' }).Count | Should -Be 0
        Set-CleanConfig -Mode 'Deep' -Skip @('Defender')
        (Get-SelectedModule | Select-Object -ExpandProperty Name) | Should -Not -Contain 'Defender'
        Set-CleanConfig -Mode 'Safe' -Only @('Docker') -Skip @()
        @(Get-SelectedModule).Count | Should -Be 1
        Set-CleanConfig -Mode 'Standard' -Only @() -Skip @()
    }
}
