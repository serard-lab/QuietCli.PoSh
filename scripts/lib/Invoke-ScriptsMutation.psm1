#Objective: Runs the scripts mutation campaign: incremental cache, persistent slot workers, unmutated baseline, reports.
#requires -Version 7.6
Import-Module ([IO.Path]::Combine($PSScriptRoot,'ScriptMutation.psm1')) -DisableNameChecking -ErrorAction Stop
Import-Module ([IO.Path]::Combine($PSScriptRoot,'RunToolCache.psm1')) -DisableNameChecking -ErrorAction Stop
Import-Module ([IO.Path]::Combine($PSScriptRoot,'WorkspaceJson.psm1')) -DisableNameChecking -ErrorAction Stop
Import-Module ([IO.Path]::Combine($PSScriptRoot,'ReportPaths.psm1')) -DisableNameChecking -ErrorAction Stop
Import-Module ([IO.Path]::Combine($PSScriptRoot,'ScriptsWorker.psm1')) -DisableNameChecking -ErrorAction Stop
Import-Module ([IO.Path]::Combine($PSScriptRoot,'ScriptMutationSlot.psm1')) -DisableNameChecking -ErrorAction Stop
Import-Module ([IO.Path]::Combine($PSScriptRoot,'ScriptMutationCache.psm1')) -DisableNameChecking -ErrorAction Stop
Import-Module ([IO.Path]::Combine($PSScriptRoot,'Fix-WindowsDefender.psm1')) -DisableNameChecking -ErrorAction Stop
Import-Module ([IO.Path]::Combine($PSScriptRoot,'ScriptsTests.psm1')) -DisableNameChecking -ErrorAction Stop
Import-Module ([IO.Path]::Combine($PSScriptRoot,'ScriptsTestShards.psm1')) -DisableNameChecking -ErrorAction Stop
Import-Module ([IO.Path]::Combine($PSScriptRoot,'RunFormat.psm1')) -DisableNameChecking -ErrorAction Stop

function Test-QuietScriptsMutationWindowsHost {
    <#
    .SYNOPSIS
    Tells whether this process runs on Windows (adapter replaced by test doubles).
    #>
    $IsWindows
}

