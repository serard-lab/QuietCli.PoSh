# tooling-ci.yml

<!-- workflow-source-sha256: 477BFCDAC0CA32B494D0C0CACEBB54E647651581EC04F7B7C3ECA2CA4A2AE16B -->

## Purpose

Reusable private repository-automation qualification, run once independently of the product matrix. Tooling.Tests owns its .psm1 catalogue and metadata; Core.Tests retains private assertion helpers. The complete functional RunProfiles suite follows tooling tests. The single complete tooling build supplies the independently declared Distribution.Tests catalogue. Test-CoreIndependence -Suite Distribution -SkipBuild verifies/copies Core/Core.Tests libraries to an owned checkout without Git, then runs every distribution case once, without another build. The mutation matrix declares two shards, each with a green baseline and at most two isolated process/sandbox pairs, accepting only Killed outcomes. Measurements and product profiling occur on separate runners.

A separate job builds and runs complete Core qualification in a fresh source copy without the real Git module. Git remains an executable fixture dependency. It uses a short temporary path to avoid Windows native-library path limits. Saved evidence records the isolated source/binary identity and generated scripted companion regression.

The automation job's displayed name explicitly includes distribution independence. Its separately
identified `distribution_independence` step runs the complete Distribution catalogue in the owned
Git-free source copy. A passing Tooling catalogue followed by a failed distribution probe still
fails the job; the named step distinguishes those results without weakening qualification.

Mutation uses Ci.Process exclusively and performs no product build or import. Functional RunProfiles explicitly prepares both pinned profiler tools. New native build jobs reuse the common NuGet cache.

Run-profile mutation uses two independent matrix shards, each with two isolated workers and its own successful baseline. `QUIETCLI_MUTATION_SHARD_INDEX`/`QUIETCLI_MUTATION_SHARD_COUNT` configure only the mutation test launcher; local defaults still execute the entire catalogue. Each shard is partial evidence. A dependent completion job downloads only this SHA/attempt's artifacts and requires the exact union of the source-controlled catalogue, matching input hashes and fixed qualification settings. A missing, duplicate, stale, invalid or surviving result blocks the reusable workflow. Sharding changes scheduling, not the catalogue, seeds, iterations or acceptance criteria.

## Scope and selection

Optional `workflow_call` inputs choose what runs and how the mutation jobs execute. Callers that pass no inputs, such as `ci.yml`, keep the full incremental campaign.

| Input | Default | Values |
| --- | --- | --- |
| `scope` | `full` | `full` runs every job. `scripts` runs only the script tests and the script mutation targets. |
| `script_tests` | `all` | `all`, or a JSON array of test files relative to `test/scripts`. |
| `script_test_workers` | `[]` | JSON array of distinct worker counts, from 1 to 64. The script tests run once with each; an empty array selects the processors of the runner minus one, at least one. |
| `script_mutation_targets` | `all` | `all`, or a JSON array of target names from `test/scripts/mutation.targets.psd1`. |
| `script_mutation_no_input_cache` | `false` | `true` skips cache restoration and runs each selected script mutant and baseline afresh. The batch still saves fresh cache entries. |

`companions-ci.yml` passes `scope: scripts` when only `scripts/` or `test/scripts/` changed. It then passes the files and targets those changes reach, as computed by [ScriptsImpact](../../scripts/lib/ScriptsImpact.md). In that case `core-independence`, `tooling`, `run-profiles-mutation` and `mutation-complete` are skipped. A manual `Tooling` dispatch of `companions-ci.yml` runs them again.

The `script-selection` job always runs. It validates the inputs with `Resolve-QuietScriptsCiSelection` and expands `all` to the whole catalogue. Its outputs are:
- `tests`;
- `run_tests`;
- `workers`, a JSON array of worker counts, `[0]` by default;
- `requires_build`;
- `targets`, a JSON array;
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

The `script-mutation` matrix has one job per batch of selected targets (`fromJson` of the `script-selection` batches), with `fail-fast: false`. It runs when `run_mutation` is true and the script tests allow it:

- It waits for every `script-tests` and `script-tests-alpine` row. Mutants measure the tests, so they say nothing while a test fails.
- When a row fails, no batch starts. `script-mutation-complete` then fails with `ScriptMutationShardJobsRequired`: a campaign that did not run is never a success. A defect that only the mutation shows appears in the next run.
- When the selection holds targets but no test, both test jobs are skipped and the batches start.

One job per target spent more time starting runners than mutating: with a warm cache a target takes about ten seconds, and a job about thirty more.

