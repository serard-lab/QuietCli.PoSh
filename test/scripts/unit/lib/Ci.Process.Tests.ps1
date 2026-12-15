#requires -Version 7.6
BeforeAll {
    Import-Module ([IO.Path]::Combine($PSScriptRoot,'..','..','support','TestWorkspace.psm1')) -DisableNameChecking -ErrorAction Stop
    $ciProcessModule=Import-QuietTestLibrary -Name Ci.Process
}

Describe 'ConvertTo-CiArgument' {
    It 'quotes empty and ordinary values without changing their content' {
        ConvertTo-CiArgument -Value '' | Should -BeExactly '""'
        ConvertTo-CiArgument -Value 'plain' | Should -BeExactly '"plain"'
    }

    It 'quotes whitespace and escapes embedded quotes' {
        ConvertTo-CiArgument -Value 'two words' | Should -BeExactly '"two words"'
        ConvertTo-CiArgument -Value 'a"b' | Should -BeExactly '"a\"b"'
    }

    It 'doubles backslashes before quotes and at the closing boundary' {
        ConvertTo-CiArgument -Value 'a\"b' | Should -BeExactly '"a\\\"b"'
        ConvertTo-CiArgument -Value 'folder\' | Should -BeExactly '"folder\\"'
    }

    It 'preserves backslashes that do not precede a quote' {
        ConvertTo-CiArgument -Value 'a\b\c' | Should -BeExactly '"a\b\c"'
    }
}

Describe 'Initialize-CiConsoleEncoding' {
    It 'switches a profile-less session from another code page to UTF-8 without BOM' {
        $modulePath=[IO.Path]::Combine((Get-QuietTestScriptsRoot),'lib','Ci.Process.psm1').Replace("'","''")
        $command="[Console]::OutputEncoding=[Text.Encoding]::ASCII; Import-Module '$modulePath' -DisableNameChecking -ErrorAction Stop; Initialize-CiConsoleEncoding; [Console]::OutputEncoding.WebName; [Console]::OutputEncoding.GetPreamble().Length"
        $output=@(& ([Environment]::ProcessPath) -NoProfile -NonInteractive -Command $command)
        $LASTEXITCODE | Should -Be 0
        $output | Should -Be @('utf-8','0')
    }
}

Describe 'Start-CiProcess' {
    It 'does not start a process when ShouldProcess declines the operation' {
        $application=[Environment]::ProcessPath
        Mock -ModuleName $ciProcessModule.Name Start-CiProcessInstance { throw 'ShouldProcessWasBypassed' }
        $null = Start-CiProcess -FilePath $application -WhatIf
        Should -Invoke Start-CiProcessInstance -Exactly -Times 0 -ModuleName $ciProcessModule.Name
    }

    It 'starts the requested application with its exact argument vector' {
        $application=[Environment]::ProcessPath
        $process=Start-CiProcess -FilePath $application -ArgumentList @('-NoProfile','-Command','exit 23') -WorkingDirectory $TestDrive
        try {
            $process | Should -BeOfType ([Diagnostics.Process])
            $process.StartInfo.FileName | Should -BeExactly $application
            $process.StartInfo.UseShellExecute | Should -BeFalse
            $process.StartInfo.CreateNoWindow | Should -BeTrue
            $process.StartInfo.ArgumentList.Count | Should -Be 3
            $process.StartInfo.ArgumentList[2] | Should -BeExactly 'exit 23'
            $process.WaitForExit(10000) | Should -BeTrue
            $process.ExitCode | Should -Be 23
        } finally {
            $process.Dispose()
        }
    }

    It 'throws the stable start failure and disposes the owned process when Start returns false' {
        $script:ciProcessDisposed = $false
        Mock -ModuleName $ciProcessModule.Name Start-CiProcessInstance { $false }
        Mock -ModuleName $ciProcessModule.Name Invoke-DisposeCiProcessInstance { $script:ciProcessDisposed = $true }
        { Start-CiProcess -FilePath ([Environment]::ProcessPath) } |
            Should -Throw -ExpectedMessage 'CiProcessStartFailed'
        $script:ciProcessDisposed | Should -BeTrue
    }

    It 'disposes the owned process and rethrows the original start exception' {
        $script:ciProcessDisposed = $false
        $failure = [InvalidOperationException]::new('synthetic process start failure')
        Mock -ModuleName $ciProcessModule.Name Start-CiProcessInstance { throw $failure }
        Mock -ModuleName $ciProcessModule.Name Invoke-DisposeCiProcessInstance { $script:ciProcessDisposed = $true }
        { Start-CiProcess -FilePath ([Environment]::ProcessPath) } |
            Should -Throw -ExpectedMessage 'synthetic process start failure'
        $script:ciProcessDisposed | Should -BeTrue
    }

    It 'rejects a path that does not resolve to an application' {
        { Start-CiProcess -FilePath ([IO.Path]::Combine($TestDrive,'missing-executable')) } |
            Should -Throw
    }
}

