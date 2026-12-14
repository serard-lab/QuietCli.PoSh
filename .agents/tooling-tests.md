---
kind: scope
scopes: src/Tooling/**, src/Distribution/**
facets: testing, qualification, publication
---
# Tooling and Distribution test companions

Two private test companions with no business module. Neither is ever published to the Gallery. READMEs: [Tooling tests](../src/Tooling/test/FrenchExDev2.QuietCli.Tooling.Tests.PoSh/README.md), [Distribution tests](../src/Distribution/test/FrenchExDev2.QuietCli.Distribution.Tests.PoSh/README.md).

## Ownership

| Companion | Owns | Requires |
| --- | --- | --- |
| `Tooling.Tests` | qualification of the repository automation: release gates, CI structure, PowerShell source and layout checks | assertion helpers of `Core.Tests`; independent of the Core product matrix |
| `Distribution.Tests` | the complete Core distribution cases: embedded architectures, installation of the public package without sources or Git, packaged Recall tools | `Core.Tests` only |

- Each manifest declares its runner, its complete test metadata and its execution policy. Shared infrastructure discovers them without importing product code: see [workspace](workspace.md).
- The literal test catalogue belongs to the companion. Private assertion helpers stay in `Core.Tests`.
- Tests of the `scripts/lib` libraries do not belong here: see [script-tests](script-tests.md).

## Running

```powershell
pwsh -File scripts/Invoke-WorkspaceCi.ps1 -Suite Tooling -SkipBuild
pwsh -File scripts/Invoke-WorkspaceCi.ps1 -Suite Distribution -SkipBuild
pwsh -File scripts/Invoke-WorkspaceCi.ps1 -Suite Tooling -SkipBuild -Case '<wildcard>'   # partial, development only
```

- Local runs use the visible monitor. A `-Case` filter is partial evidence and never qualifies: see [qualification](qualification.md).
- Hosted CI runs Distribution once, in the tooling job, through `Test-CoreIndependence.ps1 -Suite Distribution -SkipBuild`, in an owned checkout without Git.

## Distribution rules

- The package is installed and probed as a consumer would: no source tree, no Git, no neighbouring checkout.
- A nearby checkout never substitutes its intact binary receipt for the receipt of the package.
- The probe emits a structured JSON result on success and on failure, and keeps a nonzero exit for a rejection.
- A damaged binary must be rejected with the exact `RecallToolsBinaryIntegrityFailed` message. A decoder failure, an unrelated child error or a console formatting change never counts as that rejection.

## Tooling rules

- Assert a behaviour, not an exact text: the release-gate and CI-structure cases enumerate status combinations and kill targeted mutants.
- A CI structure case that checks a workflow is a structural proof. The hosted run stays the evidence that the workflow works: see [ci](ci.md).
- Publication cases run offline with aliases and a placeholder key. Never send a real publication as a test: see [publication](publication.md).

## Do not

- Make Distribution depend on the Git business module: its owned checkout has none.
- Mark a filtered or skipped case as passed.
