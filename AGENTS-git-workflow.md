# Git Workflow

> This file contains complete sections moved from the supplied original `AGENTS.md`. The section bodies below are preserved verbatim; consult the root `AGENTS.md` index for routing.

## Commit checkpoints

- Never edit or commit on `develop`, or push directly to it. Create a `fix/*`, `feature/*`, `chore/*`, `companion/*` or `doc/*` branch from the observed `develop` revision before changing sources, with `./scripts/Start-QuietWorkBranch.ps1 -Kind <kind> -Name <name>`: it pulls `develop`, starts from it (never from the current branch, never tracking it) and carries pending work over through a retained stash. `release/*` version commits remain reserved for `Invoke-QuietRelease.ps1`. Deliver through a pull request and the required GitHub CI, including for workflow/CI changes; never bypass checks or use CI-skip commit directives. Remote `develop` protection must require pull requests and the successful `QuietCli required CI` check, including for administrators.
- Create commits at validated, coherent checkpoints for each module or change. Account explicitly for every created, modified or deleted file in that change; do not accumulate unrelated completed work without committing it. One commit per file is not required.
- Commit from this monorepo root. Cross-module changes belong together when splitting them would break dependency contracts, builds or tests. Keep unrelated module changes separate and order shared foundations before their consumers.
- After completing and validating requested work, make its checkpoint commit without waiting for another reminder. Review the exact staged paths and diff, and use a message describing the resulting behavior and relevant validation. Change external dependency locks only for their corresponding reviewed inputs; internal sources need no lock refresh. Build/test execution alone does not authorize unrelated commits; never include secrets, generated artifacts or another task's unfinished work.
- Preserve completed work in commits before starting a new phase or any operation that could replace it. Never reset, clean or discard uncommitted workspace changes as part of a test. Mutating Git fixtures must be owned disposable repositories; non-repository tests must use an external temporary directory with parent-repository discovery explicitly blocked.
- Never create child repositories or independent module histories. A commit does not authorize pushing, tagging, publication or release.
<!-- commit-checkpoints:end -->
