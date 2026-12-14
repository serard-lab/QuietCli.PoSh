#Objective: Runs the scripts Pester suites in a supervised worker with a monitor, pinned tools and saved reports.
#requires -Version 7.6
Import-Module ([IO.Path]::Combine($PSScriptRoot,'ScriptsTests.psm1')) -DisableNameChecking -ErrorAction Stop
Import-Module ([IO.Path]::Combine($PSScriptRoot,'RunToolCache.psm1')) -DisableNameChecking -ErrorAction Stop
Import-Module ([IO.Path]::Combine($PSScriptRoot,'WorkspaceJson.psm1')) -DisableNameChecking -ErrorAction Stop
Import-Module ([IO.Path]::Combine($PSScriptRoot,'ReportPaths.psm1')) -DisableNameChecking -ErrorAction Stop
Import-Module ([IO.Path]::Combine($PSScriptRoot,'ScriptsWorker.psm1')) -DisableNameChecking -ErrorAction Stop
Import-Module ([IO.Path]::Combine($PSScriptRoot,'ScriptsTestShards.psm1')) -DisableNameChecking -ErrorAction Stop
Import-Module ([IO.Path]::Combine($PSScriptRoot,'Fix-WindowsDefender.psm1')) -DisableNameChecking -ErrorAction Stop

function Test-QuietScriptsTestsWindowsHost {
    <#
    .SYNOPSIS
    Tells whether this process runs on Windows (adapter replaced by test doubles).
    #>
    $IsWindows
}

