#requires -Version 7.6
BeforeAll {
    Import-Module ([IO.Path]::Combine($PSScriptRoot,'..','..','support','TestWorkspace.psm1')) -DisableNameChecking -ErrorAction Stop
    $null=Import-QuietTestLibrary -Name 'TestCaseScheduling'
    $script:reason='Explained reason for this choice.'
    $script:manifest={param([string]$PrivateData)
        New-QuietTestFile ([IO.Path]::Combine($TestDrive,'m-'+[guid]::NewGuid().ToString('N'),'Box.Tests.psd1')) "@{ RootModule = 'Box.Tests.psm1'; $PrivateData }"
    }
    $script:policy={param([string]$Cases='@{}',[string]$Extra='')
        "PrivateData = @{ QuietCli = @{ TestExecution = @{ SchemaVersion = 1; DefaultMode = 'Ordered'; DefaultReason = '$($script:reason)'; MaxParallelCases = 4; Cases = $Cases$Extra } } }"
    }
    # Owned worker fixture following the shared worker protocol; behaviour is chosen by case name.
    $script:worker=New-QuietTestFile ([IO.Path]::Combine($TestDrive,'Invoke-FixtureWorker.ps1')) @'
param($WorkspaceRoot,$RunDirectory,$Suite,$Case,[switch]$CaseWorker,$MaxConcurrency,[switch]$SkipTty,$ExpectedRuntimeIdentifier)
$name=[Management.Automation.WildcardPattern]::Unescape($Case)
[IO.File]::WriteAllText([IO.Path]::Combine($RunDirectory,'arguments.json'),(@{Suite=$Suite;CaseWorker=[bool]$CaseWorker;MaxConcurrency=$MaxConcurrency;SkipTty=[bool]$SkipTty;Expected=$ExpectedRuntimeIdentifier;WorkingDirectory=(Get-Location).ProviderPath}|ConvertTo-Json))
if($name -like 'slow*'){Start-Sleep -Seconds 60}
if($name -like 'silent*'){exit 0}
$passed=$name -like 'pass*'
$claimed=if($name -like 'liar*'){$true}else{$passed}
$summary=@{
    State=@{State=$(if($claimed){'Success'}else{'Failed'});Passed=[int]$claimed;Failed=[int](!$claimed);ProcessId=$PID;Platform='fixture-rid'}
    Suites=@(@{Partial=$true;Incomplete=$false;Passed=[int]$claimed;Failed=[int](!$claimed);Cases=@(@{Name=$name;State=$(if($claimed){'Passed'}else{'Failed'});Error=$(if($claimed){$null}else{'expected failure'})})})
}
[IO.File]::WriteAllText([IO.Path]::Combine($RunDirectory,'summary.json'),($summary|ConvertTo-Json -Depth 6))
exit $(if($passed){0}else{1})
'@
    $script:case={param([string]$Name,[int]$Index,[int]$Timeout=120) [pscustomobject]@{Name=$Name;Index=$Index;Mode='IsolatedProcess';TimeoutSeconds=$Timeout}}
}

