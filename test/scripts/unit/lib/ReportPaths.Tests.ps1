#requires -Version 7.6
BeforeAll {
    Import-Module ([IO.Path]::Combine($PSScriptRoot,'..','..','support','TestWorkspace.psm1')) -Force -DisableNameChecking -ErrorAction Stop
    $null=Import-QuietTestLibrary -Name ReportPaths
    $workspace=[IO.Path]::Combine($TestDrive,'workspace')
    [void][IO.Directory]::CreateDirectory($workspace)
}

Describe 'Get-QuietReportRoot' {
    It 'keeps the CI artifact path contract' {
        Get-QuietReportRoot -WorkspaceRoot $workspace -Category 'mutation' -ContinuousIntegration $true |
            Should -BeExactly ([IO.Path]::Combine([IO.Path]::GetFullPath($workspace),'artifacts','mutation'))
    }

    It 'uses a stable workspace-specific temporary path outside CI' {
        $full=[IO.Path]::GetFullPath($workspace)
        $identity=if($IsWindows){$full.ToUpperInvariant()}else{$full}
        $hash=[Convert]::ToHexString([Security.Cryptography.SHA256]::HashData([Text.Encoding]::UTF8.GetBytes($identity))).Substring(0,12).ToLowerInvariant()
        $expected=[IO.Path]::Combine([IO.Path]::GetTempPath(),'QuietCli2',$hash,'mutation')
        Get-QuietReportRoot -WorkspaceRoot $workspace -Category 'mutation' -ContinuousIntegration $false |
            Should -BeExactly $expected
    }

    It 'separates local report roots for distinct workspaces' {
        $other=[IO.Path]::Combine($TestDrive,'other-workspace')
        [void][IO.Directory]::CreateDirectory($other)
        $first=Get-QuietReportRoot -WorkspaceRoot $workspace -Category 'tests' -ContinuousIntegration $false
        $second=Get-QuietReportRoot -WorkspaceRoot $other -Category 'tests' -ContinuousIntegration $false
        $first|Should -Not -BeExactly $second
    }

    It 'resolves a relative workspace against the current location' {
        Push-Location $TestDrive
        try {
            Get-QuietReportRoot -WorkspaceRoot 'workspace' -Category 'tests' -ContinuousIntegration $true |
                Should -BeExactly ([IO.Path]::Combine([IO.Path]::GetFullPath($workspace),'artifacts','tests'))
        } finally { Pop-Location }
    }

    It 'defaults to CI paths when the CI environment says true' {
        $oldCi=$env:CI;$oldActions=$env:GITHUB_ACTIONS
        try {
            $env:CI='true';Remove-Item Env:GITHUB_ACTIONS -ErrorAction SilentlyContinue
            Get-QuietReportRoot -WorkspaceRoot $workspace -Category 'tests' |
                Should -BeExactly ([IO.Path]::Combine([IO.Path]::GetFullPath($workspace),'artifacts','tests'))
            $env:CI='false';$env:GITHUB_ACTIONS='true'
            Get-QuietReportRoot -WorkspaceRoot $workspace -Category 'tests' |
                Should -BeExactly ([IO.Path]::Combine([IO.Path]::GetFullPath($workspace),'artifacts','tests'))
        } finally {
            if($null -eq $oldCi){Remove-Item Env:CI -ErrorAction SilentlyContinue}else{$env:CI=$oldCi}
            if($null -eq $oldActions){Remove-Item Env:GITHUB_ACTIONS -ErrorAction SilentlyContinue}else{$env:GITHUB_ACTIONS=$oldActions}
        }
    }

    It 'rejects category values that could escape the report directory' -ForEach @(
        @{Category='../outside'}
        @{Category='Uppercase'}
        @{Category='two words'}
        @{Category=''}
    ) {
        {Get-QuietReportRoot -WorkspaceRoot $workspace -Category $Category -ContinuousIntegration $true} |
            Should -Throw
    }
}
