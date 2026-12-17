#requires -Version 7.6
# Contracts between tooling-ci.yml and the script test platform: every script test host, every mutation target, one completion gate.
BeforeAll {
    Import-Module ([IO.Path]::Combine($PSScriptRoot,'..','..','support','TestWorkspace.psm1')) -Force -DisableNameChecking -ErrorAction Stop
    Import-QuietTestLibrary -Name CiCompanions
    Import-QuietTestLibrary -Name ScriptMutation
    Import-QuietTestLibrary -Name ScriptsImpact
    $root=Get-QuietTestWorkspaceRoot
    # Reading the catalogue loads the pinned YAML parser shipped with Core.
    $null=Read-QuietCiCompanions -WorkspaceRoot $root
    $workflow=[YamlDotNet.Serialization.DeserializerBuilder]::new().Build().Deserialize([IO.File]::ReadAllText([IO.Path]::Combine($root,'.github','workflows','tooling-ci.yml'),[Text.Encoding]::UTF8))
    $jobs=$workflow['jobs']
    $runs={param($Job)(@($Job['steps']|ForEach-Object {[string]$_['run']})) -join "`n"}
    $uses={param($Job,$Prefix)@($Job['steps']|Where-Object {([string]$_['uses']).StartsWith($Prefix,[StringComparison]::Ordinal)})}
    $indexOf={param($Job,$Step)[Array]::IndexOf(@($Job['steps']),$Step)}
    $targets=@(Read-QuietScriptMutationTargets -Path ([IO.Path]::Combine($root,'test','scripts','mutation.targets.psd1')) -ScriptsRoot ([IO.Path]::Combine($root,'scripts')) -TestsRoot ([IO.Path]::Combine($root,'test','scripts')))
}

Describe 'tooling-ci.yml selection' {
    It 'defaults every input to the full campaign, so callers without inputs keep it' {
        $inputs=$workflow['on']['workflow_call']['inputs']
        (@($inputs.Keys)|Sort-Object -CaseSensitive) -join ','|Should -BeExactly 'build_artifact,mutation_parallel,scope,script_mutation_no_input_cache,script_mutation_targets,script_test_workers,script_tests'
        [string]$inputs['build_artifact']['type']|Should -BeExactly 'string'
        [string]$inputs['build_artifact']['default']|Should -BeExactly ''
        [string]$inputs['mutation_parallel']['type']|Should -BeExactly 'boolean'
        [string]$inputs['mutation_parallel']['default']|Should -BeExactly 'true'
        [string]$inputs['scope']['default']|Should -BeExactly 'full'
        [string]$inputs['script_tests']['default']|Should -BeExactly 'all'
        [string]$inputs['script_test_workers']['default']|Should -BeExactly '[]'
        [string]$inputs['script_mutation_targets']['default']|Should -BeExactly 'all'
        [string]$inputs['script_mutation_no_input_cache']['type']|Should -BeExactly 'boolean'
        [string]$inputs['script_mutation_no_input_cache']['default']|Should -BeExactly 'false'
    }

    It 'validates the selection once and exposes only booleans and JSON lists' {
        $job=$jobs['script-selection']
        $job.ContainsKey('needs')|Should -BeFalse
        $job.ContainsKey('if')|Should -BeFalse -Because 'an invalid selection must fail the campaign, not skip it'
        (@($job['outputs'].Keys)|Sort-Object -CaseSensitive) -join ','|Should -BeExactly 'batches,requires_build,run_mutation,run_tests,targets,tests,workers'
        $step=@($job['steps']|Where-Object {$_['id'] -ceq 'select'})[0]
        [string]$step['env']['TOOLING_SCOPE']|Should -BeExactly '${{ inputs.scope }}'
        [string]$step['env']['SCRIPT_TESTS']|Should -BeExactly '${{ inputs.script_tests }}'
        [string]$step['env']['SCRIPT_TEST_WORKERS']|Should -BeExactly '${{ inputs.script_test_workers }}'
        [string]$step['env']['SCRIPT_MUTATION_TARGETS']|Should -BeExactly '${{ inputs.script_mutation_targets }}'
        [string]$step['run']|Should -Match ([regex]::Escape('Resolve-QuietScriptsCiSelection -WorkspaceRoot . -Scope $env:TOOLING_SCOPE -Tests $env:SCRIPT_TESTS -Targets $env:SCRIPT_MUTATION_TARGETS -MutationBatchCount 12 -Workers $env:SCRIPT_TEST_WORKERS'))
        [string]$step['run']|Should -Match ([regex]::Escape('workers=(ConvertTo-Json -InputObject $selection.TestWorkers -Compress);')) -Because 'one count still serializes as a JSON array'
        [string]$step['run']|Should -Match ([regex]::Escape('ConvertTo-Json -InputObject @($selection.MutationBatches|ForEach-Object {[ordered]@{name=$_.Name;targets=$_.Targets}}) -Compress -Depth 3')) -Because 'the matrix reads lower-case name and targets'
        [string]$step['run']|Should -Match ([regex]::Escape('batches=$batches;'))
    }

    It 'runs <Job> only for the full scope' -ForEach @(
        @{Job='core-independence';Condition='inputs.scope == ''full'''}
        @{Job='tooling';Condition='inputs.scope == ''full'''}
        @{Job='run-profiles-mutation';Condition='inputs.scope == ''full'''}
        @{Job='mutation-complete';Condition='${{ always() && !cancelled() && inputs.scope == ''full'' }}'}
    ) {
        [string]$jobs[$Job]['if']|Should -BeExactly $Condition
    }
}