Describe 'Get-QuietTestExecutionPolicy' {
    It 'defaults to ordered execution without a declaration' {
        foreach($privateData in '','PrivateData = @{}',"PrivateData = @{ QuietCli = @{ Tests = 'x' } }"){
            $policy=Get-QuietTestExecutionPolicy -ManifestPath (& $script:manifest $privateData) -CaseNames @('a')
            $policy.DefaultMode|Should -BeExactly 'Ordered'
            $policy.MaxParallelCases|Should -Be 1
            $policy.Cases.Count|Should -Be 0
        }
    }

    It 'returns a valid declared policy' {
        $cases="@{ a = @{ Mode = 'IsolatedProcess'; Reason = '$($script:reason)'; TimeoutSeconds = 30 }; b = @{ Mode = 'Exclusive'; Reason = '$($script:reason)' } }"
        $policy=Get-QuietTestExecutionPolicy -ManifestPath (& $script:manifest (& $script:policy $cases)) -CaseNames @('a','b','c')
        $policy.MaxParallelCases|Should -Be 4
        $policy.Cases.a.TimeoutSeconds|Should -Be 30
    }

    It 'rejects <Label>' -ForEach @(
        @{Label='non-hashtable private data';PrivateData="PrivateData = 'x'";Error='TestExecutionPolicyPrivateDataInvalid'}
        @{Label='non-hashtable QuietCli data';PrivateData="PrivateData = @{ QuietCli = 'x' }";Error='TestExecutionPolicyPrivateDataInvalid'}
        @{Label='a scalar policy';PrivateData="PrivateData = @{ QuietCli = @{ TestExecution = 'Parallel' } }";Error='TestExecutionPolicyInvalid'}
        @{Label='a policy with a missing field';PrivateData="PrivateData = @{ QuietCli = @{ TestExecution = @{ SchemaVersion = 1 } } }";Error='TestExecutionPolicyInvalid'}
        @{Label='a policy with an unknown field';PrivateData="PrivateData = @{ QuietCli = @{ TestExecution = @{ SchemaVersion = 1; DefaultMode = 'Ordered'; DefaultReason = 'Long enough text'; MaxParallelCases = 2; Other = @{} } } }";Error='TestExecutionPolicyFieldInvalid'}
        @{Label='a parallel default';PrivateData="PrivateData = @{ QuietCli = @{ TestExecution = @{ SchemaVersion = 1; DefaultMode = 'IsolatedProcess'; DefaultReason = 'Long enough text'; MaxParallelCases = 2; Cases = @{} } } }";Error='TestExecutionPolicyInvalid'}
        @{Label='a short default reason';PrivateData="PrivateData = @{ QuietCli = @{ TestExecution = @{ SchemaVersion = 1; DefaultMode = 'Ordered'; DefaultReason = '  short    '; MaxParallelCases = 2; Cases = @{} } } }";Error='TestExecutionPolicyInvalid'}
        @{Label='too many parallel cases';PrivateData="PrivateData = @{ QuietCli = @{ TestExecution = @{ SchemaVersion = 1; DefaultMode = 'Ordered'; DefaultReason = 'Long enough text'; MaxParallelCases = 33; Cases = @{} } } }";Error='TestExecutionPolicyInvalid'}
        @{Label='no parallel case';PrivateData="PrivateData = @{ QuietCli = @{ TestExecution = @{ SchemaVersion = 1; DefaultMode = 'Ordered'; DefaultReason = 'Long enough text'; MaxParallelCases = 0; Cases = @{} } } }";Error='TestExecutionPolicyInvalid'}
        @{Label='another schema';PrivateData="PrivateData = @{ QuietCli = @{ TestExecution = @{ SchemaVersion = 2; DefaultMode = 'Ordered'; DefaultReason = 'Long enough text'; MaxParallelCases = 2; Cases = @{} } } }";Error='TestExecutionPolicyInvalid'}
        @{Label='an orphan override';PrivateData="PrivateData = @{ QuietCli = @{ TestExecution = @{ SchemaVersion = 1; DefaultMode = 'Ordered'; DefaultReason = 'Long enough text'; MaxParallelCases = 2; Cases = @{ z = @{ Mode = 'Exclusive'; Reason = 'Long enough text' } } } } }";Error='TestExecutionPolicyOrphan: z'}
        @{Label='an unknown case mode';PrivateData="PrivateData = @{ QuietCli = @{ TestExecution = @{ SchemaVersion = 1; DefaultMode = 'Ordered'; DefaultReason = 'Long enough text'; MaxParallelCases = 2; Cases = @{ a = @{ Mode = 'Parallel'; Reason = 'Long enough text' } } } } }";Error='TestExecutionPolicyCaseInvalid: a'}
        @{Label='a short case reason';PrivateData="PrivateData = @{ QuietCli = @{ TestExecution = @{ SchemaVersion = 1; DefaultMode = 'Ordered'; DefaultReason = 'Long enough text'; MaxParallelCases = 2; Cases = @{ a = @{ Mode = 'Exclusive'; Reason = 'why' } } } } }";Error='TestExecutionPolicyCaseInvalid: a'}
        @{Label='an unknown case field';PrivateData="PrivateData = @{ QuietCli = @{ TestExecution = @{ SchemaVersion = 1; DefaultMode = 'Ordered'; DefaultReason = 'Long enough text'; MaxParallelCases = 2; Cases = @{ a = @{ Mode = 'Exclusive'; Reason = 'Long enough text'; Retries = 2 } } } } }";Error='TestExecutionPolicyCaseFieldInvalid: a'}
        @{Label='an excessive timeout';PrivateData="PrivateData = @{ QuietCli = @{ TestExecution = @{ SchemaVersion = 1; DefaultMode = 'Ordered'; DefaultReason = 'Long enough text'; MaxParallelCases = 2; Cases = @{ a = @{ Mode = 'Exclusive'; Reason = 'Long enough text'; TimeoutSeconds = 7201 } } } } }";Error='TestExecutionPolicyTimeoutInvalid: a'}
        @{Label='a textual timeout';PrivateData="PrivateData = @{ QuietCli = @{ TestExecution = @{ SchemaVersion = 1; DefaultMode = 'Ordered'; DefaultReason = 'Long enough text'; MaxParallelCases = 2; Cases = @{ a = @{ Mode = 'Exclusive'; Reason = 'Long enough text'; TimeoutSeconds = '30' } } } } }";Error='TestExecutionPolicyTimeoutInvalid: a'}
    ) {
        {Get-QuietTestExecutionPolicy -ManifestPath (& $script:manifest $PrivateData) -CaseNames @('a')}|Should -Throw -ExpectedMessage $Error
    }
}

