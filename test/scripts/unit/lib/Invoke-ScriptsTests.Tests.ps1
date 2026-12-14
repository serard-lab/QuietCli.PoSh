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
        # Never touch the real Defender preferences, even from an elevated session.
        Mock Enter-QuietDefenderTemporaryExclusion -ModuleName 'Invoke-ScriptsTests' { $null }
        Mock Exit-QuietDefenderTemporaryExclusion -ModuleName 'Invoke-ScriptsTests' {}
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

    It 'resolves a relative run directory against the current location, not the process directory' {
        # Push-Location moves the PowerShell location only: the process directory stays where the host started.
        Push-Location -LiteralPath $fixture.Root
        try { $result = Invoke-QuietScriptInvokeScriptsTests -WorkspaceRoot $fixture.Root -TestsRoot $fixture.Tests -ScriptsRoot $fixture.Scripts -Seed 1 -Headless -RunDirectory 'relative-run' }
        finally { Pop-Location }
        $result.RunDirectory | Should -BeExactly ([IO.Path]::Combine($fixture.Root, 'relative-run'))
        $request = Get-Content -LiteralPath ([IO.Path]::Combine($fixture.Root, 'relative-run', 'request.json')) -Raw | ConvertFrom-Json -AsHashtable
        $request.TempDirectory | Should -BeExactly ([IO.Path]::Combine($fixture.Root, 'relative-run', 'tmp'))
    }

    It 'writes the request and returns the supervised outcome of a complete run' {
        $result = Invoke-QuietScriptInvokeScriptsTests -WorkspaceRoot $fixture.Root -TestsRoot $fixture.Tests -ScriptsRoot $fixture.Scripts -Seed 4242 -Headless -RunDirectory $fixture.Run -TimeoutSeconds 77 -Offline -ThrottleLimit 1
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
        $request.Workers | Should -Be 1
        $request.TempDirectory | Should -BeExactly ([IO.Path]::Combine($fixture.Run, 'tmp'))
        # Created for the workers, deleted when the run ends.
        [IO.Directory]::Exists($request.TempDirectory) | Should -Be $false
        @($request.Plan.Files | ForEach-Object { [IO.Path]::GetFileName($_) }) | Should -Be @('B.Tests.ps1', 'A.Tests.ps1')
        $request.Configuration.TestResult.OutputPath | Should -BeExactly ([IO.Path]::Combine($fixture.Run, 'results.junit.xml'))
        $request.Configuration.Contains('CodeCoverage') | Should -Be $false
        Should -Invoke Initialize-QuietTestTools -ModuleName 'Invoke-ScriptsTests' -Times 1 -Exactly -ParameterFilter { $Offline -and $Tool -ceq 'pester' -and $WorkspaceRoot -ceq ([IO.Path]::GetFullPath($script:fixture.Root)) }
        Should -Invoke Invoke-QuietScriptsSupervisedWorker -ModuleName 'Invoke-ScriptsTests' -Times 1 -Exactly -ParameterFilter {
            $ModulePath -ceq $script:libraryPath -and $WorkerFunction -ceq 'Invoke-QuietScriptsTestWorker' -and $Headless -and $TimeoutSeconds -eq 77 -and
            $RequestPath -ceq ([IO.Path]::Combine($script:fixture.Run, 'request.json')) -and $WorkspaceRoot -ceq ([IO.Path]::GetFullPath($script:fixture.Root))
        }
        Should -Invoke Write-Host -ModuleName 'Invoke-ScriptsTests' -Times 1 -Exactly -ParameterFilter { $Object -ceq "Scripts tests: kind=All files=2 workers=1 seed=4242 partial=False run=$([IO.Path]::GetFullPath($script:fixture.Run))" }
    }

    It 'runs the files in parallel workers, coverage included, unless limited to one' {
        $null = New-QuietTestFile -Path ([IO.Path]::Combine($fixture.Tests, 'coverage.targets.psd1')) -Text "@{ Threshold = 85; Paths = @('lib/Target.psm1') }`n"
        $null = Invoke-QuietScriptInvokeScriptsTests -WorkspaceRoot $fixture.Root -TestsRoot $fixture.Tests -ScriptsRoot $fixture.Scripts -Seed 1 -Headless -RunDirectory $fixture.Run -ThrottleLimit 8
        (Get-Content -LiteralPath ([IO.Path]::Combine($fixture.Run, 'request.json')) -Raw | ConvertFrom-Json).Workers | Should -Be 2
        $covered = [IO.Path]::Combine($fixture.Root, 'covered')
        $null = Invoke-QuietScriptInvokeScriptsTests -WorkspaceRoot $fixture.Root -TestsRoot $fixture.Tests -ScriptsRoot $fixture.Scripts -Seed 1 -Headless -RunDirectory $covered -ThrottleLimit 8 -Coverage
        (Get-Content -LiteralPath ([IO.Path]::Combine($covered, 'request.json')) -Raw | ConvertFrom-Json).Workers | Should -Be 2 -Because 'a coverage run measures groups of files in parallel'
        $single = [IO.Path]::Combine($fixture.Root, 'single')
        $null = Invoke-QuietScriptInvokeScriptsTests -WorkspaceRoot $fixture.Root -TestsRoot $fixture.Tests -ScriptsRoot $fixture.Scripts -Seed 1 -Headless -RunDirectory $single -ThrottleLimit 1 -Coverage
        Should -Invoke Invoke-QuietScriptsSupervisedWorker -ModuleName 'Invoke-ScriptsTests' -Times 1 -Exactly -ParameterFilter { $WorkerFunction -ceq 'Invoke-QuietScriptsParallelTestWorker' -and $RunDirectory -ceq ([IO.Path]::GetFullPath($script:fixture.Run)) }
        Should -Invoke Invoke-QuietScriptsSupervisedWorker -ModuleName 'Invoke-ScriptsTests' -Times 1 -Exactly -ParameterFilter { $WorkerFunction -ceq 'Invoke-QuietScriptsParallelTestWorker' -and $RunDirectory -ceq $covered }
        Should -Invoke Invoke-QuietScriptsSupervisedWorker -ModuleName 'Invoke-ScriptsTests' -Times 1 -Exactly -ParameterFilter { $WorkerFunction -ceq 'Invoke-QuietScriptsTestWorker' -and $RunDirectory -ceq $single }
        Should -Invoke Write-Host -ModuleName 'Invoke-ScriptsTests' -Times 2 -Exactly -ParameterFilter { $Object -clike 'Scripts tests: kind=All files=2 workers=2 seed=1 *' }
    }

    It 'excludes the run temporary directory from Defender until the run ends, deletes it first, even when it fails: <Case>' -ForEach @(
        @{ Case = 'headless run'; Guardian = 'headless guardian'; Headless = $true }
        @{ Case = 'interactive run'; Guardian = 'starter'; Headless = $false }
    ) {
        $script:existedAtExit = $null
        Mock Enter-QuietDefenderTemporaryExclusion -ModuleName 'Invoke-ScriptsTests' { [pscustomobject]@{ Path = $Path; Guardian = $Guardian } }
        Mock Exit-QuietDefenderTemporaryExclusion -ModuleName 'Invoke-ScriptsTests' { $script:existedAtExit = [IO.Directory]::Exists($Exclusion.Path) }
        Mock Invoke-QuietScriptsSupervisedWorker -ModuleName 'Invoke-ScriptsTests' {
            # A fixture git object a test left behind is read-only: the deletion must still succeed.
            $request = Get-Content -LiteralPath $RequestPath -Raw | ConvertFrom-Json -AsHashtable
            $object = [IO.Path]::Combine($request.TempDirectory, 'fixture', 'objects', 'ab')
            $null = [IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($object)); [IO.File]::WriteAllText($object, 'x')
            [IO.File]::SetAttributes($object, [IO.FileAttributes]::ReadOnly)
            throw 'FixtureWorkerFailed'
        }
        if (!$IsWindows -and !$Headless) { Set-ItResult -Skipped -Because 'only Windows runs have a visible monitor'; return }
        { Invoke-QuietScriptInvokeScriptsTests -WorkspaceRoot $fixture.Root -TestsRoot $fixture.Tests -ScriptsRoot $fixture.Scripts -Seed 1 -Headless:$Headless -RunDirectory $fixture.Run } | Should -Throw -ExpectedMessage 'FixtureWorkerFailed'
        $temporary = [IO.Path]::Combine([IO.Path]::GetFullPath($fixture.Run), 'tmp')
        [IO.Directory]::Exists($temporary) | Should -Be $false
        if ($IsWindows) {
            $script:existedAtExit | Should -Be $false
            Should -Invoke Enter-QuietDefenderTemporaryExclusion -ModuleName 'Invoke-ScriptsTests' -Times 1 -Exactly -ParameterFilter { $Path -ceq $temporary -and $StaleRoot -ceq [IO.Path]::GetDirectoryName([IO.Path]::GetFullPath($script:fixture.Run)) -and $AllowElevationPrompt -eq !$Headless -and $null -ne $Confirm -and !$Confirm.IsPresent }
            Should -Invoke Exit-QuietDefenderTemporaryExclusion -ModuleName 'Invoke-ScriptsTests' -Times 1 -Exactly -ParameterFilter { $Exclusion.Path -ceq $temporary -and $Exclusion.Guardian -eq $Guardian -and $null -ne $Confirm -and !$Confirm.IsPresent }
            Should -Invoke Write-Host -ModuleName 'Invoke-ScriptsTests' -Times 1 -Exactly -ParameterFilter { $Object -ceq "Defender exclusion: $temporary until the run ends (elevated guardian)" }
            Should -Invoke Write-Host -ModuleName 'Invoke-ScriptsTests' -Times 1 -Exactly -ParameterFilter { $Object -ceq 'Defender exclusion: removed' }
        } else {
            Should -Invoke Enter-QuietDefenderTemporaryExclusion -ModuleName 'Invoke-ScriptsTests' -Times 0 -Exactly
        }
    }

    It 'reports an exclusion that could not be applied or removed, and a directory it could not delete, and runs anyway' {
        if (!$IsWindows) { Set-ItResult -Skipped -Because 'Defender exclusions exist only on Windows'; return }
        Mock Enter-QuietDefenderTemporaryExclusion -ModuleName 'Invoke-ScriptsTests' { throw 'FixtureDenied' }
        $result = Invoke-QuietScriptInvokeScriptsTests -WorkspaceRoot $fixture.Root -TestsRoot $fixture.Tests -ScriptsRoot $fixture.Scripts -Seed 1 -Headless -RunDirectory $fixture.Run
        $result.State | Should -BeExactly 'Success'
        Should -Invoke Write-Host -ModuleName 'Invoke-ScriptsTests' -Times 1 -Exactly -ParameterFilter { $Object -ceq 'Defender exclusion: not applied (FixtureDenied)' }
        Should -Invoke Write-Host -ModuleName 'Invoke-ScriptsTests' -Times 1 -Exactly -ParameterFilter { $Object -clike 'Defender exclusion:*' }
        Should -Invoke Exit-QuietDefenderTemporaryExclusion -ModuleName 'Invoke-ScriptsTests' -Times 0 -Exactly
        Mock Enter-QuietDefenderTemporaryExclusion -ModuleName 'Invoke-ScriptsTests' { [pscustomobject]@{ Path = $Path; Guardian = $null } }
        Mock Exit-QuietDefenderTemporaryExclusion -ModuleName 'Invoke-ScriptsTests' { throw 'FixtureBusy' }
        Mock Remove-QuietScriptsTemporaryDirectory -ModuleName 'Invoke-ScriptsTests' { throw 'FixtureLocked' }
        $second = [IO.Path]::Combine([IO.Path]::GetFullPath($fixture.Root), 'second')
        $null = Invoke-QuietScriptInvokeScriptsTests -WorkspaceRoot $fixture.Root -TestsRoot $fixture.Tests -ScriptsRoot $fixture.Scripts -Seed 1 -Headless -RunDirectory $second
        Should -Invoke Write-Host -ModuleName 'Invoke-ScriptsTests' -Times 1 -Exactly -ParameterFilter { $Object -ceq 'Defender exclusion: removal failed (FixtureBusy); the next run removes it' }
        Should -Invoke Write-Host -ModuleName 'Invoke-ScriptsTests' -Times 1 -Exactly -ParameterFilter { $Object -ceq "Temporary directory: removal failed (FixtureLocked); delete $([IO.Path]::Combine($second, 'tmp'))" }
        Should -Invoke Remove-QuietScriptsTemporaryDirectory -ModuleName 'Invoke-ScriptsTests' -Times 1 -Exactly -ParameterFilter { $Path -ceq [IO.Path]::Combine($second, 'tmp') }
    }

    It 'says why no exclusion was applied: <Case>' -ForEach @(
        @{ Case = 'unelevated Headless run'; Headless = $true; Reason = 'needs an elevated session' }
        @{ Case = 'interactive run without Defender'; Headless = $false; Reason = 'needs Microsoft Defender and its PowerShell cmdlets' }
    ) {
        if (!$IsWindows) { Set-ItResult -Skipped -Because 'Defender exclusions exist only on Windows'; return }
        Mock Invoke-QuietScriptsSupervisedWorker -ModuleName 'Invoke-ScriptsTests' { [pscustomobject]@{ State = [pscustomobject]@{ State = 'Success' } } }
        $null = Invoke-QuietScriptInvokeScriptsTests -WorkspaceRoot $fixture.Root -TestsRoot $fixture.Tests -ScriptsRoot $fixture.Scripts -Seed 1 -Headless:$Headless -RunDirectory $fixture.Run
        Should -Invoke Write-Host -ModuleName 'Invoke-ScriptsTests' -Times 1 -Exactly -ParameterFilter { $Object -ceq "Defender exclusion: not applied ($Reason)" }
        Should -Invoke Exit-QuietDefenderTemporaryExclusion -ModuleName 'Invoke-ScriptsTests' -Times 0 -Exactly
    }
    It 'leaves Defender alone with -NoDefenderExclusion and still deletes the temporary directory' {
        $null = Invoke-QuietScriptInvokeScriptsTests -WorkspaceRoot $fixture.Root -TestsRoot $fixture.Tests -ScriptsRoot $fixture.Scripts -Seed 1 -Headless -RunDirectory $fixture.Run -NoDefenderExclusion
        [IO.Directory]::Exists([IO.Path]::Combine($fixture.Run, 'tmp')) | Should -Be $false
        Should -Invoke Enter-QuietDefenderTemporaryExclusion -ModuleName 'Invoke-ScriptsTests' -Times 0 -Exactly
        Should -Invoke Write-Host -ModuleName 'Invoke-ScriptsTests' -Times 0 -Exactly -ParameterFilter { $Object -clike 'Defender exclusion:*' }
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

    It 'opens the visible monitor only on Windows' {
        Mock Test-QuietScriptsTestsWindowsHost -ModuleName 'Invoke-ScriptsTests' { $true }
        $null = Invoke-QuietScriptInvokeScriptsTests -WorkspaceRoot $fixture.Root -TestsRoot $fixture.Tests -ScriptsRoot $fixture.Scripts -Seed 1 -RunDirectory $fixture.Run
        Should -Invoke Invoke-QuietScriptsSupervisedWorker -ModuleName 'Invoke-ScriptsTests' -Times 1 -Exactly -ParameterFilter { !$Headless }
        Mock Test-QuietScriptsTestsWindowsHost -ModuleName 'Invoke-ScriptsTests' { $false }
        { Invoke-QuietScriptInvokeScriptsTests -WorkspaceRoot $fixture.Root -TestsRoot $fixture.Tests -ScriptsRoot $fixture.Scripts -Seed 1 -RunDirectory ([IO.Path]::Combine($fixture.Root, 'elsewhere')) } |
            Should -Throw -ExpectedMessage 'Use the Windows host launcher for a visible local monitor; Headless is reserved for CI.'
        Should -Invoke Initialize-QuietTestTools -ModuleName 'Invoke-ScriptsTests' -Times 1 -Exactly
    }

    It 'runs Headless elsewhere than Windows without any Defender exclusion' {
        Mock Test-QuietScriptsTestsWindowsHost -ModuleName 'Invoke-ScriptsTests' { $false }
        $result = Invoke-QuietScriptInvokeScriptsTests -WorkspaceRoot $fixture.Root -TestsRoot $fixture.Tests -ScriptsRoot $fixture.Scripts -Seed 1 -Headless -RunDirectory $fixture.Run
        $result.State | Should -BeExactly 'Success'
        Should -Invoke Enter-QuietDefenderTemporaryExclusion -ModuleName 'Invoke-ScriptsTests' -Times 0 -Exactly
        Should -Invoke Write-Host -ModuleName 'Invoke-ScriptsTests' -Times 0 -Exactly -ParameterFilter { $Object -clike 'Defender exclusion:*' }
    }
}

