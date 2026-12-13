#requires -Version 7.6
# The reviewed recipes and locks of this checkout plan one native CI image per Linux RID, and the plan's cache
# identity follows every recipe change. Mutations apply to a copy of the inputs under TestDrive.
BeforeAll {
    Import-Module ([IO.Path]::Combine($PSScriptRoot,'..','..','support','TestWorkspace.psm1')) -DisableNameChecking -ErrorAction Stop
    $null=Import-QuietTestLibrary -Name CiImages
    $script:root=Get-QuietTestWorkspaceRoot
    function Copy-ImageInputs{
        $copy=[IO.Path]::Combine($TestDrive,'ci-image-'+[guid]::NewGuid().ToString('N'))
        $files=@('global.json','build/ci-images.lock.json','build/core-ci-packages.linux-x64.lock','build/core-ci-packages.linux-arm64.lock','build/core-ci-packages.linux-musl-x64.lock','build/core-ci-packages.linux-musl-arm64.lock','scripts/lib/CiImages.psm1','scripts/New-CiImage.ps1','src/Core/src/FrenchExDev2.QuietCli.Core.PoSh/ci/Get-CiImageArguments.ps1')
        $files+=@(Get-ChildItem -LiteralPath ([IO.Path]::Combine($script:root,'.github','containers')) -File -Force|ForEach-Object {'.github/containers/'+$_.Name})
        foreach($file in $files){
            $destination=[IO.Path]::Combine($copy,$file)
            [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($destination))
            Copy-Item -LiteralPath ([IO.Path]::Combine($script:root,$file)) -Destination $destination
        }
        $copy
    }
}

Describe 'Get-QuietCiImagePlan on the reviewed recipes' {
    It 'plans <Rid> as a native <Platform> <Architecture> image with its own SDK archive' -ForEach @(
        @{Rid='linux-x64';Platform='debian';Architecture='x64'}
        @{Rid='linux-arm64';Platform='debian';Architecture='arm64'}
        @{Rid='linux-musl-x64';Platform='alpine';Architecture='x64'}
        @{Rid='linux-musl-arm64';Platform='alpine';Architecture='arm64'}
    ) {
        $plan=Get-QuietCiImagePlan $script:root $Rid
        $plan.Platform|Should -BeExactly $Platform
        $plan.Architecture|Should -BeExactly $Architecture
        $plan.Arguments.SDK_URL.EndsWith('-'+$Rid+'.tar.gz')|Should -BeTrue
        $plan.Fingerprint|Should -Match '\A[a-f0-9]{64}\z'
    }

    It 'changes the cache identity when a recipe changes' {
        $copy=Copy-ImageInputs
        $before=Get-QuietCiImagePlan $copy linux-arm64
        [IO.File]::AppendAllText([IO.Path]::Combine($copy,'.github','containers','fetch-ci-tools.sh'),"`n# synthetic recipe change`n",[Text.UTF8Encoding]::new($false))
        (Get-QuietCiImagePlan $copy linux-arm64).Fingerprint|Should -Not -BeExactly $before.Fingerprint
    }

    It 'refuses an SDK archive whose locked digest is not a SHA-512' {
        $copy=Copy-ImageInputs
        $lockPath=[IO.Path]::Combine($copy,'build','ci-images.lock.json')
        $lock=Get-Content -LiteralPath $lockPath -Encoding utf8 -Raw|ConvertFrom-Json
        ($lock.Platforms|Where-Object Rid -CEQ linux-arm64).SDK_SHA512='invalid'
        [IO.File]::WriteAllText($lockPath,($lock|ConvertTo-Json -Depth 8),[Text.UTF8Encoding]::new($false))
        {Get-QuietCiImagePlan $copy linux-arm64}|Should -Throw -ExpectedMessage 'CiImageDigestInvalid'
    }
}
