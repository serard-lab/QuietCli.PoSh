#requires -Version 7.6
BeforeAll {
    Import-Module ([IO.Path]::Combine($PSScriptRoot,'..','..','support','TestWorkspace.psm1')) -DisableNameChecking -ErrorAction Stop
    $workersModule=Import-QuietTestLibrary -Name CiCompanionWorkers
    $validCore=[pscustomobject]@{Failed=0;Partial=$false;Incomplete=$false}
}

Describe 'Invoke-QuietCiCompanionWorkers' {
    It 'rejects a failed or incomplete Core prerequisite before creating worker directories' {
        $runDirectory=[IO.Path]::Combine($TestDrive,'rejected-core')
        $failedCore=[pscustomobject]@{Failed=1;Partial=$false;Incomplete=$false}
        { Invoke-QuietCiCompanionWorkers -WorkspaceRoot $TestDrive -RunDirectory $runDirectory -Selections @() -CoreSummary $failedCore } |
            Should -Throw -ExpectedMessage 'CompanionFanoutRequiresSuccessfulCompleteCore'
        Test-Path -LiteralPath $runDirectory | Should -BeFalse
    }

    It 'rejects duplicate and invalid companion selections before starting a process' {
        $duplicate=@([pscustomobject]@{Name='Git'},[pscustomobject]@{Name='git'})
        { Invoke-QuietCiCompanionWorkers -WorkspaceRoot $TestDrive -RunDirectory ([IO.Path]::Combine($TestDrive,'duplicate')) -Selections $duplicate -CoreSummary $validCore } |
            Should -Throw -ExpectedMessage 'CompanionWorkerSelectionInvalid'
        $invalid=@([pscustomobject]@{Name='Core'})
        { Invoke-QuietCiCompanionWorkers -WorkspaceRoot $TestDrive -RunDirectory ([IO.Path]::Combine($TestDrive,'core')) -Selections $invalid -CoreSummary $validCore } |
            Should -Throw -ExpectedMessage 'CompanionWorkerSelectionInvalid'
    }

    It 'honors WhatIf without creating worker directories or launching processes' {
        $runDirectory=[IO.Path]::Combine($TestDrive,'what-if')
        $null=Invoke-QuietCiCompanionWorkers -WorkspaceRoot $TestDrive -RunDirectory $runDirectory -Selections @([pscustomobject]@{Name='Git'}) -CoreSummary $validCore -WhatIf
        Test-Path -LiteralPath $runDirectory | Should -BeFalse
    }

    It 'returns no results when the accepted selection is empty' {
        $result=@(Invoke-QuietCiCompanionWorkers -WorkspaceRoot $TestDrive -RunDirectory ([IO.Path]::Combine($TestDrive,'empty')) -Selections @() -CoreSummary $validCore -Confirm:$false)
        $result | Should -BeNullOrEmpty
    }
}