`Get-QuietScriptMutationBatches` of [ScriptsImpact](../../scripts/lib/ScriptsImpact.md) deals the catalogue into twelve batches, `batch-01` to `batch-12`:

- Batches are balanced by duration. A target that lasts about two minutes or more without a saved outcome declares its `Minutes` in the catalogue, as measured on GitHub; the others count for one minute.
- The longest target is dealt first. Each target goes to the batch with the fewest minutes so far.
- The batch of a target depends on the catalogue alone, never on the selection. A run with a partial selection starts only the batches that hold a selected target.
- Appending a target without `Minutes` moves no other target. Changing a `Minutes`, or inserting or removing a target, can move others to another batch, where their first run finds no saved outcome. Update `Minutes` when one batch clearly outlasts the others, not at each run.

Before the campaigns, each job restores the pinned YAML parser into the checkout with [Restore-CoreResources](../../scripts/Restore-CoreResources.md) `-IncludePackage yamldotnet`, from the resource archives that the `bootstrap` action restored. The workflow-map targets declare it, with the resource lock, as `Inputs`, and the campaign copies these files into every slot. Each job runs the targets of its batch one after the other. Each target is one [Invoke-ScriptsMutation](../../scripts/Invoke-ScriptsMutation.md) campaign in a fresh process: `-Offline -PruneCache -Target <name> -RunDirectory artifacts/script-mutation/<name> -CacheDirectory .cache/script-mutation/<name>`. A failed target does not stop the batch. The step records the outcome of each finished target as a step output named after it, prints `Batch <batch>: <target> passed` or `FAILED` for each target and one `Summary:` line for the whole batch (`State`, `PassedTargets`, `FailedTargets`), then fails with `ScriptMutationTargetsFailed: <names>` when any target failed. Every earlier `Summary:` line of the log is about one target alone. The job uploads one artifact named for the SHA, batch and attempt, holding the report directory of every target.

Each script mutation target and each run-profile mutation shard publishes measurement tables in `report.md` and `report.html` alongside the JSON evidence. The renderer runs after the campaign, including after a failed step, and adds the outcome and tables to the job summary. A script mutation target is rendered with its own outcome; a target interrupted before it finished takes the outcome of the step. Run-profile tables cover the individual shard. [Export-CampaignReport](../../scripts/Export-CampaignReport.md)

Each batch also keeps its own incremental mutation cache in `.cache/script-mutation`, with one directory per target:

- `actions/cache/restore` restores the newest cache of the same batch (prefix `serard-lab-quietcli-script-mutation-<os>-<batch>-`). A pull request can read develop's cache but saves only into its own scope.
- Outcomes are keyed by the engine, the target's sources, tests and declared `Inputs`, and the mutant itself, so a restored outcome is reused only when nothing its tests observe has changed.
- `-PruneCache` drops the documents no current mutant of the target uses, once its campaign has keyed every mutant, so the cache does not grow with each run. It never reaches the directory of another target, so the targets left out of a partial selection keep their outcomes.
- The directory of a target that left the batch stays in the cache. It is a few kilobytes and never read.
- `actions/cache/save` stores the cache under a key unique to the run and attempt, even when a campaign failed or timed out: every outcome already written stays valid for its key.

`script-mutation-complete` runs unless the workflow is cancelled or the selection succeeded with no target. A failed selection therefore still fails it.
1. It first requires the matrix itself to succeed (`ScriptMutationShardJobsRequired`).
2. It then downloads only this SHA and attempt's batch artifacts.
3. Finally, [Assert-ScriptMutationShards](../../scripts/Assert-ScriptMutationShards.md) `-Target <selected>` requires exactly the selected target set, each target at or above its break.

In the `scripts` scope, the result aggregates of the skipped full-only jobs read `skipped`. The caller relies on the reusable workflow's own result, which fails when any job fails.

## Validation and limits

An always-running result job observes the eight jobs: core-independence, tooling,
script-tests, script-tests-alpine, the two mutation matrices and their two completion jobs. It exports
functional_result, mutation_result and completion_result through workflow_call.
Each result is the worst of its members:
- functional covers independence, tooling and both script test jobs;
- mutation covers both mutation matrices;
- completion covers both completion jobs.

Mutation execution and exact catalogue verification remain distinct.
The job writes only closed result strings through Write-ToolingResults.ps1.
Unknown or absent prerequisite fields become failure. A missing result job/output
also blocks the caller, which separately requires overall workflow success.
Cancellation may prevent hosted output delivery; missing evidence never qualifies.

Failures in any job fail this reusable workflow and its calling gate. Artifact uploads require started test campaigns; skipped run-profile steps cannot create empty-artifact failures. Local partial tests do not establish the complete hosted catalogue or a measured speedup. This workflow never publishes packages.

