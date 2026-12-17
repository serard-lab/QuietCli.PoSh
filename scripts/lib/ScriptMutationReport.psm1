#Objective: Judges PSMutant reports against the 100 % gate, renders them as Markdown and checks that CI batches cover every selected module.
#requires -Version 7.6

function Format-QuietScriptsMutationScore {
    <#
    .SYNOPSIS
    Formats a module score in the invariant culture ('87.5 %'), or 'no mutant' for a module without one.
    .PARAMETER Score
    Score in percent, or null.
    #>
    [OutputType([string])]
    param([AllowNull()]$Score)
    if($null -eq $Score){return 'no mutant'}
    ([double]$Score).ToString([Globalization.CultureInfo]::InvariantCulture)+' %'
}

function Get-QuietScriptsMutationOutcome {
    <#
    .SYNOPSIS
    Judges a PSMutant report against the selected modules.
    .DESCRIPTION
    Passed only for a full run (not Partial, Recheck or Changed) that reports no file outside the selection, has no stale
    equivalent and no runtime error, and leaves no survivor in any file. PSMutant rounds a score to one decimal, so a
    file with one survivor among thousands of mutants can show 100 %: the survivors decide, not the score. A module
    without any covered mutant passes with no row, and so does a row with no mutant left once the declared equivalents
    are excluded, which PSMutant scores 0. Mutants on lines that the module's tests never run are not scored
    (coveredLinesOnly): they are counted in Uncovered, and the coverage campaign judges those lines. Killed includes
    TimedOut, as in PSMutant. Reasons lists every failed condition.
    .PARAMETER Report
    Parsed report.json, or null when PSMutant wrote none.
    .PARAMETER Modules
    Selected modules, from Select-QuietScriptMutationModules: Name and Path.
    #>
    param([AllowNull()]$Report,[Parameter(Mandatory)][object[]]$Modules)
    $reasons=[Collections.Generic.List[string]]::new()
    if($null -eq $Report){
        $reasons.Add('no report')
        return [pscustomobject][ordered]@{Passed=$false;Reasons=$reasons.ToArray();Score=$null;Total=0;Killed=0;Survived=0;TimedOut=0;Uncovered=0;Reused=0;Files=@();Survivors=@()}
    }
    $mode=[string]$Report.PSObject.Properties['mode']?.Value
    if($mode){$reasons.Add("mode $mode")}
    $rows=@($Report.PSObject.Properties['perFile']?.Value)
    $files=foreach($module in $Modules){
        $row=$rows|Where-Object {$_.file -ceq $module.Path}|Select-Object -First 1
        # PSMutant scores 0 a file whose every mutant is declared equivalent (total 0): it has no mutant to judge.
        if($null -eq $row -or [int]$row.total -eq 0){
            [pscustomobject][ordered]@{Name=$module.Name;File=$module.Path;Score=$null;Total=0;Killed=0;Survived=0;TimedOut=0}
            continue
        }
        if([int]$row.survived -gt 0 -or [double]$row.score -lt 100){$reasons.Add(('{0} {1}, {2} survived' -f $module.Name,(Format-QuietScriptsMutationScore $row.score),[int]$row.survived))}
        [pscustomobject][ordered]@{Name=$module.Name;File=$module.Path;Score=[double]$row.score;Total=[int]$row.total;Killed=[int]$row.killed;Survived=[int]$row.survived;TimedOut=[int]$row.timedOut}
    }
    foreach($row in $rows){if($null -ne $row -and [string]$row.file -cnotin @($Modules.Path)){$reasons.Add("unselected file $($row.file)")}}
    $stale=@($Report.PSObject.Properties['staleEquivalents']?.Value|Where-Object {$_})
    if($stale.Count){$reasons.Add("$($stale.Count) stale equivalents")}
    $runtime=[int]($Report.PSObject.Properties['runtimeErrors']?.Value)
    if($runtime){$reasons.Add("$runtime runtime errors")}
    $survivors=@($Report.PSObject.Properties['mutants']?.Value|Where-Object {$_.Status -ceq 'Survived'}|ForEach-Object {[pscustomobject][ordered]@{File=$_.File;Line=$_.Line;Function=$_.Function;Operator=$_.Operator;Description=$_.Description}})
    [pscustomobject][ordered]@{
        Passed=$reasons.Count -eq 0;Reasons=$reasons.ToArray();Score=$Report.PSObject.Properties['mutationScore']?.Value
        Total=[int]$Report.PSObject.Properties['total']?.Value;Killed=[int]$Report.PSObject.Properties['killed']?.Value;Survived=[int]$Report.PSObject.Properties['survived']?.Value
        TimedOut=[int]$Report.PSObject.Properties['timedOut']?.Value;Uncovered=[int]$Report.PSObject.Properties['skippedAsUncovered']?.Value
        Reused=[int]$Report.PSObject.Properties['reused']?.Value;Files=@($files);Survivors=$survivors
    }
}

