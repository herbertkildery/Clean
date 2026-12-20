@{
    Severity     = @('Error', 'Warning')
    ExcludeRules = @(
        'PSAvoidUsingWriteHost',                      # ferramenta interativa de console
        'PSUseShouldProcessForStateChangingFunctions', # o controle é feito por -DryRun próprio
        'PSAvoidGlobalVars'                           # get.ps1 expõe $LASTEXITCODE sob iex
    )
}
