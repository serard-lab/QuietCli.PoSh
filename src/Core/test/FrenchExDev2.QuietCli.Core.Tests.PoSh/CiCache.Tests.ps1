function Assert-QuietNuGetCacheLifecycle {
    <#
    .SYNOPSIS
    Requires a dependency cache to save its resolved restore key without a late workspace hash.
    .PARAMETER Workflow
    Parsed product workflow; only restricted boolean expressions are evaluated.
    #>
    param($Workflow)
    $steps=@($Workflow['jobs']['linux-result']['steps'])
    $restore=@(0..($steps.Count-1)|Where-Object {$steps[$_]['uses'] -clike 'actions/cache/restore@*' -and $steps[$_]['with']['path'] -ceq '~/.nuget/packages'})
    $save=@(0..($steps.Count-1)|Where-Object {$steps[$_]['uses'] -clike 'actions/cache/save@*' -and $steps[$_]['with']['path'] -ceq '~/.nuget/packages'})
    if($restore.Count -ne 1 -or $save.Count -ne 1){throw 'NuGetCacheRestoreSaveRequired'}
    $restoreIndex=$restore[0];$saveIndex=$save[0]
    $restoreStep=$steps[$restoreIndex];$saveStep=$steps[$saveIndex];$id=[string]$restoreStep['id']
    if($id -cnotmatch '\A[A-Za-z_][A-Za-z0-9_-]*\z' -or $restoreStep['uses'] -cnotmatch '\Aactions/cache/restore@[a-f0-9]{40}\z' -or $saveStep['uses'] -cne ([string]$restoreStep['uses']).Replace('/restore@','/save@')){throw 'NuGetCacheIdentityChanged'}
    $build=@(0..($steps.Count-1)|Where-Object {[string]$steps[$_]['run'] -match 'Build-Workspace\.ps1'})
    $tests=@(0..($steps.Count-1)|Where-Object {[string]$steps[$_]['run'] -match 'Invoke-GitHubCi\.ps1'})
    if($build.Count -ne 2 -or $tests.Count -ne 1 -or $restoreIndex -ge $build[0] -or $build[-1] -ge $tests[0] -or $tests[0] -ge $saveIndex -or $saveIndex -ne $steps.Count-1){throw 'NuGetCacheLifecycleOrderChanged'}
    $standalone=@($build | Where-Object {[string]$steps[$_]['run'] -match '(?:^|\s)-ReuseVerifiedBuild(?:\s|$)'})
    $shared=@($build | Where-Object {[string]$steps[$_]['run'] -match '(?:^|\s)-RequireVerifiedBuild(?:\s|$)'})
    if($standalone.Count -ne 1 -or $shared.Count -ne 1 -or $standalone[0] -eq $shared[0] -or
        $steps[$standalone[0]]['if'] -cne "inputs.build_artifact == ''" -or $steps[$shared[0]]['if'] -cne "inputs.build_artifact != ''"){throw 'NuGetCachePreparationPathsChanged'}
    $key=[string]$restoreStep['with']['key']
    foreach($input in @('runner.os','runner.arch','**/*.csproj','Directory.Packages.props','Directory.Build.props','global.json')){
        if(!$key.Contains($input)){throw 'NuGetCacheDependencyScopeChanged'}
    }
    if(!$key.Contains('hashFiles(')){throw 'NuGetCacheDependencyHashRequired'}
    $expected='${{ steps.'+$id+'.outputs.cache-primary-key }}'
    if([string]$saveStep['with']['key'] -cne $expected){throw 'NuGetCacheSaveMustReuseResolvedKey'}
    $condition=([string]$saveStep['if']).Trim()
    if($condition.StartsWith('${{') -and $condition.EndsWith('}}')){$condition=$condition.Substring(3,$condition.Length-5).Trim()}
    $hitExpression='steps.'+$id+'.outputs.cache-hit'
    $allowed='\A(?:(?:success\(\)|'+[regex]::Escape($hitExpression)+"|'true'|'false')|&&|\|\||==|!=|[!()]|\s)+\z"
    if($condition -cnotmatch $allowed){throw 'NuGetCacheSaveConditionInvalid'}
    $expression=$condition.Replace('success()','$successful').Replace($hitExpression,'$hit').Replace('&&',' -and ').Replace('||',' -or ').Replace('==',' -ceq ').Replace('!=',' -cne ').Replace('!',' -not ')
    try{$evaluate=[scriptblock]::Create($expression)}catch{throw 'NuGetCacheSaveConditionInvalid'}
    $properties=0
    foreach($successful in @($false,$true)){foreach($hit in @('true','false','','unknown')){
        if([bool](& $evaluate) -ne ($successful -and $hit -cne 'true')){throw 'NuGetCacheSaveDecisionChanged'}
        $properties++
    }}
    [pscustomobject]@{Properties=$properties;RestoreIndex=$restoreIndex;SaveIndex=$saveIndex;SharedIndex=$shared[0]}
}