function ConvertTo-QuietScriptsMutationMarkdown {
    <#
    .SYNOPSIS
    Renders an outcome as Markdown: verdict, one row per module, then every survivor.
    .PARAMETER Outcome
    Result of Get-QuietScriptsMutationOutcome, or the result.json of a campaign.
    .PARAMETER State
    State of the worker: Success, Failed, Timeout or Crash.
    #>
    [OutputType([string])]
    param([Parameter(Mandatory)]$Outcome,[Parameter(Mandatory)][string]$State)
    $cell={param($Text) ([string]$Text).Replace('|','\|').Replace("`r",' ').Replace("`n",' ')}
    $lines=[Collections.Generic.List[string]]::new()
    $lines.Add('# Script mutation (PSMutant)')
    $lines.Add('')
    $verdict=if($Outcome.Passed -and $State -ceq 'Success'){'Passed'}else{'Failed'}
    $lines.Add(('{0}: state {1}, {2} mutants, {3} killed, {4} timed out, {5} survived, {6} not covered by the tests, {7} verdicts reused from the previous report.' -f $verdict,$State,[int]$Outcome.Total,[int]$Outcome.Killed,[int]$Outcome.TimedOut,[int]$Outcome.Survived,[int]$Outcome.Uncovered,[int]$Outcome.Reused))
    foreach($reason in $Outcome.Reasons){$lines.Add('- '+(& $cell $reason))}
    $lines.Add('')
    $lines.Add('| Module | Score | Mutants | Killed | Timed out | Survived |')
    $lines.Add('| --- | ---: | ---: | ---: | ---: | ---: |')
    foreach($file in $Outcome.Files){$lines.Add(('| {0} | {1} | {2} | {3} | {4} | {5} |' -f (& $cell $file.Name),(Format-QuietScriptsMutationScore $file.Score),[int]$file.Total,[int]$file.Killed,[int]$file.TimedOut,[int]$file.Survived))}
    if(@($Outcome.Survivors).Count){
        $lines.Add('')
        $lines.Add('## Survivors')
        $lines.Add('')
        foreach($survivor in $Outcome.Survivors){$lines.Add(('- {0}:{1} {2} {3}: `{4}`' -f (& $cell $survivor.File),$survivor.Line,(& $cell $survivor.Function),$survivor.Operator,(& $cell $survivor.Description).Replace('`',"'")))}
    }
    ($lines -join "`n")+"`n"
}

function Assert-QuietScriptMutationShards {
    <#
    .SYNOPSIS
    Accepts the result.json files of CI batches only when together they cover every required module exactly once, each passing.
    .DESCRIPTION
    Every result must have SchemaVersion 1 and name its Modules. A module missing from every result, named twice,
    unknown to the configuration, reported for another file, or in a batch that did not pass (state other than
    Success, or a failed gate) is an issue. All issues are reported together (ScriptMutationShardReportsMissing,
    ScriptMutationShardReportInvalid, ScriptMutationShardUnknown, ScriptMutationShardDuplicate,
    ScriptMutationShardMissing, ScriptMutationShardStale, ScriptMutationShardFailed). Returns the completion receipt
    {SchemaVersion, Passed, Targets}.
    .PARAMETER Modules
    Required modules, from Read-QuietScriptMutationConfig: Name and Path.
    .PARAMETER Results
    Parsed result.json documents, one per batch.
    #>
    param([Parameter(Mandatory)][object[]]$Modules,[AllowEmptyCollection()][AllowNull()][object[]]$Results=@())
    $issues=[Collections.Generic.List[string]]::new()
    $known=[Collections.Generic.Dictionary[string,object]]::new([StringComparer]::Ordinal)
    foreach($module in $Modules){$known[[string]$module.Name]=$module}
    $seen=[Collections.Generic.Dictionary[string,object]]::new([StringComparer]::Ordinal)
    $documents=@($Results|Where-Object {$null -ne $_})
    if(!$documents.Count){$issues.Add('ScriptMutationShardReportsMissing')}
    foreach($result in $documents){
        $names=@($result.PSObject.Properties['Modules']?.Value)
        if([string]$result.PSObject.Properties['SchemaVersion']?.Value -cne '1' -or !$names.Count){$issues.Add('ScriptMutationShardReportInvalid');continue}
        $passed=$result.PSObject.Properties['Passed']?.Value -is [bool] -and $result.Passed -and [string]$result.PSObject.Properties['State']?.Value -ceq 'Success'
        foreach($name in $names){
            $name=[string]$name
            if(!$known.ContainsKey($name)){$issues.Add('ScriptMutationShardUnknown: '+$name);continue}
            if($seen.ContainsKey($name)){$issues.Add('ScriptMutationShardDuplicate: '+$name);continue}
            $file=@($result.PSObject.Properties['Files']?.Value|Where-Object {$null -ne $_ -and [string]$_.Name -ceq $name})|Select-Object -First 1
            if($null -eq $file -or [string]$file.File -cne [string]$known[$name].Path){$issues.Add('ScriptMutationShardStale: '+$name);continue}
            if(!$passed){$issues.Add('ScriptMutationShardFailed: '+$name);continue}
            $seen.Add($name,$file)
        }
    }
    $rows=foreach($module in $Modules){
        $name=[string]$module.Name
        if(!$seen.ContainsKey($name)){
            if(!@($issues|Where-Object {$_ -cmatch (': '+[regex]::Escape($name)+'$')}).Count){$issues.Add('ScriptMutationShardMissing: '+$name)}
            continue
        }
        $file=$seen[$name]
        [pscustomobject][ordered]@{Name=$name;File=[string]$module.Path;Score=$file.Score;Total=[int]$file.Total;Killed=[int]$file.Killed;Survived=[int]$file.Survived;TimedOut=[int]$file.TimedOut}
    }
    if($issues.Count){throw ($issues -join '; ')}
    [pscustomobject][ordered]@{SchemaVersion=1;Passed=$true;Targets=@($rows)}
}

Export-ModuleMember -Function Format-QuietScriptsMutationScore, Get-QuietScriptsMutationOutcome, ConvertTo-QuietScriptsMutationMarkdown, Assert-QuietScriptMutationShards
