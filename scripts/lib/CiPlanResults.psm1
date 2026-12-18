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
    $isDraft=$draft -ceq 'true'
    $renew=$Needs.plan.outputs.renew_image_caches -ceq 'true'
    $requirements=[ordered]@{products='run_products';smokes='run_smokes';'tooling-only'='run_tooling';'companion-checks'='run_companion_checks';readytorun='run_readytorun'}
    foreach($name in $requirements.Keys){
        $flag=if($Needs.Contains('plan') -and $Needs.plan.outputs){$Needs.plan.outputs[$requirements[$name]]}
        if($flag -cnotin @('true','false')){$issues.Add('CiPlanOutputMissing: '+$requirements[$name])}
        if(!$Needs.Contains($name)){$issues.Add('CiPlanJobMissing: '+$name);continue}
        if($flag -cnotin @('true','false')){continue}
        # The flag is exactly true or false here.
        $on=[bool]::Parse($flag)
        if($isDraft -and $on){$issues.Add('CiPlanDraftStartsCampaign: '+$name)}
        $expected=if($on){'success'}else{'skipped'}
        if($Needs[$name].result -cne $expected){$issues.Add('CiPlanScopeResultMismatch: '+$name+' expected '+$expected+'; observed '+$Needs[$name].result)}
    }
    if($renew -and (!$Needs.Contains('images') -or $Needs.images.result -cne 'success')){
        $issues.Add('CiPlanImageCacheRenewalRequired')
    }
    if($isDraft -and $renew){$issues.Add('CiPlanDraftStartsCampaign: images')}
    foreach($name in @($Needs.Keys|Sort-Object)){
        if($name -cnotin @('plan','source-checks') -and !$requirements.Contains($name) -and $Needs[$name].result -cnotin @('success','skipped')){$issues.Add('CiPlanJobFailed: '+$name)}
    }
    if($issues.Count){throw ($issues -join "`n")}
    [pscustomobject]@{SchemaVersion=2;Ready=!$isDraft;QualificationMode=$(if($isDraft){'draft'}else{'selected'});Jobs=$Needs}
}
Export-ModuleMember -Function Assert-QuietCiPlanResults
