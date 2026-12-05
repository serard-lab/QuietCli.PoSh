#requires -Version 7.6
BeforeAll {
    Import-Module ([IO.Path]::Combine($PSScriptRoot,'..','..','support','TestWorkspace.psm1')) -DisableNameChecking -ErrorAction Stop
    $ciModule = Import-QuietTestLibrary -Name GitHubCi
}

Describe 'Assert-GitHubCiImagePreparationContext' {
    It 'accepts the documented Event parameter for upstream develop dispatches' {
        {
            & $ciModule {
                Assert-GitHubCiImagePreparationContext -ImagesOnly $true -Event 'workflow_dispatch' `
                    -Ref 'refs/heads/develop' -Repository 'FrenchExDev2/QuietCli.PoSh'
            }
        } | Should -Not -Throw
    }

    It 'rejects image-only preparation outside the upstream develop dispatch' {
        foreach ($context in @(
            @{ Event = 'push'; Ref = 'refs/heads/develop'; Repository = 'FrenchExDev2/QuietCli.PoSh' }
            @{ Event = 'workflow_dispatch'; Ref = 'refs/heads/feature/example'; Repository = 'FrenchExDev2/QuietCli.PoSh' }
            @{ Event = 'workflow_dispatch'; Ref = 'refs/heads/develop'; Repository = 'serard-lab/QuietCli.PoSh' }
        )) {
            {
                & $ciModule {
                    param($value)
                    Assert-GitHubCiImagePreparationContext -ImagesOnly $true -Event $value.Event `
                        -Ref $value.Ref -Repository $value.Repository
                } $context
            } | Should -Throw '*CiImagesOnlyRequiresUpstreamDevelopDispatch*'
        }
    }
}