Ordinary tooling and independence artifacts select top-level JSON reports, receipts and diagnostic logs, plus isolated case-worker reports. They exclude nested fixture workspaces, binaries and generated packages. Functional tooling failures additionally upload their existing fixture trees under a separate seven-day diagnostic artifact; those trees are never uploaded on success. Missing required report evidence still fails the ordinary artifact upload. Product/release package artifacts are unaffected.

Native orchestration and test/smoke steps select checksum-pinned GA PowerShell through the local setup-powershell action. The jobs that also need the container runtime preset and the resource archives use the `bootstrap` action, which runs the three in that order. Linux guest images retain their own reviewed lock (Debian 7.7.0; accepted Alpine 7.6.10-r0 exception). The setup changes only the job PATH; it does not install a machine-wide host or enable optional Preview.

## Triggers

Reusable workflow_call from CI or the tooling-only entry point; no independent publication trigger.

## Scripts and effects

The Tooling suite runs with `-MaxConcurrency 4`, one worker per core of the standard Windows runner of a public repository. Its cases stay sequential: the budget only reaches the commit workspace case, whose eleven mutant workers ran two at a time for 5 min 8 s of the 12 min step (run 48713856434). Run profiles keep their own limit of two. Script tests with coverage run one worker per group of files and merge the commands the groups executed: see [Invoke-ScriptsTests](../../scripts/Invoke-ScriptsTests.md). The mutation_parallel input limits shard scheduling and worker counts. Full tooling still requires the complete Core profile catalogue and script mutation evidence.

Uses the shared scripts/ entry points, discovered manifests, selected source-bound builds and private artifacts described above. Git identifies committed internal sources; generated execution receipts retain actual source hashes and dirty state. Pinned external resources retain their dedicated locks. Network access is limited to pinned dependency preparation, verified image caches and explicit GitHub evidence reads. No module publication occurs here.

## Mutation completion and artifact flow

```mermaid
flowchart TD
    F[Tooling and RunProfiles functional runner] --> D[Distribution once with verified IL outputs]
    I[Separate Core source copy without Git] --> IC[Build and run full Core]
    A[Mutation shard 0 with baseline and two workers] --> AR[Partial SHA, shard and attempt artifact]
    B[Mutation shard 1 with baseline and two workers] --> BR[Partial SHA, shard and attempt artifact]
    AR --> V[Verify exact source-bound catalogue union]
    BR --> V
    V --> C[Complete mutation receipt]
    D --> OK[Reusable workflow success requires all jobs]
    IC --> OK
    C --> OK
```

The mutation campaign can run four workers across two runners. Its 92 definitions, seed 61207, 120 iterations and Killed-only acceptance remain unchanged. Ordinary tooling/independence reports retain fourteen days; failed functional fixture trees have a separate seven-day diagnostic artifact. Mutation download matches the current SHA/attempt and requires both shard artifacts. See [script responsibilities and dates](../README.md).

## Shard execution boundary

