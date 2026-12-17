# ScriptsImpact.psm1

<!-- script-source:begin -->
Source file: [`lib/ScriptsImpact.psm1`](../../../scripts/lib/ScriptsImpact.psm1)
<!-- script-source:end -->

## Purpose and usage

Test discovery reports relative paths with `/` as the directory separator on every host.

Chooses which script tests and mutation targets must run after a change below `scripts/` or `test/scripts/`. Without it, every such change would rerun the whole script test suite and every mutation shard.

```powershell
$impact=Get-QuietScriptsImpact -WorkspaceRoot . -ChangedPaths @('scripts/lib/CiPlanResults.psm1')
$impact.TestFiles        # unit/lib/CiPlanResults.Tests.ps1, unit/quality/Inventory.Tests.ps1, ...
$impact.MutationTargets  # CiPlanResults
$selection=Resolve-QuietScriptsCiSelection -WorkspaceRoot . -Scope scripts -Tests '["unit/lib/CiPlanResults.Tests.ps1"]' -Targets '["CiPlanResults"]'
```

[`New-CiImpactPlan.ps1`](../New-CiImpactPlan.md) calls `Get-QuietScriptsImpact` with the plan's `ScriptPaths` (see [`CiImpact.psm1`](CiImpact.md)). It writes the selection to the `script_tests` and `script_mutation_targets` outputs. The `script-selection` job of `tooling-ci.yml` validates them with `Resolve-QuietScriptsCiSelection`, which also deals the selected targets into the mutation jobs.

### Exported functions

| Function | Returns |
| --- | --- |
| `Get-QuietScriptsTestFiles -TestsRoot` | Every `*.Tests.ps1` under `unit/` and `integration/`, relative to the tests root, in ordinal order. |
| `Get-QuietScriptsImpact -WorkspaceRoot -ChangedPaths [-PreviousMutationCatalogue]` | `{SchemaVersion=1; AllTests; AllTargets; TestFiles; MutationTargets; Reasons}`. Files and targets keep their catalogue order. Each reason is `{Selection; Name; Reason}`, where `Reason` reads `<path>: <code>`. |
| `Get-QuietScriptMutationBatches -Catalogue -Selected [-Count] [-Alone]` | One `{Name; Targets}` per batch that holds a selected target, in batch order. `Name` reads `batch-01`, `batch-02` and so on; `Targets` keeps the catalogue order. |
| `Test-QuietScriptsTestsRequireBuild -TestsRoot [-Kind] [-Path]` | `$true` when the tests of the kind (`Unit`, `Integration` or `All`), narrowed to the given files or directories, include one that declares `#ScriptsImpact: RequiresBuild`. A path that names no test selects nothing. A local container run of [Invoke-ScriptsTests.psm1](Invoke-ScriptsTests.md) skips its build when this is `$false`. |
| `Resolve-QuietScriptsCiSelection -WorkspaceRoot -Scope -Tests -Targets [-MutationBatchCount] [-MutationAlone] [-Workers]` | `{AllTests; TestFiles; MutationTargets; MutationBatches; RequiresBuild; TestWorkers}`. `TestWorkers` lists the requested worker counts, or 0 alone, the default of the test runner. Anything but distinct counts from 1 to 64 fails with `ScriptsCiWorkersInvalid`. `all` expands to every known test or target. `MutationBatches` is the result of `Get-QuietScriptMutationBatches` for the selected targets. |

### Mutation batches

One batch is one `script-mutation` job of `tooling-ci.yml` with one incremental cache. A target must therefore keep its batch from one run to the next, or its saved outcomes are in the cache of another job.

- The batch of a target depends on the catalogue, `Count` (8 by default, 1 to 99) and `Alone`. It never depends on the selection.
- Each `Alone` target owns a batch. These batches come first, in catalogue order.
- The other targets are dealt in catalogue order over the remaining batches, one after the other. Their batches differ by at most one target.
- A batch without a selected target is left out, so a partial selection starts fewer jobs.
- Appending a target to the catalogue moves no other target. Inserting or removing one moves the targets after it.

| Error | Cause |
| --- | --- |
| `ScriptMutationBatchTargetDuplicate` | A name is given twice in the catalogue, the selection or `Alone`. |
| `ScriptMutationBatchTargetUnknown: <name>` | A selected or `Alone` name is not in the catalogue. Names are compared with exact case. |
| `ScriptMutationBatchCountInvalid` | `Alone` names more targets than `Count`, or leaves no batch for the other targets. |

### Selection rules

A test file is selected when one of these holds:

| Reason | Condition |
| --- | --- |
| `TestChanged` | The test file itself changed. |
| `ReachesScript` | A changed script is in the closure of the file's references. The closure is the one the mutation cache computes (`Get-QuietScriptMutationSourceFiles`) from the file and the support modules. It is evaluated backwards, once per plan: from each changed script to every test, support module, target module and script that names it, directly or through other scripts, with each file scanned once (`Get-QuietScriptMutationReferences`). One closure per test file and per target took about 10 seconds; the backward walk keeps the same selection and reasons. |
| `ReadsEveryScript` | Any script changed, and the file declares `#ScriptsImpact: AllScripts` on a line of its own. Use this for inventories and analyzers, which read every script without importing them. |