function Test-QuietNuGetCacheLifecycle {
    <#
    .SYNOPSIS
    Checks immutable dependency-cache handoff, malformed policies and historical post-job regressions.
    .PARAMETER WorkspaceRoot
    Checkout providing the actual product workflow.
    .PARAMETER RunDirectory
    Owned contract evidence directory.
    #>
    param([string]$WorkspaceRoot,[string]$RunDirectory)
    $null=[Reflection.Assembly]::LoadFrom([IO.Path]::Combine($WorkspaceRoot,'src/Core/src/FrenchExDev2.QuietCli.Core.PoSh/resources/yaml/YamlDotNet.dll'))
    $yaml=[YamlDotNet.Serialization.DeserializerBuilder]::new().Build()
    $workflow=$yaml.Deserialize([IO.File]::ReadAllText([IO.Path]::Combine($WorkspaceRoot,'.github/workflows/ci.yml'),[Text.Encoding]::UTF8))
    $baseline=Assert-QuietNuGetCacheLifecycle $workflow
    $serialized=$workflow|ConvertTo-Json -Depth 60 -Compress
    $restoreIndex=$baseline.RestoreIndex;$saveIndex=$baseline.SaveIndex
    $id=[string]$workflow['jobs']['linux-result']['steps'][$restoreIndex]['id']
    $conditions=@(
        "success() && steps.$id.outputs.cache-hit != 'true'",
        "steps.$id.outputs.cache-hit != 'true' && success()",
        "!(!success() || steps.$id.outputs.cache-hit == 'true')"
    )
    $properties=$baseline.Properties
    foreach($condition in $conditions){
        $candidate=$serialized|ConvertFrom-Json -AsHashtable
        $candidate.jobs['linux-result'].steps[$saveIndex]['if']=$condition
        $properties+=(Assert-QuietNuGetCacheLifecycle $candidate).Properties
    }
    $damages=@('combined cache','late hash','matched key','wrong path','save before tests','save after failure','save exact hits','missing project input','floating action','unsafe condition','empty condition','missing shared restore','shared restore on standalone path','shared restore before cache')
    foreach($damage in $damages){
        $candidate=$serialized|ConvertFrom-Json -AsHashtable
        $steps=$candidate.jobs['linux-result'].steps
        switch($damage){
            'combined cache' {$steps[$restoreIndex].uses=([string]$steps[$restoreIndex].uses).Replace('/restore@','@');$candidate.jobs['linux-result'].steps=@($steps[0..($saveIndex-1)])}
            'late hash' {$steps[$saveIndex]['with']['key']=$steps[$restoreIndex]['with']['key']}
            'matched key' {$steps[$saveIndex]['with']['key']='${{ steps.'+$id+'.outputs.cache-matched-key }}'}
            'wrong path' {$steps[$saveIndex]['with']['path']='~/.nuget/unrelated'}
            'save before tests' {$swap=$steps[$restoreIndex+1];$steps[$restoreIndex+1]=$steps[$saveIndex];$steps[$saveIndex]=$swap}
            'save after failure' {$steps[$saveIndex]['if']="steps.$id.outputs.cache-hit != 'true'"}
            'save exact hits' {$steps[$saveIndex]['if']='success()'}
            'missing project input' {$steps[$restoreIndex]['with']['key']=([string]$steps[$restoreIndex]['with']['key']).Replace('**/*.csproj','**/*.missing')}
            'floating action' {$steps[$restoreIndex].uses='actions/cache/restore@v4';$steps[$saveIndex].uses='actions/cache/save@v4'}
            'unsafe condition' {$steps[$saveIndex]['if']="success() && hashFiles('**/*') != ''"}
            'empty condition' {$steps[$saveIndex]['if']=''}
            'missing shared restore' {$steps[$baseline.SharedIndex]['run']='Write-Host skipped'}
            'shared restore on standalone path' {$steps[$baseline.SharedIndex]['if']="inputs.build_artifact == ''"}
            'shared restore before cache' {$steps[$restoreIndex],$steps[$baseline.SharedIndex]=$steps[$baseline.SharedIndex],$steps[$restoreIndex]}
        }
        $rejected=$false;try{$null=Assert-QuietNuGetCacheLifecycle $candidate}catch{$rejected=$true}
        if(!$rejected){throw ('NuGetCacheWorkflowMutantSurvived: '+$damage)}
    }
    Write-WorkspaceJson ([IO.Path]::Combine($RunDirectory,'nuget-cache-lifecycle.json')) @{DecisionProperties=$properties;WorkflowMutantsRejected=$damages.Count;LateHashEvaluationRequired=$false;HostedContainerPostJobExecuted=$false}
}
