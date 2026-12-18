---
kind: scope
scopes: **/*.ps1, **/*.psm1, **/*.psd1
facets: coding, errors, platforms
---
# PowerShell sources

Every-language rules: [coding](coding.md). Automation scripts add their own contract: [scripts](scripts.md).

## Shape of a function

```powershell
#requires -Version 7.6
function Get-QuietReportPath {
    <#
    .SYNOPSIS
    Returns the report path of one workspace.
    .PARAMETER WorkspaceRoot
    Checkout or exported staged snapshot.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$WorkspaceRoot)
    [IO.Path]::Combine($WorkspaceRoot,'report.json')
}
```

- PowerShell 7.6 or later, declared with `#requires`.
- Comment-based help in English: a synopsis that states the purpose, and one entry per parameter. No objective header.
- `[CmdletBinding()]` and typed, validated parameters. An entry point sets `$ErrorActionPreference='Stop'`.

## Rules

| Do | Not | Why |
| --- | --- | --- |
| `[IO.Path]::Combine($a,'b')` | `Join-Path` | same result on every host, no provider lookup |
| `Import-Module $path -DisableNameChecking -ErrorAction Stop` | a bare `Import-Module` | a failed import must stop the script |
| `throw 'ReportRootMissing'` | `Write-Error` and continue | coded, terminating errors: see [errors](errors.md) |
| `-ceq`, `-cmatch`, `-cnotin` for identifiers, paths and codes | the case-insensitive defaults | the same answer on Windows and Linux |
| `\A` and `\z` in a validating pattern | `^` and `$` | `$` accepts a trailing newline |
| `@(...)` around a result that must be an array | relying on pipeline unrolling | one item is not a scalar by accident |
| `[IO.File]::WriteAllText($path,$text,[Text.UTF8Encoding]::new($false))` | `Out-File`, `Set-Content` defaults | UTF-8 without BOM, LF kept |

- Read manifests, profiles, policies and dotenv files as inert data. Never dot-source or evaluate them.
- A module exports with one literal `Export-ModuleMember -Function` list: the inventory check parses it.
- A `.psd1` is data. A product manifest declares its `PrivateData.QuietCli` keys: see [workspace](workspace.md).
- Start native tools through the process library of [scripts](scripts.md), never through the product engine in automation.

## Sessions

- One fresh `pwsh` process per command. A long-lived session may hold stale assemblies and stale module versions.
- `-NoProfile`, except where the operation needs the profile, as local monitored tests do.

## Analysis and tests

```powershell
pwsh -NoProfile -File scripts/Invoke-WorkspaceChecks.ps1 -Check PowerShellSources   # help and syntax of every source
pwsh -NoProfile -File scripts/Invoke-WorkspaceChecks.ps1 -Check ScriptAnalyzer      # pinned analyzer, shrink-only baseline
```

- A new analyzer finding blocks. Fix it; do not extend the baseline.
- Tests are Pester files run by the launchers, never by a global Pester: see [script-tests](script-tests.md) and [testing](testing.md).
