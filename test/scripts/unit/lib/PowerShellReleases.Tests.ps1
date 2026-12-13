#requires -Version 7.6
BeforeAll {
    Import-Module ([IO.Path]::Combine($PSScriptRoot,'..','..','support','TestWorkspace.psm1')) -DisableNameChecking -ErrorAction Stop
    $script:module=Import-QuietTestLibrary -Name 'PowerShellReleases'
    $script:sha='0123456789abcdef'*4
    $script:download='https://github.com/PowerShell/PowerShell/releases/download'
    $script:json={param($Value,[int]$Status=200) [pscustomobject]@{Status=$Status;Bytes=[Text.Encoding]::UTF8.GetBytes((ConvertTo-Json -InputObject $Value -Depth 10));Length=$null}}
    $script:apkIndex={
        param([string]$Text,[string]$EntryName='APKINDEX')
        $memory=[IO.MemoryStream]::new()
        $gzip=[IO.Compression.GZipStream]::new($memory,[IO.Compression.CompressionLevel]::Optimal,$true)
        $tar=[Formats.Tar.TarWriter]::new($gzip,[Formats.Tar.TarEntryFormat]::Ustar,$true)
        foreach($entry in @(@{Name='DESCRIPTION';Text='index'},@{Name=$EntryName;Text=$Text})){
            $item=[Formats.Tar.UstarTarEntry]::new([Formats.Tar.TarEntryType]::RegularFile,$entry.Name)
            $item.DataStream=[IO.MemoryStream]::new([Text.Encoding]::UTF8.GetBytes($entry.Text))
            $tar.WriteEntry($item)
        }
        $tar.Dispose();$gzip.Dispose()
        [pscustomobject]@{Status=200;Bytes=$memory.ToArray();Length=$memory.Length}
    }
    $script:index="C:Q1aaa=`nP:bash`nV:5.2.37-r0`n`nC:Q1bbb=`nP:powershell`nV:7.6.9-r0`nD:icu-libs so:libc.musl-x86_64.so.1`n`n"
    $script:alpine={param([string]$Architecture) "https://dl-cdn.alpinelinux.org/alpine/v3.24/community/$Architecture"}
    $script:stableAsset={param([string]$Name) @{name=$Name;digest="sha256:$($script:sha)";browser_download_url="$($script:download)/v7.6.9/$Name"}}
    $script:stableNames=@('PowerShell-7.6.9-win-x64.zip','PowerShell-7.6.9-win-arm64.zip','powershell-7.6.9-linux-x64.tar.gz','powershell-7.6.9-linux-arm64.tar.gz','powershell-7.6.9-linux-musl-x64.tar.gz','powershell-7.6.9-linux-musl-arm64.tar.gz')
    $script:newResponses={
        $responses=@{}
        $responses['GET https://raw.githubusercontent.com/PowerShell/PowerShell/master/tools/metadata.json']=& $script:json @{StableReleaseTag='v7.6.9';NextReleaseTag='v7.7.0-preview.9'}
        $responses['GET https://api.github.com/repos/PowerShell/PowerShell/releases/latest']=& $script:json @{draft=$false;prerelease=$false;tag_name='v7.6.9';published_at='2026-10-01T00:00:00Z';html_url='https://github.com/PowerShell/PowerShell/releases/tag/v7.6.9';assets=@($script:stableNames|Select-Object -First 5|ForEach-Object {& $script:stableAsset $_})}
        $responses['GET https://raw.githubusercontent.com/PowerShell/PowerShell/v7.6.9/global.json']=& $script:json @{sdk=@{version='10.0.100'}}
        $responses['GET https://api.github.com/repos/PowerShell/PowerShell/releases?per_page=50']=& $script:json @(
            @{draft=$false;prerelease=$true;tag_name='v7.7.0-preview.1'}
            @{draft=$false;prerelease=$true;tag_name='v7.7.0-preview.2'}
            @{draft=$true;prerelease=$true;tag_name='v7.7.0-preview.3'}
            @{draft=$false;prerelease=$true;tag_name='v7.6.0-rc.1'}
            @{draft=$false;prerelease=$false;tag_name='v7.6.9'}
        )
        $responses['GET https://api.github.com/repos/PowerShell/PowerShell/releases/tags/v7.7.0-preview.2']=& $script:json @{draft=$false;prerelease=$true;tag_name='v7.7.0-preview.2';assets=@(
            foreach($rid in 'win-x64','win-arm64'){@{name="PowerShell-7.7.0-preview.2-$rid.zip";digest="sha256:$($script:sha)";browser_download_url="$($script:download)/v7.7.0-preview.2/PowerShell-7.7.0-preview.2-$rid.zip"}}
        )}
        $responses['GET https://raw.githubusercontent.com/PowerShell/PowerShell/v7.7.0-preview.2/global.json']=& $script:json @{sdk=@{version='11.0.100-preview.1'}}
        foreach($architecture in 'x86_64','aarch64'){$responses['GET '+(& $script:alpine $architecture)+'/APKINDEX.tar.gz']=& $script:apkIndex $script:index}
        $responses
    }
    $script:availability={
        $assets=@(foreach($name in $script:stableNames|Select-Object -First 4){[pscustomobject]@{Name=$name;Available=$true;Status=200;SHA256=$script:sha;Url="$($script:download)/v7.6.9/$name"}})
        [pscustomobject]@{
            Stable='7.6.9';RuntimeMajor=10;Assets=$assets
            Alpine=@([pscustomobject]@{Architecture='x86_64';Version='7.6.9-r0';Available=$true},[pscustomobject]@{Architecture='aarch64';Version='7.6.9-r0';Available=$true})
            AutomationPackage=@{Version='7.6.9';Available=$true;Status=200}
            NextPreview=@{Version='7.7.0-preview.2';RuntimeMajor=11;Available=$true;Release=[pscustomobject]@{assets=@(
                foreach($rid in 'win-x64','win-arm64'){[pscustomobject]@{name="PowerShell-7.7.0-preview.2-$rid.zip";digest="sha256:$($script:sha)";browser_download_url="$($script:download)/v7.7.0-preview.2/PowerShell-7.7.0-preview.2-$rid.zip"}}
            )}}
        }
    }
    $script:imageLock={
        [pscustomobject]@{
            SchemaVersion=1;AlpineRuntime='10.0.5';AlpinePowerShellPackage='7.6.8-r0';Unrelated='kept'
            Platforms=@([pscustomobject]@{Rid='linux-x64';PowerShell='7.6.8';PowerShell_SHA256='old';Sdk='10.0.100'},[pscustomobject]@{Rid='linux-arm64';PowerShell='7.6.8';PowerShell_SHA256='old';Sdk='10.0.100'},[pscustomobject]@{Rid='linux-musl-x64';Sdk='10.0.100'})
        }
    }
}

