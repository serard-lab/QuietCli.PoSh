#requires -Version 7.6
function Invoke-QuietToolingTests {
    <#
    .SYNOPSIS
    Qualifies repository automation independently of the Core product suite.
    .PARAMETER WorkspaceRoot
    Checkout containing the selected automation and business-package subjects.
    .PARAMETER OnProgress
    Callback receiving classified case progress and cumulative counts.
    .PARAMETER RunDirectory
    Owned reports; filtered runs remain explicitly partial.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$WorkspaceRoot,[scriptblock]$OnProgress,[Parameter(Mandatory)][string]$RunDirectory)
    $toolingRoot=$PSScriptRoot
    & (Get-Module FrenchExDev2.QuietCli.Core.Tests.PoSh) {
        param($WorkspaceRoot,$OnProgress,$RunDirectory,$toolingRoot)
        $coreTestsRoot=[IO.Path]::Combine($WorkspaceRoot,'src/Core/test/FrenchExDev2.QuietCli.Core.Tests.PoSh')
        $fixture=[IO.Path]::Combine($coreTestsRoot,'lib/fixture/QuietCli.Fixture.dll')
        $dotnet=(Get-Command dotnet -CommandType Application|Select-Object -First 1).Source
        $performance=[Collections.Generic.List[object]]::new()
        $galleryEvidence=[Collections.Generic.List[object]]::new()
        $integration=[Collections.Generic.List[object]]::new()
        $testScope=@{TtyExcluded=0}
        $cases=[ordered]@{}
        $cases['CI scales by affected suites with verified merge reuse and intermediate caches']={Test-QuietCiScalability -WorkspaceRoot $WorkspaceRoot -RunDirectory $RunDirectory}
        $cases['test case classifications are complete explicit and fail closed before filtering']={Test-QuietCaseMetadata -WorkspaceRoot $WorkspaceRoot -RunDirectory $RunDirectory}
        $cases['test execution declarations preserve barriers and bounded isolated workers']={Test-QuietCaseScheduling -WorkspaceRoot $WorkspaceRoot -RunDirectory $RunDirectory}
        $cases['CI optimization preserves Core prerequisites, parallel isolation and qualified checkpoints']={
            . ([IO.Path]::Combine($toolingRoot,'CompanionReports.Tests.ps1'))
            $receipts=Test-QuietCompanionReportAggregation -WorkspaceRoot $WorkspaceRoot -RunDirectory $RunDirectory
            Write-WorkspaceJson ([IO.Path]::Combine($RunDirectory,'companion-reports-campaign.json')) $receipts
            Test-QuietCiOptimization -WorkspaceRoot $WorkspaceRoot -RunDirectory $RunDirectory
        }
        $cases['CI failure regressions reject empty Docker parents and skipped profiling uploads']={Test-QuietCiFailureRegression -WorkspaceRoot $WorkspaceRoot -RunDirectory $RunDirectory}
        $cases['workspace project discovery keeps suite modes and package publication policy separate']={Test-QuietWorkspaceProjects -WorkspaceRoot $WorkspaceRoot -RunDirectory $RunDirectory}
        $cases['commit workspace documentation gates, script/doc drift and the -WhatIf/commit-once/no-remote contract']={Test-QuietCommitWorkspace -WorkspaceRoot $WorkspaceRoot -RunDirectory $RunDirectory}
        $cases['Alpine image recipe installs locked PowerShell and separates its runtime from the SDK']={Test-QuietCiImageRecipe -WorkspaceRoot $WorkspaceRoot -RunDirectory $RunDirectory}
        $cases['CI evidence preserves binary traces and rejects tampered mandatory profiles']={$performance.Add((Test-QuietEvidenceBundle -WorkspaceRoot $WorkspaceRoot -RunDirectory $RunDirectory))}
        $cases['development workstation host properties and installer policy mutations']={Test-QuietDevelopmentWorkstation -WorkspaceRoot $WorkspaceRoot -RunDirectory $RunDirectory}
        $cases['Gallery previews preserve source identities, Core-only packages and offline publication boundaries']={
        . ([IO.Path]::Combine($coreTestsRoot,'GalleryPreview.Tests.ps1'))
        $previewSummary=Invoke-QuietGalleryPreviewTests -WorkspaceRoot $WorkspaceRoot -RunDirectory $RunDirectory
        if($previewSummary.Failed){throw ($previewSummary.Cases|Where-Object State -EQ Failed|ConvertTo-Json -Depth 5 -Compress)}
    }
        $cases['GitHub CI separates native containers, Docker fallback and workstation launchers']={Test-QuietGitHubCi -WorkspaceRoot $WorkspaceRoot -RunDirectory $RunDirectory}
        $cases['CI companion declarations separate integration suites and scale without workflow branches']={Test-QuietCiCompanions -WorkspaceRoot $WorkspaceRoot -RunDirectory $RunDirectory}
        $cases['GitHub CI JSON receipts create missing parents and preserve preview boundaries']={Test-QuietGitHubCiJsonReceipts -WorkspaceRoot $WorkspaceRoot -RunDirectory $RunDirectory}
        $cases['GitHub CI companion helpers load privately without caller profile dependencies']={Test-QuietCompanionHelperScope -WorkspaceRoot $WorkspaceRoot -RunDirectory $RunDirectory}
        $cases['GitHub CI container inputs include docs and restored packages without secrets or path escapes']={Test-QuietContainerInputs -WorkspaceRoot $WorkspaceRoot -RunDirectory $RunDirectory}
        $cases['solution build catalogue discovers new consumers and rejects malformed distributions']={Test-QuietWorkspaceBuildProjects -WorkspaceRoot $WorkspaceRoot -RunDirectory $RunDirectory}
        $cases['ReadyToRun builds and loads the matching RID and CLR with portable fallbacks']={Test-QuietReadyToRun -WorkspaceRoot $WorkspaceRoot -RunDirectory $RunDirectory}
        $cases['script layout enforces entry points libraries imports and IO paths']={
            . ([IO.Path]::Combine($toolingRoot,'ScriptLayout.Tests.ps1'))
            $null=Test-QuietScriptLayoutContract -WorkspaceRoot $WorkspaceRoot -RunDirectory $RunDirectory
        }
        $cases['automation contracts require available runtimes accurate workflow graphs and safe previews']={Test-QuietAutomationContracts -WorkspaceRoot $WorkspaceRoot -RunDirectory $RunDirectory}
        $cases['automation report streaming preserves Unicode fragments and bounded diagnostic tails']={Test-QuietReportStreaming -WorkspaceRoot $WorkspaceRoot -RunDirectory $RunDirectory}
        $cases['automation objective comments are inert and library loading stays silent']={Test-QuietObjectiveOutput -WorkspaceRoot $WorkspaceRoot -RunDirectory $RunDirectory}
        $cases['automation resource and script review gates inspect the prepared index']={Test-QuietResourceCommitChecks -WorkspaceRoot $WorkspaceRoot -RunDirectory $RunDirectory}
        $cases['automation commit pipeline checks staged workflow and preview contracts']={Test-QuietAutomationCommitChecks -WorkspaceRoot $WorkspaceRoot -RunDirectory $RunDirectory}
        $cases['native mutation refuses a mismatched guest before invoking a compiler']={
        $directory=[IO.Path]::Combine($WorkspaceRoot,'artifacts/mutation-platform-tests/'+[guid]::NewGuid().ToString('N'))
        [void][IO.Directory]::CreateDirectory($directory)
        $actual=[Runtime.InteropServices.RuntimeInformation]::RuntimeIdentifier
        $wrong=if($actual -ceq 'linux-arm64'){'linux-x64'}else{'linux-arm64'}
        $script=[IO.Path]::Combine($WorkspaceRoot,'src/Core/test/FrenchExDev2.QuietCli.Core.Tests.PoSh/native-tests/Invoke-PtyMutation.ps1')
        Import-Module ([IO.Path]::Combine($WorkspaceRoot,'scripts/lib/Ci.Process.psm1')) -DisableNameChecking -ErrorAction Stop
        $r=Invoke-CiProcess -FilePath pwsh -ArgumentList @('-NoProfile','-File',$script,'-WorkspaceRoot',$WorkspaceRoot,'-RunDirectory',$directory,'-CompilerPath','missing-compiler-must-not-run','-ExpectedRuntimeIdentifier',$wrong,'-Worker') -TimeoutSeconds 60 -OnOutput {param($e,$s)}
        Assert-QuietEqual $r.Outcome Failed
        $summary=Get-Content ([IO.Path]::Combine($directory,'summary.json')) -Raw -Encoding utf8|ConvertFrom-Json
        if($summary.State.Error -notlike '*NativeMutationRuntimeMismatch*'){throw 'Wrong guest was not rejected before compiler discovery'}
        Assert-QuietEqual $summary.Mutation.Selected 0
        Assert-QuietEqual (Test-Path ([IO.Path]::Combine($directory,'inputs.json'))) $false
    }
        $cases['GitHub CI excludes native TTY campaigns and has no dangling job dependencies']={
        $productWorkflow=$null;$toolingWorkflow=$null
        $null=[Reflection.Assembly]::LoadFrom([IO.Path]::Combine($WorkspaceRoot,'src/Core/src/FrenchExDev2.QuietCli.Core.PoSh/resources/yaml/YamlDotNet.dll'))
        $parser=[YamlDotNet.Serialization.DeserializerBuilder]::new().Build()
        foreach($file in Get-ChildItem -LiteralPath ([IO.Path]::Combine($WorkspaceRoot,'.github/workflows')) -Filter '*.yml'){
            $reader=[IO.StringReader]::new([IO.File]::ReadAllTextAsync($file.FullName,[Text.Encoding]::UTF8).GetAwaiter().GetResult())
            try{$workflow=$parser.Deserialize($reader,[object])}finally{$reader.Dispose()}
            $jobs=$workflow['jobs']
            if($file.Name -ceq 'ci.yml'){$productWorkflow=$workflow}
            if($file.Name -ceq 'tooling-ci.yml'){$toolingWorkflow=$workflow}
            foreach($name in $jobs.Keys){
                if($name -match '(?i)pty|tty'){throw 'NativeTtyJobStillScheduled'}
                foreach($dependency in @($jobs[$name]['needs'])){
                    if($dependency -and !$jobs.ContainsKey($dependency)){throw ('DanglingJobDependency: '+$dependency)}
                }
                foreach($step in @($jobs[$name]['steps'])){
                    if(!$step){continue}
                    $command=[string]$step['run']
                    if($command -match 'Invoke-PtyMutation|Probe-Independent|Invoke-ContainerCi[^\r\n]+-Suite Mutation'){throw 'NativeTtyCampaignStillScheduled'}
                }
            }
            if($file.Name -ceq 'ci.yml'){
                foreach($name in @('windows','linux-result')){
                    $runs=@($jobs[$name]['steps']|ForEach-Object {[string]$_['run']}) -join "`n"
                    if(!$runs.Contains('SkipTty=$true')){throw ('TtyScopeNotForwarded: '+$name)}
                }
                $gate=@($jobs['qualification-gate']['steps']|ForEach-Object {[string]$_['run']}) -join "`n"
                if($gate -notmatch '(?<!\S)-MutationResult\s+skipped(?=\s|$)' -or $gate -notmatch '(?<!\S)-SkipTty(?=\s|$)'){throw 'TtyGateExclusionNotExplicit'}
                if(@($jobs['qualification-gate']['needs']) -cnotcontains 'performance-results' -or $gate -notmatch '-PerformanceResult \$env:PERFORMANCE_RESULT'){throw 'PerformanceEvidenceMustGateQualification'}
                foreach($trigger in @('workflow_call','workflow_dispatch')){
                    $option=$workflow['on'][$trigger]['inputs']['collect_performance']
                    if(!$option -or $option['type'] -cne 'boolean' -or [string]$option['default'] -cne 'true'){throw 'PerformanceMustBeEnabledByDefault'}
                }
                $assertAggregationScope={
                    param([string]$condition)
                    $condition=$condition.Trim()
                    if($condition.StartsWith('${{') -and $condition.EndsWith('}}')){$condition=$condition.Substring(3,$condition.Length-5).Trim()}
                    if($condition -cnotmatch '(?<![\w.])always\(\)'){throw 'PerformanceAggregationFailureReportsRequired'}
                    if($condition -cnotmatch "\A(?:(?:always\(\)|inputs\.qualification_mode|inputs\.images_only|inputs\.collect_performance|needs\.linux-matrix\.outputs\.has_core|'true'|'false'|'full'|'')|&&|\|\||==|!=|!|[()]|\s)+\z"){throw 'PerformanceAggregationConditionInvalid'}
                    $expression=$condition.Replace('always()','$true').Replace('inputs.qualification_mode','$qualificationMode').Replace('inputs.images_only','$imagesOnly').Replace('inputs.collect_performance','$collectPerformance').Replace('needs.linux-matrix.outputs.has_core','$hasCore').Replace('&&',' -and ').Replace('||',' -or ').Replace('==',' -eq ').Replace('!=',' -ne ').Replace('!',' -not ')
                    $evaluate=[scriptblock]::Create($expression)
                    foreach($qualificationMode in @('','full','smoke','build','unknown')){foreach($imagesOnly in @($false,$true)){foreach($collectPerformance in @($false,$true)){foreach($hasCore in @('true','false','','unknown')){
                        $expected=$qualificationMode -cin @('','full') -and !$imagesOnly -and $collectPerformance -and $hasCore -ceq 'true'
                        if([bool](& $evaluate) -ne $expected){throw 'PerformanceAggregationScopeChanged'}
                    }}}}
                }
                $aggregationCondition=[string]$jobs['performance-results']['if']
                & $assertAggregationScope $aggregationCondition
                $aggregationDamages=@($aggregationCondition.Replace('!inputs.images_only && ',''),$aggregationCondition.Replace('inputs.collect_performance && ',''),$aggregationCondition.Replace("needs.linux-matrix.outputs.has_core == 'true'","'true' == 'true'"),$aggregationCondition.Replace('always() && ',''))
                foreach($damaged in $aggregationDamages){
                    $rejected=$false;try{& $assertAggregationScope $damaged}catch{$rejected=$true}
                    if(!$rejected){throw 'PerformanceAggregationGuardMutantSurvived'}
                }
                Write-WorkspaceJson ([IO.Path]::Combine($RunDirectory,'ci-performance-aggregation-scope.json')) @{ScopeProperties=80;GuardMutantsRejected=4;CachePreparationProducesQualification=$false}
                foreach($name in @('windows','linux-result')){
                    $runs=@($jobs[$name]['steps']|ForEach-Object {[string]$_['run']}) -join "`n"
                    if($runs.Contains('if($env:QUIETCLI_SUITE -ne ''Git'')')){throw ('UnconditionalProfiling: '+$name)}
                    $reportSteps=@($jobs[$name]['steps']|Where-Object {$_['run'] -match 'New-CorePerformanceReport.ps1'})
                    if($reportSteps.Count -ne 1 -or [string]$reportSteps[0]['env']['QUIETCLI_COLLECT_PERFORMANCE'] -cne '${{ inputs.collect_performance }}' -or !([string]$reportSteps[0]['run']).Contains('if($env:QUIETCLI_COLLECT_PERFORMANCE -ceq ''true'' -and $env:QUIETCLI_SUITE_HAS_CORE -ceq ''true'')')){throw ('PerformanceReportNotOptIn: '+$name)}
                }
            }
        }
        if(!$productWorkflow -or !$toolingWorkflow){throw 'ProfilerQualificationWorkflowsRequired'}
        $null=Assert-QuietCiProfilerPreparation $productWorkflow $toolingWorkflow
    }
        $cases['PowerShell functions have readable help and sources parse without errors']={
        . ([IO.Path]::Combine($toolingRoot,'PowerShellSources.Tests.ps1'))
        $policy=Test-QuietPowerShellSourcePolicy -WorkspaceRoot $WorkspaceRoot -RunDirectory $RunDirectory
        Write-WorkspaceJson ([IO.Path]::Combine($RunDirectory,'powershell-sources-campaign.json')) $policy
        Import-Module ([IO.Path]::Combine($WorkspaceRoot,'scripts/lib/Common.psm1')) -DisableNameChecking -ErrorAction Stop
        $paths=@(Get-QuietSourceFiles $WorkspaceRoot|ForEach-Object {[IO.Path]::Combine($WorkspaceRoot,$_.Path)})
        foreach($path in $paths){
            $bytes=[IO.File]::ReadAllBytesAsync($path).GetAwaiter().GetResult()
            if([Array]::IndexOf($bytes,[byte]0) -ge 0){continue}
            try{$text=[Text.UTF8Encoding]::new($false,$true).GetString($bytes)}catch{continue}
            if($text.Contains("`r")){throw ('RepositoryTextMustUseLF: '+[IO.Path]::GetRelativePath($WorkspaceRoot,$path))}
        }
        $jsonPath=[IO.Path]::Combine($WorkspaceRoot,'artifacts/lf-writer/'+[guid]::NewGuid().ToString('N')+'.json')
        [void][IO.Directory]::CreateDirectory((Split-Path $jsonPath -Parent))
        $random=[Random]::new(72055)
        foreach($iteration in 1..64){
            $value="é漢 $($random.Next())`r`nvalue`rnext"
            Write-WorkspaceJson $jsonPath @{Value=$value;Empty='';Items=@(1,2)}
            $written=[IO.File]::ReadAllTextAsync($jsonPath,[Text.Encoding]::UTF8).GetAwaiter().GetResult()
            if($written.Contains("`r") -or ($written|ConvertFrom-Json).Value -cne $value){throw 'JsonWriterLineEndingsOrValueChanged: seed 72055'}
        }
        $null=& ([IO.Path]::Combine($WorkspaceRoot,'scripts/Test-PowerShellSources.ps1')) -WorkspaceRoot $WorkspaceRoot
    }
        $cases['packaged modules verify and import outside source checkouts']={
        $packageRoot=[IO.Path]::Combine($WorkspaceRoot,'artifacts/package-tests/'+[guid]::NewGuid().ToString('N'))
        $source=Get-QuietWorkspaceIdentity $WorkspaceRoot
        Push-Location -LiteralPath $WorkspaceRoot
        try{$null=& ([IO.Path]::Combine($WorkspaceRoot,'scripts/New-WorkspacePackage.ps1')) -WorkspaceRoot $WorkspaceRoot -OutputDirectory ([IO.Path]::GetRelativePath($WorkspaceRoot,[IO.Path]::Combine($packageRoot,'packages')))}finally{Pop-Location}
        foreach($project in $source.Projects){
            $manifest=Get-Content -LiteralPath ([IO.Path]::Combine($packageRoot,'packages/'+$project.Name+'.manifest.json')) -Raw -Encoding utf8|ConvertFrom-Json
            Assert-QuietEqual $manifest.Revision $source.Repository.Revision 'Package source revision'
            Assert-QuietEqual $manifest.Tree $source.Repository.Tree 'Package committed tree'
            Assert-QuietEqual $manifest.Dirty $source.Repository.Dirty 'Package dirty-state evidence'
            Assert-QuietEqual $manifest.SourceSHA256 $project.SourceSHA256 'Package actual project source bytes'
        }
        if(Test-Path -LiteralPath ([IO.Path]::Combine($WorkspaceRoot,'repositories.lock.json'))){throw 'PackagingGeneratedInternalSourceLock'}
        $verify=[IO.Path]::Combine($WorkspaceRoot,'scripts/Verify-Distribution.ps1')
        $r=quiet -AsObject -Role Infrastructure -WorkingDirectory $WorkspaceRoot -Data ([Text.StringBuilder]::new()) -Output {param($e,$r)if($e.Stream -eq 'stdout'){[void]$r.Data.Append($e.Text)}} -Complete {param($r)$r.Data.ToString()|ConvertFrom-Json} pwsh -NoProfile -File $verify -PackageDirectory ([IO.Path]::GetRelativePath($WorkspaceRoot,[IO.Path]::Combine($packageRoot,'packages'))) -ExtractionDirectory ([IO.Path]::GetRelativePath($WorkspaceRoot,[IO.Path]::Combine($packageRoot,'extracted'))) -TestImport
        Assert-QuietEqual $r.Outcome Success ('Package verifier: '+($r.Error|ConvertTo-Json -Compress))
        Assert-QuietEqual $r.Data.Verified $true
        Assert-QuietEqual ($r.Data.ImportedModules -join ',') (@(Get-QuietWorkspaceProjects $WorkspaceRoot | Where-Object {!$_.IsTest} | ForEach-Object Name) -join ',')
        if($r.Data.Handlers -lt 1){throw 'PackageBusinessHandlersMissing'}
    }
    $cases['local launcher imports exact business companions and restores their lifecycle']={
        $probe=[IO.Path]::Combine($RunDirectory,'launcher-companions.ps1')
        $source=@'
param([string]$LauncherPath)
$ErrorActionPreference='Stop'
$beforeCompanions = @(Get-Module FrenchExDev2.QuietCli.*.PoSh -All).Count
$paths = @(& $LauncherPath -Companion Git,Vagrant -Code {
    param($runtime)
    $handlers = @(Get-QuietHandler)
    if (@($handlers | Where-Object Id -EQ 'FrenchExDev2.QuietCli.Git.PoSh').Count -ne 1 -or
        @($handlers | Where-Object Id -Like 'FrenchExDev2.QuietCli.Vagrant.PoSh.*').Count -ne 2) { throw 'LauncherCompanionHandlersMissing' }
    @('FrenchExDev2.QuietCli.Core.PoSh','FrenchExDev2.QuietCli.Git.PoSh','FrenchExDev2.QuietCli.Vagrant.PoSh') |
        ForEach-Object { (Get-Module $_ -ErrorAction Stop).Path }
})
if ($paths.Count -ne 3 -or @(Get-Module FrenchExDev2.QuietCli.*.PoSh -All).Count -ne $beforeCompanions) { throw 'LauncherCompanionLifecycleChanged' }
$invalidCompanionRejected = $false
try { & $LauncherPath -Companion Unknown -Code {} } catch { $invalidCompanionRejected = $true }
if (!$invalidCompanionRejected) { throw 'LauncherInvalidCompanionAccepted' }

'@
        [IO.File]::WriteAllText($probe,$source,[Text.UTF8Encoding]::new($false))
        $r=quiet -AsObject -Output {param($e,$r)} -FilePath ([IO.Path]::Combine($PSHOME,$(if($IsWindows){'pwsh.exe'}else{'pwsh'}))) -ArgumentList @('-NoProfile','-File',$probe,'-LauncherPath',([IO.Path]::Combine($WorkspaceRoot,'scripts/Invoke-Quiet.ps1')))
        Assert-QuietEqual $r.Outcome Success 'Local companion launcher qualification failed'
    }
    $caseMetadata=@{
        'script layout enforces entry points libraries imports and IO paths'=@{TestKind='Integration';Dependencies=@('FileSystem','NativeProcess','GitProcess')}
        'CI scales by affected suites with verified merge reuse and intermediate caches'=@{TestKind='Integration';Dependencies=@('FileSystem')}
        'local launcher imports exact business companions and restores their lifecycle'=@{TestKind='Integration';Dependencies=@('FileSystem','NativeProcess')}
        'test case classifications are complete explicit and fail closed before filtering'=@{TestKind='Integration';Dependencies=@('FileSystem','ProcessEnvironment')}
        'test execution declarations preserve barriers and bounded isolated workers'=@{TestKind='Integration';Dependencies=@('FileSystem','NativeProcess')}
        'CI optimization preserves Core prerequisites, parallel isolation and qualified checkpoints'=@{Dependencies=@('FileSystem','NativeProcess');NativeTransport='OwnedFixture';TestKind='Integration'}
        'CI failure regressions reject empty Docker parents and skipped profiling uploads'=@{Dependencies=@('FileSystem');NativeTransport='Stubbed';TestKind='Integration'}
        'workspace project discovery keeps suite modes and package publication policy separate'=@{TestKind='Integration';Dependencies=@('FileSystem','NativeProcess')}
        'commit workspace documentation gates, script/doc drift and the -WhatIf/commit-once/no-remote contract'=@{TestKind='Integration';Dependencies=@('FileSystem','GitProcess')}
        'Alpine image recipe installs locked PowerShell and separates its runtime from the SDK'=@{TestKind='Integration';Dependencies=@('FileSystem')}
        'CI evidence preserves binary traces and rejects tampered mandatory profiles'=@{TestKind='Integration';Dependencies=@('FileSystem')}
        'development workstation host properties and installer policy mutations'=@{TestKind='Integration';Dependencies=@('FileSystem')}
        'Gallery previews preserve source identities, Core-only packages and offline publication boundaries'=@{TestKind='Integration';Dependencies=@('FileSystem','NativeProcess')}
        'GitHub CI separates native containers, Docker fallback and workstation launchers'=@{TestKind='Integration';Dependencies=@('FileSystem')}
        'CI companion declarations separate integration suites and scale without workflow branches'=@{Dependencies=@('FileSystem');NativeTransport='Stubbed';TestKind='Integration'}
        'GitHub CI JSON receipts create missing parents and preserve preview boundaries'=@{TestKind='Integration';Dependencies=@('FileSystem')}
        'GitHub CI companion helpers load privately without caller profile dependencies'=@{TestKind='Integration';Dependencies=@('FileSystem','NativeProcess')}
        'GitHub CI container inputs include docs and restored packages without secrets or path escapes'=@{TestKind='Integration';Dependencies=@('FileSystem')}
        'solution build catalogue discovers new consumers and rejects malformed distributions'=@{TestKind='Integration';Dependencies=@('FileSystem')}
        'ReadyToRun builds and loads the matching RID and CLR with portable fallbacks'=@{TestKind='Integration';Dependencies=@('FileSystem','NativeProcess','EngineState')}
        'automation contracts require available runtimes accurate workflow graphs and safe previews'=@{TestKind='Integration';Dependencies=@('FileSystem')}
        'automation report streaming preserves Unicode fragments and bounded diagnostic tails'=@{TestKind='Integration';Dependencies=@('FileSystem')}
        'automation objective comments are inert and library loading stays silent'=@{TestKind='Integration';Dependencies=@('FileSystem')}
        'automation resource and script review gates inspect the prepared index'=@{TestKind='Integration';Dependencies=@('FileSystem','GitProcess')}
        'automation commit pipeline checks staged workflow and preview contracts'=@{TestKind='Integration';Dependencies=@('FileSystem','GitProcess')}
        'native mutation refuses a mismatched guest before invoking a compiler'=@{TestKind='Integration';Dependencies=@('FileSystem','NativeProcess')}
        'GitHub CI excludes native TTY campaigns and has no dangling job dependencies'=@{TestKind='Integration';Dependencies=@('FileSystem')}
        'PowerShell functions have readable help and sources parse without errors'=@{TestKind='Integration';Dependencies=@('FileSystem')}
        'packaged modules verify and import outside source checkouts'=@{TestKind='Integration';Dependencies=@('FileSystem','NativeProcess')}
    }

    Assert-QuietTestCaseMetadata -CaseNames @($cases.Keys) -Metadata $caseMetadata
    $passed=0;$failed=0;$results=[Collections.Generic.List[object]]::new()
    # Development-only selection (QUIETCLI_TEST_CASE wildcard, QUIETCLI_TEST_STOP_ON_FIRST_FAILURE=1); the default run executes every case.
    $casePattern=$env:QUIETCLI_TEST_CASE;$stopOnFirst=$env:QUIETCLI_TEST_STOP_ON_FIRST_FAILURE -ceq '1'
    $stoppedAt=$null;$skipped=0;$ttyExcluded=0
    $selected=[Collections.Generic.List[string]]::new()
    foreach($entry in $cases.GetEnumerator()){
        if($env:QUIETCLI_TEST_SKIP_TTY -ceq '1' -and $entry.Key -clike 'PTY *'){$ttyExcluded++;continue}
        if($casePattern -and $entry.Key -notlike $casePattern){$skipped++;continue}
        $selected.Add($entry.Key)
    }
    $policy=Get-QuietTestExecutionPolicy -ManifestPath ([IO.Path]::Combine($toolingRoot,'FrenchExDev2.QuietCli.Tooling.Tests.PoSh.psd1')) -CaseNames @($cases.Keys)
    $budget=1
    if($env:QUIETCLI_TEST_MAX_CONCURRENCY -and (![int]::TryParse($env:QUIETCLI_TEST_MAX_CONCURRENCY,[ref]$budget) -or $budget -lt 1 -or $budget -gt 32)){throw 'TestMaxConcurrencyInvalid'}
    $caseWorker=$env:QUIETCLI_TEST_CASE_WORKER -ceq '1'
    $plan=Get-QuietTestExecutionPlan -CaseNames $selected.ToArray() -Policy $policy -MaxConcurrency $budget
    Write-WorkspaceJson ([IO.Path]::Combine($RunDirectory,'tooling-execution-plan.json')) $plan
    $batches=[Collections.Generic.List[object]]::new()
    foreach($stage in $plan.Stages){
        if($stoppedAt){$skipped+=$stage.Cases.Count;continue}
        if($stage.Mode -ceq 'IsolatedProcess' -and !$caseWorker){
            $counts=@{Passed=$passed;Failed=$failed}
            $batch=Invoke-QuietTestCaseWorkers -WorkspaceRoot $WorkspaceRoot -RunDirectory $RunDirectory -Cases $stage.Cases.ToArray() -MaxConcurrency $plan.MaxConcurrency -StopOnFirstFailure:$stopOnFirst -SkipTty:($env:QUIETCLI_TEST_SKIP_TTY -ceq '1') -ExpectedRuntimeIdentifier $env:QUIETCLI_TEST_EXPECT_RID -OnCase {
                param($name,$caseState,$caseResult)
                if($caseState -ceq 'Passed'){$counts.Passed++}elseif($caseState -ceq 'Failed'){$counts.Failed++}
                if($OnProgress){& $OnProgress ('['+$caseMetadata[$name].TestKind+'] '+$name) $caseState $counts.Passed $counts.Failed}
            }
            $passed=$counts.Passed;$failed=$counts.Failed
            foreach($item in $batch.Cases){
                $item|Add-Member NoteProperty TestKind $caseMetadata[$item.Name].TestKind
                $item|Add-Member NoteProperty Dependencies @($caseMetadata[$item.Name].Dependencies)
                $results.Add($item)
            }
            $skipped+=$batch.NotStarted.Count;$batches.Add($batch)
            if($stopOnFirst -and @($batch.Cases|Where-Object State -CEQ Failed).Count){$stoppedAt="stopped at case $($passed+$failed) of $($cases.Count)"}
            continue
        }
        foreach($plannedCase in $stage.Cases){
            if($stoppedAt){$skipped++;continue}
            $name=$plannedCase.Name;$metadata=$caseMetadata[$name]
            $progressName='['+$metadata.TestKind+'] '+$name
            if($OnProgress){& $OnProgress $progressName 'Running' $passed $failed}
            $failure=$null
            try{$null=& $cases[$name];$passed++;$state='Passed'}catch{$failed++;$state='Failed';$failure=$_.Exception.Message}
            $results.Add([pscustomobject]@{Name=$name;State=$state;Error=$failure;TestKind=$metadata.TestKind;Dependencies=@($metadata.Dependencies);ExecutionMode=if($caseWorker){'CaseWorker'}else{$plannedCase.Mode}})
            if($OnProgress){& $OnProgress $progressName $state $passed $failed}
            if($state -eq 'Failed' -and $stopOnFirst){$stoppedAt="stopped at case $($passed+$failed) of $($cases.Count)"}
        }
    }
    [pscustomobject]@{Project='FrenchExDev2.QuietCli.Tooling.Tests.PoSh';Passed=$passed;Failed=$failed;Partial=[bool]$casePattern;Incomplete=[bool]$stoppedAt;StoppedAt=$stoppedAt;Skipped=$skipped;TtyExcluded=($ttyExcluded+$testScope.TtyExcluded);Cases=$results.ToArray();Performance=$performance.ToArray();Gallery=$galleryEvidence.ToArray();Integration=$integration.ToArray();ExecutionPlan=$plan;ParallelBatches=$batches.ToArray()}
    } $WorkspaceRoot $OnProgress $RunDirectory $toolingRoot
}
Export-ModuleMember -Function Invoke-QuietToolingTests
