#requires -Version 7.6
BeforeAll {
    Import-Module ([IO.Path]::Combine($PSScriptRoot, '..', '..', 'support', 'TestWorkspace.psm1')) -DisableNameChecking -ErrorAction Stop
    $script:runnerModule = Import-QuietTestLibrary -Name 'Invoke-ScriptsTests'
    $script:libraryPath = $runnerModule.Path
    function New-RunnerFixture {
        $root = [IO.Path]::Combine($TestDrive, [guid]::NewGuid().ToString('N'))
        $tests = [IO.Path]::Combine($root, 'test', 'scripts')
        $scripts = [IO.Path]::Combine($root, 'scripts')
        $null = New-QuietTestFile -Path ([IO.Path]::Combine($tests, 'unit', 'A.Tests.ps1')) -Text "Describe 'a' { It 'passes' { 1 | Should -Be 1 } }`n"
        $null = New-QuietTestFile -Path ([IO.Path]::Combine($tests, 'integration', 'B.Tests.ps1')) -Text "Describe 'b' { It 'passes' { 1 | Should -Be 1 } }`n"
        $null = New-QuietTestFile -Path ([IO.Path]::Combine($scripts, 'lib', 'Target.psm1')) -Text "function Get-Target { 1 }`n"
        [pscustomobject]@{ Root = $root; Tests = $tests; Scripts = $scripts; Run = [IO.Path]::Combine($root, 'run') }
    }
}

