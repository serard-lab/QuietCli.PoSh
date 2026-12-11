# Testing And Qualification

> This file contains complete sections moved from the supplied original `AGENTS.md`. The section bodies below are preserved verbatim; consult the root `AGENTS.md` index for routing.

## Native PTY mutation qualification

- GitHub workflows exclude native TTY/PTY execution and the standalone properties, fuzzing and mutation matrix to limit duration. Pass `-SkipTty` through Windows, container and packaging test launchers. Record TTY as excluded, never successful. Local defaults and standalone campaign scripts remain available.
- Invoke src/Core/test/FrenchExDev2.QuietCli.Core.Tests.PoSh/native-tests/Invoke-PtyMutation.ps1 locally with its visible monitor, or with -CompilerPath gcc -Headless in CI. The existing compiler is required; no installation is implicit.
- The unmodified 43-assertion baseline must pass before evaluating the 31 source-checked targeted mutations. Reject survivors, invalid mutants, timeouts and infrastructure errors. This catalogue does not establish exhaustive mutation coverage.
- Preserve artifacts/pty-mutation reports and distinguish killed, survived, invalid, timed-out and infrastructure-failed mutants. Upload reports even when the gate fails.

- The GitHub qualification gate waits for Windows, Linux and performance evidence. Its explicit `-SkipTty` scope expects native mutation to be skipped and records the exclusion. The local default gate still requires native mutation for Core/All.
- The reusable workflow exposes qualified_sha only after that gate passes. Gallery publication explicitly requests All, requires a successful qualification result with qualified_sha equal to github.sha, and checks out that exact revision. No previous revision's success qualifies a new delivery.

- Run native C mutation through Invoke-ContainerCi.ps1 -Suite Mutation with ExpectedRuntimeIdentifier. Every Linux matrix target must succeed; image compilers are installed inside the CI images, never on the host. Windows uses the separate C# ConPTY implementation.


## CI bootstrap and mandatory native phases

- Local native C qualification includes compilation, unit/process properties, coverage-guided fuzzing and mutation. GitHub CI does not run these TTY campaigns. They need only source files, PowerShell, GCC/Clang (or Zig for the C bridge build) and native system libraries. No Core manifest, engine assembly or built test fixture is required.
- Full local native qualification requires 43 assertions including six generated property groups, 20,000 libFuzzer executions with ASan/UBSan, and 31 detected targeted mutants. Missing, skipped, failed, timed-out or incomplete phases block full native qualification. They are outside the explicitly reduced GitHub CI scope. Assert-PtyQualification.ps1 enforces this independently of the product.
- Initialize-CiProcess.ps1 is only a compatibility entry point for Ci.Process.ps1. It defines no pump/quiet aliases, provider catalogues or analysis contracts.

- Native staging copies only C sources, C-only test drivers and C transport resources. It never requests compiled .NET build manifests. Probe-Independent.ps1 rejects product assemblies/manifests and traps accidental AI command calls; its independence receipt and the real guest exit code are required for CI success.

Native mutation containers have a 1 GiB cgroup memory limit. On musl the fuzzer requires that external limit before disabling its defective internal RSS-monitor thread; ASan, UBSan and LeakSanitizer remain enabled. The delivery guard requires at least 20,000 executed fuzz inputs, all process properties and all 31 targeted mutants. Runtime-leak reproducers are retained for the separate future libFuzzer patch.

<!-- test-strategy:begin -->

## Full QuietCli test qualification

- Full qualification covers all first-party QuietCli executable code, including the engine, native bridges, companions and repository tooling, across every required platform and host.
- Require 100% coverage of executable code and 100% branch coverage. Report both metrics separately for each implementation scope. Instrumentation gaps or missing scope make the qualification incomplete.
- Require 100% of non-equivalent mutants to be killed. Retain evidence for every excluded equivalent mutant. A survivor, invalid mutant, crash, timeout or infrastructure error blocks qualification.
- Execute 100% of each declared fuzzing campaign, including its required targets, seed corpora, execution budgets and sanitizer configurations. Campaigns must complete without unresolved crashes, sanitizer findings, timeouts or missing evidence. Retain the exact corpus, seed and execution count.
- Record the source revision, measured scope and each outcome in the qualification evidence. A filtered run or a hosted matrix with explicit exclusions provides partial evidence.


