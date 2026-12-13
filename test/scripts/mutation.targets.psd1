# Mutation targets of Invoke-ScriptsMutation.ps1. Module is relative to the scripts root, UnitTestFiles to test/scripts.
# Break 100 requires every non-equivalent mutant to be killed and at least one executed mutant.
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
            Functions = @('Invoke-QuietScriptFixWindowsDefender')
            UnitTestFiles = @('unit/lib/Fix-WindowsDefender.Tests.ps1')
            Break = 100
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
            Break = 100
        }
        @{
            Name = 'CommitWorkflowDocumentation'
            Module = 'lib/Commit-Workspace.psm1'
            Functions = @('Test-QuietCommitWorkflowChanges', 'Invoke-QuietWorkspaceRegistry', 'Invoke-WorkspaceChecksForCommit')
            UnitTestFiles = @('unit/lib/Commit-Workspace.Tests.ps1')
            Break = 100
        }
        @{
            Name = 'WorkflowDocumentation'
            Module = 'lib/WorkflowDocumentation.psm1'
            Functions = @('Get-QuietWorkflowScriptPaths','Format-QuietWorkflowLiteral')
            UnitTestFiles = @('unit/lib/GitHubWorkflowMap.Tests.ps1')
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
            Functions = @('ConvertTo-QuietScriptsXmlText','Protect-QuietScriptsTestResult','Get-QuietScriptsTestPlan','Get-QuietScriptsTestValue','Test-QuietScriptsPathWithin','Resolve-QuietScriptsTestPath','Get-QuietScriptsCoverageTargets','New-QuietScriptsPesterConfiguration','ConvertTo-QuietScriptsTestCount','ConvertTo-QuietScriptsTestReport','New-QuietScriptsTestStatus','Update-QuietScriptsTestStatus','Get-QuietScriptsTestExitCode','Test-QuietScriptsTestsApplicable')
            UnitTestFiles = @('unit/lib/ScriptsTests.Tests.ps1')
            Break = 100
            Equivalent = @(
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
            # Equivalent mutants: the tests cannot tell them apart, for the reason given. A stale entry fails the run.
            Equivalent = @(
                @{Function = 'Compare-QuietScriptAnalysisBaseline'; Mutator = 'ConditionalExpression'; Original = '$expected.ContainsKey($key)'; Replacement = '$true'; Reason = 'Outside strict mode a missing key reads as null, whose Count is 0; the guard only keeps the module strict-mode safe.'}
                @{Function = 'Compare-QuietScriptAnalysisBaseline'; Mutator = 'ConditionalExpression'; Original = '$actual.ContainsKey($key)'; Replacement = '$true'; Reason = 'Outside strict mode a missing key reads as null, whose Count is 0; the guard only keeps the module strict-mode safe.'}
            )
        }
        @{
            Name = 'ScriptMutation'
            Module = 'lib/ScriptMutation.psm1'
            Functions = @('Get-QuietScriptMutants','New-QuietScriptMutantSource','Get-QuietScriptMutantStatus','Get-QuietScriptMutantTimeout','Get-QuietScriptMutationFocus','Measure-QuietScriptMutationScore','Read-QuietScriptMutationTargets','Select-QuietScriptMutationEquivalents','New-QuietScriptMutationReport','ConvertTo-QuietScriptMutationMarkdown','Assert-QuietScriptMutationShards')
            UnitTestFiles = @('unit/lib/ScriptMutation.Tests.ps1','unit/lib/ScriptMutators.Tests.ps1')
            Break = 100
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
        }
        @{
            Name = 'CompanionWorkflows'
            Module = 'lib/CompanionWorkflows.psm1'
            Functions = @('Get-QuietCompanionProfiles','Get-QuietCompanionWorkflowDefinitions','Sync-QuietCompanionWorkflows','Assert-QuietCompanionProfile')
            UnitTestFiles = @('unit/lib/CompanionWorkflows.Tests.ps1')
            Equivalent = @(
                @{Function='Sync-QuietCompanionWorkflows';Mutator='StringLiteral';Original="'Synchronize the companion checkboxes'";Replacement="''";Reason='The ShouldProcess action text changes only the prompt label. Preview still writes nothing and an accepted operation writes the same bytes.'}
                @{Function = 'Sync-QuietCompanionWorkflows'; Mutator = 'StringLiteral'; Original = "'Synchronize companion workflow'"; Replacement = "''"; Reason = 'ShouldProcess action text is only shown by the host under -WhatIf or -Confirm; no result depends on it.'}
            )
            # YamlDotNet is resolved through Core's dependency lock.
            Inputs = @('src/Core/src/FrenchExDev2.QuietCli.Core.PoSh/resources/dependencies.lock.json')
            Break = 100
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
            Functions = @('Get-QuietScriptsTestFiles','Get-QuietScriptsImpact','Resolve-QuietScriptsCiSelection')
            UnitTestFiles = @('unit/lib/ScriptsImpact.Tests.ps1')
            Break = 100
        }
        @{
            Name = 'ScriptMutationCache'
            Module = 'lib/ScriptMutationCache.psm1'
            Functions = @('Get-QuietScriptMutationSha256','Get-QuietScriptMutationFilesDigest','Get-QuietScriptMutationTreeFiles','Get-QuietScriptMutationTestFingerprint','Get-QuietScriptMutationSourceFingerprint','Get-QuietScriptMutationSourceFiles','Get-QuietScriptMutationInputsFingerprint','Get-QuietScriptMutationInputFiles','Get-QuietScriptMutationTargetFingerprint','Get-QuietScriptMutantCacheKeys','Get-QuietScriptMutantCachePath','Read-QuietScriptMutationCacheDocument','Get-QuietScriptMutationCacheValue','Read-QuietScriptMutantCache','Write-QuietScriptMutantCache','Get-QuietScriptMutationBaselineKey','Read-QuietScriptMutationBaseline','Write-QuietScriptMutationBaseline','Remove-QuietScriptMutantCacheUnused')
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
                @{Function = 'Receive-QuietScriptsMutationJob'; Mutator = 'BlockStatement'; Original = '{$null}'; Replacement = '{}'; Reason = 'A failed read assigns nothing, which leaves the saved result null exactly as the catch value does.'}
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
            Functions = @('Invoke-QuietScriptTestWorkspacePackage')
            UnitTestFiles = @('unit/lib/Test-WorkspacePackage.Tests.ps1')
            Break = 100
            Equivalent = @(
                @{Function = 'Invoke-QuietScriptTestWorkspacePackage'; Mutator = 'StringLiteral'; Original = "'Stop'"; Replacement = "''"; Reason = 'Every failure path is already terminating: named throws, Import-Module -ErrorAction Stop and .NET exceptions; the package listings emit no non-terminating error for the preference to promote.'}
                @{Function = 'Invoke-QuietScriptTestWorkspacePackage'; Mutator = 'ConditionalExpression'; Original = '$total -gt $ExpectedBytes'; Replacement = '$false'; Reason = 'The .NET ZIP reader never returns more than the central-directory size of an entry, so decompressed data never exceeds the validated length; the bound is defense in depth.'}
                @{Function = 'Invoke-QuietScriptTestWorkspacePackage'; Mutator = 'BlockStatement'; Original = "{throw 'ArchiveActualSizeLimit'}"; Replacement = '{}'; Reason = 'Unreachable with the .NET ZIP reader, which stops at the central-directory size; defense in depth.'}
                @{Function = 'Invoke-QuietScriptTestWorkspacePackage'; Mutator = 'BlockStatement'; Original = "throw 'ArchiveActualSizeLimit'"; Replacement = ''; Reason = 'Unreachable with the .NET ZIP reader, which stops at the central-directory size; defense in depth.'}
                @{Function = 'Invoke-QuietScriptTestWorkspacePackage'; Mutator = 'StringLiteral'; Original = "'ArchiveActualSizeLimit'"; Replacement = "''"; Reason = 'Unreachable with the .NET ZIP reader, which stops at the central-directory size; defense in depth.'}
                @{Function = 'Invoke-QuietScriptTestWorkspacePackage'; Mutator = 'BlockStatement'; Original = '{$hash.Dispose()}'; Replacement = '{}'; Reason = 'Releasing the incremental hash only frees native resources earlier; the computed digest is already returned.'}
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
            Functions = @('Get-QuietPackageVersionElementPattern','ConvertTo-QuietTfm','Test-QuietTfmCompatible','Test-QuietPackageCompatible','Compare-QuietSemVer','Test-QuietPackageVersionLiteral','Invoke-QuietPackageParallel','Resolve-QuietDotNet','Get-QuietCsprojFiles','Get-QuietPackageInventory','Read-QuietProjectPins','Read-QuietPackageVersionElement','Get-QuietPackageVersionElements','Set-QuietPackageVersion','Read-QuietPackageTfms','Get-QuietPackageTfmKey','Get-QuietPackageTfms','Add-QuietPackageTfmsParallel','Read-QuietNuGetVersions','Get-QuietNuGetVersions','Write-QuietPackageRow','Invoke-QuietScriptUpdatePackages')
            UnitTestFiles = @('unit/lib/Update-Packages.Tests.ps1')
            Break = 100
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
            Functions = @('Get-QuietReleaseCheckState', 'Get-QuietReleasePullRequestDecision', 'Wait-QuietReleaseInterval', 'Write-QuietReleaseFlowState', 'Read-QuietReleaseFlowState', 'Get-QuietReleaseFlowPhaseNames', 'Invoke-QuietReleaseFlow')
            UnitTestFiles = @('unit/lib/ReleaseFlow.Tests.ps1')
            Break = 100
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
            Name = 'RuntimeTargets'
            Module = 'lib/RuntimeTargets.psm1'
            Functions = @('Get-QuietRuntimeTargets', 'Get-QuietElfHeader', 'Test-QuietReadyToRunImage', 'Assert-QuietRuntimePublication', 'Assert-QuietPtyPublications')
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
        }
        @{
            Name = 'PublishWorkspacePullRequest'
            Module = 'lib/Merge-PullRequest.psm1'
            Functions = @('Invoke-QuietPublishPullRequest')
            UnitTestFiles = @('unit/lib/Publish-WorkspacePullRequest.Tests.ps1')
            Break = 100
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
        }
        @{
            Name = 'PerformanceCharts'
            Module = 'lib/PerformanceCharts.psm1'
            Functions = @('ConvertTo-QuietChartText','ConvertTo-QuietChartXml','Format-QuietChartNumber','Get-QuietPerformanceChartSeries','Get-QuietPerformanceChartTitle','ConvertTo-QuietPerformanceMermaidChart','Get-QuietPerformanceChartCaption','ConvertTo-QuietPerformanceSvgChart','Get-QuietPerformanceWorkloadCoverage','Get-QuietCoverageText','ConvertTo-QuietPerformanceMermaidOverview','ConvertTo-QuietPerformanceSvgOverview')
            UnitTestFiles = @('unit/lib/PerformanceCharts.Tests.ps1')
            Break = 100
            Equivalent = @(
                @{Function='ConvertTo-QuietPerformanceMermaidChart';Mutator='StringLiteral';Original='"`n"';Replacement="''";Platform='Linux';Reason='AppendLine emits LF on Linux and sanitized chart values contain no CRLF, so this replacement is never used.'}
                @{Function='ConvertTo-QuietPerformanceMermaidOverview';Mutator='StringLiteral';Original='"`n"';Replacement="''";Platform='Linux';Reason='AppendLine emits LF on Linux and sanitized chart values contain no CRLF, so this replacement is never used.'}
            )
        }
        @{
            Name = 'CampaignReports'
            Module = 'lib/CampaignReports.psm1'
            Functions = @('Read-QuietCampaignEvidence','Get-QuietCampaignCharts')
            UnitTestFiles = @('unit/lib/CampaignReports.Tests.ps1')
            Inputs = @('lib/PerformanceCharts.psm1','lib/ScriptMutation.psm1')
            Break = 100
        }
    )
}
