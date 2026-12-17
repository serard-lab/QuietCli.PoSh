# Mutation targets of Invoke-ScriptsMutation.ps1. Module is relative to the scripts root, UnitTestFiles to test/scripts.
# Break 100 requires every non-equivalent mutant to be killed and at least one executed mutant.
# Minutes (optional, 1 by default) is the duration measured on GitHub without a saved outcome, rounded; it balances the
# CI batches. Changing it can move targets to a batch whose cache has no outcome for them.
# Inputs (optional) names the repository files outside scripts/ and test/scripts/ that the unit tests read, so the
# incremental cache invalidates their outcomes when those files change.
@{
    Targets = @(
        @{
            Name = 'EnableWindowsHibernation'
            Module = 'lib/Enable-WindowsHibernation.psm1'
            Functions = @('Invoke-QuietScriptEnableWindowsHibernation')
            UnitTestFiles = @('unit/lib/Enable-WindowsHibernation.Tests.ps1')
            Break = 100
        }
        @{
            Name = 'EnableWindowsPerformanceMode'
            Module = 'lib/Enable-WindowsPerformanceMode.psm1'
            Functions = @('Invoke-QuietScriptEnableWindowsPerformanceMode')
            UnitTestFiles = @('unit/lib/Enable-WindowsPerformanceMode.Tests.ps1')
            Break = 100
        }
        @{
            Name = 'EnableWindowsLongPaths'
            Module = 'lib/Enable-WindowsLongPaths.psm1'
            Functions = @('Invoke-QuietScriptEnableWindowsLongPaths')
            UnitTestFiles = @('unit/lib/Enable-WindowsLongPaths.Tests.ps1')
            Break = 100
        }
        @{
            Name = 'FixWindowsDefender'
            Module = 'lib/Fix-WindowsDefender.psm1'
            Functions = @('Invoke-QuietScriptFixWindowsDefender', 'Add-QuietDefenderRunExclusion', 'Test-QuietDefenderExclusionSupported', 'Enter-QuietDefenderTemporaryExclusion', 'Invoke-QuietDefenderExclusionGuardian', 'Start-QuietDetachedProcess', 'Invoke-QuietDefenderGuardianStarter', 'Exit-QuietDefenderTemporaryExclusion')
            UnitTestFiles = @('unit/lib/Fix-WindowsDefender.Tests.ps1')
            Break = 100
            Equivalent = @(
                @{Function = 'Enter-QuietDefenderTemporaryExclusion'; Mutator = 'MethodExpression'; Original = '$owned.Add($guardian)'; Replacement = ''; Reason = 'Disposing the Process object of a guardian that failed only closes this process handle early; it changes neither the guardian, the Defender preferences nor the thrown error, and the handle is closed at the latest when the launcher exits.'}
                @{Function = 'Invoke-QuietDefenderExclusionGuardian'; Mutator = 'MethodExpression'; Original = '$owned.Add($owner)'; Replacement = ''; Reason = 'Disposing the Process object of the owner only closes the guardian''s handle to it; the guardian ends right after, which closes every handle it holds, so no preference, file or event changes.'}
            )
        }
        @{
            Name = 'Common'
            Module = 'lib/Common.psm1'
            Functions = @('Resolve-QuietVirtEngine', 'Invoke-WorkspaceNative', 'ConvertTo-QuietByteCount', 'Stop-WorkspaceWorker', 'Wait-WorkspaceWorker', 'Write-WorkspaceFailureDiagnostics')
            UnitTestFiles = @('unit/lib/Common.Tests.ps1')
            Break = 100
            Minutes = 18
            Equivalent = @(
                @{Function='Wait-WorkspaceWorker';Mutator='EqualityOperator';Original='-le';Replacement='-lt';Reason='The first job summary compares the start time with the clock read just after; equality to the exact tick cannot be observed, so -lt and -le behave alike.'}
                @{Function='Wait-WorkspaceWorker';Mutator='EqualityOperator';Original='-gt';Replacement='-ge';Reason='The deadline compares two clock readings; equality to the exact tick cannot be observed, so -ge and -gt behave alike.'}
            )
        }
        @{
            Name = 'CiCompanionWorkers'
            Module = 'lib/CiCompanionWorkers.psm1'
            Functions = @('Read-QuietCiCompanionProgress', 'Invoke-QuietCiCompanionWorkers')
            UnitTestFiles = @('unit/lib/CiCompanionWorkers.Tests.ps1')
            Break = 100
            Minutes = 10
            Equivalent = @(
                @{ Function = 'Invoke-QuietCiCompanionWorkers'; Mutator = 'EqualityOperator'; Original = '-gt'; Replacement = '-ge'; Reason = 'The deadline compares two clock readings; equality to the exact tick cannot be observed, so -ge and -gt behave alike.' }
            )
        }
        @{
            Name = 'TestCaseScheduling'
            Module = 'lib/TestCaseScheduling.psm1'
            Functions = @('Get-QuietTestExecutionPolicy', 'Get-QuietTestExecutionPlan', 'Invoke-QuietTestCaseWorkers')
            UnitTestFiles = @('unit/lib/TestCaseScheduling.Tests.ps1')
            Break = 100
            Minutes = 10
            Equivalent = @(
                @{ Function = 'Invoke-QuietTestCaseWorkers'; Mutator = 'EqualityOperator'; Original = '-le'; Replacement = '-lt'; Reason = 'The case deadline compares two clock readings; equality to the exact tick cannot be observed, so -lt and -le behave alike.' }
            )
        }
        @{
            Name = 'ScriptsWorker'
            Module = 'lib/ScriptsWorker.psm1'
            Functions = @('Get-QuietScriptsRunnerPath', 'New-QuietScriptsWorkerStartOptions', 'New-QuietScriptsMonitorStartOptions', 'Start-QuietScriptsWorkerProcess', 'Invoke-QuietScriptsSupervisedWorker', 'Remove-QuietScriptsTemporaryDirectory')
            UnitTestFiles = @('unit/lib/ScriptsWorker.Tests.ps1')
            Break = 100
            Equivalent = @(
                @{Function = 'Remove-QuietScriptsTemporaryDirectory'; Mutator = 'StringLiteral'; Original = "'*'"; Replacement = "''"; Reason = '.NET treats an empty search pattern as *: EnumerateFiles with an empty pattern lists the same files, so every attribute is still reset before the deletion.'}
            )
        }
        @{
            Name = 'InvokeScriptsTests'
            Module = 'lib/Invoke-ScriptsTests.psm1'
            Functions = @('Split-QuietScriptsTestPath', 'Invoke-QuietScriptInvokeScriptsTests', 'Invoke-QuietScriptsTestWorker', 'Set-QuietScriptsTestTemporaryDirectory', 'Write-QuietScriptsTestFailures', 'Invoke-QuietScriptsParallelTestWorker', 'Measure-QuietScriptsTestCount', 'Invoke-QuietScriptsTestCountWorker', 'Resolve-QuietScriptsTestEngine', 'Invoke-QuietScriptsTestQuietLauncher', 'Resolve-QuietScriptsTestLocation', 'Get-QuietScriptsTestSkippedSelection', 'Invoke-QuietScriptsTestsInContainer')
            UnitTestFiles = @('unit/lib/Invoke-ScriptsTests.Tests.ps1')
            Break = 100
            Minutes = 28
            Equivalent = @(
                @{Function = 'Invoke-QuietScriptInvokeScriptsTests'; Mutator = 'StringLiteral'; Original = "'auto'"; Replacement = "''"; Reason = 'The QuietCli setting is only compared with on and off: an empty default resolves the engine and tolerates its absence exactly like auto.'}
                @{Function = 'Get-QuietScriptsTestSkippedSelection'; Mutator = 'BlockStatement'; Original = '{$null}'; Replacement = '{}'; Reason = 'A catch block that outputs nothing assigns null to the report, exactly like one that outputs null.'}
                @{Function = 'Invoke-QuietScriptsTestQuietLauncher'; Mutator = 'BlockStatement'; Original = '{$null}'; Replacement = '{}'; Reason = 'A catch block that outputs nothing assigns null to the saved error, exactly like one that outputs null.'}
            )
        }
        @{
            Name = 'ScriptsTestShards'
            Module = 'lib/ScriptsTestShards.psm1'
            Functions = @('Get-QuietScriptsTestWorkerCount', 'ConvertTo-QuietScriptsTestKey', 'Read-QuietScriptsTestDurations', 'Get-QuietScriptsTestLines', 'Get-QuietScriptsTestShardPlan', 'Get-QuietScriptsCoverageGroups', 'New-QuietScriptsTestShardRequest', 'Read-QuietScriptsTestShard', 'Merge-QuietScriptsTestShardReports', 'Merge-QuietScriptsCoverageGroupReports', 'Format-QuietScriptsCoverageSummary', 'Merge-QuietScriptsJUnitDocuments', 'Invoke-QuietScriptsTestShards', 'New-QuietScriptsTestLiveShard', 'Add-QuietScriptsTestLiveLine', 'Read-QuietScriptsTestLiveShard')
            UnitTestFiles = @('unit/lib/ScriptsTestShards.Tests.ps1')
            Break = 100
            Minutes = 6
            Equivalent = @(
                @{Function = 'Read-QuietScriptsTestDurations'; Mutator = 'BooleanLiteral'; Original = '$false'; Replacement = '$true'; Reason = 'The first UTF8Encoding argument only decides whether a preamble is emitted when writing; this encoding is used only to read, so the decoded text and the strict invalid-byte rejection are unchanged.'}
                @{Function = 'Read-QuietScriptsTestShard'; Mutator = 'BlockStatement'; Original = '{$junit=$null}'; Replacement = '{}'; Reason = 'The JUnit document starts as null; an unreadable one leaves it null whether or not the catch block assigns null again.'}
                @{Function = 'Read-QuietScriptsTestShard'; Mutator = 'BlockStatement'; Original = '{$null}'; Replacement = '{}'; Reason = 'A catch block that outputs nothing assigns null to the saved error, and to the coverage commands, exactly like one that outputs null.'}
            )
        }
        @{
            Name = 'CiPlanReport'
            Module = 'lib/CiPlanReport.psm1'
            Functions = @('Write-QuietCiPlanReport')
            UnitTestFiles = @('unit/lib/CiPlanReport.Tests.ps1')
            Break = 100
        }
        @{
            Name = 'ColdStartGate'
            Module = 'lib/Invoke-ColdStartGate.psm1'
            Functions = @('Assert-ColdStartNoiseFloor')
            UnitTestFiles = @('unit/lib/Invoke-ColdStartGate.Tests.ps1')
            Break = 100
        }
        @{
            Name = 'ContainerGroupScripts'
            Module = 'lib/ContainerInputs.psm1'
            Functions = @('Get-QuietContainerGroupScripts')
            UnitTestFiles = @('unit/lib/ContainerInputs.Tests.ps1')
            Break = 100
        }
        @{
            Name = 'DocsCreditsBlock'
            Module = 'lib/Sync-DocsCredits.psm1'
            Functions = @('Format-QuietDocsCreditsBlock', 'Get-QuietDocsCreditsBlocks')
            UnitTestFiles = @('unit/lib/Sync-DocsCredits.Tests.ps1')
            Break = 100
        }
        @{
            Name = 'GitHubCiImagePreparationContext'
            Module = 'lib/GitHubCi.psm1'
            Functions = @('Assert-GitHubCiImagePreparationContext')
            UnitTestFiles = @('unit/lib/GitHubCi.Tests.ps1')
            Break = 100
        }
        @{
            Name = 'GitHubWorkflowMap'
            Module = 'lib/GitHubWorkflowMap.psm1'
            Functions = @('Get-QuietWorkflowMapTarget','Format-QuietWorkflowMapText','Format-QuietWorkflowMapClick')
            UnitTestFiles = @('unit/lib/GitHubWorkflowMap.Tests.ps1')
            Inputs = @('src/Core/src/FrenchExDev2.QuietCli.Core.PoSh/resources/dependencies.lock.json','src/Core/src/FrenchExDev2.QuietCli.Core.PoSh/resources/yaml/YamlDotNet.dll')
            Break = 100
        }
        @{
            Name = 'CommitWorkflowDocumentation'
            Module = 'lib/Commit-Workspace.psm1'
            Functions = @('Test-QuietCommitWorkflowChanges', 'Invoke-QuietWorkspaceRegistry', 'Invoke-WorkspaceChecksForCommit', 'Remove-QuietCommitSnapshot')
            UnitTestFiles = @('unit/lib/Commit-Workspace.Tests.ps1')
            Break = 100
        }
        @{
            Name = 'WorkflowDocumentation'
            Module = 'lib/WorkflowDocumentation.psm1'
            Functions = @('Get-QuietWorkflowScriptPaths','Format-QuietWorkflowLiteral')
            UnitTestFiles = @('unit/lib/GitHubWorkflowMap.Tests.ps1')
            Inputs = @('src/Core/src/FrenchExDev2.QuietCli.Core.PoSh/resources/dependencies.lock.json','src/Core/src/FrenchExDev2.QuietCli.Core.PoSh/resources/yaml/YamlDotNet.dll')
            Break = 100
        }
        @{
            Name = 'ScriptsDocsLinks'
            Module = 'lib/Sync-ScriptsReadme.psm1'
            Functions = @('Set-QuietScriptsDocSourceLink')
            UnitTestFiles = @('unit/lib/Sync-ScriptsReadme.Tests.ps1')
            Break = 100
        }
        @{
            Name = 'DocumentationCreditsScope'
            Module = 'lib/Sync-DocsCredits.psm1'
            Functions = @('Get-QuietDocsCreditsFiles')
            UnitTestFiles = @('unit/lib/ReadmeRelocation.Tests.ps1')
            Break = 100
        }

        @{
            Name = 'ResourceInventoryFooter'
            Module = 'lib/ResourceDocumentation.psm1'
            Functions = @('Get-QuietResourceInventoryFooter')
            UnitTestFiles = @('unit/lib/ReadmeRelocation.Tests.ps1')
            Break = 100
        }
        @{
            Name = 'Resources'
            Module = 'lib/Resources.psm1'
            Functions = @('Assert-QuietResource','Test-QuietResourceAssemblyType','Import-QuietResourceAssembly')
            UnitTestFiles = @('unit/lib/CompanionWorkflows.Tests.ps1','unit/lib/Resources.Tests.ps1')
            Break = 100
            Equivalent = @(
                @{Function = 'Assert-QuietResource'; Mutator = 'StringLiteral'; Original = "'Restore checksum-pinned package '"; Replacement = "''"; Reason = 'This string is only the ShouldProcess display description; changing it does not change the restore decision, effects or returned result.'}
            )
        }
        @{
            Name = 'ScriptShouldProcess'
            Module = 'lib/ScriptShouldProcess.psm1'
            Functions = @('Get-QuietScriptShouldProcess','Test-QuietScriptShouldProcessPolicy')
            UnitTestFiles = @('unit/lib/ScriptShouldProcess.Tests.ps1')
            Break = 100
            Equivalent = @(
                @{Function='Get-QuietScriptShouldProcess';Mutator='EqualityOperator';Original='-gt';Replacement='-ge';Reason='An empty source file is classified as Library before the Pester-container branch, so the zero-statement boundary cannot reach this comparison.'}
                @{Function='Get-QuietScriptShouldProcess';Mutator='ConditionalExpression';Original='$statement -is [Management.Automation.Language.PipelineAst]';Replacement='$true';Reason='Forcing the pipeline test true still reads a null element count for non-pipeline statements, leaving the command null for the command test to reject; pipeline statements already take the branch.'}
                @{Function='Get-QuietScriptShouldProcess';Mutator='ConditionalExpression';Original='$statement.PipelineElements.Count -eq 1';Replacement='$true';Reason='Forcing the count test true takes the first element of a multi-element pipeline, which downstream checks still reject: expression elements are non-commands, a second element raises the nested-command count above one, and the anchored patterns cannot match a piped statement.'}
                @{Function='Get-QuietScriptShouldProcess';Mutator='ConditionalExpression';Original='$ast.ParamBlock';Replacement='$true';Reason='When no parameter block exists, its Attributes reads as null and the attribute loop body never runs, so forcing the condition cannot mark any script as supported.'}
                @{Function='Test-QuietScriptShouldProcessPolicy';Mutator='StringLiteral';Original="'/'";Replacement="''";Platform='Linux';Reason='On Linux GetRelativePath already separates segments with /, so replacing backslashes with an empty string instead of / changes no relative path.'}
            )
        }

        @{
            Name = 'NewQuietCompanion'
            Module = 'lib/New-QuietCompanion.psm1'
            Functions = @('Resolve-NewCompanionBranch','Add-QuietCompanionRegistration')
            UnitTestFiles = @('unit/lib/New-QuietCompanion.Tests.ps1')
            Break = 100
        }

        @{
            Name = 'SqliteDocumentation'
            Module = 'lib/SqliteDocumentation.psm1'
            Functions = @('Get-QuietSqliteSourceStatement', 'New-QuietSqliteDocumentationAdapter', 'Get-QuietSqliteSchema', 'Get-QuietSqliteCheckConstraint', 'ConvertTo-QuietSqliteMarkdown', 'ConvertTo-QuietSqliteMermaid', 'ConvertTo-QuietSqliteMarkdownTable', 'Format-QuietSqliteMarkdownCode', 'Format-QuietSqliteCodeBlock')
            UnitTestFiles = @('unit/lib/SqliteDocumentation.Tests.ps1')
            Break = 100
            Equivalent = @(
                @{Function = 'Get-QuietSqliteCheckConstraint'; Mutator = 'EqualityOperator'; Original = '-lt'; Replacement = '-le'; Reason = 'The extra iteration reads a null token in the module scope, which matches neither a parenthesis nor CHECK and emits nothing.'}
                @{Function = 'New-QuietSqliteDocumentationAdapter'; Mutator = 'StringLiteral'; Original = "'QuietCliDocumentationAdapter_'"; Replacement = "''"; Reason = 'The remaining GUID still uniquely names the in-memory assembly; the prefix does not affect loading.'}
                @{Function = 'New-QuietSqliteDocumentationAdapter'; Mutator = 'StringLiteral'; Original = "'N'"; Replacement = "''"; Reason = 'Guid.ToString with an empty format uses its default D format; the GUID remains unique and valid in the assembly name.'}
                @{Function = 'New-QuietSqliteDocumentationAdapter'; Mutator = 'BlockStatement'; Original = "{`n        `$stream.Dispose()`n    }"; Replacement = '{}'; Reason = 'The MemoryStream is local and its buffer is managed; disposal has no observable effect after loading, and the stream is collectible when the function returns.'}
            )
        }

        @{
            Name = 'ScriptsTests'
            Module = 'lib/ScriptsTests.psm1'
            Functions = @('ConvertTo-QuietScriptsCoverageCommands','Get-QuietScriptsCoverageExclusions','ConvertTo-QuietScriptsXmlText','Protect-QuietScriptsTestResult','Get-QuietScriptsTestPlan','Get-QuietScriptsTestValue','Test-QuietScriptsPathWithin','Resolve-QuietScriptsTestPath','Get-QuietScriptsCoverageTargets','New-QuietScriptsPesterConfiguration','ConvertTo-QuietScriptsTestCount','ConvertTo-QuietScriptsTestReport','New-QuietScriptsTestStatus','Update-QuietScriptsTestStatus','Get-QuietScriptsTestExitCode','Test-QuietScriptsTestsApplicable')
            UnitTestFiles = @('unit/lib/ScriptsTests.Tests.ps1')
            Break = 100
            Minutes = 3
            Equivalent = @(
                @{Function = 'ConvertTo-QuietScriptsCoverageCommands'; Mutator = 'ConditionalExpression'; Original = '!$excluded.ContainsKey($file)'; Replacement = '$true'; Reason = 'The per-file cache only avoids parsing a library again; parsing it for every command returns the same marked lines.'}
                @{Function = 'Get-QuietScriptsTestValue'; Mutator = 'ConditionalExpression'; Original = '$null -ne $property'; Replacement = '$true'; Reason = 'Outside strict mode the Value of a null property reads as null, the value already held; the guard keeps strict-mode callers safe.'}
                @{Function = 'Test-QuietScriptsPathWithin'; Mutator = 'ConditionalExpression'; Original = '$IsWindows'; Replacement = '$true'; Reason = 'On Windows $IsWindows is already true, so forcing it changes nothing.'; Platform = 'Windows'}
                @{Function = 'Test-QuietScriptsPathWithin'; Mutator = 'ConditionalExpression'; Original = '$IsWindows'; Replacement = '$false'; Reason = 'Off Windows $IsWindows is already false, so forcing it changes nothing.'; Platform = 'Linux'}
                # Linux lists only NUL in Path.GetInvalidPathChars. The preceding control-character check already rejects it.
                @{Function = 'Resolve-QuietScriptsTestPath'; Mutator = 'ConditionalExpression'; Original = '$Path.IndexOfAny([IO.Path]::GetInvalidPathChars()) -ge 0'; Replacement = '$false'; Reason = 'The invalid-character condition cannot match a path that passes the control-character check on Linux.'; Platform = 'Linux'}
                @{Function = 'Resolve-QuietScriptsTestPath'; Mutator = 'EqualityOperator'; Original = '-ge'; Replacement = '-gt'; Reason = 'The invalid-character condition cannot match a path that passes the control-character check on Linux.'; Platform = 'Linux'}
                @{Function = 'Resolve-QuietScriptsTestPath'; Mutator = 'BlockStatement'; Original = "{throw 'ScriptsTestPathInvalid: invalid-character'}"; Replacement = '{}'; Reason = 'The invalid-character condition cannot match a path that passes the control-character check on Linux.'; Platform = 'Linux'}
                @{Function = 'Resolve-QuietScriptsTestPath'; Mutator = 'BlockStatement'; Original = "throw 'ScriptsTestPathInvalid: invalid-character'"; Replacement = ''; Reason = 'The invalid-character condition cannot match a path that passes the control-character check on Linux.'; Platform = 'Linux'}
                @{Function = 'Resolve-QuietScriptsTestPath'; Mutator = 'StringLiteral'; Original = "'ScriptsTestPathInvalid: invalid-character'"; Replacement = "''"; Reason = 'The invalid-character condition cannot match a path that passes the control-character check on Linux.'; Platform = 'Linux'}
            )
        }

        @{
            Name = 'ScriptAnalysis'
            Module = 'lib/ScriptAnalysis.psm1'
            # The unit tests load the pinned PSScriptAnalyzer, whose version RunToolCache fixes.
            Functions = @('Compare-QuietScriptAnalysisBaseline','Get-QuietScriptAnalysisFindingKey','Get-QuietScriptAnalysisSha256','Get-QuietScriptAnalysisFunctionName','ConvertTo-QuietScriptAnalysisFinding','ConvertTo-QuietScriptAnalysisBaseline','Read-QuietScriptAnalysisBaseline','Read-QuietScriptAnalysisSettings','Test-QuietScriptAnalysisTestContainer','Get-QuietScriptAnalysisFiles','Get-QuietScriptAnalysisCacheKey')
            UnitTestFiles = @('unit/lib/ScriptAnalysis.Tests.ps1')
            Inputs = @('scripts/lib/RunToolCache.psm1')
            Break = 100
            Minutes = 2
            # Equivalent mutants: the tests cannot tell them apart, for the reason given. A stale entry fails the run.
            Equivalent = @(
                @{Function = 'Compare-QuietScriptAnalysisBaseline'; Mutator = 'ConditionalExpression'; Original = '$expected.ContainsKey($key)'; Replacement = '$true'; Reason = 'Outside strict mode a missing key reads as null, whose Count is 0; the guard only keeps the module strict-mode safe.'}
                @{Function = 'Compare-QuietScriptAnalysisBaseline'; Mutator = 'ConditionalExpression'; Original = '$actual.ContainsKey($key)'; Replacement = '$true'; Reason = 'Outside strict mode a missing key reads as null, whose Count is 0; the guard only keeps the module strict-mode safe.'}
            )
        }
        @{
            Name = 'ScriptMutation'
            Module = 'lib/ScriptMutation.psm1'
            Functions = @('Get-QuietScriptMutants','New-QuietScriptMutantSource','Get-QuietScriptMutantStatus','Get-QuietScriptMutantTimeout','Get-QuietScriptMutationFocus','Select-QuietScriptMutationFocusChecks','Measure-QuietScriptMutationScore','Read-QuietScriptMutationTargets','Select-QuietScriptMutationEquivalents','New-QuietScriptMutationReport','ConvertTo-QuietScriptMutationMarkdown','Assert-QuietScriptMutationShards')
            UnitTestFiles = @('unit/lib/ScriptMutation.Tests.ps1','unit/lib/ScriptMutators.Tests.ps1')
            Break = 100
            Minutes = 3
        }
        @{
            Name = 'ScriptMutators'
            Module = 'lib/ScriptMutators.psm1'
            Functions = @('Find-QuietScriptMutantMethodExpression')
            UnitTestFiles = @('unit/lib/ScriptMutators.Tests.ps1')
            Break = 100
        }
        @{
            Name = 'ScriptsInventory'
            Module = 'lib/ScriptsInventory.psm1'
            Functions = @('Get-QuietScriptsLibraryExports','Get-QuietScriptsTestInventory','Read-QuietScriptsTestInventoryBaseline','Compare-QuietScriptsTestInventory')
            UnitTestFiles = @('unit/lib/ScriptsInventory.Tests.ps1')
            Break = 100
        }
        @{
            Name = 'CiProcess'
            Module = 'lib/Ci.Process.psm1'
            Functions = @('ConvertTo-CiArgument','Start-CiProcess')
            UnitTestFiles = @('unit/lib/Ci.Process.Tests.ps1')
            Break = 100
            Equivalent = @(
                @{Function='Start-CiProcess';Mutator='StringLiteral';Original="'Start owned process with inherited output streams'";Replacement="''";Reason='The ShouldProcess action message is only shown to the host under -WhatIf or -Confirm; it does not affect the start decision, process creation, or returned result.'}
            )
        }
        @{
            Name = 'CiImpact'
            Module = 'lib/CiImpact.psm1'
            Functions = @('Get-QuietCiImpact','Get-QuietCiDependentSmokes','Get-QuietCiDispatchImpact','Test-QuietDevelopReceipt','Add-QuietCiPullRequestSelection')
            UnitTestFiles = @('unit/lib/CiImpact.Tests.ps1')
            Break = 100
            Minutes = 8
            Equivalent = @(
                @{Function = 'Get-QuietCiImpact'; Mutator = 'StringLiteral'; Original = "'Stop'"; Replacement = "''"; Reason = 'Every failure in the function is a terminating throw or a -ErrorAction Stop call, so no non-terminating error reaches the preference.'}
                @{Function = 'Get-QuietCiDispatchImpact'; Mutator = 'StringLiteral'; Original = "'Stop'"; Replacement = "''"; Reason = 'Every failure in the function is a terminating throw, so no non-terminating error reaches the preference.'}
            )
        }
        @{
            Name = 'CiImages'
            Module = 'lib/CiImages.psm1'
            Functions = @('Resolve-QuietCiImageCacheDigest','Receive-QuietCiRegistryImage','Import-QuietCiImageBundle')
            UnitTestFiles = @('unit/lib/CiImages.Tests.ps1')
            Break = 100
        }
        @{
            # Invoke-QuietCiSuiteImage drives a container runtime; its guards are tested, its body is covered by the image workflows.
            Name = 'CiCompanions'
            Module = 'lib/CiCompanions.psm1'
            Functions = @('Get-QuietCiCompanionCataloguePath','Get-QuietCiCompanionOrder','Read-QuietCiCompanions','Resolve-QuietCiCompanions','Get-QuietCompanions','Get-QuietCiSuiteImagePlan','Invoke-QuietCiSuiteImages','Assert-QuietCiCompanionImages')
            UnitTestFiles = @('unit/lib/CiCompanions.Tests.ps1')
            Equivalent = @(
                @{Function = 'Invoke-QuietCiSuiteImages'; Mutator = 'StringLiteral'; Original = "'Prepare the image chains of the selected suites'"; Replacement = "''"; Reason = 'ShouldProcess action text is only shown by the host under -WhatIf or -Confirm; no result depends on it.'}
                @{Function = 'Assert-QuietCiCompanionImages'; Mutator = 'StringLiteral'; Original = "'*'"; Replacement = "''"; Reason = '.NET file enumeration treats an empty search pattern as * and returns every file.'}
            )
            # The unit tests read the real catalogue, test manifests, image contexts, module contracts and the locks those
            # contracts hash, and scan every product module for container files. Not src/**: build outputs under obj/
            # would change the key on every local build.
            Inputs = @('build/companions.yaml','build/**','global.json','.github/containers/**','src/*/test/*/*.psd1','src/*/src/*/ci/**','src/*/src/*/.github/containers/**','src/*/src/*/metadata/locks/**','src/Core/src/FrenchExDev2.QuietCli.Core.PoSh/resources/dependencies.lock.json','src/*/src/**/Dockerfile*','src/*/src/**/Containerfile*','src/*/src/**/*.Dockerfile','src/*/src/**/*.Containerfile')
            Break = 100
            Minutes = 3
        }
        @{
            Name = 'CompanionWorkflows'
            Module = 'lib/CompanionWorkflows.psm1'
            Functions = @('Get-QuietCompanionProfiles','Get-QuietCompanionWorkflowDefinitions','Sync-QuietCompanionWorkflows','Assert-QuietCompanionProfile','Get-QuietCompanionsCiComponentChecks')
            UnitTestFiles = @('unit/lib/CompanionWorkflows.Tests.ps1')
            Equivalent = @(
                @{Function='Sync-QuietCompanionWorkflows';Mutator='StringLiteral';Original="'Synchronize the companion checkboxes'";Replacement="''";Reason='The ShouldProcess action text changes only the prompt label. Preview still writes nothing and an accepted operation writes the same bytes.'}
                @{Function = 'Sync-QuietCompanionWorkflows'; Mutator = 'StringLiteral'; Original = "'Synchronize companion workflow'"; Replacement = "''"; Reason = 'ShouldProcess action text is only shown by the host under -WhatIf or -Confirm; no result depends on it.'}
            )
            # YamlDotNet is resolved through Core's dependency lock.
            Inputs = @('src/Core/src/FrenchExDev2.QuietCli.Core.PoSh/resources/dependencies.lock.json')
            Break = 100
            Minutes = 2
        }
        @{
            Name = 'CiPlanResults'
            Module = 'lib/CiPlanResults.psm1'
            Functions = @('Assert-QuietCiPlanResults')
            UnitTestFiles = @('unit/lib/CiPlanResults.Tests.ps1')
            Break = 100
        }
        @{
            Name = 'PullRequestChecklist'
            Module = 'lib/PullRequestChecklist.psm1'
            Functions = @('Get-QuietPullRequestEffectOption','Read-QuietPullRequestChecklist','New-QuietPullRequestBody','Expand-QuietPullRequestTemplate')
            UnitTestFiles = @('unit/lib/PullRequestChecklist.Tests.ps1')
            Inputs = @('.github/pull_request_template.md')
            Break = 100
        }
        @{
            Name = 'RunProfiler'
            Module = 'lib/RunProfiler.psm1'
            Functions = @('Invoke-QuietProfiledTestCommand')
            UnitTestFiles = @('unit/lib/RunProfiler.Tests.ps1')
            Inputs = @('scripts/Initialize-Profilers.ps1')
            Break = 100
        }
        @{
            Name = 'PullRequestCi'
            Module = 'lib/PullRequestCi.psm1'
            Functions = @('Read-QuietPullRequestCiSnapshot','Test-QuietPullRequestCiSelection','Assert-QuietPullRequestCiEvidence')
            UnitTestFiles = @('unit/lib/PullRequestChecklist.Tests.ps1')
            Inputs = @('.github/pull_request_template.md')
            Break = 100
        }
        @{
            Name = 'ScriptsImpact'
            Module = 'lib/ScriptsImpact.psm1'
            Functions = @('Get-QuietScriptsTestFiles','Get-QuietScriptsImpact','Get-QuietScriptMutationBatches','Test-QuietScriptsTestFileRequiresBuild','Test-QuietScriptsTestsRequireBuild','Resolve-QuietScriptsCiSelection')
            UnitTestFiles = @('unit/lib/ScriptsImpact.Tests.ps1')
            Break = 100
            Minutes = 2
        }
        @{
            Name = 'ScriptMutationCache'
            Module = 'lib/ScriptMutationCache.psm1'
            Functions = @('Get-QuietScriptMutationSha256','Get-QuietScriptMutationFilesDigest','Get-QuietScriptMutationTreeFiles','Get-QuietScriptMutationTestFingerprint','Get-QuietScriptMutationSourceFingerprint','Get-QuietScriptMutationReferences','Get-QuietScriptMutationSourceFiles','Get-QuietScriptMutationInputsFingerprint','ConvertTo-QuietScriptMutationInputRegex','Test-QuietScriptMutationInputMatch','Get-QuietScriptMutationInputFiles','Get-QuietScriptMutationTargetFingerprint','Get-QuietScriptMutantCacheKeys','Get-QuietScriptMutantCachePath','Read-QuietScriptMutationCacheDocument','Get-QuietScriptMutationCacheValue','Read-QuietScriptMutantCache','Write-QuietScriptMutantCache','Get-QuietScriptMutationBaselineKey','Read-QuietScriptMutationBaseline','Write-QuietScriptMutationBaseline','Remove-QuietScriptMutantCacheUnused')
            UnitTestFiles = @('unit/lib/ScriptMutationCache.Tests.ps1')
            Break = 100
            Equivalent = @(
                @{Function = 'Get-QuietScriptMutationTargetFingerprint'; Mutator = 'ConditionalExpression'; Original = '$Target.Contains(''Inputs'')'; Replacement = '$true'; Reason = 'Outside strict mode an absent Inputs key reads as null, which the empty-pattern filter drops; the guard keeps strict-mode callers safe.'}
                @{Function = 'Get-QuietScriptMutationTargetFingerprint'; Mutator = 'ConditionalExpression'; Original = '$Target.PSObject.Properties[''Inputs'']'; Replacement = '$true'; Reason = 'Outside strict mode an absent Inputs property reads as null, which the empty-pattern filter drops; the guard keeps strict-mode callers safe.'}
                @{Function = 'Get-QuietScriptMutationCacheValue'; Mutator = 'ConditionalExpression'; Original = '$property'; Replacement = '$true'; Reason = 'Outside strict mode the Value of an absent property reads as null, the same as the guarded branch; the guard keeps the reader strict-mode safe.'}
                @{Function = 'Read-QuietScriptMutationCacheDocument'; Mutator = 'BlockStatement'; Original = '{$null}'; Replacement = '{}'; Reason = 'A failed read assigns nothing, which leaves the document null exactly as the catch value does.'}
            )
        }
        @{
            # Start, the worker loop and the success path of a job need real processes: integration/lib covers them.
            Name = 'ScriptMutationSlot'
            Module = 'lib/ScriptMutationSlot.psm1'
            Functions = @('Test-QuietScriptsMutationSlotPester','Test-QuietScriptsMutationSlotParent','Restore-QuietScriptsMutationSlotState','Submit-QuietScriptsMutationJob','Receive-QuietScriptsMutationJob','Wait-QuietScriptsMutationJob','Stop-QuietScriptsMutationSlot')
            UnitTestFiles = @('unit/lib/ScriptMutationSlot.Tests.ps1')
            Break = 100
            Equivalent = @(
                @{Function = 'Restore-QuietScriptsMutationSlotState'; Mutator = 'ConditionalExpression'; Original = '$IsWindows'; Replacement = '$true'; Reason = 'On Windows $IsWindows is already true, so forcing it changes nothing.'; Platform = 'Windows'}
                @{Function = 'Restore-QuietScriptsMutationSlotState'; Mutator = 'BlockStatement'; Original = '{[StringComparison]::Ordinal}'; Replacement = '{}'; Reason = 'The Ordinal branch only runs off Windows; on Windows it is unreachable.'; Platform = 'Windows'}
                @{Function = 'Restore-QuietScriptsMutationSlotState'; Mutator = 'ConditionalExpression'; Original = '$IsWindows'; Replacement = '$false'; Reason = 'Off Windows $IsWindows is already false, so forcing it changes nothing.'; Platform = 'Linux'}
                @{Function = 'Restore-QuietScriptsMutationSlotState'; Mutator = 'BlockStatement'; Original = '{[StringComparison]::OrdinalIgnoreCase}'; Replacement = '{}'; Reason = 'The OrdinalIgnoreCase branch only runs on Windows; elsewhere it is unreachable.'; Platform = 'Linux'}
                @{Function = 'Restore-QuietScriptsMutationSlotState'; Mutator = 'ConditionalExpression'; Original = '!$State.Environment.ContainsKey([string]$entry.Key)'; Replacement = '$true'; Reason = 'Deleting a captured variable too is undone by the restore loop that follows, which sets every captured variable back.'}
                @{Function = 'Restore-QuietScriptsMutationSlotState'; Mutator = 'ConditionalExpression'; Original = '[Environment]::GetEnvironmentVariable($pair.Key) -cne $pair.Value'; Replacement = '$true'; Reason = 'Setting a variable to the value it already holds is a no-op; the comparison only skips the call.'}
                @{Function = 'Receive-QuietScriptsMutationJob'; Mutator = 'BlockStatement'; Original = '{Write-Verbose (''Slot worker already stopped: ''+$_.Exception.Message)}'; Replacement = '{}'; Reason = 'Write-Verbose only feeds the -Verbose stream; no result or state depends on its text.'}
                @{Function = 'Receive-QuietScriptsMutationJob'; Mutator = 'StringLiteral'; Original = '''Slot worker already stopped: '''; Replacement = ''''''; Reason = 'Write-Verbose only feeds the -Verbose stream; no result or state depends on its text.'}
                @{Function = 'Stop-QuietScriptsMutationSlot'; Mutator = 'BlockStatement'; Original = '{Write-Verbose (''Slot worker already stopped: ''+$_.Exception.Message)}'; Replacement = '{}'; Reason = 'Write-Verbose only feeds the -Verbose stream; no result or state depends on its text.'}
                @{Function = 'Stop-QuietScriptsMutationSlot'; Mutator = 'StringLiteral'; Original = '''Slot worker already stopped: '''; Replacement = ''''''; Reason = 'Write-Verbose only feeds the -Verbose stream; no result or state depends on its text.'}
                @{Function = 'Stop-QuietScriptsMutationSlot'; Mutator = 'StringLiteral'; Original = ''''''; Replacement = '''Stryker was here!'''; Reason = 'The worker only checks that the stop file exists; its content is never read.'}
            )
        }

        @{
            # Initialize-RunToolCache is covered by the Core run-profile mutation catalogue; this target covers the retry.
            Name = 'RunToolCache'
            Module = 'lib/RunToolCache.psm1'
            Functions = @('Test-RunToolTransientDownloadError','Invoke-RunToolDownload')
            UnitTestFiles = @('unit/lib/RunToolCache.Tests.ps1')
            Break = 100
        }
        @{
            Name = 'ModuleVersion'
            Module = 'lib/ModuleVersion.psm1'
            Functions = @('Get-QuietBumpedModuleVersion','Invoke-QuietScriptNewVersion')
            UnitTestFiles = @('unit/lib/ModuleVersion.Tests.ps1')
            Break = 100
        }
        @{
            Name = 'ReleaseManifestVersion'
            Module = 'lib/ReleaseTags.psm1'
            Functions = @('Get-QuietReleaseManifestText')
            UnitTestFiles = @('unit/lib/ReleaseTags.Tests.ps1')
            Break = 100
        }
        @{
            Name = 'ReleaseTagDelivery'
            Module = 'lib/ReleaseTags.psm1'
            Functions = @('Read-QuietReleaseManifest','Get-QuietNextPreviewNumber','Assert-QuietReleaseTagSet','Assert-QuietReleaseDelivery','Push-QuietReleaseTags','Get-QuietModuleReleaseSelection','Invoke-QuietModuleRelease')
            UnitTestFiles = @('unit/lib/ReleaseTags.Tests.ps1')
            Break = 100
            Minutes = 3
        }
        @{
            Name = 'WorkstationResources'
            Module = 'lib/WorkstationResources.psm1'
            Functions = @('Write-WorkstationOwnership','Register-WorkstationRun','Add-WorkstationResource','Test-WorkstationOwnerActive','Test-WorkstationDirectoryBoundary','Get-WorkstationCleanupDecision','Get-WorkstationPodmanIdentity','Test-WorkstationPodmanIdentity','Remove-WorkstationOwnedResource','Complete-WorkstationRun')
            UnitTestFiles = @('unit/lib/WorkstationResources.Tests.ps1')
            Break = 100
            Equivalent = @(
                @{Function = 'Write-WorkstationOwnership'; Mutator = 'StringLiteral'; Original = "'.'"; Replacement = "''"; Reason = 'The separator only shapes the private temporary name; the GUID keeps it unique and the file is moved onto ownership.json.'}
                @{Function = 'Write-WorkstationOwnership'; Mutator = 'StringLiteral'; Original = "'N'"; Replacement = "''"; Reason = 'Guid.ToString with an empty format uses its default D format; the temporary name stays unique and is moved onto ownership.json.'}
                @{Function = 'Test-WorkstationOwnerActive'; Mutator = 'ConditionalExpression'; Original = '$Owner.ProcessStartedUtc -is [DateTime]'; Replacement = '$true'; Reason = 'PowerShell converts a recorded ISO string to DateTime for the DateTimeOffset(DateTime) overload, which designates the same instant as DateTimeOffset.Parse; an unparseable string fails both ways and stays protected.'}
                @{Function = 'Test-WorkstationDirectoryBoundary'; Mutator = 'ConditionalExpression'; Original = '$IsWindows'; Replacement = '$true'; Reason = 'On Windows $IsWindows is already true, so forcing it changes nothing.'; Platform = 'Windows'}
                @{Function = 'Test-WorkstationDirectoryBoundary'; Mutator = 'BlockStatement'; Original = '{[StringComparison]::Ordinal}'; Replacement = '{}'; Reason = 'On Windows the case-sensitive branch is never taken.'; Platform = 'Windows'}
                @{Function = 'Test-WorkstationDirectoryBoundary'; Mutator = 'ConditionalExpression'; Original = '$IsWindows'; Replacement = '$false'; Reason = 'Off Windows $IsWindows is already false, so forcing it changes nothing.'; Platform = 'Linux'}
                @{Function = 'Test-WorkstationDirectoryBoundary'; Mutator = 'BlockStatement'; Original = '{[StringComparison]::OrdinalIgnoreCase}'; Replacement = '{}'; Reason = 'Off Windows the case-insensitive branch is never taken.'; Platform = 'Linux'}
            )
        }
        @{
            Name = 'TagRemoval'
            Module = 'lib/Remove-QuietTags.psm1'
            Functions = @('Invoke-QuietScriptRemoveQuietTags')
            UnitTestFiles = @('unit/lib/Remove-QuietTags.Tests.ps1')
            Break = 100
            Minutes = 2
            Equivalent = @(
                @{Function = 'Invoke-QuietScriptRemoveQuietTags'; Mutator = 'StringLiteral'; Original = "'Stop'"; Replacement = "''"; Reason = 'Every failure path is already terminating: explicit throws, Import-Module -ErrorAction Stop and .NET exceptions; no cmdlet in the function emits a non-terminating error that the preference would promote.'}
            )
        }
        @{
            Name = 'ColdStartReportView'
            Module = 'lib/Show-ColdStartReport.psm1'
            Functions = @('Invoke-QuietScriptShowColdStartReport')
            UnitTestFiles = @('unit/lib/Show-ColdStartReport.Tests.ps1')
            Break = 100
            Equivalent = @(
                @{Function = 'Invoke-QuietScriptShowColdStartReport'; Mutator = 'StringLiteral'; Original = "'Stop'"; Replacement = "''"; Reason = 'Every failure path is already terminating: the named ColdStartReportNotFound throw, Import-Module -ErrorAction Stop, .NET file reads and ConvertFrom-Json; the report search silences its own errors explicitly.'}
            )
        }
        @{
            Name = 'ColdStartMatrixReportView'
            Module = 'lib/Show-ColdStartMatrixReport.psm1'
            Functions = @('Invoke-QuietScriptShowColdStartMatrixReport')
            UnitTestFiles = @('unit/lib/Show-ColdStartMatrixReport.Tests.ps1')
            Break = 100
            Equivalent = @(
                @{Function = 'Invoke-QuietScriptShowColdStartMatrixReport'; Mutator = 'StringLiteral'; Original = "'Stop'"; Replacement = "''"; Reason = 'Every failure path is already terminating: Import-Module -ErrorAction Stop, .NET file reads and ConvertFrom-Json inside the per-report catch; the searches silence their own errors explicitly.'}
            )
        }
        @{
            Name = 'WorkspacePackageVerification'
            Module = 'lib/Test-WorkspacePackage.psm1'
            Functions = @('Invoke-QuietScriptTestWorkspacePackage', 'Copy-PackageEntryBounded')
            UnitTestFiles = @('unit/lib/Test-WorkspacePackage.Tests.ps1')
            Break = 100
            Minutes = 3
            Equivalent = @(
                @{Function = 'Invoke-QuietScriptTestWorkspacePackage'; Mutator = 'StringLiteral'; Original = "'Stop'"; Replacement = "''"; Reason = 'Every failure path is already terminating: named throws, Import-Module -ErrorAction Stop and .NET exceptions; the package listings emit no non-terminating error for the preference to promote.'}
                @{Function = 'Copy-PackageEntryBounded'; Mutator = 'BlockStatement'; Original = '{$hash.Dispose()}'; Replacement = '{}'; Reason = 'Releasing the incremental hash only frees native resources earlier; the computed digest is already returned.'}
                @{Function = 'Invoke-QuietScriptTestWorkspacePackage'; Mutator = 'BlockStatement'; Original = '{$entryStream.Dispose()}'; Replacement = '{}'; Reason = 'Disposing the read-only archive in the enclosing finally releases the file; the entry stream holds no other resource.'}
                @{Function = 'Invoke-QuietScriptTestWorkspacePackage'; Mutator = 'StringLiteral'; Original = "'.verify-'"; Replacement = "''"; Reason = 'The infix only labels the private staging sibling; the GUID keeps it unique and it is moved onto the destination.'}
                @{Function = 'Invoke-QuietScriptTestWorkspacePackage'; Mutator = 'StringLiteral'; Original = "'N'"; Replacement = "''"; Reason = 'Guid.ToString with an empty format uses its default D format; the staging name stays unique.'}
                @{Function = 'Invoke-QuietScriptTestWorkspacePackage'; Mutator = 'ConditionalExpression'; Original = '$IsWindows'; Replacement = '$true'; Reason = 'On Windows $IsWindows is already true.'; Platform = 'Windows'}
                @{Function = 'Invoke-QuietScriptTestWorkspacePackage'; Mutator = 'BlockStatement'; Original = '{[void][IO.Directory]::CreateDirectory($ownedDirectory,([IO.UnixFileMode]::UserRead -bor [IO.UnixFileMode]::UserWrite -bor [IO.UnixFileMode]::UserExecute))}'; Replacement = '{}'; Reason = 'On Windows the Unix-mode branch is never taken.'; Platform = 'Windows'}
                @{Function = 'Invoke-QuietScriptTestWorkspacePackage'; Mutator = 'ConditionalExpression'; Original = '$IsWindows'; Replacement = '$false'; Reason = 'Off Windows $IsWindows is already false.'; Platform = 'Linux'}
                @{Function = 'Invoke-QuietScriptTestWorkspacePackage'; Mutator = 'BlockStatement'; Original = '{[void][IO.Directory]::CreateDirectory($ownedDirectory)}'; Replacement = '{}'; Reason = 'Off Windows the Windows branch is never taken.'; Platform = 'Linux'}
            )
        }
        @{
            Name = 'SyncCredits'
            Module = 'lib/Sync-Credits.psm1'
            Functions = @('Invoke-QuietScriptSyncCredits')
            UnitTestFiles = @('unit/lib/Sync-Credits.Tests.ps1')
            Break = 100
            Equivalent = @(
                @{Function = 'Invoke-QuietScriptSyncCredits'; Mutator = 'StringLiteral'; Original = "'Stop'"; Replacement = "''"; Reason = 'Every failure path is already terminating: explicit throws, Import-Module -ErrorAction Stop and .NET file exceptions; Test-Path and Get-Content on a verified leaf emit no non-terminating error for the preference to promote.'}
            )
        }
        @{
            Name = 'ContainerRuntimeDiagnosisRun'
            Module = 'lib/Invoke-ContainerRuntimeDiagnosis.psm1'
            Functions = @('Assert-QuietDiagnosisRuntimeRoots','Start-QuietDiagnosisMonitor','Invoke-QuietScriptInvokeContainerRuntimeDiagnosis')
            UnitTestFiles = @('unit/lib/Invoke-ContainerRuntimeDiagnosis.Tests.ps1')
            Break = 100
            Minutes = 2
            Equivalent = @(
                @{Function = 'Invoke-QuietScriptInvokeContainerRuntimeDiagnosis'; Mutator = 'StringLiteral'; Original = "'Stop'"; Replacement = "''"; Reason = 'Every failure path is already terminating: named throws, Import-Module -ErrorAction Stop and .NET exceptions; the worker body runs in a try/catch that records any error as Crash.'}
                @{Function = 'Invoke-QuietScriptInvokeContainerRuntimeDiagnosis'; Mutator = 'BooleanLiteral'; Original = '!$Headless'; Replacement = '($Headless)'; Reason = 'On Windows !$IsWindows is false, so the local-launch guard never throws whatever $Headless is.'; Platform = 'Windows'}
                @{Function = 'Invoke-QuietScriptInvokeContainerRuntimeDiagnosis'; Mutator = 'ConditionalExpression'; Original = '!$Headless -and !$IsWindows'; Replacement = '$false'; Reason = 'On Windows the local-launch guard is already false.'; Platform = 'Windows'}
                @{Function = 'Invoke-QuietScriptInvokeContainerRuntimeDiagnosis'; Mutator = 'BlockStatement'; Original = "{throw 'Launch locally from Windows for the visible diagnostic monitor.'}"; Replacement = '{}'; Reason = 'On Windows the local-launch guard never throws.'; Platform = 'Windows'}
                @{Function = 'Invoke-QuietScriptInvokeContainerRuntimeDiagnosis'; Mutator = 'BlockStatement'; Original = "throw 'Launch locally from Windows for the visible diagnostic monitor.'"; Replacement = ''; Reason = 'On Windows the local-launch guard never throws.'; Platform = 'Windows'}
                @{Function = 'Invoke-QuietScriptInvokeContainerRuntimeDiagnosis'; Mutator = 'StringLiteral'; Original = "'Launch locally from Windows for the visible diagnostic monitor.'"; Replacement = "''"; Reason = 'On Windows the local-launch guard never throws.'; Platform = 'Windows'}
                @{Function = 'Invoke-QuietScriptInvokeContainerRuntimeDiagnosis'; Mutator = 'ConditionalExpression'; Original = '$IsWindows'; Replacement = '$true'; Reason = 'On Windows $IsWindows is already true, so forcing it changes nothing.'; Platform = 'Windows'}
                @{Function = 'Invoke-QuietScriptInvokeContainerRuntimeDiagnosis'; Mutator = 'BlockStatement'; Original = "{'pwsh'}"; Replacement = '{}'; Reason = 'On Windows the Unix runner name is never selected.'; Platform = 'Windows'}
                @{Function = 'Invoke-QuietScriptInvokeContainerRuntimeDiagnosis'; Mutator = 'StringLiteral'; Original = "'pwsh'"; Replacement = "''"; Reason = 'On Windows the Unix runner name is never selected.'; Platform = 'Windows'}
                @{Function = 'Invoke-QuietScriptInvokeContainerRuntimeDiagnosis'; Mutator = 'ConditionalExpression'; Original = '$IsWindows'; Replacement = '$false'; Reason = 'Off Windows $IsWindows is already false, so forcing it changes nothing.'; Platform = 'Linux'}
                @{Function = 'Invoke-QuietScriptInvokeContainerRuntimeDiagnosis'; Mutator = 'BlockStatement'; Original = "{'pwsh.exe'}"; Replacement = '{}'; Reason = 'Off Windows the Windows runner name is never selected.'; Platform = 'Linux'}
                @{Function = 'Invoke-QuietScriptInvokeContainerRuntimeDiagnosis'; Mutator = 'StringLiteral'; Original = "'pwsh.exe'"; Replacement = "''"; Reason = 'Off Windows the Windows runner name is never selected.'; Platform = 'Linux'}
                @{Function = 'Invoke-QuietScriptInvokeContainerRuntimeDiagnosis'; Mutator = 'BlockStatement'; Original = "{`$options.WindowStyle='Hidden'}"; Replacement = '{}'; Reason = 'Off Windows the hidden worker window style is never applied.'; Platform = 'Linux'}
                @{Function = 'Invoke-QuietScriptInvokeContainerRuntimeDiagnosis'; Mutator = 'StringLiteral'; Original = "'Hidden'"; Replacement = "''"; Reason = 'Off Windows the hidden worker window style is never applied.'; Platform = 'Linux'}
                # Off Windows a local (non-headless) launch is refused before the monitor call, so that call only runs on Windows; Start-QuietDiagnosisMonitor itself is tested on every platform.
                @{Function = 'Invoke-QuietScriptInvokeContainerRuntimeDiagnosis'; Mutator = 'ConditionalExpression'; Original = '!$Headless'; Replacement = '$false'; Reason = 'Off Windows the monitor call is unreachable: a non-headless launch is refused first.'; Platform = 'Linux'}
                @{Function = 'Invoke-QuietScriptInvokeContainerRuntimeDiagnosis'; Mutator = 'BlockStatement'; Original = '{$opened=Start-QuietDiagnosisMonitor $runner ([IO.Path]::GetDirectoryName($PSScriptRoot)) $RunDirectory;$monitor=$opened.Process;$opened.Command}'; Replacement = '{}'; Reason = 'Off Windows the monitor call is unreachable: a non-headless launch is refused first.'; Platform = 'Linux'}
            )
        }
        @{
            Name = 'SdkReadiness'
            Module = 'lib/Test-SdkReadiness.psm1'
            Functions = @('Get-QuietPinnedSdk','Invoke-QuietDotnetQuery','Get-QuietInstalledSdks','Get-QuietInstalledRuntimes','Get-QuietLocalRuntimeVersion','Get-QuietChannelLatestSdk','Get-QuietCrossgen2Versions','Test-QuietCrossgen2Match','Write-QuietReadinessTable','Write-QuietReadinessProposals','Test-QuietReadinessInteractive','Invoke-QuietScriptTestSdkReadiness')
            UnitTestFiles = @('unit/lib/Test-SdkReadiness.Tests.ps1')
            Break = 100
            Minutes = 2
            Equivalent = @(
                @{Function = 'Invoke-QuietScriptTestSdkReadiness'; Mutator = 'StringLiteral'; Original = "'Stop'"; Replacement = "''"; Reason = 'Every failure path is already terminating: named throws, Import-Module -ErrorAction Stop and caught queries; no cmdlet in the function emits a non-terminating error for the preference to promote.'}
            )
        }
        @{
            Name = 'ColdStartMeasurement'
            Module = 'lib/Measure-ColdStart.psm1'
            Functions = @('Invoke-QuietScriptMeasureColdStart')
            UnitTestFiles = @('unit/lib/Measure-ColdStart.Tests.ps1')
            Break = 100
            Minutes = 3
            Equivalent = @(
                @{Function = 'Invoke-QuietScriptMeasureColdStart'; Mutator = 'StringLiteral'; Original = "'Stop'"; Replacement = "''"; Reason = 'Every failure path is already terminating: named throws, Import-Module -ErrorAction Stop, Invoke-CiProcess failures rethrown as ChildRunFailed and .NET file exceptions.'}
                @{Function = 'Invoke-QuietScriptMeasureColdStart'; Mutator = 'ConditionalExpression'; Original = '$IsWindows'; Replacement = '$true'; Reason = 'On Windows $IsWindows is already true, so forcing it changes nothing.'; Platform = 'Windows'}
                @{Function = 'Invoke-QuietScriptMeasureColdStart'; Mutator = 'BlockStatement'; Original = "{ @('true') }"; Replacement = '{}'; Reason = 'On Windows the Unix default child command is never selected.'; Platform = 'Windows'}
                @{Function = 'Invoke-QuietScriptMeasureColdStart'; Mutator = 'ArrayDeclaration'; Original = "@('true')"; Replacement = '@()'; Reason = 'On Windows the Unix default child command is never selected.'; Platform = 'Windows'}
                @{Function = 'Invoke-QuietScriptMeasureColdStart'; Mutator = 'StringLiteral'; Original = "'true'"; Replacement = "''"; Reason = 'On Windows the Unix default child command is never selected.'; Platform = 'Windows'}
                @{Function = 'Invoke-QuietScriptMeasureColdStart'; Mutator = 'BlockStatement'; Original = "'true'"; Replacement = '{}'; Reason = 'On Windows the Unix default child command is never selected.'; Platform = 'Windows'}
                @{Function = 'Invoke-QuietScriptMeasureColdStart'; Mutator = 'BlockStatement'; Original = "{ 'pwsh' }"; Replacement = '{}'; Reason = 'On Windows the Unix PowerShell executable name is never selected.'; Platform = 'Windows'}
                @{Function = 'Invoke-QuietScriptMeasureColdStart'; Mutator = 'StringLiteral'; Original = "'pwsh'"; Replacement = "''"; Reason = 'On Windows the Unix PowerShell executable name is never selected.'; Platform = 'Windows'}
                @{Function = 'Invoke-QuietScriptMeasureColdStart'; Mutator = 'ConditionalExpression'; Original = '$IsWindows'; Replacement = '$false'; Reason = 'Off Windows $IsWindows is already false, so forcing it changes nothing.'; Platform = 'Linux'}
                @{Function = 'Invoke-QuietScriptMeasureColdStart'; Mutator = 'BlockStatement'; Original = "{ @([IO.Path]::Combine([Environment]::SystemDirectory, 'cmd.exe'), '/d', '/c', 'exit', '0') }"; Replacement = '{}'; Reason = 'Off Windows the Windows default child command is never selected.'; Platform = 'Linux'}
                @{Function = 'Invoke-QuietScriptMeasureColdStart'; Mutator = 'ArrayDeclaration'; Original = "@([IO.Path]::Combine([Environment]::SystemDirectory, 'cmd.exe'), '/d', '/c', 'exit', '0')"; Replacement = '@()'; Reason = 'Off Windows the Windows default child command is never selected.'; Platform = 'Linux'}
                @{Function = 'Invoke-QuietScriptMeasureColdStart'; Mutator = 'BlockStatement'; Original = "[IO.Path]::Combine([Environment]::SystemDirectory, 'cmd.exe'), '/d', '/c', 'exit', '0'"; Replacement = '{}'; Reason = 'Off Windows the Windows default child command is never selected.'; Platform = 'Linux'}
                @{Function = 'Invoke-QuietScriptMeasureColdStart'; Mutator = 'StringLiteral'; Original = "'cmd.exe'"; Replacement = "''"; Reason = 'Off Windows the Windows default child command is never selected.'; Platform = 'Linux'}
                @{Function = 'Invoke-QuietScriptMeasureColdStart'; Mutator = 'StringLiteral'; Original = "'/d'"; Replacement = "''"; Reason = 'Off Windows the Windows default child command is never selected.'; Platform = 'Linux'}
                @{Function = 'Invoke-QuietScriptMeasureColdStart'; Mutator = 'StringLiteral'; Original = "'/c'"; Replacement = "''"; Reason = 'Off Windows the Windows default child command is never selected.'; Platform = 'Linux'}
                @{Function = 'Invoke-QuietScriptMeasureColdStart'; Mutator = 'StringLiteral'; Original = "'exit'"; Replacement = "''"; Reason = 'Off Windows the Windows default child command is never selected.'; Platform = 'Linux'}
                @{Function = 'Invoke-QuietScriptMeasureColdStart'; Mutator = 'StringLiteral'; Original = "'0'"; Replacement = "''"; Reason = 'Off Windows the Windows default child command is never selected.'; Platform = 'Linux'}
                @{Function = 'Invoke-QuietScriptMeasureColdStart'; Mutator = 'BlockStatement'; Original = "{ 'pwsh.exe' }"; Replacement = '{}'; Reason = 'Off Windows the Windows PowerShell executable name is never selected.'; Platform = 'Linux'}
                @{Function = 'Invoke-QuietScriptMeasureColdStart'; Mutator = 'StringLiteral'; Original = "'pwsh.exe'"; Replacement = "''"; Reason = 'Off Windows the Windows PowerShell executable name is never selected.'; Platform = 'Linux'}
            )
        }
        @{
            Name = 'PackageUpdates'
            Module = 'lib/Update-Packages.psm1'
            Functions = @('Get-QuietPackageVersionElementPattern','ConvertTo-QuietTfm','Test-QuietTfmCompatible','Test-QuietPackageCompatible','Compare-QuietSemVer','Test-QuietPackageVersionLiteral','Invoke-QuietPackageParallel','Invoke-QuietPackageParallelItem','Resolve-QuietDotNet','Get-QuietCsprojFiles','Get-QuietPackageInventory','Read-QuietProjectPins','Read-QuietPackageVersionElement','Get-QuietPackageVersionElements','Set-QuietPackageVersion','Read-QuietPackageTfms','Get-QuietPackageTfmKey','Get-QuietPackageTfms','Add-QuietPackageTfmsParallel','Read-QuietNuGetVersions','Get-QuietNuGetVersions','Write-QuietPackageRow','Invoke-QuietScriptUpdatePackages')
            UnitTestFiles = @('unit/lib/Update-Packages.Tests.ps1')
            Break = 100
            Minutes = 9
            Equivalent = @(
                @{Function = 'Resolve-QuietDotNet'; Mutator = 'ConditionalExpression'; Original = '$IsWindows'; Replacement = '$true'; Reason = 'On Windows $IsWindows is already true, so forcing it changes nothing.'; Platform = 'Windows'}
                @{Function = 'Resolve-QuietDotNet'; Mutator = 'BlockStatement'; Original = "{ 'dotnet' }"; Replacement = '{}'; Reason = 'On Windows the Unix executable name is never selected.'; Platform = 'Windows'}
                @{Function = 'Resolve-QuietDotNet'; Mutator = 'StringLiteral'; Original = "'dotnet'"; Replacement = "''"; Reason = 'On Windows the Unix executable name is never selected.'; Platform = 'Windows'}
                @{Function = 'Read-QuietProjectPins'; Mutator = 'ConditionalExpression'; Original = '$IsWindows'; Replacement = '$true'; Reason = 'On Windows $IsWindows is already true, so forcing it changes nothing.'; Platform = 'Windows'}
                @{Function = 'Read-QuietProjectPins'; Mutator = 'BlockStatement'; Original = '{ [StringComparison]::Ordinal }'; Replacement = '{}'; Reason = 'On Windows the case-sensitive path comparison is never selected.'; Platform = 'Windows'}
                @{Function = 'Resolve-QuietDotNet'; Mutator = 'ConditionalExpression'; Original = '$IsWindows'; Replacement = '$false'; Reason = 'Off Windows $IsWindows is already false, so forcing it changes nothing.'; Platform = 'Linux'}
                @{Function = 'Resolve-QuietDotNet'; Mutator = 'BlockStatement'; Original = "{ 'dotnet.exe' }"; Replacement = '{}'; Reason = 'Off Windows the Windows executable name is never selected.'; Platform = 'Linux'}
                @{Function = 'Resolve-QuietDotNet'; Mutator = 'StringLiteral'; Original = "'dotnet.exe'"; Replacement = "''"; Reason = 'Off Windows the Windows executable name is never selected.'; Platform = 'Linux'}
                @{Function = 'Read-QuietProjectPins'; Mutator = 'ConditionalExpression'; Original = '$IsWindows'; Replacement = '$false'; Reason = 'Off Windows $IsWindows is already false, so forcing it changes nothing.'; Platform = 'Linux'}
                @{Function = 'Read-QuietProjectPins'; Mutator = 'BlockStatement'; Original = '{ [StringComparison]::OrdinalIgnoreCase }'; Replacement = '{}'; Reason = 'Off Windows the case-insensitive path comparison is never selected.'; Platform = 'Linux'}
            )
        }
        @{
            Name = 'PreviewTagCreation'
            Module = 'lib/New-QuietPreviewTag.psm1'
            Functions = @('Invoke-QuietScriptNewQuietPreviewTag')
            UnitTestFiles = @('unit/lib/New-QuietPreviewTag.Tests.ps1')
            Break = 100
            Minutes = 2
            Equivalent = @(
                @{Function = 'Invoke-QuietScriptNewQuietPreviewTag'; Mutator = 'StringLiteral'; Original = "'Stop'"; Replacement = "''"; Reason = 'Every failure path is already terminating: named throws, Import-Module -ErrorAction Stop and .NET exceptions; no cmdlet in the function emits a non-terminating error for the preference to promote.'}
                @{Function = 'Invoke-QuietScriptNewQuietPreviewTag'; Mutator = 'ConditionalExpression'; Original = '$IsWindows'; Replacement = '$true'; Reason = 'On Windows $IsWindows is already true, so forcing it changes nothing.'; Platform = 'Windows'}
                @{Function = 'Invoke-QuietScriptNewQuietPreviewTag'; Mutator = 'BlockStatement'; Original = '{ [StringComparison]::Ordinal }'; Replacement = '{}'; Reason = 'On Windows the ordinal branch is never taken.'; Platform = 'Windows'}
                @{Function = 'Invoke-QuietScriptNewQuietPreviewTag'; Mutator = 'ConditionalExpression'; Original = '$IsWindows'; Replacement = '$false'; Reason = 'Off Windows $IsWindows is already false, so forcing it changes nothing.'; Platform = 'Linux'}
                @{Function = 'Invoke-QuietScriptNewQuietPreviewTag'; Mutator = 'BlockStatement'; Original = '{ [StringComparison]::OrdinalIgnoreCase }'; Replacement = '{}'; Reason = 'Off Windows the case-insensitive branch is never taken.'; Platform = 'Linux'}
            )
        }
        @{
            Name = 'ReleaseFlow'
            Module = 'lib/ReleaseFlow.psm1'
            Functions = @('Get-QuietReleaseCheckState', 'Get-QuietReleasePullRequestDecision', 'Wait-QuietReleaseInterval', 'Write-QuietReleaseFlowState', 'Read-QuietReleaseFlowState', 'Get-QuietReleaseFlowPhaseNames', 'Invoke-QuietReleaseFlow', 'Stop-QuietReleaseFlowRun')
            UnitTestFiles = @('unit/lib/ReleaseFlow.Tests.ps1')
            Break = 100
            Minutes = 10
            Equivalent = @(
                @{Function='Read-QuietReleaseFlowState';Mutator='BooleanLiteral';Original='$false';Replacement='$true';Reason='The first UTF8Encoding argument only controls whether a byte-order mark is emitted when writing; ReadAllText detects and strips a mark either way, so reading is unchanged.'}
                @{Function='Invoke-QuietReleaseFlow';Mutator='ConditionalExpression';Original='$IsWindows';Replacement='$true';Platform='Windows';Reason='On Windows $IsWindows is already true, so forcing it selects the same case-insensitive path comparison.'}
                @{Function='Invoke-QuietReleaseFlow';Mutator='ConditionalExpression';Original='$IsWindows';Replacement='$false';Platform='Linux';Reason='On Linux $IsWindows is already false, so forcing it selects the same case-sensitive path comparison.'}
                @{Function='Invoke-QuietReleaseFlow';Mutator='ConditionalExpression';Original='$IsWindows';Replacement='$false';Platform='MacOS';Reason='On macOS $IsWindows is already false, so forcing it selects the same case-sensitive path comparison.'}
                @{Function='Invoke-QuietReleaseFlow';Mutator='BlockStatement';Original='{[StringComparison]::Ordinal}';Replacement='{}';Platform='Windows';Reason='The non-Windows branch never runs on Windows, so emptying it cannot change a Windows run.'}
                @{Function='Invoke-QuietReleaseFlow';Mutator='BlockStatement';Original='{[StringComparison]::OrdinalIgnoreCase}';Replacement='{}';Platform='Linux';Reason='The Windows branch never runs on Linux, so emptying it cannot change a Linux run.'}
                @{Function='Invoke-QuietReleaseFlow';Mutator='BlockStatement';Original='{[StringComparison]::OrdinalIgnoreCase}';Replacement='{}';Platform='MacOS';Reason='The Windows branch never runs on macOS, so emptying it cannot change a macOS run.'}
                @{Function='Invoke-QuietReleaseFlow';Mutator='EqualityOperator';Original='-ge';Replacement='-gt';Reason='The deadline is compared with a fresh UtcNow read after at least one GitHub round trip; the 100 ns system clock has always advanced past a deadline computed earlier, so equal instants never occur and both operators time out on the same poll.'}
            )
        }
        @{
            Name = 'PullRequestUpdates'
            Module = 'lib/PullRequestUpdates.psm1'
            Functions = @('Invoke-QuietPullRequestTool', 'Send-QuietPullRequestUpdate')
            UnitTestFiles = @('unit/lib/PullRequestUpdates.Tests.ps1')
            Break = 100
            Equivalent = @(
                @{Function='Send-QuietPullRequestUpdate';Mutator='ConditionalExpression';Original='[IO.File]::Exists($descriptionPath)';Replacement='$true';Reason='The path is a file name in the existing temporary directory; File.Delete of an absent file there returns without error, so deleting unconditionally has the same effect.'}
                @{Function='Send-QuietPullRequestUpdate';Mutator='ConditionalExpression';Original='[IO.File]::Exists($temporary)';Replacement='$true';Reason='The path is a file name in the existing temporary directory; File.Delete of an absent file there returns without error, so deleting unconditionally has the same effect.'}
            )
        }
        @{
            Name = 'RunStatistics'
            Module = 'lib/RunStatistics.psm1'
            Functions = @('Get-SortedQuantile', 'Get-RunQuantile', 'Get-RunSummary', 'Get-PairedBootstrapInterval', 'Get-RunVerdict')
            UnitTestFiles = @('unit/lib/RunStatistics.Tests.ps1')
            Break = 100
            Equivalent = @(
                @{Function='Get-PairedBootstrapInterval';Mutator='ConditionalExpression';Original='$n -eq 0';Replacement='$false';Reason='Without the guard an empty sample still fails with RunStatisticsEmptySample, raised by Get-RunQuantile when it computes the median of the empty sample.'}
                @{Function='Get-PairedBootstrapInterval';Mutator='BlockStatement';Original="throw 'RunStatisticsEmptySample'";Replacement='';Reason='Without the guard an empty sample still fails with RunStatisticsEmptySample, raised by Get-RunQuantile when it computes the median of the empty sample.'}
                @{Function='Get-PairedBootstrapInterval';Mutator='BlockStatement';Original="{ throw 'RunStatisticsEmptySample' }";Replacement='{}';Reason='Without the guard an empty sample still fails with RunStatisticsEmptySample, raised by Get-RunQuantile when it computes the median of the empty sample.'}
            )
        }
        @{
            Name = 'RunProfileStore'
            Module = 'lib/RunProfileStore.psm1'
            Functions = @('Get-RunProfileDirectory', 'Get-RunScriptDirectory', 'Test-RunProfileName', 'Get-RunProfilePath', 'Get-RunProfileNames', 'Test-RunProfileScalar', 'Test-RunProfileValue', 'Assert-RunProfile', 'Read-RunProfile', 'ConvertTo-RunProfileLiteral', 'ConvertTo-RunProfileScalarLiteral', 'ConvertTo-RunProfileSource', 'Write-RunProfile', 'Merge-RunProfileArguments', 'Resolve-RunProfileTarget', 'Assert-RunTargetParameters')
            UnitTestFiles = @('unit/lib/RunProfileStore.Tests.ps1')
            Break = 100
            Equivalent = @(
                @{Function='Get-RunProfileNames';Mutator='BlockStatement';Original='return @()';Replacement='return';Reason='Returning an empty array writes nothing to the pipeline, exactly like a bare return; callers see the same empty result.'}
                @{Function='ConvertTo-RunProfileScalarLiteral';Mutator='StringLiteral';Original="'R'";Replacement="''";Reason='On .NET Core 3.0 and later the default double format is already the shortest round-trippable text, identical to R.'}
            )
        }
        @{
            Name = 'DotNetLocks'
            Module = 'lib/DotNetLocks.psm1'
            Functions = @('Get-DotNetBaseImageTags', 'Get-DotNetRuntimeFrameworkPlan', 'Resolve-DotNetBaseImage', 'Update-DotNetCiLock', 'Update-DotNetRuntimeFrameworkVersion')
            UnitTestFiles = @('unit/lib/DotNetLocks.Tests.ps1')
            Break = 100
            Equivalent = @(
                @{Function = 'Get-DotNetRuntimeFrameworkPlan'; Mutator = 'BooleanLiteral'; Original = '$false'; Replacement = '$true'; Reason = 'The first UTF8Encoding argument only controls the preamble emitted when encoding; decoding with GetString is unchanged.'}
                @{Function = 'Get-DotNetRuntimeFrameworkPlan'; Mutator = 'BlockStatement'; Original = '{$reader.Dispose()}'; Replacement = '{}'; Reason = 'The XmlReader reads an in-memory StringReader and holds no operating-system resource; disposal has no observable effect.'}
                @{Function = 'Get-DotNetRuntimeFrameworkPlan'; Mutator = 'ConditionalExpression'; Original = '$IsWindows'; Replacement = '$true'; Reason = 'On Windows $IsWindows is already true, so forcing it changes nothing.'; Platform = 'Windows'}
                @{Function = 'Get-DotNetRuntimeFrameworkPlan'; Mutator = 'BlockStatement'; Original = '{[StringComparison]::Ordinal}'; Replacement = '{}'; Reason = 'The Ordinal branch only runs off Windows; on Windows it is unreachable.'; Platform = 'Windows'}
            )
        }
        @{
            Name = 'DotNetProvisioning'
            Module = 'lib/DotNetProvisioning.psm1'
            Functions = @('Get-DotNetGlobalJsonPlan', 'Install-DotNetEnvironment', 'Remove-DotNetSdkStaging', 'Update-DotNetGlobalJson', 'Save-DotNetSdkArchive', 'Test-DotNetSdkArchiveUri', 'Receive-DotNetSdkArchive')
            UnitTestFiles = @('unit/lib/DotNetProvisioning.Tests.ps1')
            Break = 100
            Minutes = 2
            Equivalent = @(
                @{Function = 'Get-DotNetGlobalJsonPlan'; Mutator = 'BooleanLiteral'; Original = '$false'; Replacement = '$true'; Reason = 'The first UTF8Encoding argument only controls the preamble emitted when encoding; decoding with GetString is unchanged.'}
                @{Function = 'Get-DotNetGlobalJsonPlan'; Mutator = 'BlockStatement'; Original = '{$document.Dispose()}'; Replacement = '{}'; Reason = 'The JsonDocument parses an in-memory string; disposal only returns pooled buffers and has no observable effect.'}
                @{Function = 'Receive-DotNetSdkArchive'; Mutator = 'BooleanLiteral'; Original = '$true'; Replacement = '$false'; Reason = 'The FileStream async flag only selects overlapped I/O; CopyToAsync writes the same bytes to the same file either way.'}
                @{Function = 'Receive-DotNetSdkArchive'; Mutator = 'ConditionalExpression'; Original = '$stream'; Replacement = '$false'; Reason = 'The stream is the response content: disposing the response, then the client, closes it and its connection anyway.'}
                @{Function = 'Receive-DotNetSdkArchive'; Mutator = 'BlockStatement'; Original = '{$stream.Dispose()}'; Replacement = '{}'; Reason = 'The stream is the response content: disposing the response, then the client, closes it and its connection anyway.'}
                @{Function = 'Receive-DotNetSdkArchive'; Mutator = 'ConditionalExpression'; Original = '$response'; Replacement = '$false'; Reason = 'Disposing the stream closes the response content, and disposing the client then releases its connection: nothing remains for the response to free.'}
                @{Function = 'Receive-DotNetSdkArchive'; Mutator = 'BlockStatement'; Original = '{$response.Dispose()}'; Replacement = '{}'; Reason = 'Disposing the stream closes the response content, and disposing the client then releases its connection: nothing remains for the response to free.'}
                @{Function = 'Install-DotNetEnvironment'; Mutator = 'ConditionalExpression'; Original = '$IsWindows'; Replacement = '$true'; Reason = 'On Windows $IsWindows is already true, so forcing it changes nothing.'; Platform = 'Windows'}
                @{Function = 'Install-DotNetEnvironment'; Mutator = 'BlockStatement'; Original = "{'.tar.gz'}"; Replacement = '{}'; Reason = 'The tar.gz branch only runs off Windows; on Windows it is unreachable.'; Platform = 'Windows'}
                @{Function = 'Install-DotNetEnvironment'; Mutator = 'StringLiteral'; Original = "'.tar.gz'"; Replacement = "''"; Reason = 'The tar.gz branch only runs off Windows; on Windows it is unreachable.'; Platform = 'Windows'}
                @{Function = 'Install-DotNetEnvironment'; Mutator = 'BlockStatement'; Original = "{'dotnet'}"; Replacement = '{}'; Reason = 'The dotnet host name branch only runs off Windows; on Windows it is unreachable.'; Platform = 'Windows'}
                @{Function = 'Install-DotNetEnvironment'; Mutator = 'StringLiteral'; Original = "'dotnet'"; Replacement = "''"; Reason = 'The dotnet host name branch only runs off Windows; on Windows it is unreachable.'; Platform = 'Windows'}
                @{Function = 'Install-DotNetEnvironment'; Mutator = 'ConditionalExpression'; Original = '$IsWindows'; Replacement = '$false'; Reason = 'Off Windows $IsWindows is already false, so forcing it changes nothing.'; Platform = 'Linux'}
                @{Function = 'Install-DotNetEnvironment'; Mutator = 'BlockStatement'; Original = "{'.zip'}"; Replacement = '{}'; Reason = 'The zip branch only runs on Windows; elsewhere it is unreachable.'; Platform = 'Linux'}
                @{Function = 'Install-DotNetEnvironment'; Mutator = 'StringLiteral'; Original = "'.zip'"; Replacement = "''"; Reason = 'The zip branch only runs on Windows; elsewhere it is unreachable.'; Platform = 'Linux'}
                @{Function = 'Install-DotNetEnvironment'; Mutator = 'BlockStatement'; Original = "{'dotnet.exe'}"; Replacement = '{}'; Reason = 'The dotnet.exe host name branch only runs on Windows; elsewhere it is unreachable.'; Platform = 'Linux'}
                @{Function = 'Install-DotNetEnvironment'; Mutator = 'StringLiteral'; Original = "'dotnet.exe'"; Replacement = "''"; Reason = 'The dotnet.exe host name branch only runs on Windows; elsewhere it is unreachable.'; Platform = 'Linux'}
            )
        }
        @{
            Name = 'DotNetReadiness'
            Module = 'lib/DotNetReadiness.psm1'
            Functions = @('Get-DotNetInstallation', 'Get-DotNetReadiness', 'Get-DotNetRuntimeRelease', 'Get-DotNetSdkRelease', 'Invoke-DotNetContainerPull', 'Invoke-DotNetReadinessHttp', 'Send-DotNetReadinessRequest')
            UnitTestFiles = @('unit/lib/DotNetReadiness.Tests.ps1')
            Break = 100
            Minutes = 2
            Equivalent = @(
                @{Function = 'Send-DotNetReadinessRequest'; Mutator = 'ConditionalExpression'; Original = '$Method -eq ''GET'''; Replacement = '$true'; Reason = 'A HEAD answer carries no body: reading its content returns the same empty string the HEAD branch assigns.'}
                @{Function = 'Send-DotNetReadinessRequest'; Mutator = 'BlockStatement'; Original = '{ $null }'; Replacement = '{}'; Reason = 'An if expression whose branch outputs nothing assigns null, exactly like the branch that outputs null.'}
                @{Function = 'Send-DotNetReadinessRequest'; Mutator = 'BlockStatement'; Original = '{ if ($response) { $response.Dispose() }; $request.Dispose(); $client.Dispose() }'; Replacement = '{}'; Reason = 'The request is sent and its answer read in full before the finally block runs; disposal only releases the pooled connection earlier, which no caller observes.'}
                @{Function = 'Send-DotNetReadinessRequest'; Mutator = 'ConditionalExpression'; Original = '$response'; Replacement = '$false'; Reason = 'The request is sent and its answer read in full before the finally block runs; disposing the client after it releases the connection the response used.'}
                @{Function = 'Send-DotNetReadinessRequest'; Mutator = 'BlockStatement'; Original = '{ $response.Dispose() }'; Replacement = '{}'; Reason = 'The request is sent and its answer read in full before the finally block runs; disposing the client after it releases the connection the response used.'}
            )
        }
        @{
            Name = 'EditorExtensions'
            Module = 'lib/EditorExtensions.psm1'
            Functions = @('ConvertFrom-EditorExtensionList', 'Export-EditorExtensionManifest', 'Find-DevelopmentEditor', 'Read-EditorExtensionManifest', 'Resolve-DevelopmentEditorCli', 'Sync-EditorExtensionManifest')
            UnitTestFiles = @('unit/lib/EditorExtensions.Tests.ps1')
            Break = 100
            Minutes = 2
            Equivalent = @(
                @{Function = 'Resolve-DevelopmentEditorCli'; Mutator = 'ConditionalExpression'; Original = '$IsWindows'; Replacement = '$true'; Reason = 'On Windows $IsWindows is already true, so forcing it changes nothing.'; Platform = 'Windows'}
            )
        }
        @{
            Name = 'EnvFileEditor'
            Module = 'lib/EnvFile.psm1'
            Functions = @('ConvertFrom-QuietEnvLiteral', 'Get-QuietEnvEncoding', 'Get-QuietEnvValue', 'Publish-QuietEnvFile', 'Read-QuietEnvText', 'Set-QuietEnvValue')
            UnitTestFiles = @('unit/lib/EnvFile.Tests.ps1')
            Break = 100
            Equivalent = @(
                @{Function = 'Publish-QuietEnvFile'; Mutator = 'BooleanLiteral'; Original = '!$IsWindows'; Replacement = '($IsWindows)'; Reason = 'Off Windows a mutant that skips the platform test retries only a failure whose errno is 5, 32 or 33 (EIO, EPIPE, EDOM), which no test can make a rename return. The Windows run, seeing Linux through Invoke-QuietTestAsPlatform, kills it.'; Platform = 'Linux'}
                @{Function = 'Publish-QuietEnvFile'; Mutator = 'ConditionalExpression'; Original = '!$IsWindows -or $attempt -ge 9 -or $code -notin @(5,32,33,1175)'; Replacement = '$true'; Reason = 'Off Windows the decision starts with !$IsWindows, which is true: it throws whatever follows, so this mutant changes nothing there. The Windows run kills it.'; Platform = 'Linux'}
                @{Function = 'Publish-QuietEnvFile'; Mutator = 'LogicalOperator'; Original = '-or'; Replacement = '-and'; Reason = 'Off Windows !$IsWindows is true, so the decision still throws unless a rename fails with errno 5, 32 or 33, which no test can make it return. The Windows run kills it.'; Platform = 'Linux'}
                @{Function = 'Publish-QuietEnvFile'; Mutator = 'EqualityOperator'; Original = '-ge'; Replacement = '-gt'; Reason = 'Off Windows the decision starts with !$IsWindows, which is true: it throws whatever follows, so this mutant changes nothing there. The Windows run kills it.'; Platform = 'Linux'}
                @{Function = 'Publish-QuietEnvFile'; Mutator = 'EqualityOperator'; Original = '-ge'; Replacement = '-lt'; Reason = 'Off Windows the decision starts with !$IsWindows, which is true: it throws whatever follows, so this mutant changes nothing there. The Windows run kills it.'; Platform = 'Linux'}
                @{Function = 'Publish-QuietEnvFile'; Mutator = 'ArrayDeclaration'; Original = '@(5,32,33,1175)'; Replacement = '@()'; Reason = 'Off Windows the decision starts with !$IsWindows, which is true: it throws whatever follows, so this mutant changes nothing there. The Windows run kills it.'; Platform = 'Linux'}
                @{Function = 'Publish-QuietEnvFile'; Mutator = 'BlockStatement'; Original = '5,32,33,1175'; Replacement = '{}'; Reason = 'Off Windows the decision starts with !$IsWindows, which is true: it throws whatever follows, so this mutant changes nothing there. The Windows run kills it.'; Platform = 'Linux'}
                @{Function='ConvertFrom-QuietEnvLiteral';Mutator='EqualityOperator';Original='-lt';Replacement='-le';Reason='Indexing a string one past its end reads $null in PowerShell, which matches neither a quote nor an escape, so the extra pass appends nothing and the unclosed-quote error is unchanged.'}
                @{Function='Set-QuietEnvValue';Mutator='ConditionalExpression';Original='[IO.File]::Exists($temporary)';Replacement='$true';Reason='The temporary file sits in a directory that was just created; File.Delete of an absent file there returns without error, so deleting unconditionally has the same effect.'}
                @{Function='Set-QuietEnvValue';Mutator='ConditionalExpression';Original='!$IsWindows';Replacement='$false';Platform='Windows';Reason='On Windows !$IsWindows is already false, so forcing it skips the same Unix file mode call.'}
                @{Function='Set-QuietEnvValue';Mutator='BlockStatement';Original='{[IO.File]::SetUnixFileMode($temporary,([IO.UnixFileMode]::UserRead -bor [IO.UnixFileMode]::UserWrite))}';Replacement='{}';Platform='Windows';Reason='The Unix file mode is never set on Windows, so emptying that branch cannot change a Windows run.'}
            )
        }
        @{
            Name = 'PowerShellReleases'
            Module = 'lib/PowerShellReleases.psm1'
            Functions = @('Get-QuietAlpinePowerShellPackage', 'Get-QuietPowerShellReleaseResources', 'New-QuietPowerShellResourcePlan', 'Update-QuietPowerShellCiLock', 'Invoke-QuietPowerShellReleaseHttp', 'Send-QuietPowerShellReleaseRequest')
            UnitTestFiles = @('unit/lib/PowerShellReleases.Tests.ps1')
            Break = 100
            Minutes = 3
            Equivalent = @(
                @{Function = 'Send-QuietPowerShellReleaseRequest'; Mutator = 'ConditionalExpression'; Original = '$Method -ceq ''GET'''; Replacement = '$true'; Reason = 'A HEAD answer carries no body: reading its content returns no bytes, the same empty array the HEAD branch keeps.'}
                @{Function = 'Send-QuietPowerShellReleaseRequest'; Mutator = 'BlockStatement'; Original = '{if($response){$response.Dispose()};$request.Dispose();$client.Dispose()}'; Replacement = '{}'; Reason = 'The request is sent and its answer read in full before the finally block runs; disposal only releases the pooled connection earlier, which no caller observes.'}
                @{Function = 'Send-QuietPowerShellReleaseRequest'; Mutator = 'ConditionalExpression'; Original = '$response'; Replacement = '$false'; Reason = 'The request is sent and its answer read in full before the finally block runs; disposing the client after it releases the connection the response used.'}
                @{Function = 'Send-QuietPowerShellReleaseRequest'; Mutator = 'BlockStatement'; Original = '{$response.Dispose()}'; Replacement = '{}'; Reason = 'The request is sent and its answer read in full before the finally block runs; disposing the client after it releases the connection the response used.'}
                @{Function = 'Update-QuietPowerShellCiLock'; Mutator = 'BlockStatement'; Original = '{[IO.File]::Delete($temporary)}'; Replacement = '{}'; Reason = 'Off Windows no test can make the move fail once the temporary file exists: a Unix rename replaces a read-only lock file. The Windows test that refuses the move kills it.'; Platform = 'Linux'}
                @{Function = 'Get-QuietAlpinePowerShellPackage'; Mutator = 'BooleanLiteral'; Original = '$false'; Replacement = '$true'; Reason = 'The first UTF8Encoding argument only controls the preamble emitted when encoding; the StreamReader decodes the same text.'}
                @{Function = 'Get-QuietAlpinePowerShellPackage'; Mutator = 'BlockStatement'; Original = '{$reader.Dispose()}'; Replacement = '{}'; Reason = 'The reader wraps an in-memory tar entry stream and holds no operating-system resource; disposal has no observable effect.'}
                @{Function = 'Get-QuietAlpinePowerShellPackage'; Mutator = 'BlockStatement'; Original = '{$tar.Dispose();$gzip.Dispose();$inputStream.Dispose()}'; Replacement = '{}'; Reason = 'The archive streams read an in-memory byte array and hold no operating-system resource; disposal has no observable effect.'}
                @{Function = 'Get-QuietPowerShellReleaseResources'; Mutator = 'EqualityOperator'; Original = '-gt'; Replacement = '-ge'; Reason = 'A preview or rc tag always carries a prerelease label, so its version never equals the stable version.'}
                @{Function = 'Get-QuietPowerShellReleaseResources'; Mutator = 'EqualityOperator'; Original = '-le'; Replacement = '-lt'; Reason = 'A preview or rc tag always carries a prerelease label, so its version never equals the stable version.'}
                @{Function = 'New-QuietPowerShellResourcePlan'; Mutator = 'EqualityOperator'; Original = '-le'; Replacement = '-lt'; Reason = 'A preview or rc version always carries a prerelease label, so it never equals the stable version.'}
            )
        }
        @{
            Name = 'WorkspaceJson'
            Module = 'lib/WorkspaceJson.psm1'
            Functions = @('Write-WorkspaceJson')
            UnitTestFiles = @('unit/lib/WorkspaceJson.Tests.ps1')
            Break = 100
        }
        @{
            Name = 'ToolingResults'
            Module = 'lib/ToolingResults.psm1'
            Functions = @('Get-QuietToolingResults')
            UnitTestFiles = @('unit/lib/ToolingResults.Tests.ps1')
            Break = 100
        }
        @{
            Name = 'WorkspaceLayout'
            Module = 'lib/WorkspaceLayout.psm1'
            Functions = @('Resolve-QuietWorkspacePath', 'Move-QuietWorkspaceProjects', 'Repair-QuietWorkspaceReferences')
            UnitTestFiles = @('unit/lib/WorkspaceLayout.Tests.ps1')
            Break = 100
            Equivalent = @(
                @{Function='Move-QuietWorkspaceProjects';Mutator='BlockStatement';Original='break';Replacement='';Reason='A file path or link target lies under at most one moved module directory: no destination is inside another source directory, so later moves never match once one has.'}
                @{Function='Move-QuietWorkspaceProjects';Mutator='ConditionalExpression';Original='$move.Project.Path -cne $name';Replacement='$true';Reason='When the previous path is the bare module name, this replacement is the same lookbehind rewrite applied unconditionally below, and the intermediate parent-relative rewrites match only text that it never touches.'}
            )
        }
        @{
            Name = 'ContainerRuntimeProbe'
            Module = 'lib/Probe-ContainerRuntime.psm1'
            Functions = @('Invoke-QuietScriptProbeContainerRuntime', 'Read-QuietRuntimeHostLines', 'Get-QuietRuntimeLibc', 'ConvertFrom-QuietOsRelease', 'New-QuietRuntimeProbeReport', 'Save-QuietRuntimeProbe', 'Get-QuietNativeExportString', 'Invoke-QuietRuntimeNativeProbe')
            UnitTestFiles = @('unit/lib/Probe-ContainerRuntime.Tests.ps1')
            Break = 100
            Equivalent = @(
                @{Function = 'Get-QuietNativeExportString'; Mutator = 'BlockStatement'; Original = '{[Runtime.InteropServices.NativeLibrary]::Free($handle)}'; Replacement = '{}'; Reason = 'Off Windows a loaded library does not lock its file, so leaving it loaded changes nothing a test can observe. The Windows run, where the loaded file cannot be removed, kills it.'; Platform = 'Linux'}
            )
        }
        @{
            Name = 'BinaryHeaders'
            Module = 'lib/BinaryHeaders.psm1'
            Functions = @('Get-QuietPeMachine', 'Get-QuietElfHeader')
            UnitTestFiles = @('unit/lib/BinaryHeaders.Tests.ps1')
            Break = 100
        }
        @{
            Name = 'PowerShellHostUnblock'
            Module = 'lib/Unblock-PowerShellHost.psm1'
            Functions = @('Invoke-QuietScriptUnblockPowerShellHost', 'Resolve-QuietPowerShellHostDirectory', 'Get-QuietMarkedHostFiles')
            UnitTestFiles = @('unit/lib/Unblock-PowerShellHost.Tests.ps1')
            Break = 100
            Equivalent = @(
                @{Function = 'Invoke-QuietScriptUnblockPowerShellHost'; Mutator = 'StringLiteral'; Original = "'Stop'"; Replacement = "''"; Reason = 'Every failure path is already terminating: named throws, .NET directory and file calls, and the adapters, whose Remove-Item runs with -ErrorAction Stop and whose Get-Item silences its own absence.'}
            )
        }
        @{
            Name = 'GalleryPackaging'
            Module = 'lib/Gallery.psm1'
            Functions = @('Copy-QuietGalleryCoreModule', 'Get-QuietGalleryModuleIdentity', 'Get-QuietGalleryModuleVersion', 'Get-QuietGalleryRemoteIdentity', 'Get-QuietGalleryVersion', 'New-QuietGalleryPreviewVersion', 'Read-QuietGalleryManifest', 'Read-QuietGalleryXml', 'Set-QuietGalleryStagedPrerelease', 'Test-QuietGalleryPackageSet', 'Read-QuietGalleryEntryBytes', 'Read-QuietGalleryEntryText', 'Get-QuietGalleryEntryHash', 'Read-QuietGalleryPackagePlan', 'Assert-QuietGalleryTargetSet', 'Get-QuietGalleryArchiveNames', 'ConvertTo-QuietGalleryDependency', 'Assert-QuietGalleryDependencies', 'Assert-QuietGalleryBuildOutputs', 'Assert-QuietGalleryReadyToRunImage', 'Assert-QuietGalleryReadyToRun', 'Assert-QuietGalleryCorePayload')
            UnitTestFiles = @('unit/lib/Gallery.Tests.ps1')
            Break = 100
            Minutes = 5
            Equivalent = @(
                @{Function = 'Read-QuietGalleryEntryBytes'; Mutator = 'BlockStatement'; Original = '{$stream.Dispose()}'; Replacement = '{}'; Reason = 'Disposing the read-only archive in the caller releases the file; an entry stream of a read-mode archive holds no other resource.'}
                @{Function = 'Get-QuietGalleryEntryHash'; Mutator = 'BlockStatement'; Original = '{$stream.Dispose()}'; Replacement = '{}'; Reason = 'Disposing the read-only archive in the caller releases the file; an entry stream of a read-mode archive holds no other resource.'}
                @{Function = 'Read-QuietGalleryEntryText'; Mutator = 'BlockStatement'; Original = '{$reader.Dispose()}'; Replacement = '{}'; Reason = 'The reader decodes an in-memory byte array and holds no operating-system resource; disposal has no observable effect.'}
                @{Function = 'Read-QuietGalleryEntryText'; Mutator = 'BooleanLiteral'; Original = '$false'; Replacement = '$true'; Reason = 'The first UTF8Encoding argument only controls the preamble emitted when encoding; the StreamReader decodes the same text.'}
                @{Function = 'Read-QuietGalleryXml'; Mutator = 'BlockStatement'; Original = '{$xmlReader.Dispose()}'; Replacement = '{}'; Reason = 'The XmlReader reads an in-memory StringReader and holds no operating-system resource; disposal has no observable effect.'}
                @{Function = 'Assert-QuietGalleryReadyToRunImage'; Mutator = 'BlockStatement'; Original = '{$pe.Dispose()}'; Replacement = '{}'; Reason = 'The PEReader reads an in-memory byte array and holds no operating-system resource; disposal has no observable effect.'}
            )
        }
        @{
            Name = 'CorePerformanceReport'
            Module = 'lib/New-CorePerformanceReport.psm1'
            Functions = @('Invoke-QuietScriptNewCorePerformanceReport', 'ConvertTo-QuietReportCell', 'Format-QuietReportRow', 'Format-QuietReportNumber', 'Get-QuietReportMedian', 'Format-QuietReportP95', 'Format-QuietReportRange', 'Get-QuietPerformanceManifestFiles', 'New-QuietPerformanceEvidence', 'Select-QuietPerformanceSummaryEntries', 'Add-QuietPerformanceManifest', 'Get-QuietPerformanceHostMode', 'New-QuietPerformanceRow', 'Add-QuietPerformanceScenarioLines', 'Add-QuietPerformanceProfiling', 'Add-QuietPerformanceWorkloads', 'Add-QuietPerformanceSummary', 'Add-QuietReportChart', 'Add-QuietReportWorkloadSections', 'New-QuietPerformanceReportDocument', 'Get-QuietPerformanceHtmlHead', 'Write-QuietPerformanceReportFiles', 'Write-QuietPerformanceReportManifest')
            UnitTestFiles = @('unit/lib/New-CorePerformanceReport.Tests.ps1')
            Break = 100
            Minutes = 11
            Equivalent = @(
                @{Function = 'Invoke-QuietScriptNewCorePerformanceReport'; Mutator = 'StringLiteral'; Original = "'All'"; Replacement = "''"; Reason = 'The suite is only ever compared with Git, so the All default and an empty default select the same rows, gaps and sections.'}
            )
        }
        @{
            Name = 'RuntimeTargets'
            Module = 'lib/RuntimeTargets.psm1'
            Functions = @('Get-QuietRuntimeTargets', 'Test-QuietReadyToRunImage', 'Assert-QuietRuntimePublication', 'Assert-QuietPtyPublications')
            UnitTestFiles = @('unit/lib/RuntimeTargets.Tests.ps1')
            Break = 100
        }
        @{
            Name = 'ModuleWorkstation'
            Module = 'lib/ModuleWorkstation.psm1'
            Functions = @('Get-ModuleWorkstationCacheRoot', 'Get-ModuleWorkstationStatus', 'Get-ModuleWorkstationArtifact', 'Save-ModuleWorkstationDownload', 'Install-ModuleWorkstationTool')
            UnitTestFiles = @('unit/lib/ModuleWorkstation.Tests.ps1')
            Break = 100
            Equivalent = @(
                @{Function='Get-ModuleWorkstationCacheRoot';Mutator='ConditionalExpression';Original='$IsWindows';Replacement='$true';Platform='Windows';Reason='On Windows $IsWindows is already true, so forcing it selects the same LOCALAPPDATA cache root.'}
                @{Function='Get-ModuleWorkstationCacheRoot';Mutator='StringLiteral';Original="'.local/share/QuietCli2/modules'";Replacement="''";Platform='Windows';Reason='The non-Windows cache root is never computed on Windows, so emptying its relative path cannot change a Windows run.'}
            )
        }
        @{
            Name = 'RuntimeDiagnosis'
            Module = 'lib/RuntimeDiagnosis.psm1'
            Functions = @('Get-QuietDiagnosisValue', 'Get-QuietRuntimeDiagnosis', 'Copy-QuietRuntimeProbeInputs')
            UnitTestFiles = @('unit/lib/RuntimeDiagnosis.Tests.ps1')
            Break = 100
        }
        @{
            Name = 'TextLines'
            Module = 'lib/TextLines.psm1'
            Functions = @('ConvertTo-QuietLfText')
            UnitTestFiles = @('unit/lib/TextLines.Tests.ps1')
            Break = 100
        }
        @{
            Name = 'ReleaseGit'
            Module = 'lib/ReleaseGit.psm1'
            Functions = @('Invoke-QuietReleaseGitOperation', 'Add-QuietReleaseCommitPaths')
            UnitTestFiles = @('unit/lib/ReleaseGit.Tests.ps1')
            Break = 100
        }
        @{
            Name = 'WorkBranchStart'
            Module = 'lib/Start-QuietWorkBranch.psm1'
            Functions = @('Invoke-QuietScriptStartQuietWorkBranch')
            UnitTestFiles = @('unit/lib/Start-QuietWorkBranch.Tests.ps1')
            Break = 100
            Minutes = 3
            Equivalent = @(
                @{Function = 'Invoke-QuietScriptStartQuietWorkBranch'; Mutator = 'StringLiteral'; Original = "'Stop'"; Replacement = "''"; Reason = 'Every failure path is already terminating: named throws, Import-Module -ErrorAction Stop and Get-FileHash on a verified leaf; no cmdlet emits a non-terminating error for the preference to promote.'}
            )
        }
        @{
            Name = 'WorkBranch'
            Module = 'lib/WorkBranch.psm1'
            Functions = @('Get-QuietWorkBranchKinds','Resolve-QuietWorkBranchName','Assert-QuietWorkBranchBase','Get-QuietWorkBranchStatusProblems','ConvertFrom-QuietWorkBranchLsRemote','Compare-QuietWorkBranchShelf')
            UnitTestFiles = @('unit/lib/WorkBranch.Tests.ps1')
            Break = 100
        }
        @{
            Name = 'MergedBranches'
            Module = 'lib/MergedBranches.psm1'
            Functions = @('Get-QuietMergedBranchRepository','ConvertFrom-QuietMergedBranchRefs','ConvertFrom-QuietMergedBranchPullRequests','ConvertTo-QuietMergedBranchRelation','Get-QuietMergedBranchDecision','Get-QuietMergedBranchConfigSections')
            UnitTestFiles = @('unit/lib/MergedBranches.Tests.ps1')
            Break = 100
            Equivalent = @(
                @{Function = 'ConvertFrom-QuietMergedBranchPullRequests'; Mutator = 'EqualityOperator'; Original = '-gt'; Replacement = '-ge'; Reason = 'A number listed twice throws before the comparison, so two pull requests never have equal numbers and the boundary is unreachable.'}
            )
        }
        @{
            Name = 'MergePullRequest'
            Module = 'lib/Merge-PullRequest.psm1'
            Functions = @('Get-QuietPullRequestBaseOid','Invoke-QuietMergePullRequest','Find-QuietPullRequestRun','Invoke-QuietCommitPullRequest')
            UnitTestFiles = @('unit/lib/Merge-PullRequest.Tests.ps1')
            Break = 100
            Minutes = 2
        }
        @{
            Name = 'PublishWorkspacePullRequest'
            Module = 'lib/Merge-PullRequest.psm1'
            Functions = @('Invoke-QuietPublishPullRequest')
            UnitTestFiles = @('unit/lib/Publish-WorkspacePullRequest.Tests.ps1')
            Break = 100
            Minutes = 2
        }
        @{
            Name = 'MergedOriginBranches'
            Module = 'lib/Remove-QuietMergedOriginBranches.psm1'
            Functions = @('Get-QuietMergedOriginBranchPlan')
            UnitTestFiles = @('unit/lib/Remove-QuietMergedOriginBranches.Tests.ps1')
            Break = 100
        }
        @{
            Name = 'GitHubActionReferences'
            Module = 'lib/GitHubActionReferences.psm1'
            Functions = @('Get-QuietGitHubActionFiles','ConvertFrom-QuietGitHubActionUses','Get-QuietGitHubActionRefKind','Format-QuietGitHubActionUses','Get-QuietGitHubActionRewrittenText')
            UnitTestFiles = @('unit/lib/GitHubActionReferences.Tests.ps1')
            Break = 100
        }
        @{
            Name = 'GitHubActionReleases'
            Module = 'lib/GitHubActionReleases.psm1'
            Functions = @('Invoke-QuietGitHubActionApi','Get-QuietGitHubActionLatestRelease','Assert-QuietGitHubActionTag','Read-QuietGitHubActionReleaseCatalog','Resolve-QuietGitHubActionReleases')
            UnitTestFiles = @('unit/lib/GitHubActionReleases.Tests.ps1')
            Break = 100
        }
        @{
            Name = 'GitHubActionUpdates'
            Module = 'lib/GitHubActionUpdates.psm1'
            Functions = @('ConvertTo-QuietGitHubActionVersion','Get-QuietGitHubActionComment','Get-QuietGitHubActionCurrentVersion','Get-QuietGitHubActionUpdate','Get-QuietGitHubActionWorkflowDocumentPath','Get-QuietGitHubActionReceiptText')
            UnitTestFiles = @('unit/lib/GitHubActionUpdates.Tests.ps1')
            Break = 100
        }
        @{
            Name = 'UpdateGitHubActions'
            Module = 'lib/Update-GitHubActions.psm1'
            Functions = @('Assert-QuietGitHubActionSourceCurrent')
            UnitTestFiles = @('unit/lib/Update-GitHubActions.Tests.ps1')
            Break = 100
        }
        @{
            Name = 'PerformanceStatistics'
            Module = 'lib/PerformanceStatistics.psm1'
            Functions = @('Get-QuietPerformanceRank','Get-QuietPerformanceStatistics')
            UnitTestFiles = @('unit/lib/PerformanceStatistics.Tests.ps1')
            Break = 100
        }
        @{
            Name = 'PerformanceWorkloads'
            Module = 'lib/PerformanceWorkloads.psm1'
            Functions = @('Get-QuietPerformanceMember','Get-QuietPerformanceItems','Get-QuietPerformanceNumbers','New-QuietPerformanceGroup','Get-QuietPerformanceHumanSamples','Get-QuietPerformanceVariantGroups','Get-QuietPerformanceWorkloadCatalog','Get-QuietPerformanceWorkloadRows','Get-QuietPerformanceRuntimeNote')
            UnitTestFiles = @('unit/lib/PerformanceWorkloads.Tests.ps1')
            Break = 100
            Minutes = 2
        }
        @{
            Name = 'PerformanceCharts'
            Module = 'lib/PerformanceCharts.psm1'
            Functions = @('ConvertTo-QuietChartText','ConvertTo-QuietChartXml','Format-QuietChartNumber','Get-QuietPerformanceChartSeries','Get-QuietPerformanceChartTitle','ConvertTo-QuietPerformanceMermaidChart','Get-QuietPerformanceChartCaption','ConvertTo-QuietPerformanceSvgChart','Get-QuietPerformanceWorkloadCoverage','Get-QuietCoverageText','ConvertTo-QuietPerformanceMermaidOverview','ConvertTo-QuietPerformanceSvgOverview')
            UnitTestFiles = @('unit/lib/PerformanceCharts.Tests.ps1')
            Break = 100
        }
        @{
            Name = 'CampaignReports'
            Module = 'lib/CampaignReports.psm1'
            Functions = @('Read-QuietCampaignEvidence','Get-QuietCampaignCharts')
            UnitTestFiles = @('unit/lib/CampaignReports.Tests.ps1')
            Inputs = @('lib/PerformanceCharts.psm1','lib/ScriptMutation.psm1')
            Break = 100
        }
        @{
            Name = 'AgentInstructions'
            Module = 'lib/AgentInstructions.psm1'
            Functions = @('Get-QuietAgentInstructionLimits','Get-QuietAgentInstructionFiles','Test-QuietAgentInstructionFiles','Format-QuietAgentInstructionTable')
            UnitTestFiles = @('unit/lib/AgentInstructions.Tests.ps1')
            Break = 100
        }
        @{
            Name = 'MutationCaches'
            Module = 'lib/MutationCaches.psm1'
            Functions = @('ConvertFrom-QuietMutationCacheKey','Get-QuietMutationCacheField','ConvertFrom-QuietMutationCacheListing','Read-QuietMutationCacheListing','Measure-QuietMutationCaches')
            UnitTestFiles = @('unit/lib/MutationCaches.Tests.ps1')
            Break = 100
        }
        @{
            Name = 'PullRequestCaches'
            Module = 'lib/PullRequestCaches.psm1'
            Functions = @('Get-QuietPullRequestCaches','Remove-QuietPullRequestCaches')
            UnitTestFiles = @('unit/lib/PullRequestCaches.Tests.ps1')
            Break = 100
        }
        @{
            Name = 'GitHubCiLinuxMatrix'
            Module = 'lib/GitHubCi.psm1'
            Functions = @('Get-GitHubCiLinuxMatrix')
            UnitTestFiles = @('unit/lib/GitHubCi.Tests.ps1')
            Break = 100
        }
        @{
            Name = 'ContainerScriptsTests'
            Module = 'lib/ContainerScriptsTests.psm1'
            Functions = @('Get-QuietContainerScriptsTestsImage', 'Get-QuietContainerScriptsTestsArguments', 'Get-QuietContainerScriptsTestsPrepareCommand', 'Invoke-QuietContainerScriptsTestsProcess', 'Get-QuietContainerScriptsTestsImageIdentity', 'New-QuietContainerScriptsTestsStage', 'Read-QuietContainerScriptsTestsReport', 'Invoke-QuietContainerScriptsTests')
            UnitTestFiles = @('unit/lib/ContainerScriptsTests.Tests.ps1')
            # The image guard reads the workflow pin and the SDK of global.json in every slot.
            Inputs = @('.github/workflows/tooling-ci.yml', 'global.json')
            Break = 100
            Minutes = 2
            Equivalent = @(
                @{Function='Invoke-QuietContainerScriptsTests';Mutator='EqualityOperator';Original='-lt';Replacement='-le';Reason='The guest status refresh compares a stopwatch reading with two seconds; a reading of exactly two seconds cannot be observed, so -lt and -le behave alike.'}
            )
        }
        @{
            Name = 'ContainerConfiguration'
            Module = 'lib/ContainerConfiguration.psm1'
            Functions = @('Read-QuietContainerConfigurationFile', 'Get-QuietContainerConfiguration', 'Resolve-QuietContainerRuntime', 'Use-QuietContainerMachine', 'Format-QuietContainerMachineText')
            UnitTestFiles = @('unit/lib/ContainerConfiguration.Tests.ps1')
            # The tests read the checkout's own .container.yaml and load the pinned YamlDotNet its lock names.
            Inputs = @('.container.yaml', 'src/Core/src/FrenchExDev2.QuietCli.Core.PoSh/resources/dependencies.lock.json')
            Break = 100
            Equivalent = @(
                @{Function = 'Get-QuietContainerConfiguration'; Mutator = 'ConditionalExpression'; Original = '$settings.Contains(''ScriptsTests'')'; Replacement = '$true'; Reason = 'Without the key, the ordered dictionary returns null for ScriptsTests: its Keys are null and the loop merges nothing, as when the test is false.'}
                @{Function = 'Use-QuietContainerMachine'; Mutator = 'BlockStatement'; Original = 'return $null'; Replacement = 'return'; Reason = 'Every caller assigns the result: returning nothing and returning null both assign null.'}
            )
        }
        @{
            Name = 'WslConfiguration'
            Module = 'lib/WslConfiguration.psm1'
            Functions = @('ConvertFrom-QuietWslIni', 'Get-QuietWslTemplateText', 'Get-QuietWslTemplate', 'Invoke-QuietWslCommand', 'Get-QuietWslDistribution', 'Stop-QuietWslDistribution', 'Read-QuietWslDistributionFile', 'Write-QuietWslDistributionFile', 'Read-QuietWslWindowsFile', 'Write-QuietWslWindowsFile', 'Get-QuietWslDistributionCompletion', 'Invoke-QuietScriptSetWslConfiguration', 'ConvertTo-QuietWslLocalTemplateText', 'Invoke-QuietScriptNewWslTemplate', 'Get-QuietWslRegisteredCompletion')
            UnitTestFiles = @('unit/lib/WslConfiguration.Tests.ps1')
            Break = 100
            Minutes = 2
        }
        @{
            Name = 'Podman'
            Module = 'lib/Podman.psm1'
            Functions = @('Get-QuietPodmanWslDistributionName', 'Invoke-QuietPodmanCommand', 'Get-QuietPodmanMachineName', 'Get-QuietPodmanMachineCompletion', 'Get-QuietPodmanMachine', 'Invoke-QuietPodmanStep', 'Invoke-QuietScriptNewPodmanMachine', 'Invoke-QuietScriptSetPodmanMachine', 'Resolve-QuietPodmanMachineName', 'Get-QuietPodmanMachineLifecyclePlan', 'Invoke-QuietPodmanMachinePlan', 'Invoke-QuietScriptStartPodmanMachine', 'Invoke-QuietScriptStopPodmanMachine', 'Invoke-QuietScriptRestartPodmanMachine', 'Invoke-QuietScriptSwitchPodman')
            UnitTestFiles = @('unit/lib/Podman.Tests.ps1')
            # One test reads the checkout's shared machine template by default.
            Inputs = @('.wsl/podman-machine-default.wsl.conf')
            Break = 100
            Minutes = 2
        }
        @{
            Name = 'InvokeScriptsMutation'
            Module = 'lib/Invoke-ScriptsMutation.psm1'
            # The journal, deadline and stop-report helpers. The launcher and the worker, which drive processes and slots, stay out.
            Functions = @('Get-QuietScriptsMutationDeadline', 'Add-QuietScriptsMutantJournal', 'Read-QuietScriptsMutantJournal', 'Get-QuietScriptsMutationJournalProgress', 'New-QuietScriptsMutationStopReport', 'Write-QuietScriptsMutationReports')
            UnitTestFiles = @('unit/lib/Invoke-ScriptsMutation.Tests.ps1')
            Break = 100
            Minutes = 4
        }
    )
}