## Property testing, fuzzing and mutation testing

- Property-based testing, fuzzing and mutation testing are mandatory parts of the test strategy for every implementation language, including PowerShell, C#, C and future languages. Consider all three when writing or changing tests; ordinary example tests alone do not satisfy this strategy. Reuse and extend existing companion test projects, generators, corpora, mutation catalogues and runners.
- Define independent business properties and invariants, generate varied valid inputs, and fuzz malformed inputs, boundary values and relevant state/stream sequences. Use mutation testing to verify that assertions detect meaningful behavior changes; assertions must not merely duplicate the implementation. Keep each language's coverage and remaining gaps explicit.
- Execute the relevant campaigns when necessary: new or changed behavior, parsers or serializers, protocols or input validation, state/lifecycle/concurrency logic, a bug exposing a missing invariant, changes to assertions/generators/corpora/mutation tooling, or a dependency/runtime change affecting those guarantees. Run a deterministic regression for each discovered defect and retain its minimized reproducer or seed.
- Scope runs to the affected component and its dependent behavior. Do not rerun every campaign after every edit, read-only operation or documentation-only change. Reuse successful evidence only while its source, tests, dependencies, runtime and configuration remain applicable; explain the selected scope and why existing evidence is sufficient when no new campaign is needed.
- Before release/publication, execute the full required qualification matrix for the delivered revision. A targeted development run does not replace release qualification. Missing tooling or an unexecuted required campaign is an explicit qualification gap, never an implicit pass or an automatic waiver.
- Bound campaign duration and resources, retain seeds/corpora and source identity, and report property/fuzz executions and mutation outcomes separately. Investigate surviving mutants; distinguish equivalent mutants with evidence from missing assertions, invalid mutants, crashes, timeouts and infrastructure failures. Preserve failures and respect the repository's visible-monitor and artifact rules.
<!-- test-strategy:end -->

<!-- design-principles:begin -->

## Local test reports

- Store local test progress, summaries, logs and mutation reports outside the checkout, under `%TEMP%\QuietCli2\<workspace-id>\<category>\<run-id>` on Windows (the system temporary directory on other platforms). Resolve the path with `scripts/lib/ReportPaths.psm1` / `Get-QuietReportRoot`; do not hard-code a user name or recreate local report directories under `artifacts/`.
- For this checkout, the resolved root is `C:\Users\serard\AppData\Local\Temp\QuietCli2\874a99c9b658`. Companion reports are under `tests`; container, Gallery-validation and mutation reports use separate categories. Launchers print the exact run path and monitor reopening command.
- Preserve explicit `-RunDirectory` overrides. CI retains repository `artifacts/` paths for its upload contracts. Do not move an active run. Keep toolchains, package outputs and the protected monorepo-migration archive separate from test reports.
- Temporary storage may be cleared by the operating system. Export evidence requiring durable retention before cleanup; never silently delete failure diagnostics, seeds or mutation results.
<!-- local-test-reports:end -->


## Test selection and fail-fast

