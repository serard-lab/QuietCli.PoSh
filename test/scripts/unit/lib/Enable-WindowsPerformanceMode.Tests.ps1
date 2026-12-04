#requires -Version 7.6
BeforeAll {
    Import-Module ([IO.Path]::Combine($PSScriptRoot, '..', '..', 'support', 'TestWorkspace.psm1')) -DisableNameChecking -ErrorAction Stop
    $null = Import-QuietTestLibrary -Name Enable-WindowsPerformanceMode
}

Describe 'Invoke-QuietScriptEnableWindowsPerformanceMode' {
    BeforeEach { Mock -ModuleName Enable-WindowsPerformanceMode powercfg.exe { $global:LASTEXITCODE = 0 } }

    It 'activates High performance and reports success' {
        Invoke-QuietScriptEnableWindowsPerformanceMode -Confirm:$false | Should -BeExactly 'Windows High performance power plan is active.'
        Should -Invoke -ModuleName Enable-WindowsPerformanceMode powercfg.exe -Exactly -Times 1 -ParameterFilter { $args[0] -ceq '/setactive' -and $args[1] -ceq 'SCHEME_MIN' }
    }

    It 'does not invoke powercfg in preview' {
        Invoke-QuietScriptEnableWindowsPerformanceMode -WhatIf | Should -BeNullOrEmpty
        Should -Invoke -ModuleName Enable-WindowsPerformanceMode powercfg.exe -Exactly -Times 0
    }

    It 'reports a failed powercfg invocation' {
        Mock -ModuleName Enable-WindowsPerformanceMode powercfg.exe { $global:LASTEXITCODE = 1 }
        { Invoke-QuietScriptEnableWindowsPerformanceMode -Confirm:$false } | Should -Throw -ExpectedMessage 'WindowsPerformanceModeEnableFailed: powercfg.exe exited with code 1.'
    }
}
