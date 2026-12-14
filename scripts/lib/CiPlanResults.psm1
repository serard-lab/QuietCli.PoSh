#requires -Version 7.6
function Assert-QuietCiPlanResults {
    <#
    .SYNOPSIS
    Rejects failed, cancelled, missing or wrongly skipped jobs required by the selective plan.
    .DESCRIPTION
    The plan of a draft pull request starts no campaign (CiPlanDraftStartsCampaign otherwise). Its receipt records
    QualificationMode 'draft' and Ready false: it proves that the run happened, never that the revision is qualified.
    .PARAMETER Needs
    GitHub needs object with planning outputs and actual results.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][Collections.IDictionary]$Needs)
    $issues=[Collections.Generic.List[string]]::new()
    foreach($name in @('plan','source-checks')){
        if(!$Needs.Contains($name) -or $Needs[$name].result -cne 'success'){$issues.Add('CiPlanPrerequisiteRequired: '+$name)}
    }
    $draft=if($Needs.Contains('plan') -and $Needs.plan.outputs){$Needs.plan.outputs['draft']}
    if($draft -cnotin @('true','false')){$issues.Add('CiPlanOutputMissing: draft')}
    # The generated-layout campaign follows run_layout: a scripts-only change skips it, every other plan requires it.
    $requirements=[ordered]@{'layout-tests'='run_layout';products='run_products';smokes='run_smokes';'tooling-only'='run_tooling';'companion-checks'='run_companion_checks';distribution='run_distribution';readytorun='run_readytorun'}
    foreach($name in $requirements.Keys){
        $flag=if($Needs.Contains('plan') -and $Needs.plan.outputs){$Needs.plan.outputs[$requirements[$name]]}
        if($flag -cnotin @('true','false')){$issues.Add('CiPlanOutputMissing: '+$requirements[$name])}
        if(!$Needs.Contains($name)){$issues.Add('CiPlanJobMissing: '+$name);continue}
        if($flag -cnotin @('true','false')){continue}
        if($draft -ceq 'true' -and $flag -ceq 'true' -and $name -cne 'layout-tests'){$issues.Add('CiPlanDraftStartsCampaign: '+$name)}
        $expected=if($flag -ceq 'true'){'success'}else{'skipped'}
        if($Needs[$name].result -cne $expected){$issues.Add('CiPlanScopeResultMismatch: '+$name+' expected '+$expected+'; observed '+$Needs[$name].result)}
    }
    if($Needs.plan.outputs.renew_image_caches -ceq 'true' -and (!$Needs.Contains('images') -or $Needs.images.result -cne 'success')){
        $issues.Add('CiPlanImageCacheRenewalRequired')
    }
    if($draft -ceq 'true' -and $Needs.plan.outputs.renew_image_caches -ceq 'true'){$issues.Add('CiPlanDraftStartsCampaign: images')}
    foreach($name in @($Needs.Keys|Sort-Object)){
        if($name -cnotin @('plan','source-checks') -and !$requirements.Contains($name) -and $Needs[$name].result -cnotin @('success','skipped')){$issues.Add('CiPlanJobFailed: '+$name)}
    }
    if($issues.Count){throw ($issues -join "`n")}
    $mode=if($draft -ceq 'true'){'draft'}else{'selected'}
    [pscustomobject]@{SchemaVersion=2;Ready=($mode -ceq 'selected');QualificationMode=$mode;Jobs=$Needs}
}
Export-ModuleMember -Function Assert-QuietCiPlanResults
