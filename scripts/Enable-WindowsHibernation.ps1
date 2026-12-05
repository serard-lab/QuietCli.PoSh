#requires -Version 7.6
<#
.SYNOPSIS
Enables Windows hibernation.
#>
[CmdletBinding(SupportsShouldProcess)]
param()

Import-Module ([IO.Path]::Combine($PSScriptRoot,'lib/Enable-WindowsHibernation.psm1')) -DisableNameChecking -ErrorAction Stop
Invoke-QuietScriptEnableWindowsHibernation @PSBoundParameters
