#requires -Version 7.6
BeforeAll {
    Import-Module ([IO.Path]::Combine($PSScriptRoot, '..', '..', 'support', 'TestWorkspace.psm1')) -DisableNameChecking -ErrorAction Stop
    $script:mutationModule = Import-QuietTestLibrary -Name 'Invoke-ScriptsMutation'
    $script:libraryPath = $mutationModule.Path
    $script:signLibrary = @'
function Get-Sign {
    param([int]$Value)
    if($Value -gt 0){return 'positive'}
    if($Value -lt 0){return 'negative'}
    'zero'
}
Export-ModuleMember -Function Get-Sign
'@
    $import = "BeforeAll { Import-Module ([IO.Path]::Combine(`$env:QUIETCLI_SCRIPTS_ROOT,'lib','Sign.psm1')) -Force -DisableNameChecking -ErrorAction Stop }`n"
    $script:strongTest = $import + "Describe 'Get-Sign' { It 'classifies <Value>' -ForEach @(@{Value=1;Expected='positive'},@{Value=0;Expected='zero'},@{Value=-1;Expected='negative'}) { Get-Sign `$Value | Should -BeExactly `$Expected } }`n"
    function New-MutationFixture([string]$Targets = "@{Name='Sign';Module='lib/Sign.psm1';Functions=@('Get-Sign');UnitTestFiles=@('unit/Sign.Tests.ps1');Break=100}") {
        $root = [IO.Path]::Combine($TestDrive, [guid]::NewGuid().ToString('N'))
        $null = New-QuietTestFile -Path ([IO.Path]::Combine($root, 'scripts', 'lib', 'Sign.psm1')) -Text $signLibrary
        $null = New-QuietTestFile -Path ([IO.Path]::Combine($root, 'tests', 'unit', 'Sign.Tests.ps1')) -Text $strongTest
        $null = New-QuietTestFile -Path ([IO.Path]::Combine($root, 'tests', 'mutation.targets.psd1')) -Text "@{Targets=@($Targets)}`n"
        [pscustomobject]@{
            Root = $root; Scripts = [IO.Path]::Combine($root, 'scripts'); Tests = [IO.Path]::Combine($root, 'tests')
            Targets = [IO.Path]::Combine($root, 'tests', 'mutation.targets.psd1'); Run = [IO.Path]::Combine($root, 'run'); Cache = [IO.Path]::Combine($root, 'cache')
        }
    }
}

Describe 'Copy-QuietScriptsMutationTree' {
    It 'copies files and nested directories and returns the copy root' {
        $source = [IO.Path]::Combine($TestDrive, [guid]::NewGuid().ToString('N'))
        $null = New-QuietTestFile -Path ([IO.Path]::Combine($source, 'Root.ps1')) -Text "root`n"
        $null = New-QuietTestFile -Path ([IO.Path]::Combine($source, 'lib', 'deep', 'Deep.psm1')) -Text "deep`n"
        $null = [IO.Directory]::CreateDirectory([IO.Path]::Combine($source, 'empty'))
        $destination = [IO.Path]::Combine($TestDrive, [guid]::NewGuid().ToString('N'), 'slot')
        Copy-QuietScriptsMutationTree -Source $source -Destination $destination | Should -BeExactly $destination
        [IO.File]::ReadAllText([IO.Path]::Combine($destination, 'Root.ps1')) | Should -BeExactly "root`n"
        [IO.File]::ReadAllText([IO.Path]::Combine($destination, 'lib', 'deep', 'Deep.psm1')) | Should -BeExactly "deep`n"
        [IO.Directory]::Exists([IO.Path]::Combine($destination, 'empty')) | Should -Be $true
    }

    It 'skips linked directories' {
        $source = [IO.Path]::Combine($TestDrive, [guid]::NewGuid().ToString('N'))
        $outside = [IO.Path]::Combine($TestDrive, [guid]::NewGuid().ToString('N'))
        $null = New-QuietTestFile -Path ([IO.Path]::Combine($source, 'lib', 'Own.psm1')) -Text "own`n"
        $null = New-QuietTestFile -Path ([IO.Path]::Combine($outside, 'Foreign.psm1')) -Text "foreign`n"
        $null = New-Item -ItemType $(if ($IsWindows) { 'Junction' } else { 'SymbolicLink' }) -Path ([IO.Path]::Combine($source, 'linked')) -Target $outside
        $destination = [IO.Path]::Combine($TestDrive, [guid]::NewGuid().ToString('N'))
        $null = Copy-QuietScriptsMutationTree -Source $source -Destination $destination
        Test-Path -LiteralPath ([IO.Path]::Combine($destination, 'linked')) | Should -Be $false
        [IO.File]::Exists([IO.Path]::Combine($destination, 'lib', 'Own.psm1')) | Should -Be $true
    }

    It 'refuses to overwrite a file already present in the destination' {
        $source = [IO.Path]::Combine($TestDrive, [guid]::NewGuid().ToString('N'))
        $null = New-QuietTestFile -Path ([IO.Path]::Combine($source, 'Root.ps1')) -Text "new`n"
        $destination = [IO.Path]::Combine($TestDrive, [guid]::NewGuid().ToString('N'))
        $null = New-QuietTestFile -Path ([IO.Path]::Combine($destination, 'Root.ps1')) -Text "old`n"
        { Copy-QuietScriptsMutationTree -Source $source -Destination $destination } | Should -Throw
        [IO.File]::ReadAllText([IO.Path]::Combine($destination, 'Root.ps1')) | Should -BeExactly "old`n"
    }
}

