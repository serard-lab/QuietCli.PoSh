#requires -Version 7.6
BeforeAll {
    Import-Module ([IO.Path]::Combine($PSScriptRoot,'..','..','support','TestWorkspace.psm1')) -DisableNameChecking -ErrorAction Stop
    $workersModule=Import-QuietTestLibrary -Name CiCompanionWorkers
    $validCore=[pscustomobject]@{Failed=0;Partial=$false;Incomplete=$false}
}

Describe 'Invoke-QuietCiCompanionWorkers' {
    It 'rejects a failed or incomplete Core prerequisite before creating worker directories' {
        $runDirectory=Join-Path $TestDrive 'rejected-core'
        $failedCore=[pscustomobject]@{Failed=1;Partial=$false;Incomplete=$false}
        { Invoke-QuietCiCompanionWorkers -WorkspaceRoot $TestDrive -RunDirectory $runDirectory -Selections @() -CoreSummary $failedCore } |
            Should -Throw -ExpectedMessage 'CompanionFanoutRequiresSuccessfulCompleteCore'
        Test-Path -LiteralPath $runDirectory | Should -BeFalse
    }

    It 'rejects duplicate and invalid companion selections before starting a process' {
        $duplicate=@([pscustomobject]@{Name='Git'},[pscustomobject]@{Name='git'})
        { Invoke-QuietCiCompanionWorkers -WorkspaceRoot $TestDrive -RunDirectory (Join-Path $TestDrive 'duplicate') -Selections $duplicate -CoreSummary $validCore } |
            Should -Throw -ExpectedMessage 'CompanionWorkerSelectionInvalid'
        $invalid=@([pscustomobject]@{Name='Core'})
        { Invoke-QuietCiCompanionWorkers -WorkspaceRoot $TestDrive -RunDirectory (Join-Path $TestDrive 'core') -Selections $invalid -CoreSummary $validCore } |
            Should -Throw -ExpectedMessage 'CompanionWorkerSelectionInvalid'
    }

    It 'honors WhatIf without creating worker directories or launching processes' {
        $runDirectory=Join-Path $TestDrive 'what-if'
        Mock -ModuleName $workersModule.Name Start-CiProcess { throw 'WhatIfStartedAWorker' }
        $null=Invoke-QuietCiCompanionWorkers -WorkspaceRoot $TestDrive -RunDirectory $runDirectory -Selections @([pscustomobject]@{Name='Git'}) -CoreSummary $validCore -WhatIf
        Test-Path -LiteralPath $runDirectory | Should -BeFalse
        Should -Invoke Start-CiProcess -Exactly -Times 0 -ModuleName $workersModule.Name
    }

    It 'returns no results when the accepted selection is empty' {
        $result=@(Invoke-QuietCiCompanionWorkers -WorkspaceRoot $TestDrive -RunDirectory (Join-Path $TestDrive 'empty') -Selections @() -CoreSummary $validCore -Confirm:$false)
        $result | Should -BeNullOrEmpty
    }
}
