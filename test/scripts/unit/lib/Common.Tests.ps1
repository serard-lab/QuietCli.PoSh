#requires -Version 7.6
BeforeAll {
    Import-Module ([IO.Path]::Combine($PSScriptRoot,'..','..','support','TestWorkspace.psm1')) -DisableNameChecking -ErrorAction Stop
    $commonModule = Import-QuietTestLibrary -Name 'Common'
    $script:pwshPath = (Get-Command pwsh -CommandType Application | Select-Object -First 1).Source
}

Describe 'ConvertTo-QuietByteCount' {
    It 'parses plain bytes and decimal and binary units' {
        (& $commonModule { ConvertTo-QuietByteCount '750' }) | Should -Be 750
        (& $commonModule { ConvertTo-QuietByteCount '500KB' }) | Should -Be 500000
        (& $commonModule { ConvertTo-QuietByteCount '2 GB' }) | Should -Be 2000000000
        (& $commonModule { ConvertTo-QuietByteCount '1 MiB' }) | Should -Be 1048576
        (& $commonModule { ConvertTo-QuietByteCount '2GiB' }) | Should -Be 2147483648
        (& $commonModule { ConvertTo-QuietByteCount '1.5KiB' }) | Should -Be 1536
        (& $commonModule { ConvertTo-QuietByteCount '1TB' }) | Should -Be 1000000000000
        (& $commonModule { ConvertTo-QuietByteCount '0' }) | Should -Be 0
    }

    It 'is case-insensitive and ignores surrounding whitespace' {
        (& $commonModule { ConvertTo-QuietByteCount '  1mib ' }) | Should -Be 1048576
    }

    It 'rejects <Size>' -ForEach @(
        @{Size='10 XB'}
        @{Size='-1'}
        @{Size='   '}
        @{Size='1 KB extra'}
        @{Size='abc'}
        @{Size='5XB'}
    ) {
        { & $commonModule { param($s) ConvertTo-QuietByteCount $s } $Size } | Should -Throw '*QuietByteCountInvalid*'
    }

    It 'names the rejected value exactly' {
        { & $commonModule { ConvertTo-QuietByteCount '-5' } } | Should -Throw -ExpectedMessage 'QuietByteCountInvalid: -5'
    }

    It 'rejects an empty value at binding' {
        { & $commonModule { ConvertTo-QuietByteCount '' } } | Should -Throw
    }
}

Describe 'Resolve-QuietVirtEngine' {
    BeforeEach {
        $script:root = [IO.Path]::Combine($TestDrive,'engine-'+[guid]::NewGuid().ToString('N'))
        [void][IO.Directory]::CreateDirectory($script:root)
        $script:installed = @()
        Mock Get-Command -ModuleName 'Common' {
            if ($Name -in $script:installed) { [pscustomobject]@{Name=$Name} }
        }
    }

    It 'returns an explicit engine in lower case without checking installation' {
        (& $commonModule { param($r) Resolve-QuietVirtEngine -ContainerRuntime 'DOCKER' -WorkspaceRoot $r } $script:root) | Should -BeExactly 'docker'
    }

    It 'requires an explicitly selected engine to be installed when Available is set' {
        { & $commonModule { param($r) Resolve-QuietVirtEngine -ContainerRuntime 'podman' -Available -WorkspaceRoot $r } $script:root } |
            Should -Throw '*QuietVirtEngineUnavailable: podman*'
    }

    It 'uses the checkout dotenv key before application discovery' {
        [IO.File]::WriteAllText([IO.Path]::Combine($script:root,'.env'),"QUIET_CONTAINER_RUNTIME=docker`n")
        $script:installed = @('podman','docker')
        (& $commonModule { param($r) Resolve-QuietVirtEngine -WorkspaceRoot $r } $script:root) | Should -BeExactly 'docker'
    }

    It 'rejects a dotenv engine that is neither podman nor docker' {
        [IO.File]::WriteAllText([IO.Path]::Combine($script:root,'.env'),"QUIET_CONTAINER_RUNTIME=nerdctl`n")
        { & $commonModule { param($r) Resolve-QuietVirtEngine -WorkspaceRoot $r } $script:root } | Should -Throw '*QuietVirtEngineConfigurationInvalid*'
    }

    It 'discovers Podman before Docker when nothing is configured' {
        $script:installed = @('docker','podman')
        (& $commonModule { param($r) Resolve-QuietVirtEngine -WorkspaceRoot $r } $script:root) | Should -BeExactly 'podman'

        $script:installed = @('docker')
        (& $commonModule { param($r) Resolve-QuietVirtEngine -WorkspaceRoot $r } $script:root) | Should -BeExactly 'docker'
    }

    It 'fails explicitly when no engine is installed' {
        $script:installed = @()
        { & $commonModule { param($r) Resolve-QuietVirtEngine -WorkspaceRoot $r } $script:root } | Should -Throw '*QuietVirtEngineUnavailable*'
    }
}