function Invoke-QuietScriptInvokeScriptsTests {
    <#
    .SYNOPSIS
    Plans, launches and supervises one scripts test run; returns its outcome and exit code.
    .PARAMETER WorkspaceRoot
    Repository root.
    .PARAMETER TestsRoot
    Tests root containing unit/ and integration/.
    .PARAMETER ScriptsRoot
    Scripts root exported as QUIETCLI_SCRIPTS_ROOT; tests import libraries from it.
    .PARAMETER Kind
    Unit, Integration or All.
    .PARAMETER Path
    Optional file or directory selectors inside TestsRoot (partial run).
    .PARAMETER FullNameFilter
    Optional Pester full-name filters (partial run).
    .PARAMETER Tag
    Optional Pester tags (partial run).
    .PARAMETER ExcludeTag
    Optional excluded Pester tags (partial run).
    .PARAMETER Seed
    Seed exported as QUIETCLI_TEST_SEED; generated when 0.
    .PARAMETER Coverage
    Enables JaCoCo coverage on coverage.targets.psd1 and enforces its threshold.
    .PARAMETER Headless
    Disables the visible monitor (CI).
    .PARAMETER RunDirectory
    New run directory; an existing directory is rejected.
    .PARAMETER TimeoutSeconds
    Wall-clock limit for the worker.
    .PARAMETER Offline
    Requires the pinned test tools to be cached already.
    .PARAMETER ThrottleLimit
    Worker processes run at once, one per test file; 0 (default) uses every logical processor but one, at least one. A coverage run gives each worker a group of files and merges their coverage.
    .PARAMETER NoDefenderExclusion
    Keeps Defender scanning the run's temporary directory. Otherwise Windows excludes it until the run ends: directly in an
    elevated session, through one elevation prompt in an interactive run, and not at all in an unelevated Headless run.
    The directory itself is deleted when the run ends, with or without the exclusion.
    #>
    param([Parameter(Mandatory)][string]$WorkspaceRoot,[Parameter(Mandatory)][string]$TestsRoot,[Parameter(Mandatory)][string]$ScriptsRoot,[string]$Kind='All',[string[]]$Path=@(),[string[]]$FullNameFilter=@(),[string[]]$Tag=@(),[string[]]$ExcludeTag=@(),[int]$Seed,[switch]$Coverage,[switch]$Headless,[string]$RunDirectory,[int]$TimeoutSeconds=1800,[switch]$Offline,[ValidateRange(0,64)][int]$ThrottleLimit=0,[switch]$NoDefenderExclusion)
    $WorkspaceRoot=[IO.Path]::GetFullPath($WorkspaceRoot);$ScriptsRoot=[IO.Path]::GetFullPath($ScriptsRoot)
    if(![IO.Directory]::Exists($ScriptsRoot)){throw 'ScriptsTestPathInvalid: scripts-root'}
    $plan=Get-QuietScriptsTestPlan -TestsRoot $TestsRoot -Kind $Kind -Path $Path -FullNameFilter $FullNameFilter -Tag $Tag -ExcludeTag $ExcludeTag
    $targets=if($Coverage){Get-QuietScriptsCoverageTargets -TestsRoot $plan.TestsRoot -ScriptsRoot $ScriptsRoot}
    $workers=Get-QuietScriptsTestWorkerCount -ThrottleLimit $ThrottleLimit -FileCount $plan.Files.Count
    if($Seed -eq 0){$Seed=[Random]::Shared.Next(1,[int]::MaxValue)}
    $windows=Test-QuietScriptsTestsWindowsHost
    if(!$Headless -and !$windows){throw 'Use the Windows host launcher for a visible local monitor; Headless is reserved for CI.'}
    $tools=Initialize-QuietTestTools -WorkspaceRoot $WorkspaceRoot -Tool pester -Offline:$Offline
    if([string]::IsNullOrWhiteSpace($RunDirectory)){$RunDirectory=[IO.Path]::Combine((Get-QuietReportRoot $WorkspaceRoot 'scripts-tests'),([DateTimeOffset]::UtcNow.ToString('yyyyMMdd-HHmmss')+'-'+('{0:x6}' -f [Random]::Shared.Next(0x1000000))))}
    # Against the PowerShell location, not the process directory: an editor terminal starts with a lower-case drive
    # letter there, and TestDrive would then differ in case from every path a test resolves from its location.
    $RunDirectory=[IO.Path]::GetFullPath($RunDirectory,$PWD.ProviderPath)
    if([IO.Directory]::Exists($RunDirectory) -or [IO.File]::Exists($RunDirectory)){throw 'TestRunDirectoryExists'}
    [void][IO.Directory]::CreateDirectory($RunDirectory)
    # Workers point TEMP here, so Pester's TestDrive and the files tests create stay inside the run.
    $temporary=[IO.Path]::Combine($RunDirectory,'tmp')
    [void][IO.Directory]::CreateDirectory($temporary)
    $request=[ordered]@{
        WorkspaceRoot=$WorkspaceRoot;ScriptsRoot=$ScriptsRoot;RunDirectory=$RunDirectory;Seed=$Seed;PesterModulePath=$tools.PesterModulePath
        Plan=$plan;CoverageTarget=$targets.Threshold;Workers=$workers;TempDirectory=$temporary
        Configuration=(New-QuietScriptsPesterConfiguration -Plan $plan -RunDirectory $RunDirectory -CoverageTargets $targets)
    }
    $requestPath=[IO.Path]::Combine($RunDirectory,'request.json')
    Write-WorkspaceJson $requestPath $request
    Write-Host ("Scripts tests: kind=$Kind files=$($plan.Files.Count) workers=$workers seed=$Seed partial=$($plan.Partial) run=$RunDirectory")
    # Several workers: one process per test file, so no file shares state with another and each starts from a clean
    # session; under coverage, one process per group of files, merged by command.
    $worker=if($workers -gt 1){'Invoke-QuietScriptsParallelTestWorker'}else{'Invoke-QuietScriptsTestWorker'}
    $exclusion=$null
    if(!$NoDefenderExclusion -and $windows){
        $reason=if($Headless){'needs an elevated session'}else{'needs Microsoft Defender and its PowerShell cmdlets'}
        try{$exclusion=Enter-QuietDefenderTemporaryExclusion -Path $temporary -StaleRoot ([IO.Path]::GetDirectoryName($RunDirectory)) -AllowElevationPrompt:(!$Headless) -Confirm:$false}
        catch{$reason=$_.Exception.Message}
        Write-Host $(if($exclusion){"Defender exclusion: $temporary until the run ends (elevated guardian)"}else{"Defender exclusion: not applied ($reason)"})
    }
    # Whatever the outcome (success, failure, timeout, interruption), the temporary directory is deleted while still
    # excluded, then the exclusion is removed.
    try{
        $summary=Invoke-QuietScriptsSupervisedWorker -ModulePath ([IO.Path]::Combine($PSScriptRoot,'Invoke-ScriptsTests.psm1')) -WorkerFunction $worker -RequestPath $requestPath -RunDirectory $RunDirectory -WorkspaceRoot $WorkspaceRoot -Headless:$Headless -TimeoutSeconds $TimeoutSeconds
    }finally{
        try{Remove-QuietScriptsTemporaryDirectory -Path $temporary}catch{Write-Host ('Temporary directory: removal failed ('+$_.Exception.Message+'); delete '+$temporary)}
        if($exclusion){
            try{Exit-QuietDefenderTemporaryExclusion -Exclusion $exclusion -Confirm:$false;Write-Host 'Defender exclusion: removed'}
            catch{Write-Host ('Defender exclusion: removal failed ('+$_.Exception.Message+'); the next run removes it')}
        }
    }
    $state=[string]$summary.State.State
    $reportPath=[IO.Path]::Combine($RunDirectory,'report.json')
    $report=if([IO.File]::Exists($reportPath)){Get-Content -LiteralPath $reportPath -Raw -Encoding utf8|ConvertFrom-Json}
    [pscustomobject][ordered]@{
        State=$state;Passed=[int]$summary.State.Passed;Failed=[int]$summary.State.Failed;Partial=[bool]$plan.Partial;Seed=$Seed
        RunDirectory=$RunDirectory;Report=$reportPath;Incomplete=$(if($report){[bool]$report.Incomplete}else{$true});ExitCode=(Get-QuietScriptsTestExitCode $state)
    }
}

