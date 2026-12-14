# PowerShellReleases.psm1

<!-- script-source:begin -->
Source file: [`lib/PowerShellReleases.psm1`](../../../scripts/lib/PowerShellReleases.psm1)
<!-- script-source:end -->

## Purpose and exports

Engine-independent PowerShell release/resource verification and lock planning. Import only declares functions and strict mode.

| Function | Responsibility |
| --- | --- |
| Get-QuietPowerShellReleaseResources | Resolve Microsoft GA, newer published preview or pending next tag; probe native archives and matching SMA NuGet package; inspect both Alpine architectures. |
| Get-QuietAlpinePowerShellPackage | Parse bounded native APKINDEX metadata and probe the exact package URL. |
| New-QuietPowerShellResourcePlan | Pure validation and proposed host/image documents, with explicit Alpine-lag authorization. |
| Update-QuietPowerShellCiLock | Guard the audit/update, support PlanOnly and create backups/atomic per-file writes. |

```mermaid
flowchart TD
    M[Official release metadata] --> V[GA, published newer preview and archive digests]
    A[Native Alpine indexes] --> P[Exact APK availability]
    N[Matching SMA NuGet package] --> R[Validated resource plan]
    V --> R
    P --> R
    R --> E{Alpine GA unavailable?}
    E -- Yes --> X[Require explicit lag exception and retain native package]
    E -- No --> C[Require compatible separately pinned runtime]
    X --> W[Optional reviewed lock update]
    C --> W
```

## Dependencies and effects

Bounded HTTPS on official GitHub/raw GitHub, NuGet and Alpine hosts; .NET JSON/hash/gzip/tar APIs; no native command, product module or daemon. HTTP errors remain failures/unknown availability, without retries. Archive existence and digests are metadata evidence; preparation independently hashes downloaded bytes. Alpine package signatures are enforced by apk during actual image construction, not by this inventory parser.

WhatIf on orchestration returns before HTTP/import/writes; PlanOnly queries but writes nothing. Only PowerShell fields and the explicit exception change in image locks; SDK, OS digest and Alpine runtime pins are preserved. Atomicity is per destination file. Compile-time package references and workflow documentation are separate reviewed source changes.

## Critical review and verdict

`scripts/lib/PowerShellReleases.psm1:1` separates transport, native package inventory, pure policy and writes. Offline tests cover malformed evidence, independent matrix cross-products, preserved pins, explicit lag, no-effect previews and guard mutants. Live inventory confirms resource availability; local GA execution and hosted cross-platform qualification remain separate evidence. No absent preview hash or musl ARM64 archive is fabricated.

`Update-QuietPowerShellCiLock` (:158) encodes each lock as UTF-8 without BOM with LF endings, writes a unique `<lock>.tmp-<32 hex>` sibling, moves it over the target and always deletes the temporary file afterwards (:183), including when the move fails. The `PowerShellReleases` mutation target (Break 100) documents its equivalents: the decoding-only BOM flag and dispose-only blocks of the Alpine reader, and boundary comparisons whose equality case cannot occur because a preview or rc version always carries a prerelease label.

These assertions live in `test/scripts/unit/lib/PowerShellReleases.Tests.ps1`, which also checks that a generated host lock is accepted by [`Get-GitHubCiWindowsMatrix`](GitHubCi.md) with preview still opt-in. They moved there from the former Core.Tests case `CI requires GA native hosts and explicitly optional next-version preview`.

## Line endings

Its JSON output is normalized to LF through [`ConvertTo-QuietLfText`](TextLines.md) from [TextLines](TextLines.md), the repository's shared line-ending rule, instead of a local `Replace` chain. `ConvertTo-Json` escapes CR inside strings, so the written bytes are unchanged.

<!-- script-contract:begin -->
## Execution contract

Purpose: Provide PowerShellReleases automation.

Boundary: **Library**. Preview API: **Library**. Guarded functions: 2.

See [the complete review](../preview-support.md) for orchestration guards, delegated effects and static-analysis limits.
<!-- script-contract:end -->

<!-- credits:begin -->
## Credits

This document is covered by the mandatory [CREDITS.md](../../../CREDITS.md), which records the licenses of all softwares which have QuietCli companions
<!-- credits:end -->
