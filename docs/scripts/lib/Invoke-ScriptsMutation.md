# Invoke-ScriptsMutation.psm1

<!-- script-source:begin -->
Source file: [`lib/Invoke-ScriptsMutation.psm1`](../../../scripts/lib/Invoke-ScriptsMutation.psm1)
<!-- script-source:end -->

Implements [Invoke-ScriptsMutation.ps1](../Invoke-ScriptsMutation.md). It exports the launcher `Invoke-QuietScriptInvokeScriptsMutation`, the worker body `Invoke-QuietScriptsMutationWorker`, `Copy-QuietScriptsMutationTree` and `Copy-QuietScriptsMutationInputs`. Import defines the commands without running anything.

## Purpose and usage

The launcher performs these steps in order:
1. Rejects `-NoCache` with `-NoInputCache` or `-PruneCache` (`ScriptMutationCacheOptionsConflict`), then validates the roots, the targets and the `-Target` selection.
2. Generates the mutants once to fail early on a missing function.
3. Checks the monitor platform.
4. Prepares the pinned Pester.
5. Creates the run directory (a relative `-RunDirectory` is resolved against the PowerShell location, as for the script tests) and its temporary directory `<run>/tmp`, and writes `request.json`, with `TempDirectory`, the cache directory (`<WorkspaceRoot>/.cache/script-mutation` by default, empty with `-NoCache`) and the input cache and pruning flags.
6. On Windows, unless `-NoDefenderExclusion` is set, asks [Fix-WindowsDefender.psm1](Fix-WindowsDefender.md) to exclude `<run>/tmp` (stale exclusions of killed campaigns under the `scripts-mutation` report root are removed first). A refused or failed exclusion prints `Defender exclusion: not applied (<reason>)` and the campaign goes on.
7. Hands the worker to [ScriptsWorker.psm1](ScriptsWorker.md). In a `finally` block it then deletes `<run>/tmp` with [`Remove-QuietScriptsTemporaryDirectory`](ScriptsWorker.md), which clears read-only attributes first (fixture git objects), while still excluded, and removes the exclusion. A failed deletion prints `Temporary directory: removal failed (<reason>); delete <path>`; a failed removal leaves the exclusion to the next campaign's stale cleanup.
8. Returns `{State, Passed, Incomplete, Seed, RunDirectory, Report, Markdown, Targets, ExitCode}`. `ExitCode` is 0 only for a `Success` state with every target at or above its break. `Incomplete` is true without a report or with an incomplete one, whose stop (`Mutation stopped: target=… not-run=…; <error>`) is printed after the scores of the finished targets.

The worker performs these steps:
1. Points its own `TEMP`, `TMP` and `TMPDIR` at the request's `TempDirectory` (a request without one fails with `ScriptMutationRequestInvalid: TempDirectory`), so every slot worker it starts inherits it. It then copies the scripts root into `ThrottleLimit` slots under `<TempDirectory>/slots` (`Copy-QuietScriptsMutationTree`, which skips links), and starts one persistent [slot worker](ScriptMutationSlot.md) per copy.
2. For each target, copies its `Inputs` files that lie outside the scripts root into every slot, at the same repository path (`Copy-QuietScriptsMutationInputs`; a slot directory stands for the repository root, and an earlier copy is overwritten). A library that finds a repository file from its own location, such as the pinned YAML parser under the Core module's resources, then finds it in the slot. It then generates the mutants and records the unparsable ones as `CompileError`.
3. With the cache enabled, computes every mutant's key ([ScriptMutationCache.psm1](ScriptMutationCache.md)) and reuses each cached `Killed` or `Survived` outcome when cache reads are enabled. A fully cached target skips the baseline and mutant executions. `-NoInputCache` bypasses both kinds of cached evidence, so fresh baselines and outcomes can be saved.
4. Runs the unmutated baseline twice in slot 0. Both runs are live: the worker follows slot 0's output log and prints each test as it ends, `[<mark>][<target> baseline][<block> > <test>]`, with the marks of [ScriptsTestShards](ScriptsTestShards.md). The first run must pass with at least one test (`ScriptMutationBaselineFailed`). The second must pass the same number of tests in the same worker (`ScriptMutationSlotStateLeak`), which proves the reset between runs works for this target. The per-mutant deadline comes from the slower of the two. Then, for each function with its own test blocks ([`Get-QuietScriptMutationFocus`](ScriptMutation.md)), it runs the unmutated tests split into Focus then Rest on every slot at once. A split is kept only when it passes with exactly the baseline test count, otherwise `Progress: Focus dropped <target> | <function> …` is printed and that function's mutants run unsplit. The kept functions are cached with the baseline, so a reused baseline also reuses its splits (`focused=<n>`).
5. Reads the target's [Windows-only lines](ScriptsTests.md#windows-only-lines) with `Get-QuietScriptsCoverageExclusions`. Then writes each remaining mutant into an idle slot's copy and submits it with bail-on-first-failure, split into its function's Focus then Rest phases when that split was kept. When the outcome arrives, the original bytes are restored. Both writes go through `Write-QuietScriptsMutantSource`: on Windows a file another process briefly holds is retried up to 9 times, 50 ms apart. Outside Windows, `Get-QuietScriptsMutantPlatformStatus` turns a `Survived` outcome on a Windows-only line into `Equivalent`, with the reason that no test reaches the line off Windows and that a Windows run mutates it. Every other outcome, and every outcome on Windows, is kept as it is.
6. Restarts a slot that crashed or timed out, and recycles every slot after `RecycleAfter` jobs. A `Corrupted` outcome replays the mutant once on a fresh slot, then fails with `ScriptMutationSlotCorrupted`.
7. Writes each new `Killed` or `Survived` outcome to the cache.
8. Writes `report.json`, `mutants.json` and `report.md`. With `-PruneCache`, it then deletes every cache document no key of this campaign uses. This happens only here, after every selected target was keyed, so an aborted campaign never prunes.
9. Writes the terminal `status.json` and `summary.json`, stops the slots and deletes the copies. While it runs, `status.json` counts killed and timed-out mutants as `Passed` and survivors as `Failed`, and its `Counters` (`Killed`, `Survived`, `Timeout`, `Cached`) fill the monitor's columns; the progress line itself stays `Progress: Mutate <target> | <done>/<total> <mark> <mutator> L<line>`, the mark `✓` killed, `✗` survived, `∞` timeout, or the status name otherwise. `Expected`, the monitor's `Total`, adds up the mutants each planned target runs, cached and equivalent ones excluded, and stays partial (`+`) until the last target is planned.

