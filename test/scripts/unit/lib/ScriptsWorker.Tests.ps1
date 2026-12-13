#requires -Version 7.6
BeforeAll {
    Import-Module ([IO.Path]::Combine($PSScriptRoot,'..','..','support','TestWorkspace.psm1')) -DisableNameChecking -ErrorAction Stop
    $null=Import-QuietTestLibrary -Name 'ScriptsWorker'
    # A worker module in the test drive, so the real hidden pwsh worker runs a known function; the quote checks path escaping.
    $script:workerModule=New-QuietTestFile ([IO.Path]::Combine($TestDrive,"worker's lib",'Fake.Worker.psm1')) @'
function Invoke-FakeWorker {
    param([string]$RequestPath)
    $request=Get-Content -LiteralPath $RequestPath -Raw|ConvertFrom-Json
    if($request.Mode -eq 'sleep'){Start-Sleep -Seconds 120}
    if($request.Mode -eq 'crash'){exit 3}
    [Console]::Out.WriteLine('é worker output')
    Set-Content -LiteralPath ([IO.Path]::Combine($request.Run,'summary.json')) -Encoding utf8 -Value '{"State":{"State":"Success","Passed":2,"Failed":0}}'
}
Export-ModuleMember -Function Invoke-FakeWorker
'@
    $script:newRun={
        param([string]$Mode)
        $run=[IO.Path]::Combine($TestDrive,"run '$Mode' "+[guid]::NewGuid().ToString('N'))
        [void][IO.Directory]::CreateDirectory($run)
        $request=[IO.Path]::Combine($run,'request.json')
        @{Mode=$Mode;Run=$run}|ConvertTo-Json|Set-Content -LiteralPath $request -Encoding utf8
        [pscustomobject]@{Run=$run;Request=$request}
    }
}

Describe 'Invoke-QuietScriptsSupervisedWorker' {
    It 'runs the worker function in a hidden UTF-8 pwsh and returns its saved summary' {
        $fixture=& $script:newRun 'success'
        $summary=Invoke-QuietScriptsSupervisedWorker -ModulePath $script:workerModule -WorkerFunction 'Invoke-FakeWorker' -RequestPath $fixture.Request -RunDirectory $fixture.Run -WorkspaceRoot $TestDrive -Headless -TimeoutSeconds 120
        $summary.State.State|Should -BeExactly 'Success'
        $summary.State.Passed|Should -Be 2
        [IO.File]::ReadAllText([IO.Path]::Combine($fixture.Run,'worker.stdout.log'),[Text.UTF8Encoding]::new($false,$true))|Should -Match 'é worker output'
        Test-Path -LiteralPath ([IO.Path]::Combine($fixture.Run,'monitor.stderr.log'))|Should -BeFalse -Because 'a headless run opens no monitor'
    }

    It 'records a crash when the worker exits without a summary' {
        $fixture=& $script:newRun 'crash'
        $summary=Invoke-QuietScriptsSupervisedWorker -ModulePath $script:workerModule -WorkerFunction 'Invoke-FakeWorker' -RequestPath $fixture.Request -RunDirectory $fixture.Run -WorkspaceRoot $TestDrive -Headless -TimeoutSeconds 120
        $summary.State.State|Should -BeExactly 'Crash'
    }

    It 'terminates a worker past its deadline' {
        $fixture=& $script:newRun 'sleep'
        $summary=Invoke-QuietScriptsSupervisedWorker -ModulePath $script:workerModule -WorkerFunction 'Invoke-FakeWorker' -RequestPath $fixture.Request -RunDirectory $fixture.Run -WorkspaceRoot $TestDrive -Headless -TimeoutSeconds 3
        $summary.State.State|Should -BeExactly 'Timeout'
    }

    It 'rejects a worker function name that could inject code: <Name>' -ForEach @(@{Name='Invoke-Fake;Remove-Item x'},@{Name='1Invoke'},@{Name='Invoke Fake'}) {
        $fixture=& $script:newRun 'success'
        {Invoke-QuietScriptsSupervisedWorker -ModulePath $script:workerModule -WorkerFunction $Name -RequestPath $fixture.Request -RunDirectory $fixture.Run -WorkspaceRoot $TestDrive -Headless -TimeoutSeconds 5}|Should -Throw
    }
}
