# companions-ci.yml

<!-- workflow-source-sha256: 58D25D08D15710D58385252A9494B3D32C31988DBABC7FBCCEB05EC48FCDD990 -->

## Purpose

One automatic PR/develop entry point reads the complete diff and publishes the package/project/companion/action reason chain. A matrix runs full qualification only for selected groups; a grouped Windows/Linux smoke checks runtime dependents. Source checks and layout/property/malformed-input/mutation checks remain separate. Tooling and Distribution run when selected. The final check remains exactly QuietCli required CI, required by release automation; the run of a draft pull request reports QuietCli draft CI instead, and the run of a title-only edit skips every job and reports neither. Missing prior merge evidence never broadens a targeted change to All; explicit shared/unknown inputs remain conservatively explained.

## Triggers

Every pull request and develop push. The planner selects work from the complete diff. A change limited to repository scripts (`scripts/**`, `test/scripts/**`) runs only the script tests and the script mutation targets it reaches:
- `tooling-only` calls `tooling-ci.yml` with `scope: scripts` and the planned `script_tests`, `script_test_workers` and `script_mutation_targets`;
- `layout-tests`, products, smokes, images and distribution are skipped;
- `source-checks` still runs every workspace check, as `scripts-docs-check.yml` does.

A pull request is replanned when it is opened, reopened, updated, edited or marked ready for review. While it is a draft:
- the plan is computed and published as usual, with the line `Draft pull request: no campaign below starts until it is ready for review.`;
- only `source-checks`, `plan` and `layout-tests` run; no build, image, product, smoke, tooling, companion check, distribution or ReadyToRun job starts;
- the final job is named `QuietCli draft CI` and its receipt records `QualificationMode: draft` and `Ready: false`. The required check `QuietCli required CI` is never reported for a draft run, so a draft revision cannot look qualified;
- **Ready for review** starts a new run on the same revision, which cancels the draft run, runs the selected campaigns and reports the required check.

An edit replans the pull request when it changes the description, which holds the CI options, or the base branch. A title-only edit changes no input of the plan:
- its run takes a concurrency group of its own, so it cancels nothing: the run in progress for the same revision continues;
- `source-checks` and `plan` are skipped, and every other job with them. The final job is skipped under the name `QuietCli unchanged CI`: a skipped job named `QuietCli required CI` would count as a passed required check;
- the run concludes `skipped`. The scripted merge ignores such a run and reads the evidence of the latest run that executed: see [PullRequestCi](../../scripts/lib/PullRequestCi.md).

A description edit that changes no option still replans: the workflow cannot compare options before the run starts.