Describe 'Wait-WorkspaceWorker' {
    BeforeEach {
        $script:run = [IO.Path]::Combine($TestDrive,'run-'+[guid]::NewGuid().ToString('N'))
        [void][IO.Directory]::CreateDirectory($script:run)
    }

    It 'saves a crash summary when the worker exits without a complete report' {
        $worker = Start-Process -FilePath $script:pwshPath -ArgumentList @('-NoProfile','-Command','exit 0') -PassThru -WindowStyle Hidden
        $summary = & $commonModule { param($w,$r,$root) Wait-WorkspaceWorker -Worker $w -RunDirectory $r -WorkspaceRoot $root -Runner $script:pwshPath -TimeoutSeconds 60 } $worker $script:run $TestDrive

        $summary.State.State | Should -BeExactly 'Crash'
        Test-Path -LiteralPath ([IO.Path]::Combine($script:run,'summary.json')) | Should -BeTrue
        (Get-Content -LiteralPath ([IO.Path]::Combine($script:run,'status.json')) -Raw | ConvertFrom-Json).Case | Should -BeExactly 'Worker terminated without a complete report'
    }

    It 'returns the summary the worker saved before it exited' {
        Set-Content -LiteralPath ([IO.Path]::Combine($script:run,'summary.json')) -Encoding utf8 -Value '{"State":{"State":"Success","Passed":3,"Failed":0}}'
        $worker = Start-Process -FilePath $script:pwshPath -ArgumentList @('-NoProfile','-Command','exit 0') -PassThru -WindowStyle Hidden
        $summary = & $commonModule { param($w,$r,$root) Wait-WorkspaceWorker -Worker $w -RunDirectory $r -WorkspaceRoot $root -Runner $script:pwshPath -TimeoutSeconds 60 } $worker $script:run $TestDrive

        $summary.State.State | Should -BeExactly 'Success'
        $summary.State.Passed | Should -Be 3
    }

    It 'kills a worker that outlives its deadline and records a timeout' {
        $worker = Start-Process -FilePath $script:pwshPath -ArgumentList @('-NoProfile','-Command','Start-Sleep -Seconds 120') -PassThru -WindowStyle Hidden
        $summary = & $commonModule { param($w,$r,$root) Wait-WorkspaceWorker -Worker $w -RunDirectory $r -WorkspaceRoot $root -Runner $script:pwshPath -TimeoutSeconds 2 } $worker $script:run $TestDrive

        $summary.State.State | Should -BeExactly 'Timeout'
        $worker.HasExited | Should -BeTrue
    }
}

