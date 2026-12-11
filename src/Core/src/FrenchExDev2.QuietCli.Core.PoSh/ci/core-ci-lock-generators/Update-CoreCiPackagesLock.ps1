<#
.SYNOPSIS
Generates version-locked package manifests for Core CI container images.

.DESCRIPTION
Resolves the exact package versions available in the pinned Debian and Alpine
base images defined in build/ci-images.lock.json.

For each requested RuntimeIdentifier, the script:
- Uses Podman to query package versions from the pinned base image.
- Resolves Debian packages through apt-cache policy.
- Resolves Alpine packages through apk policy.
- Verifies that the Alpine PowerShell package matches AlpinePowerShellPackage.
- Generates a TSV lock file containing distribution, package name and version.

The generated lock files are intended to be consumed by Core's CI image
argument resolver and committed to source control.

.PARAMETER WorkspaceRoot
Root directory of the repository containing build/ci-images.lock.json.

.PARAMETER OutputDirectory
Directory where the generated package lock files are written.
Defaults to the repository's build directory.

.PARAMETER RuntimeIdentifiers
Runtime identifiers for which package locks must be generated.

Supported values:
- linux-x64
- linux-arm64
- linux-musl-x64
- linux-musl-arm64

.PARAMETER MutationTesting
Includes the native compiler and development packages required by mutation
testing in the generated package locks.

.EXAMPLE
.\Update-CoreCiPackagesLock.ps1 -WorkspaceRoot "C:\code\QuietCli.PoSh"

Generates package locks for all four supported RuntimeIdentifiers.

.EXAMPLE
.\Update-CoreCiPackagesLock.ps1 `
    -WorkspaceRoot "C:\code\QuietCli.PoSh" `
    -RuntimeIdentifiers @("linux-x64", "linux-musl-x64")

Generates package locks for Debian x64 and Alpine x64 only.

.EXAMPLE
.\Update-CoreCiPackagesLock.ps1 `
    -WorkspaceRoot "C:\code\QuietCli.PoSh" `
    -MutationTesting

Generates all package locks, including mutation-testing dependencies.

.NOTES
Requirements:
- PowerShell 7 or later.
- Podman available in PATH.
- Network access from the Podman containers to the package repositories.

Generated files:
- build/core-ci-packages.linux-x64.lock
- build/core-ci-packages.linux-arm64.lock
- build/core-ci-packages.linux-musl-x64.lock
- build/core-ci-packages.linux-musl-arm64.lock

The generated lock files should be committed to source control.
Package versions are resolved against the repositories available at generation
time; subsequent builds may fail if a locked version is no longer available.
#>

[CmdletBinding()]
param(
    [Parameter(Mandatory)]
    [string]$WorkspaceRoot,

    [string]$OutputDirectory = (Join-Path $WorkspaceRoot "build"),

    [string[]]$RuntimeIdentifiers = @(
        "linux-x64",
        "linux-arm64",
        "linux-musl-x64",
        "linux-musl-arm64"
    ),

    [switch]$MutationTesting
)

$ErrorActionPreference = "Stop"
Set-StrictMode -Version Latest

# Le reste du script reste inchangé.