#requires -Version 7.6
BeforeAll {
    Import-Module ([IO.Path]::Combine($PSScriptRoot, '..', '..', 'support', 'TestWorkspace.psm1')) -DisableNameChecking -ErrorAction Stop
    $null = Import-QuietTestLibrary -Name Enable-WindowsHibernation
}

Describe 'Invoke-QuietScriptEnableWindowsHibernation' {
    BeforeEach {
        Mock -ModuleName Enable-WindowsHibernation Assert-QuietWindowsHibernationHost {}
        Mock -ModuleName Enable-WindowsHibernation Invoke-QuietWindowsHibernationCommand { 0 }
    }

    It 'enables hibernation and reports success' {
        Invoke-QuietScriptEnableWindowsHibernation -Confirm:$false | Should -BeExactly 'Windows hibernation is enabled.'
        Should -Invoke -ModuleName Enable-WindowsHibernation Invoke-QuietWindowsHibernationCommand -Exactly -Times 1 -ParameterFilter { ($Arguments -join ' ') -ceq '/hibernate on' }
    }

    It 'does not invoke powercfg in preview' {
        Invoke-QuietScriptEnableWindowsHibernation -WhatIf | Should -BeNullOrEmpty
        Should -Invoke -ModuleName Enable-WindowsHibernation Invoke-QuietWindowsHibernationCommand -Exactly -Times 0
    }

    It 'describes the intended operation in the ShouldProcess preview' {
        $command = Get-Command Invoke-QuietScriptEnableWindowsHibernation
        $shouldProcess = $command.ScriptBlock.Ast.Find({
            param($node)
            $node -is [System.Management.Automation.Language.InvokeMemberExpressionAst] -and
                $node.Member.Extent.Text -ceq 'ShouldProcess'
        }, $true)

        $shouldProcess | Should -Not -BeNullOrEmpty
        $shouldProcess.Extent.Text | Should -BeExactly "`$PSCmdlet.ShouldProcess('Windows hibernation configuration', 'Enable hibernation')"
    }

    It 'reports a failed powercfg invocation' {
        Mock -ModuleName Enable-WindowsHibernation Invoke-QuietWindowsHibernationCommand { 1 }
        { Invoke-QuietScriptEnableWindowsHibernation -Confirm:$false } | Should -Throw -ExpectedMessage 'WindowsHibernationEnableFailed: powercfg.exe exited with code 1.*'
    }
}