Describe 'Invoke-QuietScriptInvokeScriptsTests' {
    BeforeEach {
        $script:fixture = New-RunnerFixture
        $script:workerState = 'Success'
        $script:workerReport = @{ Incomplete = $false }
        Mock Write-Host -ModuleName 'Invoke-ScriptsTests' {}
        Mock Initialize-QuietTestTools -ModuleName 'Invoke-ScriptsTests' { [pscustomobject]@{ PesterModulePath = 'C:/tools/Pester.psd1' } }
        Mock Invoke-QuietScriptsSupervisedWorker -ModuleName 'Invoke-ScriptsTests' {
            if ($null -ne $script:workerReport) {
                [IO.File]::WriteAllText([IO.Path]::Combine($RunDirectory, 'report.json'), ($script:workerReport | ConvertTo-Json))
            }
            [pscustomobject]@{ State = [pscustomobject]@{ State = $script:workerState; Passed = 3; Failed = $(if ($script:workerState -ceq 'Success') { 0 } else { 2 }) } }
        }
    }

    It 'rejects a missing scripts root before preparing anything' {
        { Invoke-QuietScriptInvokeScriptsTests -WorkspaceRoot $fixture.Root -TestsRoot $fixture.Tests -ScriptsRoot ([IO.Path]::Combine($fixture.Root, 'missing')) -Headless -RunDirectory $fixture.Run } |
            Should -Throw -ExpectedMessage 'ScriptsTestPathInvalid: scripts-root'
        Should -Invoke Initialize-QuietTestTools -ModuleName 'Invoke-ScriptsTests' -Times 0 -Exactly
    }

    It 'rejects an existing run <Kind>' -ForEach @(
        @{ Kind = 'directory' }
        @{ Kind = 'file' }
    ) {
        if ($Kind -eq 'directory') { $null = [IO.Directory]::CreateDirectory($fixture.Run) } else { $null = New-QuietTestFile -Path $fixture.Run -Text "x`n" }
        { Invoke-QuietScriptInvokeScriptsTests -WorkspaceRoot $fixture.Root -TestsRoot $fixture.Tests -ScriptsRoot $fixture.Scripts -Headless -RunDirectory $fixture.Run } |
            Should -Throw -ExpectedMessage 'TestRunDirectoryExists'
        Should -Invoke Invoke-QuietScriptsSupervisedWorker -ModuleName 'Invoke-ScriptsTests' -Times 0 -Exactly
    }

    It 'writes the request and returns the supervised outcome of a complete run' {
        $result = Invoke-QuietScriptInvokeScriptsTests -WorkspaceRoot $fixture.Root -TestsRoot $fixture.Tests -ScriptsRoot $fixture.Scripts -Seed 4242 -Headless -RunDirectory $fixture.Run -TimeoutSeconds 77 -Offline
        $result.State | Should -BeExactly 'Success'
        $result.Passed | Should -Be 3
        $result.Failed | Should -Be 0
        $result.Partial | Should -Be $false
        $result.Seed | Should -Be 4242
        $result.RunDirectory | Should -BeExactly ([IO.Path]::GetFullPath($fixture.Run))
        $result.Report | Should -BeExactly ([IO.Path]::Combine($fixture.Run, 'report.json'))
        $result.Incomplete | Should -Be $false
        $result.ExitCode | Should -Be 0
        $request = Get-Content -LiteralPath ([IO.Path]::Combine($fixture.Run, 'request.json')) -Raw | ConvertFrom-Json -AsHashtable
        $request.WorkspaceRoot | Should -BeExactly ([IO.Path]::GetFullPath($fixture.Root))
        $request.ScriptsRoot | Should -BeExactly ([IO.Path]::GetFullPath($fixture.Scripts))
        $request.Seed | Should -Be 4242
        $request.PesterModulePath | Should -BeExactly 'C:/tools/Pester.psd1'
        $request.CoverageTarget | Should -BeNullOrEmpty
        @($request.Plan.Files | ForEach-Object { [IO.Path]::GetFileName($_) }) | Should -Be @('B.Tests.ps1', 'A.Tests.ps1')
        $request.Configuration.TestResult.OutputPath | Should -BeExactly ([IO.Path]::Combine($fixture.Run, 'results.junit.xml'))
        $request.Configuration.Contains('CodeCoverage') | Should -Be $false
        Should -Invoke Initialize-QuietTestTools -ModuleName 'Invoke-ScriptsTests' -Times 1 -Exactly -ParameterFilter { $Offline -and $Tool -ceq 'pester' -and $WorkspaceRoot -ceq ([IO.Path]::GetFullPath($script:fixture.Root)) }
        Should -Invoke Invoke-QuietScriptsSupervisedWorker -ModuleName 'Invoke-ScriptsTests' -Times 1 -Exactly -ParameterFilter {
            $ModulePath -ceq $script:libraryPath -and $WorkerFunction -ceq 'Invoke-QuietScriptsTestWorker' -and $Headless -and $TimeoutSeconds -eq 77 -and
            $RequestPath -ceq ([IO.Path]::Combine($script:fixture.Run, 'request.json')) -and $WorkspaceRoot -ceq ([IO.Path]::GetFullPath($script:fixture.Root))
        }
        Should -Invoke Write-Host -ModuleName 'Invoke-ScriptsTests' -Times 1 -Exactly -ParameterFilter { $Object -ceq "Scripts tests: kind=All files=2 seed=4242 partial=False run=$([IO.Path]::GetFullPath($script:fixture.Run))" }
    }

    It 'marks a selected run partial and maps a failed state to exit code 1' {
        $script:workerState = 'Failed'
        $script:workerReport = @{ Incomplete = $true }
        $result = Invoke-QuietScriptInvokeScriptsTests -WorkspaceRoot $fixture.Root -TestsRoot $fixture.Tests -ScriptsRoot $fixture.Scripts -Kind Unit -Path 'unit' -Seed 1 -Headless -RunDirectory $fixture.Run
        $result.Partial | Should -Be $true
        $result.Failed | Should -Be 2
        $result.Incomplete | Should -Be $true
        $result.ExitCode | Should -Be 1
    }

    It 'reports a run without report as incomplete' {
        $script:workerState = 'Timeout'
        $script:workerReport = $null
        $result = Invoke-QuietScriptInvokeScriptsTests -WorkspaceRoot $fixture.Root -TestsRoot $fixture.Tests -ScriptsRoot $fixture.Scripts -Seed 1 -Headless -RunDirectory $fixture.Run
        $result.State | Should -BeExactly 'Timeout'
        $result.Incomplete | Should -Be $true
        $result.ExitCode | Should -Be 1
    }

    It 'generates and records a positive seed when none is given' {
        $result = Invoke-QuietScriptInvokeScriptsTests -WorkspaceRoot $fixture.Root -TestsRoot $fixture.Tests -ScriptsRoot $fixture.Scripts -Headless -RunDirectory $fixture.Run
        $result.Seed | Should -BeGreaterThan 0
        (Get-Content -LiteralPath ([IO.Path]::Combine($fixture.Run, 'request.json')) -Raw | ConvertFrom-Json).Seed | Should -Be $result.Seed
    }

    It 'creates a unique run directory under the scripts-tests report root by default' {
        $reports = [IO.Path]::Combine($fixture.Root, 'reports')
        Mock Get-QuietReportRoot -ModuleName 'Invoke-ScriptsTests' { $reports }
        $result = Invoke-QuietScriptInvokeScriptsTests -WorkspaceRoot $fixture.Root -TestsRoot $fixture.Tests -ScriptsRoot $fixture.Scripts -Seed 1 -Headless
        [IO.Path]::GetDirectoryName($result.RunDirectory) | Should -BeExactly $reports
        [IO.Path]::GetFileName($result.RunDirectory) | Should -Match '\A\d{8}-\d{6}-[0-9a-f]{6}\z'
        Should -Invoke Get-QuietReportRoot -ModuleName 'Invoke-ScriptsTests' -Times 1 -Exactly -ParameterFilter { $Category -ceq 'scripts-tests' -and $WorkspaceRoot -ceq ([IO.Path]::GetFullPath($script:fixture.Root)) }
    }

    It 'enables coverage on the declared targets' {
        $null = New-QuietTestFile -Path ([IO.Path]::Combine($fixture.Tests, 'coverage.targets.psd1')) -Text "@{ Threshold = 85; Paths = @('lib/Target.psm1') }`n"
        $null = Invoke-QuietScriptInvokeScriptsTests -WorkspaceRoot $fixture.Root -TestsRoot $fixture.Tests -ScriptsRoot $fixture.Scripts -Seed 1 -Coverage -Headless -RunDirectory $fixture.Run
        $request = Get-Content -LiteralPath ([IO.Path]::Combine($fixture.Run, 'request.json')) -Raw | ConvertFrom-Json -AsHashtable
        $request.CoverageTarget | Should -Be 85
        $request.Configuration.CodeCoverage.Path | Should -Be @([IO.Path]::Combine($fixture.Scripts, 'lib', 'Target.psm1'))
        $request.Configuration.CodeCoverage.CoveragePercentTarget | Should -Be 85
    }

    It 'opens the visible monitor only where it is supported' {
        if ($IsWindows) {
            $null = Invoke-QuietScriptInvokeScriptsTests -WorkspaceRoot $fixture.Root -TestsRoot $fixture.Tests -ScriptsRoot $fixture.Scripts -Seed 1 -RunDirectory $fixture.Run
            Should -Invoke Invoke-QuietScriptsSupervisedWorker -ModuleName 'Invoke-ScriptsTests' -Times 1 -Exactly -ParameterFilter { !$Headless }
        } else {
            { Invoke-QuietScriptInvokeScriptsTests -WorkspaceRoot $fixture.Root -TestsRoot $fixture.Tests -ScriptsRoot $fixture.Scripts -Seed 1 -RunDirectory $fixture.Run } |
                Should -Throw -ExpectedMessage 'Use the Windows host launcher for a visible local monitor; Headless is reserved for CI.'
            Should -Invoke Initialize-QuietTestTools -ModuleName 'Invoke-ScriptsTests' -Times 0 -Exactly
        }
    }
}

