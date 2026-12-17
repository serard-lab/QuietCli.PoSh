# Invoke-ScriptsMutation.ps1

<!-- script-source:begin -->
Source file: [`Invoke-ScriptsMutation.ps1`](../../scripts/Invoke-ScriptsMutation.ps1)
<!-- script-source:end -->

## Purpose and usage

Stryker-style mutation testing of the `scripts/lib` libraries listed in `test/scripts/mutation.targets.psd1`. For each target, the engine generates mutants of the named functions, such as `-eq` replaced by `-ne` or a removed `throw`. It then runs the target's unit tests once per mutant, on persistent `pwsh` workers that each own an isolated copy of `scripts/`. Outcomes are cached by content, so a second run reruns only the mutants whose observable inputs changed. A mutant that no test detects survives. The score is the share of detected mutants, and a target below its `Break` fails the run.

```powershell
./scripts/Initialize-TestTools.ps1                          # pinned Pester, once
./scripts/Invoke-ScriptsMutation.ps1                        # every target, visible monitor
./scripts/Invoke-ScriptsMutation.ps1 -Target ScriptsTests   # one target (a CI shard)
./scripts/Invoke-ScriptsMutation.ps1 -Headless -Offline -PruneCache -Target X  # CI shard
./scripts/Invoke-ScriptsMutation.ps1 -NoCache               # cold campaign, every mutant runs
./scripts/Invoke-ScriptsMutation.ps1 -Target X -Resume <run> # rerun only what an earlier run did not record
```

| Options | Behavior |
| --- | --- |
| `Target` | Target names. An unknown name fails with `ScriptMutationTargetUnknown`. All targets when omitted. |
| `ThrottleLimit` | Persistent slot workers, each with its own copy of `scripts/`. Default: half the processors, range 1–32. |
| `RecycleAfter` | Jobs after which a slot worker is replaced by a fresh process. Default 200, range 1–100000. |
| `Seed` | Test seed shared by the baseline and every mutant run, so property and fuzz tests see the same cases each time. It is generated when omitted and recorded in the report. |
| `Headless` | No monitor (CI). A visible monitor requires Windows. |
| `RunDirectory`, `TimeoutSeconds` | New report directory (an existing one is rejected with `TestRunDirectoryExists`); a relative path is resolved against the current PowerShell location. Whole-campaign deadline, default 3600 s, range 60–86400. The worker stops scheduling a twentieth of it earlier (at least 30 s, at most 300 s) to write its own partial report; the supervisor kills it at the deadline itself. |
| `Resume` | Earlier run directory. Each outcome of its `mutants.jsonl` (`Killed`, `Survived` or `Timeout`) is reused when its key equals the mutant's current key; every other mutant runs. Its seed is kept unless `-Seed` is given. A directory without a journal fails with `ScriptMutationResumeInvalid`, a damaged line with `ScriptMutationJournalInvalid: <line>`. Rejected with `-NoCache` or `-NoInputCache` (`ScriptMutationResumeConflict`). See the risks below. |
| `WorkspaceRoot`, `ScriptsRoot`, `TestsRoot`, `TargetsPath` | Roots and targets file. `ScriptsRoot` is copied, never modified. The pinned tools and the report root come from `WorkspaceRoot`. |
| `Offline` | Requires the pinned tools to be cached already. |
| `CacheDirectory` | Incremental cache root. Default: `<WorkspaceRoot>/.cache/script-mutation` (ignored by Git). |
| `NoCache` | Runs every mutant with all cache reads and writes disabled. |
| `NoInputCache` | Runs every mutant and baseline afresh and saves fresh cache entries. Supports `-PruneCache`. Combining it with `-NoCache` is rejected. |
| `NoDefenderExclusion` | Keeps Microsoft Defender scanning the campaign's `<run>/tmp` directory. Otherwise, on Windows, that directory is excluded while the campaign lasts, through an elevated guardian outside the campaign's process tree: started directly in an elevated session, through one elevation prompt in an interactive run, not at all in an unelevated `-Headless` run. |
| `PruneCache` | After a complete campaign, deletes every cache document this run did not key. Documents of targets left out by `Target` are deleted too, so prune a cache dedicated to the selected targets (CI gives each target its own cache directory). Rejected with `NoCache` (`ScriptMutationCacheOptionsConflict`). |

