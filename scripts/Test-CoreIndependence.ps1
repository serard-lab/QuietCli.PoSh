#requires -Version 7.6
<#
.SYNOPSIS
Builds Core in an owned source copy containing no real Git companion and runs its qualification.
.PARAMETER WorkspaceRoot
Checkout providing sources and pinned native resources.
.PARAMETER Case
Optional local development filter. Omitted runs the complete Core suite; CI never uses a filter.
#>
[CmdletBinding(SupportsShouldProcess)]
param([string]$WorkspaceRoot=(Split-Path $PSScriptRoot -Parent),[string]$Case)
Import-Module ([IO.Path]::Combine($PSScriptRoot,'lib/WorkspaceLayout.psm1')) -DisableNameChecking -ErrorAction Stop

if(!$PSCmdlet.ShouldProcess($WorkspaceRoot,'Copy sources without Git, build Core and run independent qualification')){return}
$ErrorActionPreference='Stop'
Import-Module ([IO.Path]::Combine($PSScriptRoot,'lib/Common.psm1')) -DisableNameChecking -ErrorAction Stop

$owner=[guid]::NewGuid().ToString('N')
$evidenceDirectory=if($env:GITHUB_ACTIONS -ceq 'true'){[IO.Path]::Combine($WorkspaceRoot,('artifacts/core-independence/'+$owner))}else{[IO.Path]::Combine((Get-QuietReportRoot $WorkspaceRoot tests),('core-independence-'+$owner))}
$directory=[IO.Path]::Combine(([IO.Path]::GetTempPath()),('qc-core-'+$owner.Substring(0,12)))
[void][IO.Directory]::CreateDirectory($directory)
[void][IO.Directory]::CreateDirectory($evidenceDirectory)
$allowed=@('scripts/','build/','docs/','.github/')+@(Get-QuietWorkspaceProjects $WorkspaceRoot|Where-Object Name -CNE 'FrenchExDev2.QuietCli.Git.PoSh'|ForEach-Object {$_.Path+'/'})
foreach($file in Get-QuietSourceFiles $WorkspaceRoot){
    $segments=$file.Path.Split('/')
    if($segments -contains '.env'){continue}
    if($segments.Count -gt 1 -and !@($allowed|Where-Object {$file.Path.StartsWith($_,[StringComparison]::Ordinal)}).Count){continue}
    if($segments.Count -eq 1 -and $file.Path -cnotmatch '\A(?:README.*\.md|AGENTS.*\.md|CREDITS\.md|LICENSE|global\.json|Directory\.(?:Build|Packages)\.props|Quietly\.slnx|repositories\.lock\.json|\.gitignore|\.gitattributes|\.editorconfig)\z'){continue}
    $target=[IO.Path]::Combine($directory,$file.Path)
    [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($target))
    Copy-Item -LiteralPath ((Resolve-QuietWorkspacePath -WorkspaceRoot $WorkspaceRoot -RelativePath $file.Path)) -Destination $target
}
if(Test-Path -LiteralPath (Resolve-QuietWorkspacePath $directory 'FrenchExDev2.QuietCli.Git.PoSh')){throw 'CoreIndependenceGitSourcePresent'}

if($env:GITHUB_ACTIONS -ceq 'true'){& ([IO.Path]::Combine($directory,'scripts/Initialize-CiEnvironment.ps1')) -Target GitHub -ContainerRuntime docker -Confirm:$false|Out-Null}
$previousPath=$env:PATH;$previousDotnetRoot=$env:DOTNET_ROOT
try{
    $localSdk=Get-QuietWorkspaceDotNetHost $WorkspaceRoot
    if($localSdk){$env:PATH=$localSdk.Directory+[IO.Path]::PathSeparator+$env:PATH;$env:DOTNET_ROOT=$localSdk.Directory}
& ([IO.Path]::Combine($directory,'scripts/Build-Workspace.ps1')) -WorkspaceRoot $directory -Suite Core -RuntimeIdentifier @([Runtime.InteropServices.RuntimeInformation]::RuntimeIdentifier)
if($env:GITHUB_ACTIONS -ceq 'true'){
    if($Case){throw 'CoreIndependenceCiMustBeComplete'}
    & ([IO.Path]::Combine($directory,'scripts/Invoke-GitHubCi.ps1')) -WorkspaceRoot $directory -Suite Core -SkipBuild -SkipTty -RunDirectory ([IO.Path]::Combine($directory,'artifacts/tests'))
}else{
    $parameters=@{WorkspaceRoot=$directory;Suite='Core';SkipBuild=$true;SkipTty=$true;RunDirectory=([IO.Path]::Combine($directory,'artifacts/tests'))}
    if($Case){$parameters.Case=$Case}
    & ([IO.Path]::Combine($directory,'scripts/Invoke-WorkspaceCi.ps1')) @parameters
}
Write-WorkspaceJson ([IO.Path]::Combine($evidenceDirectory,'independence.json')) @{GitModulePresent=$false;Suite='Core';ReusedBuild=$false;Partial=[bool]$Case;Workspace=$directory;SourceWorkspace=$WorkspaceRoot;SourceRevision=(Read-QuietRepositoryValue $WorkspaceRoot @('rev-parse','--verify','HEAD'))}
[pscustomobject]@{State='Success';GitModulePresent=$false;Partial=[bool]$Case;Directory=$directory}
}finally{
    $env:PATH=$previousPath;$env:DOTNET_ROOT=$previousDotnetRoot
    $reports=[IO.Path]::Combine($directory,'artifacts/tests')
    if(Test-Path -LiteralPath $reports){Copy-Item -LiteralPath $reports -Destination ([IO.Path]::Combine($evidenceDirectory,'tests')) -Recurse}
}
