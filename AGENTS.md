# QuietCli2 monorepo — agent entry point

This file is the always-read index for repository work. The complete normative
requirements remain in the companion policy files below. **Do not treat this
index as a replacement for those policies.**

## Mandatory operating principles

- QuietCli is the product name; preserve the repository's existing package,
  module, project, and Gallery identities.
- Before any repository operation, inspect the existing scripts and prefer
  extending a suitable script over ad hoc shell commands. Automatable
  repository operations belong in `scripts/`.
- Keep changes within the relevant project boundaries and respect the
  dependency graph. Do not introduce unnecessary dependencies or duplicate
  existing capabilities.
- Read the applicable specialized policy before changing automation,
  architecture, tests, CI, Git/release behavior, documentation, or .NET
  tooling. The policy files preserve the original requirements in full.
- Validate changes with the repository's prescribed scripts and suites.
  Distinguish focused/partial evidence from full qualification; never claim
  a suite or platform was validated when it was not.
- Respect preview and confirmation semantics. Do not perform pushes, tags,
  publication, or other externally visible actions without the required
  explicit authorization.
- Preserve source encoding, line-ending, documentation, credits, and
  generated-index contracts.

## Specialized policies

- [Automation and script contracts](AGENTS-automation.md) — script-first
  workflow, RAC requirements, shared check registry, automation behavior.
- [Product identity and documentation](AGENTS-product-and-docs.md) — product
  and Gallery identities, production documentation, mandatory credits, and
  script documentation.
- [Architecture and dependencies](AGENTS-architecture.md) — monorepo project
  boundaries, dependency-aware CI, NuGet package map, modular design, encoding.
- [Testing and qualification](AGENTS-testing-and-qualification.md) — native
  PTY, CI phases, test suites, property/fuzz/mutation, reports, performance,
  configuration, run profiles, Gallery preview.
- [Git workflow](AGENTS-git-workflow.md) — commit checkpoints and associated
  authorization/evidence rules.
- [.NET tooling and SDK policy](AGENTS-dotnet.md) — SDK readiness, installation,
  pinning, and RAC-NET requirements.

## How to apply these policies

1. For a task, read this file and the specialized file(s) covering the
   affected area before editing.
2. If a change crosses areas, consult every relevant policy; do not assume
   one file supersedes another.
3. Preserve the exact acceptance criteria and RAC identifiers in the
   specialized policies.
4. When adding a new rule, place it in the appropriate specialized policy and
   add its destination to `AGENTS-RULE-MAP.md`.
5. `AGENTS.original.md` is included as an unchanged audit copy of the source
   supplied for this restructuring.