Describe 'tooling-ci.yml script tests' {
    It 'skips the NuGet cache in jobs that only use a shared build' {
        $tooling=@(& $uses $jobs['tooling'] './.github/actions/cache-nuget')
        $scripts=@(& $uses $jobs['script-tests'] './.github/actions/cache-nuget')
        $independence=@(& $uses $jobs['core-independence'] './.github/actions/cache-nuget')
        foreach($steps in $tooling,$scripts,$independence){$steps.Count|Should -Be 1}
        $tooling[0]['if']|Should -BeExactly "`${{ inputs.build_artifact == '' }}"
        $scripts[0]['if']|Should -BeExactly "`${{ needs.script-selection.outputs.requires_build == 'true' && inputs.build_artifact == '' }}"
        $independence[0].ContainsKey('if')|Should -BeFalse -Because 'Core without Git always builds its own sources'
    }

    It 'runs every script test with coverage, or only the selected files, on Windows and Linux' {
        $job=$jobs['script-tests']
        (@($job['strategy']['matrix']['os'])|Sort-Object -CaseSensitive) -join ','|Should -BeExactly 'ubuntu-26.04,windows-2025'
        [string]$job['needs']|Should -BeExactly 'script-selection'
        [string]$job['if']|Should -BeExactly 'needs.script-selection.outputs.run_tests == ''true'''
        $commands=& $runs $job
        $commands|Should -Match ([regex]::Escape('./scripts/Initialize-TestTools.ps1'))
        $step=@($job['steps']|Where-Object {$_['id'] -ceq 'script_tests'})[0]
        [string]$step['env']['SCRIPT_TESTS']|Should -BeExactly '${{ needs.script-selection.outputs.tests }}'
        $lines=@(([string]$step['run']).Split("`n",[StringSplitOptions]::RemoveEmptyEntries))
        $lines.Count|Should -Be 4
        $lines[1]|Should -BeExactly '$options=@{Headless=$true;RunDirectory=''./artifacts/script-tests'';ThrottleLimit=$workers;TimeoutSeconds=5400}'
        $lines[2]|Should -BeExactly 'if($env:SCRIPT_TESTS -ceq ''all''){$options.Coverage=$true}else{$options.Path=[string[]](ConvertFrom-Json $env:SCRIPT_TESTS)}'
        $lines[3]|Should -BeExactly './scripts/Invoke-ScriptsTests.ps1 @options'
        [int]$job['timeout-minutes']*60|Should -BeGreaterThan 5400 -Because 'the runner reports its own timeout before the job is killed'
        $commands|Should -Not -Match 'Kind|FullNameFilter|Tag' -Because 'only the impact selection may make a run partial'
    }

    It 'runs <Job> once per worker count, each with its own name and artifact' -ForEach @(@{Job='script-tests'},@{Job='script-tests-alpine'}) {
        $matrix=$jobs[$Job]['strategy']['matrix']
        [string]$matrix['workers']|Should -BeExactly '${{ fromJson(needs.script-selection.outputs.workers) }}'
        [string]$jobs[$Job]['strategy']['fail-fast']|Should -BeExactly 'false' -Because 'another count still tells whether the failure depends on the grouping'
        [string]$jobs[$Job]['name']|Should -Match ([regex]::Escape('workers ${{ matrix.workers || ''auto'' }}'))
        $step=@($jobs[$Job]['steps']|Where-Object {$_['id'] -ceq 'script_tests'})[0]
        [string]$step['env']['WORKERS']|Should -BeExactly '${{ matrix.workers }}'
        [string]$step['run']|Should -Match ([regex]::Escape('ThrottleLimit=$workers;'))
        $line=@(([string]$step['run']).Split("`n")|Where-Object {$_.StartsWith('$workers=')})
        $line.Count|Should -Be 1
        $saved=$env:WORKERS
        try{
            $count={param([string]$Requested)$env:WORKERS=$Requested;& ([scriptblock]::Create($line[0]+';$workers'))}
            & $count '5'|Should -Be 5 -Because 'a requested count is passed as it is'
            & $count '0'|Should -Be ([Math]::Max(1,[Environment]::ProcessorCount-1)) -Because 'a hosted runner keeps one processor free by default'
        }finally{$env:WORKERS=$saved}
        [string]@(& $uses $jobs[$Job] 'actions/upload-artifact@')[0]['with']['name']|Should -Match ([regex]::Escape('-workers${{ matrix.workers || ''auto'' }}-'))
    }

    It 'builds the engine only when a selected test declares it' {
        $build=@($jobs['script-tests']['steps']|Where-Object {([string]$_['run']).Contains('./scripts/Build-Workspace.ps1')})
        $build.Count|Should -Be 1
        [string]$build[0]['if']|Should -BeExactly "needs.script-selection.outputs.requires_build == 'true' && inputs.build_artifact == ''"
        $load=@(& $uses $jobs['script-tests'] './.github/actions/load-ci-build')
        $load.Count|Should -Be 1
        [string]$load[0]['if']|Should -BeExactly "needs.script-selection.outputs.requires_build == 'true' && inputs.build_artifact != ''"
    }

    It 'runs the same selection on Alpine musl in the digest-pinned SDK container, with its own bound and artifact' {
        $job=$jobs['script-tests-alpine']
        [string]$job['runs-on']|Should -BeExactly 'ubuntu-26.04'
        [int]$job['timeout-minutes']|Should -Be 150 -Because 'the guest restores the resources and builds Core and Git itself'
        @($job['strategy']['matrix'].Keys) -join ','|Should -BeExactly 'workers'
        [string]$job['needs']|Should -BeExactly 'script-selection'
        [string]$job['if']|Should -BeExactly 'needs.script-selection.outputs.run_tests == ''true'''
        (& $uses $job './.github/actions/cache-nuget').Count|Should -Be 0 -Because 'the guest restores its own packages'
        (& $uses $job './.github/actions/load-ci-build').Count|Should -Be 0 -Because 'a host build cannot run on musl'
        $step=@($job['steps']|Where-Object {$_['id'] -ceq 'script_tests'})[0]
        [string]$step['env']['SCRIPT_TESTS']|Should -BeExactly '${{ needs.script-selection.outputs.tests }}'
        [string]$step['env']['REQUIRES_BUILD']|Should -BeExactly '${{ needs.script-selection.outputs.requires_build }}'
        $lines=@(([string]$step['run']).Split("`n",[StringSplitOptions]::RemoveEmptyEntries))
        $lines[4]|Should -BeExactly './scripts/Invoke-ContainerScriptsTests.ps1 @options'
        $lines[2]|Should -Match ([regex]::Escape("Image=`$env:SCRIPTS_TESTS_IMAGE;Pull=`$true;RunDirectory='./artifacts/script-tests'"))
        $upload=@(& $uses $job 'actions/upload-artifact@')
        $upload.Count|Should -Be 1
        [string]$upload[0]['with']['name']|Should -BeExactly 'serard-lab-quietcli-script-tests-alpine-workers${{ matrix.workers || ''auto'' }}-${{ github.sha }}-attempt${{ github.run_attempt }}'
    }

    It 'restores the pinned test tool archives before initializing them' -ForEach @(@{Job='script-tests'},@{Job='script-tests-alpine'},@{Job='script-mutation'}) {
        $restore=@(& $uses $jobs[$Job] './.github/actions/cache-test-tools')
        $restore.Count|Should -Be 1
        $initialize=@($jobs[$Job]['steps']|Where-Object {([string]$_['run']).Contains('./scripts/Initialize-TestTools.ps1')})[0]
        (& $indexOf $jobs[$Job] $restore[0])|Should -BeLessThan (& $indexOf $jobs[$Job] $initialize)
    }
}