Targets file:

```powershell
@{ Targets = @(
    @{ Name = 'ScriptsTests'; Module = 'lib/ScriptsTests.psm1'; Functions = @('Get-QuietScriptsTestPlan', '...')
       UnitTestFiles = @('unit/lib/ScriptsTests.Tests.ps1'); Break = 100 }
) }
```

`Module` must be `lib/<name>.psm1`. `UnitTestFiles` must exist under `unit/`. `Break` is an integer from 0 to 100. The optional `Inputs` lists globs, relative to the repository, of the files outside `scripts/` and `test/scripts/` that the unit tests read (`*` within a segment, `**` across segments). It must be a non-empty list without duplicates, `.`, `..` or absolute paths. Any other key, a duplicate name or a function that is not defined exactly once fails before the run starts (`ScriptMutationTargetsInvalid: <reason>`, `ScriptMutationFunctionMissing`).

Mutators are listed in [ScriptMutators.psm1](lib/ScriptMutators.md):

| Mutator | Mutation |
| --- | --- |
| EqualityOperator | `-eq`/`-ne` swapped. `-lt`, `-le`, `-gt` and `-ge` become their boundary and negated forms. The `c`/`i` prefix is kept. |
| LogicalOperator | `-and` and `-or` swapped. |
| Regex | `-match` and `-notmatch` swapped. |
| BooleanLiteral | `$true` and `$false` swapped. A `!` or `-not` negation is removed. |
| ConditionalExpression | An `if`, `elseif` or ternary condition becomes `$true` or `$false`. A loop condition becomes the value that stops the loop. |
| StringLiteral | A quoted string becomes `''`, and an empty one becomes a marker. Bare words and hashtable keys are kept. |
| ArrayDeclaration | `@(...)` becomes `@()`. |
| BlockStatement | A non-empty block becomes `{}`. `throw`, `continue` and `break` are removed. `return <value>` becomes `return`. |
| MethodExpression | `StartsWith`/`EndsWith`, `ToUpper*`/`ToLower*` and `Min`/`Max` swapped. A standalone `.Add(...)` statement is removed. |

Nodes inside attributes (`[ValidateSet(...)]`, `[Parameter(...)]`, type constraints) are never mutated.

```mermaid
flowchart LR
    E[Invoke-ScriptsMutation.ps1] --> R[Read-QuietScriptMutationTargets + mutant count]
    R --> T[Initialize-QuietTestTools: pinned Pester]
    T --> W[Hidden worker + monitor]
    W --> S[Copy scripts/ into N slots, one persistent pwsh each]
    S --> H{Cached outcome for the mutant key?}
    H -- yes --> K
    H -- no --> Q{Baseline already proven on this machine?}
    Q -- yes, with its proven splits --> M
    Q -- no --> B{Baseline twice: unmutated unit tests pass, same count?}
    B -- no --> C[Crash: ScriptMutationBaselineFailed, incomplete report of the finished targets]
    B -- yes --> F[Prove each function's Focus then Rest split on the unmutated tests]
    F --> M[Each mutant: write into an idle slot, run its function's blocks first, then the rest, with bail, restore]
    M --> K[Killed / Survived / Timeout / CompileError]
    K --> P[report.json, report.md, mutants.json, cache writes, optional prune]
    P --> V{Every target >= Break?}
```

Classification:
- **Killed.** A failing test, a crash or a worker error.
- **Survived.** A complete passing run, even one where every test was skipped.
- **Timeout.** The per-mutant deadline, `max(60, 3 × baseline + 30)` seconds, was reached. This outcome blocks `Break = 100`.
- **CompileError.** The mutated source fails to parse. This outcome blocks `Break = 100`.

At `Break = 100`, the score is killed divided by all non-equivalent mutants. The exact counts determine the verdict, with at least one executed mutant and every non-equivalent mutant killed. Below `Break = 100`, the legacy formula counts timeouts as detected, excludes compile errors and assigns 100 to a target without valid mutants.

## Dependencies and side effects

Delegates to [Invoke-ScriptsMutation.psm1](lib/Invoke-ScriptsMutation.md), which uses [ScriptMutation.psm1](lib/ScriptMutation.md), [ScriptMutationCache.psm1](lib/ScriptMutationCache.md), [ScriptMutationSlot.psm1](lib/ScriptMutationSlot.md), [ScriptsWorker.psm1](lib/ScriptsWorker.md) and [RunToolCache.psm1](lib/RunToolCache.md).

