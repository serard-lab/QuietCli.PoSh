#requires -Version 7.6
BeforeAll {
    Import-Module ([IO.Path]::Combine($PSScriptRoot, '..', '..', 'support', 'TestWorkspace.psm1')) -DisableNameChecking -ErrorAction Stop
    $null = Import-QuietTestLibrary -Name Enable-WindowsHibernation
}

Describe 'Invoke-QuietScriptEnableWindowsHibernation' {
    BeforeEach { Mock -ModuleName Enable-WindowsHibernation powercfg.exe { $global:LASTEXITCODE = 0 } }

    It 'enables hibernation and reports success' {
        Invoke-QuietScriptEnableWindowsHibernation -Confirm:$false | Should -BeExactly 'Windows hibernation is enabled.'
        Should -Invoke -ModuleName Enable-WindowsHibernation powercfg.exe -Exactly -Times 1 -ParameterFilter { $args[0] -ceq '/hibernate' -and $args[1] -ceq 'on' }
    }

    It 'does not invoke powercfg in preview' {
        Invoke-QuietScriptEnableWindowsHibernation -WhatIf | Should -BeNullOrEmpty
        Should -Invoke -ModuleName Enable-WindowsHibernation powercfg.exe -Exactly -Times 0
    }

    It 'reports a failed powercfg invocation' {
        Mock -ModuleName Enable-WindowsHibernation powercfg.exe { $global:LASTEXITCODE = 1 }
        { Invoke-QuietScriptEnableWindowsHibernation -Confirm:$false } | Should -Throw -ExpectedMessage 'WindowsHibernationEnableFailed: powercfg.exe exited with code 1.*'
    }
}