Describe 'Get-QuietTestExecutionPlan' {
    BeforeEach {
        $policy=@{SchemaVersion=1;DefaultMode='Ordered';DefaultReason='Default reason text';MaxParallelCases=3;Cases=@{
            i1=@{Mode='IsolatedProcess';Reason='Independent case one';TimeoutSeconds=40}
            i2=@{Mode='IsolatedProcess';Reason='Independent case two'}
            i3=@{Mode='IsolatedProcess';Reason='Independent case three'}
            x=@{Mode='Exclusive';Reason='Needs the machine alone'}
        }}
    }

    It 'groups only adjacent isolated cases and keeps every barrier' {
        $plan=Get-QuietTestExecutionPlan -CaseNames @('o1','i1','i2','x','i3','o2') -Policy $policy -MaxConcurrency 8
        $plan.MaxConcurrency|Should -Be 3
        $plan.Cases|Should -Be 6
        @($plan.Stages|ForEach-Object Mode)|Should -Be @('Ordered','IsolatedProcess','Exclusive','IsolatedProcess','Ordered')
        @($plan.Stages[1].Cases|ForEach-Object Name)|Should -Be @('i1','i2')
        $plan.Stages[1].Cases[0].TimeoutSeconds|Should -Be 40
        $plan.Stages[1].Cases[1].TimeoutSeconds|Should -Be 300
        $plan.Stages[3].Cases[0].Index|Should -Be 4
        $plan.Stages[0].Cases[0].Reason|Should -BeExactly 'Default reason text'
    }

    It 'never groups consecutive ordered cases' {
        $plan=Get-QuietTestExecutionPlan -CaseNames @('a','b') -Policy $policy
        $plan.Stages|Should -HaveCount 2
        $plan.MaxConcurrency|Should -Be 1
    }

    It 'plans an empty selection' {
        $plan=Get-QuietTestExecutionPlan -CaseNames @() -Policy $policy
        $plan.Cases|Should -Be 0
        @($plan.Stages)|Should -HaveCount 0
    }
}

