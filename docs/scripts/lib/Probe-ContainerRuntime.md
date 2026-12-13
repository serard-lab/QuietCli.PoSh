# Probe-ContainerRuntime.psm1

<!-- script-source:begin -->
Source file: [`lib/Probe-ContainerRuntime.psm1`](../../../scripts/lib/Probe-ContainerRuntime.psm1)
<!-- script-source:end -->

Implements [Probe-ContainerRuntime.ps1](../Probe-ContainerRuntime.md). Exports only "Invoke-QuietScriptProbeContainerRuntime". Imported without name checking; import defines the command without running the operation.

# Probe-ContainerRuntime.ps1

## Purpose

Runs *inside* an owned, networkless Linux diagnostic container (never on the host) to collect host/runtime identity (libc family, ELF machine type, framework version, `DOTNET_ROOT*` variables) and to explicitly load exactly one checksum-verified `libe_sqlite3.so` asset, without ever initializing the product's database or engine. It solves the problem of diagnosing SQLite/.NET native-interop mismatches (musl vs glibc, wrong architecture) across container base images, independently of the product's own startup path. It is invoked exclusively by `Invoke-ContainerRuntimeDiagnosis.ps1`, which copies this script (along with `Ci.Process.ps1` and `RuntimeTargets.ps1`) into the container and runs it via `podman exec ... pwsh -File /diagnostic/Probe-ContainerRuntime.ps1 ...` (confirmed at `Invoke-ContainerRuntimeDiagnosis.ps1` lines 86 and 110).

## Usage

| Parameter | Type | Mandatory | Default |
|---|---|---|---|
| `OutputPath` | `string` | Yes | — |
| `AssetsRoot` | `string` | Yes | — |
| `ExpectedRuntimeIdentifier` | `string` (`ValidatePattern('^linux-(musl-)?(x64|arm64)$')`) | Yes | — |

```powershell
pwsh -File /diagnostic/Probe-ContainerRuntime.ps1 `
    -OutputPath /diagnostic/Default.json `
    -AssetsRoot /diagnostic/assets `
    -ExpectedRuntimeIdentifier linux-x64