Describe 'Stop-CiProcessTree' {
    It 'reports a process it cannot kill only as verbose output' {
        $verbose = & $ciProcessModule { Stop-CiProcessTree -Process ([Diagnostics.Process]::new()) -Verbose 4>&1 }
        @($verbose) | Should -HaveCount 1
        "$($verbose[0])" | Should -BeLike 'Ignored cleanup or optional metadata error: *'
    }
}

Describe 'Invoke-DisposeCiProcessInstance' {
    It 'disposes the process object' {
        $process = [Diagnostics.Process]::new()
        $disposed = [Diagnostics.Process].GetField('_disposed', [Reflection.BindingFlags]'NonPublic,Instance')
        $disposed.GetValue($process) | Should -BeFalse
        & $ciProcessModule { param($Value) Invoke-DisposeCiProcessInstance -Process $Value } $process
        $disposed.GetValue($process) | Should -BeTrue
    }
}

Describe 'Invoke-CiProcess' {
    BeforeAll {
        $script:pwsh = [Environment]::ProcessPath
        $script:collect = { param($record, $state) $state.Add($record.Stream + ':' + $record.Text) }
    }

    It 'refuses standard input over 16 KiB before starting the tool' {
        { Invoke-CiProcess -FilePath $pwsh -ArgumentList @('-NoProfile', '-Command', 'exit 0') -InputText ('x' * 16385) } | Should -Throw -ExpectedMessage 'CiInputTooLarge'
    }

    It 'writes each stream to the matching console stream without an observer' {
        $out = [IO.StringWriter]::new(); $err = [IO.StringWriter]::new()
        $savedOut = [Console]::Out; $savedErr = [Console]::Error
        [Console]::SetOut($out); [Console]::SetError($err)
        try { $result = Invoke-CiProcess -FilePath $pwsh -ArgumentList @('-NoProfile', '-Command', "[Console]::Out.WriteLine('ci-out'); [Console]::Error.WriteLine('ci-err')") -TimeoutSeconds 60 }
        finally { [Console]::SetOut($savedOut); [Console]::SetError($savedErr) }
        $result.Outcome | Should -BeExactly 'Success'
        $out.ToString().Trim() | Should -BeExactly 'ci-out'
        $err.ToString().Trim() | Should -BeExactly 'ci-err'
    }

    It 'refuses a record longer than the limit <Case>' -ForEach @(
        # One write of the raw stream: Console.Out on Unix flushes every 256 characters, so the reader could
        # see the record grow past the limit before its line break and fail on the other check.
        @{ Case = 'before its line break'; Script = '$o = [Console]::OpenStandardOutput(); $b = [Text.Encoding]::ASCII.GetBytes(("x" * 2000) + [char]10); $o.Write($b, 0, $b.Length); $o.Flush()' }
        @{ Case = 'without a line break'; Script = "[Console]::Out.Write('x' * 6000)" }
    ) {
        $lines = [Collections.Generic.List[string]]::new()
        { Invoke-CiProcess -FilePath $pwsh -ArgumentList @('-NoProfile', '-Command', $Script) -TimeoutSeconds 60 -MaxRecordChars 1024 -OnOutput $collect -State $lines } | Should -Throw -ExpectedMessage 'CiRecordTooLarge'
        $lines.Count | Should -Be 0
    }

    It 'fails when the tool closes its streams but does not exit within 3 seconds' {
        # The tool closes both output handles and keeps running, so reading ends before the process does.
        if ($IsWindows) {
            $file = $pwsh
            $arguments = @('-NoProfile', '-Command', 'Add-Type -Namespace W -Name K -MemberDefinition ''[System.Runtime.InteropServices.DllImport("kernel32.dll")] public static extern System.IntPtr GetStdHandle(int n); [System.Runtime.InteropServices.DllImport("kernel32.dll")] public static extern bool CloseHandle(System.IntPtr h);''; [void][W.K]::CloseHandle([W.K]::GetStdHandle(-11)); [void][W.K]::CloseHandle([W.K]::GetStdHandle(-12)); Start-Sleep 30')
        }
        else {
            $file = 'sh'
            $arguments = @('-c', 'exec >&- 2>&-; sleep 30')
        }
        $lines = [Collections.Generic.List[string]]::new()
        $clock = [Diagnostics.Stopwatch]::StartNew()
        $failure = { Invoke-CiProcess -FilePath $file -ArgumentList $arguments -TimeoutSeconds 60 -OnOutput $collect -State $lines } | Should -Throw -PassThru
        $failure.Exception.GetBaseException() | Should -BeOfType ([TimeoutException])
        $clock.Elapsed.TotalSeconds | Should -BeLessThan 25
    }
}