function Invoke-QuietScriptsTestWorker {
    <#
    .SYNOPSIS
    Worker body: imports the pinned Pester, runs the planned files once and saves report, status and summary.
    .PARAMETER RequestPath
    request.json written by Invoke-QuietScriptInvokeScriptsTests.
    #>
    param([Parameter(Mandatory)][string]$RequestPath)
    $ErrorActionPreference='Stop'
    $PSStyle.OutputRendering='PlainText'
    $request=Get-Content -LiteralPath $RequestPath -Raw -Encoding utf8|ConvertFrom-Json -AsHashtable
    $runDirectory=$request.RunDirectory
    $statusPath=[IO.Path]::Combine($runDirectory,'status.json');$summaryPath=[IO.Path]::Combine($runDirectory,'summary.json')
    $status=New-QuietScriptsTestStatus -WorkspaceRoot $request.WorkspaceRoot -Plan $request.Plan -ProcessId $PID
    Write-WorkspaceJson $statusPath $status
    try{
        Set-QuietScriptsTestTemporaryDirectory -Request $request
        $env:QUIETCLI_TEST_SEED=[string]$request.Seed
        $env:QUIETCLI_SCRIPTS_ROOT=$request.ScriptsRoot
        $env:QUIETCLI_WORKSPACE_ROOT=$request.WorkspaceRoot
        # Global: the test files run outside this module (see below) and must resolve Describe/It to the
        # pinned Pester; otherwise PowerShell autoloads another Pester from PSModulePath, which starts its own run.
        Import-Module $request.PesterModulePath -Force -Global -DisableNameChecking -ErrorAction Stop
        $loaded=@(Get-Module Pester -All)
        if($loaded.Count -ne 1 -or $loaded[0].Version -ne [version]'6.3.0'){throw 'ScriptsTestPesterVersionMismatch'}
        Write-Host ("Seed: $($request.Seed) (replay with -Seed $($request.Seed))")
        $configuration=New-PesterConfiguration -Hashtable $request.Configuration
        # The JUnit report is written below, once its texts are XML-safe: Pester's own export fails the whole run on
        # a control character, such as the ANSI colors of an error captured from a child process.
        $junitPath=if($configuration.TestResult.Enabled.Value){$configuration.TestResult.OutputPath.Value}
        $configuration.TestResult.Enabled=$false
        # Pester runs the test files in its caller's session state. Calling it from this module would let
        # the trusted libraries imported here shadow the ones the tests import from QUIETCLI_SCRIPTS_ROOT,
        # so it is called from an empty dynamic module whose command lookup falls through to the global scope.
        $testScope=New-Module -Name QuietScriptsTestScope -ScriptBlock {}
        $result=& $testScope { param($InvokePester,$Configuration) & $InvokePester -Configuration $Configuration } (Get-Command Invoke-Pester) $configuration
        if($null -ne $junitPath -and $null -ne $result){
            $null=Protect-QuietScriptsTestResult -Result $result
            Export-JUnitReport -Result $result -Path $junitPath
        }
        # A coverage group: the run merges these commands with those of the other groups, then applies the threshold.
        if($request.CoverageCommands){Write-WorkspaceJson ([IO.Path]::Combine($runDirectory,'coverage.commands.json')) (ConvertTo-QuietScriptsCoverageCommands -Result $result -ScriptsRoot $request.ScriptsRoot)}
        $report=ConvertTo-QuietScriptsTestReport -Result $result -Plan $request.Plan -Seed ([int]$request.Seed) -CoverageTarget $request.CoverageTarget
        Write-WorkspaceJson ([IO.Path]::Combine($runDirectory,'report.json')) $report
        # The supervised worker's live output is the primary CI log. Emit structured failure details here:
        # the report is complete at this point, and Pester's detailed output is not reliably forwarded by
        # the worker monitor on every host.
        Write-QuietScriptsTestFailures -Report $report -RunDirectory $runDirectory
        $status=Update-QuietScriptsTestStatus -Status $status -Report $report
    }catch{
        Write-Host ('Worker error: '+$_.Exception.Message)
        $status=Update-QuietScriptsTestStatus -Status $status -ErrorMessage $_.Exception.Message
    }
    Write-WorkspaceJson $statusPath $status
    Write-WorkspaceJson $summaryPath @{State=$status}
}