Describe 'PowerShell release HTTP boundary' {
    It 'refuses <Uri> before sending anything' -ForEach @(
        @{Uri='http://api.github.com/repos'}
        @{Uri='https://example.com/powershell.zip'}
        @{Uri='https://github.com.evil/x'}
        @{Uri='file:///C:/x'}
    ) {
        {& $script:module {param($value) Invoke-QuietPowerShellReleaseHttp $value} $Uri}|Should -Throw -ExpectedMessage 'PowerShellReleaseSourceUntrusted'
    }
}

Describe 'PowerShell release resolution' {
    BeforeEach {
        $script:responses=& $script:newResponses
        $script:requested=[Collections.Generic.List[string]]::new()
        Mock Invoke-QuietPowerShellReleaseHttp -ModuleName PowerShellReleases {
            $text=if($Uri -is [uri]){$Uri.OriginalString}else{[string]$Uri}
            # A double does not receive the GET default of the real signature.
            $verb=if($Method){$Method}else{'GET'}
            $key="$verb $text"
            $script:requested.Add($key)
            if($script:responses.ContainsKey($key)){return $script:responses[$key]}
            if($verb -ceq 'HEAD'){return [pscustomobject]@{Status=200;Bytes=[byte[]]@();Length=1}}
            throw "unexpected request $key"
        }
    }

    Context 'Get-QuietAlpinePowerShellPackage' {
        It 'reads the package version and probes its APK' {
            $package=Get-QuietAlpinePowerShellPackage -Architecture x86_64
            $package.Version|Should -BeExactly '7.6.9-r0'
            $package.Available|Should -BeTrue
            $package.Url|Should -BeExactly ((& $script:alpine 'x86_64')+'/powershell-7.6.9-r0.apk')
            $package.Dependencies|Should -BeExactly 'icu-libs so:libc.musl-x86_64.so.1'
            $script:requested|Should -Contain ('HEAD '+$package.Url)
        }

        It 'reports an unpublished APK as unavailable' {
            $script:responses['HEAD '+(& $script:alpine 'aarch64')+'/powershell-7.6.9-r0.apk']=[pscustomobject]@{Status=404;Bytes=[byte[]]@();Length=0}
            $package=Get-QuietAlpinePowerShellPackage -Architecture aarch64
            $package.Available|Should -BeFalse
            $package.Status|Should -Be 404
        }

        It 'rejects <Label>' -ForEach @(
            @{Label='an unavailable index';Response={[pscustomobject]@{Status=503;Bytes=[byte[]]@();Length=0}};Error='AlpinePackageIndexUnavailable: HTTP 503'}
            @{Label='an archive without index';Response={& $script:apkIndex $script:index 'OTHER'};Error='AlpinePackageIndexMissing'}
            @{Label='no PowerShell package';Response={& $script:apkIndex "P:bash`nV:1-r0`n`n"};Error='AlpinePowerShellPackageNotUnique'}
            @{Label='two PowerShell packages';Response={& $script:apkIndex ($script:index+$script:index)};Error='AlpinePowerShellPackageNotUnique'}
            @{Label='a version without release';Response={& $script:apkIndex "P:powershell`nV:7.6.9`n`n"};Error='AlpinePowerShellVersionInvalid'}
            @{Label='another major version';Response={& $script:apkIndex "P:powershell`nV:8.0.0-r0`n`n"};Error='AlpinePowerShellVersionInvalid'}
        ) {
            $script:responses['GET '+(& $script:alpine 'x86_64')+'/APKINDEX.tar.gz']=& $Response
            {Get-QuietAlpinePowerShellPackage -Architecture x86_64}|Should -Throw -ExpectedMessage $Error
        }

        It 'accepts only repository branches and native architectures' {
            {Get-QuietAlpinePowerShellPackage -Branch 'latest-stable' -Architecture x86_64}|Should -Throw
            {Get-QuietAlpinePowerShellPackage -Architecture armv7}|Should -Throw
            $script:requested.Count|Should -Be 0
        }
    }

    Context 'Get-QuietPowerShellReleaseResources' {
        It 'resolves stable assets, the next published preview and native packages' {
            $resources=Get-QuietPowerShellReleaseResources -Confirm:$false
            $resources.Stable|Should -BeExactly '7.6.9'
            $resources.RuntimeMajor|Should -Be 10
            @($resources.Assets|Where-Object Available).Count|Should -Be 5
            $missing=@($resources.Assets|Where-Object {!$_.Available})
            $missing.Name|Should -BeExactly 'powershell-7.6.9-linux-musl-arm64.tar.gz'
            $missing.Status|Should -BeExactly 'NotPublished'
            $resources.Assets[0].SHA256|Should -BeExactly $script:sha
            $resources.NextPreview.Version|Should -BeExactly '7.7.0-preview.2'
            $resources.NextPreview.RuntimeMajor|Should -Be 11
            $resources.NextPreview.Available|Should -BeTrue
            @($resources.Alpine.Architecture)|Should -Be @('x86_64','aarch64')
            $resources.AutomationPackage.Available|Should -BeTrue
            $script:requested|Should -Contain 'HEAD https://api.nuget.org/v3-flatcontainer/system.management.automation/7.6.9/system.management.automation.7.6.9.nupkg'
        }

        It 'falls back to the declared next tag and reports an unpublished preview' {
            $script:responses['GET https://api.github.com/repos/PowerShell/PowerShell/releases?per_page=50']=& $script:json @(@{draft=$false;prerelease=$false;tag_name='v7.6.9'})
            $script:responses['GET https://api.github.com/repos/PowerShell/PowerShell/releases/tags/v7.7.0-preview.9']=& $script:json @{message='Not Found'} 404
            $resources=Get-QuietPowerShellReleaseResources -Confirm:$false
            $resources.NextPreview.Version|Should -BeExactly '7.7.0-preview.9'
            $resources.NextPreview.Available|Should -BeFalse
            $resources.NextPreview.RuntimeMajor|Should -BeNullOrEmpty
        }

        It 'rejects <Label>' -ForEach @(
            @{Label='unavailable metadata';Key='GET https://raw.githubusercontent.com/PowerShell/PowerShell/master/tools/metadata.json';Value={& $script:json @{} 500};Error='PowerShellReleaseMetadataUnavailable'}
            @{Label='a latest release that is not the declared stable';Key='GET https://raw.githubusercontent.com/PowerShell/PowerShell/master/tools/metadata.json';Value={& $script:json @{StableReleaseTag='v7.6.8';NextReleaseTag='v7.7.0-preview.9'}};Error='PowerShellStableReleaseInvalid'}
            @{Label='a prerelease latest release';Key='GET https://api.github.com/repos/PowerShell/PowerShell/releases/latest';Value={& $script:json @{draft=$false;prerelease=$true;tag_name='v7.6.9';assets=@()}};Error='PowerShellStableReleaseInvalid'}
            @{Label='an unavailable SDK identity';Key='GET https://raw.githubusercontent.com/PowerShell/PowerShell/v7.6.9/global.json';Value={& $script:json @{} 404};Error='PowerShellReleaseSdkIdentityUnavailable'}
            @{Label='an asset digest in another format';Key='GET https://api.github.com/repos/PowerShell/PowerShell/releases/latest';Value={& $script:json @{draft=$false;prerelease=$false;tag_name='v7.6.9';assets=@(@{name='PowerShell-7.6.9-win-x64.zip';digest=('sha256:'+$script:sha.ToUpperInvariant());browser_download_url="$($script:download)/v7.6.9/PowerShell-7.6.9-win-x64.zip"})}};Error='PowerShellReleaseDigestInvalid'}
            @{Label='an asset from another location';Key='GET https://api.github.com/repos/PowerShell/PowerShell/releases/latest';Value={& $script:json @{draft=$false;prerelease=$false;tag_name='v7.6.9';assets=@(@{name='PowerShell-7.6.9-win-x64.zip';digest="sha256:$($script:sha)";browser_download_url='https://github.com/fork/PowerShell/releases/download/v7.6.9/PowerShell-7.6.9-win-x64.zip'})}};Error='PowerShellReleaseAssetUrlInvalid'}
            @{Label='an unavailable release listing';Key='GET https://api.github.com/repos/PowerShell/PowerShell/releases?per_page=50';Value={& $script:json @() 403};Error='PowerShellPreviewListingUnavailable'}
            @{Label='an unknown preview availability';Key='GET https://api.github.com/repos/PowerShell/PowerShell/releases/tags/v7.7.0-preview.2';Value={& $script:json @{} 500};Error='PowerShellNextPreviewAvailabilityUnknown'}
            @{Label='a preview release marked stable';Key='GET https://api.github.com/repos/PowerShell/PowerShell/releases/tags/v7.7.0-preview.2';Value={& $script:json @{draft=$false;prerelease=$false;tag_name='v7.7.0-preview.2';assets=@()}};Error='PowerShellNextPreviewReleaseInvalid'}
            @{Label='an unavailable preview SDK identity';Key='GET https://raw.githubusercontent.com/PowerShell/PowerShell/v7.7.0-preview.2/global.json';Value={& $script:json @{} 404};Error='PowerShellPreviewSdkIdentityUnavailable'}
            @{Label='an unavailable preview archive';Key='HEAD https://github.com/PowerShell/PowerShell/releases/download/v7.7.0-preview.2/PowerShell-7.7.0-preview.2-win-arm64.zip';Value={[pscustomobject]@{Status=404;Bytes=[byte[]]@();Length=0}};Error='PowerShellPreviewAssetUnavailable'}
        ) {
            $script:responses[$Key]=& $Value
            {Get-QuietPowerShellReleaseResources -Confirm:$false}|Should -Throw -ExpectedMessage $Error
        }

        It 'rejects a declared next tag that is not newer than stable' {
            $script:responses['GET https://api.github.com/repos/PowerShell/PowerShell/releases?per_page=50']=& $script:json @()
            $script:responses['GET https://raw.githubusercontent.com/PowerShell/PowerShell/master/tools/metadata.json']=& $script:json @{StableReleaseTag='v7.6.9';NextReleaseTag='v7.6.9-rc.1'}
            {Get-QuietPowerShellReleaseResources -Confirm:$false}|Should -Throw -ExpectedMessage 'PowerShellNextPreviewInvalid'
        }

        It 'sends no request under WhatIf' {
            Get-QuietPowerShellReleaseResources -WhatIf|Should -BeNullOrEmpty
            $script:requested.Count|Should -Be 0
        }
    }
}

