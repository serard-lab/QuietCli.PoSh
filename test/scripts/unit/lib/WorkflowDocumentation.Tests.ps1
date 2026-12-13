#requires -Version 7.6
BeforeAll {
    Import-Module ([IO.Path]::Combine($PSScriptRoot,'..','..','support','TestWorkspace.psm1')) -DisableNameChecking -ErrorAction Stop
    $null=Import-QuietTestLibrary -Name 'WorkflowDocumentation'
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
