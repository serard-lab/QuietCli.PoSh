#requires -Version 7.6
BeforeAll {
    Import-Module ([IO.Path]::Combine($PSScriptRoot,'..','..','support','TestWorkspace.psm1')) -DisableNameChecking -ErrorAction Stop
    $script:gallery=Import-QuietTestLibrary -Name 'Gallery'
    # The functions import these on first use; loading them first lets the doubles bind in the module scope.
    & $script:gallery {
        $lib=Split-Path $ExecutionContext.SessionState.Module.Path -Parent
        foreach($name in 'RuntimeTargets','GalleryRelease','WorkspaceLayout','ModulePackage'){Import-Module ([IO.Path]::Combine($lib,$name+'.psm1')) -DisableNameChecking -ErrorAction Stop}
    }
    $script:newZip={
        param([Collections.IDictionary]$Entries)
        $path=[IO.Path]::Combine($TestDrive,'z-'+[guid]::NewGuid().ToString('N')+'.zip')
        $zip=[IO.Compression.ZipFile]::Open($path,[IO.Compression.ZipArchiveMode]::Create)
        try{
            foreach($entry in $Entries.GetEnumerator()){
                $stream=$zip.CreateEntry($entry.Key).Open()
                try{if($entry.Value -is [byte[]]){$bytes=$entry.Value}else{$bytes=[Text.Encoding]::UTF8.GetBytes([string]$entry.Value)};$stream.Write($bytes,0,$bytes.Length)}finally{$stream.Dispose()}
            }
        }finally{$zip.Dispose()}
        $path
    }
    $script:withEntry={
        param([string]$Zip,[string]$Name,[scriptblock]$Action)
        $archive=[IO.Compression.ZipFile]::OpenRead($Zip)
        try{& $Action $archive.GetEntry($Name)}finally{$archive.Dispose()}
    }
}

Describe 'Get-QuietGalleryVersion' {
    It 'splits <Version> into <Base> and <Label>' -ForEach @(
        @{Version='1.2.3';Base='1.2.3';Label=''}
        @{Version='10.0.0-preview00000042a0001';Base='10.0.0';Label='preview00000042a0001'}
        @{Version='1.2.3-rc-1';Base='1.2.3';Label='rc-1'}
    ) {
        $info=Get-QuietGalleryVersion $Version
        $info.Version|Should -BeExactly $Version
        $info.BaseVersion|Should -BeExactly $Base
        $info.Prerelease|Should -BeExactly $Label
    }

    It 'rejects <Version>' -ForEach @(@{Version='1.2'},@{Version='1.2.3.4'},@{Version='1.2.3-rc.1'},@{Version='1.2.3-1rc'},@{Version='1.2.3+build'},@{Version='v1.2.3'},@{Version=''},@{Version='2.3.4-'},@{Version='2.3.4-preview/other'}) {
        {Get-QuietGalleryVersion $Version}|Should -Throw -ExpectedMessage 'GalleryReleaseVersionMismatch'
    }
}

Describe 'New-QuietGalleryPreviewVersion' {
    It 'pads the run number and attempt so previews sort lexically' {
        New-QuietGalleryPreviewVersion '1.2.3' '42' '2'|Should -BeExactly '1.2.3-preview00000042a0002'
        New-QuietGalleryPreviewVersion '1.2.3' '99999999' '9999'|Should -BeExactly '1.2.3-preview99999999a9999'
        New-QuietGalleryPreviewVersion '1.2.3' '1'|Should -BeExactly '1.2.3-preview00000001a0001'
        (New-QuietGalleryPreviewVersion '1.2.3' '9' '1') -lt (New-QuietGalleryPreviewVersion '1.2.3' '10' '1')|Should -BeTrue
    }

    It 'rejects a prerelease base version' {
        {New-QuietGalleryPreviewVersion '1.2.3-rc' '1'}|Should -Throw -ExpectedMessage 'GalleryPreviewBaseVersionInvalid'
    }

    It 'rejects the run number <Number>' -ForEach @(@{Number='0'},@{Number='100000000'},@{Number='-1'},@{Number='+1'},@{Number=' 1'},@{Number='1e3'},@{Number=''},@{Number='١'}) {
        {New-QuietGalleryPreviewVersion '1.2.3' $Number}|Should -Throw -ExpectedMessage 'GalleryPreviewCounterInvalid'
    }

    It 'rejects the attempt <Attempt>' -ForEach @(@{Attempt='0'},@{Attempt='10000'},@{Attempt='x'}) {
        {New-QuietGalleryPreviewVersion '1.2.3' '1' $Attempt}|Should -Throw -ExpectedMessage 'GalleryPreviewAttemptInvalid'
    }
}

