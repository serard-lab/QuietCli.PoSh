#requires -Version 7.6
BeforeAll {
    Import-Module ([IO.Path]::Combine($PSScriptRoot,'..','..','support','TestWorkspace.psm1')) -DisableNameChecking -ErrorAction Stop
    $commitModule = Import-QuietTestLibrary -Name 'Commit-Workspace'
}

Describe 'Test-QuietCommitWorkflowChanges' {
    It 'scopes status to scripts and workflows, including both sides of a rename' {
        Mock Invoke-CiProcess -ModuleName 'Commit-Workspace' {
            $FilePath | Should -BeExactly 'git'
            $ArgumentList | Should -Be @('--no-optional-locks','status','--porcelain=v1',
                '--untracked-files=all','--no-renames','--','scripts/','.github/workflows/')
            & $OnOutput @{Stream='stdout';Text=' D scripts/Get-OldName.ps1'} $State
            @{Outcome='Success'}
        }
        (& $commitModule { param($root) Test-QuietCommitWorkflowChanges -WorkspaceRoot $root } $TestDrive) | Should -BeTrue
        Should -Invoke Invoke-CiProcess -ModuleName 'Commit-Workspace' -Exactly 1 -ParameterFilter {
            $WorkingDirectory -ceq $TestDrive
        }
    }

    It 'ignores stderr and empty records when status reports no relevant changes' {
        Mock Invoke-CiProcess -ModuleName 'Commit-Workspace' {
            & $OnOutput @{Stream='stderr';Text='warning'} $State
            & $OnOutput @{Stream='stdout';Text=''} $State
            @{Outcome='Success'}
        }
        (& $commitModule { param($root) Test-QuietCommitWorkflowChanges -WorkspaceRoot $root } $TestDrive) | Should -BeFalse
    }

    It 'rejects a failed status query even if it already emitted a pending path' {
        Mock Invoke-CiProcess -ModuleName 'Commit-Workspace' {
            & $OnOutput @{Stream='stdout';Text='?? scripts/Get-Pending.ps1'} $State
            @{Outcome='Failed'}
        }
        { & $commitModule { param($root) Test-QuietCommitWorkflowChanges -WorkspaceRoot $root } $TestDrive } |
            Should -Throw '*CommitWorkspaceWorkflowChangesUnavailable*'
    }
}


Describe 'Invoke-QuietScriptCommitWorkspace' {
    BeforeEach {
        $script:commitWorkspace = [IO.Path]::Combine($TestDrive,('commit-' + [guid]::NewGuid().ToString('N')))
        [void][IO.Directory]::CreateDirectory([IO.Path]::Combine($script:commitWorkspace,'test','scripts'))
        Set-Content -LiteralPath ([IO.Path]::Combine($script:commitWorkspace,'test','scripts','ScriptAnalyzer.baseline.json')) -Value '{"SchemaVersion":1,"Analyzer":"PSScriptAnalyzer","Entries":[]}' -Encoding utf8
        $script:commitOperations = [Collections.Generic.List[string]]::new()

        Mock Get-QuietWorkspaceProjects -ModuleName 'Commit-Workspace' { @() }
        Mock Invoke-WorkspaceChecksForCommit -ModuleName 'Commit-Workspace' { @() }
        Mock Invoke-CiProcess -ModuleName 'Commit-Workspace' {
            if ($FilePath -eq 'pwsh') {
                return @{Outcome='Success';ExitCode=0}
            }
            if (@($ArgumentList) -contains 'HEAD' -and @($ArgumentList) -contains 'rev-parse') {
                & $OnOutput @{Stream='stdout';Text=('a' * 40)} $State
                return @{Outcome='Success';ExitCode=0}
            }
            if (@($ArgumentList) -contains 'refs/remotes/origin/develop' -or @($ArgumentList) -contains ('a' * 40 + '^')) {
                return @{Outcome='Failed';ExitCode=1}
            }
            return @{Outcome='Success';ExitCode=0}
        }
        Mock Invoke-WorkspaceNative -ModuleName 'Commit-Workspace' {
            $script:commitOperations.Add(($FilePath + ' ' + ($Arguments -join ' ')))
            [pscustomobject]@{Tool=$FilePath;Outcome='Success';Lines=0;LogPath=$null}
        }
    }

    It 'stages and commits when ShouldProcess approves the normal path' {
        & $commitModule { param($root)
            Invoke-QuietScriptCommitWorkspace -Message 'test commit' -WorkspaceRoot $root -NoScriptDocDriftWarning -NoCommitFileSnifferWarning -Confirm:$false
        } $script:commitWorkspace

        @($script:commitOperations | Where-Object {$_ -like 'git *'}).Count | Should -BeGreaterThan 0
        ($script:commitOperations -join "`n") | Should -Match 'git add --all --'
        ($script:commitOperations -join "`n") | Should -Match 'git commit -m test commit'
    }

    It 'runs validation but neither stages nor commits under WhatIf' {
        & $commitModule { param($root)
            Invoke-QuietScriptCommitWorkspace -Message 'preview only' -WorkspaceRoot $root -NoScriptDocDriftWarning -NoCommitFileSnifferWarning -WhatIf
        } $script:commitWorkspace

        @($script:commitOperations).Count | Should -Be 0
        Should -Invoke Invoke-CiProcess -ModuleName 'Commit-Workspace' -AtLeast 1 -ParameterFilter {
            $FilePath -eq 'pwsh'
        }
    }

    It 'refuses Watch when the post-commit CI plan could not be produced' {
        Mock Write-QuietCommitCiPlan -ModuleName 'Commit-Workspace' { throw 'plan unavailable in test' }

        {
            & $commitModule { param($root)
                Invoke-QuietScriptCommitWorkspace -Message 'watch requires a plan' -WorkspaceRoot $root -Watch -NoScriptDocDriftWarning -NoCommitFileSnifferWarning -Confirm:$false
            } $script:commitWorkspace
        } | Should -Throw '*CommitWorkspacePullRequestPlanUnavailable*'

        ($script:commitOperations -join "`n") | Should -Match 'git commit -m watch requires a plan'
        ($script:commitOperations -join "`n") | Should -Not -Match 'push'
    }

    It 'honours NoAll by never staging the working tree' {
        # NoAll requires a prepared index; this case verifies the command rejects an empty index
        # before reaching either the staging or commit operation.
        Mock Invoke-CiProcess -ModuleName 'Commit-Workspace' {
            if ($FilePath -eq 'git' -and @($ArgumentList) -contains '--cached') {
                return @{Outcome='Success';ExitCode=0}
            }
            return @{Outcome='Success';ExitCode=0}
        }

        {
            & $commitModule { param($root)
                Invoke-QuietScriptCommitWorkspace -Message 'prepared index' -WorkspaceRoot $root -NoAll -NoScriptDocDriftWarning -NoCommitFileSnifferWarning -Confirm:$false
            } $script:commitWorkspace
        } | Should -Throw '*CommitWorkspaceNothingStaged*'

        @($script:commitOperations).Count | Should -Be 0
    }
}
