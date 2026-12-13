#requires -Version 7.6
# Assert-QualificationGate emits qualified_sha only when every required job of the selected scope succeeded, and
# Write-ToolingResults closes the tooling results it hands to that gate. The gate runs in one child pwsh per matrix.
BeforeAll {
    Import-Module ([IO.Path]::Combine($PSScriptRoot,'..','..','support','TestWorkspace.psm1')) -DisableNameChecking -ErrorAction Stop
    $script:gate=[IO.Path]::Combine((Get-QuietTestScriptsRoot),'Assert-QualificationGate.ps1')
    $script:writer=[IO.Path]::Combine((Get-QuietTestScriptsRoot),'Write-ToolingResults.ps1')
    $script:revision='1234567890abcdef1234567890abcdef12345678'
    # Runs each parameter set in-process and reports acceptance, the error and the files the gate left behind.
    $script:harness=New-QuietTestFile ([IO.Path]::Combine($TestDrive,'Invoke-Gate.ps1')) @'
param([string]$Gate,[string]$CasesPath)
$outcomes=foreach($case in @(Get-Content -LiteralPath $CasesPath -Raw|ConvertFrom-Json -AsHashtable)){
    $parameters=@{};foreach($key in $case.Keys){$parameters[$key]=$case[$key]}
    $accepted=$false;$message=$null
    try{$null=& $Gate @parameters;$accepted=$true}catch{$message=$_.Exception.Message}
    [ordered]@{Accepted=$accepted;Error=$message
        Receipt=$(if([IO.File]::Exists($case.ReceiptPath)){[IO.File]::ReadAllText($case.ReceiptPath)})
        Output=$(if([IO.File]::Exists($case.OutputPath)){[IO.File]::ReadAllText($case.OutputPath)})}
}
ConvertTo-Json -InputObject @($outcomes) -Compress -Depth 4
'@
    function Invoke-Gate([object[]]$Cases){
        $path=[IO.Path]::Combine($TestDrive,[guid]::NewGuid().ToString('N')+'.json')
        [IO.File]::WriteAllText($path,(ConvertTo-Json -InputObject $Cases -Depth 5),[Text.UTF8Encoding]::new($false))
        $run=Invoke-QuietTestScript -ScriptPath $script:harness -ArgumentList @($script:gate,$path) -TimeoutSeconds 600
        $run.ExitCode|Should -Be 0 -Because $run.Error
        @(ConvertFrom-Json @($run.Output.Trim() -split '\r?\n')[-1])
    }
    function New-GateFiles{
        $id=[guid]::NewGuid().ToString('N')
        @{ReceiptPath=[IO.Path]::Combine($TestDrive,$id+'.json');OutputPath=[IO.Path]::Combine($TestDrive,$id+'.output')}
    }
}