Describe 'Invoke-QuietScriptInvokeScriptsMutation' {
    BeforeEach {
        $script:fixture = New-MutationFixture
        $script:workerState = 'Success'
        $script:workerReport = [ordered]@{ Passed = $true; Incomplete = $false; Targets = @([ordered]@{ Name = 'Sign'; Score = 100; Break = 100; Passed = $true; Killed = 9; Timeout = 0; Survived = 0; CompileError = 0; Equivalent = 0; Cached = 0 }) }
        Mock Write-Host -ModuleName 'Invoke-ScriptsMutation' {}
        Mock Initialize-QuietTestTools -ModuleName 'Invoke-ScriptsMutation' { [pscustomobject]@{ PesterModulePath = 'C:/tools/Pester.psd1' } }
        Mock Invoke-QuietScriptsSupervisedWorker -ModuleName 'Invoke-ScriptsMutation' {
            if ($null -ne $script:workerReport) { [IO.File]::WriteAllText([IO.Path]::Combine($RunDirectory, 'report.json'), ($script:workerReport | ConvertTo-Json -Depth 6)) }
            [pscustomobject]@{ State = [pscustomobject]@{ State = $script:workerState } }
        }
        $script:common = @{ WorkspaceRoot = $fixture.Root; ScriptsRoot = $fixture.Scripts; TestsRoot = $fixture.Tests; TargetsPath = $fixture.Targets; Headless = $true; Seed = 4242; RunDirectory = $fixture.Run; CacheDirectory = $fixture.Cache }
    }

    It 'rejects conflicting cache options (<Case>)' -ForEach @(
        @{ Case = 'NoCache with PruneCache'; Options = @{ NoCache = $true; PruneCache = $true } }
        @{ Case = 'NoCache with NoInputCache'; Options = @{ NoCache = $true; NoInputCache = $true } }
    ) {
        { Invoke-QuietScriptInvokeScriptsMutation @common @Options } | Should -Throw -ExpectedMessage 'ScriptMutationCacheOptionsConflict'
        Should -Invoke Initialize-QuietTestTools -ModuleName 'Invoke-ScriptsMutation' -Times 0 -Exactly
    }

    It 'rejects a missing <Root>' -ForEach @(
        @{ Root = 'scripts-root'; Key = 'ScriptsRoot' }
        @{ Root = 'tests-root'; Key = 'TestsRoot' }
    ) {
        $common[$Key] = [IO.Path]::Combine($fixture.Root, 'missing')
        { Invoke-QuietScriptInvokeScriptsMutation @common } | Should -Throw -ExpectedMessage "ScriptMutationPathInvalid: $Root"
    }

    It 'rejects an unknown target before preparing tools' {
        { Invoke-QuietScriptInvokeScriptsMutation @common -Target 'Sign', 'Other' } | Should -Throw -ExpectedMessage 'ScriptMutationTargetUnknown: Other'
        Should -Invoke Initialize-QuietTestTools -ModuleName 'Invoke-ScriptsMutation' -Times 0 -Exactly
    }

    It 'rejects a stale equivalent declaration before preparing tools' {
        $fixture = New-MutationFixture "@{Name='Sign';Module='lib/Sign.psm1';Functions=@('Get-Sign');UnitTestFiles=@('unit/Sign.Tests.ps1');Break=100;Equivalent=@(@{Function='Get-Sign';Mutator='StringLiteral';Original=`"'absent'`";Replacement=`"''`";Reason='A declaration that matches no mutant of the function.'})}"
        $common.ScriptsRoot = $fixture.Scripts; $common.TestsRoot = $fixture.Tests; $common.TargetsPath = $fixture.Targets; $common.RunDirectory = $fixture.Run
        { Invoke-QuietScriptInvokeScriptsMutation @common } | Should -Throw -ExpectedMessage 'ScriptMutationEquivalentStale*'
        Should -Invoke Initialize-QuietTestTools -ModuleName 'Invoke-ScriptsMutation' -Times 0 -Exactly
    }

    It 'rejects an existing run directory' {
        $null = [IO.Directory]::CreateDirectory($fixture.Run)
        { Invoke-QuietScriptInvokeScriptsMutation @common } | Should -Throw -ExpectedMessage 'TestRunDirectoryExists'
        Should -Invoke Invoke-QuietScriptsSupervisedWorker -ModuleName 'Invoke-ScriptsMutation' -Times 0 -Exactly
    }

    It 'writes the campaign request and reports a passed campaign' {
        $result = Invoke-QuietScriptInvokeScriptsMutation @common -ThrottleLimit 3 -TimeoutSeconds 99 -RecycleAfter 7 -PruneCache -Offline
        $result.State | Should -BeExactly 'Success'
        $result.Passed | Should -Be $true
        $result.Incomplete | Should -Be $false
        $result.ExitCode | Should -Be 0
        $result.Seed | Should -Be 4242
        $result.Markdown | Should -BeExactly ([IO.Path]::Combine($fixture.Run, 'report.md'))
        $result.Targets[0].Name | Should -BeExactly 'Sign'
        $request = Get-Content -LiteralPath ([IO.Path]::Combine($fixture.Run, 'request.json')) -Raw | ConvertFrom-Json -AsHashtable
        $request.ThrottleLimit | Should -Be 3
        $request.RecycleAfter | Should -Be 7
        $request.PruneCache | Should -Be $true
        $request.NoInputCache | Should -Be $false
        $request.CacheDirectory | Should -BeExactly ([IO.Path]::GetFullPath($fixture.Cache))
        $request.PesterModulePath | Should -BeExactly 'C:/tools/Pester.psd1'
        $request.Targets[0].Functions | Should -Be @('Get-Sign')
        Should -Invoke Invoke-QuietScriptsSupervisedWorker -ModuleName 'Invoke-ScriptsMutation' -Times 1 -Exactly -ParameterFilter {
            $ModulePath -ceq $script:libraryPath -and $WorkerFunction -ceq 'Invoke-QuietScriptsMutationWorker' -and $Headless -and $TimeoutSeconds -eq 99
        }
        Should -Invoke Write-Host -ModuleName 'Invoke-ScriptsMutation' -Times 1 -Exactly -ParameterFilter { $Object -like 'Scripts mutation: targets=Sign mutants=* throttle=3 seed=4242 cache=on,prune run=*' }
        Should -Invoke Write-Host -ModuleName 'Invoke-ScriptsMutation' -Times 1 -Exactly -ParameterFilter { $Object -like 'Mutation score: Sign 100 % (break 100 %) killed=9 timeout=0 survived=0 compile=0 equivalent=0 cached=0' }
    }

    It 'turns the cache off with NoCache and keeps only the selected targets' {
        $fixture = New-MutationFixture "@{Name='Sign';Module='lib/Sign.psm1';Functions=@('Get-Sign');UnitTestFiles=@('unit/Sign.Tests.ps1');Break=100};@{Name='Twin';Module='lib/Sign.psm1';Functions=@('Get-Sign');UnitTestFiles=@('unit/Sign.Tests.ps1');Break=100}"
        $common.ScriptsRoot = $fixture.Scripts; $common.TestsRoot = $fixture.Tests; $common.TargetsPath = $fixture.Targets; $common.RunDirectory = $fixture.Run
        $null = Invoke-QuietScriptInvokeScriptsMutation @common -NoCache -Target Twin
        $request = Get-Content -LiteralPath ([IO.Path]::Combine($fixture.Run, 'request.json')) -Raw | ConvertFrom-Json -AsHashtable
        $request.CacheDirectory | Should -BeExactly ''
        @($request.Targets.Name) | Should -Be @('Twin')
        Should -Invoke Write-Host -ModuleName 'Invoke-ScriptsMutation' -Times 1 -Exactly -ParameterFilter { $Object -like 'Scripts mutation: targets=Twin * cache=off run=*' }
    }

    It 'fails a campaign whose <Case>' -ForEach @(
        @{ Case = 'report is missing'; Report = $null; State = 'Crash' }
        @{ Case = 'targets miss their break'; Report = [ordered]@{ Passed = $false; Incomplete = $false; Targets = @() }; State = 'Failed' }
        @{ Case = 'worker failed despite a passed report'; Report = [ordered]@{ Passed = $true; Incomplete = $false; Targets = @() }; State = 'Crash' }
    ) {
        $script:workerReport = $Report
        $script:workerState = $State
        $result = Invoke-QuietScriptInvokeScriptsMutation @common
        $result.ExitCode | Should -Be 1
        $result.State | Should -BeExactly $State
        $result.Incomplete | Should -Be ($null -eq $Report)
    }

    It 'reports where an incomplete campaign stopped' {
        $script:workerState = 'Crash'
        $script:workerReport = [ordered]@{ Passed = $false; Incomplete = $true; Targets = @(); Crash = [ordered]@{ Target = 'Sign'; NotRun = @('A', 'B'); Error = 'slot crashed' } }
        $result = Invoke-QuietScriptInvokeScriptsMutation @common
        $result.Incomplete | Should -Be $true
        Should -Invoke Write-Host -ModuleName 'Invoke-ScriptsMutation' -Times 1 -Exactly -ParameterFilter { $Object -ceq 'Mutation stopped: target=Sign not-run=A,B; slot crashed' }
    }
}

