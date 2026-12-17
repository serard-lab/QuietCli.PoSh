#requires -Version 7.6
BeforeAll {
    Import-Module ([IO.Path]::Combine($PSScriptRoot,'..','..','support','TestWorkspace.psm1')) -DisableNameChecking -ErrorAction Stop
    $script:library=Import-QuietTestLibrary -Name 'WorkflowDocumentation'
    # The pinned parser lives in the Core resources of the checkout, which a mutation sandbox does not copy: the resource
    # is resolved against the workspace the runner names, by the real function behind the Ensure-QuietResource alias,
    # kept by reference: Resources is loaded inside the library, not where the double runs.
    $script:realEnsure = & $script:library { (Import-Module ([IO.Path]::Combine((Split-Path $ExecutionContext.SessionState.Module.Path -Parent), 'Resources.psm1')) -DisableNameChecking -ErrorAction Stop -PassThru).ExportedFunctions['Assert-QuietResource'] }
    $script:resourceRoot = Get-QuietTestWorkspaceRoot
    Mock Ensure-QuietResource -ModuleName WorkflowDocumentation { & $script:realEnsure -WorkspaceRoot $script:resourceRoot @PesterBoundParameters }
}

Describe 'Get-QuietWorkflowReadme' {
    It 'lists each workflow with its source and contract, in the given order' {
        $readme=Get-QuietWorkflowReadme -Entries @(
            [pscustomobject]@{Name='z-last.yml';RelativePath='.github/workflows/z-last.yml';DocRelativePath='docs/ci/github/script-z-last.md'}
            [pscustomobject]@{Name='a first.yaml';RelativePath='.github/workflows/a first.yaml';DocRelativePath='docs/ci/github/script-a first.md'}
        )
        $lines=$readme.Split("`n")
        $lines[0]|Should -BeExactly '# GitHub workflow documentation'
        $table=[Array]::IndexOf($lines,'| Workflow | Contract |')
        $lines[$table+1]|Should -BeExactly '| --- | --- |'
        $lines[$table+2]|Should -BeExactly '| [z-last.yml](../../../.github/workflows/z-last.yml) | [documentation](script-z-last.md) |'
        $lines[$table+3]|Should -BeExactly '| [a first.yaml](../../../.github/workflows/a first.yaml) | [documentation](script-a first.md) |'
        $lines[$table+4]|Should -BeExactly ''
        $lines[$table+5]|Should -BeExactly '[Execution model](../execution-model.md) and [automation requirements](../../README-automation-contracts.md).'
        $readme|Should -Match '\]\(\.\./\.\./\.\./scripts/Sync-GitHubWorkflowsReadme\.ps1\)'
    }

    It 'renders an empty table and ends with exactly one LF' {
        $readme=Get-QuietWorkflowReadme -Entries @()
        $readme|Should -Match "\| --- \| --- \|`n`n\[Execution model\]"
        $readme.EndsWith(".md).`n")|Should -BeTrue
        $readme|Should -Not -Match "`r"
    }
}

Describe 'Get-QuietWorkflowYamlParser' {
    It 'forwards an explicit confirmation to the resource preparation' {
        Mock Ensure-QuietResource -ModuleName WorkflowDocumentation { $script:restore = $PesterBoundParameters.Clone(); & $script:realEnsure -WorkspaceRoot $script:resourceRoot @PesterBoundParameters }
        $parser = Get-QuietWorkflowYamlParser -ConfirmRestore $false
        $parser | Should -Not -BeNullOrEmpty
        $restore.Confirm | Should -BeFalse
        $restore.WhatIf | Should -BeFalse
    }

    It 'refuses a parser resource that is not ready' {
        Mock Ensure-QuietResource -ModuleName WorkflowDocumentation { [pscustomobject]@{ State = 'Missing' } }
        { Get-QuietWorkflowYamlParser -Preview } | Should -Throw -ExpectedMessage 'WorkflowYamlResourceNotReady: preview cannot prepare the missing parser.'
    }
}

Describe 'Get-QuietWorkflowDocumentation' {
    BeforeEach {
        $script:root = [IO.Path]::Combine($TestDrive, 'ws-' + [guid]::NewGuid().ToString('N'))
        $script:writeWorkflow = { param([string]$Name, [string]$Text) $null = New-QuietTestFile ([IO.Path]::Combine($root, '.github', 'workflows', $Name)) $Text }
    }

    It 'renders container images and links only documented scripts' {
        & $writeWorkflow 'build.yml' @'
on: push
jobs:
  image:
    runs-on: ubuntu-latest
    container: {image: 'mcr.microsoft.com/powershell:7'}
    steps:
      - run: ./scripts/Documented.ps1
  plain:
    runs-on: ubuntu-latest
    container: alpine:3
    steps:
      - run: ./scripts/Undocumented.ps1
'@
        $null = New-QuietTestFile ([IO.Path]::Combine($root, 'docs', 'scripts', 'Documented.md')) '# Documented'
        $generated = @(Get-QuietWorkflowDocumentation -WorkspaceRoot $root -Confirm:$false)[0].Generated
        $generated | Should -Match ([regex]::Escape('| image | runner ubuntu-latest; container mcr.microsoft.com/powershell:7 |'))
        $generated | Should -Match ([regex]::Escape('| plain | runner ubuntu-latest; container alpine:3 |'))
        $generated | Should -Match ([regex]::Escape('[`./scripts/Documented.ps1`](../../scripts/Documented.md)'))
        $generated | Should -Match ([regex]::Escape('`./scripts/Undocumented.ps1` |'))
    }

    It 'refuses <Case>' -ForEach @(
        @{ Case = 'two workflows with one base name'; Files = @(@('a.yml', "on: push`njobs: {x: {runs-on: ubuntu-latest}}`n"), @('a.yaml', "on: push`njobs: {x: {runs-on: ubuntu-latest}}`n")); Code = 'WorkflowDocBasenameCollision' }
        @{ Case = 'a workflow without jobs'; Files = @(, @('b.yml', "on: push`n")); Code = 'WorkflowStructureInvalid: b.yml' }
        @{ Case = 'job names that share a diagram id'; Files = @(, @('c.yml', "on: push`njobs: {a-b: {runs-on: x}, a_b: {runs-on: x}}`n")); Code = 'WorkflowDiagramIdCollision' }
        @{ Case = 'a dependency on an unknown job'; Files = @(, @('d.yml', "on: push`njobs: {a: {runs-on: x, needs: ghost}}`n")); Code = 'WorkflowDependencyMissing: a/ghost' }
    ) {
        foreach ($file in $Files) { & $writeWorkflow $file[0] $file[1] }
        { Get-QuietWorkflowDocumentation -WorkspaceRoot $root -Confirm:$false } | Should -Throw -ExpectedMessage $Code
    }
}
