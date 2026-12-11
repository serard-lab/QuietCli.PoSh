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

if (-not (Get-Command podman -ErrorAction SilentlyContinue)) {
    throw "podman was not found in PATH."
}

$lockPath = Join-Path $WorkspaceRoot "build/ci-images.lock.json"
if (-not (Test-Path -LiteralPath $lockPath -PathType Leaf)) {
    throw "CI image lock file not found: $lockPath"
}

$lock = Get-Content -LiteralPath $lockPath -Raw -Encoding utf8 | ConvertFrom-Json
if ($lock.SchemaVersion -ne 2) {
    throw "Unsupported ci-images.lock.json SchemaVersion: $($lock.SchemaVersion)"
}
if (-not $lock.Platforms) {
    throw "ci-images.lock.json contains no Platforms entries."
}

$debianPackages = @(
    "ca-certificates",
    "libicu72",
    "libunwind8",
    "libatomic1",
    "libssl3",
    "zlib1g",
    "libsqlite3-0",
    "git",
    "tzdata",
    "tar",
    "zstd"
)
$alpinePackages = @(
    "ca-certificates",
    "icu-data-full",
    "icu-libs",
    "libatomic",
    "libstdc++",
    "libgcc",
    "libssl3",
    "sqlite-libs",
    "git",
    "tzdata",
    "tar",
    "zstd"
)

if ($MutationTesting) {
    $debianPackages += @("gcc", "libc6-dev", "g++", "clang", "libclang-rt-dev")
    $alpinePackages += @("gcc", "musl-dev", "g++", "clang", "compiler-rt")
}

function Get-LockRows {
    param(
        [Parameter(Mandatory)][string]$Image,
        [Parameter(Mandatory)][string]$Platform,
        [Parameter(Mandatory)][ValidateSet("debian", "alpine")][string]$Distribution,
        [Parameter(Mandatory)][string[]]$Packages,
        [Parameter(Mandatory)][string]$RuntimeIdentifier,
        [string]$RequiredPowerShellPackage
    )

    if ($Distribution -eq "debian") {
        $script = @'
set -eu
apt-get update -qq
for pkg in "$@"; do
  version="$(apt-cache policy "$pkg" | awk '/Candidate:/ {print $2; exit}')"
  [ -n "$version" ] && [ "$version" != "(none)" ] || {
    echo "No Debian candidate: $pkg" >&2
    apt-cache policy "$pkg" >&2 || true
    exit 20
  }
  printf 'debian\t%s\t%s\n' "$pkg" "$version"
done
'@
    }
    else {
        $script = @'
set -eu
apk update >/dev/null
for pkg in "$@"; do
  version="$(apk policy "$pkg" | awk '/^[[:space:]]+[0-9]/ {gsub(/:$/, "", $1); print $1; exit}')"
  [ -n "$version" ] || {
    echo "No Alpine candidate: $pkg" >&2
    apk policy "$pkg" >&2 || true
    exit 21
  }
  printf 'alpine\t%s\t%s\n' "$pkg" "$version"
done
'@
    }

    Write-Host "[$RuntimeIdentifier] Resolving $Distribution packages from $Image ..." -ForegroundColor Cyan
    $podmanArgs = @("run", "--rm", "--platform", $Platform, $Image, "sh", "-c", $script, "sh") + $Packages
    $output = & podman @podmanArgs
    $exitCode = $LASTEXITCODE

    if ($exitCode -ne 0) {
        throw "Podman failed for $RuntimeIdentifier ($Distribution), exit code $exitCode."
    }

    $pattern = if ($Distribution -eq "debian") { '^debian\t[^\t]+\t[^\t]+$' } else { '^alpine\t[^\t]+\t[^\t]+$' }
    $rows = @(
        $output |
            ForEach-Object { "$_".Trim() } |
            Where-Object { $_ -match $pattern }
    )

    if ($rows.Count -ne $Packages.Count) {
        Write-Host "Raw output returned by Podman:" -ForegroundColor Yellow
        $output | ForEach-Object { Write-Host "  $_" }
        throw "Incomplete $Distribution lock for $RuntimeIdentifier`: expected $($Packages.Count) rows, received $($rows.Count)."
    }

    $seen = @{}
    foreach ($row in $rows) {
        $parts = $row -split "`t"
        if ($seen.ContainsKey($parts[1])) {
            throw "Duplicate package in $Distribution lock for $RuntimeIdentifier`: $($parts[1])"
        }
        $seen[$parts[1]] = $true
    }

    if ($RequiredPowerShellPackage) {
        $expected = $RequiredPowerShellPackage -replace '^powershell=', ''
        $psRow = @($rows | Where-Object { ($_ -split "`t")[1] -eq "powershell" })
        if ($psRow.Count -ne 1 -or ($psRow[0] -split "`t")[2] -ne $expected) {
            throw "Alpine powershell candidate does not match AlpinePowerShellPackage '$RequiredPowerShellPackage' for $RuntimeIdentifier."
        }
    }

    return $rows
}

