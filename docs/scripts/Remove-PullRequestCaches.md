# Remove-PullRequestCaches.ps1

<!-- script-source:begin -->
Source file: [`Remove-PullRequestCaches.ps1`](../../scripts/Remove-PullRequestCaches.ps1)
<!-- script-source:end -->

## Purpose and usage

Reports the GitHub Actions caches saved in the scope of one pull request and, with `-Apply`, deletes them. A pull request saves its caches under `refs/pull/<number>/merge`. Once it is closed nothing reads that scope again, but its caches still count against the 10 GiB of the repository and can push out the caches of `develop`. The [pr-cache-cleanup.yml](../ci/github/script-pr-cache-cleanup.md) workflow runs this script when a pull request closes.

```powershell
pwsh -NoProfile -File scripts/Remove-PullRequestCaches.ps1 -Repository owner/repository -Number 7                          # report only
pwsh -NoProfile -File scripts/Remove-PullRequestCaches.ps1 -Repository owner/repository -Number 7 -Apply -WhatIf           # preview the deletion
pwsh -NoProfile -File scripts/Remove-PullRequestCaches.ps1 -Repository owner/repository -Number 7 -Apply -Confirm:$false   # delete
```

| Options | Behavior |
| --- | --- |
| `Repository` | GitHub `owner/repository`. |
| `Number` | Pull request number, at least 1. |
| `Apply` | Deletes the listed caches. Without it nothing is deleted. The deletion asks for confirmation: pass `-Confirm:$false` where nobody can answer. |

The report is `{Repository, Ref, Found, Bytes, Deleted, Failed}`. Errors are those of [PullRequestCaches.psm1](lib/PullRequestCaches.md).

## Dependencies and side effects

Imports only `lib/PullRequestCaches.psm1`, which runs the GitHub CLI through the bounded process helper. `gh` reads its token from `GH_TOKEN` or from its own login; the script never reads, prints or passes a token. Deleting needs the `actions: write` permission. Nothing is written locally.

## Critical review and verdict

- A deleted cache cannot be restored. The only loss is time: the next run that wanted it saves a new one.
- The script deletes only caches whose `ref` is exactly the scope of the pull request. A listing that holds any other ref stops the run before the first deletion.
- A run that is still saving caches when the pull request closes can add caches after the cleanup. They stay until GitHub evicts them.

Tests: `test/scripts/integration/entrypoints/Remove-PullRequestCaches.Tests.ps1` runs the entry point in a child process with a GitHub CLI double first on `PATH`. It checks the report-only run, the deletion, the `-WhatIf` preview, a failed deletion, a listing of another ref and rejected arguments, each with the exact commands the double received.

Verdict: an explicit, previewable deletion bounded to one pull request scope.

<!-- script-contract:begin -->
## Execution contract

Purpose: Reports the GitHub Actions caches saved in the scope of one pull request and, with Apply, deletes them.

Boundary: **Executable**. Preview API: **ShouldProcess**. Guarded functions: 0.

See [the complete review](preview-support.md) for orchestration guards, delegated effects and static-analysis limits.
<!-- script-contract:end -->

<!-- credits:begin -->
## Credits

This document is covered by the mandatory [CREDITS.md](../../CREDITS.md), which records the licenses of all softwares which have QuietCli companions
<!-- credits:end -->
