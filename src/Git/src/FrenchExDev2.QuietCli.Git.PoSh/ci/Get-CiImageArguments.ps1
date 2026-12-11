# Objectif : définir les entrées vérifiées du module Git pour son image CI dérivée de Core.
<#
.SYNOPSIS
Resolves the Git module's CI image build arguments and Containerfile fragment.

.DESCRIPTION
- Reads the Debian or Alpine dependency lock from build-deps-powershell.
- Pins every package to its locked version.
- Uses the module's own upstream source lock.
- Never reads or modifies Core.
- Fails if a required dependency cannot be resolved.

.PARAMETER WorkspaceRoot
Monorepo root.

.PARAMETER Platform
debian or alpine.
#>

[CmdletBinding()]
param(
    [Parameter(Mandatory)]
    [string]$WorkspaceRoot,

    [Parameter(Mandatory)]
    [ValidateSet('debian', 'alpine')]
    [string]$Platform
)

$ErrorActionPreference = 'Stop'

# ---------------------------------------------------------------------------
# Workspace
# ---------------------------------------------------------------------------

Import-Module (
    [IO.Path]::Combine(
        $PSScriptRoot,
        '../../../../../scripts/lib/WorkspaceLayout.psm1'
    )
) -DisableNameChecking -ErrorAction Stop

