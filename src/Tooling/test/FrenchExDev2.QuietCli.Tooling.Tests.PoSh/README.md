# QuietCli repository tooling tests

This private test companion owns repository automation qualification, independently of the Core product matrix.

The existing release-gate case verifies separate functional, script-mutation,
mutation-completeness and overall-workflow results: 250 status combinations,
malformed needs objects, no-write preview, 24 gate cases and three targeted mutants.
The existing PowerShell help/syntax case shares its inert source assertion with
the local registry and early required CI job. It also checks generated Unicode
sources, nested/filter help, malformed syntax/encoding, three mutants and an
unstaged repair that must not conceal a staged defect. Original LF and JSON-writer
properties remain in that owning case. Filtered runs remain partial evidence.
It is never published to PowerShell Gallery. Its own manifest declares its runner, complete test metadata and execution policy.

Distribution.Tests separately owns the three complete Core distribution cases. The same tooling job runs them once in an owned Git-absent checkout with verified reused binaries; product matrix rows keep their native RID.

`./scripts/Invoke-WorkspaceCi.ps1 -Suite Tooling -SkipBuild` runs the complete tooling catalogue with the visible local monitor.
Use `-Case '<wildcard>'` for an explicitly partial development run.
The `GitHub CI separates native containers, Docker fallback and workstation launchers` case includes an offline publication regression derived from the shared Docker setup action. Eight scenarios cover the four Linux RIDs with and without BuildKit caching, checking daemon identity across private registry credentials, exact image tags, digest receipts and credential cleanup. Omitting `set-host: true` reproduces `DockerPublicationChangedDaemon`. This evidence does not execute a Docker daemon or publish an image.

The same case exercises registry HTTP processing for single-image manifests, OCI indexes, Docker manifest lists and nested indexes. Seed `20261113` varies platform/descriptor order and leaf format across 128 valid properties. The malformed corpus checks altered root/configuration bytes, missing/ambiguous platforms and references, server errors, digest syntax, JSON, schema and media types. Targeted mutants remove index negotiation, force the wrong architecture, replace the root digest with a child digest and bypass content verification. Requests use an in-memory HTTP handler; no image layers, credentials or live registry are needed.

Product `All` discovers Core, Git and Vagrant; the CI gate separately requires the tooling workflow when shared sources change.
Private assertion helpers remain in Core.Tests and are invoked in that module's scope; ownership of the literal catalogue belongs here.

Each existing FrenchExDev PowerShell module is an application consumer. It can use Core and the separately generated companion for its executable.
An application module does not become a QuietCli companion merely because it uses QuietCli.