Side effects:
- prepares or downloads the pinned Pester into `.cache/test-tools`;
- creates the run directory under the `scripts-mutation` report root, with `request.json`, `status.json`, `summary.json`, `report.json`, `report.md`, `mutants.json`, the `mutants.jsonl` journal and the worker logs (`logs/` keeps the stderr of a slot that crashed or was killed);
- creates `<run>/tmp`, the campaign's temporary directory: the worker and every slot worker use it as `TEMP`, `TMP` and `TMPDIR`, so Pester's `TestDrive` and the files mutant runs create stay there, and `scripts/` is copied once per slot under `<run>/tmp/slots`;
- on Windows, unless `-NoDefenderExclusion` is set, excludes `<run>/tmp` from Defender for the campaign through [Fix-WindowsDefender.psm1](lib/Fix-WindowsDefender.md). Before this, Defender scanned every slot copy, fixture repository and mutant written, which cost about two processor cores during a campaign;
- deletes `<run>/tmp` in a `finally` block, read-only fixture files included, then removes the exclusion, whether the campaign passes, fails, times out or is interrupted. A refused exclusion or a failed deletion or removal is reported and the campaign goes on;
- starts the hidden worker, the visible monitor unless `-Headless` is set, and `ThrottleLimit` hidden slot workers, restarted after a crash or timeout and recycled after `RecycleAfter` jobs;
- reads and writes `<CacheDirectory>/<xx>/<key>.json` by default. `-NoInputCache` bypasses reads and keeps writes. `-NoCache` disables both. `-PruneCache` deletes documents this campaign did not key.

`-WhatIf` returns before any validation output, tool preparation, directory, Defender change or process. Nothing is staged, committed or published.

## Critical review and verdict