function Invoke-QuietScriptInvokeScriptsMutation {
    <#
    .SYNOPSIS
    Validates the targets, prepares the pinned Pester, then launches and supervises one mutation campaign; returns its outcome.
    .PARAMETER WorkspaceRoot
    Repository root: test tools, report root and QUIETCLI_WORKSPACE_ROOT of every test run.
    .PARAMETER ScriptsRoot
    Scripts root holding the target libraries; it is copied, never modified.
    .PARAMETER TestsRoot
    Tests root holding the unit test files of the targets.
    .PARAMETER TargetsPath
    Targets file (mutation.targets.psd1).
    .PARAMETER Target
    Optional target names to run (a CI shard); all targets when empty.
    .PARAMETER ThrottleLimit
    Persistent slot workers, one isolated scripts copy each.
    .PARAMETER Seed
    Test seed shared by the baseline and every mutant run; generated when 0.
    .PARAMETER Headless
    Disables the visible monitor (CI).
    .PARAMETER RunDirectory
    New run directory; an existing directory is rejected.
    .PARAMETER TimeoutSeconds
    Wall-clock limit of the whole campaign.
    .PARAMETER Offline
    Requires the pinned test tools to be cached already.
    .PARAMETER NoCache
    Neither reads nor writes the incremental cache: every mutant runs (qualification).
    .PARAMETER NoInputCache
    Bypasses saved mutant outcomes and baseline evidence while retaining cache writes.
    .PARAMETER CacheDirectory
    Incremental cache root; defaults to <WorkspaceRoot>/.cache/script-mutation.
    .PARAMETER PruneCache
    After a complete campaign, deletes every cache document this run did not key, so the cache holds only the outcomes
    of the current sources. Every document of targets left out by Target is deleted too: prune a cache dedicated to the
    selected targets (CI gives each target its own cache directory). Rejected with NoCache.
    .PARAMETER RecycleAfter
    Jobs after which a slot worker is replaced by a fresh process.
    .PARAMETER NoDefenderExclusion
    Keeps Defender scanning the campaign's temporary directory (slot scripts copies, TEMP and Pester's TestDrive of every
    mutant run). Otherwise, on Windows, it is excluded until the campaign ends through an elevated guardian: in an
    elevated session, after one elevation prompt in an interactive run, and not at all in an unelevated Headless run.
    .PARAMETER Resume
    Earlier run directory whose mutants.jsonl outcomes are reused when their key equals the current one; the other
    mutants run. Its seed is reused when Seed is 0. Rejected with NoCache or NoInputCache (ScriptMutationResumeConflict).
    #>
    param([Parameter(Mandatory)][string]$WorkspaceRoot,[Parameter(Mandatory)][string]$ScriptsRoot,[Parameter(Mandatory)][string]$TestsRoot,[Parameter(Mandatory)][string]$TargetsPath,[string[]]$Target=@(),[ValidateRange(1,32)][int]$ThrottleLimit=1,[int]$Seed,[switch]$Headless,[string]$RunDirectory,[int]$TimeoutSeconds=3600,[switch]$Offline,[switch]$NoCache,[switch]$NoInputCache,[string]$CacheDirectory,[switch]$PruneCache,[ValidateRange(1,100000)][int]$RecycleAfter=200,[switch]$NoDefenderExclusion,[string]$Resume)
    if($NoCache -and ($PruneCache -or $NoInputCache)){throw 'ScriptMutationCacheOptionsConflict'}
    $resuming=![string]::IsNullOrWhiteSpace($Resume)
    # Both options promise that every mutant runs; a resumed campaign reuses outcomes.
    if($resuming -and ($NoCache -or $NoInputCache)){throw 'ScriptMutationResumeConflict'}
    $WorkspaceRoot=[IO.Path]::GetFullPath($WorkspaceRoot);$ScriptsRoot=[IO.Path]::GetFullPath($ScriptsRoot);$TestsRoot=[IO.Path]::GetFullPath($TestsRoot)
    if(![IO.Directory]::Exists($ScriptsRoot)){throw 'ScriptMutationPathInvalid: scripts-root'}
    if(![IO.Directory]::Exists($TestsRoot)){throw 'ScriptMutationPathInvalid: tests-root'}
    $targets=@(Read-QuietScriptMutationTargets -Path $TargetsPath -ScriptsRoot $ScriptsRoot -TestsRoot $TestsRoot)
    $selected=@($Target|Where-Object {![string]::IsNullOrWhiteSpace($_)})
    foreach($name in $selected){if(@($targets|Where-Object Name -CEQ $name).Count -eq 0){throw "ScriptMutationTargetUnknown: $name"}}
    if($selected.Count){$targets=@($targets|Where-Object {$_.Name -cin $selected})}
    $platform=Get-QuietScriptsMutationPlatform
    # A stale Equivalent declaration fails here, before any slot starts.
    $counts=[int[]]@(foreach($entry in $targets){$all=@(Get-QuietScriptMutants -Text ([IO.File]::ReadAllText($entry.ModulePath)) -Functions $entry.Functions -Module $entry.Module);$null=Select-QuietScriptMutationEquivalents -Mutants $all -Equivalent @($entry.Equivalent) -Platform $platform -Target $entry.Name;$all.Count})
    $resumeJournal='';$resumable=0
    if($resuming){
        $resumeRoot=[IO.Path]::GetFullPath($Resume,$PWD.ProviderPath)
        $resumeJournal=[IO.Path]::Combine($resumeRoot,'mutants.jsonl')
        if(![IO.File]::Exists($resumeJournal)){throw "ScriptMutationResumeInvalid: $resumeRoot"}
        # Read once here so a damaged journal fails before any directory or process exists.
        $resumable=@(Read-QuietScriptsMutantJournal -Path $resumeJournal).Count
        # The earlier outcomes ran with its seed: keep it unless one is given.
        $previous=[IO.Path]::Combine($resumeRoot,'request.json')
        if($Seed -eq 0 -and [IO.File]::Exists($previous)){$Seed=[int](Get-Content -LiteralPath $previous -Raw -Encoding utf8|ConvertFrom-Json).Seed}
    }
    if($Seed -eq 0){$Seed=[Random]::Shared.Next(1,[int]::MaxValue)}
    $windows=Test-QuietScriptsMutationWindowsHost
    if(!$Headless -and !$windows){throw 'Use the Windows host launcher for a visible local monitor; Headless is reserved for CI.'}
    $tools=Initialize-QuietTestTools -WorkspaceRoot $WorkspaceRoot -Tool pester -Offline:$Offline
    if([string]::IsNullOrWhiteSpace($CacheDirectory)){$CacheDirectory=[IO.Path]::Combine($WorkspaceRoot,'.cache','script-mutation')}
    $cache=if($NoCache){''}else{[IO.Path]::GetFullPath($CacheDirectory)}
    if([string]::IsNullOrWhiteSpace($RunDirectory)){$RunDirectory=[IO.Path]::Combine((Get-QuietReportRoot $WorkspaceRoot 'scripts-mutation'),([DateTimeOffset]::UtcNow.ToString('yyyyMMdd-HHmmss')+'-'+[guid]::NewGuid().ToString('N').Substring(0,6)))}
    # Against the PowerShell location, not the process directory, as Invoke-ScriptsTests.psm1 does and for its reason.
    $RunDirectory=[IO.Path]::GetFullPath($RunDirectory,$PWD.ProviderPath)
    if([IO.Directory]::Exists($RunDirectory) -or [IO.File]::Exists($RunDirectory)){throw 'TestRunDirectoryExists'}
    [void][IO.Directory]::CreateDirectory($RunDirectory)
    # The slot scripts copies and the TEMP of every process of the campaign, so Pester's TestDrive too, live in this
    # directory of the run: excluded from Defender while the campaign runs, deleted when it ends.
    $temporary=[IO.Path]::Combine($RunDirectory,'tmp')
    [void][IO.Directory]::CreateDirectory($temporary)
    $request=[ordered]@{
        WorkspaceRoot=$WorkspaceRoot;ScriptsRoot=$ScriptsRoot;TestsRoot=$TestsRoot;RunDirectory=$RunDirectory;TempDirectory=$temporary;Seed=$Seed;ThrottleLimit=$ThrottleLimit
        PesterModulePath=$tools.PesterModulePath;CacheDirectory=$cache;NoInputCache=[bool]$NoInputCache;PruneCache=[bool]$PruneCache;RecycleAfter=$RecycleAfter
        ResumeJournal=$resumeJournal;DeadlineUtc=(Get-QuietScriptsMutationDeadline -TimeoutSeconds $TimeoutSeconds -Now ([DateTimeOffset]::UtcNow)).ToString('o')
        Targets=@($targets|ForEach-Object {[ordered]@{Name=$_.Name;Module=$_.Module;Functions=$_.Functions;UnitTestFiles=$_.UnitTestFiles;Break=$_.Break;Inputs=[string[]]@($_.Inputs);Equivalent=@($_.Equivalent)}})
    }
    $requestPath=[IO.Path]::Combine($RunDirectory,'request.json')
    Write-WorkspaceJson $requestPath $request
    Write-Host ("Scripts mutation: targets=$(@($targets.Name) -join ',') mutants=$(($counts|Measure-Object -Sum).Sum) throttle=$ThrottleLimit seed=$Seed cache=$(if($cache){if($PruneCache){'on,prune'}else{'on'}}else{'off'}) run=$RunDirectory")
    if($resuming){Write-Host "Resume: $resumable recorded outcomes in $resumeJournal; an outcome is reused only under its current key"}
    $exclusion=$null
    if(!$NoDefenderExclusion -and $windows){
        $reason=if($Headless){'needs an elevated session'}else{'needs Microsoft Defender and its PowerShell cmdlets'}
        try{$exclusion=Enter-QuietDefenderTemporaryExclusion -Path $temporary -StaleRoot ([IO.Path]::GetDirectoryName($RunDirectory)) -AllowElevationPrompt:(!$Headless) -Confirm:$false}
        catch{$reason=$_.Exception.Message}
        Write-Host $(if($exclusion){"Defender exclusion: $temporary until the campaign ends (elevated guardian)"}else{"Defender exclusion: not applied ($reason)"})
    }
    # Whatever the outcome (success, failure, timeout, interruption), the temporary directory is deleted while still
    # excluded, then the exclusion is removed.
    try{
        $summary=Invoke-QuietScriptsSupervisedWorker -ModulePath ([IO.Path]::Combine($PSScriptRoot,'Invoke-ScriptsMutation.psm1')) -WorkerFunction Invoke-QuietScriptsMutationWorker -RequestPath $requestPath -RunDirectory $RunDirectory -WorkspaceRoot $WorkspaceRoot -Headless:$Headless -TimeoutSeconds $TimeoutSeconds
    }finally{
        try{Remove-QuietScriptsTemporaryDirectory -Path $temporary}catch{Write-Host ('Temporary directory: removal failed ('+$_.Exception.Message+'); delete '+$temporary)}
        if($exclusion){
            try{Exit-QuietDefenderTemporaryExclusion -Exclusion $exclusion -Confirm:$false;Write-Host 'Defender exclusion: removed'}
            catch{Write-Host ('Defender exclusion: removal failed ('+$_.Exception.Message+'); the next run removes it')}
        }
    }
    $state=[string]$summary.State.State
    $reportPath=[IO.Path]::Combine($RunDirectory,'report.json')
    # A worker killed by the supervisor's timeout, or dead before its reports, leaves only its journal: the report is
    # rebuilt from it, Incomplete and never Passed.
    if(![IO.File]::Exists($reportPath)){
        try{
            $recorded=@(Read-QuietScriptsMutantJournal -Path ([IO.Path]::Combine($RunDirectory,'mutants.jsonl')))
            $progress=Get-QuietScriptsMutationJournalProgress -Targets $targets -Results $recorded -Totals $counts
            $rebuilt=New-QuietScriptsMutationStopReport -Targets $targets -Results $recorded -Seed $Seed -Reason ("ScriptMutationWorkerStopped: state=$state without a report; rebuilt from mutants.jsonl") -Finished $progress.Finished -Current $progress.Current -Total $progress.Total
            Write-QuietScriptsMutationReports -RunDirectory $RunDirectory -Report $rebuilt -Results $recorded
            Write-Host "Mutation report: rebuilt from $($recorded.Count) recorded outcomes in mutants.jsonl"
        }catch{Write-Host ('Partial report failed: '+$_.Exception.Message)}
    }
    $report=if([IO.File]::Exists($reportPath)){Get-Content -LiteralPath $reportPath -Raw -Encoding utf8|ConvertFrom-Json}else{$null}
    foreach($entry in @(if($report){$report.Targets})){Write-Host ('Mutation score: {0} {1:0.##} % (break {2} %) killed={3} timeout={4} survived={5} compile={6} equivalent={7} cached={8}' -f $entry.Name,[double]$entry.Score,$entry.Break,$entry.Killed,$entry.Timeout,$entry.Survived,$entry.CompileError,$entry.Equivalent,$entry.Cached)}
    $incomplete=$null -eq $report -or $true -eq $report.PSObject.Properties['Incomplete']?.Value
    if($report -and $incomplete){Write-Host ('Mutation stopped: target={0} not-run={1}; {2}' -f $report.Crash.Target,(@($report.Crash.NotRun) -join ','),$report.Crash.Error)}
    $partial=if($report){$report.PSObject.Properties['Partial']?.Value}
    if($partial){Write-Host ('Mutation partial: {0} recorded={1}/{2} killed={3} timeout={4} survived={5}; survivors in {6}' -f $partial.Name,$partial.Recorded,$partial.Total,$partial.Killed,$partial.Timeout,$partial.Survived,[IO.Path]::Combine($RunDirectory,'report.md'))}
    [pscustomobject][ordered]@{
        State=$state;Passed=[bool]($report -and $report.Passed);Incomplete=$incomplete;Seed=$Seed;RunDirectory=$RunDirectory;Report=$reportPath
        Markdown=[IO.Path]::Combine($RunDirectory,'report.md');Targets=@(if($report){$report.Targets|Select-Object Name,Score,Break,Passed,Killed,Timeout,Survived,CompileError,Equivalent,Cached})
        ExitCode=$(if($state -ceq 'Success' -and $report -and $report.Passed){0}else{1})
    }
}

