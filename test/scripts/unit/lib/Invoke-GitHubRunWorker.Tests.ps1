#requires -Version 7.6
BeforeAll {
    Import-Module ([IO.Path]::Combine($PSScriptRoot, '..', '..', 'support', 'TestWorkspace.psm1')) -DisableNameChecking -ErrorAction Stop
    $workerModule = Import-QuietTestLibrary -Name 'Invoke-GitHubRunWorker'
    $script:libraryPath = $workerModule.Path
    $script:workspace = [IO.Path]::GetFullPath([IO.Path]::Combine($PSScriptRoot, '..', '..', '..', '..'))
    $script:pwsh = [IO.Path]::Combine($PSHOME, $(if ($IsWindows) { 'pwsh.exe' } else { 'pwsh' }))
    # The worker exits the process on a non-success outcome, so each scenario runs in its own pwsh. An alias in the
    # module scope replaces the gh process runner, as a Pester mock would: aliases resolve before functions.
    $script:driver = @'
param([string]$LibraryPath, [string]$ScenarioPath, [string]$RunDirectory, [string]$WorkspaceRoot, [switch]$Preview)
$module = Import-Module $LibraryPath -PassThru -DisableNameChecking -ErrorAction Stop
& $module {
    param($scenarioPath)
    $library = Split-Path $ExecutionContext.SessionState.Module.Path -Parent
    Import-Module ([IO.Path]::Combine($library, 'Common.psm1')) -DisableNameChecking -ErrorAction Stop
    $script:FakeScenario = Get-Content -LiteralPath $scenarioPath -Raw | ConvertFrom-Json -AsHashtable
    $script:FakeCalls = [Collections.Generic.List[string]]::new()
    $script:FakeScenarioPath = $scenarioPath
    function script:Invoke-FakeGitHubProcess {
        param([string]$FilePath, [string[]]$ArgumentList, [int]$TimeoutSeconds, $State, [scriptblock]$OnOutput)
        $script:FakeCalls.Add("$FilePath $($ArgumentList -join ' ') timeout=$TimeoutSeconds")
        [IO.File]::WriteAllLines($script:FakeScenarioPath + '.calls', $script:FakeCalls)
        $key = if ($ArgumentList[1] -like '*/jobs*') { 'Jobs' } else { 'Run' }
        $queue = [Collections.Generic.List[object]]@($script:FakeScenario[$key])
        $response = $queue[0]
        if ($queue.Count -gt 1) { $queue.RemoveAt(0); $script:FakeScenario[$key] = $queue.ToArray() }
        if ($response -ceq 'FAIL') { return [pscustomobject]@{ Outcome = 'Failure' } }
        $text = if ($response -ceq 'HUGE') { 'x' * 140000 } else { $response | ConvertTo-Json -Depth 6 -Compress }
        & $OnOutput ([pscustomobject]@{ Stream = 'stderr'; Text = 'progress noise' }) $State
        & $OnOutput ([pscustomobject]@{ Stream = 'stdout'; Text = $text }) $State
        [pscustomobject]@{ Outcome = 'Success' }
    }
    Set-Alias -Name Invoke-CiProcess -Value Invoke-FakeGitHubProcess -Scope Script
} $ScenarioPath
Invoke-QuietScriptInvokeGitHubRunWorker -RunId 4711 -Repository 'owner/repo' -WorkspaceRoot $WorkspaceRoot -RunDirectory $RunDirectory -WhatIf:$Preview
'@
    function Invoke-WorkerScenario($Scenario, [switch]$Preview) {
        $root = [IO.Path]::Combine($TestDrive, [guid]::NewGuid().ToString('N'))
        $run = [IO.Path]::Combine($root, 'run')
        $null = [IO.Directory]::CreateDirectory($run)
        $scenarioPath = [IO.Path]::Combine($root, 'scenario.json')
        [IO.File]::WriteAllText($scenarioPath, ($Scenario | ConvertTo-Json -Depth 8))
        $driverPath = [IO.Path]::Combine($root, 'driver.ps1')
        [IO.File]::WriteAllText($driverPath, $script:driver)
        $arguments = @('-NoProfile', '-NonInteractive', '-File', $driverPath, '-LibraryPath', $script:libraryPath, '-ScenarioPath', $scenarioPath, '-RunDirectory', $run, '-WorkspaceRoot', $script:workspace)
        if ($Preview) { $arguments += '-Preview' }
        $output = & $script:pwsh @arguments 2>&1 | Out-String
        $read = { param($name) $path = [IO.Path]::Combine($run, $name); if ([IO.File]::Exists($path)) { Get-Content -LiteralPath $path -Raw | ConvertFrom-Json } }
        [pscustomobject]@{
            ExitCode = $LASTEXITCODE; Output = $output; Run = $run
            Status = & $read 'status.json'; Summary = & $read 'summary.json'; Jobs = & $read 'jobs.json'
            Calls = @(if ([IO.File]::Exists($scenarioPath + '.calls')) { [IO.File]::ReadAllLines($scenarioPath + '.calls') })
        }
    }
    $script:jobs = @(
        @{ id = 11; name = 'Windows x64'; status = 'completed'; conclusion = 'success'; started_at = '2026-01-01T00:00:00Z'; completed_at = '2026-01-01T00:05:00Z'; runner_name = 'r1' }
        @{ id = 12; name = 'Linux arm64'; status = 'in_progress'; conclusion = $null; started_at = '2026-01-01T00:00:00Z'; completed_at = $null; runner_name = 'r2' }
    )
}