Describe 'Invoke-QuietTestCaseWorkers' {
    BeforeEach {
        $run=[IO.Path]::Combine($TestDrive,'run-'+[guid]::NewGuid().ToString('N'))
        [void][IO.Directory]::CreateDirectory($run)
        $script:events=[Collections.Generic.List[string]]::new()
        $onCase={param($Name,$State,$Result) $script:events.Add("$Name=$State")}
    }

    It 'runs bounded isolated workers and validates each terminal receipt' {
        $cases=@((& $script:case 'pass [one]' 0),(& $script:case 'fail two' 1),(& $script:case 'silent three' 2),(& $script:case 'liar four' 3))
        $result=Invoke-QuietTestCaseWorkers -WorkspaceRoot $TestDrive -RunDirectory $run -Cases $cases -MaxConcurrency 2 -WorkerPath $script:worker -SuiteName 'Box' -SkipTty -OnCase $onCase -Confirm:$false
        @($result.Cases|ForEach-Object Name)|Should -Be @('pass [one]','fail two','silent three','liar four')
        @($result.Cases|ForEach-Object State)|Should -Be @('Passed','Failed','Failed','Failed')
        $result.Cases[1].Error|Should -BeExactly 'expected failure'
        $result.Cases[2].Error|Should -BeExactly 'TestCaseWorkerInfrastructure: TestCaseWorkerSummaryMissingOrOversized'
        $result.Cases[3].Error|Should -BeExactly 'TestCaseWorkerInfrastructure: TestCaseWorkerOutcomeMismatch'
        $result.MaxActive|Should -BeLessOrEqual 2
        $result.MaxActive|Should -BeGreaterThan 0
        @($result.NotStarted)|Should -HaveCount 0
        @($script:events|Where-Object {$_ -like '*=Running'})|Should -HaveCount 4
        @($script:events|Where-Object {$_ -notlike '*=Running'})|Should -HaveCount 4
        $directory=$result.Cases[0].RunDirectory
        [IO.Path]::GetFileName($directory)|Should -Match '^0000-[0-9a-f]{12}$'
        $arguments=Get-Content -LiteralPath ([IO.Path]::Combine($directory,'arguments.json')) -Raw|ConvertFrom-Json
        $arguments.Suite|Should -BeExactly 'Box'
        $arguments.CaseWorker|Should -BeTrue
        $arguments.SkipTty|Should -BeTrue
        $arguments.MaxConcurrency|Should -Be 1
        $receipt=Get-Content -LiteralPath ([IO.Path]::Combine($directory,'case-result.json')) -Raw|ConvertFrom-Json
        $receipt.State|Should -BeExactly 'Passed'
        $receipt.ExecutionMode|Should -BeExactly 'IsolatedProcess'
        Test-Path -LiteralPath ([IO.Path]::Combine($directory,'case-result.json.tmp'))|Should -BeFalse
    }

    It 'stops admission after the first failure and reports cases not started' {
        $cases=@((& $script:case 'fail first' 0),(& $script:case 'pass second' 1),(& $script:case 'pass third' 2))
        $result=Invoke-QuietTestCaseWorkers -WorkspaceRoot $TestDrive -RunDirectory $run -Cases $cases -MaxConcurrency 1 -WorkerPath $script:worker -StopOnFirstFailure -Confirm:$false
        @($result.Cases|ForEach-Object Name)|Should -Be @('fail first')
        $result.NotStarted|Should -Be @('pass second','pass third')
    }

    It 'kills a worker that exceeds its timeout' {
        $result=Invoke-QuietTestCaseWorkers -WorkspaceRoot $TestDrive -RunDirectory $run -Cases @(& $script:case 'slow case' 0 1) -WorkerPath $script:worker -Confirm:$false
        $result.Cases[0].State|Should -BeExactly 'Failed'
        $result.Cases[0].Error|Should -BeExactly 'TestCaseWorkerTimeout'
        Get-Process -Id $result.Cases[0].WorkerProcessId -ErrorAction SilentlyContinue|Should -BeNullOrEmpty
    }

    It 'rejects a worker reporting another runtime identifier' {
        $result=Invoke-QuietTestCaseWorkers -WorkspaceRoot $TestDrive -RunDirectory $run -Cases @(& $script:case 'pass rid' 0) -WorkerPath $script:worker -ExpectedRuntimeIdentifier 'linux-arm64' -Confirm:$false
        $result.Cases[0].Error|Should -BeExactly 'TestCaseWorkerInfrastructure: TestCaseWorkerIdentityMismatch'
    }

    It 'rejects <Label> before starting any worker' -ForEach @(
        @{Label='an ordered case';Cases={@([pscustomobject]@{Name='a';Index=0;Mode='Ordered';TimeoutSeconds=10})}}
        @{Label='a duplicate case';Cases={@((& $script:case 'a' 0),(& $script:case 'A' 1))}}
        @{Label='a zero timeout';Cases={@(& $script:case 'a' 0 0)}}
        @{Label='an excessive timeout';Cases={@(& $script:case 'a' 0 7201)}}
        @{Label='a negative index';Cases={@(& $script:case 'a' -1)}}
    ) {
        {Invoke-QuietTestCaseWorkers -WorkspaceRoot $TestDrive -RunDirectory $run -Cases (& $Cases) -WorkerPath $script:worker -Confirm:$false}|Should -Throw -ExpectedMessage 'TestCaseWorkerSelectionInvalid'
        @(Get-ChildItem -LiteralPath $run)|Should -HaveCount 0
    }

    It 'refuses to reuse an existing case directory' {
        $first=Invoke-QuietTestCaseWorkers -WorkspaceRoot $TestDrive -RunDirectory $run -Cases @(& $script:case 'pass again' 0) -WorkerPath $script:worker -Confirm:$false
        $first.Cases[0].State|Should -BeExactly 'Passed'
        {Invoke-QuietTestCaseWorkers -WorkspaceRoot $TestDrive -RunDirectory $run -Cases @(& $script:case 'pass again' 0) -WorkerPath $script:worker -Confirm:$false}|Should -Throw -ExpectedMessage 'TestCaseWorkerDirectoryExists'
    }

    It 'stops before admission when cancelled' {
        $source=[Threading.CancellationTokenSource]::new();$source.Cancel()
        {Invoke-QuietTestCaseWorkers -WorkspaceRoot $TestDrive -RunDirectory $run -Cases @(& $script:case 'pass' 0) -WorkerPath $script:worker -CancellationToken $source.Token -Confirm:$false}|Should -Throw
        @(Get-ChildItem -LiteralPath $run)|Should -HaveCount 0
    }

    It 'starts nothing under WhatIf' {
        $result=Invoke-QuietTestCaseWorkers -WorkspaceRoot $TestDrive -RunDirectory $run -Cases @(& $script:case 'pass' 0) -WorkerPath $script:worker -WhatIf
        $result|Should -BeNullOrEmpty
        @(Get-ChildItem -LiteralPath $run)|Should -HaveCount 0
    }
}
