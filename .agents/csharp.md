---
kind: scope
scopes: **/*.cs
facets: coding, errors, performance
---
# C# sources

Every-language rules: [coding](coding.md). SDK, pins and project files: [dotnet](dotnet.md). Engine boundaries: [engine](engine.md).

## Project settings in force

| Setting | Value | Where |
| --- | --- | --- |
| warnings | errors | `Directory.Build.props` |
| target frameworks | `net10.0;net11.0` | each engine project |
| nullable reference types | enabled | each engine project |
| XML documentation file | generated | each engine project |
| package versions | central, no `Version=` in a project | `Directory.Packages.props` |

A missing XML comment on a public member is therefore a build error, not a style remark.

## Rules

```csharp
/// <summary>Completes when the native process has exited.</summary>
/// <param name="token">Cancels the wait, not the process.</param>
Task WaitAsync(CancellationToken token);
```

- Document types, methods and parameters. Say what a cancellation or a timeout does and does not do.
- Prefer async I/O and pass a `CancellationToken` through. Never block on a task in the engine.
- Honour nullability: no `!` to silence a warning that reports a real null.
- Bound every buffer, loop and wait: see [errors](errors.md).
- Dispose what you open. A process handle, a stream and a pipe each have one owner.
- Keep allocation out of the protected hot paths: see [performance](performance.md).

## PowerShell boundary

- Compile against `System.Management.Automation` without shipping it: the host supplies it at run time.
- Never load the .NET 11 engine assembly into a .NET 10 PowerShell process. Auto hosting selects the build: see [engine](engine.md).
- Code that must run on both frameworks compiles for both. A framework-specific API sits behind a conditional block, with a test on each target.

## Build and tests

```powershell
pwsh -NoProfile -File scripts/Build-Workspace.ps1
pwsh -File scripts/Invoke-ScriptsTests.ps1 -Kind Unit -Path unit/lib/DotNetReadiness.Tests.ps1,unit/lib/DotNetProvisioning.Tests.ps1,unit/lib/DotNetLocks.Tests.ps1   # focused, partial
```

- Build through `Build-Workspace.ps1` (RAC-BUILD-001), not an ad hoc `dotnet build` of one project.
- A new compiled project is declared in its module manifest and joins the solution: see [workspace](workspace.md).
- Parsers of native output get examples, properties, fuzzing and mutation: see [testing](testing.md).

## Do not

- Pin a package version in a project file.
- Add a business-object serialization step to the direct read path.
- Catch `Exception` to continue. Catch the specific failure, or let it surface with its code.