```

## Dependencies

- Dot-sources `Ci.Process.ps1` and `RuntimeTargets.ps1` (lines 16-17) — relative to its *own* `$PSScriptRoot`, which is the `/diagnostic` staging directory inside the container (not the original `scripts/` folder), since `Invoke-ContainerRuntimeDiagnosis.ps1` copies these three files together (line 86) before invoking this one.
- Uses `[Runtime.InteropServices.NativeLibrary]::Load`/`GetExport`/`Free` (lines 42-48) to dynamically load the candidate `libe_sqlite3.so` and call its `sqlite3_libversion` export through a `Cdecl` delegate built via `Add-Type` (lines 63-69) — this is the one place in the file that genuinely touches unmanaged/native surface.
- Reads `/proc/self/maps` and `/etc/os-release` (lines 53, 56) — hard Linux-only filesystem assumptions; the script will fail immediately (or behave unpredictably) outside a Linux container, which is intentional given its sole caller only runs it inside Linux containers.
- Reads `assets.json` (line 50) from `-AssetsRoot`, an inventory file written by the caller (`Invoke-ContainerRuntimeDiagnosis.ps1` line 94) describing expected per-RID SHA-256 hashes.
- Assumes `AssetsRoot` is laid out as `<AssetsRoot>/<Rid>/libe_sqlite3.so` beside an `assets.json` sibling.

## Side effects

- Writes `OutputPath` multiple times during execution (`Save-RuntimeProbe`, called at lines 62, 70, 72, 74) — once per phase (`Identity`, `RawNativeLoad`, `ExpectedNativeLoad`, `Complete`) — explicitly so that a crash mid-probe still leaves the last completed phase's JSON on disk for diagnosis (stated intent in the `Save-RuntimeProbe` synopsis, lines 19-21). This is a deliberately good crash-forensics pattern.
- Loads (and later frees) a native shared library into the current process via `NativeLibrary::Load`/`Free` (lines 42, 48) — the only true runtime/process-level side effect, and it is explicitly scoped (loaded, queried, freed) rather than left resident.
- No network access, no git, no writes outside `OutputPath`.

## Findings

- No correctness bugs were found in the phase-sequenced JSON-writing or in the native-load/free lifecycle (the `try/finally` at lines 41-48 correctly frees the handle even on failure).
- `Save-RuntimeProbe` (lines 18-23) uses `[IO.File]::WriteAllTextAsync(...).GetAwaiter().GetResult()` (line 22) — correctly following the repo's async-preference convention even in this otherwise synchronous script. Good compliance, not a defect.
- CONVENTION: the file is written in the same extremely dense, multi-statement-per-line style noted in other scripts in this batch (e.g. line 57's single-line `[ordered]@{...}` spanning many fields, lines 53-54, 56 packing loops/conditions onto one line each). This matches the pre-existing style critique in `docs/audits/2026-11-08-ecosystem-usage-review.md` for sibling scripts in this folder, and applies equally here — it materially reduces readability for a security/diagnostics-sensitive script that others will need to audit carefully.
- DESIGN: `Invoke-RuntimeNativeProbe` (lines 24-49) validates `$Rid` with a regex and an explicit `..` check (line 31) before building a file path from it — this is good input sanitization given `$Rid` ultimately traces back to caller-controlled data (`$report.RuntimeIdentifier` or `$ExpectedRuntimeIdentifier`), and the `ValidatePattern` on `$ExpectedRuntimeIdentifier` (line 14) further constrains the explicit-target path. No path-traversal weakness found.
- Security observation (not a defect, worth documenting): this script dynamically loads and calls into an arbitrary native library via `NativeLibrary::Load` + a hand-built function pointer delegate (lines 42-45) based on a hash comparison against `assets.json` (line 36). The hash check is a meaningful integrity gate, but `assets.json` itself is written by the *caller* script and copied into the container alongside the assets — i.e. the integrity of this diagnostic is only as strong as the caller's staging step, which this script correctly does not try to re-verify beyond the hash comparison it's given. This is appropriate scoping, not a bug, but worth flagging as a trust boundary for any future reviewer: `assets.json` must itself come from a trusted build artifact, never user input.
- Testability: `test/scripts/unit/lib/Probe-ContainerRuntime.Tests.ps1` covers the RID parameter validation and the no-write preview on every platform. A Linux-only context (skipped elsewhere) runs the real probe against TestDrive asset trees: the host identity report, refusal of assets that are missing from the inventory, hash-mismatched or lacking the SQLite export (the .NET runtime's own `libSystem.Native.so` stands in for a loadable library without that export), and the skip of an asset whose crafted ELF header names another machine. No real SQLite asset is loaded, so a successful `sqlite3_libversion` call stays covered only by the container diagnosis itself. The probe still has no mutation target: its Linux-only branches cannot reach `Break = 100` on the Windows workstation runs, and the hosted script mutation job has not yet run them.

## Verdict

Fit for purpose for its narrow diagnostic role; the phase-sequenced crash-forensics writes and the explicit hash-gated native load are solid design choices. The remaining improvement is a mutation target for the probe once its Linux-only unit context is part of a Linux mutation run; until then its assertions are example and refusal checks only.

## Line endings

Its JSON output is normalized to LF through [`ConvertTo-QuietLfText`](TextLines.md) from [TextLines](TextLines.md), the repository's shared line-ending rule, instead of a local `Replace` chain. `ConvertTo-Json` escapes CR inside strings, so the written bytes are unchanged.

<!-- script-contract:begin -->
## Execution contract

Purpose: Collects Linux host identity and explicitly loads verified SQLite assets inside an owned diagnostic container.

Boundary: **Library**. Preview API: **Library**. Guarded functions: 1.

See [the complete review](../preview-support.md) for orchestration guards, delegated effects and static-analysis limits.
<!-- script-contract:end -->

<!-- credits:begin -->
## Credits

This document is covered by the mandatory [CREDITS.md](../../../CREDITS.md), which records the licenses of all softwares which have QuietCli companions
<!-- credits:end -->