Describe 'Assert-QualificationGate' {
    It 'accepts a revision only when every required job of <Suite> succeeded (SkipTty=<SkipTty>)' -ForEach @(
        @{Suite='All';SkipTty=$false},@{Suite='Core';SkipTty=$false},@{Suite='Git';SkipTty=$false}
        @{Suite='All';SkipTty=$true},@{Suite='Core';SkipTty=$true},@{Suite='Git';SkipTty=$true}
    ) {
        $expectedMutation=if($SkipTty -or $Suite -eq 'Git'){'skipped'}else{'success'}
        $expectedPerformance=if($Suite -eq 'Git'){'skipped'}else{'success'}
        $cases=[Collections.Generic.List[object]]::new();$expected=[Collections.Generic.List[object]]::new()
        foreach($job in 'WindowsResult','LinuxResult','MutationResult','PerformanceResult'){
            foreach($result in 'success','failure','cancelled','skipped',''){
                $case=@{Suite=$Suite;SkipTty=$SkipTty;Revision=$script:revision;WindowsResult='success';LinuxResult='success';MutationResult=$expectedMutation;PerformanceResult=$expectedPerformance}+(New-GateFiles)
                $case[$job]=$result
                $cases.Add($case)
                $ready=if($job -eq 'MutationResult'){$result -ceq $expectedMutation}elseif($job -eq 'PerformanceResult'){$result -ceq $expectedPerformance}else{$result -ceq 'success'}
                $expected.Add(@{Job=$job;Result=$result;Ready=$ready})
            }
        }
        $outcomes=Invoke-Gate $cases.ToArray()
        $outcomes|Should -HaveCount 20
        for($index=0;$index -lt $outcomes.Count;$index++){
            $outcome=$outcomes[$index];$case=$expected[$index]
            $because="$($case.Job)='$($case.Result)'"
            $outcome.Accepted|Should -Be $case.Ready -Because $because
            if($case.Ready){
                $outcome.Output.Trim()|Should -BeExactly ('qualified_sha='+$script:revision) -Because $because
            }else{
                $outcome.Output|Should -BeNullOrEmpty -Because "a rejected revision has no qualified_sha output ($because)"
            }
            if($null -ne $outcome.Receipt){
                $decision=$outcome.Receipt|ConvertFrom-Json
                $decision.MutationRequired|Should -Be (!$SkipTty -and $Suite -ne 'Git') -Because $because
                $decision.PerformanceRequired|Should -Be ($Suite -ne 'Git') -Because $because
                if($SkipTty){$decision.TtyQualification|Should -BeExactly 'Excluded' -Because $because}
                if(!$case.Ready){$outcome.Error|Should -BeLike 'QualificationRejected:*' -Because $because}
            }else{
                # A mandatory empty result is refused by parameter binding before any receipt exists.
                $case.Result|Should -BeExactly '' -Because $because
                $case.Ready|Should -BeFalse -Because $because
            }
        }
    }

    It 'requires every tooling result when tooling is required and keeps each one in the receipt' {
        $receiptFields=@{ToolingWorkflowResult='ToolingWorkflow';ToolingResult='Tooling';ToolingMutationResult='ToolingMutation';ToolingCompletionResult='ToolingCompletion'}
        $cases=[Collections.Generic.List[object]]::new();$expected=[Collections.Generic.List[object]]::new()
        foreach($field in $receiptFields.Keys|Sort-Object){
            foreach($value in 'success','failure','cancelled','skipped','','unknown'){
                $case=@{Suite='Git';Revision=('a'*40);WindowsResult='success';LinuxResult='success';MutationResult='skipped';PerformanceResult='skipped';RequireTooling=$true
                    ToolingWorkflowResult='success';ToolingResult='success';ToolingMutationResult='success';ToolingCompletionResult='success'}+(New-GateFiles)
                $case[$field]=$value
                $cases.Add($case);$expected.Add(@{Field=$field;Value=$value})
            }
        }
        $outcomes=Invoke-Gate $cases.ToArray()
        $outcomes|Should -HaveCount 24
        for($index=0;$index -lt $outcomes.Count;$index++){
            $outcome=$outcomes[$index];$case=$expected[$index]
            $because="$($case.Field)='$($case.Value)'"
            $outcome.Accepted|Should -Be ($case.Value -ceq 'success') -Because $because
            if(!$outcome.Accepted){$outcome.Error|Should -BeLike 'QualificationRejected:*' -Because $because}
            [bool]$outcome.Output|Should -Be $outcome.Accepted -Because $because
            ($outcome.Receipt|ConvertFrom-Json).($receiptFields[$case.Field])|Should -BeExactly $case.Value -Because $because
        }
    }
}

Describe 'Write-ToolingResults' {
    It 'writes nothing under WhatIf' {
        $output=[IO.Path]::Combine($TestDrive,'preview.output')
        $run=Invoke-QuietTestScript -ScriptPath $script:writer -ArgumentList @('-NeedsJson','{}','-OutputPath',$output,'-WhatIf') -TimeoutSeconds 120
        $run.ExitCode|Should -Be 0 -Because $run.Error
        Test-Path -LiteralPath $output|Should -BeFalse
    }

    It 'closes missing evidence as three failed results in the step output' {
        $output=[IO.Path]::Combine($TestDrive,'results.output')
        $run=Invoke-QuietTestScript -ScriptPath $script:writer -ArgumentList @('-NeedsJson','{}','-OutputPath',$output) -TimeoutSeconds 120
        $run.ExitCode|Should -Be 0 -Because $run.Error
        [IO.File]::ReadAllText($output,[Text.Encoding]::UTF8)|Should -BeExactly "functional_result=failure`nmutation_result=failure`ncompletion_result=failure`n"
    }
}