Describe 'Write-WorkspaceFailureDiagnostics' {
    It 'prints the terminal state and at most eight failing cases with their count' {
        $cases = 1..10 | ForEach-Object { [pscustomobject]@{Name="case $_";State='Failed';Error='boom'} }
        $summary = [pscustomobject]@{State=[pscustomobject]@{Project='P';Platform='linux';State='Failed';Passed=0;Failed=10;Error='x'};Suites=@([pscustomobject]@{Cases=$cases})}

        $lines = @(& $commonModule { param($s,$r) Write-WorkspaceFailureDiagnostics -Summary $s -RunDirectory $r } $summary $TestDrive 6>&1 | ForEach-Object { "$($_.MessageData)" })
        ($lines | Where-Object { $_ -like 'CI terminal state:*' }).Count | Should -Be 1
        @($lines | Where-Object { $_ -like 'CI failed case:*' }).Count | Should -Be 8
        ($lines | Where-Object { $_ -like 'CI reports:*' }) | Should -Match 'failed cases shown: 8/10'
    }

    It 'truncates an oversized case message to 2048 characters' {
        $huge = 'x' * 5000
        $summary = [pscustomobject]@{State=[pscustomobject]@{Project='P';Platform='linux';State='Failed';Passed=0;Failed=1;Error='x'};Suites=@([pscustomobject]@{Cases=@([pscustomobject]@{Name='big';State='Failed';Error=$huge})})}

        $lines = @(& $commonModule { param($s,$r) Write-WorkspaceFailureDiagnostics -Summary $s -RunDirectory $r } $summary $TestDrive 6>&1 | ForEach-Object { "$($_.MessageData)" })
        $caseLine = $lines | Where-Object { $_ -like 'CI failed case:*' }
        $caseLine.Length | Should -BeLessThan 2200
        $caseLine | Should -Match '…$'
    }

    It 'prints no case lines when every case passed' {
        $summary = [pscustomobject]@{State=[pscustomobject]@{Project='P';Platform='linux';State='Success';Passed=2;Failed=0;Error=$null};Suites=@([pscustomobject]@{Cases=@([pscustomobject]@{Name='ok';State='Passed';Error=$null})})}
        $lines = @(& $commonModule { param($s,$r) Write-WorkspaceFailureDiagnostics -Summary $s -RunDirectory $r } $summary $TestDrive 6>&1 | ForEach-Object { "$($_.MessageData)" })
        @($lines | Where-Object { $_ -like 'CI failed case:*' }).Count | Should -Be 0
        ($lines | Where-Object { $_ -like 'CI reports:*' }) | Should -Match 'failed cases shown: 0/0'
    }
}

Describe 'Stop-WorkspaceWorker' {
    It 'refuses cancellation of a worker that is not on Windows' -Skip:$IsWindows {
        { & $commonModule { Stop-WorkspaceWorker -WorkspaceRoot $TestDrive -RunDirectory $TestDrive } } | Should -Throw '*WorkspaceWorkerCancellationRequiresWindows*'
    }

    It 'leaves a run that already finished untouched' -Skip:(-not $IsWindows) {
        $run = [IO.Path]::Combine($TestDrive,'finished-'+[guid]::NewGuid().ToString('N'))
        [void][IO.Directory]::CreateDirectory($run)
        Set-Content -LiteralPath ([IO.Path]::Combine($run,'status.json')) -Encoding utf8 -Value '{"State":"Success","Workspace":"x","ProcessId":1,"StartedUtc":"2026-12-12T00:00:00Z"}'

        $result = & $commonModule { param($r,$d) Stop-WorkspaceWorker -WorkspaceRoot $r -RunDirectory $d } $TestDrive $run
        $result.State | Should -BeExactly 'Success'
        $result.Stopped | Should -BeFalse
        Test-Path -LiteralPath ([IO.Path]::Combine($run,'summary.json')) | Should -BeFalse
    }

    It 'refuses a running worker that belongs to another workspace' -Skip:(-not $IsWindows) {
        $run = [IO.Path]::Combine($TestDrive,'foreign-'+[guid]::NewGuid().ToString('N'))
        [void][IO.Directory]::CreateDirectory($run)
        Set-Content -LiteralPath ([IO.Path]::Combine($run,'status.json')) -Encoding utf8 -Value ('{"State":"Running","Workspace":"'+$TestDrive.Replace('\','\\')+'\\elsewhere","ProcessId":1,"StartedUtc":"2026-12-12T00:00:00Z"}')

        { & $commonModule { param($r,$d) Stop-WorkspaceWorker -WorkspaceRoot $r -RunDirectory $d } $TestDrive $run } | Should -Throw '*WorkspaceWorkerOwnershipMismatch*'
    }
}
