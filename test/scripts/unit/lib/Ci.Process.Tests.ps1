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

Describe 'Start-CiProcess' {
    It 'does not start a process when ShouldProcess declines the operation' {
        $application=[Environment]::ProcessPath
        $process=Start-CiProcess -FilePath $application -ArgumentList @('-NoProfile','-Command','exit 0') -WhatIf
        $process | Should -BeNullOrEmpty
        $whatIf = Start-CiProcess -FilePath $application -WhatIf 4>&1 | Out-String
        $whatIf | Should -Match ([regex]::Escape('Start owned process with inherited output streams'))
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
        Mock -ModuleName $ciProcessModule.Name Dispose-CiProcessInstance { $script:ciProcessDisposed = $true }
        { Start-CiProcess -FilePath ([Environment]::ProcessPath) } |
            Should -Throw -ExpectedMessage 'CiProcessStartFailed'
        $script:ciProcessDisposed | Should -BeTrue
    }

    It 'disposes the owned process and rethrows the original start exception' {
        $script:ciProcessDisposed = $false
        $failure = [InvalidOperationException]::new('synthetic process start failure')
        Mock -ModuleName $ciProcessModule.Name Start-CiProcessInstance { throw $failure }
        Mock -ModuleName $ciProcessModule.Name Dispose-CiProcessInstance { $script:ciProcessDisposed = $true }
        { Start-CiProcess -FilePath ([Environment]::ProcessPath) } |
            Should -Throw -ExpectedMessage 'synthetic process start failure'
        $script:ciProcessDisposed | Should -BeTrue
    }

    It 'rejects a path that does not resolve to an application' {
        { Start-CiProcess -FilePath ([IO.Path]::Combine($TestDrive,'missing-executable')) } |
            Should -Throw
    }
}