A manual `workflow_dispatch` on any branch takes a `suites` input: comma-separated companion names, `Tooling`, or `all` by default.
- It qualifies the named companions in full and reads no diff. Distribution never runs.
- `Tooling` runs the full tooling workflow: Core without Git, run profiles, every script test with coverage and every script mutation target. Use it after a change to qualification scripts.
- `all` runs every companion plus the full tooling. Dependents of the chosen companions get their usual smoke. On develop, the run also warms and publishes the Linux images. See [New-CiImpactPlan](../../scripts/New-CiImpactPlan.md#manual-dispatch).

## Scripts and effects

The planner supplies a companion-check matrix for requested mutation and profiling. When both options select the same companion, one matrix row profiles its mutation pass. The matrix result is required when the PR selects a pass. Each matrix respects the declared parallelism.

The `source-checks` job runs the whole shared registry of [Invoke-WorkspaceChecks](../../scripts/Invoke-WorkspaceChecks.md), with the preparation of `scripts-docs-check.yml`: stable host, resource archives, test tools and the ScriptAnalyzer findings cache, which it restores and never stores. A stale document, workflow receipt, inventory or contract therefore stops the run in seconds, before any build, image or campaign, instead of leaving a red docs check beside a full campaign. The job runs alongside planning. Measured on hosted runs with warm caches: 13 s for the registry and 25 s for its job (run 49000621245), 27 s for `plan` (run 48713856434). A cold ScriptAnalyzer pass took 116 s locally.

The `plan` job validates, once, every reusable call it selects: each product row, the grouped smoke, each companion check and Distribution. The planner runs `Invoke-ComponentCheck.ps1 -ValidateOnly` with the arguments of each call before it writes any output, so a rejected profile fails the plan and starts nothing. `products`, `smokes`, `companion-checks` and `distribution` then pass `prevalidated: true`, and the `validate` job of `ci.yml` and `workspace-component-ci.yml` is skipped: one Ubuntu job less per call, and none waited for on the path of each campaign. See [New-CiImpactPlan](../../scripts/New-CiImpactPlan.md#validated-calls).

Selected campaigns wait for successful planning, source checks and layout validation, so invalid shared inputs stop before costly builds and test campaigns. The layout job builds nothing and starts no native process: it runs on `ubuntu-26.04`.

The `plan` job also names the four native Linux targets, through `Select-GitHubCiMatrix.ps1 -TargetsOnly`, and passes them to the shared image workflow as `matrix_json`. No workflow repeats those rows: see [GitHubCi](../../scripts/lib/GitHubCi.md).

When the plan selects products, ReadyToRun or image cache renewal, the `images` job calls the shared image workflow once for the run. Four native jobs prepare the selected chains and upload one handoff per RID. `products` and `readytorun` restore or load the identified images. Checking **Renew images caches** forces fresh images and records the option in the CI plan. Registry publication is restricted to upstream develop pushes and dispatches. A failed producer blocks its consumers and fails the required status.

For a PR with a selected binary consumer, the `build` job on Windows x64 compiles the Release solution once and prepares the declared libraries. Product and benchmark plans request the six ReadyToRun RIDs. Benchmarks also request the six IL apphost publications. The cache key (`serard-lab-quietcli-pr-build-v3`) names the runner OS/architecture, one `hashFiles` of the build inputs and the product and ReadyToRun variants. No step runs before the lookup: the same inputs give the same key on any commit, and the solution is then restored instead of compiled. `hashFiles` reads the compile inputs that the build manifests verify (`src/**/*.cs`, `src/**/*.csproj`, `Directory.Build.props`, `Directory.Packages.props`, `global.json`, `protocol.json` and the four build scripts), then what the archive adds: the RID catalogue (`runtime-targets.json`, `RuntimeTargets.psm1`), the archive format (`Sync-CiBuildArtifact.ps1`) and this workflow. `CompanionsCi.Tests.ps1` compares these patterns with the closure computed by `Get-QuietBinaryInputs`, so a new kind of compile input cannot stay outside the key. A commit that changes only documentation, PowerShell tests or other scripts keeps the key and reuses the archive. Each pull request saves into its own cache scope; only a miss builds and saves the cache, and only on pull requests. On a hit, the `Rebind` step rebinds the verified archive to the current commit with `Sync-CiBuildArtifact.ps1 -Mode Rebind`, keeping the baseline variant checked, before verification. The job verifies the archive's checkout SHA and checksum after either building or rebinding a restored cache entry. It uploads the archive for the current run and passes its immutable artifact ID to product, smoke, distribution, tooling and profiling consumers. Plans containing only source checks and source-only campaigns skip the build job.

The PR planner publishes plan.json and impact.md with the affected project paths and test scopes. Test runners still qualify the planned suites, host modes and native RIDs. Standalone and develop invocations retain their own build/cache path. The Git-absent Core build and mutation builds still execute in their isolated source copies.

## Validation and limits

The stable automatic gate requires planning, source checks and every selected job. Generated-layout tests are selected (`run_layout`) unless script tests are the whole plan. `tooling-only` waits for them, or for their planned skip. Skipped scopes are untested, not passed. A smoke/build result is not full product or publication qualification. Full native product runs retain their declared host/RID matrix, profiling policy and explicit TTY/Preview exclusions. Cache hits require source/payload/target verification; partial restores rebuild stale distributions.

Only a hosted run proves that the campaigns start with their `validate` job skipped. Only a hosted run proves the path of a title-only edit: the `skipped` conclusion of its run, the name of its skipped final job and the untouched run in progress. Local WorkspaceLayout and CompanionSmoke reports exercise the selection and actual integration paths. Hosted matrix results must be inspected for the delivered revision. Authored workflow-source-sha256 receipts are reviewed separately from generated YAML and job graphs.

<!-- workflow-generated:begin -->

[Workflow source](../../../.github/workflows/companions-ci.yml)

## Jobs and dependencies

Generated from the workflow by Sync-GitHubWorkflowsReadme.ps1. Conditions can skip jobs; edges express declared needs.

~~~mermaid
flowchart TD
    event["Triggers: pull_request, push, workflow_dispatch"]
    job_build["build"]
    job_ci_status["ci-status"]
    job_companion_checks["companion-checks"]
    job_distribution["distribution"]
    job_images["images"]
    job_layout_tests["layout-tests"]
    job_plan["plan"]
    job_products["products"]
    job_readytorun["readytorun"]
    job_smokes["smokes"]
    job_source_checks["source-checks"]
    job_tooling_only["tooling-only"]
    job_plan --> job_build
    job_source_checks --> job_build
    job_plan --> job_ci_status
    job_source_checks --> job_ci_status
    job_layout_tests --> job_ci_status
    job_build --> job_ci_status
    job_images --> job_ci_status
    job_products --> job_ci_status
    job_smokes --> job_ci_status
    job_tooling_only --> job_ci_status
    job_companion_checks --> job_ci_status
    job_distribution --> job_ci_status
    job_readytorun --> job_ci_status
    job_plan --> job_companion_checks
    job_source_checks --> job_companion_checks
    job_layout_tests --> job_companion_checks
    job_build --> job_companion_checks
    job_plan --> job_distribution
    job_source_checks --> job_distribution
    job_layout_tests --> job_distribution
    job_build --> job_distribution
    job_plan --> job_images
    job_source_checks --> job_images
    job_plan --> job_layout_tests
    event --> job_plan
    job_plan --> job_products
    job_source_checks --> job_products
    job_layout_tests --> job_products
    job_images --> job_products
    job_build --> job_products
    job_plan --> job_readytorun
    job_source_checks --> job_readytorun
    job_layout_tests --> job_readytorun
    job_images --> job_readytorun
    job_build --> job_readytorun
    job_plan --> job_smokes
    job_source_checks --> job_smokes
    job_layout_tests --> job_smokes
    job_build --> job_smokes
    event --> job_source_checks
    job_plan --> job_tooling_only
    job_source_checks --> job_tooling_only
    job_layout_tests --> job_tooling_only
    job_build --> job_tooling_only
~~~

| Job | Execution | Needs | Condition | Script entry points |
| --- | --- | --- | --- | --- |
| build | runner windows-2025 | plan, source-checks | <code>github.event&#95;name == 'pull&#95;request' &#38;&#38; needs.plan.outputs.run&#95;shared&#95;build == 'true'</code> | [`./scripts/Initialize-CiEnvironment.ps1`](../../scripts/Initialize-CiEnvironment.md), [`./scripts/Initialize-Workspace.ps1`](../../scripts/Initialize-Workspace.md), [`./scripts/lib/RuntimeTargets.psm1`](../../scripts/lib/RuntimeTargets.md), [`./scripts/Build-Workspace.ps1`](../../scripts/Build-Workspace.md), [`./scripts/Sync-CiBuildArtifact.ps1`](../../scripts/Sync-CiBuildArtifact.md) |
| ci-status | runner ubuntu-26.04 | plan, source-checks, layout-tests, build, images, products, smokes, tooling-only, companion-checks, distribution, readytorun | <code>&#36;{{ always() &#38;&#38; !(github.event.action == 'edited' &#38;&#38; github.event.changes.body == null &#38;&#38; github.event.changes.base == null) }}</code> | [`./scripts/Assert-CiPlanResults.ps1`](../../scripts/Assert-CiPlanResults.md) |
| companion-checks | reuses ./.github/workflows/workspace-component-ci.yml | plan, source-checks, layout-tests, build | <code>&#36;{{ !cancelled() &#38;&#38; needs.plan.result == 'success' &#38;&#38; needs.source-checks.result == 'success' &#38;&#38; needs.layout-tests.result == 'success' &#38;&#38; needs.plan.outputs.run&#95;companion&#95;checks == 'true' &#38;&#38; (github.event&#95;name != 'pull&#95;request' &#124;&#124; needs.plan.outputs.run&#95;shared&#95;build == 'false' &#124;&#124; needs.build.outputs.artifact != '') }}</code> |  |
| distribution | reuses ./.github/workflows/workspace-component-ci.yml | plan, source-checks, layout-tests, build | <code>&#36;{{ !cancelled() &#38;&#38; needs.plan.result == 'success' &#38;&#38; needs.source-checks.result == 'success' &#38;&#38; needs.layout-tests.result == 'success' &#38;&#38; needs.plan.outputs.run&#95;distribution == 'true' &#38;&#38; (github.event&#95;name != 'pull&#95;request' &#124;&#124; needs.build.outputs.artifact != '') }}</code> |  |
| images | reuses ./.github/workflows/linux-images.yml | plan, source-checks | <code>needs.plan.outputs.run&#95;products == 'true' &#124;&#124; needs.plan.outputs.run&#95;readytorun == 'true' &#124;&#124; needs.plan.outputs.renew&#95;image&#95;caches == 'true'</code> |  |
| layout-tests | runner ubuntu-26.04 | plan | <code>needs.plan.outputs.run&#95;layout == 'true'</code> | [`./scripts/Invoke-WorkspaceChecks.ps1`](../../scripts/Invoke-WorkspaceChecks.md), [`./scripts/Invoke-WorkspaceCi.ps1`](../../scripts/Invoke-WorkspaceCi.md) |
| plan | runner ubuntu-26.04 |  | <code>&#36;{{ !(github.event.action == 'edited' &#38;&#38; github.event.changes.body == null &#38;&#38; github.event.changes.base == null) }}</code> | [`./scripts/Invoke-GitHubCiPlan.ps1`](../../scripts/Invoke-GitHubCiPlan.md), [`./scripts/Select-GitHubCiMatrix.ps1`](../../scripts/Select-GitHubCiMatrix.md) |
| products | reuses ./.github/workflows/ci.yml | plan, source-checks, layout-tests, images, build | <code>&#36;{{ always() &#38;&#38; !cancelled() &#38;&#38; needs.plan.result == 'success' &#38;&#38; needs.source-checks.result == 'success' &#38;&#38; needs.layout-tests.result == 'success' &#38;&#38; needs.images.result == 'success' &#38;&#38; needs.plan.outputs.run&#95;products == 'true' &#38;&#38; (github.event&#95;name != 'pull&#95;request' &#124;&#124; needs.build.outputs.artifact != '') }}</code> |  |
| readytorun | reuses ./.github/workflows/quietcli2-readytorun.yml | plan, source-checks, layout-tests, images, build | <code>&#36;{{ !cancelled() &#38;&#38; needs.plan.result == 'success' &#38;&#38; needs.source-checks.result == 'success' &#38;&#38; needs.layout-tests.result == 'success' &#38;&#38; needs.images.result == 'success' &#38;&#38; needs.plan.outputs.run&#95;readytorun == 'true' &#38;&#38; (github.event&#95;name != 'pull&#95;request' &#124;&#124; needs.build.outputs.artifact != '') }}</code> |  |
| smokes | reuses ./.github/workflows/workspace-component-ci.yml | plan, source-checks, layout-tests, build | <code>&#36;{{ !cancelled() &#38;&#38; needs.plan.result == 'success' &#38;&#38; needs.source-checks.result == 'success' &#38;&#38; needs.layout-tests.result == 'success' &#38;&#38; needs.plan.outputs.run&#95;smokes == 'true' &#38;&#38; (github.event&#95;name != 'pull&#95;request' &#124;&#124; needs.build.outputs.artifact != '') }}</code> |  |
| source-checks | runner ubuntu-26.04 |  | <code>&#36;{{ !(github.event.action == 'edited' &#38;&#38; github.event.changes.body == null &#38;&#38; github.event.changes.base == null) }}</code> | [`./scripts/Invoke-WorkspaceChecks.ps1`](../../scripts/Invoke-WorkspaceChecks.md) |
| tooling-only | reuses ./.github/workflows/tooling-ci.yml | plan, source-checks, layout-tests, build | <code>&#36;{{ always() &#38;&#38; !cancelled() &#38;&#38; needs.plan.result == 'success' &#38;&#38; needs.source-checks.result == 'success' &#38;&#38; (needs.layout-tests.result == 'success' &#124;&#124; (needs.layout-tests.result == 'skipped' &#38;&#38; needs.plan.outputs.run&#95;layout == 'false')) &#38;&#38; needs.plan.outputs.run&#95;tooling == 'true' &#38;&#38; (github.event&#95;name != 'pull&#95;request' &#124;&#124; needs.plan.outputs.tooling&#95;requires&#95;build == 'false' &#124;&#124; needs.build.outputs.artifact != '') }}</code> |  |

<!-- workflow-generated:end -->

See [companion layout and selective CI](../../README-companion-layout-and-ci.md).

## Pull request checklist

The script test worker checkboxes pass their counts as `script_test_workers` to `tooling-ci.yml`, and make the plan select every script test.

The script mutation cache checkbox passes `script_mutation_no_input_cache` to `tooling-ci.yml`. It changes how the selected script mutation shards run. Their selection still comes from the diff and the repository script mutation checkbox.

PR description edits recompute the plan. Invoke-GitHubCiPlan passes the raw description to New-CiImpactPlan, and the required check verifies complete evidence from the selected jobs and the current PR. See [PR options](../../README-pull-request-ci.md).

<!-- credits:begin -->
## Credits

This document is covered by the mandatory [CREDITS.md](../../../CREDITS.md), which records the licenses of all softwares which have QuietCli companions
<!-- credits:end -->