$moduleRoot = [IO.Path]::GetRelativePath(
    $WorkspaceRoot,
    (Resolve-QuietWorkspacePath $WorkspaceRoot 'FrenchExDev2.QuietCli.Git.PoSh')
).Replace('\', '/')

# ---------------------------------------------------------------------------
# Dependency lock
# ---------------------------------------------------------------------------

$dependencyLockRelative = "build-deps-powershell/tools-versions.$Platform.lock"
$dependencyLockPath = Join-Path $WorkspaceRoot $dependencyLockRelative

if (-not (Test-Path -LiteralPath $dependencyLockPath -PathType Leaf)) {
    throw "CiModuleGitDependencyLockMissing: $dependencyLockPath"
}

# Format:
# distribution<TAB>package<TAB>version

$lockedVersions = @{}

$lines = Get-Content -LiteralPath $dependencyLockPath -Encoding utf8

foreach ($line in $lines) {

    if ([string]::IsNullOrWhiteSpace($line)) {
        continue
    }

    if ($line.StartsWith('#')) {
        continue
    }

    $fields = $line -split "`t", 3

    if ($fields.Count -ne 3) {
        throw "CiModuleGitDependencyLockInvalidLine: $line"
    }

    $distribution = $fields[0]
    $package = $fields[1]
    $version = $fields[2]

    if ($distribution -cne $Platform) {
        throw "CiModuleGitDependencyLockDistributionMismatch: $line"
    }

    if ($package -notmatch '^[a-zA-Z0-9][a-zA-Z0-9+.-]*$') {
        throw "CiModuleGitDependencyLockInvalidPackage: $package"
    }

    if ($version -notmatch '^[a-zA-Z0-9][a-zA-Z0-9.+:~_-]*$') {
        throw "CiModuleGitDependencyLockInvalidVersion: $package=$version"
    }

    if ($lockedVersions.ContainsKey($package)) {
        throw "CiModuleGitDependencyLockDuplicate: $package"
    }

    $lockedVersions[$package] = $version
}

if ($lockedVersions.Count -eq 0) {
    throw 'CiModuleGitDependencyLockEmpty'
}

# ---------------------------------------------------------------------------
# Runtime package aliases
#
# The runtime package version follows its corresponding development package.
# This avoids maintaining duplicate version entries in the lock.
# ---------------------------------------------------------------------------

$runtimeAliases = if ($Platform -ceq 'debian') {
    @{
        'libcurl4'  = 'libcurl4-openssl-dev'
        'libexpat1' = 'libexpat1-dev'
    }
}
else {
    @{
        'libcurl' = 'curl-dev'
        'expat'   = 'expat-dev'
    }
}

# ---------------------------------------------------------------------------
# Package resolution
# ---------------------------------------------------------------------------

function Resolve-LockedPackageSpec {
    param(
        [Parameter(Mandatory)]
        [string]$Package
    )

    $version = $lockedVersions[$Package]

    if (-not $version -and $runtimeAliases.ContainsKey($Package)) {
        $sourcePackage = $runtimeAliases[$Package]
        $version = $lockedVersions[$sourcePackage]
    }

    if (-not $version) {
        throw "CiModuleGitDependencyNotLocked: $Package ($Platform)"
    }

    return "$Package=$version"
}

function Resolve-LockedPackages {
    param(
        [Parameter(Mandatory)]
        [string[]]$Packages
    )

    $resolved = foreach ($package in $Packages) {
        Resolve-LockedPackageSpec -Package $package
    }

    return ($resolved -join ' ')
}

# ---------------------------------------------------------------------------
# Upstream Git source lock
# ---------------------------------------------------------------------------

$lock = Get-Content (
    Join-Path $WorkspaceRoot "$moduleRoot/metadata/locks/ci-image.lock.json"
) -Encoding utf8 -Raw | ConvertFrom-Json

if ($lock.SchemaVersion -ne 1) {
    throw 'CiModuleGitLockSchemaMismatch'
}

$upstream = Get-Content (
    Join-Path $WorkspaceRoot "$moduleRoot/metadata/locks/UpstreamSources.json"
) -Encoding utf8 -Raw | ConvertFrom-Json

$source = @(
    $upstream.Sources |
        Where-Object Version -CEQ $lock.GitVersion
)

if (
    $source.Count -ne 1 -or
    $source[0].SHA256 -notmatch '^[a-fA-F0-9]{64}$' -or
    $source[0].URL -cne (
        'https://codeload.github.com/git/git/tar.gz/refs/tags/v' +
        $lock.GitVersion
    )
) {
    throw 'CiModuleGitSourceInvalid'
}

$arguments = [ordered]@{
    GIT_URL    = $source[0].URL
    GIT_SHA256 = $source[0].SHA256
}

# ---------------------------------------------------------------------------
# Build dependencies
# ---------------------------------------------------------------------------

$toolsPackageNames = if ($Platform -ceq 'debian') {
    @(
        'curl'
        'build-essential'
        'libssl-dev'
        'zlib1g-dev'
        'libcurl4-openssl-dev'
        'libexpat1-dev'
    )
}
else {
    @(
        'curl'
        'build-base'
        'openssl-dev'
        'zlib-dev'
        'curl-dev'
        'expat-dev'
        'linux-headers'
    )
}

$ciPackageNames = if ($Platform -ceq 'debian') {
    @(
        'libcurl4'
        'libexpat1'
    )
}
else {
    @(
        'libcurl'
        'expat'
    )
}

$toolsPackages = Resolve-LockedPackages -Packages $toolsPackageNames
$ciPackages = Resolve-LockedPackages -Packages $ciPackageNames

# ---------------------------------------------------------------------------
# Containerfile fragment
# ---------------------------------------------------------------------------

$containerfile = [pscustomobject]@{
    Platform = $Platform

    Objective = "Ajouter Git compile depuis les sources, pinne par SHA-256, par-dessus l'image Core déjà vérifiée."

    Stages = @(
        [pscustomobject]@{
            Name        = 'tools'
            Packages    = $toolsPackages
            Args        = @('GIT_URL', 'GIT_SHA256')
            FetchScript = 'fetch-git-tools.sh'
        }

        [pscustomobject]@{
            Name = 'ci'

            Packages = $ciPackages

            Copy = @(
                [pscustomobject]@{
                    Stage = 'tools'
                    Spec  = '/opt/git /opt/git'
                }
            )

            PathPrefix = '/opt/git/bin'
        }
    )
}

# ---------------------------------------------------------------------------
# Input tracking
# ---------------------------------------------------------------------------

$paths = @(
    "$moduleRoot/metadata/locks/ci-image.lock.json"
    "$moduleRoot/metadata/locks/UpstreamSources.json"
    "$moduleRoot/.github/containers/fetch-git-tools.sh"
    $dependencyLockRelative
)

# ---------------------------------------------------------------------------
# Output
# ---------------------------------------------------------------------------

[pscustomobject]@{
    Arguments     = $arguments
    InputPaths    = $paths
    Containerfile = $containerfile
}
