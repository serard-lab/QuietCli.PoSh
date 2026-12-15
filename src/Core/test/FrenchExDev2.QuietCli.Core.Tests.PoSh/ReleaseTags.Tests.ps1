function Test-QuietReleaseTags {
    <#
    .SYNOPSIS
    Checks numeric preview selection, real owned Git tag/commit/push lifecycles and no-write previews.
    .PARAMETER WorkspaceRoot
    Source checkout providing the operator and pure release helpers.
    .PARAMETER RunDirectory
    Owned test directory outside the checkout.
    #>
    param([string]$WorkspaceRoot,[string]$RunDirectory)
    Import-Module ([IO.Path]::Combine($WorkspaceRoot,'scripts/lib/ReleaseTags.psm1')) -Force
    Import-Module ([IO.Path]::Combine($WorkspaceRoot,'scripts/lib/GalleryRelease.psm1')) -Force
    $random=[Random]::new(611111)
    foreach($index in 1..128){
        $maximum=$random.Next(10,100000)
        $tags=@("FrenchExDev2.QuietCli.Git.PoSh/v2.3.4-preview$maximum",'FrenchExDev2.QuietCli.Git.PoSh/v2.3.4-preview9',"abc`trefs/tags/FrenchExDev2.QuietCli.Git.PoSh/v2.3.4-preview$($maximum-1)",'FrenchExDev2.QuietCli.Core.PoSh/v2.3.4-preview999999','FrenchExDev2.QuietCli.Git.PoSh/v2.3.5-preview999999','FrenchExDev2.QuietCli.Git.PoSh/v2.3.4-preview20261111T010000Z')
        if((Get-QuietNextPreviewNumber -Module FrenchExDev2.QuietCli.Git.PoSh -Version 2.3.4 -Tags $tags) -ne ($maximum+1)){throw 'NextPreviewNotNumericOrPackageScoped'}
    }
    $rejected=$false;try{$null=Get-QuietNextPreviewNumber -Module Pkg -Version 1.2.3 -Tags 'Pkg/v1.2.3-preview2147483647'}catch{$rejected=$true}
    if(!$rejected){throw 'PreviewCounterOverflowAccepted'}
    $fixture=[IO.Path]::Combine($RunDirectory,'release-tags')
    $remote=[IO.Path]::Combine($RunDirectory,'release-tags-remote.git')
    [void][IO.Directory]::CreateDirectory($fixture)
    [void][IO.Directory]::CreateDirectory($remote)
    $emptyTemplate=[IO.Path]::Combine($RunDirectory,'release-empty-template')
    [void][IO.Directory]::CreateDirectory($emptyTemplate)
    $observed=@{Commits=0}
    function Invoke-ReleaseFixtureGit {
        <# .SYNOPSIS
        Executes exact Git arguments against an owned repository with bounded metadata.
        .PARAMETER Arguments
        Native arguments.
        .PARAMETER Directory
        Owned repository.
        #>
        param([string[]]$Arguments,[string]$Directory=$fixture)
        $r=quiet -AsObject -C release-fixture -WorkingDirectory $Directory -RecordDelimiter "`n" -Data @{Value='';HasOutput=$false;Lines=[Collections.Generic.List[string]]::new()} -Output {
            param($e,$n)
            if($e.Stream -ne 'stdout' -or !$e.Text.Trim()){return}
            $line=$e.Text.TrimEnd([char[]]"`r`n")
            if($n.Data.Lines.Count -ge 200 -or $line.Length -gt 4096){throw 'ReleaseFixtureMetadataOverflow'}
            if(!$n.Data.HasOutput){$n.Data.Value=$line}
            $n.Data.HasOutput=$true;$n.Data.Lines.Add($line)
        } -Complete {param($n)$n.Data} -FilePath git -ArgumentList $Arguments
        if($r.Outcome -ne 'Success' -or !$r.Completeness.Source -or !$r.Completeness.Analysis -or $r.Error.Count){throw ('ReleaseFixtureGitFailed: '+$Arguments[0])}
        $r.Data
    }
    $null=Invoke-ReleaseFixtureGit @('init','--bare','--quiet',("--template="+$emptyTemplate)) -Directory $remote
    $null=Invoke-ReleaseFixtureGit @('init','--quiet','--initial-branch=fixture-release',("--template="+$emptyTemplate))
    $null=Invoke-ReleaseFixtureGit @('config','core.hooksPath',$emptyTemplate)
    $null=Invoke-ReleaseFixtureGit @('config','core.hooksPath',$emptyTemplate) -Directory $remote
    $null=Invoke-ReleaseFixtureGit @('config','user.name','Release fixture')
    $null=Invoke-ReleaseFixtureGit @('config','user.email','release@example.invalid')
    $null=Invoke-ReleaseFixtureGit @('config','commit.gpgSign','false')
    $null=Invoke-ReleaseFixtureGit @('remote','add','origin',$remote)
    [IO.File]::WriteAllText([IO.Path]::Combine($fixture,'.gitignore'),"artifacts/`n",[Text.UTF8Encoding]::new($false))
    foreach($component in @('Core','Git','Vagrant','DataOnly')){
        $name="FrenchExDev2.QuietCli.$component.PoSh";$directory=[IO.Path]::Combine($fixture,$name)
        [void][IO.Directory]::CreateDirectory($directory)
        [IO.File]::WriteAllText([IO.Path]::Combine($directory,"$name.psm1"),"throw 'ReleaseExecutedBusinessModule'`n",[Text.UTF8Encoding]::new($false))
        $flag=if($component -ceq 'Vagrant'){'false'}else{'true'}
        $text="@{RootModule='$name.psm1';ModuleVersion='2.3.4';GUID='fb86bdbe-f964-461c-b144-a655e42df279';PrivateData=@{PSData=@{Prerelease='preview1'};QuietCli=@{Publishable=`$$flag}}}`n"
        [IO.File]::WriteAllText([IO.Path]::Combine($directory,"$name.psd1"),$text,[Text.UTF8Encoding]::new($false))
    }
    $null=Invoke-ReleaseFixtureGit @('add','--','.')
    $null=Invoke-ReleaseFixtureGit @('commit','--quiet','--no-verify','-m','Owned release fixture')
    if(@(Select-QuietGalleryReleaseTargets $fixture -Module All).Count -ne 3){throw 'ReleaseSelectionNotDataDriven'}
    $operator=[IO.Path]::Combine($WorkspaceRoot,'scripts/New-QuietPreviewTag.ps1')
    $before=(Invoke-ReleaseFixtureGit @('rev-parse','HEAD')).Value
    # The operator releases exactly one module; several modules go through the facade (one PR, one batch).
    foreach($selection in @(@('Core','Git'),@('All'),@('all'))){
        foreach($noCommit in @($false,$true)){
            $rejected=$false;try{$null=& $operator -WorkspaceRoot $fixture -Module $selection -Version 2.3.4 -NextPreview -NoCommit:$noCommit -NoPush -Confirm:$false}catch{$rejected=$_.Exception.Message -like 'PreviewTagRequiresOneModule:*'}
            if(!$rejected -or (Invoke-ReleaseFixtureGit @('rev-parse','HEAD')).Value -cne $before -or (Invoke-ReleaseFixtureGit @('tag','--list')).HasOutput -or (Invoke-ReleaseFixtureGit @('status','--porcelain')).HasOutput){throw ('MultipleModuleOperatorReleaseAccepted: '+($selection -join ','))}
        }
    }
    $preview=& $operator -WorkspaceRoot $fixture -Module Git -Version 2.3.4 -NextPreview -WhatIf
    if($preview.Created.Count -or $preview.Pushed -or $preview.RemoteChecked -or $preview.Receipt -or @($preview.Releases).Count -ne 1 -or (Invoke-ReleaseFixtureGit @('rev-parse','HEAD')).Value -cne $before -or (Invoke-ReleaseFixtureGit @('status','--porcelain')).HasOutput){throw 'ReleaseWhatIfProducedEffects'}
    $nullable=& $operator -WorkspaceRoot $fixture -Module Git -Version 2.3.4 -Preview $null -WhatIf
    if(($nullable.Releases.Version -join ',') -cne ($preview.Releases.Version -join ',') -or $nullable.Created.Count){throw 'NullablePreviewDiffersFromNextPreview'}
    $local=& $operator -WorkspaceRoot $fixture -Module Core -Version 2.3.4 -Preview 1 -NoCommit -NoPush -Confirm:$false
    if($local.Created.Count -ne 1 -or $local.Committed -or $local.Pushed -or !$local.RemoteChecked){throw 'ReleaseNoCommitNoPushContractChanged'}
    $rejected=$false;try{$null=& $operator -WorkspaceRoot $fixture -Module Core -Version 2.3.4-preview1 -NoCommit -NoPush -Confirm:$false}catch{$rejected=$_.Exception.Message -like 'ReleaseTagAlreadyExists:*'}
    if(!$rejected){throw 'ExistingLocalReleaseTagAccepted'}
    foreach($tag in @('FrenchExDev2.QuietCli.Core.PoSh/v2.3.4-preview2','FrenchExDev2.QuietCli.Git.PoSh/v2.3.4-preview5')){
        $null=Invoke-ReleaseFixtureGit @('tag',$tag)
        $null=Invoke-ReleaseFixtureGit @('push','origin',('refs/tags/'+$tag))
        $null=Invoke-ReleaseFixtureGit @('tag','--delete',$tag)
    }
    $rejected=$false;try{$null=& $operator -WorkspaceRoot $fixture -Module Core -Version 2.3.4-preview2 -NoPush -Confirm:$false}catch{$rejected=$_.Exception.Message -like 'ReleaseTagAlreadyExists:*'}
    if(!$rejected -or (Invoke-ReleaseFixtureGit @('rev-parse','HEAD')).Value -cne $before){throw 'ExistingRemoteReleaseTagAccepted'}
    $git={param($arguments) Invoke-ReleaseFixtureGit -Arguments $arguments}
    $commit={
        param($root,$message,$paths)
        $observed.Commits++
        $null=Invoke-ReleaseFixtureGit (@('add','--')+$paths)
        $null=Invoke-ReleaseFixtureGit @('commit','--quiet','--no-verify','-m',$message)
    }
    # The protected delivery branch only advances through simulated merges; the release never pushes a branch.
    $null=Invoke-ReleaseFixtureGit @('push','--quiet','origin',($before+':refs/heads/develop'))
    $rejected=$false;try{$null=Invoke-QuietModuleRelease -WorkspaceRoot $fixture -Module Core -Version 2.3.4 -Preview 7 -PreviewSpecified -DeliveryBranch fixture-release -GitCommand $git -CommitCommand $commit -Confirm:$false}catch{$rejected=$_.Exception.Message -like 'ReleaseCommitRequiresWorkBranch:*'}
    if(!$rejected -or $observed.Commits -or (Invoke-ReleaseFixtureGit @('rev-parse','HEAD')).Value -cne $before -or (Invoke-ReleaseFixtureGit @('status','--porcelain')).HasOutput){throw 'ReleaseCommittedOnDeliveryBranch'}
    $bump=Invoke-QuietModuleRelease -WorkspaceRoot $fixture -Module Core,Git -Version 2.3.4 -NextPreview -GitCommand $git -CommitCommand $commit -Confirm:$false
    if($bump.Mode -cne 'Commit' -or !$bump.Committed -or $bump.Created.Count -or $bump.Pushed -or $bump.DeliveryChecked -or $observed.Commits -ne 1 -or $bump.Releases[0].Version -cne '2.3.4-preview3' -or $bump.Releases[1].Version -cne '2.3.4-preview6'){throw 'IndependentNextPreviewCommitFailed'}
    if((Invoke-ReleaseFixtureGit @('tag','--list','*-preview3')).HasOutput -or (Invoke-ReleaseFixtureGit @('ls-remote','--heads','origin','refs/heads/fixture-release')).HasOutput){throw 'ReleaseCommitModeTaggedOrPushedBranch'}
    $rejected=$false;try{$null=Invoke-QuietModuleRelease -WorkspaceRoot $fixture -Module Core,Git -Version 2.3.4 -NextPreview -NoCommit -GitCommand $git -CommitCommand $commit -Confirm:$false}catch{$rejected=$_.Exception.Message -like 'ReleaseRevisionNotOnDeliveryBranch:*'}
    if(!$rejected -or (Invoke-ReleaseFixtureGit @('tag','--list','*-preview3')).HasOutput -or (Invoke-ReleaseFixtureGit @('ls-remote','--tags','origin','*-preview3')).HasOutput){throw 'UnmergedReleaseRevisionTagged'}
    $next=Invoke-QuietModuleRelease -WorkspaceRoot $fixture -Module Core,Git -Version 2.3.4 -NextPreview -NoCommit -NoPush -GitCommand $git -CommitCommand $commit -Confirm:$false
    if($next.Mode -cne 'Tag' -or $next.Committed -or $next.Created.Count -ne 2 -or $next.Pushed -or $next.Revision -cne $bump.Revision -or $observed.Commits -ne 1){throw 'DeferredReleaseTagsNotCreated'}
    foreach($tag in $next.Created){if((Invoke-ReleaseFixtureGit @('cat-file','-t',('refs/tags/'+$tag))).Value -cne 'tag'){throw 'ReleaseTagNotAnnotated'}}
    $annotation=(Invoke-ReleaseFixtureGit @('for-each-ref','--format=%(contents)',('refs/tags/'+$next.Created[0]))).Lines -join "`n"
    $batch=Resolve-QuietGalleryReleaseBatch -WorkspaceRoot $fixture -Tag $next.Created[0] -Revision $next.Revision -Annotation $annotation
    $follower=Resolve-QuietGalleryReleaseBatch -WorkspaceRoot $fixture -Tag $next.Created[1] -Revision $next.Revision -Annotation $annotation
    if(!$batch.IsLeader -or $follower.IsLeader -or $batch.Releases.Count -ne 2){throw 'ReleaseBatchLeaderNotUnique'}
    $rejected=$false;try{$null=& $operator -WorkspaceRoot $fixture -PushTag $next.Created[0] -WhatIf}catch{$rejected=$_.Exception.Message -like 'ReleaseTagBatchMismatch:*'}
    if(!$rejected){throw 'PartialReleaseBatchPushAccepted'}
    $rejected=$false;try{$null=& $operator -WorkspaceRoot $fixture -PushTag 'FrenchExDev2.QuietCli.Vagrant.PoSh/v9.9.9' -WhatIf}catch{$rejected=$_.Exception.Message -like 'ReleaseTagMissingLocally:*'}
    if(!$rejected){throw 'MissingReleaseTagPushAccepted'}
    $pushPreview=& $operator -WorkspaceRoot $fixture -PushTag $next.Created -WhatIf
    if($pushPreview.Pushed -or $pushPreview.DeliveryChecked -or $pushPreview.Revision -cne $next.Revision -or (Invoke-ReleaseFixtureGit @('ls-remote','--tags','origin','*-preview3')).HasOutput){throw 'ReleaseTagPushWhatIfProducedEffects'}
    $rejected=$false;try{$null=& $operator -WorkspaceRoot $fixture -PushTag $next.Created -Confirm:$false}catch{$rejected=$_.Exception.Message -like 'ReleaseRevisionNotOnDeliveryBranch:*'}
    if(!$rejected -or (Invoke-ReleaseFixtureGit @('ls-remote','--tags','origin','*-preview3')).HasOutput){throw 'UnmergedReleaseTagsPushed'}
    # Removing the delivery-branch guard accepts this same unmerged counterexample.
    $releaseSource=[IO.File]::ReadAllText([IO.Path]::Combine($WorkspaceRoot,'scripts/lib/ReleaseTags.psm1'),[Text.Encoding]::UTF8)
    $deliveryAnchor="if((& `$GitCommand @('rev-list','--max-count=1',`$Revision,('^'+`$tip),'--')).HasOutput)"
    if(!$releaseSource.Contains($deliveryAnchor)){throw 'ReleaseDeliveryMutantAnchorInvalid'}
    $deliveryMutant=[IO.Path]::Combine($RunDirectory,'release-delivery-mutant/ReleaseTagsDeliveryMutant.psm1')
    [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($deliveryMutant))
    [IO.File]::WriteAllText($deliveryMutant,$releaseSource.Replace($deliveryAnchor,'if($false)'),[Text.UTF8Encoding]::new($false))
    # The mutant keeps the library graph it imports when it loads.
    Copy-Item -LiteralPath ([IO.Path]::Combine($WorkspaceRoot,'scripts/lib/TextLines.psm1')) -Destination ([IO.Path]::GetDirectoryName($deliveryMutant))
    $mutantModule=Import-Module $deliveryMutant -PassThru -DisableNameChecking -Prefix DeliveryMutant
    try{$mutantTip=& $mutantModule {param($tags,$revision,$gitCommand) Assert-QuietReleaseDelivery -Tag $tags -Revision $revision -Remote origin -DeliveryBranch develop -GitCommand $gitCommand} $next.Created $next.Revision $git}
    finally{Remove-Module $mutantModule -Force}
    if($mutantTip -cne $before){throw 'ReleaseDeliveryMutantInvalid'}
    $null=Invoke-ReleaseFixtureGit @('push','--quiet','origin','HEAD:refs/heads/develop')
    $pushed=& $operator -WorkspaceRoot $fixture -PushTag $next.Created -Confirm:$false
    if(!$pushed.Pushed -or !$pushed.DeliveryChecked -or $pushed.TagPushState -cne 'Confirmed'){throw 'MergedReleaseTagsNotPushed'}
    foreach($tag in $next.Created){if(((Invoke-ReleaseFixtureGit @('ls-remote','origin',('refs/tags/'+$tag+'^{}'))).Value -split "`t")[0] -cne $next.Revision){throw 'RemoteDeferredReleaseTagMismatch'}}
    $rejected=$false;try{$null=& $operator -WorkspaceRoot $fixture -PushTag $next.Created -Confirm:$false}catch{$rejected=$_.Exception.Message -like 'ReleaseTagAlreadyExists:*'}
    if(!$rejected){throw 'RepeatedReleaseTagPushAccepted'}
    $planScript=[IO.Path]::Combine($WorkspaceRoot,'scripts/Get-QuietReleasePlan.ps1')
    $outputs=[IO.Path]::Combine($RunDirectory,'release-batch-outputs.txt')
    $leader=& $planScript -WorkspaceRoot $fixture -Tag $next.Created[0] -Revision $next.Revision -ReadBatch -OutputPath $outputs
    $other=& $planScript -WorkspaceRoot $fixture -Tag $next.Created[1] -Revision $next.Revision -ReadBatch
    if(!$leader.Batch.IsLeader -or $other.Batch.IsLeader){throw 'RemoteReleaseBatchLeaderNotUnique'}
    $wire=[IO.File]::ReadAllText($outputs,[Text.Encoding]::UTF8)
    $json=[regex]::Match($wire,'(?m)^release_tags=(.+)$').Groups[1].Value
    if($wire -notmatch '(?m)^is_leader=true\r?$' -or ((@($json|ConvertFrom-Json)) -join ',') -cne ($next.Created -join ',')){throw 'ReleaseBatchWorkflowOutputsInvalid'}
    $random=[Random]::new(611113)
    foreach($round in 1..32){
        $shuffled=@($next.Created|Sort-Object {$random.Next()})
        $sample=Resolve-QuietGalleryReleaseBatch -WorkspaceRoot $fixture -Tag $next.Created[1] -Revision $next.Revision -Tags $shuffled
        if($sample.IsLeader -or $sample.LeaderTag -cne $next.Created[0]){throw 'ReleaseBatchDependsOnAnnotationOrder'}
    }
    foreach($invalid in @(
        @{SchemaVersion=$true;Revision=$next.Revision;Tags=$next.Created},
        @{SchemaVersion=2;Revision=$next.Revision;Tags=$next.Created},
        @{SchemaVersion=1;Revision=('0'*40);Tags=$next.Created},
        @{SchemaVersion=1;Revision=$next.Revision;Tags=@($next.Created[0],$next.Created[0])},
        @{SchemaVersion=1;Revision=$next.Revision;Tags=@('FrenchExDev2.QuietCli.Vagrant.PoSh/v2.3.4-preview1')}
    )){
        $rejected=$false
        try{$null=Resolve-QuietGalleryReleaseBatch -WorkspaceRoot $fixture -Tag $next.Created[0] -Revision $next.Revision -Annotation ('QuietCli-Release-Batch: '+($invalid|ConvertTo-Json -Compress))}catch{$rejected=$true}
        if(!$rejected){throw 'InvalidReleaseBatchAccepted'}
    }
    foreach($invalid in @('{','[]','null','{"SchemaVersion":1,"SchemaVersion":1}','{"SchemaVersion":1,"Tags":null}')){
        $rejected=$false
        try{$null=Resolve-QuietGalleryReleaseBatch -WorkspaceRoot $fixture -Tag $next.Created[0] -Revision $next.Revision -Annotation ('QuietCli-Release-Batch: '+$invalid)}catch{$rejected=$true}
        if(!$rejected){throw 'MalformedReleaseBatchAccepted'}
    }
    $standalone=Resolve-QuietGalleryReleaseBatch -WorkspaceRoot $fixture -Tag $next.Created[1] -Revision $next.Revision -Annotation 'Ordinary manual release tag'
    if(!$standalone.IsLeader -or $standalone.Releases.Count -ne 1){throw 'StandaloneReleaseTagChanged'}
    $null=Invoke-ReleaseFixtureGit @('tag','--force',$next.Created[1],$before)
    $null=Invoke-ReleaseFixtureGit @('push','--force','origin',('refs/tags/'+$next.Created[1]))
    $rejected=$false
    try{$null=& $planScript -WorkspaceRoot $fixture -Tag $next.Created[0] -Revision $next.Revision -ReadBatch}catch{$rejected=$_.Exception.Message -like 'ReleaseBatchRemoteTagMismatch:*'}
    if(!$rejected){throw 'ForeignRevisionBatchMemberAccepted'}
    # Removing the remote revision guard accepts this same independent counterexample.
    $source=[IO.File]::ReadAllText([IO.Path]::Combine($WorkspaceRoot,'scripts/lib/Get-QuietReleasePlan.psm1'),[Text.Encoding]::UTF8)
    $anchor='if($actual -cne $Revision)'
    if(!$source.Contains($anchor)){throw 'ReleaseRevisionMutantAnchorInvalid'}
    $mutantScripts=[IO.Path]::Combine($RunDirectory,'release-plan-mutant/scripts')
    [void][IO.Directory]::CreateDirectory($mutantScripts)
    Copy-Item ([IO.Path]::Combine($WorkspaceRoot,'scripts/lib')) ([IO.Path]::Combine($mutantScripts,'lib')) -Recurse
    $mutant=[IO.Path]::Combine($mutantScripts,'Get-QuietReleasePlan.ps1')
    Copy-Item $planScript $mutant
    [IO.File]::WriteAllText([IO.Path]::Combine($mutantScripts,'lib/Get-QuietReleasePlan.psm1'),$source.Replace($anchor,'if($false)'),[Text.UTF8Encoding]::new($false))
    $accepted=& $mutant -WorkspaceRoot $fixture -Tag $next.Created[0] -Revision $next.Revision -ReadBatch
    if(!$accepted.Batch.IsLeader){throw 'ReleaseRevisionMutantInvalid'}
    $bumped=Invoke-QuietModuleRelease -WorkspaceRoot $fixture -Module Core -Version 2.3.4 -Preview 4 -PreviewSpecified -GitCommand $git -CommitCommand $commit -Confirm:$false
    if($bumped.Mode -cne 'Commit' -or $bumped.Created.Count -or $observed.Commits -ne 2){throw 'OwnedReleaseCommitFailed'}
    $null=Invoke-ReleaseFixtureGit @('push','--quiet','origin','HEAD:refs/heads/develop')
    $published=Invoke-QuietModuleRelease -WorkspaceRoot $fixture -Module Core -Version 2.3.4-preview4 -NoCommit -GitCommand $git -CommitCommand $commit -Confirm:$false
    if($published.Mode -cne 'Tag' -or !$published.Pushed -or !$published.DeliveryChecked -or $published.Revision -cne $bumped.Revision -or $observed.Commits -ne 2){throw 'OwnedReleasePushFailed'}
    if((Invoke-ReleaseFixtureGit @('ls-remote','--heads','origin','refs/heads/fixture-release')).HasOutput){throw 'ReleasePushedWorkBranch'}
    $remoteValue=(Invoke-ReleaseFixtureGit @('ls-remote','origin',('refs/tags/'+$published.Created[0]+'^{}'))).Value
    if(($remoteValue -split "`t")[0] -cne $published.Revision){throw 'RemoteReleaseCommitMismatch'}
    $rejected=$false;try{$null=& $operator -WorkspaceRoot $fixture -Module Git -Version 2.3.4-preview99 -NoCommit -NoPush -Confirm:$false}catch{$rejected=$_.Exception.Message -ceq 'ReleaseNoCommitRequiresCommittedVersions'}
    if(!$rejected){throw 'NoCommitTaggedUncommittedVersion'}
    $rejected=$false;try{$null=& $operator -WorkspaceRoot $fixture -Module Vagrant -Version 2.3.4 -NextPreview -NoPush -Confirm:$false}catch{$rejected=$_.Exception.Message -like 'GalleryReleaseModuleNotPublishable:*'}
    if(!$rejected){throw 'DisabledCompanionReleaseAccepted'}
    Write-WorkspaceJson ([IO.Path]::Combine($RunDirectory,'release-tags-campaign.json')) @{Seed=611111;PreviewProperties=128;OwnedCommits=$observed.Commits;OwnedBranchPushes=0;UnmergedTagPushRejected=$true;PartialBatchPushRejected=$true;OperatorMultipleModuleRejected=6;DeliveryGuardMutantKilled=$true;LocalCollisionRejected=$true;RemoteCollisionRejected=$true;WhatIfNoEffects=$true;DynamicTargets=3;ExternalPublication=$false}
}
