# Dotnet

> This file contains complete sections moved from the supplied original `AGENTS.md`. The section bodies below are preserved verbatim; consult the root `AGENTS.md` index for routing.

## SDK readiness

@AGENTS-SDK-READINESS.md


## .NET release installation and SDK pins

Use [README-dotnet-and-global-dot-json.md](docs/README-dotnet-and-global-dot-json.md) and the mirrored [script/library documentation](docs/scripts/README.md) for the imported .NET tooling. This complements the existing SDK/Crossgen2 feasibility checker; neither readiness command installs anything.

- RAC-NET-001: `Test-DotNetReadiness.ps1`, `Install-DotNet.ps1`, `Update-DotNetGlobalJson.ps1` and their exported functions support standard WhatIf/Confirm. WhatIf makes no HTTP/native probes, downloads, directories, backups, pin/report writes, pulls or environment edits. Wrappers confirm the full operation once and delegate only after approval.
- RAC-NET-002: use official Microsoft channel metadata, semantic SDK ordering and stable releases by default. Previews/RCs require `-Preleases` (aliases `-Prerelease`/`-Prereleases`). Network/TLS/authentication failures remain Unknown; never infer absence from them or silently select another tag/version.
- RAC-NET-003: install a SHA-512-verified portable SDK in its own version directory, then verify the exact SDK and applicable core/ASP.NET/Desktop runtimes before promotion. Reuse a complete version and refuse implicit repair/deletion of an existing version. SDK bundles include applicable runtimes. Machine installation, IIS, OS dependencies and workloads are separate operations.
- RAC-NET-004: update only exact selected global.json files, defaulting to this checkout's root global.json. Validate the whole batch first; preserve unrelated JSON values, msbuild-sdks and existing rollForward unless explicitly overridden. Require Create for a missing file and AllowDowngrade for a lower pin. Do not migrate another checkout's pins implicitly.
- RAC-NET-005: require a verified exact installed SDK before writing unless SkipInstalledCheck explicitly prepares a CI pin. Preserve original bytes in unique backups, reject duplicate properties, detect observed source changes and replace each changed file atomically in UTF-8/LF. Idempotent updates make no backup; changed formatting/comments may be normalized. Portable sdk.paths entries are relative to each target, with host fallback, and require a .NET 10+ host.
- RAC-NET-006: PullImages is opt-in and uses RAC-ENV-001's shared resolver: invocation, selected checkout dotenv, discovery. WhatIf never resolves a runtime. Start no daemon; update no pins after a requested pull fails. ActivateSession changes only this process PATH/DOTNET_ROOT when explicitly requested, never profiles or persistent settings.
- RAC-NET-007: infrastructure uses `scripts/lib/Ci.Process.psm1`, without importing the product engine or requiring a built Core. Keep HTTP, native query, archive and pin policies in `scripts/lib/`; assertions belong in Core.Tests. Use `scripts/Invoke-DotNetTests.ps1` or the shared `Invoke-WorkspaceCi.ps1 -Suite DotNet -SkipBuild` for focused monitored evidence, retaining source hashes, seeds and separate property/fuzz/mutation counts. This is not full companion/release qualification and does not establish unexecuted platforms, real installations/pulls or interactive confirmation behavior.
- RAC-NET-008: `Update-DotNetCiLock.ps1` follows the exact SDK in global.json and resolves canonical archive SHA-512 values from official Microsoft metadata for all required RIDs before writing any selected lock. IncludeDevelopmentLock explicitly adds Windows SDK ZIP pins. RefreshBaseImages resolves the current Debian/Alpine tag index digests through official registry metadata, verifies received bytes and required platforms, and downloads no layers. Distribution tag changes are explicit; platform presence does not qualify OS-package, PowerShell or application compatibility. Preserve unrelated tool pins. WhatIf makes no metadata request; PlanOnly may query but writes nothing. Source hashing prunes portable .dotnet payloads and generated pin/lock backups.
- RAC-NET-009: `Update-DotNetRuntimeFrameworkVersion.ps1` updates explicit target-framework runtime properties or an unambiguous single-target project, preserving other frameworks and surrounding XML. Reject DTDs, links, ambiguous MSBuild conditions, targets outside the selected checkout and implicit downgrades before writing the batch. Back up original bytes and replace changed files atomically per file. SDK/runtime source declarations are versioned in Git without duplicate workspace-lock labels; setup-dotnet jobs read global.json rather than duplicating an SDK literal.

<!-- docs-credits:begin -->