Describe 'New-QuietPowerShellResourcePlan' {
    It 'locks GA hosts, the published preview and the matching Alpine package' {
        $plan=New-QuietPowerShellResourcePlan -Availability (& $script:availability) -ImageLock (& $script:imageLock)
        $plan.Stable|Should -BeExactly '7.6.9'
        $plan.PreviewAvailable|Should -BeTrue
        $plan.AlpineException|Should -BeFalse
        @($plan.HostLock.Hosts|ForEach-Object {$_.Channel+'/'+$_.Rid})|Should -Be @('stable/win-x64','stable/win-arm64','stable/linux-x64','stable/linux-arm64','preview/win-x64','preview/win-arm64')
        @($plan.HostLock.Hosts|ForEach-Object SHA256|Sort-Object -Unique)|Should -Be @($script:sha.ToUpperInvariant())
        $plan.HostLock.Preview.Version|Should -BeExactly '7.7.0-preview.2'
        $platforms=@($plan.ImageLock.Platforms)
        $platforms[0].PowerShell|Should -BeExactly '7.6.9'
        $platforms[1].PowerShell_SHA256|Should -BeExactly $script:sha
        $platforms[0].Sdk|Should -BeExactly '10.0.100'
        $plan.ImageLock.AlpinePowerShellPackage|Should -BeExactly '7.6.9-r0'
        $plan.ImageLock.Unrelated|Should -BeExactly 'kept'
    }

    It 'omits preview hosts while the preview is unpublished' {
        $availability=& $script:availability
        $availability.NextPreview.Available=$false
        $plan=New-QuietPowerShellResourcePlan -Availability $availability -ImageLock (& $script:imageLock)
        @($plan.HostLock.Hosts)|Should -HaveCount 4
        $plan.HostLock.Preview.Available|Should -BeFalse
    }

    It 'retains the existing Alpine package only with an explicit lag exception' {
        $availability=& $script:availability
        foreach($package in $availability.Alpine){$package.Version='7.6.8-r0'}
        {New-QuietPowerShellResourcePlan -Availability $availability -ImageLock (& $script:imageLock)}|Should -Throw -ExpectedMessage 'AlpinePowerShellGaUnavailable*'
        $plan=New-QuietPowerShellResourcePlan -Availability $availability -ImageLock (& $script:imageLock) -AllowAlpineVersionLag
        $plan.AlpineException|Should -BeTrue
        $plan.ImageLock.PowerShellException.Requested|Should -BeExactly '7.6.9'
        $plan.ImageLock.PowerShellException.Retained|Should -BeExactly '7.6.8-r0'
        $plan.ImageLock.AlpinePowerShellPackage|Should -BeExactly '7.6.8-r0'
    }

    It 'rejects <Label>' -ForEach @(
        @{Label='a prerelease stable';Change={param($a,$i) $a.Stable='7.6.9-rc.1'};Error='PowerShellProductionResourcesUnavailable'}
        @{Label='a missing automation package';Change={param($a,$i) $a.AutomationPackage.Available=$false};Error='PowerShellProductionResourcesUnavailable'}
        @{Label='an automation package of another version';Change={param($a,$i) $a.AutomationPackage.Version='7.6.8'};Error='PowerShellProductionResourcesUnavailable'}
        @{Label='an old runtime';Change={param($a,$i) $a.RuntimeMajor=9};Error='PowerShellProductionResourcesUnavailable'}
        @{Label='an unavailable production archive';Change={param($a,$i) $a.Assets[3].Available=$false};Error='PowerShellProductionAssetUnavailable: powershell-7.6.9-linux-arm64.tar.gz'}
        @{Label='an unverified production archive';Change={param($a,$i) $a.Assets[0].SHA256='x'};Error='PowerShellProductionAssetUnavailable: PowerShell-7.6.9-win-x64.zip'}
        @{Label='a production archive from another release';Change={param($a,$i) $a.Assets[1].Url='https://github.com/PowerShell/PowerShell/releases/download/v7.6.8/PowerShell-7.6.9-win-arm64.zip'};Error='PowerShellProductionAssetUnavailable: PowerShell-7.6.9-win-arm64.zip'}
        @{Label='an older preview';Change={param($a,$i) $a.NextPreview.Version='7.6.9-rc.2'};Error='PowerShellNextPreviewInvalid'}
        @{Label='an unverified preview archive';Change={param($a,$i) $a.NextPreview.Release.assets[1].digest='md5:x'};Error='PowerShellPreviewAssetUnavailable'}
        @{Label='an old preview runtime';Change={param($a,$i) $a.NextPreview.RuntimeMajor=9};Error='PowerShellPreviewRuntimeInvalid'}
        @{Label='a missing image platform';Change={param($a,$i) $i.Platforms=@($i.Platforms[0])};Error='PowerShellImageTargetInvalid'}
        @{Label='one Alpine architecture';Change={param($a,$i) $a.Alpine=@($a.Alpine[0])};Error='AlpinePowerShellArchitecturesInvalid'}
        @{Label='an Alpine runtime of another major';Change={param($a,$i) $i.AlpineRuntime='9.0.1'};Error='AlpinePowerShellRuntimeUpgradeRequired'}
    ) {
        $availability=& $script:availability;$image=& $script:imageLock
        & $Change $availability $image
        {New-QuietPowerShellResourcePlan -Availability $availability -ImageLock $image}|Should -Throw -ExpectedMessage $Error
    }

    It 'produces a host lock that the Windows matrix accepts, with preview still opt-in' {
        $null=Import-QuietTestLibrary -Name 'GitHubCi'
        $plan=New-QuietPowerShellResourcePlan -Availability (& $script:availability) -ImageLock (& $script:imageLock)
        $production=Get-GitHubCiWindowsMatrix -HostLock $plan.HostLock
        $production.WindowsTargets|Should -Be 4
        $production.ExpectedReports|Should -Be 8
        @($production.Matrix.include|ForEach-Object host_version|Sort-Object -Unique)|Should -Be @('7.6.9')
        $selected=Get-GitHubCiWindowsMatrix -HostLock $plan.HostLock -IncludePreview $true
        $selected.WindowsTargets|Should -Be 6
        @($selected.Matrix.include|Where-Object channel -ceq 'preview'|ForEach-Object {$_.mode+'/'+$_.host_version})|Should -Be @('InProcess/7.7.0-preview.2','InProcess/7.7.0-preview.2')
        $availability=& $script:availability
        $availability.NextPreview.Available=$false
        $unpublished=New-QuietPowerShellResourcePlan -Availability $availability -ImageLock (& $script:imageLock)
        (Get-GitHubCiWindowsMatrix -HostLock $unpublished.HostLock).WindowsTargets|Should -Be 4
        {Get-GitHubCiWindowsMatrix -HostLock $unpublished.HostLock -IncludePreview $true}|Should -Throw -ExpectedMessage 'PowerShellPreviewNotPublished*'
    }

    It 'refuses a lag exception when the retained package is unavailable' {
        $availability=& $script:availability
        $availability.Alpine[0].Version='7.6.8-r0';$availability.Alpine[1].Version='7.6.7-r0'
        {New-QuietPowerShellResourcePlan -Availability $availability -ImageLock (& $script:imageLock) -AllowAlpineVersionLag}|Should -Throw -ExpectedMessage 'AlpinePowerShellFallbackUnavailable'
    }
}