function Get-QuietScriptsMutationPlatform {
    <#
    .SYNOPSIS
    Names the current platform as the Equivalent declarations do: Windows, MacOS or Linux.
    #>
    if($IsWindows){'Windows'}elseif($IsMacOS){'MacOS'}else{'Linux'}
}

function Get-QuietScriptsMutantPlatformStatus {
    <#
    .SYNOPSIS
    Outside Windows, turns a mutant that survives on a line marked Windows-only into an equivalent of this platform.
    .DESCRIPTION
    No test outside Windows can reach such a line (Get-QuietScriptsCoverageExclusions), so a survivor there says nothing
    about the tests; a Windows run mutates it. A killed mutant stays killed, and every outcome is kept on Windows.
    Returns the status and, for a converted survivor, the reason the report shows.
    .PARAMETER Mutant
    Mutant from Get-QuietScriptMutants, with its Line.
    .PARAMETER Status
    Outcome of the mutant: Killed, Survived, Timeout, CompileError or Equivalent.
    .PARAMETER Platform
    Platform of the campaign, as Get-QuietScriptsMutationPlatform names it.
    .PARAMETER WindowsOnly
    Lines of the target's library marked Windows-only.
    #>
    param([Parameter(Mandatory)]$Mutant,[Parameter(Mandatory)][string]$Status,[Parameter(Mandatory)][ValidateSet('Windows','Linux','MacOS')][string]$Platform,[AllowEmptyCollection()][int[]]$WindowsOnly=@())
    if($Status -ceq 'Survived' -and $Platform -cne 'Windows' -and $WindowsOnly -contains [int]$Mutant.Line){
        return [pscustomobject]@{Status='Equivalent';Reason='Off Windows no test reaches this line marked windows-only; a Windows run mutates it.'}
    }
    [pscustomobject]@{Status=$Status;Reason=$null}
}

function Wait-QuietScriptsMutantWriteRetry {
    <#
    .SYNOPSIS
    Waits 50 ms before the next attempt to write a slot source another process still holds.
    #>
    [void][Threading.Tasks.Task]::Delay(50).GetAwaiter().GetResult()
}

function Write-QuietScriptsMutantSource {
    <#
    .SYNOPSIS
    Writes a mutant, or restores the original bytes, into a slot's copy of the scripts, retrying a file briefly held.
    .DESCRIPTION
    On Windows a scanner, an indexer or a slot worker still releasing an import can hold the file for a moment: a
    sharing violation (32), a lock violation (33) or an access refusal (5) is retried up to 9 times, 50 ms apart; any
    other failure, and the last one, is raised unchanged.
    .PARAMETER Path
    File of the slot copy.
    .PARAMETER Bytes
    Exact content to write: the mutant's UTF-8 text without BOM, or the original bytes.
    #>
    param([Parameter(Mandatory)][string]$Path,[Parameter(Mandatory)][byte[]]$Bytes)
    for($attempt=0;$attempt -le 9;$attempt++){ # coverage: windows-only
        try{[IO.File]::WriteAllBytes($Path,$Bytes);return}
        catch{
            $code=$_.Exception.GetBaseException().HResult -band 65535
            if(!$IsWindows -or $attempt -ge 9 -or $code -notin @(5,32,33)){throw}
            Wait-QuietScriptsMutantWriteRetry # coverage: windows-only
        }
    }
}

function Copy-QuietScriptsMutationTree {
    <#
    .SYNOPSIS
    Copies a scripts tree into a new slot directory, skipping links, and returns the copy root.
    .PARAMETER Source
    Scripts root to copy.
    .PARAMETER Destination
    New directory.
    #>
    param([Parameter(Mandatory)][string]$Source,[Parameter(Mandatory)][string]$Destination)
    [void][IO.Directory]::CreateDirectory($Destination)
    $pending=[Collections.Generic.Stack[string]]::new();$pending.Push($Source)
    while($pending.Count){
        $directory=$pending.Pop()
        $relative=[IO.Path]::GetRelativePath($Source,$directory)
        $target=if($relative -ceq '.'){$Destination}else{[IO.Path]::Combine($Destination,$relative)}
        [void][IO.Directory]::CreateDirectory($target)
        foreach($entry in [IO.DirectoryInfo]::new($directory).EnumerateFileSystemInfos()){
            if($entry.Attributes.HasFlag([IO.FileAttributes]::ReparsePoint)){continue}
            if($entry -is [IO.DirectoryInfo]){$pending.Push($entry.FullName)}else{[IO.File]::Copy($entry.FullName,[IO.Path]::Combine($target,$entry.Name))}
        }
    }
    $Destination
}

function Get-QuietScriptsMutantMark {
    <#
    .SYNOPSIS
    The mark of a mutant outcome on a progress line: U+2713 killed, U+2717 survived, U+221E timeout; another status keeps its name.
    .PARAMETER Status
    Mutant status.
    #>
    param([Parameter(Mandatory)][string]$Status)
    switch -CaseSensitive ($Status){'Killed'{[string][char]0x2713}'Survived'{[string][char]0x2717}'Timeout'{[string][char]0x221E}default{$Status}}
}

