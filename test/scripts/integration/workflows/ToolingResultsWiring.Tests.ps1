#requires -Version 7.6
# tooling-ci.yml always publishes three separate results from all of its jobs, and ci.yml hands each one, plus the
# overall tooling workflow result, to Assert-QualificationGate.
BeforeAll {
    Import-Module ([IO.Path]::Combine($PSScriptRoot,'..','..','support','TestWorkspace.psm1')) -DisableNameChecking -ErrorAction Stop
    $root=Get-QuietTestWorkspaceRoot
    # The pinned YAML parser shipped with Core.
    $null=[Reflection.Assembly]::LoadFrom([IO.Path]::Combine($root,'src','Core','src','FrenchExDev2.QuietCli.Core.PoSh','resources','yaml','YamlDotNet.dll'))
    $parser=[YamlDotNet.Serialization.DeserializerBuilder]::new().Build()
    $tooling=$parser.Deserialize([IO.File]::ReadAllText([IO.Path]::Combine($root,'.github','workflows','tooling-ci.yml'),[Text.Encoding]::UTF8))
    $ci=$parser.Deserialize([IO.File]::ReadAllText([IO.Path]::Combine($root,'.github','workflows','ci.yml'),[Text.Encoding]::UTF8))
    $job=$tooling['jobs']['results']
    $step=@($ci['jobs']['qualification-gate']['steps']|Where-Object {$_['id'] -ceq 'gate'})[0]
}

Describe 'Tooling results wiring' {
    It 'runs the results job always, after every tooling job' {
        [string]$job['if']|Should -BeExactly '${{ always() }}'
        (@($job['needs']|Sort-Object) -join ',')|Should -BeExactly 'core-independence,mutation-complete,run-profiles-mutation,script-mutation,script-mutation-complete,script-tests,script-tests-alpine,tooling'
    }

    It 'exposes <Name> from the results step through the reusable workflow' -ForEach @(@{Name='functional_result'},@{Name='mutation_result'},@{Name='completion_result'}) {
        [string]$tooling['on']['workflow_call']['outputs'][$Name]['value']|Should -BeExactly ('${{ jobs.results.outputs.'+$Name+' }}')
        [string]$job['outputs'][$Name]|Should -BeExactly ('${{ steps.results.outputs.'+$Name+' }}')
    }

    It 'passes <Output> to the gate as -<Parameter>, skipped when tooling does not run' -ForEach @(
        @{Variable='TOOLING_RESULT';Output='functional_result';Parameter='ToolingResult'}
        @{Variable='TOOLING_MUTATION_RESULT';Output='mutation_result';Parameter='ToolingMutationResult'}
        @{Variable='TOOLING_COMPLETION_RESULT';Output='completion_result';Parameter='ToolingCompletionResult'}
    ) {
        [string]$step['env'][$Variable]|Should -BeExactly ('${{ !inputs.run_tooling && ''skipped'' || needs.tooling.outputs.'+$Output+' }}')
        ([string]$step['run']).Contains('-'+$Parameter+' $env:'+$Variable)|Should -BeTrue
    }

    It 'passes the overall tooling workflow result to the gate' {
        [string]$step['env']['TOOLING_WORKFLOW_RESULT']|Should -BeExactly '${{ needs.tooling.result }}'
        ([string]$step['run']).Contains('-ToolingWorkflowResult $env:TOOLING_WORKFLOW_RESULT')|Should -BeTrue
    }
}