Describe 'Invoke-QuietScriptsTestWorker' {
    BeforeAll {
        # The worker imports Pester globally, so it runs in its own process, as under the supervisor.
        $workspace = [IO.Path]::GetFullPath([IO.Path]::Combine($PSScriptRoot, '..', '..', '..', '..'))
        $script:pesterPath = & $runnerModule { param($root) (Initialize-QuietTestTools -WorkspaceRoot $root -Tool pester -Offline).PesterModulePath } $workspace
        $script:pwsh = [IO.Path]::Combine($PSHOME, $(if ($IsWindows) { 'pwsh.exe' } else { 'pwsh' }))
        function Invoke-RunnerWorker([string]$TestSource, [string]$PesterModulePath = $script:pesterPath) {
            $fixture = New-RunnerFixture
            $null = New-QuietTestFile -Path ([IO.Path]::Combine($fixture.Tests, 'unit', 'A.Tests.ps1')) -Text $TestSource
            $plan = & $script:runnerModule { param($tests) Get-QuietScriptsTestPlan -TestsRoot $tests -Kind Unit } $fixture.Tests
            $null = [IO.Directory]::CreateDirectory($fixture.Run)
            $configuration = & $script:runnerModule { param($plan, $run) New-QuietScriptsPesterConfiguration -Plan $plan -RunDirectory $run } $plan $fixture.Run
            $request = [ordered]@{ WorkspaceRoot = $fixture.Root; ScriptsRoot = $fixture.Scripts; RunDirectory = $fixture.Run; Seed = 4242; PesterModulePath = $PesterModulePath; Plan = $plan; CoverageTarget = $null; Configuration = $configuration }
            $requestPath = [IO.Path]::Combine($fixture.Run, 'request.json')
            [IO.File]::WriteAllText($requestPath, ($request | ConvertTo-Json -Depth 12))
            $command = "Import-Module '$($script:libraryPath.Replace("'", "''"))' -DisableNameChecking -ErrorAction Stop; Invoke-QuietScriptsTestWorker -RequestPath '$($requestPath.Replace("'", "''"))'"
            $output = & $script:pwsh -NoProfile -NonInteractive -Command $command 2>&1 | Out-String
            [pscustomobject]@{
                Output = $output; Run = $fixture.Run
                Status = Get-Content -LiteralPath ([IO.Path]::Combine($fixture.Run, 'status.json')) -Raw | ConvertFrom-Json
                Summary = Get-Content -LiteralPath ([IO.Path]::Combine($fixture.Run, 'summary.json')) -Raw | ConvertFrom-Json
            }
        }
    }

    It 'runs the planned files with the pinned Pester and saves report, JUnit, status and summary' {
        $run = Invoke-RunnerWorker "Describe 'a' { It 'sees the seed and scripts root' { `$env:QUIETCLI_TEST_SEED | Should -BeExactly '4242'; `$env:QUIETCLI_SCRIPTS_ROOT | Should -Not -BeNullOrEmpty } }`n"
        $run.Status.State | Should -BeExactly 'Success'
        $run.Status.Passed | Should -Be 1
        $run.Summary.State.State | Should -BeExactly 'Success'
        (Get-Content -LiteralPath ([IO.Path]::Combine($run.Run, 'report.json')) -Raw | ConvertFrom-Json).Passed | Should -Be 1
        Test-Path -LiteralPath ([IO.Path]::Combine($run.Run, 'results.junit.xml')) | Should -Be $true
        $run.Output | Should -Match 'Seed: 4242 \(replay with -Seed 4242\)'
        $run.Output | Should -Not -Match 'Failed test details'
    }

    It 'prints structured details of each failure' {
        $run = Invoke-RunnerWorker "Describe 'a' { It 'breaks' { 1 | Should -Be 2 } }`n"
        $run.Status.State | Should -BeExactly 'Failed'
        $run.Status.Failed | Should -Be 1
        $run.Output | Should -Match 'Failed test details \(1 failure\(s\)\):'
        $run.Output | Should -Match '\[FAILED\] a\.breaks'
        $run.Output | Should -Match '  File: .*A\.Tests\.ps1'
        $run.Output | Should -Match '  Message: Expected 2, but got 1\.'
        $run.Output | Should -Match '  Stack trace:'
        [xml](Get-Content -LiteralPath ([IO.Path]::Combine($run.Run, 'results.junit.xml')) -Raw) | Should -Not -BeNullOrEmpty
    }

    It 'records a crash when the requested Pester is not the pinned version' {
        $fake = [IO.Path]::Combine($TestDrive, 'fake-pester', 'Pester')
        $null = New-QuietTestFile -Path ([IO.Path]::Combine($fake, 'Pester.psd1')) -Text "@{ ModuleVersion = '5.0.0'; RootModule = 'Pester.psm1'; FunctionsToExport = @() }`n"
        $null = New-QuietTestFile -Path ([IO.Path]::Combine($fake, 'Pester.psm1')) -Text "`n"
        $run = Invoke-RunnerWorker "Describe 'a' { It 'p' { } }`n" -PesterModulePath ([IO.Path]::Combine($fake, 'Pester.psd1'))
        $run.Status.State | Should -BeExactly 'Crash'
        $run.Status.Error | Should -BeExactly 'ScriptsTestPesterVersionMismatch'
        $run.Summary.State.State | Should -BeExactly 'Crash'
        $run.Output | Should -Match 'Worker error: ScriptsTestPesterVersionMismatch'
        Test-Path -LiteralPath ([IO.Path]::Combine($run.Run, 'report.json')) | Should -Be $false
    }
}
