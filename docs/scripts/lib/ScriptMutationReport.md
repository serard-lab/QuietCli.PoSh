# ScriptMutationReport.psm1

<!-- script-source:begin -->
Source file: [`lib/ScriptMutationReport.psm1`](../../../scripts/lib/ScriptMutationReport.psm1)
<!-- script-source:end -->

## Purpose

Judges a PSMutant `report.json` against the 100 % gate. It renders the outcome as Markdown, and checks that the `result.json` files of the CI batches together cover every selected module, each passing. Used by [Invoke-ScriptsMutation.psm1](Invoke-ScriptsMutation.md), [Assert-ScriptMutationShards.ps1](../Assert-ScriptMutationShards.md) and [CampaignReports.psm1](CampaignReports.md).

## Usage

```powershell
Import-Module ./scripts/lib/ScriptMutationReport.psm1 -DisableNameChecking
$outcome = Get-QuietScriptsMutationOutcome -Report (Get-Content <run>/report.json -Raw | ConvertFrom-Json) -Modules $modules
ConvertTo-QuietScriptsMutationMarkdown -Outcome $outcome -State Success
Assert-QuietScriptMutationShards -Modules $config.Modules -Results $results
```

| Function | Behavior |
| --- | --- |
| `Format-QuietScriptsMutationScore` | `87.5 %` in the invariant culture; `no mutant` for a null score. |
| `Get-QuietScriptsMutationOutcome` | `{Passed, Reasons, Score, Total, Killed, Survived, TimedOut, Uncovered, Reused, Files, Survivors}`. `Files` has one row per selected module, in selection order. `Survivors` lists the file, line, function, operator and description of every surviving mutant. |
| `ConvertTo-QuietScriptsMutationMarkdown` | The `report.md` of a run, from an outcome or a `result.json`: the verdict and the counts, one bullet per reason, a table of the modules, then the survivors. A missing count reads 0, and `|` and line breaks in a cell are escaped. |
| `Assert-QuietScriptMutationShards` | The completion receipt `{SchemaVersion = 1, Passed = true, Targets}` of the CI batches, or one exception that lists every issue. |

`Get-QuietScriptsMutationOutcome` passes only when no reason is recorded. The reasons are:

| Reason | Condition |
| --- | --- |
| `no report` | PSMutant wrote no report. |
| `mode <mode>` | The run was `Partial` (deadline) or `Changed`, not a full run. |
| `<Name> <score>, <n> survived` | A module has a survivor, or a score below 100 %. PSMutant rounds a score to one decimal, so a module with one survivor among thousands of mutants can show `100 %`: the survivors decide. |
| `unselected file <path>` | The report scores a file outside the selection. The comparison is case-sensitive. |
| `<n> stale equivalents` | Declared equivalents that no longer match a mutant. |
| `<n> runtime errors` | Mutants whose test run failed to start. |

A selected module with no row passes with a null score: none of its mutants is on a line its tests run. So does a row with no mutant left once its declared equivalents are excluded, which PSMutant scores 0. Killed includes timed-out mutants, as in PSMutant. Uncovered mutants are counted, not scored: the coverage campaign judges those lines.

`Assert-QuietScriptMutationShards` reports these issues, joined by `; `:

| Issue | Condition |
| --- | --- |
| `ScriptMutationShardReportsMissing` | No result at all. |
| `ScriptMutationShardReportInvalid` | A result without `SchemaVersion` 1 or without `Modules`. |
| `ScriptMutationShardUnknown: <name>` | A module that the configuration does not list. |
| `ScriptMutationShardDuplicate: <name>` | A module named by two results. |
| `ScriptMutationShardStale: <name>` | A module without a `Files` row, or whose row names another file. |
| `ScriptMutationShardFailed: <name>` | A module in a result that did not pass: `Passed` is not the boolean `true`, or `State` is not `Success`. |
| `ScriptMutationShardMissing: <name>` | A required module that no result names, unless another issue already names it. |

## Dependencies

PowerShell and .NET only. It reads the parsed documents it is given.

## Side effects

None.

## Critical findings review

- `scripts/lib/ScriptMutationReport.psm1:50`: a score below 100 % with no survivor still fails. PSMutant cannot produce that today, since a timed-out mutant counts as killed. If a future version scores another status, the gate fails rather than passes.
- `scripts/lib/ScriptMutationReport.psm1:44`: the per-file row is matched on the exact path. A report produced on a case-insensitive file system with another casing fails as `unselected file`, which is the safe side.
- `scripts/lib/ScriptMutationReport.psm1:138`: `Missing` is suppressed when another issue names the module, so one bad batch does not report each of its modules twice.
- Test-coverage gap: none known. `test/scripts/unit/lib/ScriptMutationReport.Tests.ps1` covers every reason alone and together, the rounded score that hides a survivor, the module without mutants, the Markdown escapes and missing counts in any culture, and every issue of the shard check.

## Verdict

Keep. Separating the judgement from the run lets the same rules serve the local run, the campaign report and the CI completeness check.

<!-- script-contract:begin -->
## Execution contract

Purpose: Formats a module score in the invariant culture ('87.5 %'), or 'no mutant' for a module without one.

Boundary: **Library**. Preview API: **Library**. Guarded functions: 0.

See [the complete review](../preview-support.md) for orchestration guards, delegated effects and static-analysis limits.
<!-- script-contract:end -->

<!-- credits:begin -->
## Credits

This document is covered by the mandatory [CREDITS.md](../../../CREDITS.md), which records the licenses of all softwares which have QuietCli companions
<!-- credits:end -->
