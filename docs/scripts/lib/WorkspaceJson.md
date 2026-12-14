# WorkspaceJson.psm1

<!-- script-source:begin -->
Source file: [`lib/WorkspaceJson.psm1`](../../../scripts/lib/WorkspaceJson.psm1)
<!-- script-source:end -->

## Purpose and usage

Exports `Write-WorkspaceJson -Path <file> -Value <metadata>` to publish UTF-8 JSON with LF
line endings through a same-directory temporary file and an atomic replacement. Creates
missing parent directories and removes its owned temporary file on failure.

## Dependencies and effects

Uses PowerShell JSON conversion and System.IO only. Import with `-DisableNameChecking
-ErrorAction Stop`; import defines the function without writing files or initializing a product.
Common re-exports this command; SourceIdentity imports it directly to write build manifests.
This shared dependency avoids a Common/SourceIdentity import cycle.

The function writes only when explicitly invoked. It is an internal writer used by guarded
operations and progress reporters, and delegates preview policy to those callers. It performs
no native execution, network access or automatic business-output capture. Its JSON depth is 32.

## Validation and limits

[`unit/lib/WorkspaceJson.Tests.ps1`](../../../test/scripts/unit/lib/WorkspaceJson.Tests.ps1) checks
missing parents, BOM-free UTF-8 with LF, relative paths, the 32-level depth, single-move
replacement, temporary-file cleanup on failure, and on Windows the bounded retry while the
destination is locked, giving up after the retries and not retrying for an absent destination. The 20 ms wait between attempts is the private `Wait-QuietWorkspaceJsonRetry`, so the tests count the retries with a double instead of timing them on a busy machine.
Atomic replacement does not promise durable storage after a machine crash.

## Line endings

Its JSON output is normalized to LF through [`ConvertTo-QuietLfText`](TextLines.md) from [TextLines](TextLines.md), the repository's shared line-ending rule, instead of a local `Replace` chain. `ConvertTo-Json` escapes CR inside strings, so the written bytes are unchanged.

<!-- script-contract:begin -->
## Execution contract

Purpose: Waits 20 ms before the next attempt to replace a locked destination.

Boundary: **Library**. Preview API: **Library**. Guarded functions: 0.

See [the complete review](../preview-support.md) for orchestration guards, delegated effects and static-analysis limits.
<!-- script-contract:end -->

<!-- credits:begin -->
## Credits

This document is covered by the mandatory [CREDITS.md](../../../CREDITS.md), which records the licenses of all softwares which have QuietCli companions
<!-- credits:end -->
