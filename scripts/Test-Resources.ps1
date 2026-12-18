#requires -Version 7.6
<#
.SYNOPSIS
Runs the source-only resource documentation gate.
.PARAMETER WorkspaceRoot
Repository whose declared resources and dependency inventory must match.
.PARAMETER SourceDirectory
Directories, relative to WorkspaceRoot, searched for sources that reference resources; scripts, src and test by default.
#>
[CmdletBinding()]
param([string]$WorkspaceRoot=(Split-Path $PSScriptRoot -Parent),[string[]]$SourceDirectory=@('scripts','src','test'))
$ErrorActionPreference='Stop'
& ([IO.Path]::Combine($PSScriptRoot,'Sync-ResourcesReadme.ps1')) -WorkspaceRoot $WorkspaceRoot -SourceDirectory $SourceDirectory