Describe 'Get-QuietGalleryModuleVersion' {
    It 'appends the prerelease label when one is declared' {
        Get-QuietGalleryModuleVersion @{ModuleVersion='1.2.3'}|Should -BeExactly '1.2.3'
        Get-QuietGalleryModuleVersion @{ModuleVersion='1.2.3';PrivateData=@{PSData=@{Prerelease='preview1'}}}|Should -BeExactly '1.2.3-preview1'
        Get-QuietGalleryModuleVersion @{ModuleVersion='2.3.4';PrivateData=@{PSData=@{Prerelease='preview'}}}|Should -BeExactly '2.3.4-preview'
        Get-QuietGalleryModuleVersion @{ModuleVersion='2.3.4';PrivateData=@{PSData=@{Prerelease='beta2'}}}|Should -BeExactly '2.3.4-beta2'
        Get-QuietGalleryModuleVersion @{ModuleVersion='1.2.3';PrivateData=@{PSData=@{Prerelease=''}}}|Should -BeExactly '1.2.3'
        Get-QuietGalleryModuleVersion @{ModuleVersion='1.2.3';PrivateData=@{QuietCli=@{}}}|Should -BeExactly '1.2.3'
    }

    It 'rejects <Case>' -ForEach @(
        @{Case='a four-part version';Manifest=@{ModuleVersion='1.2.3.4'}}
        @{Case='a missing version';Manifest=@{}}
        @{Case='a dotted label';Manifest=@{ModuleVersion='1.2.3';PrivateData=@{PSData=@{Prerelease='rc.1'}}}}
    ) {
        {Get-QuietGalleryModuleVersion $Manifest}|Should -Throw -ExpectedMessage 'GalleryReleaseVersionMismatch'
    }
}

Describe 'Read-QuietGalleryManifest' {
    It 'reads a literal manifest from an archive entry' {
        $zip=& $script:newZip ([ordered]@{'M.psd1'="@{ RootModule = 'M.psm1'; ModuleVersion = '1.0.0'; RequiredModules = @('Core') }"})
        $manifest=& $script:withEntry $zip 'M.psd1' {param($e) Read-QuietGalleryManifest $e}
        $manifest.RootModule|Should -BeExactly 'M.psm1'
        $manifest.RequiredModules|Should -Be @('Core')
    }

    It 'rejects <Case>' -ForEach @(
        @{Case='executable code';Text="Remove-Item x; @{ RootModule = 'M.psm1' }"}
        @{Case='a computed value';Text="@{ RootModule = (Get-Date) }"}
        @{Case='an array';Text="@(1)"}
        @{Case='invalid syntax';Text="@{ RootModule = "}
        @{Case='a manifest over 64 KiB';Text=("@{ RootModule = 'M.psm1' }`n#"+('x'*65536))}
    ) {
        $zip=& $script:newZip ([ordered]@{'M.psd1'=$Text})
        {& $script:withEntry $zip 'M.psd1' {param($e) Read-QuietGalleryManifest $e}}|Should -Throw -ExpectedMessage 'GalleryModuleManifestInvalid'
    }

    It 'rejects a missing entry' {
        {Read-QuietGalleryManifest $null}|Should -Throw -ExpectedMessage 'GalleryModuleManifestInvalid'
    }
}

Describe 'Read-QuietGalleryXml' {
    It 'reads a bounded package document' {
        $zip=& $script:newZip ([ordered]@{'M.nuspec'='<package><metadata><id>M</id></metadata></package>'})
        $xml=& $script:withEntry $zip 'M.nuspec' {param($e) Read-QuietGalleryXml $e}
        $xml|Should -BeOfType [Xml.XmlDocument]
        $xml.package.metadata.id|Should -BeExactly 'M'
    }

    It 'refuses a DTD and malformed XML' -ForEach @(@{Text='<!DOCTYPE p [<!ENTITY x SYSTEM "file:///etc/passwd">]><p>&x;</p>'},@{Text='<p>'}) {
        $zip=& $script:newZip ([ordered]@{'M.nuspec'=$Text})
        {& $script:withEntry $zip 'M.nuspec' {param($e) Read-QuietGalleryXml $e}}|Should -Throw -ExpectedMessage 'GalleryNuspecUnsafeXml'
    }

    It 'refuses a document over 64 KiB' {
        $zip=& $script:newZip ([ordered]@{'M.nuspec'=('<p>'+('x'*65536)+'</p>')})
        {& $script:withEntry $zip 'M.nuspec' {param($e) Read-QuietGalleryXml $e}}|Should -Throw -ExpectedMessage 'GalleryNuspecTooLarge'
    }
}