Describe 'Update-QuietPowerShellCiLock' {
    BeforeEach {
        $root=[IO.Path]::Combine($TestDrive,'ws-'+[guid]::NewGuid().ToString('N'))
        $imagePath=New-QuietTestFile ([IO.Path]::Combine($root,'build','ci-images.lock.json')) ((& $script:imageLock|ConvertTo-Json -Depth 20)+"`n")
        $hostPath=New-QuietTestFile ([IO.Path]::Combine($root,'build','powershell-hosts.lock.json')) "{}`n"
        Mock Get-QuietPowerShellReleaseResources -ModuleName PowerShellReleases {& $script:availability}
        $backups={@(Get-ChildItem -LiteralPath ([IO.Path]::Combine($root,'build')) -Filter '*.bak-*').Count}
    }

    It 'returns the plan without writing in plan-only mode' {
        $before=[IO.File]::ReadAllText($imagePath)
        $plan=Update-QuietPowerShellCiLock -WorkspaceRoot $root -PlanOnly -Confirm:$false
        $plan.Stable|Should -BeExactly '7.6.9'
        [IO.File]::ReadAllText($imagePath)|Should -BeExactly $before
        & $backups|Should -Be 0
    }

    It 'writes changed locks with version-bound backups and is idempotent' {
        $result=Update-QuietPowerShellCiLock -WorkspaceRoot $root -Confirm:$false
        $result.Updated|Should -BeTrue
        & $backups|Should -Be 2
        $hosts=Get-Content -LiteralPath $hostPath -Raw|ConvertFrom-Json
        $hosts.StableVersion|Should -BeExactly '7.6.9'
        @($hosts.Hosts)|Should -HaveCount 6
        [IO.File]::ReadAllText($hostPath)|Should -Not -Match "`r"
        [IO.File]::ReadAllBytes($hostPath)[0]|Should -Be ([byte][char]'{')
        (Get-Content -LiteralPath $imagePath -Raw|ConvertFrom-Json).Unrelated|Should -BeExactly 'kept'
        $null=Update-QuietPowerShellCiLock -WorkspaceRoot $root -Confirm:$false
        & $backups|Should -Be 2
        @(Get-ChildItem -LiteralPath ([IO.Path]::Combine($root,'build')) -Filter '*.tmp-*')|Should -HaveCount 0
    }

    It 'writes nothing when the plan is rejected' {
        Mock Get-QuietPowerShellReleaseResources -ModuleName PowerShellReleases {$a=& $script:availability;$a.RuntimeMajor=9;$a}
        {Update-QuietPowerShellCiLock -WorkspaceRoot $root -Confirm:$false}|Should -Throw -ExpectedMessage 'PowerShellProductionResourcesUnavailable'
        & $backups|Should -Be 0
        [IO.File]::ReadAllText($hostPath)|Should -BeExactly "{}`n"
    }

    It 'queries and writes nothing under WhatIf' {
        Update-QuietPowerShellCiLock -WorkspaceRoot $root -WhatIf|Should -BeNullOrEmpty
        Should -Invoke Get-QuietPowerShellReleaseResources -ModuleName PowerShellReleases -Exactly 0
        & $backups|Should -Be 0
    }
}