- **Isolation.** A mutant is written only into a slot copy. The engine, the test runner and the test helpers always load from the trusted repository. `QUIETCLI_SCRIPTS_ROOT` points the tests at the slot, so only the library under test is mutated.
- **Unit tests only.** Integration tests start child processes from the trusted scripts tree, so they cannot see the mutant. A target's `UnitTestFiles` must therefore assert its behavior directly.
- **Baseline first.** Without a passing unmutated run, every mutant would look killed. The campaign stops with `ScriptMutationBaselineFailed` instead.
- **Journal.** Each final outcome (equivalent, compile error, cached, resumed or run) is appended to `<run>/mutants.jsonl` as soon as it is known: one UTF-8 line ended by LF, flushed to disk, with `Id`, `Target`, `Function`, `Mutator`, `Line`, `Column`, `Original`, `Replacement`, `Status`, `Seconds`, `Cached`, `Key` and, for an equivalent, `Reason`. A worker killed while writing leaves at most one line without its LF; readers skip it. The journal survives a killed worker, so the survivors already reached are never lost. `mutants.json` stays, written with the reports.
- **Partial report.** A campaign that stops (failed baseline, slot state leak, corrupted slot, its own deadline) still writes `report.json`, `report.md` and `mutants.json`. The report scores only the targets it finished, is `Incomplete` and never `Passed`, and its `Crash` names the target it stopped in, the error and the targets never run. `Partial` adds the outcomes already recorded in the target it stopped in, unscored: `Recorded` of `Total` mutants, the status counts and the `Survivors`, also listed in `report.md` under `Partial target`. At its deadline the worker stops scheduling, abandons the mutants still running (they have no outcome and run again on resume), ends with the `Timeout` state and `ScriptMutationDeadline: …`. When the supervisor still kills the worker, or the worker dies without a report, the launcher rebuilds that report from `mutants.jsonl` (`ScriptMutationWorkerStopped: state=<state> …`), Incomplete even when every target recorded all its mutants. [Assert-ScriptMutationShards](Assert-ScriptMutationShards.md) rejects every such report as `ScriptMutationShardIncomplete`.
- **Resume risks.** A resumed outcome is reused only under its current key, which covers the engine (Pester, PowerShell, platform, the test-running modules), the target's source closure, its tests and support files, its declared `Inputs` and the mutant. Everything else is trusted, as with the cache: an undeclared file a test reads, the environment, the tools on `PATH`, and the machine and its load, so a `Timeout` of a loaded machine is reused as is (the cache never keeps one). The seed is kept from the earlier run by default; a different `-Seed` mixes outcomes of two seeds in one report. A resumed outcome counts as `Cached` in the report. Qualify with `-NoCache`, which refuses `-Resume`. A baseline runs only when a target has a mutant to run. A passing baseline is cached with its test count and duration, which sets the mutant timeout. Its key adds the machine identity (host name and processor count, hashed) to the engine and target fingerprints. A later campaign on the same machine, with the same sources and tests, reuses it (`Progress: Baseline <target> reused`). A cache restored on another machine, such as a CI runner, never matches, so the baseline runs there again. Nothing about it is committed.
- **Equivalent mutants.** Some mutants cannot change behavior, for example `-ge` instead of `-gt` on a value that can never equal the boundary. Investigate every survivor. Add the missing assertion, or declare the equivalence in the target's `Equivalent` list of `mutation.targets.psd1`. Each entry is `{Function, Mutator, Original, Replacement, Reason}`, plus an optional `Platform` (`Windows`, `Linux` or `MacOS`) for a mutant that is only equivalent there, such as `$IsWindows` forced to its own value. An entry matches by exact text inside its function, so it covers every identical mutant of that function. A declared mutant is not run and is reported as `Equivalent`, outside the score. An entry that matches no mutant fails the campaign, so a declaration cannot outlive its code. Never lower `Break`.
- **Persistent workers.** Pester is imported once per slot. Before every job the slot resets environment variables, globals, the location and the modules under test, and runs the tests in a new scope; the second baseline run proves that reset for each target. A worker damaged by a run is detected (`Corrupted`) and the mutant replayed on a fresh one.
- **Bail.** A mutant run stops at its first failing test: one failure is enough to kill it.
- **Incremental cache.** A key covers the engine, the target's source closure, its tests and support files, its `Inputs` and the mutant itself (see [ScriptMutationCache.psm1](lib/ScriptMutationCache.md)). Only `Killed` and `Survived` outcomes and passing baselines are cached. A unit test that reads a repository file must declare it in `Inputs`, otherwise an edit of that file would not invalidate the cache. The same files, when they lie outside the scripts root, are copied into every slot before the target runs.

Tests: `test/scripts/unit/lib/ScriptMutationCache.Tests.ps1` and `ScriptMutationSlot.Tests.ps1` (see their docs), `test/scripts/unit/lib/ScriptMutators.Tests.ps1` (each mutator, attribute exclusion, a property that every mutant of a generated program is exact and parses) and `test/scripts/unit/lib/ScriptMutation.Tests.ps1` (mutant ids and order, application, classification, timeout, score property, targets validation and fuzzing, report and Markdown). `test/scripts/integration/entrypoints/Invoke-ScriptsMutation.Tests.ps1` runs the real entry point on a fixture library. A strong test kills every mutant, a weak test leaves the expected survivors, and a failing baseline between two targets stops the campaign with an incomplete report of the first one. A second run reuses every outcome, `-NoCache` reruns everything, an edit of the mutated function invalidates its mutants, and `-PruneCache` keeps exactly the documents still keyed. Every outcome is journaled in `mutants.jsonl`; with the cache deleted, `-Resume` reuses all of them with the earlier seed, and an edited test file reruns only its target. A campaign whose worker reaches its deadline ends with an incomplete report naming its partial target. Invalid targets and invalid resumes are rejected before any directory exists, and `-WhatIf` writes nothing.

<!-- script-contract:begin -->
## Execution contract

Purpose: Stryker-style mutation testing of scripts/lib targets: each mutant runs the target's unit tests in an isolated scripts copy on a persistent slot worker, reusing cached outcomes.

Boundary: **Executable**. Preview API: **ShouldProcess**. Guarded functions: 0.

See [the complete review](preview-support.md) for orchestration guards, delegated effects and static-analysis limits.
<!-- script-contract:end -->

<!-- credits:begin -->
## Credits

This document is covered by the mandatory [CREDITS.md](../../CREDITS.md), which records the licenses of all softwares which have QuietCli companions
<!-- credits:end -->
