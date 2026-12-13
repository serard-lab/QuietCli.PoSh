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

The Tooling companion checks missing parents, Unicode, relative paths and a blocked-parent
counterexample. Atomic replacement does not promise durable storage after a machine crash.

## Line endings

Its JSON output is normalized to LF through [`ConvertTo-QuietLfText`](TextLines.md) from [TextLines](TextLines.md), the repository's shared line-ending rule, instead of a local `Replace` chain. `ConvertTo-Json` escapes CR inside strings, so the written bytes are unchanged.

<!-- script-contract:begin -->
## Execution contract

Purpose: Publishes UTF-8 JSON atomically, creating missing destination directories for reports and monitors.

Boundary: **Library**. Preview API: **Library**. Guarded functions: 0.

See [the complete review](../preview-support.md) for orchestration guards, delegated effects and static-analysis limits.
<!-- script-contract:end -->

<!-- credits:begin -->
## Credits

This document is covered by the mandatory [CREDITS.md](../../../CREDITS.md), which records the licenses of all softwares which have QuietCli companions
<!-- credits:end -->
