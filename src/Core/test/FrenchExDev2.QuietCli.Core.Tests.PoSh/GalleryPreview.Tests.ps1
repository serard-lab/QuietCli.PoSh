function Test-QuietPreviewVersionProperties {
    <#
    .SYNOPSIS
    Checks independent version examples, boundary corpora, uniqueness and ordering against an explicit factory.
    .PARAMETER Create
    Production or sandbox-mutated version function.
    .PARAMETER Iterations
    Seeded generated build pairs.
    #>
    param($Create,[int]$Iterations=128)
    $exact=& $Create -BaseVersion '0.2.0' -BuildNumber 42 -Attempt 3
    if($exact -cne '0.2.0-preview00000042a0003'){throw 'PreviewExactIdentity'}
    $random=[Random]::new(82719)
    $seen=[Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
    for($i=0;$i -lt $Iterations;$i++){
        $build=$random.Next(1,99999998);$attempt=$random.Next(1,9998)
        $version=& $Create '2.3.4' $build $attempt
        $rerun=& $Create '2.3.4' $build ($attempt+1)
        $next=& $Create '2.3.4' ($build+1) 1
        if($version -cnotmatch '^2\.3\.4-preview[0-9]{8}a[0-9]{4}\z' -or !$seen.Add($version)){throw 'PreviewIdentityOrCollision'}
        if([StringComparer]::Ordinal.Compare($version,$rerun) -ge 0 -or [StringComparer]::Ordinal.Compare($rerun,$next) -ge 0){throw 'PreviewOrder'}
        if($version -cne (& $Create '2.3.4' $build $attempt)){throw 'PreviewNotDeterministic'}
    }
    foreach($value in @('0','-1','100000000','9223372036854775808','',' ','1.2','1e3','+1',"1`n",'True','42;exit')){
        $rejected=$false;try{$null=& $Create '2.3.4' $value 1}catch{$rejected=$true}
        if(!$rejected){throw ('PreviewInvalidBuildAccepted: '+$value)}
    }
    foreach($value in @('0','-1','10000','9223372036854775808','','1.2',"1`n")){
        $rejected=$false;try{$null=& $Create '2.3.4' 1 $value}catch{$rejected=$true}
        if(!$rejected){throw 'PreviewInvalidAttemptAccepted'}
    }
    foreach($value in @('2.3','2.3.4-preview','2.3.4+build','../2.3.4')){
        $rejected=$false;try{$null=& $Create $value 1 1}catch{$rejected=$true}
        if(!$rejected){throw 'PreviewInvalidBaseAccepted'}
    }
    if((& $Create '2.3.4' 99999999 9999) -cne '2.3.4-preview99999999a9999'){throw 'PreviewInclusiveMaximum'}
}

function Invoke-QuietGalleryPreviewTests {
    <#
    .SYNOPSIS
    Runs offline preview version properties, mutation checks, real package preparation and publication-boundary fixtures.
    .PARAMETER WorkspaceRoot
    Built QuietCli2 checkout.
    .PARAMETER RunDirectory
    External report directory owned by the shared launcher.
    .PARAMETER Mutation
    Executes the complete targeted version-function catalogue.
    .PARAMETER OnProgress
    Existing visible-monitor progress callback.
    #>
    param([string]$WorkspaceRoot,[string]$RunDirectory,[switch]$Mutation,[scriptblock]$OnProgress)
    Import-Module ([IO.Path]::Combine($WorkspaceRoot,'scripts/lib/Common.psm1')) -DisableNameChecking -ErrorAction Stop
    Import-Module ([IO.Path]::Combine($WorkspaceRoot,'scripts/lib/Gallery.psm1'))
    $previewRoot=[IO.Path]::Combine($RunDirectory,'gallery-preview');[void][IO.Directory]::CreateDirectory($previewRoot)
    $cases=[ordered]@{};$results=[Collections.Generic.List[object]]::new();$mutants=[Collections.Generic.List[object]]::new()
    $identityEvidence=[Collections.Generic.List[object]]::new()
    $cases['GitHub releases publish exact Gallery assets after tag-bound draft verification']={
        . ([IO.Path]::Combine($WorkspaceRoot,'src/Core/test/FrenchExDev2.QuietCli.Core.Tests.PoSh/GitHubRelease.Tests.ps1'))
        Test-QuietGitHubReleaseLifecycle -WorkspaceRoot $WorkspaceRoot -RunDirectory $previewRoot
    }
    $cases['public QuietCli staging preserves sources and rejects executable manifests']={
        . ([IO.Path]::Combine($WorkspaceRoot,'src/Core/test/FrenchExDev2.QuietCli.Core.Tests.PoSh/GalleryIdentity.Tests.ps1'))
        $identity=Invoke-QuietGalleryIdentityTests -RunDirectory $previewRoot -Mutation:$Mutation
        $identityEvidence.Add($identity)
        foreach($mutant in $identity.Mutations){$mutants.Add($mutant)}
    }
    $cases['timestamp preview tags preserve manifest versions and enforce local creation boundaries']={
        . ([IO.Path]::Combine($WorkspaceRoot,'src/Core/test/FrenchExDev2.QuietCli.Core.Tests.PoSh/PreviewTag.Tests.ps1'))
        Invoke-QuietPreviewTagTests -WorkspaceRoot $WorkspaceRoot -RunDirectory $RunDirectory -Mutation:$Mutation
    }
    $cases['preview identities have deterministic ordering, uniqueness and strict generated boundaries']={
        Test-QuietPreviewVersionProperties -Create (Get-Command New-QuietGalleryPreviewVersion)
    }
    $cases['qualified preview checkpoints remain publishable when develop advances']={
        $directory=[IO.Path]::Combine($previewRoot,'checkpoint');[void][IO.Directory]::CreateDirectory($directory)
        $script=[IO.Path]::Combine($WorkspaceRoot,'scripts/Assert-GalleryCheckpoint.ps1')
        $revision='a'*40;$version='0.2.0-preview00000042a0001'
        $preview=@{SourceRevision=$revision;QualifiedRevision=$revision;Version=$version}
        Write-WorkspaceJson ([IO.Path]::Combine($directory,'preview.json')) $preview
        Write-WorkspaceJson ([IO.Path]::Combine($directory,'package-set.json')) @{Version=$version}
        $previous=$env:GITHUB_SHA
        try{
            foreach($index in 1..64){
                $env:GITHUB_SHA=('{0:x40}' -f $index)
                $result=& $script -PackageDirectory $directory -QualifiedRevision $revision -Version $version
                if($result.State -cne 'CheckpointValidated' -or $result.BranchHeadQueried -or $result.QualifiedRevision -cne $revision){throw 'QualifiedCheckpointDependsOnCurrentBranchHead'}
            }
        }finally{$env:GITHUB_SHA=$previous}
        foreach($field in @('SourceRevision','QualifiedRevision','Version')){
            $damaged=$preview.Clone();$damaged[$field]='mismatch'
            Write-WorkspaceJson ([IO.Path]::Combine($directory,'preview.json')) $damaged
            $rejected=$false;try{$null=& $script -PackageDirectory $directory -QualifiedRevision $revision -Version $version}catch{$rejected=$true}
            if(!$rejected){throw 'WrongGalleryCheckpointAccepted'}
        }
        foreach($bad in @('[]','[{},{}]','null','{"broken":')){
            [void][IO.File]::WriteAllTextAsync([IO.Path]::Combine($directory,'preview.json'),$bad,[Text.UTF8Encoding]::new($false)).GetAwaiter().GetResult()
            $rejected=$false;try{$null=& $script -PackageDirectory $directory -QualifiedRevision $revision -Version $version}catch{$rejected=$true}
            if(!$rejected){throw 'MalformedGalleryCheckpointAccepted'}
        }
        Write-WorkspaceJson ([IO.Path]::Combine($directory,'preview.json')) $preview
        $source=[IO.File]::ReadAllText($script,[Text.Encoding]::UTF8)
        $mutant=[scriptblock]::Create($source.Replace("if(`$preview.SourceRevision -cne `$QualifiedRevision -or `$preview.QualifiedRevision -cne `$QualifiedRevision)",'if($false)'))
        $damaged=$preview.Clone();$damaged.SourceRevision='b'*40;Write-WorkspaceJson ([IO.Path]::Combine($directory,'preview.json')) $damaged
        $accepted=$false;try{$null=& $mutant -PackageDirectory $directory -QualifiedRevision $revision -Version $version;$accepted=$true}catch{}
        if(!$accepted){throw 'GalleryCheckpointInvalidMutant'}
        $workflow=[IO.File]::ReadAllText([IO.Path]::Combine($WorkspaceRoot,'.github/workflows/publish-psgallery.yml'),[Text.Encoding]::UTF8)
        if($workflow.Contains('/git/ref/heads/develop') -or $workflow.Contains('steps.current.outputs.allowed') -or !$workflow.Contains('Get-QuietReleasePlan.ps1')){throw 'GalleryPublicationStillDependsOnCurrentHead'}
        Write-WorkspaceJson ([IO.Path]::Combine($directory,'campaign.json')) @{BranchAdvanceProperties=64;DamagedFields=3;MalformedMetadata=4;MutantsKilled=1;ExternalPublication=$false}
    }
    $cases['staged labels preserve numeric version, GUID, Unicode metadata and source bytes']={
        $directory=[IO.Path]::Combine($previewRoot,'manifest');[void][IO.Directory]::CreateDirectory($directory)
        $path=[IO.Path]::Combine($directory,'Sample.psd1');$module=[IO.Path]::Combine($directory,'Sample.psm1')
        [void][IO.File]::WriteAllTextAsync($module,'Export-ModuleMember',[Text.UTF8Encoding]::new($false)).GetAwaiter().GetResult()
        $text="@{RootModule='Sample.psm1';ModuleVersion='2.3.4';GUID='36a6a091-2740-4a82-b834-4d61a0291507';Author='Test';Description='é 漢';PrivateData=@{PSData=@{Prerelease='preview';Tags=@('sample')}}}`n"
        [void][IO.File]::WriteAllTextAsync($path,$text,[Text.UTF8Encoding]::new($false)).GetAwaiter().GetResult()
        foreach($bad in @('preview.1','preview+42','../bad','',"preview`n")){
            $rejected=$false;try{Set-QuietGalleryStagedPrerelease $path $bad}catch{$rejected=$true}
            if(!$rejected -or [IO.File]::ReadAllTextAsync($path,[Text.Encoding]::UTF8).GetAwaiter().GetResult() -cne $text){throw 'InvalidStagedLabelChangedFile'}
        }
        Set-QuietGalleryStagedPrerelease $path 'preview00000042a0001'
        $data=Import-PowerShellDataFile $path
        if($data.ModuleVersion -cne '2.3.4' -or [string]$data.GUID -cne '36a6a091-2740-4a82-b834-4d61a0291507' -or $data.Description -cne 'é 漢' -or @($data.PrivateData.PSData.Tags)[0] -cne 'sample'){throw 'StagedMetadataChanged'}
        $bytes=[IO.File]::ReadAllBytesAsync($path).GetAwaiter().GetResult()
        if($bytes[0] -eq 0xEF -or ([Text.UTF8Encoding]::new($false,$true).GetString($bytes)).Contains("`r")){throw 'StagedEncodingChanged'}
    }
    $cases['invalid preview counters, output boundaries and qualification identities fail before packaging']={
        $scriptPath=[IO.Path]::Combine($WorkspaceRoot,'scripts/New-QuietPreviewPackage.ps1')
        foreach($options in @(
            @{OutputDirectory=[IO.Path]::Combine($previewRoot,'invalid-counter');BuildNumber='0'},
            @{OutputDirectory=[IO.Path]::Combine($WorkspaceRoot,'src/Core/src/FrenchExDev2.QuietCli.Core.PoSh/unexpected-preview-output');BuildNumber='1'},
            @{OutputDirectory=[IO.Path]::Combine($previewRoot,'invalid-revision');BuildNumber='1';QualifiedRevision=('0'*40)}
        )){
            $rejected=$false;try{$null=& $scriptPath -WorkspaceRoot $WorkspaceRoot @options}catch{$rejected=$true}
            if(!$rejected -or [IO.Directory]::Exists($options.OutputDirectory)){throw 'InvalidPreviewCreatedPackages'}
        }
    }
    $cases['preview preparation is offline and leaves both source manifests unchanged']={
        $sourceFiles=@(foreach($name in @('Core','Git')){Resolve-QuietWorkspacePath $WorkspaceRoot "FrenchExDev2.QuietCli.$name.PoSh/FrenchExDev2.QuietCli.$name.PoSh.psd1"})
        $before=@($sourceFiles|ForEach-Object{(Get-FileHash -LiteralPath $_).Hash})
        $sourceManifest=Import-PowerShellDataFile -LiteralPath $sourceFiles[0]
        $expectedVersion=[string]$sourceManifest.ModuleVersion+'-preview00000042a0003'
        $expectedSourceVersion=[string]$sourceManifest.ModuleVersion
        if($sourceManifest.PrivateData.PSData.ContainsKey('Prerelease') -and $sourceManifest.PrivateData.PSData.Prerelease){$expectedSourceVersion+='-'+$sourceManifest.PrivateData.PSData.Prerelease}
        $prepared=& ([IO.Path]::Combine($WorkspaceRoot,'scripts/New-QuietPreviewPackage.ps1')) -WorkspaceRoot $WorkspaceRoot -OutputDirectory ([IO.Path]::Combine($previewRoot,'packages')) -BuildNumber 42 -Attempt 3
        if($prepared.Version -cne $expectedVersion -or $prepared.Published){throw 'PreparedPreviewIdentity'}
        for($i=0;$i -lt $sourceFiles.Count;$i++){if((Get-FileHash -LiteralPath $sourceFiles[$i]).Hash -cne $before[$i]){throw 'SourceManifestChanged'}}
        $plan=Test-QuietGalleryPackageSet ([IO.Path]::Combine($previewRoot,'packages')) -Version $prepared.Version
        if($plan.SourceVersion -cne $expectedSourceVersion){throw 'PreviewSourceVersionLost'}
        $preview=Get-Content -LiteralPath ([IO.Path]::Combine($previewRoot,'packages/preview.json')) -Raw -Encoding utf8|ConvertFrom-Json
        $hasRepository=Test-Path -LiteralPath ([IO.Path]::Combine($WorkspaceRoot,'.git'))
        if($preview.Published -or ($hasRepository -and $preview.SourceRevision -cnotmatch '^[a-f0-9]{40}\z') -or (!$hasRepository -and $null -ne $preview.SourceRevision)){throw 'PreviewProvenanceMissing'}
        foreach($package in $plan.Packages){
            $zip=[IO.Compression.ZipFile]::OpenRead([IO.Path]::Combine($previewRoot,'packages/'+$package.File))
            try{
                $entry=$zip.GetEntry($package.Module+'.psd1');$reader=[IO.StreamReader]::new($entry.Open(),[Text.UTF8Encoding]::new($false,$true))
                try{$body=$reader.ReadToEndAsync().GetAwaiter().GetResult()}finally{$reader.Dispose()}
                $tokens=$null;$errors=$null;$ast=[Management.Automation.Language.Parser]::ParseInput($body,[ref]$tokens,[ref]$errors)
                $manifest=$ast.EndBlock.Statements[0].PipelineElements[0].Expression.SafeGetValue()
                if((Get-QuietGalleryModuleVersion $manifest) -cne $prepared.Version){throw 'EmbeddedPreviewManifestMismatch'}
            }finally{$zip.Dispose()}
        }
    }
    $cases['prepared previews import and execute from an isolated installation']={
        $probe=[IO.Path]::Combine($WorkspaceRoot,'src/Core/test/FrenchExDev2.QuietCli.Core.Tests.PoSh/audit/Probe-GalleryInstall.ps1')
        $capture=@{Report=$null;Lines=[Collections.Generic.Queue[object]]::new()}
        $execution=Invoke-CiProcess -FilePath ([IO.Path]::Combine($PSHOME,$(if($IsWindows){'pwsh.exe'}else{'pwsh'}))) -WorkingDirectory $WorkspaceRoot -ArgumentList @('-NoProfile','-File',$probe,'-PackageDirectory',([IO.Path]::Combine($previewRoot,'packages')),'-InstallationDirectory',([IO.Path]::Combine($previewRoot,'installed'))) -State $capture -OnOutput {
            param($line,$data)
            if($data.Lines.Count -ge 16){$null=$data.Lines.Dequeue()}
            $data.Lines.Enqueue(@{Stream=$line.Stream;Text=$line.Text.Substring(0,[Math]::Min(2048,$line.Text.Length))})
            if($line.Stream -eq 'stdout' -and $line.Text.StartsWith('{')){$data.Report=$line.Text|ConvertFrom-Json}
        }
        $expected=Get-Content -LiteralPath ([IO.Path]::Combine($previewRoot,'packages/package-set.json')) -Raw -Encoding utf8|ConvertFrom-Json
        Write-WorkspaceJson ([IO.Path]::Combine($RunDirectory,'gallery-install-diagnostics.json')) @{Outcome=$execution.Outcome;ExitCode=$execution.ExitCode;Lines=@($capture.Lines);Report=$capture.Report}
        if($execution.Outcome -cne 'Success' -or $capture.Report.ModuleName -cne $expected.Packages[0].Module -or !$capture.Report.GeneratedScript -or $capture.Report.ScaffoldDependency -cne $expected.Packages[0].Module -or $capture.Report.GitModuleLoaded -or $capture.Report.NativeExecution -cne 'Success' -or !$capture.Report.Installed -or $capture.Report.PackageVersion -cne $expected.Version){throw ('PreviewInstallationFailed: '+((@($capture.Lines)|ConvertTo-Json -Compress -Depth 3)))}
    }
    $cases['Git package keeps the Core dependency and imports compiled handlers from an isolated installation']={
        $gitDirectory=[IO.Path]::Combine($previewRoot,'git-packages')
        $prepared=& ([IO.Path]::Combine($WorkspaceRoot,'scripts/New-QuietGalleryPackage.ps1')) -WorkspaceRoot $WorkspaceRoot -Module Git -OutputDirectory $gitDirectory
        if($prepared.Packages.Count -ne 1 -or $prepared.Packages[0].Module -cne 'FrenchExDev2.QuietCli.Git.PoSh'){throw 'IndependentGitPackageIdentityChanged'}
        $probe=[IO.Path]::Combine($WorkspaceRoot,'src/Core/test/FrenchExDev2.QuietCli.Core.Tests.PoSh/audit/Probe-GalleryInstall.ps1')
        $capture=@{Report=$null;Lines=[Collections.Generic.Queue[object]]::new()}
        $execution=Invoke-CiProcess -FilePath ([IO.Path]::Combine($PSHOME,$(if($IsWindows){'pwsh.exe'}else{'pwsh'}))) -WorkingDirectory $WorkspaceRoot -ArgumentList @('-NoProfile','-File',$probe,'-PackageDirectory',([IO.Path]::Combine($previewRoot,'packages')),'-CompanionPackageDirectory',$gitDirectory,'-InstallationDirectory',([IO.Path]::Combine($previewRoot,'git-installed'))) -State $capture -OnOutput {
            param($line,$data)
            if($data.Lines.Count -ge 16){$null=$data.Lines.Dequeue()}
            $data.Lines.Enqueue(@{Stream=$line.Stream;Text=$line.Text.Substring(0,[Math]::Min(2048,$line.Text.Length))})
            if($line.Stream -eq 'stdout' -and $line.Text.StartsWith('{')){$data.Report=$line.Text|ConvertFrom-Json}
        }
        Write-WorkspaceJson ([IO.Path]::Combine($RunDirectory,'git-gallery-install-diagnostics.json')) @{Outcome=$execution.Outcome;ExitCode=$execution.ExitCode;Lines=@($capture.Lines);Report=$capture.Report}
        if($execution.Outcome -cne 'Success' -or !$capture.Report.GitModuleLoaded -or $capture.Report.GitNativeExecution -cne 'Success'){throw 'IndependentGitPackageInstallationFailed'}
        Import-Module ([IO.Path]::Combine($WorkspaceRoot,'scripts/lib/GalleryRelease.psm1'))
        $targets=@(Select-QuietGalleryReleaseTargets $WorkspaceRoot -Module Core,Git)
        $tags=@($targets|ForEach-Object {$_.Module+'/v'+$_.Version})
        $options=@{WorkspaceRoot=$WorkspaceRoot;ReleaseTagsJson=($tags|ConvertTo-Json -Compress -AsArray);TriggerTag=$tags[0];Revision=('a'*40);PackageDirectory=[IO.Path]::Combine($previewRoot,'release-batch')}
        $operator=[IO.Path]::Combine($WorkspaceRoot,'scripts/Invoke-QuietGalleryRelease.ps1')
        $null=& $operator @options -Operation Prepare -WhatIf
        if(Test-Path -LiteralPath $options.PackageDirectory){throw 'GalleryBatchPreviewWroteOutput'}
        $null=& $operator @options -Operation Prepare -Confirm:$false
        $null=& $operator @options -Operation Validate -Confirm:$false
        $batchCalls=[Collections.Generic.List[string]]::new()
        function Get-BatchFixtureRepository {
            <# .SYNOPSIS
            Returns the standard destination without a remote call.
            #>
            param([string]$Name,[object]$ErrorAction)
            [pscustomobject]@{Uri=[uri]'https://www.powershellgallery.com/api/v2'}
        }
        function Get-BatchFixtureIdentity {
            <# .SYNOPSIS
            Reports absent fixture versions without network access.
            #>
            param([string]$Module,[string]$Version)
            $false
        }
        function Send-BatchFixturePublication {
            <# .SYNOPSIS
            Records dependency-ordered publication without sending credentials or network requests.
            #>
            param([string]$NupkgPath,[string]$Repository,[string]$ApiKey,[switch]$SkipDependenciesCheck,[object]$ErrorAction)
            if($Repository -cne 'PSGallery' -or $SkipDependenciesCheck){throw 'BatchPublicationBoundaryChanged'}
            $batchCalls.Add([IO.Path]::GetFileName([IO.Path]::GetDirectoryName($NupkgPath)))
        }
        Set-Alias Get-PSResourceRepository Get-BatchFixtureRepository -Scope Local
        Set-Alias Get-QuietGalleryRemoteIdentity Get-BatchFixtureIdentity -Scope Local
        Set-Alias Publish-PSResource Send-BatchFixturePublication -Scope Local
        $archive=Get-ChildItem -LiteralPath ([IO.Path]::Combine($options.PackageDirectory,$targets[-1].Module)) -Filter '*.nupkg'|Select-Object -First 1
        $original=[IO.File]::ReadAllBytes($archive.FullName);$savedKey=$env:PSGALLERY_API_KEY
        try{
            $env:PSGALLERY_API_KEY='non-secret-fixture'
            [IO.File]::WriteAllBytes($archive.FullName,[byte[]]@(1,2,3))
            $rejected=$false;try{$null=& $operator @options -Operation Publish -Confirm:$false}catch{$rejected=$true}
            if(!$rejected -or $batchCalls.Count){throw 'BatchPublishedBeforeValidatingAllPackages'}
            [IO.File]::WriteAllBytes($archive.FullName,$original)
            $null=& $operator @options -Operation Publish -Confirm:$false
            if(($batchCalls -join ',') -cne ($targets.Module -join ',')){throw 'BatchDependencyPublicationOrderChanged'}
        }finally{[IO.File]::WriteAllBytes($archive.FullName,$original);$env:PSGALLERY_API_KEY=$savedKey}
    }
    $cases['publication uses the validated artifacts in Core-only scope without real credentials or network']={
        $previewPublicationCalls=[Collections.Generic.List[string]]::new()
        function Invoke-PreviewFixtureRepository {
            <# .SYNOPSIS
            Returns only the fixture's expected Gallery URI.
            #>
            param([string]$Name,[object]$ErrorAction)
            [pscustomobject]@{Uri=[uri]'https://www.powershellgallery.com/api/v2'}
        }
        function Invoke-PreviewFixtureIdentity {
            <# .SYNOPSIS
            Reports an unpublished fixture identity without network access.
            #>
            param([string]$Module,[string]$Version)
            return $false
        }
        function Invoke-PreviewFixturePublication {
            <# .SYNOPSIS
            Observes a publication attempt without sending any request.
            #>
            param([string]$NupkgPath,[string]$Repository,[string]$ApiKey,[switch]$SkipDependenciesCheck,[object]$ErrorAction)
            if(!$NupkgPath.EndsWith('.nupkg') -or $Repository -cne 'PSGallery'){throw 'PreviewPublicationDestination'}
            if(![IO.Path]::GetFileName($NupkgPath).StartsWith('FrenchExDev2.QuietCli.Core.PoSh.',[StringComparison]::Ordinal) -or $SkipDependenciesCheck -or $previewPublicationCalls.Count){throw 'OnlyCorePublicationAllowed'}
            $previewPublicationCalls.Add([IO.Path]::GetFileName($NupkgPath))
        }
        Set-Alias Get-PSResourceRepository Invoke-PreviewFixtureRepository -Scope Local
        Set-Alias Get-QuietGalleryRemoteIdentity Invoke-PreviewFixtureIdentity -Scope Local
        Set-Alias Publish-PSResource Invoke-PreviewFixturePublication -Scope Local
        $savedKey=$env:PSGALLERY_API_KEY
        try{
            $env:PSGALLERY_API_KEY='non-secret-fixture'
            $expected=Get-Content -LiteralPath ([IO.Path]::Combine($previewRoot,'packages/package-set.json')) -Raw -Encoding utf8|ConvertFrom-Json
            $publication=& ([IO.Path]::Combine($WorkspaceRoot,'scripts/Publish-QuietGallery.ps1')) -PackageDirectory ([IO.Path]::Combine($previewRoot,'packages')) -Version $expected.Version -Confirm:$false
            if($publication.State -cne 'Published' -or $previewPublicationCalls.Count -ne 1){throw 'PreviewPublicationFixtureFailed'}
        }finally{$env:PSGALLERY_API_KEY=$savedKey}
    }
    $cases['public package validation rejects Git and unexpected archives before any network or credential use']={
        $directory=[IO.Path]::Combine($previewRoot,'packages')
        $path=[IO.Path]::Combine($directory,'package-set.json')
        $original=[IO.File]::ReadAllTextAsync($path,[Text.Encoding]::UTF8).GetAwaiter().GetResult()
        $extra=[IO.Path]::Combine($directory,'FrenchExDev2.QuietCli.Git.PoSh.fixture.nupkg')
        try{
            foreach($variant in @('extra-archive','git-identity','source-identity','extra-plan-entry')){
                $plan=$original|ConvertFrom-Json
                if($variant -eq 'extra-archive'){[void][IO.File]::WriteAllBytesAsync($extra,[byte[]]@(1)).GetAwaiter().GetResult()}
                elseif($variant -eq 'git-identity'){$plan.Packages[0].Module='FrenchExDev2.QuietCli.Git.PoSh'}
                elseif($variant -eq 'source-identity'){$plan.Packages[0].Module='QuietCli'}
                else{$plan.Packages+=@{Module='FrenchExDev2.QuietCli.Git.PoSh';File='forbidden.nupkg'}}
                Write-WorkspaceJson $path $plan
                $rejected=$false
                try{$null=& ([IO.Path]::Combine($WorkspaceRoot,'scripts/Publish-QuietGallery.ps1')) -PackageDirectory $directory -Version $plan.Version -ValidateOnly}catch{$rejected=$_.Exception.Message -in @('GalleryPackageSetInvalid','GalleryPackageIdentityInvalid')}
                if(!$rejected){throw ('GitPublicationWasNotRejected: '+$variant)}
                if(Test-Path -LiteralPath $extra){Remove-Item -LiteralPath $extra}
            }
        }finally{
            [void][IO.File]::WriteAllTextAsync($path,$original,[Text.UTF8Encoding]::new($false)).GetAwaiter().GetResult()
            if(Test-Path -LiteralPath $extra){Remove-Item -LiteralPath $extra}
        }
    }
    if($Mutation){
        $cases['compiled module identity mutations are detected without changing source projects']={
            . ([IO.Path]::Combine($WorkspaceRoot,'src/Core/test/FrenchExDev2.QuietCli.Core.Tests.PoSh/ConfigurationDelivery.Mutation.ps1'))
            $directory=[IO.Path]::Combine($previewRoot,'compiled-identity');[void][IO.Directory]::CreateDirectory($directory)
            $compiled=Invoke-QuietConfigurationDeliveryEngine -WorkspaceRoot $WorkspaceRoot -RunDirectory $directory -Mutation -MutationName @('module-session-identity','module-session-validation','script-module-identity','scaffold-module-identity')
            Write-WorkspaceJson ([IO.Path]::Combine($directory,'summary.json')) $compiled
            if($compiled.Failed -or $compiled.Mutations.Count -ne 4 -or @($compiled.Mutations|Where-Object State -CNE Killed).Count){throw 'CompiledModuleIdentityMutationFailed'}
        }
        $cases['version mutations are all detected by independent examples, properties and malformed inputs']={
            $path=[IO.Path]::Combine($WorkspaceRoot,'scripts/lib/Gallery.psm1');$source=[IO.File]::ReadAllTextAsync($path,[Text.Encoding]::UTF8).GetAwaiter().GetResult()
            $source=[regex]::Replace($source,'(?m)^Export-ModuleMember[^\r\n]*$','')
            $catalogue=@(
                @{Name='build-minimum';From='$build -lt 1';To='$build -lt 0'},
                @{Name='build-maximum';From='$build -gt 99999999';To='$build -gt 100000000'},
                @{Name='attempt-minimum';From='$retry -lt 1';To='$retry -lt 0'},
                @{Name='attempt-maximum';From='$retry -gt 9999';To='$retry -gt 10000'},
                @{Name='build-padding';From='preview{1:D8}';To='preview{1:D2}'},
                @{Name='attempt-padding';From='a{2:D4}';To='a{2:D1}'},
                @{Name='build-identity';From='$BaseVersion,$build,$retry';To='$BaseVersion,1L,$retry'},
                @{Name='attempt-identity';From='$BaseVersion,$build,$retry';To='$BaseVersion,$build,1L'},
                @{Name='base-prerelease';From='if($info.Prerelease)';To='if($false)'}
            )
            foreach($mutant in $catalogue){
                $outcome='Invalid';$message=$null
                if([regex]::Matches($source,[regex]::Escape($mutant.From)).Count -eq 1){
                    $tokens=$null;$errors=$null;$changed=$source.Replace($mutant.From,$mutant.To)
                    [void][Management.Automation.Language.Parser]::ParseInput($changed,[ref]$tokens,[ref]$errors)
                    if($errors.Count){$outcome='Invalid'}else{
                        try{
                            & {param($text) . ([scriptblock]::Create($text)); Test-QuietPreviewVersionProperties -Create (Get-Command New-QuietGalleryPreviewVersion) -Iterations 64} $changed
                            $outcome='Survived'
                        }catch{$outcome='Killed';$message=$_.Exception.Message}
                    }
                }
                $mutants.Add([pscustomobject]@{Name=$mutant.Name;Outcome=$outcome;Error=$message})
            }
            Write-WorkspaceJson ([IO.Path]::Combine($previewRoot,'mutations.json')) @{Seed=82719;Iterations=64;Results=$mutants.ToArray()}
            if(@($mutants|Where-Object Outcome -CNE Killed).Count){throw 'PreviewMutationQualificationFailed'}
        }
    }
    $passed=0;$failed=0
    foreach($entry in $cases.GetEnumerator()){
        $errorText=$null
        try{$null=& $entry.Value;$passed++;$state='Passed'}catch{$failed++;$state='Failed';$errorText=$_.Exception.Message}
        $results.Add([pscustomobject]@{Name=$entry.Key;State=$state;Error=$errorText})
        if($OnProgress){$null=& $OnProgress $entry.Key $state $passed $failed}
    }
    $summary=[pscustomobject]@{Project='GalleryPreview';Passed=$passed;Failed=$failed;Seed=82719;GeneratedInputs=128;PublicIdentity=$identityEvidence.ToArray();Cases=$results.ToArray();Mutations=$mutants.ToArray();ExternalPublication=$false}
    Write-WorkspaceJson ([IO.Path]::Combine($previewRoot,'summary.json')) $summary
    return $summary
}