function Copy-QuietScriptsMutationInputs {
    <#
    .SYNOPSIS
    Copies a target's Inputs that lie outside the scripts root into a slot, at the same repository-relative path.
    .DESCRIPTION
    A slot copy holds only the scripts, so a library that resolves a repository file from its own location (for
    example the pinned YAML parser under the Core module's resources) would not find it there. The slot directory
    stands for the repository root: each input file is copied beside the scripts copy, overwriting an earlier copy.
    Files under the scripts root are skipped, because the scripts copy already holds them and may hold a mutant.
    Returns the repository-relative paths copied.
    .PARAMETER WorkspaceRoot
    Repository root the Inputs patterns are relative to.
    .PARAMETER ScriptsRoot
    Unmutated scripts root.
    .PARAMETER Inputs
    Validated patterns of the target.
    .PARAMETER SlotRoot
    Slot directory holding the scripts copy.
    #>
    param([Parameter(Mandatory)][string]$WorkspaceRoot,[Parameter(Mandatory)][string]$ScriptsRoot,[AllowEmptyCollection()][string[]]$Inputs=@(),[Parameter(Mandatory)][string]$SlotRoot)
    $WorkspaceRoot=[IO.Path]::GetFullPath($WorkspaceRoot)
    $scripts=[IO.Path]::GetFullPath($ScriptsRoot)
    $copied=[Collections.Generic.List[string]]::new()
    foreach($path in @(Get-QuietScriptMutationInputFiles -WorkspaceRoot $WorkspaceRoot -Inputs @($Inputs|Where-Object {$_}))){
        if(![IO.Path]::GetRelativePath($scripts,$path).StartsWith('..')){continue}
        $relative=[IO.Path]::GetRelativePath($WorkspaceRoot,$path)
        $destination=[IO.Path]::Combine($SlotRoot,$relative)
        [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($destination))
        [IO.File]::Copy($path,$destination,$true)
        $copied.Add($relative.Replace([IO.Path]::DirectorySeparatorChar,[char]'/'))
    }
    ,$copied.ToArray()
}

function Get-QuietScriptsMutationDeadline {
    <#
    .SYNOPSIS
    Returns the moment the worker stops scheduling: the campaign timeout minus a margin to stop the slots and write the reports.
    .DESCRIPTION
    The margin is a twentieth of the timeout, at least 30 and at most 300 seconds, so the worker ends with its own
    partial report before the supervisor kills it.
    .PARAMETER TimeoutSeconds
    Wall-clock limit of the whole campaign, enforced by the supervisor.
    .PARAMETER Now
    Start of the campaign.
    #>
    param([Parameter(Mandatory)][ValidateRange(1,[int]::MaxValue)][int]$TimeoutSeconds,[Parameter(Mandatory)][DateTimeOffset]$Now)
    $margin=[Math]::Clamp([int][Math]::Ceiling($TimeoutSeconds/20.0),30,300)
    $Now.AddSeconds([Math]::Max(0,$TimeoutSeconds-$margin))
}

function Get-QuietScriptsMutationUtcNow {
    <#
    .SYNOPSIS
    Returns the current UTC time (adapter replaced by test doubles).
    #>
    [DateTimeOffset]::UtcNow
}

function Add-QuietScriptsMutantJournal {
    <#
    .SYNOPSIS
    Appends one final mutant outcome to a run's mutants.jsonl as one UTF-8 line ended by LF, flushed to disk.
    .DESCRIPTION
    The line holds Id, Target, Function, Mutator, Line, Column, Original, Replacement, Status, Seconds, Cached and Key,
    plus Reason when the outcome has one. A process killed while writing leaves at most one line without its LF, which
    Read-QuietScriptsMutantJournal skips.
    .PARAMETER Path
    Journal file; created on the first line.
    .PARAMETER Result
    Mutant result of the worker.
    #>
    param([Parameter(Mandatory)][string]$Path,[Parameter(Mandatory)]$Result)
    $entry=[ordered]@{}
    foreach($name in 'Id','Target','Function','Mutator','Line','Column','Original','Replacement','Status','Seconds','Cached','Key'){$entry[$name]=$Result.$name}
    if($Result.Reason){$entry.Reason=[string]$Result.Reason}
    # GetBytes never writes a byte order mark; WriteThrough puts the line on disk when the stream closes.
    $bytes=[Text.Encoding]::UTF8.GetBytes((ConvertTo-Json -InputObject $entry -Compress -Depth 2)+"`n")
    $stream=[IO.FileStream]::new($Path,[IO.FileMode]::Append,[IO.FileAccess]::Write,[IO.FileShare]::Read,4096,[IO.FileOptions]::WriteThrough)
    try{$stream.Write($bytes,0,$bytes.Length)}finally{$stream.Dispose()}
}

function Read-QuietScriptsMutantJournal {
    <#
    .SYNOPSIS
    Returns the outcomes of a mutants.jsonl in written order, one by one; a missing file has none.
    .DESCRIPTION
    Every complete line ends with LF, so a last line without one was cut short by a killed worker and is skipped. Any
    other line that is not a JSON object with Id, Target, Status and Key fails with ScriptMutationJournalInvalid: <line>.
    .PARAMETER Path
    Journal file.
    #>
    param([Parameter(Mandatory)][string]$Path)
    $entries=[Collections.Generic.List[object]]::new()
    if(![IO.File]::Exists($Path)){return}
    $lines=[IO.File]::ReadAllText($Path).Split("`n")
    for($index=0;$index -lt $lines.Count-1;$index++){
        $entry=if($lines[$index].Length -and (Test-Json -Json $lines[$index] -ErrorAction SilentlyContinue)){ConvertFrom-Json -InputObject $lines[$index]}
        $valid=$entry -is [Management.Automation.PSCustomObject]
        foreach($name in 'Id','Target','Status','Key'){$valid=$valid -and ![string]::IsNullOrEmpty([string]$entry.PSObject.Properties[$name]?.Value)}
        if(!$valid){throw ('ScriptMutationJournalInvalid: {0}' -f ($index+1))}
        $entries.Add($entry)
    }
    $entries.ToArray()
}

function Get-QuietScriptsMutationJournalProgress {
    <#
    .SYNOPSIS
    From the recorded outcomes, tells how many targets finished in request order, the one that stopped and its mutant total.
    .DESCRIPTION
    A target is finished when it recorded as many distinct mutants as it has. Current is the first target that did
    not, empty when every target finished; Total is then -1.
    .PARAMETER Targets
    Campaign targets, in request order.
    .PARAMETER Results
    Recorded outcomes, each with Target and Id.
    .PARAMETER Totals
    Mutant count of each target, in the same order.
    #>
    param([Parameter(Mandatory)][AllowEmptyCollection()][object[]]$Targets,[AllowEmptyCollection()][object[]]$Results=@(),[Parameter(Mandatory)][AllowEmptyCollection()][int[]]$Totals)
    if($Totals.Count -ne $Targets.Count){throw 'ScriptMutationJournalTotalsInvalid'}
    $finished=0
    foreach($target in $Targets){
        $name=[string]$target.Name
        $recorded=@($Results|Where-Object {$null -ne $_ -and [string]$_.Target -ceq $name}|ForEach-Object {[string]$_.Id}|Sort-Object -Unique -CaseSensitive).Count
        if($recorded -lt $Totals[$finished]){break}
        $finished++
    }
    $stopped=$finished -lt $Targets.Count
    # Past the last target the index reads $null, so Current is empty when every target finished.
    [pscustomobject][ordered]@{Finished=$finished;Current=[string]$Targets[$finished].Name;Total=$(if($stopped){$Totals[$finished]}else{-1})}
}

function New-QuietScriptsMutationStopReport {
    <#
    .SYNOPSIS
    Builds the Incomplete report of a campaign that stopped: the finished targets scored, the target it stopped in unscored.
    .DESCRIPTION
    The report is New-QuietScriptMutationReport's with Crash {Target, Error, NotRun}, never Passed. When the target it
    stopped in recorded outcomes, Partial adds them unscored: Name, Module, Recorded, Total, the status counts, Survivors
    and Equivalents, so the survivors reached are named even though the target did not finish.
    .PARAMETER Targets
    Every campaign target, in request order, with Name, Module, Functions and Break.
    .PARAMETER Results
    Outcomes recorded so far.
    .PARAMETER Seed
    Test seed of the campaign.
    .PARAMETER Reason
    Error or reason of the stop.
    .PARAMETER Finished
    Targets finished in request order.
    .PARAMETER Current
    Target it stopped in; empty outside any target.
    .PARAMETER Total
    Mutant count of Current; -1 when unknown.
    #>
    param([Parameter(Mandatory)][AllowEmptyCollection()][object[]]$Targets,[AllowEmptyCollection()][object[]]$Results=@(),[int]$Seed,[Parameter(Mandatory)][string]$Reason,[ValidateRange(0,[int]::MaxValue)][int]$Finished=0,[AllowEmptyString()][string]$Current='',[int]$Total=-1)
    $shaped=@($Targets|ForEach-Object {[pscustomobject]@{Name=[string]$_.Name;Module=[string]$_.Module;Functions=[string[]]@($_.Functions);Break=[int]$_.Break}})
    $notRun=[string[]]@($shaped|Select-Object -Skip ($Finished+[int][bool]$Current)|ForEach-Object {$_.Name})
    $report=New-QuietScriptMutationReport -Targets @($shaped|Select-Object -First $Finished) -Results $Results -Seed $Seed -Crash ([pscustomobject]@{Target=$Current;Error=$Reason;NotRun=$notRun})
    $stopped=@($shaped|Where-Object {$_.Name -ceq $Current})
    $own=@($Results|Where-Object {$null -ne $_ -and [string]$_.Target -ceq $Current})
    if($stopped.Count -and $own.Count){
        $entry=@((New-QuietScriptMutationReport -Targets $stopped -Results $own -Seed $Seed).Targets)[0]
        $partial=[pscustomobject][ordered]@{
            Name=$entry.Name;Module=$entry.Module;Recorded=$own.Count;Total=$(if($Total -ge 0){$Total})
            Killed=$entry.Killed;Survived=$entry.Survived;Timeout=$entry.Timeout;CompileError=$entry.CompileError;Equivalent=$entry.Equivalent;Cached=$entry.Cached
            Survivors=@($entry.Survivors);Equivalents=@($entry.Equivalents)
        }
        $report|Add-Member -NotePropertyName Partial -NotePropertyValue $partial
    }
    $report
}

function Write-QuietScriptsMutationReports {
    <#
    .SYNOPSIS
    Writes report.json, mutants.json and report.md of a run; an Incomplete report's Partial target gets its own section.
    .PARAMETER RunDirectory
    Run directory.
    .PARAMETER Report
    Report from New-QuietScriptMutationReport or New-QuietScriptsMutationStopReport.
    .PARAMETER Results
    Every mutant outcome recorded.
    #>
    param([Parameter(Mandatory)][string]$RunDirectory,[Parameter(Mandatory)]$Report,[AllowEmptyCollection()][object[]]$Results=@())
    Write-WorkspaceJson ([IO.Path]::Combine($RunDirectory,'report.json')) $Report
    Write-WorkspaceJson ([IO.Path]::Combine($RunDirectory,'mutants.json')) @{Mutants=$Results}
    $markdown=ConvertTo-QuietScriptMutationMarkdown $Report
    $partial=$Report.PSObject.Properties['Partial']?.Value
    if($partial){
        $escape={param([string]$Value)$Value.Replace('|','\|').Replace("`r",' ').Replace("`n",' ').Replace('`',"'")}
        $lines=[Collections.Generic.List[string]]::new()
        $lines.Add('');$lines.Add('## Partial target: '+$partial.Name);$lines.Add('')
        $lines.Add(('{0} of {1} mutants recorded before the stop, not scored: killed={2}, timeout={3}, survived={4}, compile errors={5}, equivalent={6}, cached={7}.' -f $partial.Recorded,$(if($null -ne $partial.Total){$partial.Total}else{'?'}),$partial.Killed,$partial.Timeout,$partial.Survived,$partial.CompileError,$partial.Equivalent,$partial.Cached))
        if(@($partial.Survivors).Count){
            $lines.Add('');$lines.Add('| Location | Function | Mutator | Before | After |');$lines.Add('| --- | --- | --- | --- | --- |')
            foreach($row in @($partial.Survivors)){$lines.Add(('| `{0}:{1}:{2}` | {3} | {4} | `{5}` | `{6}` |' -f $partial.Module,$row.Line,$row.Column,$row.Function,$row.Mutator,(& $escape $row.Original),(& $escape $row.Replacement)))}
        }
        $markdown+=($lines -join "`n")+"`n"
    }
    [IO.File]::WriteAllText([IO.Path]::Combine($RunDirectory,'report.md'),$markdown,[Text.UTF8Encoding]::new($false))
}

function Invoke-QuietScriptsMutationWorker {
    <#
    .SYNOPSIS
    Worker body: per target reuses cached outcomes, runs the unmutated baseline twice, then the other mutants on persistent slots.
    .DESCRIPTION
    Each slot owns a scripts copy and one reused pwsh worker (ScriptMutationSlot.psm1). A mutant is written into an idle
    slot's copy, run with bail-on-first-failure, then the original bytes are restored. A slot that times out or crashes
    is restarted, and every slot is recycled after RecycleAfter jobs. The second baseline run in the same worker must
    match the first, which proves that the state reset between runs works for this target. A mutant of a function with
    its own test blocks runs them first, then the other blocks (Get-QuietScriptMutationFocus), once that split has
    passed every baseline test on the unmutated sources; the split is recorded with the baseline. Killed and Survived
    outcomes are written to the cache when it is enabled; with PruneCache, a complete campaign then deletes every cache
    document it did not key. Every final outcome is also appended to <run>/mutants.jsonl as it is known. With a
    ResumeJournal, an outcome recorded there under the mutant's current key is reused. Past DeadlineUtc the worker stops
    scheduling, abandons the jobs still running and writes its partial report with the Timeout state.
    .PARAMETER RequestPath
    request.json written by Invoke-QuietScriptInvokeScriptsMutation.
    #>
    param([Parameter(Mandatory)][string]$RequestPath)
    $ErrorActionPreference='Stop'
    $PSStyle.OutputRendering='PlainText'
    $request=Get-Content -LiteralPath $RequestPath -Raw -Encoding utf8|ConvertFrom-Json -AsHashtable
    $runDirectory=$request.RunDirectory
    $temporary=[string]$request.TempDirectory
    if([string]::IsNullOrWhiteSpace($temporary)){throw 'ScriptMutationRequestInvalid: TempDirectory'}
    # Slot workers inherit this TEMP, so every TestDrive and file a mutant run creates stays in the campaign directory.
    [void][IO.Directory]::CreateDirectory($temporary)
    $env:TEMP=$temporary;$env:TMP=$temporary;$env:TMPDIR=$temporary
    $cache=[string]$request.CacheDirectory
    $readCache=$cache -and !$request.NoInputCache
    $statusPath=[IO.Path]::Combine($runDirectory,'status.json');$summaryPath=[IO.Path]::Combine($runDirectory,'summary.json')
    $journalPath=[IO.Path]::Combine($runDirectory,'mutants.jsonl')
    # ConvertFrom-Json may already have turned the ISO text into a date; the cast accepts both.
    $deadline=if($request.DeadlineUtc){[DateTimeOffset]$request.DeadlineUtc}else{$null}
    $resumeEntries=[Collections.Generic.Dictionary[string,object]]::new([StringComparer]::Ordinal)
    if($request.ResumeJournal){foreach($entry in @(Read-QuietScriptsMutantJournal -Path ([string]$request.ResumeJournal))){$resumeEntries[[string]$entry.Key]=$entry}}
    $status=[ordered]@{
        Project='FrenchExDev2.QuietCli.Scripts.Mutation';Task=('Mutation scripts ('+(@($request.Targets|ForEach-Object {$_.Name}) -join ', ')+')')
        Workspace=$request.WorkspaceRoot;ProjectDirectory=$request.ScriptsRoot;Platform=[Runtime.InteropServices.RuntimeInformation]::RuntimeIdentifier
        StartedUtc=[DateTimeOffset]::UtcNow.ToString('o');ProcessId=$PID;Passed=0;Failed=0;Expected=$null;ExpectedPartial=$true;Counters=[ordered]@{Killed=0;Survived=0;Timeout=0;Cached=0};State='Running';Case='Preparing slots';Error=$null;FinishedUtc=$null
    }
    Write-WorkspaceJson $statusPath $status
    $slotsRoot=[IO.Path]::Combine($temporary,'slots')
    $logsRoot=[IO.Path]::Combine($runDirectory,'logs')
    $results=[Collections.Generic.List[object]]::new()
    $usedKeys=[Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
    $report=$null
    # Targets run in request order: the first $finished are complete, $current is the one running (empty outside any).
    $finished=0;$planned=0;$current='';$currentTotal=-1
    $record={param($Result)
        $results.Add($Result)
        Add-QuietScriptsMutantJournal -Path $journalPath -Result $Result
    }
    $pastDeadline={$null -ne $deadline -and (Get-QuietScriptsMutationUtcNow) -ge $deadline}
    $checkDeadline={if(& $pastDeadline){throw ('ScriptMutationDeadline: stopped scheduling at {0}, before the campaign timeout' -f $deadline.ToUniversalTime().ToString('o'))}}
    $count=[int]$request.ThrottleLimit
    $roots=[string[]]::new($count);$slots=[object[]]::new($count);$generations=[int[]]::new($count)
    # The trusted modules that load and run the tests are part of the engine: editing them invalidates the cache.
    $runner=Get-QuietScriptMutationSha256 (@(foreach($name in 'ScriptMutationSlot.psm1','ScriptsTests.psm1'){(Get-FileHash -LiteralPath ([IO.Path]::Combine($PSScriptRoot,$name)) -Algorithm SHA256).Hash}) -join ',')
    $engine='Pester=6.3.0;PowerShell='+$PSVersionTable.PSVersion+';Platform='+[Runtime.InteropServices.RuntimeInformation]::RuntimeIdentifier+';Runner='+$runner
    # A baseline duration depends on the machine: its key adds the host, so a cache restored elsewhere (CI) reruns it.
    $machine=[Environment]::MachineName+';'+[Environment]::ProcessorCount
    # Lines of the running target's library that only Windows reaches, set per target.
    $windowsOnly=[int[]]@()
    $platformName=Get-QuietScriptsMutationPlatform
    $toResult={param([string]$TargetName,$Mutant,[string]$MutantStatus,[double]$Seconds,[bool]$Cached,[string]$Key)
        $result=[ordered]@{Target=$TargetName}
        foreach($property in $Mutant.PSObject.Properties){$result[$property.Name]=$property.Value}
        $platform=Get-QuietScriptsMutantPlatformStatus -Mutant $Mutant -Status $MutantStatus -Platform $platformName -WindowsOnly $windowsOnly
        if($platform.Reason){$result.Reason=$platform.Reason}
        $result.Status=$platform.Status;$result.Seconds=$Seconds;$result.Cached=$Cached;$result.Key=$Key
        [pscustomobject]$result
    }
    $startSlot={param([int]$Index)
        $generations[$Index]++
        $slots[$Index]=Start-QuietScriptsMutationSlot -Index $Index -Directory ([IO.Path]::Combine($slotsRoot,[string]$Index,'control-'+$generations[$Index])) -ScriptsRoot $roots[$Index] -TestsRoot $request.TestsRoot -WorkspaceRoot $request.WorkspaceRoot -PesterModulePath $request.PesterModulePath -Seed ([int]$request.Seed)
    }
    $retireSlot={param([int]$Index)
        $slot=$slots[$Index]
        if($null -eq $slot){return}
        Stop-QuietScriptsMutationSlot -Slot $slot
        # A worker that wrote to stderr (crash, kill) keeps its log for diagnosis; the slot directory itself is deleted.
        $log=[IO.Path]::Combine($slot.Directory,'worker.stderr.log')
        if([IO.File]::Exists($log) -and ([IO.FileInfo]::new($log)).Length -gt 0){
            [void][IO.Directory]::CreateDirectory($logsRoot)
            [IO.File]::Copy($log,[IO.Path]::Combine($logsRoot,('slot-{0}-{1}.stderr.log' -f $Index,$generations[$Index])),$true)
        }
        $slots[$Index]=$null
    }
    $runJob={param([int]$Index,[string]$Name,[string[]]$Files,[int]$Timeout)
        if($null -eq $slots[$Index] -or !$slots[$Index].Alive){& $retireSlot $Index;& $startSlot $Index}
        # A baseline prints each test as it ends, as a script test run does: its lines follow the slot's output log
        # from where the previous job left it.
        $log=[IO.Path]::Combine($slots[$Index].Directory,'worker.stdout.log')
        $live=New-QuietScriptsTestLiveShard -Path $log -Label ($current+' '+$Name)
        if([IO.File]::Exists($log)){$live.Position=[IO.FileInfo]::new($log).Length}
        Submit-QuietScriptsMutationJob -Slot $slots[$Index] -Name $Name -UnitTestFiles $Files -TimeoutSeconds $Timeout -Live
        $outcome=Wait-QuietScriptsMutationJob -Slot $slots[$Index] -OnPoll {foreach($line in @(Read-QuietScriptsTestLiveShard -State $live)){
            Write-Host $line
            # The monitor's Case counts the baseline's tests as they end: 'Baseline <target> (…) | baseline: 152 ✓, 0 ✗'.
            $status.Case=('{0} | {1}: {2} {3}, {4} {5}' -f $baselineCase,$Name,$live.Passed,[char]0x2713,$live.Failed,[char]0x2717)
            Write-WorkspaceJson $statusPath $status
        }}
        # The tests in the order they ran, with their times: the focus checks are weighed on them.
        $lastTests.Value=$live.Tests.ToArray()
        $outcome
    }
    $lastTests=@{Value=@()}
    # Runs unmutated jobs {Name, Phases} on every slot at once and returns their outcomes by name.
    # A focus check passes with every baseline test (Expected) and no failure.
    $passes={param($Outcome,[int]$Expected) $Outcome.State -ceq 'Success' -and $Outcome.Failed -eq 0 -and $Outcome.Passed -eq $Expected}
    $runAll={param([object[]]$Jobs,[string[]]$Files,[int]$Timeout,[int]$Expected)
        $pending=[Collections.Generic.Queue[object]]::new($Jobs);$running=@{};$outcomes=@{};$checked=0
        # Each check prints its tests as they end, as a baseline does, labelled '<target> focus <function>'.
        $lives=@{};$states=[Collections.Generic.List[hashtable]]::new()
        # The monitor's Case follows the checks and the tests they ran:
        # 'Focus <target> | <checked>/<checks> checked, <running> running | <passed> ✓, <failed> ✗'.
        $show={
            $passed=0;$failed=0;foreach($state in $states){$passed+=$state.Passed;$failed+=$state.Failed}
            $status.Case=('Focus {0} | {1}/{2} checked, {3} running | {4} {5}, {6} {7}' -f $current,$checked,$Jobs.Count,$running.Count,$passed,[char]0x2713,$failed,[char]0x2717)
            Write-WorkspaceJson $statusPath $status
        }
        $follow={param([int]$Index) $printed=$false;foreach($line in @(Read-QuietScriptsTestLiveShard -State $lives[$Index])){Write-Host $line;$printed=$true};$printed}
        while($pending.Count -or $running.Count){
            for($index=0;$index -lt $count -and $pending.Count;$index++){
                if($running.ContainsKey($index)){continue}
                if($null -eq $slots[$index] -or !$slots[$index].Alive -or $slots[$index].Jobs -ge [int]$request.RecycleAfter){& $retireSlot $index;& $startSlot $index}
                $job=$pending.Dequeue()
                # The check's lines follow the slot's output log from where the previous job left it.
                $log=[IO.Path]::Combine($slots[$index].Directory,'worker.stdout.log')
                $lives[$index]=New-QuietScriptsTestLiveShard -Path $log -Label ($current+' focus '+$job.Name)
                if([IO.File]::Exists($log)){$lives[$index].Position=[IO.FileInfo]::new($log).Length}
                $states.Add($lives[$index])
                Submit-QuietScriptsMutationJob -Slot $slots[$index] -Name $job.Name -UnitTestFiles $Files -Phases $job.Phases -TimeoutSeconds $Timeout -Live
                $running[$index]=$job
                & $show
            }
            foreach($index in @($running.Keys)){
                $outcome=Receive-QuietScriptsMutationJob -Slot $slots[$index]
                $printed=& $follow $index
                if($null -eq $outcome){if($printed){& $show};continue}
                if($outcome.State -cin @('Crash','Corrupted')){$slots[$index].Alive=$false}
                $name=$running[$index].Name
                $outcomes[$name]=$outcome;$running.Remove($index);$checked++
                # One line per check, as a mutant: '[✓][<target> focus 2/5][<function>] 41s'.
                Write-Host ('[{0}][{1} focus {2}/{3}][{4}] {5}' -f $(if(& $passes $outcome $Expected){[char]0x2713}else{[char]0x2717}),$current,$checked,$Jobs.Count,$name,(Format-RunDuration ([double]$outcome.Seconds*1000)))
            }
            if($running.Count){[void][Threading.Tasks.Task]::Delay(20).GetAwaiter().GetResult()}
        }
        & $show
        $outcomes
    }
    try{
        Write-Host ("Seed: $($request.Seed) (replay with -Seed $($request.Seed))")
        Write-Host ('Cache: '+$(if($cache){$cache}else{'disabled'}))
        if($request.NoInputCache){Write-Host 'Cache: skipping saved outcomes and baselines; writing fresh results.'}
        for($index=0;$index -lt $count;$index++){
            $roots[$index]=Copy-QuietScriptsMutationTree -Source $request.ScriptsRoot -Destination ([IO.Path]::Combine($slotsRoot,[string]$index,'scripts'))
            & $startSlot $index
        }
        foreach($targetEntry in @($request.Targets)){
            $current=[string]$targetEntry.Name
            $relative=[string]$targetEntry.Module
            $files=[string[]]@($targetEntry.UnitTestFiles)
            # Each function's own test blocks run first, then the others: a killed mutant usually stops early.
            $focus=Get-QuietScriptMutationFocus -Sources @($files|ForEach-Object {[IO.File]::ReadAllText([IO.Path]::Combine($request.TestsRoot,$_))}) -Functions @($targetEntry.Functions)
            $original=[IO.File]::ReadAllBytes([IO.Path]::Combine($request.ScriptsRoot,$relative))
            $text=[Text.UTF8Encoding]::new($false).GetString($original)
            if($text.Length -and $text[0] -eq [char]0xFEFF){$text=$text.Substring(1)}
            $mutants=@(Get-QuietScriptMutants -Text $text -Functions @($targetEntry.Functions) -Module $relative)
            $windowsOnly=[int[]](Get-QuietScriptsCoverageExclusions -Path ([IO.Path]::Combine($request.ScriptsRoot,$relative)))
            # The tests may read repository files beside the scripts (declared as Inputs): every slot gets them.
            foreach($root in $roots){$null=Copy-QuietScriptsMutationInputs -WorkspaceRoot $request.WorkspaceRoot -ScriptsRoot $request.ScriptsRoot -Inputs ([string[]]@($targetEntry.Inputs)) -SlotRoot ([IO.Path]::GetDirectoryName($root))}
            $currentTotal=$mutants.Count
            $split=Select-QuietScriptMutationEquivalents -Mutants $mutants -Equivalent @($targetEntry.Equivalent) -Platform (Get-QuietScriptsMutationPlatform) -Target $targetEntry.Name
            # Every outcome carries its key, cache or not: the journal and -Resume match on it.
            $fingerprint=Get-QuietScriptMutationTargetFingerprint -ScriptsRoot $request.ScriptsRoot -TestsRoot $request.TestsRoot -WorkspaceRoot $request.WorkspaceRoot -Target $targetEntry
            $keys=Get-QuietScriptMutantCacheKeys -Mutants $mutants -TargetFingerprint $fingerprint -EngineFingerprint $engine
            if($cache){foreach($value in $keys.Values){[void]$usedKeys.Add($value)}}
            foreach($mutant in $split.Equivalent){& $record (& $toResult $targetEntry.Name $mutant 'Equivalent' 0 $false $keys[[string]$mutant.Id])}
            $baselineKey=if($cache){Get-QuietScriptMutationBaselineKey -TargetFingerprint $fingerprint -EngineFingerprint $engine -Machine $machine}else{$null}
            if($baselineKey){[void]$usedKeys.Add($baselineKey)}
            $queue=[Collections.Generic.Queue[object]]::new();$reused=0;$resumed=0
            foreach($mutant in $split.Run){
                $key=$keys[[string]$mutant.Id]
                $source=New-QuietScriptMutantSource -Text $text -Mutant $mutant
                if(!$source.Compiles){& $record (& $toResult $targetEntry.Name $mutant 'CompileError' 0 $false $key);continue}
                $hit=if($readCache){Read-QuietScriptMutantCache -Directory $cache -Key $key}else{$null}
                if($null -ne $hit){& $record (& $toResult $targetEntry.Name $mutant $hit.Status $hit.Seconds $true $key);$reused++;continue}
                # An earlier run's outcome counts only under the same key: same engine, sources, tests, inputs and mutant.
                $prior=$null
                if($resumeEntries.TryGetValue($key,[ref]$prior) -and [string]$prior.Status -cin @('Killed','Survived','Timeout')){
                    & $record (& $toResult $targetEntry.Name $mutant ([string]$prior.Status) ([double]$prior.Seconds) $true $key);$reused++;$resumed++;continue
                }
                $queue.Enqueue([pscustomobject]@{Mutant=$mutant;Text=$source.Text;Retries=0})
            }
            if($resumed){Write-Host ("Progress: Resumed $($targetEntry.Name) | reused=$resumed from $($request.ResumeJournal)")}
            # The monitor's Total: the mutants that run, known in full once the last target is planned.
            $planned++
            $status.Expected=[int]$status.Expected+$queue.Count;$status.ExpectedPartial=$planned -lt @($request.Targets).Count
            # The monitor's columns; an equivalent is not one of them.
            $status.Counters.Cached+=$reused
            if($queue.Count -eq 0){
                Write-Host ("Progress: Cached $($targetEntry.Name) | mutants=$($mutants.Count) reused=$reused equivalent=$($split.Equivalent.Count)")
                $finished++
                continue
            }
            & $checkDeadline
            # A baseline already proven on this machine for the same engine, sources and tests is not run again.
            $known=if($readCache){Read-QuietScriptMutationBaseline -Directory $cache -Key $baselineKey}else{$null}
            if($null -ne $known){
                $timeout=Get-QuietScriptMutantTimeout $known.Seconds
                $proven=@($known.Focus|Where-Object {$focus.Contains($_)})
                Write-Host ("Progress: Baseline $($targetEntry.Name) reused | passed=$($known.Passed) seconds=$($known.Seconds) mutant timeout=${timeout}s focused=$($proven.Count)")
            }else{
                $baselineCase=('Baseline {0} ({1} mutants, {2} cached)' -f $targetEntry.Name,$mutants.Count,$reused)
                $status.Case=$baselineCase;Write-WorkspaceJson $statusPath $status
                Write-Host ("Progress: Baseline $($targetEntry.Name) | mutants=$($mutants.Count) cached=$reused")
                # The failed tests of a baseline run, each with its file, message and stack; the run error without any.
                $describe={param($Run)
                    $diagnostics=@($Run.Failures|ForEach-Object {
                        $text=('{0} ({1}): {2}' -f $_.Name,$_.File,$_.Message)
                        if($_.StackTrace){$text+="`n"+[string]$_.StackTrace}
                        $text
                    })
                    if($diagnostics.Count){$diagnostics -join "`n`n"}else{[string]$Run.Error}
                }
                $baseline=& $runJob 0 'baseline' $files 1800
                $order=$lastTests.Value
                if($baseline.State -cne 'Success' -or $baseline.Failed -ne 0 -or $baseline.Passed -eq 0){
                    throw ("ScriptMutationBaselineFailed: {0} state={1} passed={2} failed={3}; {4}" -f $targetEntry.Name,$baseline.State,$baseline.Passed,$baseline.Failed,(& $describe $baseline))
                }
                $reuse=& $runJob 0 'baseline-reuse' $files 1800
                if($reuse.State -cne 'Success' -or $reuse.Failed -ne 0 -or $reuse.Passed -ne $baseline.Passed){throw ("ScriptMutationSlotStateLeak: {0} first={1} second={2} state={3}; {4}" -f $targetEntry.Name,$baseline.Passed,$reuse.Passed,$reuse.State,(& $describe $reuse))}
                $seconds=[Math]::Max($baseline.Seconds,$reuse.Seconds)
                $timeout=Get-QuietScriptMutantTimeout $seconds
                # A split is used only once it runs every baseline test and passes: a block that needs another to run
                # first would otherwise fail and falsely kill the mutants of that function.
                # A check costs about one full run: it runs only when the function's mutants would otherwise run more
                # than that in other tests before their own, on average ('Progress: Focus skipped …' otherwise).
                $counts=@{};foreach($item in $queue){$counts[[string]$item.Mutant.Function]++}
                $worth=@(Select-QuietScriptMutationFocusChecks -Focus $focus -Tests $order -Mutants $counts -SuiteSeconds $seconds)
                foreach($skip in $worth|Where-Object {!$_.Check}){
                    Write-Host ("Progress: Focus skipped $($targetEntry.Name) | $($skip.Function) mutants=$($skip.Mutants) offset=$($skip.OffsetSeconds)s gain=$($skip.GainSeconds)s suite=$($seconds)s")
                }
                $checks=@($worth|Where-Object Check|ForEach-Object {[pscustomobject]@{Name=$_.Function;Phases=@($focus[$_.Function].Focus,$focus[$_.Function].Rest)}})
                $outcomes=if($checks.Count){& $runAll $checks $files $timeout $baseline.Passed}else{@{}}
                $proven=[Collections.Generic.List[string]]::new()
                foreach($check in $checks){
                    $outcome=$outcomes[$check.Name]
                    if(& $passes $outcome $baseline.Passed){$proven.Add($check.Name);continue}
                    Write-Host ("Progress: Focus dropped $($targetEntry.Name) | $($check.Name) state=$($outcome.State) passed=$($outcome.Passed) failed=$($outcome.Failed) expected=$($baseline.Passed)")
                }
                if($baselineKey){$null=Write-QuietScriptMutationBaseline -Directory $cache -Key $baselineKey -Passed $baseline.Passed -Seconds $seconds -Focus $proven.ToArray()}
                Write-Host ("Progress: Baseline $($targetEntry.Name) passed | passed=$($baseline.Passed) seconds=$($baseline.Seconds) reuse=$($reuse.Seconds) mutant timeout=${timeout}s focused=$($proven.Count)/$($focus.Count)")
            }
            $active=@{};$done=0;$total=$queue.Count
            while($queue.Count -or $active.Count){
                # The jobs still running are abandoned: their mutants have no outcome yet and rerun on resume.
                & $checkDeadline
                for($slot=0;$slot -lt $count -and $queue.Count;$slot++){
                    if($active.ContainsKey($slot)){continue}
                    if($null -eq $slots[$slot] -or !$slots[$slot].Alive -or $slots[$slot].Jobs -ge [int]$request.RecycleAfter){& $retireSlot $slot;& $startSlot $slot}
                    $item=$queue.Dequeue()
                    Write-QuietScriptsMutantSource -Path ([IO.Path]::Combine($roots[$slot],$relative)) -Bytes ([Text.UTF8Encoding]::new($false).GetBytes($item.Text))
                    $phases=if($proven -ccontains $item.Mutant.Function){@($focus[$item.Mutant.Function].Focus,$focus[$item.Mutant.Function].Rest)}else{@()}
                    Submit-QuietScriptsMutationJob -Slot $slots[$slot] -Name $item.Mutant.Id -UnitTestFiles $files -Bail -Phases $phases -TimeoutSeconds $timeout
                    $active[$slot]=$item
                }
                foreach($slot in @($active.Keys)){
                    $outcome=Receive-QuietScriptsMutationJob -Slot $slots[$slot]
                    if($null -eq $outcome){continue}
                    $item=$active[$slot];$active.Remove($slot)
                    Write-QuietScriptsMutantSource -Path ([IO.Path]::Combine($roots[$slot],$relative)) -Bytes $original
                    # A crashed worker may hold broken state; a corrupted one was damaged by an earlier run, so its
                    # job is replayed on a fresh worker rather than counted against this mutant.
                    if($outcome.State -cin @('Crash','Corrupted')){$slots[$slot].Alive=$false}
                    if($outcome.State -ceq 'Corrupted'){
                        if($item.Retries -ge 1){throw "ScriptMutationSlotCorrupted: $($targetEntry.Name) $($item.Mutant.Id); $($outcome.Error)"}
                        $item.Retries++;$queue.Enqueue($item)
                        Write-Host ("Progress: Replay $($targetEntry.Name) | $($item.Mutant.Id) on a fresh slot ($($outcome.Error))")
                        continue
                    }
                    $mutantStatus=Get-QuietScriptMutantStatus -State $outcome.State -Failed $outcome.Failed -TimedOut:$outcome.TimedOut
                    if($cache){$null=Write-QuietScriptMutantCache -Directory $cache -Key $keys[[string]$item.Mutant.Id] -Status $mutantStatus -Seconds $outcome.Seconds -Seed ([int]$request.Seed)}
                    $result=& $toResult $targetEntry.Name $item.Mutant $mutantStatus $outcome.Seconds $false $keys[[string]$item.Mutant.Id]
                    & $record $result
                    # The recorded status: a survivor on a Windows-only line counts as an equivalent outside Windows.
                    $done++;if($status.Counters.Contains($result.Status)){$status.Counters[$result.Status]++}
                    $status.Passed=[int]$status.Passed+$(if($result.Status -ceq 'Survived'){0}else{1});$status.Failed=[int]$status.Failed+$(if($result.Status -ceq 'Survived'){1}else{0})
                    $status.Case=('{0} {1}/{2}' -f $targetEntry.Name,$done,$total)
                    Write-WorkspaceJson $statusPath $status
                    # The shape of a test result line, '[<mark>][<label>][<subject>]': the mark first, so a survivor shows down the left edge.
                    # Then the time the mutant took: 850ms, 12s, 1m14s.
                    Write-Host ('[{0}][{1} {2}/{3}][{4} L{5}] {6}' -f (Get-QuietScriptsMutantMark $result.Status),$targetEntry.Name,$done,$total,$result.Mutator,$result.Line,(Format-RunDuration ([double]$result.Seconds*1000)))
                }
                if($active.Count){[void][Threading.Tasks.Task]::Delay(20).GetAwaiter().GetResult()}
            }
            $finished++
        }
        $current=''
        $report=New-QuietScriptMutationReport -Targets @($request.Targets|ForEach-Object {[pscustomobject]@{Name=$_.Name;Module=$_.Module;Functions=[string[]]@($_.Functions);Break=[int]$_.Break}}) -Results $results.ToArray() -Seed ([int]$request.Seed)
        Write-QuietScriptsMutationReports -RunDirectory $runDirectory -Report $report -Results $results.ToArray()
        # Only a campaign that keyed every selected target prunes: an aborted one would drop outcomes it never reached.
        if($cache -and $request.PruneCache){Write-Host ('Cache: pruned '+(Remove-QuietScriptMutantCacheUnused -Directory $cache -Keys @($usedKeys))+' unused documents, kept '+$usedKeys.Count+' keys')}
        $status.State=$(if($report.Passed){'Success'}else{'Failed'})
        $status.Case=((@($report.Targets)|ForEach-Object {'{0} {1:0.##} % (break {2}, cached {3})' -f $_.Name,[double]$_.Score,$_.Break,$_.Cached}) -join '; ')
    }catch{
        $message=$_.Exception.Message
        $detail=$message
        if($_.ScriptStackTrace){$detail+="`n"+[string]$_.ScriptStackTrace}
        $timedOut=$message.StartsWith('ScriptMutationDeadline:',[StringComparison]::Ordinal)
        Write-Host ($(if($timedOut){'Worker deadline: '}else{'Worker error: '})+$message)
        $status.State=$(if($timedOut){'Timeout'}else{'Crash'});$status.Failed=[int]$status.Failed+1;$status.Error=$detail
        $status.Case=('Mutation campaign stopped{0}; {1} of {2} targets finished' -f $(if($current){' in '+$current}),$finished,@($request.Targets).Count)
        # The finished targets keep their report; a complete report already written (a prune failure) is kept as is.
        if($null -eq $report){
            try{
                $stopped=New-QuietScriptsMutationStopReport -Targets @($request.Targets) -Results $results.ToArray() -Seed ([int]$request.Seed) -Reason $detail -Finished $finished -Current $current -Total $(if($current){$currentTotal}else{-1})
                Write-QuietScriptsMutationReports -RunDirectory $runDirectory -Report $stopped -Results $results.ToArray()
            }catch{Write-Host ('Partial report failed: '+$_.Exception.Message)}
        }
    }finally{
        for($index=0;$index -lt $count;$index++){try{& $retireSlot $index}catch{Write-Host ('Slot stop failed: '+$_.Exception.Message)}}
        if([IO.Directory]::Exists($slotsRoot)){try{[IO.Directory]::Delete($slotsRoot,$true)}catch{Write-Host ('Slot cleanup failed: '+$_.Exception.Message)}}
    }
    $status.FinishedUtc=[DateTimeOffset]::UtcNow.ToString('o')
    Write-WorkspaceJson $statusPath $status
    Write-WorkspaceJson $summaryPath @{State=$status}
}

Export-ModuleMember -Function Invoke-QuietScriptInvokeScriptsMutation,Copy-QuietScriptsMutationTree,Copy-QuietScriptsMutationInputs,Invoke-QuietScriptsMutationWorker,Get-QuietScriptsMutationDeadline,Add-QuietScriptsMutantJournal,Read-QuietScriptsMutantJournal,Get-QuietScriptsMutationJournalProgress,New-QuietScriptsMutationStopReport,Write-QuietScriptsMutationReports