Describe 'Invoke-QuietScriptsTestWorker' {
    BeforeAll {
        # The worker imports Pester globally, so it runs in its own process, as under the supervisor.
        $workspace = [IO.Path]::GetFullPath([IO.Path]::Combine($PSScriptRoot, '..', '..', '..', '..'))
        $script:pesterPath = & $runnerModule { param($root) (Initialize-QuietTestTools -WorkspaceRoot $root -Tool pester -Offline).PesterModulePath } $workspace
        $script:pwsh = [IO.Path]::Combine($PSHOME, $(if ($IsWindows) { 'pwsh.exe' } else { 'pwsh' }))
        # CoverageCommands makes the worker a coverage group: it measures the fixture library and saves its commands.
        function Invoke-RunnerWorker([string]$TestSource, [string]$PesterModulePath = $script:pesterPath, [switch]$NoTestResult, [string]$WorkingDirectory = $TestDrive, [switch]$CoverageCommands) {
            $fixture = New-RunnerFixture
            $null = New-QuietTestFile -Path ([IO.Path]::Combine($fixture.Tests, 'unit', 'A.Tests.ps1')) -Text $TestSource
            $plan = & $script:runnerModule { param($tests) Get-QuietScriptsTestPlan -TestsRoot $tests -Kind Unit } $fixture.Tests
            $null = [IO.Directory]::CreateDirectory($fixture.Run)
            $targets = if ($CoverageCommands) { [pscustomobject]@{ Paths = @([IO.Path]::Combine($fixture.Scripts, 'lib', 'Target.psm1')); Threshold = 100 } }
            $configuration = & $script:runnerModule { param($plan, $run, $targets) New-QuietScriptsPesterConfiguration -Plan $plan -RunDirectory $run -CoverageTargets $targets } $plan $fixture.Run $targets
            if ($NoTestResult) { $configuration.TestResult.Enabled = $false }
            $request = [ordered]@{ WorkspaceRoot = $fixture.Root; ScriptsRoot = $fixture.Scripts; RunDirectory = $fixture.Run; Seed = 4242; PesterModulePath = $PesterModulePath; Plan = $plan; CoverageTarget = $null; CoverageCommands = [bool]$CoverageCommands; Configuration = $configuration }
            $requestPath = [IO.Path]::Combine($fixture.Run, 'request.json')
            [IO.File]::WriteAllText($requestPath, ($request | ConvertTo-Json -Depth 12))
            $command = "Set-Location -LiteralPath '$($WorkingDirectory.Replace("'", "''"))'; [Environment]::CurrentDirectory = '$($WorkingDirectory.Replace("'", "''"))'; Import-Module '$($script:libraryPath.Replace("'", "''"))' -DisableNameChecking -ErrorAction Stop; Invoke-QuietScriptsTestWorker -RequestPath '$($requestPath.Replace("'", "''"))'"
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
        Test-Path -LiteralPath ([IO.Path]::Combine($run.Run, 'coverage.commands.json')) | Should -BeFalse -Because 'only a coverage group saves its commands'
    }

    It 'saves the commands a coverage group executed and missed, without a threshold of its own' {
        $run = Invoke-RunnerWorker "Describe 'a' { It 'runs nothing of the library' { 1 | Should -Be 1 } }`n" -CoverageCommands
        $run.Status.State | Should -BeExactly 'Success' -Because 'the threshold applies to the merged groups only'
        $commands = Get-Content -LiteralPath ([IO.Path]::Combine($run.Run, 'coverage.commands.json')) -Raw | ConvertFrom-Json
        @($commands.Executed).Count | Should -Be 0
        @($commands.Missed) | Should -BeLike ([IO.Path]::Combine('lib', 'Target.psm1') + ':1:*')
        (Get-Content -LiteralPath ([IO.Path]::Combine($run.Run, 'report.json')) -Raw | ConvertFrom-Json).Coverage | Should -BeNullOrEmpty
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

    It 'writes no JUnit report when the configuration disables it' {
        $directory = [IO.Path]::Combine($TestDrive, [guid]::NewGuid().ToString('N'))
        $null = [IO.Directory]::CreateDirectory($directory)
        $run = Invoke-RunnerWorker "Describe 'a' { It 'p' { } }`n" -NoTestResult -WorkingDirectory $directory
        $run.Status.State | Should -BeExactly 'Success'
        Test-Path -LiteralPath ([IO.Path]::Combine($run.Run, 'results.junit.xml')) | Should -Be $false
        @(Get-ChildItem -LiteralPath $directory -Force) | Should -BeNullOrEmpty -Because 'no report is written relative to the working directory'
    }

    It 'saves a readable JUnit report of a failure whose message holds control characters' {
        $run = Invoke-RunnerWorker "Describe 'a' { It 'breaks' { throw ('colored ' + [char]27 + '[31m text ' + [char]1) } }`n"
        $run.Status.State | Should -BeExactly 'Failed'
        $run.Status.Failed | Should -Be 1
        $junit = [xml](Get-Content -LiteralPath ([IO.Path]::Combine($run.Run, 'results.junit.xml')) -Raw)
        $junit.DocumentElement.failures | Should -Be '1'
    }
}

Describe 'Worker request errors' {
    It 'stops at once when the request cannot be read (<Worker>)' -ForEach @(
        @{ Worker = 'Invoke-QuietScriptsTestWorker' }
        @{ Worker = 'Invoke-QuietScriptsParallelTestWorker' }
    ) {
        $directory = [IO.Path]::Combine($TestDrive, [guid]::NewGuid().ToString('N'))
        $null = [IO.Directory]::CreateDirectory($directory)
        $pwsh = [IO.Path]::Combine($PSHOME, $(if ($IsWindows) { 'pwsh.exe' } else { 'pwsh' }))
        $missing = [IO.Path]::Combine($directory, 'missing', 'request.json')
        $command = "Set-Location -LiteralPath '$($directory.Replace("'", "''"))'; [Environment]::CurrentDirectory = '$($directory.Replace("'", "''"))'; Import-Module '$($libraryPath.Replace("'", "''"))' -DisableNameChecking -ErrorAction Stop; $Worker -RequestPath '$($missing.Replace("'", "''"))'"
        $output = & $pwsh -NoProfile -NonInteractive -Command $command 2>&1 | Out-String
        # The host wraps the error at its width, wherever that falls in the path: compare without the white space.
        ($output -replace '\s+', '') | Should -Match 'missing.request\.json'
        @(Get-ChildItem -LiteralPath $directory -Force) | Should -BeNullOrEmpty -Because 'nothing is written once the request is unreadable'
    }
}
Describe 'Invoke-QuietScriptsParallelTestWorker' {
    BeforeAll {
        $workspace = [IO.Path]::GetFullPath([IO.Path]::Combine($PSScriptRoot, '..', '..', '..', '..'))
        $script:pesterPath = & $runnerModule { param($root) (Initialize-QuietTestTools -WorkspaceRoot $root -Tool pester -Offline).PesterModulePath } $workspace
        $script:pwsh = [IO.Path]::Combine($PSHOME, $(if ($IsWindows) { 'pwsh.exe' } else { 'pwsh' }))
        # Runs the parallel worker in its own process over a fixture whose files are given as relative path => text.
        # History records earlier per-file durations in a sibling run; Filter adds plan name or tag filters; Workers is the request's worker count.
        # CoverageTarget (0 to 100) makes it a coverage run over a three-function fixture library.
        function Invoke-ParallelRunnerWorker([System.Collections.Specialized.OrderedDictionary]$Sources, [hashtable]$History = @{}, [hashtable]$Filter = @{}, [int]$Workers = 2, [double]$CoverageTarget = -1) {
            $fixture = New-RunnerFixture
            $targets = if ($CoverageTarget -ge 0) { [pscustomobject]@{ Paths = @([IO.Path]::Combine($fixture.Scripts, 'lib', 'Target.psm1')); Threshold = $CoverageTarget } }
            if ($targets) { [IO.File]::WriteAllText($targets.Paths[0], "function Get-One { 1 }`nfunction Get-Two { 2 }`nfunction Get-Three { 3 }`n") }
            [IO.File]::Delete([IO.Path]::Combine($fixture.Tests, 'unit', 'A.Tests.ps1'))
            [IO.File]::Delete([IO.Path]::Combine($fixture.Tests, 'integration', 'B.Tests.ps1'))
            foreach ($entry in $Sources.GetEnumerator()) { $null = New-QuietTestFile -Path ([IO.Path]::Combine($fixture.Tests, $entry.Key)) -Text ($entry.Value.Replace('<RUN>', $fixture.Run.Replace("'", "''"))) }
            if ($History.Count) {
                $previous = [IO.Path]::Combine($fixture.Root, 'previous')
                $null = New-QuietTestFile -Path ([IO.Path]::Combine($previous, 'durations.json')) -Text (@{ Files = @(foreach ($entry in $History.GetEnumerator()) { @{ Path = $entry.Key; Seconds = $entry.Value } }) } | ConvertTo-Json -Depth 4)
            }
            $plan = & $runnerModule { param($tests, $filter) Get-QuietScriptsTestPlan -TestsRoot $tests -Kind All @filter } $fixture.Tests $Filter
            $null = [IO.Directory]::CreateDirectory($fixture.Run)
            $temporary = [IO.Path]::Combine($fixture.Run, 'tmp')
            $configuration = & $runnerModule { param($plan, $run, $targets) New-QuietScriptsPesterConfiguration -Plan $plan -RunDirectory $run -CoverageTargets $targets } $plan $fixture.Run $targets
            $request = [ordered]@{ WorkspaceRoot = $fixture.Root; ScriptsRoot = $fixture.Scripts; RunDirectory = $fixture.Run; Seed = 4242; PesterModulePath = $pesterPath; Plan = $plan; CoverageTarget = $(if ($targets) { $CoverageTarget }); Workers = $Workers; TempDirectory = $temporary; Configuration = $configuration }
            $requestPath = [IO.Path]::Combine($fixture.Run, 'request.json')
            [IO.File]::WriteAllText($requestPath, ($request | ConvertTo-Json -Depth 12))
            $command = "Import-Module '$($libraryPath.Replace("'", "''"))' -DisableNameChecking -ErrorAction Stop; Invoke-QuietScriptsParallelTestWorker -RequestPath '$($requestPath.Replace("'", "''"))'"
            $output = & $pwsh -NoProfile -NonInteractive -Command $command 2>&1 | Out-String
            [pscustomobject]@{ Run = $fixture.Run; Output = $output; Temporary = $temporary; Probe = [IO.Path]::Combine($fixture.Root, 'probe') }
        }
        $script:read = { param([string]$Run, [string]$Name) Get-Content -LiteralPath ([IO.Path]::Combine($Run, $Name)) -Raw | ConvertFrom-Json }
        # A: two tests, split in two parts by its recorded 100 s; B: one failure; C: its worker dies (and it is the largest
        # file without a recorded duration, so it starts first); D: reads the run status once another item has finished.
        $sources = [ordered]@{
            'unit/A.Tests.ps1'        = "Describe 'a' {`n    It 'first' { [IO.File]::WriteAllText('<RUN>/../probe-temp', [IO.Path]::GetTempPath()) }`n    It 'second' { 1 | Should -Be 1 }`n}`n"
            'integration/B.Tests.ps1' = "Describe 'b' { It 'breaks' { 1 | Should -Be 2 } }`n"
            'unit/C.Tests.ps1'        = "[Environment]::Exit(3)`n" + ('#' * 4000) + "`n"
            'unit/D.Tests.ps1'        = "Describe 'd' { It 'sees the progress' {`n    `$case = ''`n    for (`$attempt = 0; `$attempt -lt 100 -and `$case -notmatch 'work item'; `$attempt++) {`n        try { `$case = [string](Get-Content -LiteralPath '<RUN>/status.json' -Raw | ConvertFrom-Json).Case } catch { }`n        Start-Sleep -Milliseconds 100`n    }`n    [IO.File]::WriteAllText('<RUN>/../probe-case', `$case)`n} }`n"
        }
        $script:main = Invoke-ParallelRunnerWorker -Sources $sources -History @{ 'unit/A.Tests.ps1' = 100 }
    }

    It 'splits a long file, runs every item in its own worker and merges report, JUnit, status and summary' {
        $report = & $read $main.Run 'report.json'
        $report.Passed | Should -Be 3
        $report.Failed | Should -BeGreaterOrEqual 2 -Because 'the failure and the worker that died both count'
        @($report.Files | ForEach-Object { [IO.Path]::GetFileName($_) }) | Should -Be @('B.Tests.ps1', 'A.Tests.ps1', 'C.Tests.ps1', 'D.Tests.ps1')
        (& $read $main.Run 'summary.json').State.State | Should -BeExactly (& $read $main.Run 'status.json').State
        $junit = [xml](Get-Content -LiteralPath ([IO.Path]::Combine($main.Run, 'results.junit.xml')) -Raw)
        @($junit.DocumentElement.testsuite | Where-Object { $_.name -like '*A.Tests.ps1' }).Count | Should -Be 2 -Because 'both parts of the split file are kept'
        @(Get-ChildItem -LiteralPath ([IO.Path]::Combine($main.Run, 'shards')) -Directory).Count | Should -Be 5
        $main.Output | Should -Match 'Parallel: 4 test file\(s\) as 5 work item\(s\) on 2 worker process\(es\), longest first'
        $main.Output | Should -Not -Match 'Worker error|Coverage:' -Because 'a run without coverage reports none and ends normally'
    }

    It 'starts the largest file without a recorded duration first' {
        $first = Get-Content -LiteralPath ([IO.Path]::Combine($main.Run, 'shards', '0000', 'request.json')) -Raw | ConvertFrom-Json
        [IO.Path]::GetFileName(@($first.Plan.Files)[0]) | Should -BeExactly 'C.Tests.ps1'
    }

    It 'prints one line per finished item, its part and its crash, and the failure details' {
        $main.Output | Should -Match 'Seed: 4242 \(replay with -Seed 4242\)'
        $main.Output | Should -Match '\[\d/5\] Failed integration/B\.Tests\.ps1: 0 passed, 1 failed, 0 skipped \(\d'
        $main.Output | Should -Match '\[\d/5\] Success unit/A\.Tests\.ps1 part 1/2: 1 passed, 0 failed, 0 skipped'
        $main.Output | Should -Match '\[\d/5\] Success unit/A\.Tests\.ps1 part 2/2: 1 passed, 0 failed, 0 skipped'
        $main.Output | Should -Match '\[\d/5\] Success unit/D\.Tests\.ps1: 1 passed, 0 failed, 0 skipped'
        $main.Output | Should -Match '\[\d/5\] Crash unit/C\.Tests\.ps1: the worker saved no report'
        $main.Output | Should -Match '\[FAILED\] b\.breaks'
    }

    It 'keeps the run status current while items finish' {
        [IO.File]::ReadAllText([IO.Path]::Combine([IO.Path]::GetDirectoryName($main.Run), 'probe-case')) | Should -Match '\A[1-4]/5 work item\(s\) finished\z'
    }

    It 'records the duration of each whole file once' {
        $durations = @((& $read $main.Run 'durations.json').Files)
        @($durations.Path | Sort-Object) | Should -Be @('integration/B.Tests.ps1', 'unit/A.Tests.ps1', 'unit/C.Tests.ps1', 'unit/D.Tests.ps1')
    }

    It 'gives the workers the run temporary directory' {
        [IO.Path]::TrimEndingDirectorySeparator([IO.File]::ReadAllText([IO.Path]::Combine([IO.Path]::GetDirectoryName($main.Run), 'probe-temp'))) | Should -BeExactly $main.Temporary
    }

    It 'splits a long file only when the run filters nothing (<Name>)' -ForEach @(
        @{ Name = 'no filter'; Filter = @{}; Items = 2 }
        @{ Name = 'test names'; Filter = @{ FullNameFilter = @('nothing.matches') }; Items = 1 }
        @{ Name = 'tags'; Filter = @{ Tag = @('nothing') }; Items = 1 }
        @{ Name = 'excluded tags'; Filter = @{ ExcludeTag = @('nothing') }; Items = 1 }
    ) {
        # Two tests on separate lines: without the filter, the recorded 100 s would split the file in two.
        $sources = [ordered]@{ 'unit/A.Tests.ps1' = "Describe 'a' {`n    It 'first' { }`n    It 'second' { }`n}`n" }
        $filtered = Invoke-ParallelRunnerWorker -Sources $sources -History @{ 'unit/A.Tests.ps1' = 100 } -Filter $Filter
        $filtered.Output | Should -Match "Parallel: 1 test file\(s\) as $Items work item\(s\)"
    }

    Context 'measuring coverage' {
        BeforeAll {
            $call = { param([string]$Function) "Describe '$Function' { It 'calls it' { Import-Module ([IO.Path]::Combine(`$env:QUIETCLI_SCRIPTS_ROOT, 'lib', 'Target.psm1')) -Force; $Function | Should -BeGreaterThan 0 } }`n" }
            # A and B weigh the same and lead; C is the smallest and joins the first group, as light and as small as the second.
            $script:measuredSources = [ordered]@{ 'unit/A.Tests.ps1' = (& $call 'Get-One'); 'unit/B.Tests.ps1' = (& $call 'Get-Two'); 'unit/C.Tests.ps1' = "Describe 'c' { It 'p' { } }`n" }
            $script:covered = Invoke-ParallelRunnerWorker -Sources $measuredSources -CoverageTarget 50
        }

        It 'runs one worker per group of files and merges the commands that any group executed' {
            $report = & $read $covered.Run 'report.json'
            $report.State | Should -BeExactly 'Success'
            $report.Passed, $report.Failed | Should -Be @(3, 0)
            @($report.Files | ForEach-Object { [IO.Path]::GetFileName($_) }) | Should -Be @('A.Tests.ps1', 'B.Tests.ps1', 'C.Tests.ps1')
            $report.Coverage.Percent, $report.Coverage.Target, $report.Coverage.Analyzed, $report.Coverage.Executed | Should -Be @(66.67, 50, 3, 2)
            $report.Coverage.Met | Should -BeTrue
            @($report.Coverage.Missed) | Should -BeLike ([IO.Path]::Combine('lib', 'Target.psm1') + ':3:*')
            (& $read $covered.Run 'status.json').State | Should -BeExactly 'Success'
            @(Get-ChildItem -LiteralPath ([IO.Path]::Combine($covered.Run, 'shards')) -Directory).Count | Should -Be 2
            $junit = [xml](Get-Content -LiteralPath ([IO.Path]::Combine($covered.Run, 'results.junit.xml')) -Raw)
            @($junit.DocumentElement.testsuite).Count | Should -Be 3 -Because 'each file keeps its suite, whatever its group'
        }

        It 'says which files each group ran and what the run covered, and records no duration' {
            $covered.Output | Should -Match 'Parallel: 3 test file\(s\) as 2 coverage group\(s\) on 2 worker process\(es\), longest first'
            $covered.Output | Should -Match '\[\d/2\] Success unit/A\.Tests\.ps1 and 1 more file\(s\): 2 passed, 0 failed, 0 skipped'
            $covered.Output | Should -Match '\[\d/2\] Success unit/B\.Tests\.ps1 and 0 more file\(s\): 1 passed, 0 failed, 0 skipped'
            $covered.Output | Should -Match 'Coverage: 66\.67 % of 3 command\(s\), target 50 %; missed lib.Target\.psm1:3:'
            Test-Path -LiteralPath ([IO.Path]::Combine($covered.Run, 'durations.json')) | Should -BeFalse -Because 'a group times its files together'
        }

        It 'fails a run whose merged coverage misses the threshold, though every test passed' {
            $missed = Invoke-ParallelRunnerWorker -Sources $measuredSources -CoverageTarget 90
            $report = & $read $missed.Run 'report.json'
            $report.Passed, $report.Failed | Should -Be @(3, 0)
            $report.Coverage.Met | Should -BeFalse
            $report.State | Should -BeExactly 'Failed'
            (& $read $missed.Run 'status.json').State | Should -BeExactly 'Failed'
        }
    }

    It 'records a crash when the work cannot be planned' {
        $sources = [ordered]@{ 'unit/A.Tests.ps1' = "Describe 'a' { It 'p' { } }`n" }
        $broken = Invoke-ParallelRunnerWorker -Sources $sources -Workers 0
        $broken.Output | Should -Match 'Worker error: .*Workers'
        (& $read $broken.Run 'status.json').State | Should -BeExactly 'Crash'
        (& $read $broken.Run 'summary.json').State.State | Should -BeExactly 'Crash'
        Test-Path -LiteralPath ([IO.Path]::Combine($broken.Run, 'report.json')) | Should -Be $false
    }
}

Describe 'Set-QuietScriptsTestTemporaryDirectory' {
    BeforeEach { $script:saved = @{ TEMP = $env:TEMP; TMP = $env:TMP; TMPDIR = $env:TMPDIR } }
    AfterEach { $env:TEMP = $saved.TEMP; $env:TMP = $saved.TMP; $env:TMPDIR = $saved.TMPDIR }

    It 'points TEMP, TMP and TMPDIR at the requested directory and creates it' {
        $directory = [IO.Path]::Combine($TestDrive, [guid]::NewGuid().ToString('N'), 'tmp')
        & $runnerModule { param($directory) Set-QuietScriptsTestTemporaryDirectory -Request @{ TempDirectory = $directory } } $directory
        $env:TEMP, $env:TMP, $env:TMPDIR | Should -Be @($directory, $directory, $directory)
        [IO.Directory]::Exists($directory) | Should -BeTrue
    }

    It 'changes nothing when the request names no directory (<Case>)' -ForEach @(
        @{ Case = 'absent'; Request = @{} }
        @{ Case = 'null'; Request = @{ TempDirectory = $null } }
        @{ Case = 'blank'; Request = @{ TempDirectory = '   ' } }
    ) {
        & $runnerModule { param($request) Set-QuietScriptsTestTemporaryDirectory -Request $request } $Request
        $env:TEMP, $env:TMP, $env:TMPDIR | Should -Be @($saved.TEMP, $saved.TMP, $saved.TMPDIR)
    }
}

Describe 'Write-QuietScriptsTestFailures' {
    BeforeAll {
        $script:lines = [Collections.Generic.List[string]]::new()
        $script:printFailures = { param($Report, [string]$Run = 'R')
            $lines.Clear()
            Mock Write-Host -ModuleName 'Invoke-ScriptsTests' { $script:lines.Add([string]$Object) }
            & $runnerModule { param($report, $run) Write-QuietScriptsTestFailures -Report $report -RunDirectory $run } $Report $Run
            , @($lines)
        }
    }

    It 'prints nothing for a run without failures' {
        (& $printFailures @{ Failed = 0; Failures = @(@{ Name = 'x' }) }).Count | Should -Be 0
    }

    It 'points at the full report when no failure record is available' {
        $printed = & $printFailures @{ Failed = 2; Failures = @() } ([IO.Path]::Combine($TestDrive, 'run'))
        $printed | Should -Be @('Failed test details (0 failure(s)):', ('No per-test error records were available. Full report: {0}' -f [IO.Path]::Combine($TestDrive, 'run', 'report.json')))
    }

    It 'prints the name, file, message and stack trace of each failure' {
        $printed = & $printFailures @{ Failed = 2; Failures = @(@{ Name = 'a.one'; File = 'A.Tests.ps1'; Message = 'boom'; StackTrace = 'at line 3' }, @{ Name = 'a.two'; File = 'A.Tests.ps1'; Message = 'bang'; StackTrace = 'at line 4' }) }
        $printed | Should -Be @('Failed test details (2 failure(s)):', '[FAILED] a.one', '  File: A.Tests.ps1', '  Message: boom', '  Stack trace:', 'at line 3', '[FAILED] a.two', '  File: A.Tests.ps1', '  Message: bang', '  Stack trace:', 'at line 4')
    }

    It 'prints only the name of a failure whose details are blank' {
        $printed = & $printFailures @{ Failed = 1; Failures = @{ Name = 'a.bare'; File = ' '; Message = ''; StackTrace = $null } }
        $printed | Should -Be @('Failed test details (1 failure(s)):', '[FAILED] a.bare')
    }
}
Describe 'Scripts test workers in process' {
    BeforeAll {
        # Pester, the shard runner and the report builders are doubles here: the child-process tests above run them for real,
        # and a second Pester run or a global Pester import would disturb the run that executes this file.
        function Invoke-WorkerInProcess([string]$Worker, [hashtable]$Request, [hashtable]$Doubles) {
            $fixture = New-RunnerFixture
            $null = [IO.Directory]::CreateDirectory($fixture.Run)
            $plan = & $script:runnerModule { param($tests) Get-QuietScriptsTestPlan -TestsRoot $tests -Kind All } $fixture.Tests
            $full = [ordered]@{ WorkspaceRoot = $fixture.Root; ScriptsRoot = $fixture.Scripts; RunDirectory = $fixture.Run; Seed = 77; PesterModulePath = 'fixture/Pester.psd1'; Plan = $plan; CoverageTarget = $null; Workers = 2; Configuration = @{ Run = @{ Path = @($plan.Files) }; TestResult = @{ Enabled = $true; OutputPath = [IO.Path]::Combine($fixture.Run, 'results.junit.xml') } } }
            foreach ($key in $Request.Keys) { $full[$key] = $Request[$key] }
            $requestPath = [IO.Path]::Combine($fixture.Run, 'request.json')
            [IO.File]::WriteAllText($requestPath, ($full | ConvertTo-Json -Depth 12))
            $script:hostLines = [Collections.Generic.List[string]]::new()
            $all = @{ 'Write-Host' = { param($Object) $script:hostLines.Add([string]$Object) } }
            foreach ($key in $Doubles.Keys) { $all[$key] = $Doubles[$key] }
            $saved = @{ Rendering = $PSStyle.OutputRendering; Seed = $env:QUIETCLI_TEST_SEED; Scripts = $env:QUIETCLI_SCRIPTS_ROOT; Workspace = $env:QUIETCLI_WORKSPACE_ROOT }
            try {
                Use-QuietTestFunctionDouble -Module $script:runnerModule -Doubles $all -Action {
                    & $script:runnerModule { param($Name, $Path) & $Name -RequestPath $Path } $Worker $requestPath
                }
            } finally {
                $PSStyle.OutputRendering = $saved.Rendering; $env:QUIETCLI_TEST_SEED = $saved.Seed; $env:QUIETCLI_SCRIPTS_ROOT = $saved.Scripts; $env:QUIETCLI_WORKSPACE_ROOT = $saved.Workspace
            }
            $read = { param($Name) $path = [IO.Path]::Combine($fixture.Run, $Name); if ([IO.File]::Exists($path)) { Get-Content -LiteralPath $path -Raw | ConvertFrom-Json } }
            [pscustomobject]@{ Run = $fixture.Run; Plan = $plan; Lines = @($script:hostLines); Status = & $read 'status.json'; Summary = & $read 'summary.json'; Report = & $read 'report.json'; Commands = & $read 'coverage.commands.json'; Durations = & $read 'durations.json' }
        }
        $script:report = { param([string]$State = 'Success', [int]$Passed = 2, [int]$Failed = 0) [ordered]@{ State = $State; Passed = $Passed; Failed = $Failed; Skipped = 0; Failures = @(if ($Failed) { @{ Name = 'a.broken'; File = 'A.Tests.ps1'; Message = 'boom'; StackTrace = '' } }) } }
    }

    Context 'single worker' {
        BeforeEach {
            $script:pesterVersion = '6.3.0'
            $script:junitPath = $null
            $script:pesterSeen = $null
            $script:single = @{
                'Import-Module' = { param($Name, [switch]$Force, [switch]$Global, [switch]$DisableNameChecking) $script:importedPester = $Name }
                'Get-Module' = { param($Name, [switch]$All) [pscustomobject]@{ Version = [version]$script:pesterVersion } }
                'Get-Command' = { param($Name) { param($Configuration) $script:pesterSeen = $Configuration; [pscustomobject]@{ Result = 'Passed' } } }
                'Protect-QuietScriptsTestResult' = { param($Result) $Result }
                'Export-JUnitReport' = { param($Result, $Path) $script:junitPath = $Path }
                'ConvertTo-QuietScriptsCoverageCommands' = { param($Result, $ScriptsRoot) [ordered]@{ Executed = @('lib/Target.psm1:1'); Missed = @() } }
                'ConvertTo-QuietScriptsTestReport' = { param($Result, $Plan, $Seed, $CoverageTarget) & $script:report 'Failed' 1 1 }
            }
        }

        It 'runs the pinned Pester, exports JUnit and the group commands, and saves report, status and summary' {
            $run = Invoke-WorkerInProcess 'Invoke-QuietScriptsTestWorker' @{ CoverageCommands = $true } $single
            $script:importedPester | Should -BeExactly 'fixture/Pester.psd1'
            $script:pesterSeen.TestResult.Enabled.Value | Should -BeFalse -Because 'the worker writes the JUnit report itself'
            $script:junitPath | Should -BeExactly ([IO.Path]::Combine($run.Run, 'results.junit.xml'))
            $run.Commands.Executed | Should -Be @('lib/Target.psm1:1')
            $run.Report.Failed | Should -Be 1
            $run.Status.State | Should -BeExactly 'Failed'
            $run.Summary.State.State | Should -BeExactly 'Failed'
            $run.Lines | Should -Contain 'Seed: 77 (replay with -Seed 77)'
            $run.Lines | Should -Contain '[FAILED] a.broken'
        }

        It 'writes no JUnit report or commands when neither is requested' {
            $run = Invoke-WorkerInProcess 'Invoke-QuietScriptsTestWorker' @{ Configuration = @{ Run = @{ Path = @('x') }; TestResult = @{ Enabled = $false } } } $single
            $script:junitPath | Should -BeNullOrEmpty
            $run.Commands | Should -BeNullOrEmpty
            $run.Report | Should -Not -BeNullOrEmpty
        }

        It 'records a crash when another Pester is loaded' {
            $script:pesterVersion = '5.7.1'
            $run = Invoke-WorkerInProcess 'Invoke-QuietScriptsTestWorker' @{} $single
            $run.Status.State | Should -BeExactly 'Crash'
            $run.Status.Error | Should -BeExactly 'ScriptsTestPesterVersionMismatch'
            $run.Lines | Should -Contain 'Worker error: ScriptsTestPesterVersionMismatch'
            $run.Report | Should -BeNullOrEmpty
        }
    }

    Context 'parallel worker' {
        BeforeEach {
            $script:shardRequests = @()
            $script:parallel = @{
                'Read-QuietScriptsTestDurations' = { param($ReportRoot) @{} }
                'Invoke-QuietScriptsTestShards' = { param($Request, $Items, $ThrottleLimit, $ModulePath, $OnShard)
                    $script:shardRequests += @([pscustomobject]@{ Items = @($Items); ModulePath = $ModulePath })
                    $shards = @(for ($index = 0; $index -lt $Items.Count; $index++) {
                        $item = $Items[$index]
                        $file = if ($item.Files) { @($item.Files)[0] } else { $item.File }
                        $result = if ($index -eq 0) { & $script:report 'Success' 2 0 } else { $null }
                        [pscustomobject]@{ File = $file; Item = $item; Report = $result; Error = $(if ($null -eq $result) { 'worker exited with 3' }); Seconds = 1.25 }
                    })
                    $done = 0
                    foreach ($shard in $shards) { $done++; & $OnShard $shard $done $shards.Count }
                    $shards
                }
                'Merge-QuietScriptsTestShardReports' = { param($Plan, $Seed, $Shards) & $script:report 'Failed' 2 1 }
                'Merge-QuietScriptsCoverageGroupReports' = { param($Plan, $Seed, $Groups, $Shards, $CoverageTarget) $merged = & $script:report 'Success' 2 0; $merged['Coverage'] = @{ Percent = 100 }; $merged }
                'Merge-QuietScriptsJUnitDocuments' = { param($Shards) [xml]'<testsuites />' }
                'Format-QuietScriptsCoverageSummary' = { param($Coverage) 'Coverage: fixture' }
            }
        }

        It 'reports each finished work item and a crashed one, then saves the merged results and durations' {
            $run = Invoke-WorkerInProcess 'Invoke-QuietScriptsParallelTestWorker' @{} $parallel
            $script:shardRequests[0].ModulePath | Should -BeExactly $script:libraryPath
            $run.Lines | Should -Contain 'Parallel: 2 test file(s) as 2 work item(s) on 2 worker process(es), longest first'
            @($run.Lines | Where-Object { $_ -match '^\[1/2\] Success .*: 2 passed, 0 failed, 0 skipped \(1[.,]3 s\)$' }).Count | Should -Be 1
            @($run.Lines | Where-Object { $_ -match '^\[2/2\] Crash .*: worker exited with 3' }).Count | Should -Be 1
            $run.Report.State | Should -BeExactly 'Failed'
            $run.Status.State | Should -BeExactly 'Failed'
            @($run.Durations.Files).Count | Should -Be 2
            [IO.File]::Exists([IO.Path]::Combine($run.Run, 'results.junit.xml')) | Should -BeTrue
        }

        It 'runs coverage groups, prints the coverage and records no duration' {
            $run = Invoke-WorkerInProcess 'Invoke-QuietScriptsParallelTestWorker' @{ CoverageTarget = 100 } $parallel
            $run.Lines | Should -Contain 'Parallel: 2 test file(s) as 2 coverage group(s) on 2 worker process(es), longest first'
            @($run.Lines | Where-Object { $_ -match ' and 0 more file\(s\): 2 passed' }).Count | Should -Be 1
            $run.Lines[-1] | Should -BeExactly 'Coverage: fixture'
            $run.Durations | Should -BeNullOrEmpty
            $run.Status.State | Should -BeExactly 'Success'
        }

        It 'names each part of a split test file' {
            $parallel['Get-QuietScriptsTestShardPlan'] = { param($Files, $TestsRoot, $Durations, $Sizes, $TestLines, $Workers, [switch]$NoSplit)
                @(1, 2 | ForEach-Object { [pscustomobject]@{ File = $Files[0]; Part = $_; Parts = 2; Seconds = 1 } }) }
            $run = Invoke-WorkerInProcess 'Invoke-QuietScriptsParallelTestWorker' @{} $parallel
            @($run.Lines | Where-Object { $_ -match ' part 1/2: 2 passed' }).Count | Should -Be 1
            @($run.Lines | Where-Object { $_ -match ' part 2/2: worker exited' }).Count | Should -Be 1
        }

        It 'records a crash when the shard runner fails' {
            $parallel['Invoke-QuietScriptsTestShards'] = { param($Request, $Items, $ThrottleLimit, $ModulePath, $OnShard) throw 'FixtureShardsFailed' }
            $run = Invoke-WorkerInProcess 'Invoke-QuietScriptsParallelTestWorker' @{} $parallel
            $run.Status.State | Should -BeExactly 'Crash'
            $run.Lines | Should -Contain 'Worker error: FixtureShardsFailed'
        }
    }
}
