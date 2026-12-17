---
kind: scope
scopes: test/scripts/**, scripts/lib/**
facets: testing, qualification
---
# Tests of the repository scripts

Guide: [test/scripts/README.md](../test/scripts/README.md). Strategy: [testing](testing.md).

## Run

```powershell
pwsh -NoProfile -File scripts/Initialize-TestTools.ps1                    # pinned Pester and PSScriptAnalyzer
pwsh -File scripts/Invoke-ScriptsTests.ps1                                # unit and integration, visible monitor
pwsh -File scripts/Invoke-ScriptsTests.ps1 -Kind Unit -Path unit/lib/CiImpact.Tests.ps1 -Seed 61207
pwsh -File scripts/Invoke-ScriptsTests.ps1 -Kind Unit -Path unit/lib/A.Tests.ps1,unit/lib/B.Tests.ps1   # several files, one run
pwsh -File scripts/Invoke-ScriptsMutation.ps1 -Target CiImpact            # one mutation target
pwsh -NoProfile -File scripts/Invoke-ContainerScriptsTests.ps1 -Coverage  # Linux, in a disposable Alpine SDK container
```

- Tests are Pester 6.2.0 `Describe`/`It` files, imported from the pinned `Initialize-TestTools.ps1` cache, never from a global module.
- Run them through `Invoke-ScriptsTests.ps1`. A filtered run is partial and never qualifies.
- `Invoke-ContainerScriptsTests.ps1` measures Linux results locally. It is Alpine (musl), not the hosted runner: report it apart from hosted results.

## Placement

| Directory | Subject | Means |
| --- | --- | --- |
| `unit/` | `scripts/lib` libraries and their exported functions | doubles and `TestDrive` only |
| `integration/` | real entry points in a child `pwsh`, workflow YAML contracts | fixture workspaces |
| `support/` | seeded property and fuzz helpers | replay with `-Seed` |

- Logic lives in a library, so test the library. An entry point only orchestrates and gets an integration test.
- Import a library with `Import-QuietTestLibrary -Name <Library>`, never through a relative path.
- Test an argument completer with `Get-QuietTestCompletion`. Never call `TabExpansion2` in the test process: the library it imports escapes the doubles of later test files, which then reach the real host.
- Test fixtures preserve the imported library graph. Module-bound doubles and mutations run in their owning module and restore adapters after use.
- Assert typed error codes, not localized messages:

```powershell
{ Test-QuietScriptLayout -WorkspaceRoot $root } | Should -Throw -ExpectedMessage 'ScriptLayoutInvalid: *'
```

## Impact headers

A header sits on a line of its own near the top of the test file.

| Header | Use it when the test |
| --- | --- |
| `#ScriptsImpact: AllScripts` | reads every script without naming it |
| `#ScriptsImpact: RequiresBuild` | drives the built engine; without one, a local container run skips its build |

## Ratchets

- Every new export is covered by a test, or explicitly baselined in `coverage.inventory.json`. That list may only shrink (`ScriptsInventory` check).
- A new or changed library becomes a target in `test/scripts/mutation.targets.psd1`. Every target uses `Break = 100`.
- A new target goes at the end of that file. `tooling-ci.yml` runs the targets in batches balanced by the targets' `Minutes` (`Get-QuietScriptMutationBatches`), one incremental cache per batch. Declare `Minutes` only for a target measured at two minutes or more on GitHub.
- Kill a surviving non-equivalent mutant with a test. Declare an equivalent mutant with its reason.
- `ScriptAnalyzer` blocks new PSScriptAnalyzer findings and stale baseline entries.

```powershell
@{
    Name = 'Report'
    Module = 'lib/Report.psm1'
    Functions = @('Write-QuietReport')
    UnitTestFiles = @('unit/lib/Report.Tests.ps1')
    Break = 100
}
```

## Hosted selection

A change under `scripts/**` or `test/scripts/**` selects only the script tests and mutation targets it reaches (`ScriptsImpact.psm1`). Qualify companions after such a change with a manual `companions-ci.yml` run: see [ci](ci.md).