A mutation target is selected (`ReachesTarget`) when a changed path is in one of these:
- its module closure;
- one of its unit test files;
- one of its `Inputs` globs, matched against the changed paths themselves (`Test-QuietScriptMutationInputMatch`), without walking the trees they name.

A change to `test/scripts/mutation.targets.psd1` compares literal declarations by target name. Added or edited targets select their mutation shards and declared unit tests with `MutationTargetChanged`. Whitespace, comments and hashtable key order do not affect the comparison. The shared-input fallback applies if the baseline is missing or unusable, or if a target was removed.

Some changes select everything, with the reason recorded:

| Reason | Change | Selects |
| --- | --- | --- |
| `DeletedScriptInput` | A changed path no longer exists. | Every test and every target. |
| `ScriptData` | A script file that is not `.ps1` or `.psm1`. | Every test and every target. |
| `SharedTestInput` | A test-root support, analyzer, settings or inventory file, or a mutation catalogue change requiring the fallback. | Every test and every target. |
| `TestRunnerChanged` | A file in the closure of `Invoke-ScriptsTests.ps1`. | Every test and every target. |
| `MutationEngineChanged` | A file in the closure of `Invoke-ScriptsMutation.ps1`. | Every target. |

Markdown paths select nothing.

A test file that declares `#ScriptsImpact: RequiresBuild` drives the built quiet engine (for example `Start-QuietWorkBranch.Tests.ps1`). When such a file is selected, `RequiresBuild` is true, and `script-tests` builds Core and Git before it runs. The same rule decides whether a local container run builds the engine (`Test-QuietScriptsTestsRequireBuild`).

### Errors

| Error | Cause |
| --- | --- |
| `ScriptsImpactPathInvalid` | An empty path, NUL, a backslash, a rooted path or a `..` segment. |
| `ScriptsImpactPathOutsideScripts: <path>` | A path outside the case-sensitive `scripts/` and `test/scripts/` prefixes. |
| `ToolingScopeInvalid` | A scope other than `full` or `scripts`. |
| `ToolingFullScopeSelectsAll` | Scope `full` with a selection other than `all`. |
| `ScriptsCiSelectionInvalid` | A selection that is neither `all` nor a JSON array of non-empty strings. |
| `ScriptsCiTestUnknown: <name>`, `ScriptsCiTargetUnknown: <name>` | A name outside the catalogue. Names match case-sensitively. |

## Dependencies and side effects

The module imports [`ScriptMutation.psm1`](ScriptMutation.md), which reads the targets file, and [`ScriptMutationCache.psm1`](ScriptMutationCache.md), which scans references and matches `Inputs` globs. It only reads files: it writes nothing and starts no process.

## Critical review

- `scripts/lib/ScriptsImpact.psm1:24` reads only a literal baseline catalogue. The comparison falls back to the shared-input selection if the baseline cannot be parsed as data or contains a target missing from the current catalogue.
- The selection is only as precise as the reference scan of the mutation cache. That scan follows quoted `<name>.ps1`/`<name>.psm1` literals and `Import-QuietTestLibrary` names. It over-includes rather than under-includes. A dependency built from a computed name is invisible to it, so a test file that needs it must name the file literally or declare `#ScriptsImpact: AllScripts`.
- Coverage is global, so a selective run is a partial run without coverage. Coverage is measured only when every test runs: the runner, a shared input or a manual `Tooling` dispatch.
- `test/scripts/unit/lib/ScriptsImpact.Tests.ps1` covers:
  - a fixture repository with a runner, an engine, targets with `Inputs`, quoted headers and a non-test file;
  - every reason;
  - catalogue additions, edits, formatting changes, removals and an invalid baseline;
  - empty, unsafe and outside paths;
  - monotonicity and order invariance under a seeded property;
  - every `Resolve-QuietScriptsCiSelection` rejection, with fuzzed selections;
  - the batches: the dealing order, alone targets, partial selections, every rejection, and a seeded property that no selection and no appended target moves a target to another batch.
- `test/scripts/integration/entrypoints/New-CiImpactPlan.Tests.ps1` checks the resulting plan outputs on a real git fixture.

## Verdict

The selection is conservative: whenever it cannot bound a change, it runs every test and every target. A manual `Tooling` dispatch of `companions-ci.yml` still runs the full campaign.

<!-- script-contract:begin -->
## Execution contract

Purpose: Lists the *.Tests.ps1 files under unit/ and integration/ of a tests root, relative to it with '/', in ordinal order.

Boundary: **Library**. Preview API: **Library**. Guarded functions: 0.

See [the complete review](../preview-support.md) for orchestration guards, delegated effects and static-analysis limits.
<!-- script-contract:end -->

<!-- credits:begin -->
## Credits

This document is covered by the mandatory [CREDITS.md](../../../CREDITS.md), which records the licenses of all softwares which have QuietCli companions
<!-- credits:end -->