Describe 'Invoke-QuietScriptsMutationWorker' {
    BeforeAll {
        $workspace = [IO.Path]::GetFullPath([IO.Path]::Combine($PSScriptRoot, '..', '..', '..', '..'))
        $script:available = [IO.File]::Exists([IO.Path]::Combine($workspace, '.cache', 'test-tools', 'Pester', 'Pester.psd1'))
        $script:workspace = $workspace
    }

    It 'kills every mutant of a strongly tested target in a supervised headless worker' {
        if (!$available) { Set-ItResult -Skipped -Because 'the pinned Pester is not cached (run Initialize-TestTools.ps1)'; return }
        $fixture = New-MutationFixture
        Mock Write-Host -ModuleName 'Invoke-ScriptsMutation' {}
        $result = Invoke-QuietScriptInvokeScriptsMutation -WorkspaceRoot $workspace -ScriptsRoot $fixture.Scripts -TestsRoot $fixture.Tests -TargetsPath $fixture.Targets -Headless -Offline -Seed 4242 -ThrottleLimit 2 -RunDirectory $fixture.Run -CacheDirectory $fixture.Cache -TimeoutSeconds 600
        $result.ExitCode | Should -Be 0 -Because ([IO.File]::ReadAllText([IO.Path]::Combine($fixture.Run, 'worker.stdout.log')))
        $report = Get-Content -LiteralPath $result.Report -Raw | ConvertFrom-Json
        $report.Targets[0].Survived | Should -Be 0
        $report.Targets[0].Killed | Should -BeGreaterThan 5
        (Get-Content -LiteralPath ([IO.Path]::Combine($fixture.Run, 'status.json')) -Raw | ConvertFrom-Json).State | Should -BeExactly 'Success'
        [IO.File]::ReadAllText([IO.Path]::Combine($fixture.Scripts, 'lib', 'Sign.psm1')) | Should -BeExactly $signLibrary.Replace("`r`n", "`n")
        [IO.Directory]::Exists([IO.Path]::Combine($fixture.Run, 'slots')) | Should -Be $false
    }
}