Describe 'Get-QuietGalleryModuleIdentity and Copy-QuietGalleryCoreModule' {
    BeforeEach {
        $source=[IO.Path]::Combine($TestDrive,'src-'+[guid]::NewGuid().ToString('N'))
        $null=New-QuietTestFile ([IO.Path]::Combine($source,'Sample.Core.psm1')) 'function Get-Sample { 1 }'
        $null=New-QuietTestFile ([IO.Path]::Combine($source,'Sample.Core.psd1')) "@{ RootModule = 'Sample.Core.psm1'; ModuleVersion = '1.2.3'; GUID = 'aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee' }"
        $null=New-QuietTestFile ([IO.Path]::Combine($source,'lib','engine','QuietCli.Engine.dll')) 'binary'
        $staging=[IO.Path]::Combine($TestDrive,'stage-'+[guid]::NewGuid().ToString('N'))
    }

    It 'requires the sibling manifest of the module' {
        (Get-QuietGalleryModuleIdentity ([IO.Path]::Combine($source,'Sample.Core.psm1'))).GUID|Should -BeExactly 'aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee'
        Remove-Item -LiteralPath ([IO.Path]::Combine($source,'Sample.Core.psd1'))
        {Get-QuietGalleryModuleIdentity ([IO.Path]::Combine($source,'Sample.Core.psm1'))}|Should -Throw -ExpectedMessage 'ModulePackageManifestRequired'
    }

    It 'copies the module tree into a staging directory named after the package' {
        $target=[IO.Path]::Combine($staging,'Sample.Core')
        Copy-QuietGalleryCoreModule -SourceDirectory $source -ModuleDirectory $target
        [IO.File]::ReadAllText([IO.Path]::Combine($target,'lib','engine','QuietCli.Engine.dll'))|Should -BeExactly 'binary'
        [IO.File]::ReadAllBytes([IO.Path]::Combine($target,'Sample.Core.psd1'))|Should -Be ([IO.File]::ReadAllBytes([IO.Path]::Combine($source,'Sample.Core.psd1')))
    }

    It 'rejects <Case>' -ForEach @(
        @{Case='a staging directory of another name';Error='GalleryStagingNameInvalid';Setup={$script:target=[IO.Path]::Combine($staging,'QuietCli')}}
        @{Case='an existing staging directory';Error='GalleryStagingAlreadyExists';Setup={$script:target=[IO.Path]::Combine($staging,'Sample.Core');[void][IO.Directory]::CreateDirectory($script:target)}}
        @{Case='two root modules';Error='GallerySourceRootModuleInvalid';Setup={$null=New-QuietTestFile ([IO.Path]::Combine($source,'Other.psm1')) '';$script:target=[IO.Path]::Combine($staging,'Sample.Core')}}
    ) {
        & $Setup
        {Copy-QuietGalleryCoreModule -SourceDirectory $source -ModuleDirectory $script:target}|Should -Throw -ExpectedMessage $Error
    }
}

Describe 'Set-QuietGalleryStagedPrerelease' {
    BeforeEach {
        $directory=[IO.Path]::Combine($TestDrive,'staged-'+[guid]::NewGuid().ToString('N'))
        $null=New-QuietTestFile ([IO.Path]::Combine($directory,'Sample.psm1')) ''
        $manifest=[IO.Path]::Combine($directory,'Sample.psd1')
        New-ModuleManifest -Path $manifest -RootModule 'Sample.psm1' -ModuleVersion '1.2.3' -Guid 'aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee'
    }

    It 'sets only the prerelease label, in UTF-8 with LF line endings' {
        Set-QuietGalleryStagedPrerelease -Path $manifest -Prerelease 'preview00000001a0001'
        $data=Import-PowerShellDataFile -LiteralPath $manifest
        Get-QuietGalleryModuleVersion $data|Should -BeExactly '1.2.3-preview00000001a0001'
        $data.GUID|Should -BeExactly 'aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee'
        [IO.File]::ReadAllText($manifest)|Should -Not -Match "`r"
    }

    It 'rejects the label <Label> before touching the manifest' -ForEach @(@{Label='rc.1'},@{Label='1rc'},@{Label='rc-1'},@{Label=''},@{Label='rc+b'}) {
        $before=[IO.File]::ReadAllText($manifest)
        {Set-QuietGalleryStagedPrerelease -Path $manifest -Prerelease $Label}|Should -Throw -ExpectedMessage 'GalleryPreviewLabelInvalid'
        [IO.File]::ReadAllText($manifest)|Should -BeExactly $before
    }
}

