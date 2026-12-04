#requires -Version 7.6

function Invoke-QuietScriptEnableWindowsHibernation {
    <#
    .SYNOPSIS
    Enables hibernation with the Windows power configuration utility.
    #>
    [CmdletBinding(SupportsShouldProcess)]
    param()

    if (-not $IsWindows) {
        throw 'WindowsHibernationRequiresWindows: this operation is available only on Windows.'
    }

    if (-not $PSCmdlet.ShouldProcess('Windows hibernation configuration', 'Enable hibernation')) { return }

    & powercfg.exe /hibernate on
    if ($LASTEXITCODE -ne 0) {
        throw "WindowsHibernationEnableFailed: powercfg.exe exited with code $LASTEXITCODE. Run PowerShell as an administrator and try again."
    }

    'Windows hibernation is enabled.'
}

Export-ModuleMember -Function 'Invoke-QuietScriptEnableWindowsHibernation'
