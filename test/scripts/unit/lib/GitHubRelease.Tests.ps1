#requires -Version 7.6
BeforeAll {
    Import-Module ([IO.Path]::Combine($PSScriptRoot,'..','..','support','TestWorkspace.psm1')) -DisableNameChecking -ErrorAction Stop
    $script:module=Import-QuietTestLibrary -Name 'GitHubRelease'
    $script:tag='FrenchExDev2.QuietCli.Box.PoSh/v1.2.3-preview1'
    $script:revision='c'*40
    $script:api='https://api.github.com/repos/FrenchExDev2/QuietCli.PoSh'
    $script:notFound={[Microsoft.PowerShell.Commands.HttpResponseException]::new('Not Found',[Net.Http.HttpResponseMessage]::new([Net.HttpStatusCode]::NotFound))}
}

Describe 'Publish-QuietGitHubRelease' {
    BeforeEach {
        $directory=[IO.Path]::Combine($TestDrive,'assets-'+[guid]::NewGuid().ToString('N'))
        $package=New-QuietTestFile ([IO.Path]::Combine($directory,'Box.1.2.3-preview1.nupkg')) 'package bytes'
        $receipt=New-QuietTestFile ([IO.Path]::Combine($directory,'package-set.json')) '{}'
        $script:digests=@{}
        foreach($file in $package,$receipt){$script:digests[[IO.Path]::GetFileName($file)]='sha256:'+(Get-FileHash -LiteralPath $file).Hash.ToLowerInvariant()}
        $script:requests=[Collections.Generic.List[object]]::new()
        $script:tagObject=[pscustomobject]@{object=[pscustomobject]@{type='tag';sha=('d'*40)}}
        $script:commitObject=[pscustomobject]@{object=[pscustomobject]@{type='commit';sha=$script:revision}}
        $script:existing=$null
        $script:draft=[pscustomobject]@{id=[long]42;draft=$true;tag_name=$script:tag}
        $script:assetOverride=@{}
        $script:published=[pscustomobject]@{draft=$false;tag_name=$script:tag;prerelease=$true;html_url='https://github.com/FrenchExDev2/QuietCli.PoSh/releases/tag/x'}
        Mock Send-QuietGitHubReleaseRequest -ModuleName GitHubRelease {
            $script:requests.Add([pscustomobject]@{Method=$Method;Uri=$Uri;Body=$Body;InFile=$InFile})
            if($Method -ceq 'GET' -and $Uri -like '*/git/ref/tags/*'){return $script:tagObject}
            if($Method -ceq 'GET' -and $Uri -like '*/git/tags/*'){return $script:commitObject}
            if($Method -ceq 'GET' -and $Uri -like '*/releases/tags/*'){if($script:existing){return $script:existing};throw (& $script:notFound)}
            if($Method -ceq 'POST' -and $Uri -ceq "$($script:api)/releases"){return $script:draft}
            if($Method -ceq 'POST' -and $Uri -like 'https://uploads.github.com/*'){
                $name=[IO.Path]::GetFileName($InFile)
                $asset=[pscustomobject]@{name=$name;state='uploaded';size=([IO.FileInfo]::new($InFile)).Length;digest=$script:digests[$name]}
                foreach($key in $script:assetOverride.Keys){$asset.$key=$script:assetOverride[$key]}
                return $asset
            }
            if($Method -ceq 'PATCH'){return $script:published}
            throw "unexpected request $Method $Uri"
        }
    }

    It 'uploads verified assets to a draft before publishing it' {
        $result=Publish-QuietGitHubRelease -Tag $script:tag -Revision $script:revision -Assets @($package,$receipt) -Version '1.2.3-preview1' -Confirm:$false
        $result.State|Should -BeExactly 'Published'
        $result.Assets|Should -Be @('Box.1.2.3-preview1.nupkg','package-set.json')
        $escaped=[Uri]::EscapeDataString($script:tag)
        @($script:requests|ForEach-Object {$_.Method+' '+$_.Uri})|Should -Be @(
            "GET $($script:api)/git/ref/tags/$escaped"
            "GET $($script:api)/git/tags/$('d'*40)"
            "GET $($script:api)/releases/tags/$escaped"
            "POST $($script:api)/releases"
            'POST https://uploads.github.com/repos/FrenchExDev2/QuietCli.PoSh/releases/42/assets?name=Box.1.2.3-preview1.nupkg'
            'POST https://uploads.github.com/repos/FrenchExDev2/QuietCli.PoSh/releases/42/assets?name=package-set.json'
            "PATCH $($script:api)/releases/42")
        $create=$script:requests[3].Body
        $create.draft|Should -BeTrue
        $create.prerelease|Should -BeTrue
        $create.target_commitish|Should -BeExactly $script:revision
        $create.make_latest|Should -BeExactly 'false'
        $script:requests[6].Body.draft|Should -BeFalse
    }

    It 'publishes a stable version as a full release' {
        $tag='FrenchExDev2.QuietCli.Box.PoSh/v2.0.0'
        $script:draft.tag_name=$tag;$script:published.tag_name=$tag;$script:published.prerelease=$false
        $script:tagObject=$script:commitObject
        $null=Publish-QuietGitHubRelease -Tag $tag -Revision $script:revision -Assets @($package) -Version '2.0.0' -Confirm:$false
        $script:requests[2].Body.prerelease|Should -BeFalse
        @($script:requests|Where-Object Uri -like '*/git/tags/*')|Should -HaveCount 0
    }

    It 'rejects <Label> before any request' -ForEach @(
        @{Label='a tag of another version';Tag='FrenchExDev2.QuietCli.Box.PoSh/v1.2.4';Version='1.2.3';Error='GitHubReleaseTagVersionMismatch'}
        @{Label='a tag outside the module namespace';Tag='v1.2.3';Version='1.2.3';Error='GitHubReleaseTagVersionMismatch'}
        @{Label='an invalid semantic version';Tag='FrenchExDev2.QuietCli.Box.PoSh/vone';Version='one';Error='*'}
    ) {
        {Publish-QuietGitHubRelease -Tag $Tag -Revision $script:revision -Assets @($package) -Version $Version -Confirm:$false}|Should -Throw -ExpectedMessage $Error
        $script:requests.Count|Should -Be 0
    }

    It 'rejects <Label> before any request' -ForEach @(
        @{Label='a directory asset';Assets={@($directory)}}
        @{Label='two assets with one name';Assets={$other=New-QuietTestFile ([IO.Path]::Combine($directory,'x','PACKAGE-SET.json')) '{}';@($receipt,$other)}}
        @{Label='more than ten assets';Assets={@(1..11|ForEach-Object {New-QuietTestFile ([IO.Path]::Combine($directory,"a$_.txt")) 'x'})}}
    ) {
        {Publish-QuietGitHubRelease -Tag $script:tag -Revision $script:revision -Assets (& $Assets) -Version '1.2.3-preview1' -Confirm:$false}|Should -Throw -ExpectedMessage 'GitHubReleaseAssetsInvalid'
        $script:requests.Count|Should -Be 0
    }

    It 'rejects a missing asset and a short revision' {
        {Publish-QuietGitHubRelease -Tag $script:tag -Revision $script:revision -Assets @([IO.Path]::Combine($directory,'missing')) -Version '1.2.3-preview1' -Confirm:$false}|Should -Throw
        {Publish-QuietGitHubRelease -Tag $script:tag -Revision 'abc' -Assets @($package) -Version '1.2.3-preview1' -Confirm:$false}|Should -Throw
        $script:requests.Count|Should -Be 0
    }

    It 'requires the remote tag to peel to the qualified revision' {
        $script:commitObject.object.sha='e'*40
        {Publish-QuietGitHubRelease -Tag $script:tag -Revision $script:revision -Assets @($package) -Version '1.2.3-preview1' -Confirm:$false}|Should -Throw -ExpectedMessage 'GitHubReleaseRevisionMismatch'
        $script:commitObject.object.sha=$script:revision;$script:commitObject.object.type='tree'
        {Publish-QuietGitHubRelease -Tag $script:tag -Revision $script:revision -Assets @($package) -Version '1.2.3-preview1' -Confirm:$false}|Should -Throw -ExpectedMessage 'GitHubReleaseRevisionMismatch'
        @($script:requests|Where-Object Method -ceq 'POST')|Should -HaveCount 0
    }

    It 'rejects a malformed annotated tag object' {
        $script:tagObject.object.sha='not-a-sha'
        {Publish-QuietGitHubRelease -Tag $script:tag -Revision $script:revision -Assets @($package) -Version '1.2.3-preview1' -Confirm:$false}|Should -Throw -ExpectedMessage 'GitHubReleaseTagInvalid'
    }

    It 'stops following nested tags after four levels' {
        $script:commitObject=$script:tagObject
        {Publish-QuietGitHubRelease -Tag $script:tag -Revision $script:revision -Assets @($package) -Version '1.2.3-preview1' -Confirm:$false}|Should -Throw -ExpectedMessage 'GitHubReleaseRevisionMismatch'
        @($script:requests|Where-Object Uri -like '*/git/tags/*')|Should -HaveCount 4
    }

    It 'never replaces an existing release' {
        $script:existing=[pscustomobject]@{id=1}
        {Publish-QuietGitHubRelease -Tag $script:tag -Revision $script:revision -Assets @($package) -Version '1.2.3-preview1' -Confirm:$false}|Should -Throw -ExpectedMessage 'GitHubReleaseAlreadyExists'
        @($script:requests|Where-Object Method -ceq 'POST')|Should -HaveCount 0
    }

    It 'propagates a release lookup failure other than 404' {
        Mock Send-QuietGitHubReleaseRequest -ModuleName GitHubRelease -ParameterFilter {$Uri -like '*/releases/tags/*'} {
            throw [Microsoft.PowerShell.Commands.HttpResponseException]::new('Forbidden',[Net.Http.HttpResponseMessage]::new([Net.HttpStatusCode]::Forbidden))
        }
        {Publish-QuietGitHubRelease -Tag $script:tag -Revision $script:revision -Assets @($package) -Version '1.2.3-preview1' -Confirm:$false}|Should -Throw -ExpectedMessage 'Forbidden'
    }

    It 'rejects an invalid draft: <Label>' -ForEach @(
        @{Label='a textual id';Field='id';Value='42'}
        @{Label='a zero id';Field='id';Value=0}
        @{Label='a published release';Field='draft';Value=$false}
        @{Label='another tag';Field='tag_name';Value='FrenchExDev2.QuietCli.Box.PoSh/v9.9.9'}
    ) {
        $script:draft.$Field=$Value
        {Publish-QuietGitHubRelease -Tag $script:tag -Revision $script:revision -Assets @($package) -Version '1.2.3-preview1' -Confirm:$false}|Should -Throw -ExpectedMessage 'GitHubReleaseDraftInvalid'
        @($script:requests|Where-Object Uri -like 'https://uploads.github.com/*')|Should -HaveCount 0
    }

    It 'keeps the draft unpublished when an uploaded asset differs: <Field>' -ForEach @(
        @{Field='name';Value='other.nupkg'}
        @{Field='state';Value='starter'}
        @{Field='size';Value=1}
        @{Field='digest';Value=('sha256:'+('0'*64))}
    ) {
        $script:assetOverride=@{$Field=$Value}
        {Publish-QuietGitHubRelease -Tag $script:tag -Revision $script:revision -Assets @($package) -Version '1.2.3-preview1' -Confirm:$false}|Should -Throw -ExpectedMessage 'GitHubReleaseAssetMismatch'
        @($script:requests|Where-Object Method -ceq 'PATCH')|Should -HaveCount 0
    }

    It 'verifies the published release' {
        $script:published.prerelease=$false
        {Publish-QuietGitHubRelease -Tag $script:tag -Revision $script:revision -Assets @($package) -Version '1.2.3-preview1' -Confirm:$false}|Should -Throw -ExpectedMessage 'GitHubReleasePublicationMismatch'
    }

    It 'sends nothing under WhatIf' {
        Publish-QuietGitHubRelease -Tag $script:tag -Revision $script:revision -Assets @($package) -Version '1.2.3-preview1' -WhatIf|Should -BeNullOrEmpty
        $script:requests.Count|Should -Be 0
    }
}

