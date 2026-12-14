# Invoke-ScriptsTests.psm1

<!-- script-source:begin -->
Source file: [`lib/Invoke-ScriptsTests.psm1`](../../../scripts/lib/Invoke-ScriptsTests.psm1)
<!-- script-source:end -->

Implements [Invoke-ScriptsTests.ps1](../Invoke-ScriptsTests.md). It exports `Invoke-QuietScriptInvokeScriptsTests` (launcher), `Invoke-QuietScriptsTestWorker` (single-process worker body) and `Invoke-QuietScriptsParallelTestWorker` (parallel worker body). Import defines the commands without running anything.

## Purpose and usage

The launcher performs these steps in order:
1. Validates the plan, the coverage targets and the monitor platform before any effect. The platform comes from the private adapter `Test-QuietScriptsTestsWindowsHost`, which tests replace to cover both platforms anywhere.
2. Prepares the pinned Pester through `Initialize-QuietTestTools`.
3. Creates a new run directory, by default `<report root>/scripts-tests/<UTC yyyyMMdd-HHmmss>-<6 random hex digits>`. A relative `-RunDirectory` is resolved against the PowerShell location, not the process directory: an editor terminal starts with a lower-case drive letter there, and `TestDrive`, which lives under the run directory, would then differ in case from every path a test resolves from its location.
4. Writes `request.json` (plan, seed, roots, pinned module path, Pester configuration, worker count from `-ThrottleLimit` and the run's `tmp` directory).
5. Unless `-NoDefenderExclusion` is set, on Windows, asks [Fix-WindowsDefender.psm1](Fix-WindowsDefender.md) to exclude `<run>/tmp` from Defender scanning; it removes that exclusion in a `finally` block once the worker ends. A refused or failed exclusion is reported and the run goes on. In the same `finally` block, before the exclusion is removed and with or without one, `<run>/tmp` is deleted through [`Remove-QuietScriptsTemporaryDirectory`](ScriptsWorker.md); a failed deletion prints `Temporary directory: removal failed (<reason>); delete <path>`.
6. Hands the worker to [ScriptsWorker.psm1](ScriptsWorker.md): the parallel worker when there are several workers, the single-process one otherwise. Under `-Coverage` the parallel worker starts one process per group of files, merges the commands the groups executed and applies the threshold to the whole: see [ScriptsTestShards.psm1](ScriptsTestShards.md). It starts a hidden UTF-8 `pwsh` worker with redirected `worker.stdout.log` and `worker.stderr.log`, opens the visible monitor unless `-Headless` is set, and supervises the worker through `Wait-WorkspaceWorker`.

It returns `{State, Passed, Failed, Partial, Seed, RunDirectory, Report, Incomplete, ExitCode}`.

The worker performs these steps:
1. Writes the `Running` status.
2. Sets `TEMP`, `TMP` and `TMPDIR` to the run's `tmp` directory, then `QUIETCLI_TEST_SEED`, `QUIETCLI_SCRIPTS_ROOT` and `QUIETCLI_WORKSPACE_ROOT`.
3. Imports Pester globally from its pinned path and requires exactly one loaded instance, version 6.3.0 (`ScriptsTestPesterVersionMismatch` otherwise). When the configuration enables the test result, Pester's own export is turned off and the worker writes the JUnit report itself once its texts are XML-safe; a disabled test result writes no report at all.
4. Runs one `Invoke-Pester` from an empty dynamic module, not from this module.
5. Saves `report.json`, the terminal `status.json` and `summary.json`.

The parallel worker sets the same temporary directory, which every item's worker inherits, plans the work items with [ScriptsTestShards.psm1](ScriptsTestShards.md) from the newest `durations.json` beside the run, runs them, prints one progress line per finished item, and saves the merged `report.json`, `results.junit.xml`, `durations.json`, status and summary. Both workers print the structured failure details through the private `Write-QuietScriptsTestFailures`.

An exception becomes a `Crash` status. A timeout or a missing summary is recorded by `Wait-WorkspaceWorker` as `Timeout` or `Crash`.

## Dependencies and side effects

Imports ScriptsTests, RunToolCache, WorkspaceJson, ReportPaths, ScriptsWorker, ScriptsTestShards and Fix-WindowsDefender. Its side effects are those listed for [Invoke-ScriptsTests.ps1](../Invoke-ScriptsTests.md): the tool cache, the run directory, and the worker and monitor processes. The environment variables are set only inside the worker.

## Critical review and verdict

The worker command is passed as `-EncodedCommand` by ScriptsWorker, so paths with quotes or spaces cannot change the argument vector.

Pester runs the test files in its caller's session state. Called from this module, the trusted `ScriptsTests.psm1` imported here would shadow the copy the tests import from `QUIETCLI_SCRIPTS_ROOT`, and every mutant of that library would survive. The empty dynamic module's command lookup falls through to the global scope, so the tests see what they import. Pester is imported globally so that `Describe` in that scope resolves to the pinned instance instead of autoloading another Pester from `PSModulePath`, which would start a second, nested run. The integration test asserts both points: the copy is resolved and exactly one Pester is loaded.

The integration test drives the real entry point in a child process against fixture suites. `test/scripts/unit/lib/Invoke-ScriptsTests.Tests.ps1` also tests both exports directly. The orchestrator runs with a supervisor double and covers the scripts root, existing run directories, the request and supervisor arguments, partial and incomplete runs, the generated seed, the default report directory, coverage and the monitor platform rule. The worker runs in its own pwsh with the pinned Pester for a green run, a failing run with structured failure details, and a crash on a Pester version mismatch. The orchestrator tests also cover the worker count and choice, the coverage fallback to one process, and the Defender exclusion: entered and removed even when the worker fails, a refused or failed exclusion reported, and `-NoDefenderExclusion`; Defender itself is always a double. The worker tests also cover a disabled test result (nothing written, even relative to the working directory), a failure message holding control characters, and an unreadable request (both workers stop before writing anything). The parallel worker runs in its own pwsh over four files with a recorded duration that splits one of them: a passing file in two parts, a failing file, a file whose worker dies and a file that reads the run status while the others finish. It checks the merged report and JUnit (both parts kept), durations, the order of the first item, the progress lines with parts and crashes, the live status, the temporary directory its workers see, that name and tag filters keep files whole, and that an unplannable run is recorded as a crash. `Set-QuietScriptsTestTemporaryDirectory` and `Write-QuietScriptsTestFailures` are tested directly. The module is the `InvokeScriptsTests` mutation target (Break 100).

Design note: `Initialize-QuietTestTools` runs before the run-directory collision check, so a rejected run directory can still trigger a tool download.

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