function Set-QuietScriptsTestTemporaryDirectory {
    <#
    .SYNOPSIS
    Points this worker process's temporary directory (TEMP, TMP, TMPDIR) at the run's own, when the request names one.
    .PARAMETER Request
    Run request (request.json read as a hashtable).
    #>
    param([Parameter(Mandatory)][Collections.IDictionary]$Request)
    if(!$Request.Contains('TempDirectory') -or [string]::IsNullOrWhiteSpace([string]$Request['TempDirectory'])){return}
    $directory=[string]$Request['TempDirectory']
    [void][IO.Directory]::CreateDirectory($directory)
    $env:TEMP=$directory;$env:TMP=$directory;$env:TMPDIR=$directory
}

function Write-QuietScriptsTestFailures {
    <#
    .SYNOPSIS
    Prints the structured details of each failure of a saved report: the worker log is the primary CI log.
    .PARAMETER Report
    Saved run report.
    .PARAMETER RunDirectory
    Run directory holding report.json.
    #>
    param([Parameter(Mandatory)][Collections.IDictionary]$Report,[Parameter(Mandatory)][string]$RunDirectory)
    if([int]$Report.Failed -le 0){return}
    Write-Host ("Failed test details ({0} failure(s)):" -f @($Report.Failures).Count)
    if(@($Report.Failures).Count -eq 0){
        Write-Host ("No per-test error records were available. Full report: {0}" -f ([IO.Path]::Combine($RunDirectory,'report.json')))
    }
    foreach($failure in @($Report.Failures)){
        Write-Host ("[FAILED] {0}" -f $failure.Name)
        if(![string]::IsNullOrWhiteSpace([string]$failure.File)){Write-Host ("  File: {0}" -f $failure.File)}
        if(![string]::IsNullOrWhiteSpace([string]$failure.Message)){Write-Host ("  Message: {0}" -f $failure.Message)}
        if(![string]::IsNullOrWhiteSpace([string]$failure.StackTrace)){
            Write-Host "  Stack trace:"
            Write-Host ([string]$failure.StackTrace)
        }
    }
}