Describe 'Get-QuietGalleryRemoteIdentity' {
    BeforeEach {
        Mock Get-QuietGalleryReleaseTargets -ModuleName Gallery {@([pscustomobject]@{Module='FrenchExDev2.QuietCli.Core.PoSh'})}
    }

    It 'refuses a module that is not a publication target before any request' {
        {Get-QuietGalleryRemoteIdentity -Module 'FrenchExDev2.QuietCli.Vagrant.PoSh' -Version '1.0.0'}|Should -Throw -ExpectedMessage 'InvalidGalleryRemoteIdentity'
        {Get-QuietGalleryRemoteIdentity -Module "FrenchExDev2.QuietCli.Core.PoSh',Version='1" -Version '1.0.0'}|Should -Throw -ExpectedMessage 'InvalidGalleryRemoteIdentity'
    }

    It 'refuses an invalid version before any request' {
        {Get-QuietGalleryRemoteIdentity -Module 'FrenchExDev2.QuietCli.Core.PoSh' -Version "1.0.0')"}|Should -Throw -ExpectedMessage 'GalleryReleaseVersionMismatch'
    }
}

Describe 'Test-QuietGalleryPackageSet' {
    BeforeAll {
        $script:managed=(Get-ChildItem -LiteralPath (Split-Path (Get-Module Pester).Path) -Recurse -Filter 'Pester.dll' -File|Select-Object -First 1).FullName
        $script:coreGuid='aaaaaaaa-0000-0000-0000-000000000001'
        $script:gitGuid='aaaaaaaa-0000-0000-0000-000000000002'
        $script:newPackage={
            param([string]$Module,[string]$Version,[Collections.IDictionary]$Entries,$Plan,[string]$Directory)
            if(!$Directory){$Directory=[IO.Path]::Combine($TestDrive,'pkg-'+[guid]::NewGuid().ToString('N'))}
            [void][IO.Directory]::CreateDirectory($Directory)
            $zip=& $script:newZip $Entries
            $file="$Module.$Version.nupkg"
            Move-Item -LiteralPath $zip -Destination ([IO.Path]::Combine($Directory,$file))
            $document=[ordered]@{SchemaVersion=1;Version=$Version;BaseVersion=$Version.Split('-')[0];Module=$Module;Targets=@();Packages=@([ordered]@{Module=$Module;File=$file;SHA256=(Get-FileHash -LiteralPath ([IO.Path]::Combine($Directory,$file)) -Algorithm SHA256).Hash})}
            if($Plan){& $Plan $document}
            [IO.File]::WriteAllText([IO.Path]::Combine($Directory,'package-set.json'),($document|ConvertTo-Json -Depth 8))
            $Directory
        }
        $script:nuspec={
            param([string]$Id,[string]$Version,[string]$Dependencies='')
            "<?xml version=`"1.0`"?><package xmlns=`"http://schemas.microsoft.com/packaging/2011/08/nuspec.xsd`"><metadata><id>$Id</id><version>$Version</version><dependencies>$Dependencies</dependencies></metadata></package>"
        }
    }

    Context 'a business module package' {
        BeforeEach {
            $script:module='FrenchExDev2.QuietCli.Git.PoSh'
            $script:binary=[Text.Encoding]::UTF8.GetBytes('git engine')
            $script:receipt=[ordered]@{Project='src/Git/src/FrenchExDev2.QuietCli.Git.PoSh/engine/Git.Engine.csproj';Binaries=@([ordered]@{Path='Git.Engine.dll';Bytes=$script:binary.Length;SHA256=[Convert]::ToHexString([Security.Cryptography.SHA256]::HashData($script:binary))})}
            $script:entries=[ordered]@{
                "$($script:module).nuspec"=& $script:nuspec $script:module '2.0.0-preview3' '<dependency id="FrenchExDev2.QuietCli.Core.PoSh" version="[1.4.0, )" />'
                "$($script:module).psd1"="@{ RootModule = '$($script:module).psm1'; ModuleVersion = '2.0.0'; GUID = '$($script:gitGuid)'; RequiredModules = @(@{ModuleName='FrenchExDev2.QuietCli.Core.PoSh';ModuleVersion='1.4.0'}); PrivateData = @{ PSData = @{ Prerelease = 'preview3' } } }"
                "$($script:module).psm1"='function Get-Git {}'
                'lib/Git.Engine.dll'=$script:binary
            }
            $script:target=[pscustomobject]@{Component='Git';Module=$script:module;Project=$script:module;Dependencies=@(@{ModuleName='FrenchExDev2.QuietCli.Core.PoSh';ModuleVersion='1.4.0'});Manifest=@{GUID=$script:gitGuid;PrivateData=@{QuietCli=@{BuildProjects=@()}}}}
            Mock Select-QuietGalleryReleaseTargets -ModuleName Gallery {@($script:target)}
            Mock Get-QuietRuntimeTargets -ModuleName Gallery {throw 'not a Core package'}
        }

        It 'accepts a package whose identity, manifest and dependencies match the plan' {
            $directory=& $script:newPackage $script:module '2.0.0-preview3' $script:entries
            $plan=Test-QuietGalleryPackageSet -PackageDirectory $directory -Version '2.0.0-preview3'
            $plan.Packages[0].Module|Should -BeExactly $script:module
            Should -Invoke Select-QuietGalleryReleaseTargets -ModuleName Gallery -Exactly 1 -ParameterFilter {$Module -ceq 'FrenchExDev2.QuietCli.Git.PoSh'}
            Should -Invoke Get-QuietRuntimeTargets -ModuleName Gallery -Exactly 0
        }

        It 'checks every declared build output against its receipt' {
            $script:target.Manifest.PrivateData.QuietCli.BuildProjects=@(@{Project='engine/Git.Engine.csproj';Outputs=@{net10='lib'}})
            $script:entries['lib/build-manifest.json']=$script:receipt|ConvertTo-Json -Depth 5
            Test-QuietGalleryPackageSet -PackageDirectory (& $script:newPackage $script:module '2.0.0-preview3' $script:entries)|Should -Not -BeNullOrEmpty
            $script:receipt.Binaries[0].SHA256='0'*64
            $script:entries['lib/build-manifest.json']=$script:receipt|ConvertTo-Json -Depth 5
            {Test-QuietGalleryPackageSet -PackageDirectory (& $script:newPackage $script:module '2.0.0-preview3' $script:entries)}|Should -Throw -ExpectedMessage 'GalleryBusinessBinaryIntegrityFailed'
        }

        It 'rejects a build output <Case>' -ForEach @(
            @{Case='without receipt';Error='GalleryBusinessBuildManifestMissing';Edit={}}
            @{Case='built from another project';Error='GalleryBusinessBuildManifestInvalid';Edit={$script:receipt.Project='src/Other/x.csproj';$script:entries['lib/build-manifest.json']=$script:receipt|ConvertTo-Json -Depth 5}}
            @{Case='with an escaping binary path';Error='GalleryBusinessBinaryPathInvalid';Edit={$script:receipt.Binaries[0].Path='../x.dll';$script:entries['lib/build-manifest.json']=$script:receipt|ConvertTo-Json -Depth 5}}
            @{Case='whose binary size differs';Error='GalleryBusinessBinaryMissing';Edit={$script:receipt.Binaries[0].Bytes=1;$script:entries['lib/build-manifest.json']=$script:receipt|ConvertTo-Json -Depth 5}}
        ) {
            $script:target.Manifest.PrivateData.QuietCli.BuildProjects=@(@{Project='engine/Git.Engine.csproj';Outputs=@{net10='lib'}})
            & $Edit
            {Test-QuietGalleryPackageSet -PackageDirectory (& $script:newPackage $script:module '2.0.0-preview3' $script:entries)}|Should -Throw -ExpectedMessage $Error
        }

        It 'rejects <Case>' -ForEach @(
            @{Case='another requested version';Error='GalleryReleaseVersionMismatch';Version='2.0.0';Edit={}}
            @{Case='an inconsistent base version';Error='GalleryReleaseVersionMismatch';Plan={param($d) $d.BaseVersion='2.0.1'};Edit={}}
            @{Case='another plan schema';Error='GalleryReleaseVersionMismatch';Plan={param($d) $d.SchemaVersion=2};Edit={}}
            @{Case='a runtime target on a business package';Error='GalleryTargetSetIncomplete';Plan={param($d) $d.Targets=@(@{Rid='win-x64'})};Edit={}}
            @{Case='a tampered package';Error='GalleryPackageIntegrityFailed';Plan={param($d) $d.Packages[0].SHA256='0'*64};Edit={}}
            @{Case='a file name of another version';Error='GalleryPackageIdentityInvalid';Plan={param($d) $d.Packages[0].File='x.nupkg'};Edit={}}
            @{Case='another module';Error='GalleryPackageIdentityInvalid';Plan={param($d) $d.Packages[0].Module='Other'};Edit={}}
            @{Case='two packages';Error='GalleryPackageSetInvalid';Plan={param($d) $d.Packages=@($d.Packages[0],$d.Packages[0])};Edit={}}
            @{Case='a missing nuspec';Error='GalleryNuspecMissing';Edit={$script:entries.Remove("$($script:module).nuspec")}}
            @{Case='a nuspec of another version';Error='GalleryNuspecIdentityMismatch';Edit={$script:entries["$($script:module).nuspec"]=& $script:nuspec $script:module '2.0.0' ''}}
            @{Case='a nuspec with a DTD';Error='GalleryNuspecUnsafeXml';Edit={$script:entries["$($script:module).nuspec"]='<!DOCTYPE p [<!ENTITY x "y">]><p>&x;</p>'}}
            @{Case='a manifest of another GUID';Error='GalleryModuleIdentityMismatch';Edit={$script:entries["$($script:module).psd1"]=$script:entries["$($script:module).psd1"].Replace($script:gitGuid,$script:coreGuid)}}
            @{Case='a manifest without the prerelease label';Error='GalleryModuleIdentityMismatch';Edit={$script:entries["$($script:module).psd1"]=$script:entries["$($script:module).psd1"].Replace("Prerelease = 'preview3'","Prerelease = ''")}}
            @{Case='a missing root module';Error='GalleryModuleIdentityMismatch';Edit={$script:entries.Remove("$($script:module).psm1")}}
            @{Case='a short QuietCli alias manifest';Error='GalleryModuleIdentityMismatch';Edit={$script:entries['QuietCli.psd1']='@{}'}}
            @{Case='a missing dependency';Error='GalleryDependencyMismatch';Edit={$script:entries["$($script:module).nuspec"]=& $script:nuspec $script:module '2.0.0-preview3' ''}}
            @{Case='a dependency of another minimum';Error='GalleryDependencyMismatch';Edit={$script:entries["$($script:module).nuspec"]=& $script:nuspec $script:module '2.0.0-preview3' '<dependency id="FrenchExDev2.QuietCli.Core.PoSh" version="[1.3.0, )" />'}}
            @{Case='an embedded dependency of another minimum';Error='GalleryDependencyMismatch';Edit={$script:entries["$($script:module).psd1"]=$script:entries["$($script:module).psd1"].Replace("ModuleVersion='1.4.0'","ModuleVersion='1.3.0'")}}
            @{Case='a development directory';Error='GalleryPackageContainsDevelopmentFiles';Edit={$script:entries['src/engine/Program.cs']=''}}
            @{Case='a parent path entry';Error='GalleryPackageUnsafeEntry';Edit={$script:entries['../escape.txt']=''}}
            @{Case='a duplicate entry in another case';Error='GalleryPackageUnsafeEntry';Edit={$copy=[Collections.Specialized.OrderedDictionary]::new([StringComparer]::Ordinal);foreach($e in $script:entries.GetEnumerator()){$copy[$e.Key]=$e.Value};$copy['LIB/git.engine.dll']='';$script:entries=$copy}}
        ) {
            if(!$Version){$Version='2.0.0-preview3'}
            & $Edit
            {Test-QuietGalleryPackageSet -PackageDirectory (& $script:newPackage $script:module '2.0.0-preview3' $script:entries $Plan) -Version $Version}|Should -Throw -ExpectedMessage $Error
        }

        It 'accepts the exact minimum as a dependency range' {
            $script:entries["$($script:module).nuspec"]=& $script:nuspec $script:module '2.0.0-preview3' '<dependency id="FrenchExDev2.QuietCli.Core.PoSh" version="1.4.0" />'
            Test-QuietGalleryPackageSet -PackageDirectory (& $script:newPackage $script:module '2.0.0-preview3' $script:entries)|Should -Not -BeNullOrEmpty
        }

        It 'rejects a pinned or bounded declared dependency' {
            $script:target.Dependencies=@(@{ModuleName='FrenchExDev2.QuietCli.Core.PoSh';ModuleVersion='1.4.0';MaximumVersion='2.0.0'})
            {Test-QuietGalleryPackageSet -PackageDirectory (& $script:newPackage $script:module '2.0.0-preview3' $script:entries)}|Should -Throw -ExpectedMessage 'GalleryDependencyFormatUnsupported'
        }

        It 'requires exactly one selected publication target and one nupkg' {
            Mock Select-QuietGalleryReleaseTargets -ModuleName Gallery {@()}
            {Test-QuietGalleryPackageSet -PackageDirectory (& $script:newPackage $script:module '2.0.0-preview3' $script:entries)}|Should -Throw -ExpectedMessage 'GallerySinglePackageRequired'
            Mock Select-QuietGalleryReleaseTargets -ModuleName Gallery {@($script:target)}
            $directory=& $script:newPackage $script:module '2.0.0-preview3' $script:entries
            $null=New-QuietTestFile ([IO.Path]::Combine($directory,'extra.nupkg')) ''
            {Test-QuietGalleryPackageSet -PackageDirectory $directory}|Should -Throw -ExpectedMessage 'GalleryPackageSetInvalid'
        }
    }

    Context 'the Core package' {
        BeforeEach {
            $script:module='FrenchExDev2.QuietCli.Core.PoSh'
            $script:targets=@([pscustomobject]@{Rid='win-x64';Apphost='quietcli-engine.exe';Pty=$false},[pscustomobject]@{Rid='linux-x64';Apphost='quietcli-engine';Pty=$true})
            $script:entries=[ordered]@{
                "$($script:module).nuspec"=& $script:nuspec $script:module '1.4.0'
                "$($script:module).psd1"="@{ RootModule = '$($script:module).psm1'; ModuleVersion = '1.4.0'; GUID = '$($script:coreGuid)' }"
                "$($script:module).psm1"=''
                'resources/transport/linux-x64/quietcli-pty'='pty'
                'resources/runtime/runtimes/win-x64/native/e_sqlite3.dll'='sqlite'
                'resources/runtime/runtimes/linux-x64/native/libe_sqlite3.so'='sqlite'
            }
            foreach($slot in 'lib/inprocess/','lib/engine/'){foreach($file in 'QuietCli.Engine.dll','QuietCli.Engine.runtimeconfig.json','protocol.json','build-manifest.json'){$script:entries[$slot+$file]='x'}}
            foreach($target in $script:targets){foreach($file in 'QuietCli.Engine.dll',$target.Apphost,'build-manifest.json'){$script:entries["lib/engine/$($target.Rid)/$file"]='x'}}
            $script:target=[pscustomobject]@{Component='Core';Module=$script:module;Project=$script:module;Dependencies=@();Manifest=@{GUID=$script:coreGuid;PrivateData=@{QuietCli=@{}}}}
            Mock Select-QuietGalleryReleaseTargets -ModuleName Gallery {@($script:target)}
            Mock Get-QuietRuntimeTargets -ModuleName Gallery {$script:targets}
            $script:plan={param($d) $d.Targets=@($script:targets|ForEach-Object {[ordered]@{Rid=$_.Rid;Apphost=$_.Apphost;Pty=$_.Pty}})}
        }

        It 'accepts every engine, runtime, SQLite and PTY payload of the required targets' {
            $plan=Test-QuietGalleryPackageSet -PackageDirectory (& $script:newPackage $script:module '1.4.0' $script:entries $script:plan) -Version '1.4.0'
            $plan.Targets|Should -HaveCount 2
        }

        It 'selects Core when the plan names no module' {
            $directory=& $script:newPackage $script:module '1.4.0' $script:entries {param($d) & $script:plan $d;$d.Remove('Module')}
            $null=Test-QuietGalleryPackageSet -PackageDirectory $directory
            Should -Invoke Select-QuietGalleryReleaseTargets -ModuleName Gallery -Exactly 1 -ParameterFilter {$Module -ceq 'Core'}
        }

        It 'rejects <Case>' -ForEach @(
            @{Case='a missing integrated engine file';Error='GalleryIntegratedEngineMissing: lib/inprocess/protocol.json';Edit={$script:entries.Remove('lib/inprocess/protocol.json')}}
            @{Case='a missing apphost';Error='GalleryRuntimeMissing: linux-x64/quietcli-engine';Edit={$script:entries.Remove('lib/engine/linux-x64/quietcli-engine')}}
            @{Case='a missing native SQLite library';Error='GallerySqliteMissing';Edit={$script:entries.Remove('resources/runtime/runtimes/win-x64/native/e_sqlite3.dll')}}
            @{Case='a missing PTY bridge';Error='GalleryPtyMissing';Edit={$script:entries.Remove('resources/transport/linux-x64/quietcli-pty')}}
            @{Case='a Core dependency';Error='GalleryDependencyMismatch';Edit={$script:entries["$($script:module).nuspec"]=& $script:nuspec $script:module '1.4.0' '<dependency id="Other" version="1.0.0" />'}}
            @{Case='a target missing from the plan';Error='GalleryTargetSetIncomplete';Plan={param($d) $d.Targets=@(@{Rid='win-x64';Apphost='quietcli-engine.exe';Pty=$false})}}
            @{Case='a target with another apphost';Error='GalleryTargetSetInvalid';Plan={param($d) & $script:plan $d;$d.Targets[0].Apphost='other.exe'}}
            @{Case='a target with another PTY policy';Error='GalleryTargetSetInvalid';Plan={param($d) & $script:plan $d;$d.Targets[1].Pty=$false}}
        ) {
            if($Edit){& $Edit}
            $planEdit=if($Plan){$Plan}else{$script:plan}
            {Test-QuietGalleryPackageSet -PackageDirectory (& $script:newPackage $script:module '1.4.0' $script:entries $planEdit)}|Should -Throw -ExpectedMessage $Error
        }

        It 'requires ReadyToRun receipts and images when the plan declares ReadyToRun' {
            $readyPlan={param($d) & $script:plan $d;$d.ReadyToRun=$true}
            foreach($target in $script:targets){foreach($slot in 'inprocess','engine'){
                $script:entries["lib/$slot/$($target.Rid)/build-manifest.json"]=@{ReadyToRun=$true;RuntimeIdentifier=$target.Rid;Configuration='Release'}|ConvertTo-Json
                $script:entries["lib/$slot/$($target.Rid)/QuietCli.Engine.dll"]=[IO.File]::ReadAllBytes($script:managed)
            }}
            {Test-QuietGalleryPackageSet -PackageDirectory (& $script:newPackage $script:module '1.4.0' $script:entries $readyPlan)}|Should -Throw -ExpectedMessage 'GalleryReadyToRunHeaderMissing' -Because 'an IL-only assembly has no ReadyToRun header'
            $script:entries['lib/inprocess/win-x64/build-manifest.json']=@{ReadyToRun=$true;RuntimeIdentifier='win-x64';Configuration='Debug'}|ConvertTo-Json
            {Test-QuietGalleryPackageSet -PackageDirectory (& $script:newPackage $script:module '1.4.0' $script:entries $readyPlan)}|Should -Throw -ExpectedMessage 'GalleryReadyToRunTargetMismatch'
            $script:entries.Remove('lib/inprocess/win-x64/build-manifest.json')
            {Test-QuietGalleryPackageSet -PackageDirectory (& $script:newPackage $script:module '1.4.0' $script:entries $readyPlan)}|Should -Throw -ExpectedMessage 'GalleryReadyToRunManifestMissing'
        }
    }

    It 'rejects a plan over 1 MiB before parsing it' {
        $directory=[IO.Path]::Combine($TestDrive,'large-'+[guid]::NewGuid().ToString('N'))
        $null=New-QuietTestFile ([IO.Path]::Combine($directory,'package-set.json')) ('{}'+(' '*1MB))
        {Test-QuietGalleryPackageSet -PackageDirectory $directory}|Should -Throw -ExpectedMessage 'GalleryPlanTooLarge'
    }
}