Describe 'Invoke-QuietScriptInvokeGitHubRunWorker' {
    It 'records a successful run with its jobs and exits cleanly' {
        $result = Invoke-WorkerScenario @{ Run = @(@{ status = 'completed'; conclusion = 'success'; head_sha = 'abc123' }); Jobs = @(, $jobs) }
        $result.ExitCode | Should -Be 0 -Because $result.Output
        $result.Status.State | Should -BeExactly 'Success'
        $result.Status.RunId | Should -Be 4711
        $result.Status.Revision | Should -BeExactly 'abc123'
        $result.Status.Case | Should -BeExactly 'Run 4711 | completed | heartbeat; individual test counts remain unknown'
        $result.Status.FinishedUtc | Should -Not -BeNullOrEmpty
        $result.Status.Error | Should -BeNullOrEmpty
        @($result.Status.Runs.Platform) | Should -Be @('Windows x64', 'Linux arm64')
        @($result.Status.Runs.State) | Should -Be @('success', 'in_progress')
        @($result.Status.Runs.Identity) | Should -Be @('11', '12')
        @($result.Status.Runs.Runner) | Should -Be @('r1', 'r2')
        $result.Summary.State.State | Should -BeExactly 'Success'
        @($result.Jobs).Count | Should -Be 2
        $result.Calls | Should -Be @(
            "gh api repos/owner/repo/actions/runs/4711 --jq {status,conclusion,html_url,head_sha,run_started_at} timeout=45"
            "gh api repos/owner/repo/actions/runs/4711/jobs?per_page=100 --jq .jobs | map({id,name,status,conclusion,started_at,completed_at,runner_name}) timeout=45"
        )
    }

    It 'maps the <Conclusion> conclusion to <State> and exits with 1' -ForEach @(
        @{ Conclusion = 'failure'; State = 'Failed' }
        @{ Conclusion = 'cancelled'; State = 'Cancelled' }
        @{ Conclusion = 'timed_out'; State = 'Timeout' }
        @{ Conclusion = 'action_required'; State = 'Failed' }
    ) {
        $result = Invoke-WorkerScenario @{ Run = @(@{ status = 'completed'; conclusion = $Conclusion; head_sha = 'abc' }); Jobs = @(, @()) }
        $result.ExitCode | Should -Be 1
        $result.Status.State | Should -BeExactly $State
        $result.Summary.State.State | Should -BeExactly $State
    }

    It 'saves a heartbeat while the run is active, then its terminal state' {
        $result = Invoke-WorkerScenario @{ Run = @(@{ status = 'in_progress'; conclusion = $null; head_sha = 'abc' }, @{ status = 'completed'; conclusion = 'success'; head_sha = 'abc' }); Jobs = @(, $jobs) }
        $result.ExitCode | Should -Be 0 -Because $result.Output
        @($result.Calls | Where-Object { $_ -like '*runs/4711 --jq*' }).Count | Should -Be 2
        $result.Status.State | Should -BeExactly 'Success'
    }

    It 'records a crash when GitHub <Case>' -ForEach @(
        @{ Case = 'cannot be queried'; Run = 'FAIL'; Error = 'GitHubStatusUnavailable' }
        @{ Case = 'returns an oversized status'; Run = 'HUGE'; Error = 'RemoteStatusTooLarge' }
    ) {
        $result = Invoke-WorkerScenario @{ Run = @($Run); Jobs = @(, @()) }
        $result.ExitCode | Should -Be 1
        $result.Status.State | Should -BeExactly 'Crash'
        $result.Status.Error | Should -BeExactly $Error
        $result.Summary.State.Error | Should -BeExactly $Error
        $result.Status.FinishedUtc | Should -Not -BeNullOrEmpty
    }

    It 'previews without querying GitHub or writing reports' {
        $result = Invoke-WorkerScenario @{ Run = @(@{ status = 'completed'; conclusion = 'success' }); Jobs = @(, @()) } -Preview
        $result.ExitCode | Should -Be 0
        $result.Calls.Count | Should -Be 0
        @(Get-ChildItem -LiteralPath $result.Run).Count | Should -Be 0
        $result.Output | Should -Match 'What if: Performing the operation "Execute automation: Invoke-GitHubRunWorker"'
    }
}
