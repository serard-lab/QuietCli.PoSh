#requires -Version 7.6
<#
.SYNOPSIS
Activates the Windows High performance power plan.
#>
[CmdletBinding(SupportsShouldProcess)]
param()

Import-Module ([IO.Path]::Combine($PSScriptRoot,'lib/Enable-WindowsPerformanceMode.psm1')) -DisableNameChecking -ErrorAction Stop
Invoke-QuietScriptEnableWindowsPerformanceMode @PSBoundParameters
