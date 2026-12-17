#Objective: Selects the script test files and mutation targets that a change under scripts/ or test/scripts/ can affect.
#requires -Version 7.6
Import-Module ([IO.Path]::Combine($PSScriptRoot,'ScriptMutation.psm1')) -DisableNameChecking -ErrorAction Stop
Import-Module ([IO.Path]::Combine($PSScriptRoot,'ScriptMutationCache.psm1')) -DisableNameChecking -ErrorAction Stop

function Get-QuietScriptsTestFiles {
    <#
    .SYNOPSIS
    Lists the *.Tests.ps1 files under unit/ and integration/ of a tests root, relative to it with '/', in ordinal order.
    .PARAMETER TestsRoot
    Tests root.
    #>
    param([Parameter(Mandatory)][string]$TestsRoot)
    $TestsRoot=[IO.Path]::GetFullPath($TestsRoot)
    $files=[string[]]@(foreach($kind in 'unit','integration'){
        foreach($path in @(Get-QuietScriptMutationTreeFiles ([IO.Path]::Combine($TestsRoot,$kind)))){
            if($path.EndsWith('.Tests.ps1',[StringComparison]::Ordinal)){[IO.Path]::GetRelativePath($TestsRoot,$path).Replace([IO.Path]::DirectorySeparatorChar,[char]'/')}
        }
    })
    [Array]::Sort($files,[StringComparer]::Ordinal)
    $files
}

function Compare-QuietScriptMutationCatalogue {
    <#
    .SYNOPSIS
    Finds added or edited targets using the literal baseline and the validated current catalogue.
    .PARAMETER Previous
    The catalogue text read from the baseline commit.
    .PARAMETER CurrentPath
    Path of the current catalogue, already validated by the mutation loader.
    #>
    param([string]$Previous,[string]$CurrentPath)
    if(!$Previous){return}
    $tokens=$null
    $errors=$null
    $ast=[Management.Automation.Language.Parser]::ParseInput($Previous,[ref]$tokens,[ref]$errors)
    $statements=$ast.EndBlock.Statements
    if($errors.Count -or $statements.Count -ne 1 -or $statements[0] -isnot [Management.Automation.Language.PipelineAst]){return}
    $elements=$statements[0].PipelineElements
    if($elements.Count -ne 1 -or $elements[0].Expression -isnot [Management.Automation.Language.HashtableAst]){return}
    try{$baseline=$elements[0].Expression.SafeGetValue()}catch{return}
    if($baseline.Count -ne 1 -or !$baseline.ContainsKey('Targets') -or !@($baseline.Targets).Count){return}

    $before=[Collections.Generic.Dictionary[string,hashtable]]::new([StringComparer]::OrdinalIgnoreCase)
    foreach($target in $baseline.Targets){
        if($target -isnot [hashtable] -or $target.Name -isnot [string] -or !$target.Name -or !$before.TryAdd($target.Name,$target)){return}
    }
    $current=Import-PowerShellDataFile -LiteralPath $CurrentPath
    $names=@($current.Targets | ForEach-Object Name)
    if(@($before.Keys | Where-Object {$_ -cnotin $names}).Count){return}

    $changed=@(foreach($target in $current.Targets){
        $old=$null
        if(!$before.TryGetValue($target.Name,[ref]$old)){
            $target.Name
            continue
        }
        $oldJson=[Text.Json.Nodes.JsonNode]::Parse((ConvertTo-Json -InputObject $old -Depth 20 -Compress -WarningAction Stop))
        $newJson=[Text.Json.Nodes.JsonNode]::Parse((ConvertTo-Json -InputObject $target -Depth 20 -Compress -WarningAction Stop))
        if(![Text.Json.Nodes.JsonNode]::DeepEquals($oldJson,$newJson)){$target.Name}
    })
    [pscustomobject]@{ChangedNames=[string[]]$changed}
}

