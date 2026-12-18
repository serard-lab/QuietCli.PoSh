#requires -Version 7.6
# Contracts of the Gallery workflows: a module tag pushed on the canonical repository publishes to the Gallery through
# publish-psgallery.yml, only for a qualified revision, then the batch leader alone attaches the exact published
# packages to GitHub releases. A manual preview builds packages and publishes nothing.
BeforeAll {
    Import-Module ([IO.Path]::Combine($PSScriptRoot,'..','..','support','TestWorkspace.psm1')) -DisableNameChecking -ErrorAction Stop
    $root=Get-QuietTestWorkspaceRoot
    # The pinned YAML parser shipped with Core.
    $null=[Reflection.Assembly]::LoadFrom([IO.Path]::Combine($root,'src','Core','src','FrenchExDev2.QuietCli.Core.PoSh','resources','yaml','YamlDotNet.dll'))
    $parser=[YamlDotNet.Serialization.DeserializerBuilder]::new().Build()
    $load={param([string]$Name)$parser.Deserialize([IO.File]::ReadAllText([IO.Path]::Combine($root,'.github','workflows',$Name),[Text.Encoding]::UTF8))}
    $tags=& $load 'release-tags.yml'
    $gallery=& $load 'publish-psgallery.yml'
    $preview=& $load 'preview-psgallery.yml'
    $github=$tags['jobs']['github-release']
}

Describe 'release-tags.yml' {
    It 'starts only from a pushed module tag, never by hand' {
        @($tags['on'].Keys) -join ','|Should -BeExactly 'push'
        @($tags['on']['push']['tags']) -join ','|Should -BeExactly 'FrenchExDev2.QuietCli.*.PoSh/v*'
    }

    It 'lets only the leader of a tag batch start the Gallery release, for the whole batch' {
        $release=$tags['jobs']['release']
        $release['needs']|Should -BeExactly 'plan'
        $release['if']|Should -BeExactly "needs.plan.outputs.is_leader == 'true'"
        $release['uses']|Should -BeExactly './.github/workflows/publish-psgallery.yml'
        $release['with']['release_tags']|Should -BeExactly '${{ needs.plan.outputs.release_tags }}'
    }

    It 'grants write access only to the GitHub release job' {
        $github['permissions']['contents']|Should -BeExactly 'write'
        $tags['jobs']['release']['permissions']['contents']|Should -BeExactly 'read'
        $gallery['permissions']['contents']|Should -BeExactly 'read'
    }

    It 'lets only the leader of a successful batch publish the GitHub releases' {
        @($github['needs']) -join ','|Should -BeExactly 'plan,release'
        $github['if']|Should -BeExactly "needs.release.result == 'success' && needs.plan.outputs.is_leader == 'true'"
    }

    It 'attaches the packages and receipts of the publishing attempt, without rebuilding or republishing' {
        $gallery['on']['workflow_call']['outputs']['artifact_name']['value']|Should -BeExactly '${{ jobs.package.outputs.artifact_name }}'
        $gallery['on']['workflow_call']['outputs']['publication_artifact_name']['value']|Should -BeExactly '${{ jobs.publish.outputs.artifact_name }}'
        $downloads=@($github['steps']|Where-Object {[string]$_['uses'] -clike 'actions/download-artifact@*'})
        @($downloads|ForEach-Object {$_['with']['name']}) -join ','|Should -BeExactly '${{ needs.release.outputs.artifact_name }},${{ needs.release.outputs.publication_artifact_name }}'
        $run=@($github['steps']|ForEach-Object {[string]$_['run']}) -join "`n"
        $run|Should -Match 'Publish-QuietGitHubRelease\.ps1'
        $run|Should -Not -Match 'Build-Workspace|Publish-QuietGallery'
    }
}

Describe 'publish-psgallery.yml' {
    It 'qualifies the revision itself unless it receives a qualified revision' {
        $gallery['jobs']['qualification']['if']|Should -BeExactly "inputs.qualified_sha == ''"
    }

    It 'reuses a qualification only through a receipt of this run for this revision' {
        $reuse=$gallery['jobs']['reuse-qualification']
        $reuse['if']|Should -BeExactly "inputs.qualified_sha != '' && inputs.qualified_sha == github.sha"
        [string]$reuse['steps'][-1]['run']|Should -Match '\A\./scripts/Assert-QualificationReceipt\.ps1 .*-Revision \$env:GITHUB_SHA -RunId \$env:GITHUB_RUN_ID -RunAttempt \$env:GITHUB_RUN_ATTEMPT -OutputPath \$env:GITHUB_OUTPUT'
    }

    It 'never asks for the current branch head, so a qualified checkpoint stays publishable when develop advances' {
        $text=[IO.File]::ReadAllText([IO.Path]::Combine($root,'.github','workflows','publish-psgallery.yml'),[Text.Encoding]::UTF8)
        $text|Should -Not -Match '/git/ref/heads/develop|steps\.current\.outputs\.allowed'
        $text|Should -Match 'Get-QuietReleasePlan\.ps1'
    }

    It 'packages only the checkpointed revision, from the shared build of the run' {
        (@($gallery['jobs']['package']['needs']) -join ',')|Should -BeExactly 'checkpoint,build'
        $gallery['jobs']['package']['if']|Should -BeExactly '${{ !cancelled() && needs.checkpoint.result == ''success'' && needs.checkpoint.outputs.qualified_sha == github.sha && needs.build.outputs.artifact != '''' }}'
    }

    It 'publishes only a requested, non-preview tag push of the canonical repository at the checkpointed revision' {
        $gallery['jobs']['publish']['if']|Should -BeExactly ('${{ !cancelled() && inputs.publish == true && inputs.preview_build != true && github.repository == ''FrenchExDev2/QuietCli.PoSh'' && github.event_name == ''push'' && startsWith(github.ref, ''refs/tags/FrenchExDev2.QuietCli.'') && needs.checkpoint.result == ''success'' && needs.checkpoint.outputs.qualified_sha == github.sha }}')
    }
}

Describe 'preview-psgallery.yml' {
    It 'starts only by hand, from develop on the canonical repository' {
        @($preview['on'].Keys) -join ','|Should -BeExactly 'workflow_dispatch'
        $preview['jobs']['preview']['if']|Should -BeExactly '${{ github.repository == ''FrenchExDev2/QuietCli.PoSh'' && github.ref == ''refs/heads/develop'' }}'
    }

    It 'builds preview packages without publishing them' {
        [string]$preview['jobs']['preview']['with']['publish']|Should -BeExactly 'false'
        [string]$preview['jobs']['preview']['with']['preview_build']|Should -BeExactly 'true'
    }
}
