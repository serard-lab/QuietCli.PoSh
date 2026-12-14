#requires -Version 7.6
BeforeAll {
    Import-Module ([IO.Path]::Combine($PSScriptRoot,'..','..','support','TestWorkspace.psm1')) -DisableNameChecking -ErrorAction Stop
    $commitModule = Import-QuietTestLibrary -Name 'Commit-Workspace'
}

Describe 'Remove-QuietCommitSnapshot' {
    BeforeEach {
        $script:snapshot = [IO.Path]::Combine($TestDrive,'snapshot-'+[guid]::NewGuid().ToString('N'))
        $script:held = [IO.Path]::Combine($script:snapshot,'scripts','held.ps1')
        [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($script:held))
        [IO.File]::WriteAllText($script:held,'x')
        [IO.File]::WriteAllText([IO.Path]::Combine($script:snapshot,'free.txt'),'y')
        $script:waits = 0
    }

    It 'deletes the whole snapshot and ignores a missing one' {
        Mock Wait-QuietCommitSnapshotRetry -ModuleName 'Commit-Workspace' { $script:waits++ }
        & $commitModule { param($p) Remove-QuietCommitSnapshot -Path $p } $script:snapshot
        [IO.Directory]::Exists($script:snapshot) | Should -BeFalse
        & $commitModule { param($p) Remove-QuietCommitSnapshot -Path $p } $script:snapshot
        $script:waits | Should -Be 0
    }

    It 'retries a file another process holds until it is released' -Skip:(!$IsWindows) {
        $script:hold = [IO.File]::Open($script:held,[IO.FileMode]::Open,[IO.FileAccess]::Read,[IO.FileShare]::Read)
        Mock Wait-QuietCommitSnapshotRetry -ModuleName 'Commit-Workspace' { $script:waits++; if ($script:waits -eq 2) { $script:hold.Dispose() } }
        try { & $commitModule { param($p) Remove-QuietCommitSnapshot -Path $p } $script:snapshot } finally { $script:hold.Dispose() }
        $script:waits | Should -Be 2
        [IO.Directory]::Exists($script:snapshot) | Should -BeFalse
    }

    It 'raises the last failure after nine waits on a file that stays held' -Skip:(!$IsWindows) {
        Mock Wait-QuietCommitSnapshotRetry -ModuleName 'Commit-Workspace' { $script:waits++ }
        $hold = [IO.File]::Open($script:held,[IO.FileMode]::Open,[IO.FileAccess]::Read,[IO.FileShare]::Read)
        try { { & $commitModule { param($p) Remove-QuietCommitSnapshot -Path $p } $script:snapshot } | Should -Throw } finally { $hold.Dispose() }
        $script:waits | Should -Be 9
        [IO.File]::Exists($script:held) | Should -BeTrue
    }

    It 'raises a failure that is not an I/O or access failure without waiting' {
        Mock Wait-QuietCommitSnapshotRetry -ModuleName 'Commit-Workspace' { $script:waits++ }
        Mock Remove-Item -ModuleName 'Commit-Workspace' { throw [InvalidOperationException]::new('unexpected') }
        { & $commitModule { param($p) Remove-QuietCommitSnapshot -Path $p } $script:snapshot } | Should -Throw 'unexpected'
        $script:waits | Should -Be 0
        Should -Invoke Remove-Item -ModuleName 'Commit-Workspace' -Times 1 -Exactly -ParameterFilter { $LiteralPath -ceq $script:snapshot -and $Recurse -and $Force }
    }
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
        ($script:commitOperations -join "`n") | Should -Match 'git -C \S+ add --all --'
        ($script:commitOperations -join "`n") | Should -Match 'git -C \S+ commit -m test commit'
    }

    It 'runs validation but neither stages nor commits under WhatIf' {
        & $commitModule { param($root)
            Invoke-QuietScriptCommitWorkspace -Message 'preview only' -WorkspaceRoot $root -NoScriptDocDriftWarning -NoCommitFileSnifferWarning -WhatIf
        } $script:commitWorkspace

        @($script:commitOperations).Count | Should -Be 0
        Should -Invoke Invoke-WorkspaceChecksForCommit -ModuleName 'Commit-Workspace' -Exactly 1
    }

    It 'refuses Watch when the post-commit CI plan could not be produced' {
        Mock Write-QuietCommitCiPlan -ModuleName 'Commit-Workspace' { throw 'plan unavailable in test' }

        {
            & $commitModule { param($root)
                Invoke-QuietScriptCommitWorkspace -Message 'watch requires a plan' -WorkspaceRoot $root -Watch -NoScriptDocDriftWarning -NoCommitFileSnifferWarning -Confirm:$false
            } $script:commitWorkspace
        } | Should -Throw '*CommitWorkspacePullRequestPlanUnavailable*'

        ($script:commitOperations -join "`n") | Should -Match 'git -C \S+ commit -m watch requires a plan'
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

Describe 'Invoke-WorkspaceChecksForCommit' {
    BeforeEach {
        $script:checkWorkspace = [IO.Path]::Combine($TestDrive,'workspace-' + [guid]::NewGuid().ToString('N'))
        $script:checkTree = [IO.Path]::Combine($TestDrive,'tree-' + [guid]::NewGuid().ToString('N'))
        [void][IO.Directory]::CreateDirectory($script:checkWorkspace)
        [void][IO.Directory]::CreateDirectory($script:checkTree)
        $script:checkCall = $null
        $script:checkOutput = @()
        $script:checkOutcome = 'Success'
        Mock Invoke-CiProcess -ModuleName 'Commit-Workspace' {
            $script:checkCall = [pscustomobject]@{
                FilePath = $FilePath
                ArgumentList = @($ArgumentList)
                WorkingDirectory = $WorkingDirectory
                TimeoutSeconds = $TimeoutSeconds
            }
            foreach ($line in $script:checkOutput) { & $OnOutput @{Stream='stdout';Text=$line} $State }
            @{Outcome=$script:checkOutcome;ExitCode=0}
        }
    }

    It 'runs the trusted registry in a child pwsh over the selected tree with the escaped skip list' {
        & $commitModule { param($root,$wsRoot,$skips) $WorkspaceRoot=$wsRoot; Invoke-WorkspaceChecksForCommit -Root $root -Skipped $skips } $script:checkTree $script:checkWorkspace @('Credits',"Owner's")

        $script:checkCall.WorkingDirectory | Should -BeExactly $script:checkWorkspace
        $script:checkCall.TimeoutSeconds | Should -Be 600
        ($script:checkCall.ArgumentList[0..4] -join '|') | Should -BeExactly '-NoProfile|-NonInteractive|-OutputFormat|Text|-EncodedCommand'
        $code = [Text.Encoding]::Unicode.GetString([Convert]::FromBase64String($script:checkCall.ArgumentList[5]))
        $scriptsRoot = [IO.Path]::GetDirectoryName([IO.Path]::GetDirectoryName($commitModule.Path))
        $registry = [IO.Path]::Combine($scriptsRoot,'Invoke-WorkspaceChecks.ps1')
        $code | Should -Match ([regex]::Escape("& '$registry' -WorkspaceRoot '$($script:checkTree)' -SkipCheck @('Credits','Owner''s')"))
        $code | Should -Match ([regex]::Escape('$ErrorActionPreference=''Stop'''))
        $code | Should -Match 'QUIET_INDEX_CHECK:'
        $code | Should -Match 'QUIET_INDEX_ERROR:'
    }

    It 'decodes registry checks from the child output and forwards every other line' {
        $script:checkOutput = @('QUIET_INDEX_CHECK:{"Name":"Alpha","Status":"Passed"}','plain child line')

        $result = & $commitModule { param($root,$wsRoot) $WorkspaceRoot=$wsRoot; Invoke-WorkspaceChecksForCommit -Root $root -Skipped @() } $script:checkTree $script:checkWorkspace 6>&1
        $checks = @($result | Where-Object { $_ -isnot [Management.Automation.InformationRecord] })
        $forwarded = @($result | Where-Object { $_ -is [Management.Automation.InformationRecord] } | ForEach-Object { "$($_.MessageData)" })

        $checks.Count | Should -Be 1
        $checks[0].Name | Should -BeExactly 'Alpha'
        $checks[0].Status | Should -BeExactly 'Passed'
        $forwarded | Should -Contain 'plain child line'
    }

    It 'throws the child error record when the registry reports a failure' {
        $script:checkOutput = @('QUIET_INDEX_ERROR:"ContractDrift"')
        $script:checkOutcome = 'Failed'

        { & $commitModule { param($root,$wsRoot) $WorkspaceRoot=$wsRoot; Invoke-WorkspaceChecksForCommit -Root $root -Skipped @() } $script:checkTree $script:checkWorkspace } |
            Should -Throw '*ContractDrift*'
    }

    It 'throws the generic index failure when the child fails without an error record' {
        $script:checkOutcome = 'Failed'

        { & $commitModule { param($root,$wsRoot) $WorkspaceRoot=$wsRoot; Invoke-WorkspaceChecksForCommit -Root $root -Skipped @() } $script:checkTree $script:checkWorkspace } |
            Should -Throw '*CommitWorkspaceIndexChecksFailed*'
    }

    It 'accepts a successful silent child and returns no checks' {
        $result = @(& $commitModule { param($root,$wsRoot) $WorkspaceRoot=$wsRoot; Invoke-WorkspaceChecksForCommit -Root $root -Skipped @() } $script:checkTree $script:checkWorkspace)

        $result.Count | Should -Be 0
        $script:checkCall | Should -Not -BeNullOrEmpty
    }
}

Describe 'Invoke-WorkspaceChecksForCommit in-process registry' {
    BeforeEach {
        $script:wsRoot = [IO.Path]::Combine($TestDrive,'root-' + [guid]::NewGuid().ToString('N'))
        [void][IO.Directory]::CreateDirectory($script:wsRoot)
        $script:registryCall = $null
        $script:workflowChanges = $false
        Mock Invoke-QuietWorkspaceRegistry -ModuleName 'Commit-Workspace' {
            $script:registryCall = [pscustomobject]@{
                RegistryPath = $RegistryPath
                WorkspaceRoot = $WorkspaceRoot
                Skipped = @($Skipped)
                Sync = [bool]$SyncGitHubWorkflowDocs
                Preview = [bool]$Preview
            }
        }
        Mock Test-QuietCommitWorkflowChanges -ModuleName 'Commit-Workspace' { $script:workflowChanges }
        Mock Invoke-CiProcess -ModuleName 'Commit-Workspace' { throw 'the child process must not run for the workspace root' }
    }

    It 'runs the registry in process for the workspace root and requests workflow sync when workflow inputs changed' {
        $script:workflowChanges = $true

        & $commitModule { param($wsRoot) $WorkspaceRoot=$wsRoot; $WhatIfPreference=$true; Invoke-WorkspaceChecksForCommit -Root $wsRoot -Skipped @('Credits') } $script:wsRoot

        $script:registryCall.WorkspaceRoot | Should -BeExactly $script:wsRoot
        $script:registryCall.Sync | Should -BeTrue
        $script:registryCall.Preview | Should -BeTrue
        $script:registryCall.Skipped | Should -Be @('Credits')
        $script:registryCall.RegistryPath | Should -Match 'Invoke-WorkspaceChecks\.ps1$'
        Should -Invoke Invoke-CiProcess -ModuleName 'Commit-Workspace' -Times 0
    }

    It 'does not request workflow sync when GitHubWorkflowDocs is skipped or no workflow input changed' {
        $script:workflowChanges = $true
        & $commitModule { param($wsRoot) $WorkspaceRoot=$wsRoot; Invoke-WorkspaceChecksForCommit -Root $wsRoot -Skipped @('GitHubWorkflowDocs') } $script:wsRoot
        $script:registryCall.Sync | Should -BeFalse

        $script:workflowChanges = $false
        & $commitModule { param($wsRoot) $WorkspaceRoot=$wsRoot; Invoke-WorkspaceChecksForCommit -Root $wsRoot -Skipped @() } $script:wsRoot
        $script:registryCall.Sync | Should -BeFalse
        $script:registryCall.Preview | Should -BeFalse
    }
}

Describe 'Invoke-QuietWorkspaceRegistry' {
    BeforeAll {
        $script:wsRoot = [IO.Path]::Combine($TestDrive,'seam-root')
    }
    It 'forwards the registry path, skips, sync request and preview flag through the seam to the script' {
        $fakeRegistry = [IO.Path]::Combine($TestDrive,'fake-registry.ps1')
        Set-Content -LiteralPath $fakeRegistry -Encoding utf8 -Value @'
[CmdletBinding(SupportsShouldProcess)]
param([string]$WorkspaceRoot,[string[]]$SkipCheck,[switch]$SyncGitHubWorkflowDocs)
[pscustomobject]@{Root=$WorkspaceRoot;Skip=@($SkipCheck);Sync=[bool]$SyncGitHubWorkflowDocs;Preview=[bool]$WhatIfPreference}
'@

        $live = & $commitModule { param($registry,$root) Invoke-QuietWorkspaceRegistry -RegistryPath $registry -WorkspaceRoot $root -Skipped @('A','B') -SyncGitHubWorkflowDocs -Preview:$false } $fakeRegistry $script:wsRoot
        $preview = & $commitModule { param($registry,$root) Invoke-QuietWorkspaceRegistry -RegistryPath $registry -WorkspaceRoot $root -Skipped @() -Preview } $fakeRegistry $script:wsRoot

        $live.Root | Should -BeExactly $script:wsRoot
        ($live.Skip -join ',') | Should -BeExactly 'A,B'
        $live.Sync | Should -BeTrue
        $live.Preview | Should -BeFalse
        $preview.Sync | Should -BeFalse
        $preview.Preview | Should -BeTrue
    }
}