Describe 'tooling-ci.yml script mutation' {
    It 'runs the selected targets in batches, one job each' {
        @($targets).Count|Should -BeGreaterThan 0
        $job=$jobs['script-mutation']
        (@($job['strategy']['matrix'].Keys) -join ',')|Should -BeExactly 'batch'
        [string]$job['strategy']['matrix']['batch']|Should -BeExactly '${{ fromJson(needs.script-selection.outputs.batches) }}' -Because 'Resolve-QuietScriptsCiSelection deals the selected targets into batches'
        [string]$job['strategy']['fail-fast']|Should -BeExactly 'false'
        [string]$job['strategy']['max-parallel']|Should -BeExactly '${{ inputs.mutation_parallel && 12 || 1 }}' -Because 'the twelve batches of -MutationBatchCount 12 then run at once'
        [string]$job['name']|Should -BeExactly 'Script mutation (${{ matrix.batch.name }})'
        (& $runs $job)|Should -Not -Match '-NoCache' -Because 'the content-addressed cache is what makes a batch incremental'
        (& $runs $job)|Should -Not -Match '\$\{\{' -Because 'the batch reaches the script through env'
    }

    It 'waits for every script test job and starts only when each one passed or had no test to run' {
        $job=$jobs['script-mutation']
        @($job['needs'])|Should -Be @('script-selection','script-tests','script-tests-alpine')
        [string]$job['if']|Should -BeExactly '${{ !cancelled() && needs.script-selection.outputs.run_mutation == ''true'' && contains(fromJson(''["success","skipped"]''), needs.script-tests.result) && contains(fromJson(''["success","skipped"]''), needs.script-tests-alpine.result) }}' -Because 'without !cancelled(), a selection without tests would skip the mutation too'
        (& $runs $jobs['script-mutation-complete'])|Should -Match ([regex]::Escape('if($env:SHARD_RESULT -cne ''success''){throw ''ScriptMutationShardJobsRequired''}')) -Because 'batches skipped after a failed test are not a success'
    }

    It 'runs one campaign per target in a fresh process, goes on after a failed target and fails once at the end' {
        $campaign=@($jobs['script-mutation']['steps']|Where-Object {$_['id'] -ceq 'script_mutation'})[0]
        [string]$campaign['env']['MUTATION_TARGETS']|Should -BeExactly '${{ toJson(matrix.batch.targets) }}'
        [string]$campaign['env']['MUTATION_WORKERS']|Should -BeExactly '${{ inputs.mutation_parallel && 4 || 1 }}'
        $lines=@(([string]$campaign['run']).Split("`n",[StringSplitOptions]::RemoveEmptyEntries)|ForEach-Object {$_.Trim()})
        $lines|Should -Be @(
            '$failed=[Collections.Generic.List[string]]::new()'
            '$targets=[string[]](ConvertFrom-Json $env:MUTATION_TARGETS)'
            'foreach($target in $targets){'
            '$options=@(''-Headless'',''-Offline'',''-PruneCache'',''-Target'',$target,''-ThrottleLimit'',$env:MUTATION_WORKERS,''-TimeoutSeconds'',''8400'',''-RunDirectory'',"./artifacts/script-mutation/$target",''-CacheDirectory'',"./.cache/script-mutation/$target")'
            'if($env:SCRIPT_MUTATION_NO_INPUT_CACHE -ceq ''true''){$options+=''-NoInputCache''}'
            'pwsh -NoProfile -File ./scripts/Invoke-ScriptsMutation.ps1 @options'
            '$outcome=if($LASTEXITCODE -eq 0){''success''}else{''failure''}'
            'if($outcome -cne ''success''){$failed.Add($target)}'
            '# The outcome of each finished target is a step output named after it, written even when the step fails.'
            '[IO.File]::AppendAllText($env:GITHUB_OUTPUT,$target+''=''+$outcome+"`n",[Text.UTF8Encoding]::new($false))'
            '}'
            '# The log above ends with the summary of the last target alone: these lines give the result of the whole batch.'
            'foreach($target in $targets){Write-Host (''Batch {0}: {1} {2}'' -f $env:BATCH_NAME,$target,$(if($failed.Contains($target)){''FAILED''}else{''passed''}))}'
            'Write-Host (''Summary: ''+([ordered]@{Task="Mutation scripts ($env:BATCH_NAME)";State=$(if($failed.Count){''Failed''}else{''Success''});PassedTargets=$targets.Count-$failed.Count;FailedTargets=$failed.ToArray()}|ConvertTo-Json -Compress))'
            'if($failed.Count){throw (''ScriptMutationTargetsFailed: ''+($failed -join '', ''))}'
        ) -Because 'a target prunes only its own cache directory, and its report directory is the one Assert-ScriptMutationShards reads'
    }

    It 'ends the log of a batch with the result of each target, then of the whole batch, when <Case>' -ForEach @(
        @{Case='a target fails before the last one';Fails=@('B');Marks=@('A passed','B FAILED','C passed');Summary='{"Task":"Mutation scripts (batch-05)","State":"Failed","PassedTargets":2,"FailedTargets":["B"]}';Throws='ScriptMutationTargetsFailed: B'}
        @{Case='every target passes';Fails=@();Marks=@('A passed','B passed','C passed');Summary='{"Task":"Mutation scripts (batch-05)","State":"Success","PassedTargets":3,"FailedTargets":[]}';Throws=$null}
    ) {
        $campaign=@($jobs['script-mutation']['steps']|Where-Object {$_['id'] -ceq 'script_mutation'})[0]
        [string]$campaign['env']['BATCH_NAME']|Should -BeExactly '${{ matrix.batch.name }}'
        # The step runs in a child process whose pwsh command is a double: it prints as a campaign does and fails for B.
        $output=[IO.Path]::Combine($TestDrive,[guid]::NewGuid().ToString('N'))
        $script=[IO.Path]::Combine($TestDrive,[guid]::NewGuid().ToString('N')+'.ps1')
        $double='function pwsh { $target=$args[[Array]::IndexOf($args,"-Target")+1]; Write-Host "Summary: $target alone"; $global:LASTEXITCODE=[int]($target -cin $env:FAILS.Split(",")) }'
        [IO.File]::WriteAllText($script,$double+"`n"+[string]$campaign['run'],[Text.UTF8Encoding]::new($false))
        $saved=@{};$values=@{BATCH_NAME='batch-05';MUTATION_TARGETS='["A","B","C"]';MUTATION_WORKERS='4';SCRIPT_MUTATION_NO_INPUT_CACHE='false';GITHUB_OUTPUT=$output;FAILS=($Fails -join ',');NO_COLOR='1'}
        try{
            foreach($name in $values.Keys){$saved[$name]=[Environment]::GetEnvironmentVariable($name);[Environment]::SetEnvironmentVariable($name,$values[$name])}
            $lines=@(& ([Environment]::ProcessPath) -NoProfile -File $script 2>&1|ForEach-Object {[string]$_});$code=$LASTEXITCODE
        }finally{foreach($name in $saved.Keys){[Environment]::SetEnvironmentVariable($name,$saved[$name])}}
        $last=[Array]::IndexOf([string[]]$lines,'Summary: C alone')
        $last|Should -BeGreaterOrEqual 0
        $lines[($last+1)..($last+4)]|Should -BeExactly (@($Marks|ForEach-Object {"Batch batch-05: $_"})+@("Summary: $Summary"))
        $code|Should -Be ([int][bool]$Throws)
        if($Throws){($lines -join "`n")|Should -Match ([regex]::Escape($Throws))}
    }

    It 'renders each target of the batch with its own outcome, or the outcome of the step when it was interrupted' {
        $render=@($jobs['script-mutation']['steps']|Where-Object {([string]$_['run']).Contains('./scripts/Export-CampaignReport.ps1')})
        $render.Count|Should -Be 1
        [string]$render[0]['env']['MUTATION_TARGETS']|Should -BeExactly '${{ toJson(matrix.batch.targets) }}'
        [string]$render[0]['env']['TARGET_OUTCOMES']|Should -BeExactly '${{ toJson(steps.script_mutation.outputs) }}'
        $lines=@(([string]$render[0]['run']).Split("`n",[StringSplitOptions]::RemoveEmptyEntries)|ForEach-Object {$_.Trim()}|Where-Object {!$_.StartsWith('#')})
        $lines|Should -Be @(
            '$outcomes=ConvertFrom-Json $env:TARGET_OUTCOMES -AsHashtable'
            'foreach($target in [string[]](ConvertFrom-Json $env:MUTATION_TARGETS)){'
            'if(![IO.Directory]::Exists([IO.Path]::Combine($PWD.Path,''artifacts'',''script-mutation'',$target))){continue}'
            '$outcome=if($outcomes.ContainsKey($target)){[string]$outcomes[$target]}else{$env:CAMPAIGN_OUTCOME}'
            './scripts/Export-CampaignReport.ps1 -Kind ScriptMutation -Title "Script mutation $target" -Outcome $outcome -Directory ./artifacts/script-mutation/$target -SummaryPath $env:GITHUB_STEP_SUMMARY'
            '}'
        )
    }

    It 'deals the real catalogue into twelve batches of balanced duration, every target in exactly one' {
        $batches=@(Get-QuietScriptMutationBatches -Catalogue $targets -Selected $targets.Name -Count 12)
        ($batches.Name -join ',')|Should -BeExactly (@(1..12|ForEach-Object {'batch-{0:00}' -f $_}) -join ',')
        (@($batches|ForEach-Object {$_.Targets}|Sort-Object -CaseSensitive) -join ',')|Should -BeExactly (@($targets.Name|Sort-Object -CaseSensitive) -join ',')
        $minutes=@{};foreach($target in $targets){$minutes[$target.Name]=$target.Minutes}
        $loads=@($batches|ForEach-Object {($_.Targets|ForEach-Object {$minutes[$_]}|Measure-Object -Sum).Sum})
        $longest=($targets.Minutes|Measure-Object -Maximum).Maximum
        ($loads|Measure-Object -Maximum).Maximum|Should -BeLessOrEqual ([Math]::Max($longest,($loads|Measure-Object -Average).Average+1)) -Because 'no batch may wait for another one longer than a single target lasts'
    }

    It 'restores the newest cache of its own batch and saves it even after a failed campaign' {
        $job=$jobs['script-mutation']
        $campaign=@($job['steps']|Where-Object {$_['id'] -ceq 'script_mutation'})[0]
        $restore=@(& $uses $job 'actions/cache/restore@')
        $save=@(& $uses $job 'actions/cache/save@')
        $restore.Count|Should -Be 1
        $save.Count|Should -Be 1
        $restore[0]['if']|Should -BeExactly '${{ !inputs.script_mutation_no_input_cache }}'
        $campaign['env']['SCRIPT_MUTATION_NO_INPUT_CACHE']|Should -BeExactly '${{ inputs.script_mutation_no_input_cache }}'
        $save[0]['if']|Should -Not -Match 'script_mutation_no_input_cache'
        @(& $uses $job 'actions/cache@').Count|Should -Be 0 -Because 'the implicit post-job save of actions/cache skips failed jobs'
        $key='serard-lab-quietcli-script-mutation-${{ runner.os }}-${{ matrix.batch.name }}-${{ github.run_id }}-${{ github.run_attempt }}'
        foreach($step in $restore[0],$save[0]){
            [string]$step['with']['path']|Should -BeExactly '.cache/script-mutation' -Because 'it holds one cache directory per target of the batch'
            [string]$step['with']['key']|Should -BeExactly $key
        }
        ([string]$restore[0]['with']['restore-keys']).Trim()|Should -BeExactly 'serard-lab-quietcli-script-mutation-${{ runner.os }}-${{ matrix.batch.name }}-' -Because 'a batch never reads the outcomes of another batch'
        [string]$save[0]['if']|Should -Match '^always\(\)'
        (& $indexOf $job $restore[0])|Should -BeLessThan (& $indexOf $job $campaign)
        (& $indexOf $job $save[0])|Should -BeGreaterThan (& $indexOf $job $campaign)
        [string]$restore[0]['uses']|Should -BeExactly ([string]$save[0]['uses']).Replace('/save@','/restore@') -Because 'both halves pin the same release'
    }
    It 'requires every target of this revision and attempt before accepting the campaign' {
        $complete=$jobs['script-mutation-complete']
        @($complete['needs'])|Should -Be @('script-selection','script-mutation')
        [string]$complete['if']|Should -BeExactly '${{ always() && !cancelled() && needs.script-selection.outputs.run_mutation != ''false'' }}' -Because 'a failed selection must still fail here'
        [string]@($complete['steps']|Where-Object {$_['env'] -and $_['env'].ContainsKey('MUTATION_TARGETS')})[0]['env']['MUTATION_TARGETS']|Should -BeExactly '${{ needs.script-selection.outputs.targets }}'
        $download=@($complete['steps']|Where-Object {([string]$_['uses']).StartsWith('actions/download-artifact@',[StringComparison]::Ordinal)})[0]
        [string]$download['with']['pattern']|Should -BeExactly 'serard-lab-quietcli-script-mutation-${{ github.sha }}-*-attempt${{ github.run_attempt }}'
        $upload=@($jobs['script-mutation']['steps']|Where-Object {([string]$_['uses']).StartsWith('actions/upload-artifact@',[StringComparison]::Ordinal)})[0]
        [string]$upload['with']['name']|Should -BeExactly 'serard-lab-quietcli-script-mutation-${{ github.sha }}-${{ matrix.batch.name }}-attempt${{ github.run_attempt }}'
        $commands=& $runs $complete
        $commands|Should -Match "if\(\`$env:SHARD_RESULT -cne 'success'\)\{throw 'ScriptMutationShardJobsRequired'\}"
        $commands|Should -Match ([regex]::Escape('./scripts/Assert-ScriptMutationShards.ps1 -ReportRoot ./artifacts/script-mutation-shards -Target ([string[]](ConvertFrom-Json $env:MUTATION_TARGETS))'))
    }
}

