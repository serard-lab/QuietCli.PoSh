# tooling-ci.yml

<!-- workflow-source-sha256: 64296910E356E1D875F373A14049031836A057FBD74BC9B20661C3FD4007FC41 -->

## Purpose

Reusable private repository-automation qualification, run once independently of the product matrix. Tooling.Tests owns its .psm1 catalogue and metadata; Core.Tests retains private assertion helpers. The single complete tooling build supplies the independently declared Distribution.Tests catalogue. Test-CoreIndependence -Suite Distribution -SkipBuild verifies/copies Core/Core.Tests libraries to an owned checkout without Git, then runs every distribution case once, without another build. The script tests run on Windows, Ubuntu and Alpine; the script mutation runs [PSMutant](https://github.com/Fortigi/PSMutant) over the `scripts/lib` modules in balanced batches and requires 100 % with no survivor on each. Measurements and product profiling occur on separate runners.

A separate job builds and runs complete Core qualification in a fresh source copy without the real Git module. Git remains an executable fixture dependency. It uses a short temporary path to avoid Windows native-library path limits. Saved evidence records the isolated source/binary identity and generated scripted companion regression.

The automation job's displayed name explicitly includes distribution independence. Its separately
identified `distribution_independence` step runs the complete Distribution catalogue in the owned
Git-free source copy. A passing Tooling catalogue followed by a failed distribution probe still
fails the job; the named step distinguishes those results without weakening qualification.

The automation job prepares no profiler: it runs no profiled suite. The run-profile tooling is a set of `scripts/` modules, qualified by the script tests and the script mutation. The script mutation performs no product build or import. New native build jobs reuse the common NuGet cache.

## Scope and selection

Optional `workflow_call` inputs choose what runs and how the mutation jobs execute. Callers that pass no inputs, such as `ci.yml`, keep the full incremental campaign.

| Input | Default | Values |
| --- | --- | --- |
| `scope` | `full` | `full` runs every job. `scripts` runs only the script tests and the script mutation. |
| `script_tests` | `all` | `all`, or a JSON array of test files relative to `test/scripts`. |
| `script_test_workers` | `[]` | JSON array of distinct worker counts, from 1 to 64. The script tests run once with each; an empty array selects the processors of the runner minus one, at least one. |
| `script_mutation_targets` | `all` | `all`, or a JSON array of module names from `test/scripts/psmutant.config.json`. |
| `script_mutation_no_input_cache` | `false` | `true` skips the cache restore and runs every selected mutant again (`-RefreshCache`). The batch still saves its new report. |
| `mutation_parallel` | `true` | `false` runs one batch at a time, each with one PSMutant worker. |

`companions-ci.yml` passes `scope: scripts` when only `scripts/` or `test/scripts/` changed. It then passes the files and modules those changes reach, as computed by [ScriptsImpact](../../scripts/lib/ScriptsImpact.md). In that case `core-independence` and `tooling` are skipped. A manual `Tooling` dispatch of `companions-ci.yml` runs them again.

The `script-selection` job always runs. It validates the inputs with `Resolve-QuietScriptsCiSelection` and expands `all` to every test file and every module. Its outputs are:

- `tests`;
- `run_tests`;
- `workers`, a JSON array of worker counts, `[0]` by default;
- `requires_build`;
- `targets`, a JSON array of module names;
- `batches`, a JSON array of `{name, targets}`, one entry per mutation job;
- `run_mutation`.

An invalid scope, an unknown name, an invalid worker count, or a `full` scope with a partial selection fails this job, and therefore the workflow.

## Script tests and script mutation

Two jobs run the script tests when `run_tests` is true, each with its own bound:

- `script-tests` runs [Invoke-ScriptsTests](../../scripts/Invoke-ScriptsTests.md) on the runner itself, on `windows-2025` and `ubuntu-26.04`, within 120 minutes.
- `script-tests-alpine` runs the same selection on Alpine musl x64, on `ubuntu-26.04` through [Invoke-ContainerScriptsTests](../../scripts/Invoke-ContainerScriptsTests.md) `-ContainerRuntime docker -Pull`, within 150 minutes. The guest is the official .NET SDK Alpine image of `SCRIPTS_TESTS_IMAGE`: its tag follows `global.json` and its index digest pins it, and `ContainerScriptsTests.Tests.ps1` fails when the tag and `global.json` part ways. The host only restores and verifies the pinned tool archives; the guest installs them offline, restores the workspace and builds Core and Git itself unless the selection needs no build (`-SkipBuild`). Its report lands under `artifacts/script-tests/guest`.

Both are matrices with one row per worker count (`fromJson` of the `script-selection` workers, `fail-fast: false`), passed as `-ThrottleLimit`. The default, 0, becomes every processor of the runner but one, at least one; names and artifacts show it as `auto`. Outside GitHub, on a workstation or in a container on it, `Invoke-ScriptsTests.ps1` leaves two processors free. The [script test checkboxes](../../README-pull-request-ci.md#script-test-workers) of a pull request request other counts. The deadlines leave room for one worker, which runs every file in a row.

How each job runs depends on the selection:

- With `all`, it runs every test with `-Headless -Coverage`. This is the only qualifying run with coverage.
- Otherwise it runs `-Headless -Path <selected files>`. That is a partial run, without coverage, because coverage is global.

Its tools come from [Initialize-TestTools](../../scripts/Initialize-TestTools.md), after the `cache-test-tools` action has restored the pinned archives. The archives are keyed by OS and the hash of `scripts/lib/RunToolCache.psm1`, and each SHA-256 is re-verified before extraction.

Some test files drive git through `quiet` and declare `#ScriptsImpact: RequiresBuild`, such as the [Start-QuietWorkBranch](../../scripts/Start-QuietWorkBranch.md) integration tests. When one is selected, a `script-tests` row restores the workspace and uses the shared PR artifact or builds the Git suite on a standalone run. Full functional tooling uses the same PR artifact. The Core independence job builds and runs in its own copy with Git source absent.

The `cache-nuget` action runs for the Core independence build, standalone functional tooling and standalone script tests whose selected cases require a build.

Each `script-tests` row uploads its report, JUnit, coverage and log as `serard-lab-quietcli-script-tests-<os>-workers<count>-<sha>-attempt<n>`, and `script-tests-alpine` as `serard-lab-quietcli-script-tests-alpine-workers<count>-<sha>-attempt<n>`, with the guest's files under `guest/`.

The `script-mutation` matrix has one job per batch of selected modules (`fromJson` of the `script-selection` batches), with `fail-fast: false`, on `ubuntu-26.04` within 150 minutes. It runs when `run_mutation` is true and the script tests allow it:

- It waits for every `script-tests` and `script-tests-alpine` row. Mutants measure the tests, so they say nothing while a test fails.
- When a row fails, no batch starts. `script-mutation-complete` then fails with `ScriptMutationShardJobsRequired`: a campaign that did not run is never a success. A defect that only the mutation shows appears in the next run.
- When the selection holds modules but no test, both test jobs are skipped and the batches start.

`Get-QuietScriptMutationBatches` of [ScriptsImpact](../../scripts/lib/ScriptsImpact.md) deals the configuration into twelve batches, `batch-01` to `batch-12`:

- Batches are balanced by duration. A module that lasts about two minutes or more without a previous report declares its `_minutes` in the configuration, as measured on GitHub; the others count for one minute.
- The longest module is dealt first. Each module goes to the batch with the fewest minutes so far.
- The batch of a module depends on the configuration alone, never on the selection. A run with a partial selection starts only the batches that hold a selected module.
- Appending a module at the end of `mutate` without `_minutes` moves no other module. Changing a `_minutes`, or inserting or removing a module, can move others to another batch, whose cache has no report for them. Update `_minutes` when one batch clearly outlasts the others, not at each run.

Each job prepares the pinned Pester and PSMutant with [Initialize-TestTools](../../scripts/Initialize-TestTools.md) `-Tool pester,psmutant`. It then restores the pinned YAML parser into the checkout with [Restore-CoreResources](../../scripts/Restore-CoreResources.md) `-IncludePackage yamldotnet`, from the resource archives that the `bootstrap` action restored. The tests of the workflow-map modules read it from the checkout, outside PSMutant's sandbox, so those modules declare it, with the resource lock, in `_inputs`.

The job then runs one [Invoke-ScriptsMutation](../../scripts/Invoke-ScriptsMutation.md) campaign for the whole batch: `-Headless -Offline -Target <modules> -Workers <n> -TimeoutSeconds 8400 -RunDirectory artifacts/script-mutation/<batch> -CacheDirectory .cache/script-mutation`, plus `-RefreshCache` when `script_mutation_no_input_cache` is set. `-Workers` is 0 by default: the processors of the runner less one, at most four. One PSMutant run dispatches every mutant from a single scheduler and stops scaling at about four workers, so the twelve batches supply the parallelism. With `mutation_parallel` false, it is 1 and the batches run one at a time. A failed campaign fails the step with `ScriptMutationBatchFailed: <batch>`, after the driver has printed the score of each module, each survivor and each failed gate condition.

The render step runs after the campaign, including after a failed step. [Export-CampaignReport](../../scripts/Export-CampaignReport.md) `-Kind ScriptMutation` reads the batch's `result.json` and writes `report.md` and `report.html`: a chart of killed, timed-out and surviving mutants per module, the score table and the survivors. It adds them to the job summary with the outcome of the step. The job uploads one artifact named for the SHA, batch and attempt: `result.json`, PSMutant's `report.json`, `report.md`, `report.html`, the run's `psmutant.config.json` and the worker logs.

Each batch keeps the previous PSMutant report of its selection in `.cache/script-mutation`:

- `actions/cache/restore` restores the newest cache of the same batch (prefix `serard-lab-quietcli-script-mutation-<os>-<batch>-`), unless `script_mutation_no_input_cache` is set. A pull request can read develop's cache but saves only into its own scope.
- PSMutant reuses the verdicts of a module whose key, its content, its tests and the scripts they run, did not change. The driver drops the cached report when a file that `_inputs` names changed.
- A partial selection is its own cache slot, keyed by the selected paths, so it never evicts the report of the whole batch.
- `actions/cache/save` stores the cache under a key unique to the run and attempt, even after a failed campaign. The driver saves only a complete report into it, never a partial one or a crash.

`script-mutation-complete` runs unless the workflow is cancelled or the selection succeeded with no module. A failed selection therefore still fails it.

1. It first requires the matrix itself to succeed (`ScriptMutationShardJobsRequired`).
2. It then downloads only this SHA and attempt's batch artifacts.
3. Finally, [Assert-ScriptMutationShards](../../scripts/Assert-ScriptMutationShards.md) `-Target <selected>` requires exactly the selected modules, each in a batch that passed, and uploads its receipt.

In the `scripts` scope, the result aggregates of the skipped full-only jobs read `skipped`. The caller relies on the reusable workflow's own result, which fails when any job fails.

## Validation and limits

An always-running result job observes the six jobs: core-independence, tooling,
script-tests, script-tests-alpine, script-mutation and script-mutation-complete. It exports
functional_result, mutation_result and completion_result through workflow_call.
Each result is the worst of its members:

- functional covers independence, tooling and both script test jobs;
- mutation covers the script mutation matrix;
- completion covers its completion job.

Mutation execution and exact module verification remain distinct.
The job writes only closed result strings through Write-ToolingResults.ps1.
Unknown or absent prerequisite fields become failure. A missing result job/output
also blocks the caller, which separately requires overall workflow success.
Cancellation may prevent hosted output delivery; missing evidence never qualifies.

Failures in any job fail this reusable workflow and its calling gate. Artifact uploads require started campaigns, so a skipped step cannot create an empty-artifact failure. Local partial tests do not establish the complete hosted campaign or a measured speedup. This workflow never publishes packages.

Ordinary tooling and independence artifacts select top-level JSON reports, receipts and diagnostic logs, plus isolated case-worker reports. They exclude nested fixture workspaces, binaries and generated packages. Functional tooling failures additionally upload their existing fixture trees under a separate seven-day diagnostic artifact; those trees are never uploaded on success. Missing required report evidence still fails the ordinary artifact upload. Product/release package artifacts are unaffected.

Native orchestration and test/smoke steps select checksum-pinned GA PowerShell through the local setup-powershell action. The jobs that also need the container runtime preset and the resource archives use the `bootstrap` action, which runs the three in that order. Linux guest images retain their own reviewed lock (Debian 7.7.0; accepted Alpine 7.6.10-r0 exception). The setup changes only the job PATH; it does not install a machine-wide host or enable optional Preview.

## Triggers

Reusable workflow_call from CI or the tooling-only entry point; no independent publication trigger.

## Scripts and effects

The Tooling suite runs with `-MaxConcurrency 4`, one worker per core of the standard Windows runner of a public repository. Its cases stay sequential: the budget only reaches the commit workspace case, whose eleven mutant workers ran two at a time for 5 min 8 s of the 12 min step (run 48713856434). Script tests with coverage run one worker per group of files and merge the commands the groups executed: see [Invoke-ScriptsTests](../../scripts/Invoke-ScriptsTests.md). The mutation_parallel input limits the batches and the PSMutant workers of each. Full tooling still requires the script mutation evidence of every module.

Uses the shared scripts/ entry points, discovered manifests, selected source-bound builds and private artifacts described above. Git identifies committed internal sources; generated execution receipts retain actual source hashes and dirty state. Pinned external resources retain their dedicated locks. Network access is limited to pinned dependency preparation, verified image caches and explicit GitHub evidence reads. No module publication occurs here.

## Mutation completion and artifact flow

```mermaid
flowchart TD
    F[Tooling functional runner] --> D[Distribution once with verified IL outputs]
    I[Separate Core source copy without Git] --> IC[Build and run full Core]
    T[Script tests on Windows, Ubuntu and Alpine] --> M[Script mutation: one PSMutant run per batch]
    M --> R[result.json per SHA, batch and attempt]
    R --> V[Every selected module once, each batch passing]
    V --> C[Completion receipt]
    D --> OK[Reusable workflow success requires all jobs]
    IC --> OK
    C --> OK
```

Ordinary tooling/independence reports retain fourteen days; failed functional fixture trees have a separate seven-day diagnostic artifact. The completion job downloads only the current SHA/attempt and requires every selected module. See [script responsibilities and dates](../README.md).
<!-- workflow-generated:begin -->

[Workflow source](../../../.github/workflows/tooling-ci.yml)

## Jobs and dependencies

Generated from the workflow by Sync-GitHubWorkflowsReadme.ps1. Conditions can skip jobs; edges express declared needs.

~~~mermaid
flowchart TD
    event["Triggers: workflow_call"]
    job_core_independence["core-independence"]
    job_results["results"]
    job_script_mutation["script-mutation"]
    job_script_mutation_complete["script-mutation-complete"]
    job_script_selection["script-selection"]
    job_script_tests["script-tests"]
    job_script_tests_alpine["script-tests-alpine"]
    job_tooling["tooling"]
    event --> job_core_independence
    job_core_independence --> job_results
    job_tooling --> job_results
    job_script_tests --> job_results
    job_script_tests_alpine --> job_results
    job_script_mutation --> job_results
    job_script_mutation_complete --> job_results
    job_script_selection --> job_script_mutation
    job_script_tests --> job_script_mutation
    job_script_tests_alpine --> job_script_mutation
    job_script_selection --> job_script_mutation_complete
    job_script_mutation --> job_script_mutation_complete
    event --> job_script_selection
    job_script_selection --> job_script_tests
    job_script_selection --> job_script_tests_alpine
    event --> job_tooling
~~~

| Job | Execution | Needs | Condition | Script entry points |
| --- | --- | --- | --- | --- |
| core-independence | runner windows-2025 |  | <code>inputs.scope == 'full'</code> | [`./scripts/Initialize-Workspace.ps1`](../../scripts/Initialize-Workspace.md), [`./scripts/Test-CoreIndependence.ps1`](../../scripts/Test-CoreIndependence.md) |
| results | runner ubuntu-26.04 | core-independence, tooling, script-tests, script-tests-alpine, script-mutation, script-mutation-complete | <code>&#36;{{ always() }}</code> | [`./scripts/Write-ToolingResults.ps1`](../../scripts/Write-ToolingResults.md) |
| script-mutation | runner ubuntu-26.04 | script-selection, script-tests, script-tests-alpine | <code>&#36;{{ !cancelled() &#38;&#38; needs.script-selection.outputs.run&#95;mutation == 'true' &#38;&#38; contains(fromJson('&#91;"success","skipped"&#93;'), needs.script-tests.result) &#38;&#38; contains(fromJson('&#91;"success","skipped"&#93;'), needs.script-tests-alpine.result) }}</code> | [`./scripts/Initialize-TestTools.ps1`](../../scripts/Initialize-TestTools.md), [`./scripts/Restore-CoreResources.ps1`](../../scripts/Restore-CoreResources.md), [`./scripts/Invoke-ScriptsMutation.ps1`](../../scripts/Invoke-ScriptsMutation.md), [`./scripts/Export-CampaignReport.ps1`](../../scripts/Export-CampaignReport.md) |
| script-mutation-complete | runner ubuntu-26.04 | script-selection, script-mutation | <code>&#36;{{ always() &#38;&#38; !cancelled() &#38;&#38; needs.script-selection.outputs.run&#95;mutation != 'false' }}</code> | [`./scripts/Assert-ScriptMutationShards.ps1`](../../scripts/Assert-ScriptMutationShards.md) |
| script-selection | runner ubuntu-26.04 |  | default success condition | [`./scripts/lib/ScriptsImpact.psm1`](../../scripts/lib/ScriptsImpact.md) |
| script-tests | <code>runner &#36;{{ matrix.os }}</code> | script-selection | <code>needs.script-selection.outputs.run&#95;tests == 'true'</code> | [`./scripts/Initialize-TestTools.ps1`](../../scripts/Initialize-TestTools.md), [`./scripts/Initialize-Workspace.ps1`](../../scripts/Initialize-Workspace.md), [`./scripts/Build-Workspace.ps1`](../../scripts/Build-Workspace.md), [`./scripts/Invoke-ScriptsTests.ps1`](../../scripts/Invoke-ScriptsTests.md) |
| script-tests-alpine | runner ubuntu-26.04 | script-selection | <code>needs.script-selection.outputs.run&#95;tests == 'true'</code> | [`./scripts/Initialize-CiEnvironment.ps1`](../../scripts/Initialize-CiEnvironment.md), [`./scripts/Initialize-TestTools.ps1`](../../scripts/Initialize-TestTools.md), [`./scripts/Invoke-ContainerScriptsTests.ps1`](../../scripts/Invoke-ContainerScriptsTests.md) |
| tooling | runner windows-2025 |  | <code>inputs.scope == 'full'</code> | [`./scripts/Initialize-Workspace.ps1`](../../scripts/Initialize-Workspace.md), [`./scripts/Build-Workspace.ps1`](../../scripts/Build-Workspace.md), [`./scripts/Invoke-GitHubCi.ps1`](../../scripts/Invoke-GitHubCi.md), [`./scripts/Test-CoreIndependence.ps1`](../../scripts/Test-CoreIndependence.md) |

<!-- workflow-generated:end -->

<!-- credits:begin -->
## Credits

This document is covered by the mandatory [CREDITS.md](../../../CREDITS.md), which records the licenses of all softwares which have QuietCli companions
<!-- credits:end -->