Describe 'GitHub release requests' {
    BeforeEach {
        $saved=$env:GH_TOKEN
        $env:GH_TOKEN='placeholder-not-a-token'
        Mock Invoke-RestMethod -ModuleName GitHubRelease {[pscustomobject]@{ok=$true}}
    }
    AfterEach {
        $env:GH_TOKEN=$saved
    }

    It 'sends JSON bodies with authentication and no retry' {
        $null=& $script:module {Send-QuietGitHubReleaseRequest -Method POST -Uri 'https://api.github.com/x' -Body @{name='é'}}
        Should -Invoke Invoke-RestMethod -ModuleName GitHubRelease -Exactly 1 -ParameterFilter {
            $Headers.Authorization -ceq 'Bearer placeholder-not-a-token' -and $Headers.'X-GitHub-Api-Version' -ceq '2022-11-28' -and $MaximumRetryCount -eq 0 -and
                $ContentType -ceq 'application/json; charset=utf-8' -and [Text.Encoding]::UTF8.GetString($Body) -ceq '{"name":"é"}' -and !$InFile
        }
    }

    It 'streams an asset file as binary content' {
        $file=New-QuietTestFile ([IO.Path]::Combine($TestDrive,'asset.bin')) 'x'
        $null=& $script:module {param($path) Send-QuietGitHubReleaseRequest -Method POST -Uri 'https://uploads.github.com/x' -Body @{ignored=1} -InFile $path} $file
        Should -Invoke Invoke-RestMethod -ModuleName GitHubRelease -Exactly 1 -ParameterFilter {$InFile -ceq $file -and $ContentType -ceq 'application/octet-stream' -and $null -eq $Body}
    }

    It 'sends a GET without body' {
        $null=& $script:module {Send-QuietGitHubReleaseRequest -Method GET -Uri 'https://api.github.com/x'}
        Should -Invoke Invoke-RestMethod -ModuleName GitHubRelease -Exactly 1 -ParameterFilter {$Method -eq 'GET' -and $null -eq $Body -and !$ContentType}
    }

    It 'requires a token without sending anything' {
        $env:GH_TOKEN=' '
        {& $script:module {Send-QuietGitHubReleaseRequest -Method GET -Uri 'https://api.github.com/x'}}|Should -Throw -ExpectedMessage 'GitHubReleaseTokenRequired'
        Should -Invoke Invoke-RestMethod -ModuleName GitHubRelease -Exactly 0
    }
}