The GitHub entry accepts only source-validated RunProfilesMutation partitions under explicit shard controls. Each summary and the entry result remain Partial=true; product partial/incomplete reports remain rejected. Bounded report reads, exact partition/source/SHA checks, green baselines, fixed settings and consistent successful counters precede intermediate acceptance. The completion job still requires both successful shard jobs and the exact complete union. See [the shared entry contract and regression](../../scripts/Invoke-GitHubCi.md#shard-execution-and-completion).
<!-- workflow-generated:begin -->

[Workflow source](../../../.github/workflows/tooling-ci.yml)

## Jobs and dependencies

Generated from the workflow by Sync-GitHubWorkflowsReadme.ps1. Conditions can skip jobs; edges express declared needs.

~~~mermaid
flowchart TD
    event["Triggers: workflow_call"]
    job_core_independence["core-independence"]
    job_mutation_complete["mutation-complete"]
    job_results["results"]
    job_run_profiles_mutation["run-profiles-mutation"]
    job_script_mutation["script-mutation"]
    job_script_mutation_complete["script-mutation-complete"]
    job_script_selection["script-selection"]
    job_script_tests["script-tests"]
    job_script_tests_alpine["script-tests-alpine"]
    job_tooling["tooling"]
    event --> job_core_independence
    job_run_profiles_mutation --> job_mutation_complete
    job_core_independence --> job_results
    job_tooling --> job_results
    job_script_tests --> job_results
    job_script_tests_alpine --> job_results
    job_run_profiles_mutation --> job_results
    job_script_mutation --> job_results
    job_mutation_complete --> job_results
    job_script_mutation_complete --> job_results
    event --> job_run_profiles_mutation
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
| mutation-complete | runner ubuntu-26.04 | run-profiles-mutation | <code>&#36;{{ always() &#38;&#38; !cancelled() &#38;&#38; inputs.scope == 'full' }}</code> | [`./scripts/Assert-RunProfileMutationShards.ps1`](../../scripts/Assert-RunProfileMutationShards.md) |
| results | runner ubuntu-26.04 | core-independence, tooling, script-tests, script-tests-alpine, run-profiles-mutation, script-mutation, mutation-complete, script-mutation-complete | <code>&#36;{{ always() }}</code> | [`./scripts/Write-ToolingResults.ps1`](../../scripts/Write-ToolingResults.md) |
| run-profiles-mutation | runner windows-2025 |  | <code>inputs.scope == 'full'</code> | [`./scripts/Initialize-Workspace.ps1`](../../scripts/Initialize-Workspace.md), [`./scripts/Invoke-GitHubCi.ps1`](../../scripts/Invoke-GitHubCi.md), [`./scripts/Export-CampaignReport.ps1`](../../scripts/Export-CampaignReport.md) |
| script-mutation | runner ubuntu-26.04 | script-selection, script-tests, script-tests-alpine | <code>&#36;{{ !cancelled() &#38;&#38; needs.script-selection.outputs.run&#95;mutation == 'true' &#38;&#38; contains(fromJson('&#91;"success","skipped"&#93;'), needs.script-tests.result) &#38;&#38; contains(fromJson('&#91;"success","skipped"&#93;'), needs.script-tests-alpine.result) }}</code> | [`./scripts/Initialize-TestTools.ps1`](../../scripts/Initialize-TestTools.md), [`./scripts/Restore-CoreResources.ps1`](../../scripts/Restore-CoreResources.md), [`./scripts/Invoke-ScriptsMutation.ps1`](../../scripts/Invoke-ScriptsMutation.md), [`./scripts/Export-CampaignReport.ps1`](../../scripts/Export-CampaignReport.md) |
| script-mutation-complete | runner ubuntu-26.04 | script-selection, script-mutation | <code>&#36;{{ always() &#38;&#38; !cancelled() &#38;&#38; needs.script-selection.outputs.run&#95;mutation != 'false' }}</code> | [`./scripts/Assert-ScriptMutationShards.ps1`](../../scripts/Assert-ScriptMutationShards.md) |
| script-selection | runner ubuntu-26.04 |  | default success condition | [`./scripts/lib/ScriptsImpact.psm1`](../../scripts/lib/ScriptsImpact.md) |
| script-tests | <code>runner &#36;{{ matrix.os }}</code> | script-selection | <code>needs.script-selection.outputs.run&#95;tests == 'true'</code> | [`./scripts/Initialize-TestTools.ps1`](../../scripts/Initialize-TestTools.md), [`./scripts/Initialize-Workspace.ps1`](../../scripts/Initialize-Workspace.md), [`./scripts/Build-Workspace.ps1`](../../scripts/Build-Workspace.md), [`./scripts/Invoke-ScriptsTests.ps1`](../../scripts/Invoke-ScriptsTests.md) |
| script-tests-alpine | runner ubuntu-26.04 | script-selection | <code>needs.script-selection.outputs.run&#95;tests == 'true'</code> | [`./scripts/Initialize-CiEnvironment.ps1`](../../scripts/Initialize-CiEnvironment.md), [`./scripts/Initialize-TestTools.ps1`](../../scripts/Initialize-TestTools.md), [`./scripts/Invoke-ContainerScriptsTests.ps1`](../../scripts/Invoke-ContainerScriptsTests.md) |
| tooling | runner windows-2025 |  | <code>inputs.scope == 'full'</code> | [`./scripts/Initialize-Workspace.ps1`](../../scripts/Initialize-Workspace.md), [`./scripts/Build-Workspace.ps1`](../../scripts/Build-Workspace.md), [`./scripts/Invoke-GitHubCi.ps1`](../../scripts/Invoke-GitHubCi.md), [`./scripts/Test-CoreIndependence.ps1`](../../scripts/Test-CoreIndependence.md), [`./scripts/Initialize-Profilers.ps1`](../../scripts/Initialize-Profilers.md) |

<!-- workflow-generated:end -->

<!-- credits:begin -->
## Credits

This document is covered by the mandatory [CREDITS.md](../../../CREDITS.md), which records the licenses of all softwares which have QuietCli companions
<!-- credits:end -->
