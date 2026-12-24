@{
    # Every rule of severity Warning and Error is enforced. Exceptions are only
    # allowed inline with [Diagnostics.CodeAnalysis.SuppressMessageAttribute()]
    # and a written justification.
    Severity     = @('Warning', 'Error')
    ExcludeRules = @()
    Rules        = @{
        PSUseCompatibleSyntax = @{
            Enable         = $true
            TargetVersions = @('5.1')
        }
    }
}
