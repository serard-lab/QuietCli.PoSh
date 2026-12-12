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
            Functions = @('Test-QuietCommitWorkflowChanges', 'Invoke-WorkspaceChecksForCommit')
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