New-Item -ItemType Directory -Force -Path $OutputDirectory | Out-Null

foreach ($rid in $RuntimeIdentifiers) {
    if ($rid -notin @("linux-x64", "linux-arm64", "linux-musl-x64", "linux-musl-arm64")) {
        throw "Unsupported RuntimeIdentifier: $rid"
    }

    $entries = @($lock.Platforms | Where-Object { $_.Rid -ceq $rid })
    if ($entries.Count -ne 1) {
        throw "Expected exactly one ci-images.lock.json entry for $rid; found $($entries.Count)."
    }

    $target = $entries[0]
    $distribution = if ($rid.StartsWith("linux-musl-")) { "alpine" } else { "debian" }
    $expectedPlatform = if ($distribution -eq "alpine") { "alpine" } else { "debian" }
    if ($target.Platform -cne $expectedPlatform) {
        throw "Platform mismatch for $rid`: expected $expectedPlatform, got '$($target.Platform)'."
    }
    if ($target.Base -cnotmatch '^docker\.io/library/(alpine|debian):[a-z0-9.-]+@sha256:[a-f0-9]{64}$') {
        throw "Invalid pinned Base image for $rid`: '$($target.Base)'"
    }

    $architecture = if ($rid.EndsWith("arm64")) { "arm64" } else { "amd64" }
    $podmanPlatform = "linux/$architecture"

    if ($distribution -eq "debian") {
        $packages = @($debianPackages)
        $rows = Get-LockRows -Image $target.Base -Platform $podmanPlatform -Distribution debian `
            -Packages $packages -RuntimeIdentifier $rid
    }
    else {
        if ($lock.AlpinePowerShellPackage -cnotmatch '\A7\.[6-9]\.\d+-r\d+\z') {
            throw "Invalid AlpinePowerShellPackage in ci-images.lock.json: '$($lock.AlpinePowerShellPackage)'"
        }

        $packages = @($alpinePackages) + @("powershell")
        $rows = Get-LockRows -Image $target.Base -Platform $podmanPlatform -Distribution alpine `
            -Packages $packages -RuntimeIdentifier $rid `
            -RequiredPowerShellPackage ("powershell=" + $lock.AlpinePowerShellPackage)
    }

    $header = @(
        "# Generated by Update-CoreCiPackagesLock.ps1.",
        "# RuntimeIdentifier: $rid",
        "# Base: $($target.Base)",
        "# Format: distribution<TAB>package<TAB>version",
        "# Commit this file; do not edit package versions by hand."
    )
    $path = Join-Path $OutputDirectory "core-ci-packages.$rid.lock"
    Set-Content -LiteralPath $path -Value (@($header) + $rows) -Encoding utf8
    Write-Host "Generated $path" -ForegroundColor Green
}

Write-Host "Core CI package locks generated in $OutputDirectory" -ForegroundColor Green