function Invoke-QuietScriptsParallelTestWorker {
    <#
    .SYNOPSIS
    Worker body of a parallel run: runs each planned file in its own worker process, longest first, then merges their results.
    .DESCRIPTION
    Earlier runs beside this one record per-file durations (durations.json) that order the files. Prints one progress
    line per finished file and keeps status.json current, then saves the merged report, JUnit, durations, status and
    summary in the run directory. Each file's own logs stay under shards/.
    A coverage run starts one worker per group of files instead (Get-QuietScriptsCoverageGroups), merges the commands
    each group executed and applies the threshold to the whole; it prints the coverage and records no duration, since a
    group times its files together.
    .PARAMETER RequestPath
    request.json written by Invoke-QuietScriptInvokeScriptsTests.
    #>
    param([Parameter(Mandatory)][string]$RequestPath)
    $ErrorActionPreference='Stop'
    $PSStyle.OutputRendering='PlainText'
    $request=Get-Content -LiteralPath $RequestPath -Raw -Encoding utf8|ConvertFrom-Json -AsHashtable
    $runDirectory=$request.RunDirectory
    $statusPath=[IO.Path]::Combine($runDirectory,'status.json');$summaryPath=[IO.Path]::Combine($runDirectory,'summary.json')
    $status=New-QuietScriptsTestStatus -WorkspaceRoot $request.WorkspaceRoot -Plan $request.Plan -ProcessId $PID
    Write-WorkspaceJson $statusPath $status
    try{
        # Inherited by every file's worker process.
        Set-QuietScriptsTestTemporaryDirectory -Request $request
        $plan=$request.Plan
        $files=[string[]]@($plan.Files)
        $sizes=@{};foreach($file in $files){$sizes[$file]=[IO.FileInfo]::new($file).Length}
        $history=Read-QuietScriptsTestDurations -ReportRoot ([IO.Path]::GetDirectoryName($runDirectory))
        $measured=$null -ne $request.CoverageTarget
        if($measured){
            $items=Get-QuietScriptsCoverageGroups -Files $files -TestsRoot $plan.TestsRoot -Durations $history -Sizes $sizes -Workers $request.Workers
        }else{
            $bodies=@{};foreach($file in $files){$bodies[$file]=Get-QuietScriptsTestLines -Path $file}
            # Name and tag filters exclude tests by themselves, which would hide a part's missing tests: such runs keep files whole.
            $filtered=@(@($plan.FullNameFilter)+@($plan.Tag)+@($plan.ExcludeTag)|Where-Object {![string]::IsNullOrWhiteSpace($_)}).Count -gt 0
            $items=Get-QuietScriptsTestShardPlan -Files $files -TestsRoot $plan.TestsRoot -Durations $history -Sizes $sizes -TestLines $bodies -Workers $request.Workers -NoSplit:$filtered
        }
        Write-Host ("Seed: $($request.Seed) (replay with -Seed $($request.Seed))")
        Write-Host ("Parallel: {0} test file(s) as {1} {2} on {3} worker process(es), longest first" -f $files.Count,$items.Count,$(if($measured){'coverage group(s)'}else{'work item(s)'}),$request.Workers)
        $tally=@{Passed=0;Failed=0}
        $progress={param($shard,$done,$total)
            $report=$shard.Report
            $name=(ConvertTo-QuietScriptsTestKey -Path $shard.File -TestsRoot $plan.TestsRoot)+$(if($shard.Item.Parts -gt 1){' part {0}/{1}' -f $shard.Item.Part,$shard.Item.Parts})+$(if($measured){' and {0} more file(s)' -f (@($shard.Item.Files).Count-1)})
            $line=if($report -is [Collections.IDictionary]){
                $tally.Passed+=[int]$report.Passed;$tally.Failed+=[int]$report.Failed
                '{0} {1}: {2} passed, {3} failed, {4} skipped' -f $report.State,$name,$report.Passed,$report.Failed,$report.Skipped
            }else{
                $tally.Failed++
                'Crash {0}: {1}' -f $name,$shard.Error
            }
            Write-Host ('[{0}/{1}] {2} ({3:0.0} s)' -f $done,$total,$line,$shard.Seconds)
            $status.Passed=$tally.Passed;$status.Failed=$tally.Failed;$status.Case=('{0}/{1} work item(s) finished' -f $done,$total)
            Write-WorkspaceJson $statusPath $status
        }
        $shards=Invoke-QuietScriptsTestShards -Request $request -Items $items -ThrottleLimit $request.Workers -ModulePath ([IO.Path]::Combine($PSScriptRoot,'Invoke-ScriptsTests.psm1')) -OnShard $progress
        $report=if($measured){Merge-QuietScriptsCoverageGroupReports -Plan $plan -Seed ([int]$request.Seed) -Groups $items -Shards $shards -CoverageTarget ([double]$request.CoverageTarget)}
        else{Merge-QuietScriptsTestShardReports -Plan $plan -Seed ([int]$request.Seed) -Shards $shards}
        Write-WorkspaceJson ([IO.Path]::Combine($runDirectory,'report.json')) $report
        $byFile=@{};foreach($shard in $shards){if(!$byFile.ContainsKey($shard.File)){$byFile[$shard.File]=[Collections.Generic.List[object]]::new()};$byFile[$shard.File].Add($shard)}
        # Every planned file ran as at least one work item; a coverage group is listed under its first file, and its other files read nothing.
        $junit=Merge-QuietScriptsJUnitDocuments -Shards @(foreach($file in $files){$byFile[$file]|Sort-Object {$_.Item.Part}})
        $junit.Save([string]$request.Configuration.TestResult.OutputPath)
        # A file's recorded duration is the worker time of all its parts, so the next run plans from the whole file.
        # A coverage group times its files together: it records none.
        if(!$measured){Write-WorkspaceJson ([IO.Path]::Combine($runDirectory,'durations.json')) ([ordered]@{Files=@(foreach($file in $files){[ordered]@{Path=(ConvertTo-QuietScriptsTestKey -Path $file -TestsRoot $plan.TestsRoot);Seconds=[Math]::Round(($byFile[$file]|Measure-Object Seconds -Sum).Sum,3)}})})}
        Write-QuietScriptsTestFailures -Report $report -RunDirectory $runDirectory
        # Last and on one line: the monitor forwards only the latest lines of a burst.
        if($measured){Write-Host (Format-QuietScriptsCoverageSummary -Coverage $report['Coverage'])}
        $status=Update-QuietScriptsTestStatus -Status $status -Report $report
    }catch{
        Write-Host ('Worker error: '+$_.Exception.Message)
        $status=Update-QuietScriptsTestStatus -Status $status -ErrorMessage $_.Exception.Message
    }
    Write-WorkspaceJson $statusPath $status
    Write-WorkspaceJson $summaryPath @{State=$status}
}

Export-ModuleMember -Function Invoke-QuietScriptInvokeScriptsTests,Invoke-QuietScriptsTestWorker,Invoke-QuietScriptsParallelTestWorker