When the campaign stops before step 8 (a failed baseline, a slot state leak, a corrupted slot or any other error), the worker still writes `report.json`, `mutants.json` and `report.md` before it reports the crash. The report scores only the targets finished in request order and is `Incomplete`, with `Crash = {Target, Error, NotRun}`. `mutants.json` also holds the outcomes already reached in the target that stopped, which the cache keeps too. The status case reads `Mutation campaign stopped in <target>; <finished> of <total> targets finished`. A failure after the reports were written (a prune) keeps the complete report and only sets the `Crash` state.

`Passed` and `Failed` in the status count detected and surviving mutants. Each target in the report carries `Cached`, the number of outcomes reused.

## Dependencies and side effects

Imports ScriptMutation, ScriptMutationCache, ScriptsTests (Windows-only lines), ScriptMutationSlot, RunToolCache, WorkspaceJson, ReportPaths, ScriptsWorker (supervision and `Remove-QuietScriptsTemporaryDirectory`) and Fix-WindowsDefender. `Test-QuietScriptsMutationWindowsHost` is the platform adapter the tests replace. Its side effects are those listed for [Invoke-ScriptsMutation.ps1](../Invoke-ScriptsMutation.md).

## Critical review and verdict

A slot runs one mutant at a time, and the original bytes are written back before the slot is reused, so two mutants never share a source. The engine fingerprint in every cache key includes Pester, PowerShell, the platform and the hashes of `ScriptMutationSlot.psm1` and `ScriptsTests.psm1`, so a change to how tests run invalidates the whole cache. An exception in the worker becomes a `Crash` status with the message and an incomplete report of the finished targets, and the slots are still stopped and deleted. The integration test drives the real entry point on a fixture library. `test/scripts/unit/lib/Invoke-ScriptsMutation.Tests.ps1` also tests the exports directly:
- `Copy-QuietScriptsMutationTree`: nested and empty directories, skipped links, and a refused overwrite.
- `Copy-QuietScriptsMutationInputs`: inputs copied beside the scripts copy with their repository paths, the scripts copy left alone, an earlier copy overwritten, and nothing without inputs or without a match.
- `Write-QuietScriptsMutantSource`: exact bytes, a held file retried until released, the last failure raised after nine waits, and any other failure raised without waiting.
- `Get-QuietScriptsMutantPlatformStatus`: a survivor on a Windows-only line is equivalent on Linux and macOS, and kept on Windows, on an unmarked line, and for killed or timed-out mutants.
- The worker rejects a request without a temporary directory before changing `TEMP`.
- The Defender exclusion, with doubles: applied for `<run>/tmp` and removed after the directory was deleted, also when the worker throws and in an interactive run; not applied, removal and deletion failures reported; nothing with `-NoDefenderExclusion` or elsewhere than Windows.
- The orchestrator, with a supervisor double: cache option conflicts, missing roots, unknown targets, stale equivalents, existing run directories, the request content, cache on/off/prune, target selection, failed, missing and incomplete reports.
- One real headless campaign, which runs the worker on a strongly tested fixture target. Its baseline includes a test asserting that the slot's `TEMP` and `TestDrive` are the campaign's `<run>/tmp`, and `<run>/tmp` is gone afterwards.

<!-- script-contract:begin -->
## Execution contract

Purpose: Tells whether this process runs on Windows (adapter replaced by test doubles).

Boundary: **Library**. Preview API: **Library**. Guarded functions: 0.

See [the complete review](../preview-support.md) for orchestration guards, delegated effects and static-analysis limits.
<!-- script-contract:end -->

<!-- credits:begin -->
## Credits

This document is covered by the mandatory [CREDITS.md](../../../CREDITS.md), which records the licenses of all softwares which have QuietCli companions
<!-- credits:end -->