Describe 'tooling-ci.yml results' {
    It 'reports the script jobs through the existing functional, mutation and completion results' {
        $needs=@($jobs['results']['needs'])
        foreach($name in 'script-tests','script-tests-alpine','script-mutation','script-mutation-complete'){$needs|Should -Contain $name}
        [string]$jobs['results']['if']|Should -BeExactly '${{ always() }}'
        (& $runs $jobs['results'])|Should -Match ([regex]::Escape('./scripts/Write-ToolingResults.ps1 -NeedsJson $env:TOOLING_NEEDS'))
    }
}

Describe 'Campaign report artifacts' {
    It 'renders the <Kind> report after the campaign and before upload, even on failure' -ForEach @(
        @{JobName='script-mutation'; StepId='script_mutation'; Kind='ScriptMutation'; ArtifactPath='artifacts/script-mutation/*/report.html'}
        @{JobName='run-profiles-mutation'; StepId='run_profiles_mutation'; Kind='RunProfilesMutation'; ArtifactPath='artifacts/run-profiles'}
        @{JobName='component'; StepId='campaign'; Kind='Component'; ArtifactPath='artifacts/component'}
    ) {
        $job=if($Kind -ceq 'Component'){
            $path=[IO.Path]::Combine($root,'.github','workflows','workspace-component-ci.yml')
            $component=[YamlDotNet.Serialization.DeserializerBuilder]::new().Build().Deserialize([IO.File]::ReadAllText($path,[Text.Encoding]::UTF8))
            $component['jobs'][$JobName]
        }else{$jobs[$JobName]}
        $campaign=@($job['steps']|Where-Object {$_['id'] -ceq $StepId})[0]
        $render=@($job['steps']|Where-Object {([string]$_['run']).Contains('./scripts/Export-CampaignReport.ps1')})[0]
        $upload=@(& $uses $job 'actions/upload-artifact@')[0]
        (& $indexOf $job $campaign)|Should -BeLessThan (& $indexOf $job $render)
        (& $indexOf $job $render)|Should -BeLessThan (& $indexOf $job $upload)
        [string]$render['if']|Should -Match '^always\(\)'
        [string]$upload['if']|Should -Match '^always\(\)'
        [string]$render['env']['CAMPAIGN_OUTCOME']|Should -BeExactly ('${{ steps.'+$StepId+'.outcome }}')
        [string]$render['run']|Should -Match ([regex]::Escape('-Kind '+$Kind))
        [string]$render['run']|Should -Match ([regex]::Escape('-SummaryPath $env:GITHUB_STEP_SUMMARY'))
        ([string]$upload['with']['path']).Split("`n")|Should -Contain $ArtifactPath
    }
}

Describe 'tooling-ci.yml worker budget' {
    It 'gives the Tooling suite one worker per core of its runner, and leaves run profiles at their own limit' {
        $job=$jobs['tooling']
        # A standard Windows runner of a public repository has four cores; the commit workspace case spends them on its mutant workers.
        [string]$job['runs-on']|Should -BeExactly 'windows-2025'
        $run={param($Id)[string]@($job['steps']|Where-Object {[string]$_['id'] -ceq $Id})[0]['run']}
        (& $run 'tooling_tests')|Should -BeExactly './scripts/Invoke-GitHubCi.ps1 -Suite Tooling -SkipBuild -SkipTty -MaxConcurrency 4 -RunDirectory ./artifacts/tooling/tests'
        (& $run 'run_profiles')|Should -BeExactly './scripts/Invoke-GitHubCi.ps1 -Suite RunProfiles -SkipBuild -MaxConcurrency 2 -RunDirectory ./artifacts/run-profiles/tests'
    }
}
