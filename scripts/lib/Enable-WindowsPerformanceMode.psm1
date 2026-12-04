#requires -Version 7.6

function Invoke-QuietScriptEnableWindowsPerformanceMode {
    <#
    .SYNOPSIS
    Activates the Windows High performance power plan.
    #>
    [CmdletBinding(SupportsShouldProcess)]
    param()

    if (-not $IsWindows) {
        throw 'WindowsPerformanceModeRequiresWindows: this operation is available only on Windows.'
    }

    if (-not $PSCmdlet.ShouldProcess('Windows power plan', 'Activate High performance (SCHEME_MIN)')) { return }

    & powercfg.exe /setactive SCHEME_MIN
    if ($LASTEXITCODE -ne 0) {
        throw "WindowsPerformanceModeEnableFailed: powercfg.exe exited with code $LASTEXITCODE."
    }

    'Windows High performance power plan is active.'
}

Export-ModuleMember -Function 'Invoke-QuietScriptEnableWindowsPerformanceMode'