- Local commits and pushes on work branches (including feature/* and fix/*) do not require or automatically start companion suites. Keep the shared manifest/source/documentation checks and external dependency integrity contracts. Ask before launching a full local companion or mutation campaign unless the user explicitly requested that run. A local checkpoint is not qualification evidence.
- GitHub workflows own the required PR/develop/release qualification. Full, unfiltered evidence is required for the scope claimed by those workflows and publication gates; partial, stopped or cancelled runs never qualify a delivery. Remote branch protection remains a separate repository configuration.
- `Invoke-WorkspaceCi.ps1 -StopOnFirstFailure` is an opt-in development switch: the monitor stops at the first failing case so it can be fixed immediately. The report states "stopped at case N of M" and is flagged incomplete.
- `Invoke-WorkspaceCi.ps1 -Case <wildcard>` runs only the matching cases. The report is flagged partial. The two options can be combined.
- Both options apply to the owning Core, Git or Vagrant runner (the worker exposes QUIETCLI_TEST_CASE / QUIETCLI_TEST_STOP_ON_FIRST_FAILURE). Each companion declares its own .psm1 metadata and manifest TestCatalogue/TestExecution policy; shared infrastructure discovers/validates it without importing product code. Summaries carry Partial, Incomplete, StoppedAt and Skipped; partial/stopped runs never qualify.
- Core is a mixed companion suite, not a unit-only suite. Real Git repositories, filesystem changes, package installation and child-process checks are integration effects. Identify known integration cases in report metadata; do not label unreviewed cases as unit tests. See [commit-suite boundaries](docs/testing/commit-workspace.md).
- The C# test executable accepts `--case <wildcard>` and `--stop-on-first-failure` for direct runs (for example `dotnet QuietCli.Engine.Tests.dll <nativeDir> --case "*framer*"`); its JSON summary reports the same fields. Incomplete and partial runs never count as qualification evidence.


## Mandatory Core performance evidence

- Core/All runs fresh-session import measurements, ten diagnostic controls and eight owned Core-only porcelain-v2 Git fixture states. `Invoke-WorkspaceCi.ps1 -Suite Integration -SkipBuild -Profiler` selects the focused development scope. No Git business companion is loaded by these subjects.
- Shared ci.yml prepares checksum-pinned Profiler 4.3.0 and dotnet-trace 10.0.750501 in a private runner cache. Linux stages them into the networkless guest. PS line data and CLR traces are collected separately from ordinary benchmark samples; isolated hosting requires both owned target PIDs.
- Each Core matrix job builds integrity-checked evidence and HTML/Markdown/JSON reports and uploads them with if: always(). Core profiling defaults to enabled and is explicitly requested by automatic callers. The performance-results job verifies/downloads all eight production Windows/Linux bundles (ten with explicitly selected Preview) and publishes a standalone combined HTML with profiling details plus Markdown/JSON/checksums. Qualification and reused All receipts require its success; absent/failed/skipped profiling cannot qualify Core evidence.
- Missing jobs, failed functional checks, absent profiles and modified trace files are explicit evidence gaps. Frame-name counts are not CPU percentages. Preserve raw/converted traces, source identities, seeds, partial failures and tool receipts in the CI artifacts. See src/Core/src/FrenchExDev2.QuietCli.Core.PoSh/PERFORMANCES.md for definitions and measured scope.


## Configuration and delivery validation

- `QUIETCLI_CONFIG_DIRECTORY` is the only product configuration environment override. Other `QUIETCLI_*` test-worker controls do not configure the product. Do not restore old database, hosting or tracking environment overrides.
- The lazy YAML snapshot, configuration cmdlets, unique representation receipts and per-encoding token measurements follow [the configuration contract](docs/README-configuration.md). No automatic native tokenization or Recall capture is implied.
- `scripts/Invoke-WorkspaceCi.ps1 -Suite ConfigurationDelivery -SkipBuild` runs the focused properties, malformed YAML corpus, historical SQLite fixtures and targeted PowerShell/C# mutations with the shared visible monitor. Core/All also includes its functional baseline. Preserve the full release matrix requirements.


## Run-profile tooling qualification

- Use `scripts/Invoke-WorkspaceCi.ps1 -Suite RunProfiles -SkipBuild -TimeoutSeconds 600` for the complete tooling suite, and `-Suite RunProfilesMutation -TimeoutSeconds 3300` for the entire targeted catalogue. Both retain the shared visible monitor and external report directories.
- CI runs both suites on Windows x64 stable integrated hosting for Core/All. A skipped required functional case or any surviving, crashed, invalid or timed-out mutant blocks that Windows job and qualification. Git-only development does not run tooling campaigns.
- Benchmark properties and malformed samples, native-boundary fixtures, profiler/cache unit cases and actual-process smoke tests are distinct evidence. Never present three A/A smoke pairs as false-positive calibration or a ReadyToRun speedup.


## Gallery preview qualification

- Use `scripts/Invoke-WorkspaceCi.ps1 -Suite GalleryPreview -SkipBuild` for version examples/properties, malformed counters, staged-manifest checks, real offline nupkg preparation and installation, publication-boundary fixtures and targeted version mutations. Tooling includes the functional packaging baseline; product Core/All retains its Core-only installation regression.
- Publication fixtures use aliases and a non-secret placeholder; never substitute a real Gallery key or send a real publication as a test. The `psgallery` environment must allow the `FrenchExDev2.QuietCli.Core.PoSh/v*` and `FrenchExDev2.QuietCli.Git.PoSh/v*` tag namespaces for their releases; any configured approval protection still applies and is never disabled implicitly.
