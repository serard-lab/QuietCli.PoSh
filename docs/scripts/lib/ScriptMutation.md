# ScriptMutation.psm1

<!-- script-source:begin -->
Source file: [`lib/ScriptMutation.psm1`](../../../scripts/lib/ScriptMutation.psm1)
<!-- script-source:end -->

## Purpose and usage

Pure model of [Invoke-ScriptsMutation.ps1](../Invoke-ScriptsMutation.md). Import is inert. Nothing here starts a process or writes a file.

| Export | Contract |
| --- | --- |
| `Get-QuietScriptMutants` | Mutants of the named functions of one source, in source order, from every mutator of [ScriptMutators.psm1](ScriptMutators.md). Duplicate and no-op candidates are dropped. The id is the first 12 hex digits of the SHA-256 of module, function, mutator, offsets and replacement. Errors: `ScriptMutationSourceInvalid` and `ScriptMutationFunctionMissing: <name>` (absent, or defined more than once; matched case-sensitively). |
| `New-QuietScriptMutantSource` | Applies a mutant and returns `{Text, Compiles}`. `ScriptMutationOffsetMismatch: <id>` when the extent does not hold the original text. |
| `Get-QuietScriptMutantStatus` | `Timeout` (engine deadline or `Timeout` state), `Survived` (`Success` with no failure), otherwise `Killed`. |
| `Get-QuietScriptMutantTimeout` | `max(60, ceiling(3 × baseline + 30))` seconds. `ScriptMutationBaselineDurationInvalid` for a negative or non-finite duration. |
| `Get-QuietScriptMutationFocus` | Ordered map of each function to `{Focus, Rest}`, two lists of Pester `FullName` patterns. A top-level `Describe` or `Context` belongs to a function when its literal name holds the function name as a whole word (`Get-A`, `Get-A and Get-B`, but not `Get-AB`); nested blocks are ignored. Focus holds the function's own blocks and Rest every other top-level block, escaped with `[WildcardPattern]::Escape`, so together they select each test once. Names that differ only by case are one block, as Pester filters ignore case. A function with no own block, or that owns every block, gets no entry. The map is empty when a source does not parse or a top-level block name is not a literal, because Rest could then miss tests. | Counts each result status. At `Break = 100`, the score measures killed mutants among all non-equivalent mutants. Qualification requires at least one executed mutant and an exact match between the killed and total counts. Below 100, the legacy formula counts timeouts as detected and excludes compile errors and reviewed equivalences. `ScriptMutationStatusInvalid` for an unknown status (ordinal). |
| `Select-QuietScriptMutationFocusChecks` | One `{Function, Mutants, OffsetSeconds, GainSeconds, Check}` per entry of a focus map, in its order. The function's own tests are those whose top-level block matches a `Focus` pattern (`-like`). The offset averages, over these tests, the summed duration of the other baseline tests that ran before each, so the tests between two blocks of the function count too; the gain is the offset times the function's mutants that will run. `Check` is true only when the gain exceeds the suite's seconds, since proving the split costs about one full run. A function whose blocks the baseline never ran gets no offset, no gain and no check. Seconds are rounded to 0.1. |
| `Read-QuietScriptMutationTargets` | Validates the targets file (see [the entry point](../Invoke-ScriptsMutation.md)). Errors: `ScriptMutationTargetsMissing` and `ScriptMutationTargetsInvalid: <reason>`, where the reason is `syntax`, `shape`, `name`, `duplicate`, `module`, `functions`, `tests`, `break`, `minutes`, `inputs` or `equivalent`. The optional `Minutes`, an integer from 1 to 999 and 1 when absent, is the duration of the target on GitHub without a saved outcome; only the [CI batches](ScriptsImpact.md#mutation-batches) use it. The optional `Inputs` must be a non-empty list of distinct relative globs whose segments use `[A-Za-z0-9._*-]`, without `.`, `..` or a rooted path. They name the repository files the unit tests read: they enter the cache key, and the campaign copies those outside the scripts root into every slot. It is returned as `[string[]]`, empty when absent. |
| `Select-QuietScriptMutationEquivalents` | Splits one target's mutants into `{Run, Equivalent}` for a platform (`Windows`, `Linux` or `MacOS`). An entry without `Platform` applies everywhere; one with `Platform` only there. An entry covers every mutant of its function with the same mutator, original and replacement text, and each covered mutant carries its `Reason`. A mutant without those fields always runs. An entry of the current platform that covers no mutant throws `ScriptMutationEquivalentStale: <target>: <entries>`. |
| `New-QuietScriptMutationReport` | `{SchemaVersion=1, Seed, Passed, Incomplete, Crash, Targets}`. Each target carries its counts, including `Cached` (outcomes reused from the cache, counted only for a boolean `Cached = true`), score, break, verdict, survivors (id, function, mutator, line, column, before, after) and declared equivalents (the same fields plus the reason). A campaign that stopped passes `-Crash {Target, Error, NotRun}` with only its finished targets (possibly none): the report is then `Incomplete`, never `Passed`, and `Crash` holds the target it stopped in (empty outside any target), the error and the non-empty names of the targets never started. Otherwise `Incomplete` is false and `Crash` null. |
| `ConvertTo-QuietScriptMutationMarkdown` | The verdict (`passed`, `failed` or `incomplete`), then for an incomplete report where it stopped, the error and the targets not run. Then the score table (with a `Cached` column), one survivors table per target that has survivors and one table of its declared equivalent mutants with their reasons. Pipes and backticks are escaped. |
| `Assert-QuietScriptMutationShards` | Accepts shard reports only when, together, they cover every target exactly once, with the same module and function count, an unlowered break, and a passing score with at least one mutant. An `Incomplete` report (any value but `false` or absent) is `ScriptMutationShardIncomplete: <target it stopped in>`; its finished targets still count. Every issue is thrown at once, separated by semicolons (see [the entry point](../Assert-ScriptMutationShards.md)). Numbers are parsed with the invariant culture. Returns the completion receipt. |

## Dependencies and side effects

Imports ScriptMutators. It uses the PowerShell parser, SHA-256 and `Import-PowerShellDataFile` for the targets file.

## Critical review and verdict

The id leaves out the line number but includes offsets. An edit after the function keeps the ids, and an edit before it renumbers them, which is acceptable for a report that is regenerated on every run. Tests: `test/scripts/unit/lib/ScriptMutation.Tests.ps1`. It covers:
- order and uniqueness of mutants;
- id stability;
- every rejection of mutants, sources and targets;
- the full status table;
- the focus split: own and nested blocks, a block declared inside a script block, whole-word names, wildcard escaping, case merging, every case that splits nothing (with the empty map type), and a 150-case property that Focus and Rest select each block exactly once;
- the focus checks it weighs: the offset up to a function's first top-level block whatever its case or wildcard characters, the gain and its boundary at the suite's seconds, a function without mutants or whose blocks never ran, and an empty map;
- a 300-case score property;
- `Inputs` validation (17 rejected values) and 150 fuzzed targets documents, where only typed errors may occur;
- the report and the Markdown, complete and incomplete (stopped in a target or outside any);
- the shard assertion: an 80-case partition property, a rejection table including incomplete shards, and 150 fuzzed reports.

The library is itself a mutation target.

## Line endings

Fixed finding: line endings were normalized by replacing CRLF only, so a lone CR survived in LF-only output. They now go through [`ConvertTo-QuietLfText`](TextLines.md) from [TextLines](TextLines.md), the repository's shared line-ending rule, which also converts a lone CR and keeps every other character.

<!-- script-contract:begin -->
## Execution contract

Purpose: Lists the mutants of the named functions of one library source, with stable ids, in source order.

Boundary: **Library**. Preview API: **Library**. Guarded functions: 0.

See [the complete review](../preview-support.md) for orchestration guards, delegated effects and static-analysis limits.
<!-- script-contract:end -->

<!-- credits:begin -->
## Credits

This document is covered by the mandatory [CREDITS.md](../../../CREDITS.md), which records the licenses of all softwares which have QuietCli companions
<!-- credits:end -->