function Get-QuietScriptsImpact {
    <#
    .SYNOPSIS
    Selects the script test files and mutation targets that changed scripts or script tests can affect.
    .DESCRIPTION
    A test file is selected when it changed, when the scripts closure of its references (Get-QuietScriptMutationSourceFiles
    from the file and the support modules) contains a changed script, or, for any script change, when it declares
    '#ScriptsImpact: AllScripts' on a line of its own because it reads every script (inventories, analyzers). A mutation
    target is selected when a changed path is its module closure, one of its unit test files or one of its Inputs.
    A comparable mutation catalogue change selects the added or edited targets and their unit tests.
    Every test and every target is selected, with the reason, when a changed path is deleted, is a script data file (not
    .ps1 or .psm1), is a test-root file other than a unit or integration *.Tests.ps1 (support, analyzer, settings,
    targets, inventories), or lies in the closure of Invoke-ScriptsTests.ps1; every target, when it lies in the closure of
    Invoke-ScriptsMutation.ps1. Markdown paths select nothing. Errors: ScriptsImpactPathInvalid for an unsafe path and
    ScriptsImpactPathOutsideScripts for a path outside scripts/ and test/scripts/.
    .PARAMETER WorkspaceRoot
    Checkout whose scripts/ and test/scripts/ are inspected.
    .PARAMETER ChangedPaths
    Repository-relative changed paths, '/'-separated, under scripts/ or test/scripts/.
    .PARAMETER PreviousMutationCatalogue
    Literal mutation catalogue from the baseline. A missing or uncomparable baseline keeps the shared-input fallback.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$WorkspaceRoot,[Parameter(Mandatory)][AllowEmptyCollection()][AllowEmptyString()][string[]]$ChangedPaths,[string]$PreviousMutationCatalogue)
    $ErrorActionPreference='Stop'
    foreach($path in $ChangedPaths){if(!$path -or $path.Contains([char]0) -or $path.Contains('\') -or $path.StartsWith('/') -or $path.Split('/') -contains '..'){throw 'ScriptsImpactPathInvalid'}}
    foreach($path in $ChangedPaths){if(!$path.StartsWith('scripts/',[StringComparison]::Ordinal) -and !$path.StartsWith('test/scripts/',[StringComparison]::Ordinal)){throw ('ScriptsImpactPathOutsideScripts: '+$path)}}
    $root=[IO.Path]::GetFullPath($WorkspaceRoot)
    $scriptsRoot=[IO.Path]::Combine($root,'scripts');$testsRoot=[IO.Path]::Combine($root,'test','scripts')
    $cataloguePath='test/scripts/mutation.targets.psd1'
    $catalogueFile=[IO.Path]::Combine($root,$cataloguePath)
    $targets=@(Read-QuietScriptMutationTargets -Path $catalogueFile -ScriptsRoot $scriptsRoot -TestsRoot $testsRoot)
    $testFiles=@(Get-QuietScriptsTestFiles $testsRoot)
    $reasons=[Collections.Generic.List[object]]::new()
    $changed=[Collections.Generic.Dictionary[string,string]]::new([StringComparer]::Ordinal)
    $allTests=$null;$allTargets=$null
    $catalogueTests=@()
    $catalogueTargets=@()
    foreach($path in $ChangedPaths){
        if($path.EndsWith('.md',[StringComparison]::Ordinal)){continue}
        if($path -ceq $cataloguePath){
            $comparison=Compare-QuietScriptMutationCatalogue -Previous $PreviousMutationCatalogue -CurrentPath $catalogueFile
            if($comparison){
                $catalogueTargets=$comparison.ChangedNames
                $catalogueTests=@($targets | Where-Object {$_.Name -cin $catalogueTargets} | ForEach-Object UnitTestFiles)
                continue
            }
        }
        $full=[IO.Path]::GetFullPath([IO.Path]::Combine($root,$path))
        $reason=if(![IO.File]::Exists($full)){'DeletedScriptInput'}
            elseif($path.StartsWith('test/',[StringComparison]::Ordinal)){if($path -cnotmatch '^test/scripts/(unit|integration)/.+\.Tests\.ps1$'){'SharedTestInput'}}
            elseif($path -cnotmatch '\.(ps1|psm1)$'){'ScriptData'}
        if($reason){
            if(!$allTests){$allTests=$path+': '+$reason}
            if(!$allTargets){$allTargets=$path+': '+$reason}
        }else{$changed[$full]=$path}
    }
    # A start reaches a changed script when the scripts closure of the start (Get-QuietScriptMutationSourceFiles) holds
    # it. That is computed backwards, once: from each changed file to every scanned file that names it, directly or
    # through other scripts, instead of one closure per test file and per target.
    $references=[Collections.Generic.Dictionary[string,string[]]]::new([StringComparer]::Ordinal)
    $support=[string[]]@(Get-QuietScriptMutationTreeFiles ([IO.Path]::Combine($testsRoot,'support')))
    $runnerPath=[IO.Path]::GetFullPath([IO.Path]::Combine($scriptsRoot,'Invoke-ScriptsTests.ps1'))
    $enginePath=[IO.Path]::GetFullPath([IO.Path]::Combine($scriptsRoot,'Invoke-ScriptsMutation.ps1'))
    $order=[string[]]@($changed.Keys);[Array]::Sort($order,[StringComparer]::Ordinal)
    $reachers=[Collections.Generic.Dictionary[string,Collections.Generic.HashSet[string]]]::new([StringComparer]::Ordinal)
    $everywhere=[Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
    if($changed.Count){
        foreach($path in $runnerPath,$enginePath){if(![IO.File]::Exists($path)){throw ('ScriptMutationCacheModuleMissing: '+[IO.Path]::GetFileName($path))}}
        # Every closure starts from a test, a support module, a target module, the runner or the engine: those files and
        # everything they reach are scanned once, and each reference is recorded backwards.
        $namedBy=[Collections.Generic.Dictionary[string,Collections.Generic.List[string]]]::new([StringComparer]::Ordinal)
        $seen=[Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
        $pending=[Collections.Generic.Queue[string]]::new()
        $starts=@($support)+@(foreach($file in $testFiles){[IO.Path]::GetFullPath([IO.Path]::Combine($testsRoot,$file))})+@(foreach($target in $targets){[IO.Path]::GetFullPath([IO.Path]::Combine($scriptsRoot,[string]$target.Module))})+@($runnerPath,$enginePath)
        foreach($start in $starts){if($seen.Add($start)){$pending.Enqueue($start)}}
        [string]$node=$null
        while($pending.TryDequeue([ref]$node)){
            foreach($reference in (Get-QuietScriptMutationReferences -ScriptsRoot $scriptsRoot -Path $node -ReferenceCache $references)){
                $list=$null
                if(!$namedBy.TryGetValue($reference,[ref]$list)){$list=[Collections.Generic.List[string]]::new();$namedBy[$reference]=$list}
                $list.Add($node)
                if($seen.Add($reference)){$pending.Enqueue($reference)}
            }
        }
        foreach($target in $order){
            $found=[Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
            $pending.Enqueue($target)
            while($pending.TryDequeue([ref]$node)){
                $list=$null
                if($namedBy.TryGetValue($node,[ref]$list)){foreach($name in $list){if($found.Add($name)){$pending.Enqueue($name)}}}
            }
            $reachers[$target]=$found
            # The support modules start every closure.
            if($found.Overlaps($support)){[void]$everywhere.Add($target)}
        }
    }
    # The changed path, in ordinal order of the full paths, that the closure of Starts and of ModulePath (itself
    # included) holds.
    $closureHit={param([string[]]$Starts,[string]$ModulePath)
        foreach($target in $order){
            $found=$reachers[$target]
            if($everywhere.Contains($target) -or $ModulePath -ceq $target -or $found.Contains($ModulePath)){return $changed[$target]}
            foreach($start in $Starts){if($found.Contains($start)){return $changed[$target]}}
        }
    }
    $hit={param([string[]]$Paths)foreach($candidate in $Paths){if($changed.ContainsKey($candidate)){return $changed[$candidate]}}}
    $runner=& $closureHit @() $runnerPath
    if($runner){
        if(!$allTests){$allTests=$runner+': TestRunnerChanged'}
        if(!$allTargets){$allTargets=$runner+': TestRunnerChanged'}
    }
    $engine=& $closureHit @() $enginePath
    if($engine -and !$allTargets){$allTargets=$engine+': MutationEngineChanged'}
    $selectedTests=[Collections.Generic.List[string]]::new()
    foreach($file in $testFiles){
        $full=[IO.Path]::GetFullPath([IO.Path]::Combine($testsRoot,$file))
        $why=if($allTests){$allTests}
            elseif($changed.ContainsKey($full)){$changed[$full]+': TestChanged'}
            elseif($file -cin $catalogueTests){$cataloguePath+': MutationTargetChanged'}
            elseif($changed.Count){
                $reached=& $closureHit @($full)
                if($reached){$reached+': ReachesScript'}
                elseif([IO.File]::ReadAllText($full) -cmatch '(?m)^#ScriptsImpact: AllScripts\s*$'){@($changed.Values)[0]+': ReadsEveryScript'}
            }
        if($why){$selectedTests.Add($file);$reasons.Add([pscustomobject]@{Selection='script-test';Name=$file;Reason=$why})}
    }
    $selectedTargets=[Collections.Generic.List[string]]::new()
    foreach($target in $targets){
        $why=if($allTargets){$allTargets}
            elseif($target.Name -cin $catalogueTargets){$cataloguePath+': MutationTargetChanged'}
            else{
                $unitTests=[string[]]@(foreach($file in @($target.UnitTestFiles)){[IO.Path]::GetFullPath([IO.Path]::Combine($testsRoot,$file))})
                $reached=& $closureHit $unitTests ([IO.Path]::GetFullPath([IO.Path]::Combine($scriptsRoot,[string]$target.Module)))
                if(!$reached){$reached=& $hit $unitTests}
                # The Inputs globs are matched against the changed paths themselves: walking their trees costs seconds.
                if(!$reached){$inputs=@($target.Inputs|Where-Object {$_});$reached=foreach($path in $changed.Values){if(Test-QuietScriptMutationInputMatch -Inputs $inputs -RelativePath $path){$path;break}}}
                if($reached){$reached+': ReachesTarget'}
            }
        if($why){$selectedTargets.Add([string]$target.Name);$reasons.Add([pscustomobject]@{Selection='script-mutation';Name=[string]$target.Name;Reason=$why})}
    }
    [pscustomobject]@{SchemaVersion=1;AllTests=[bool]$allTests;AllTargets=[bool]$allTargets;TestFiles=[string[]]$selectedTests.ToArray();MutationTargets=[string[]]$selectedTargets.ToArray();Reasons=$reasons.ToArray()}
}
function Get-QuietScriptMutationBatches {
    <#
    .SYNOPSIS
    Deals the mutation targets of the catalogue into a fixed number of batches and returns the selected targets of each.
    .DESCRIPTION
    One batch is one CI job with one incremental cache, so a target must keep its batch from one run to the next: the
    batch of a target depends on the catalogue alone, never on the selection. Each Alone target owns a batch, in
    catalogue order; the other targets are dealt in catalogue order over the remaining batches, one after the other,
    so appending a target to the catalogue moves no other target. Batches are named batch-01, batch-02 and so on; a
    batch without a selected target is left out. Errors: ScriptMutationBatchTargetDuplicate for a name given twice,
    ScriptMutationBatchTargetUnknown for an Alone or Selected name outside the catalogue and
    ScriptMutationBatchCountInvalid when Count leaves no batch for a target that is not alone.
    .PARAMETER Catalogue
    Every target name, in catalogue order.
    .PARAMETER Selected
    Target names to run.
    .PARAMETER Count
    Number of batches of the whole catalogue.
    .PARAMETER Alone
    Heavy targets that each own a batch.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][string[]]$Catalogue,[Parameter(Mandatory)][AllowEmptyCollection()][string[]]$Selected,[ValidateRange(1,99)][int]$Count=8,[AllowEmptyCollection()][string[]]$Alone=@())
    foreach($names in @(,$Catalogue)+@(,$Selected)+@(,$Alone)){
        if([Collections.Generic.HashSet[string]]::new([string[]]$names,[StringComparer]::Ordinal).Count -ne $names.Count){throw 'ScriptMutationBatchTargetDuplicate'}
    }
    foreach($name in @($Alone)+@($Selected)){if($name -cnotin $Catalogue){throw ('ScriptMutationBatchTargetUnknown: '+$name)}}
    $shared=$Count-$Alone.Count
    if($shared -lt 0 -or ($shared -eq 0 -and $Catalogue.Count -gt $Alone.Count)){throw 'ScriptMutationBatchCountInvalid'}
    $batchOf=[Collections.Generic.Dictionary[string,int]]::new([StringComparer]::Ordinal)
    $own=0;$dealt=0
    foreach($name in $Catalogue){
        if($name -cin $Alone){$batchOf[$name]=$own;$own++}
        else{$batchOf[$name]=$Alone.Count+($dealt % $shared);$dealt++}
    }
    foreach($number in 1..$Count){
        $targets=[string[]]@($Catalogue|Where-Object {$batchOf[$_] -eq $number-1 -and $_ -cin $Selected})
        if($targets.Count){[pscustomobject]@{Name='batch-{0:00}' -f $number;Targets=$targets}}
    }
}

function Test-QuietScriptsTestFileRequiresBuild {
    <#
    .SYNOPSIS
    Tells whether one test file declares '#ScriptsImpact: RequiresBuild' on a line of its own: it drives the built engine.
    .PARAMETER Path
    Test file.
    #>
    param([Parameter(Mandatory)][string]$Path)
    [IO.File]::ReadAllText($Path) -cmatch '(?m)^#ScriptsImpact: RequiresBuild\s*$'
}

function Test-QuietScriptsTestsRequireBuild {
    <#
    .SYNOPSIS
    Tells whether a scripts test selection holds a test file that declares '#ScriptsImpact: RequiresBuild'.
    .DESCRIPTION
    The selection is every test file of the kind (unit/, integration/ or both), narrowed to Path when it is given: a
    test file, or a directory and the files below it. A Path entry that names no test file selects nothing.
    .PARAMETER TestsRoot
    Tests root.
    .PARAMETER Kind
    Unit, Integration or All.
    .PARAMETER Path
    Test files or directories relative to TestsRoot, with '/' or '\'.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$TestsRoot,[ValidateSet('Unit','Integration','All')][string]$Kind='All',[AllowEmptyCollection()][string[]]$Path=@())
    $TestsRoot=[IO.Path]::GetFullPath($TestsRoot)
    $selected=[string[]]@($Path|ForEach-Object {$_.Replace('\','/').Trim('/')})
    foreach($file in @(Get-QuietScriptsTestFiles $TestsRoot)){
        # The first segment of a listed file is its kind: unit or integration.
        if($Kind -ine 'All' -and $file.Split('/')[0] -ine $Kind){continue}
        if($selected.Count -and !@($selected|Where-Object {$file -ceq $_ -or $file.StartsWith($_+'/',[StringComparison]::Ordinal)}).Count){continue}
        if(Test-QuietScriptsTestFileRequiresBuild ([IO.Path]::Combine($TestsRoot,$file))){return $true}
    }
    $false
}

function Resolve-QuietScriptsCiSelection {
    <#
    .SYNOPSIS
    Expands and validates the script-test and mutation selections a caller hands to the tooling workflow.
    .DESCRIPTION
    Scope full runs every campaign and accepts only 'all' selections; scope scripts runs only the selected ones. Each
    selection is 'all' or a JSON array of names. Tests stay 'all' (one qualifying run with coverage) or become the
    validated test files; targets always become the validated target names, 'all' expanding to the whole catalogue in
    its order. MutationBatches deals the selected targets into the CI jobs of Get-QuietScriptMutationBatches, whose
    errors pass through. RequiresBuild is true when the tests include one declaring '#ScriptsImpact: RequiresBuild' on a line of
    its own (an entry point that drives the built quiet engine). TestWorkers lists the worker counts the tests run with,
    one CI run each; 0 alone, the default of the test runner, unless requested otherwise. Errors: ToolingScopeInvalid, ToolingFullScopeSelectsAll,
    ScriptsCiSelectionInvalid for a value that is neither, ScriptsCiTestUnknown and ScriptsCiTargetUnknown for a name
    outside the catalogue, ScriptsCiWorkersInvalid for anything but distinct counts from 1 to 64.
    .PARAMETER WorkspaceRoot
    Checkout whose test/scripts/ supplies the test files and the targets file.
    .PARAMETER Scope
    full or scripts.
    .PARAMETER Tests
    'all' or a JSON array of test files relative to test/scripts.
    .PARAMETER Targets
    'all' or a JSON array of mutation target names.
    .PARAMETER MutationBatchCount
    Number of mutation batches of the whole catalogue.
    .PARAMETER MutationAlone
    Heavy mutation targets that each own a batch.
    .PARAMETER Workers
    JSON array of worker counts; an empty one leaves the count to the test runner.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$WorkspaceRoot,[Parameter(Mandatory)][string]$Scope,[Parameter(Mandatory)][string]$Tests,[Parameter(Mandatory)][string]$Targets,[ValidateRange(1,99)][int]$MutationBatchCount=8,[AllowEmptyCollection()][string[]]$MutationAlone=@(),[string]$Workers='[]')
    $ErrorActionPreference='Stop'
    if($Scope -cnotin @('full','scripts')){throw 'ToolingScopeInvalid'}
    if($Scope -ceq 'full' -and ($Tests -cne 'all' -or $Targets -cne 'all')){throw 'ToolingFullScopeSelectsAll'}
    $root=[IO.Path]::GetFullPath($WorkspaceRoot)
    $testsRoot=[IO.Path]::Combine($root,'test','scripts')
    $read={param([string]$Value)
        if($Value -ceq 'all'){return}
        if(!(Test-Json -Json $Value -ErrorAction Ignore)){throw 'ScriptsCiSelectionInvalid'}
        $items=ConvertFrom-Json -InputObject $Value -NoEnumerate
        if($items -isnot [array] -or @($items|Where-Object {$_ -isnot [string] -or !$_}).Count){throw 'ScriptsCiSelectionInvalid'}
        ,[string[]]@($items)
    }
    if(!(Test-Json -Json $Workers -ErrorAction Ignore)){throw 'ScriptsCiWorkersInvalid'}
    $counts=ConvertFrom-Json -InputObject $Workers -NoEnumerate
    if($counts -isnot [array] -or @($counts|Where-Object {$_ -isnot [long] -or $_ -lt 1 -or $_ -gt 64}).Count -or @($counts|Select-Object -Unique).Count -ne $counts.Count){throw 'ScriptsCiWorkersInvalid'}
    $testNames=& $read $Tests
    $targetNames=& $read $Targets
    $knownTests=@(Get-QuietScriptsTestFiles $testsRoot)
    foreach($name in $testNames){if($name -cnotin $knownTests){throw ('ScriptsCiTestUnknown: '+$name)}}
    $catalogue=@((Read-QuietScriptMutationTargets -Path ([IO.Path]::Combine($testsRoot,'mutation.targets.psd1')) -ScriptsRoot ([IO.Path]::Combine($root,'scripts')) -TestsRoot $testsRoot).Name)
    foreach($name in $targetNames){if($name -cnotin $catalogue){throw ('ScriptsCiTargetUnknown: '+$name)}}
    $selectedTests=if($null -eq $testNames){$knownTests}else{@($knownTests|Where-Object {$_ -cin $testNames})}
    $selectedTargets=if($null -eq $targetNames){$catalogue}else{@($catalogue|Where-Object {$_ -cin $targetNames})}
    $build=@($selectedTests|Where-Object {Test-QuietScriptsTestFileRequiresBuild ([IO.Path]::Combine($testsRoot,$_))}).Count -gt 0
    [pscustomobject]@{
        AllTests=$null -eq $testNames
        TestFiles=[string[]]@($selectedTests)
        MutationTargets=[string[]]@($selectedTargets)
        MutationBatches=@(Get-QuietScriptMutationBatches -Catalogue $catalogue -Selected @($selectedTargets) -Count $MutationBatchCount -Alone $MutationAlone)
        RequiresBuild=$build
        TestWorkers=[int[]]$(if($counts.Count){$counts}else{0})
    }
}
Export-ModuleMember -Function Get-QuietScriptsTestFiles,Get-QuietScriptsImpact,Get-QuietScriptMutationBatches,Test-QuietScriptsTestsRequireBuild,Resolve-QuietScriptsCiSelection
