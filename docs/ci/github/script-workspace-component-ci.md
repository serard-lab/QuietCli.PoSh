# workspace-component-ci.yml

<!-- workflow-source-sha256: 45A3D2CC3FEDA838EB4857889DC967838F0B29C5FEAE41EDCBD44057FD4F2D19 -->

## Purpose

Shared profile-validated workspace build/smoke engine. Supports individual components and an explicit nonempty SmokeBatch. It verifies paths, prepares source-bound dependencies, restores verified target-scoped caches and uses the common local/headless test runner. Full Tooling delegates to its existing workflow. Smokes are separate evidence and never publication qualification.

## Triggers

Reusable workflow_call.

## Scripts and effects

PR smokes, Distribution and non-mutation companion campaigns consume the shared build artifact. The standalone path retains its scoped build cache. Mutation campaigns produce their own evidence from isolated source variants.

The `validate` job stops after 10 minutes, like every other job with a runner: no job relies on the 6 hour default. A caller whose own plan job already ran the same validation passes `prevalidated: true`, and the job is skipped:
- `companions-ci.yml` does for its smokes, companion checks and Distribution ([New-CiImpactPlan](../../scripts/New-CiImpactPlan.md#validated-calls)); `ci.yml` hands on the value it received;
- the generated `distribution-ci.yml` and `tooling-component-ci.yml` leave the default `false` and are validated here;
- `component` and `tooling` accept a passed validation, or a skipped one when `prevalidated` is set, and nothing else;
- the `component` job still validates its own request first, since `Invoke-ComponentCheck.ps1` checks the profile before it builds.

The `cache-nuget` action runs for standalone builds and isolated mutation campaigns, keyed by runner OS, architecture and the same four dependency files as every other workflow. Other artifact consumers do not need to populate the NuGet packages directory.

The optional campaign input runs the requested companion mutation, PowerShell profiling, or mutation with profiling in the same pass. Artifacts include the campaign name to distinguish reports from the same companion.

A `performance` campaign times the companion test pass after the build and emits `component-performance.json`. Selected campaigns publish measurement tables in `report.md` and standalone `report.html` alongside the JSON evidence. When both mutation and profiling run, the report includes both measurements. The renderer keeps the campaign outcome visible in the job summary, including on failure. [Export-CampaignReport](../../scripts/Export-CampaignReport.md)

Before build-cache restoration and execution, the `bootstrap` action runs Initialize-CiEnvironment, which selects the checkout's GitHub Docker preset, restores the resource archives and prepares the stable host; Initialize-Workspace then restores checksum-pinned runtime resources. A cold cache therefore has the same dependency prerequisites as a product job.

Uses profile validation, source-bound build preparation, explicit selected qualification/smoke entry points and private artifacts. The PR planner publishes plan.json and impact.md; build_projects_json passes affected CSharp paths to Build-Workspace. GitHub may prepare pinned SDK/PowerShell resources and verified image caches. No module publication or repository setting change is performed here.

## Validation and limits

The stable automatic gate requires planning, source checks, generated-layout tests and every selected job. Skipped scopes are untested, not passed. A smoke/build result is not full product or publication qualification. Full native product runs retain their declared host/RID matrix, profiling policy and explicit TTY/Preview exclusions. Cache hits require source/payload/target verification; partial restores rebuild stale distributions.

Only a hosted run proves that a skipped `validate` job leaves the component job running. Local WorkspaceLayout and CompanionSmoke reports exercise the selection and actual integration paths. Hosted matrix results must be inspected for the delivered revision. Authored workflow-source-sha256 receipts are reviewed separately from generated YAML and job graphs.

<!-- workflow-generated:begin -->

[Workflow source](../../../.github/workflows/workspace-component-ci.yml)

## Jobs and dependencies

Generated from the workflow by Sync-GitHubWorkflowsReadme.ps1. Conditions can skip jobs; edges express declared needs.

~~~mermaid
flowchart TD
    event["Triggers: workflow_call"]
    job_component["component"]
    job_tooling["tooling"]
    job_validate["validate"]
    job_validate --> job_component
    job_validate --> job_tooling
    event --> job_validate
~~~

| Job | Execution | Needs | Condition | Script entry points |
| --- | --- | --- | --- | --- |
| component | <code>runner &#36;{{ inputs.runner }}</code> | validate | <code>&#36;{{ !cancelled() &#38;&#38; (needs.validate.result == 'success' &#124;&#124; (inputs.prevalidated &#38;&#38; needs.validate.result == 'skipped')) &#38;&#38; (inputs.suite != 'Tooling' &#124;&#124; inputs.qualification&#95;mode != 'full') }}</code> | [`./scripts/Initialize-Workspace.ps1`](../../scripts/Initialize-Workspace.md), [`./scripts/Get-CompanionBuildKey.ps1`](../../scripts/Get-CompanionBuildKey.md), [`./scripts/Invoke-ComponentCheck.ps1`](../../scripts/Invoke-ComponentCheck.md), [`./scripts/Export-CampaignReport.ps1`](../../scripts/Export-CampaignReport.md) |
| tooling | reuses ./.github/workflows/tooling-ci.yml | validate | <code>&#36;{{ !cancelled() &#38;&#38; (needs.validate.result == 'success' &#124;&#124; (inputs.prevalidated &#38;&#38; needs.validate.result == 'skipped')) &#38;&#38; inputs.suite == 'Tooling' &#38;&#38; inputs.qualification&#95;mode == 'full' }}</code> |  |
| validate | runner ubuntu-26.04 |  | <code>&#36;{{ !inputs.prevalidated }}</code> | [`./scripts/Invoke-ComponentCheck.ps1`](../../scripts/Invoke-ComponentCheck.md) |

<!-- workflow-generated:end -->

See [companion layout and selective CI](../../README-companion-layout-and-ci.md).

<!-- credits:begin -->
## Credits

This document is covered by the mandatory [CREDITS.md](../../../CREDITS.md), which records the licenses of all softwares which have QuietCli companions
<!-- credits:end -->
