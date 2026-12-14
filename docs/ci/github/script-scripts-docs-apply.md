# scripts-docs-apply.yml

<!-- workflow-source-sha256: 58B55E3D39794F3A5EF26D1A749B1A3BA5C5D52A29C39FE3AA11FA0FDC743140 -->

## Purpose

Regenerate the scripts documentation index and managed source links on explicit dispatch, then commit and push the result.

## Triggers

Manual workflow_dispatch only. Dispatch is the existing workflow authorization for writing its branch; it is never invoked automatically on PR/push.

<!-- workflow-generated:begin -->

[Workflow source](../../../.github/workflows/scripts-docs-apply.yml)

## Jobs and dependencies

Generated from the workflow by Sync-GitHubWorkflowsReadme.ps1. Conditions can skip jobs; edges express declared needs.

~~~mermaid
flowchart TD
    event["Triggers: workflow_dispatch"]
    job_apply["apply"]
    event --> job_apply
~~~

| Job | Execution | Needs | Condition | Script entry points |
| --- | --- | --- | --- | --- |
| apply | runner ubuntu-26.04 |  | default success condition | [`./scripts/Sync-ScriptsReadme.ps1`](../../scripts/Sync-ScriptsReadme.md) |

<!-- workflow-generated:end -->

## Scripts and effects

`Sync-ScriptsReadme -Apply` checks that every script has a document, then updates stale source links and the index. The final step stages `docs/scripts` and uses the GitHub bot identity to commit and push any changes. The workflow uses `contents: write` and persisted checkout credentials for that step.

The push names its branch through `GITHUB_REF`, read from the environment by the shell. No workflow expression is pasted into the script text.

## Validation and limits

Missing script documents remain a blocking error. This workflow cannot author semantic documentation, refresh workflow review receipts or exempt scripts from ShouldProcess. It is not called by local validation.

<!-- credits:begin -->
## Credits

This document is covered by the mandatory [CREDITS.md](../../../CREDITS.md), which records the licenses of all softwares which have QuietCli companions
<!-- credits:end -->
