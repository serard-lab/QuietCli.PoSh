#requires -Version 7.6
# The -TargetsOnly mode of the matrix entry point: it names the native Linux targets for the jobs that fan out over
# them, and reads neither an image declaration nor the registry. The registry mode is covered by the Core suite.
BeforeAll {
    Import-Module ([IO.Path]::Combine($PSScriptRoot,'..','..','support','TestWorkspace.psm1')) -Force -DisableNameChecking -ErrorAction Stop
    $entry=[IO.Path]::Combine((Get-QuietTestScriptsRoot),'Select-GitHubCiMatrix.ps1')
    $line='matrix={"include":[{"platform":"debian","rid":"linux-x64","runner":"ubuntu-26.04"},{"platform":"alpine","rid":"linux-musl-x64","runner":"ubuntu-26.04"},{"platform":"debian","rid":"linux-arm64","runner":"ubuntu-24.04-arm"},{"platform":"alpine","rid":"linux-musl-arm64","runner":"ubuntu-24.04-arm"}]}'
    # An empty directory as workspace: the mode must not need a checkout, and must leave it empty.
    $newCase={
        $case=[IO.Path]::Combine($TestDrive,[guid]::NewGuid().ToString('N'))
        $workspace=[IO.Path]::Combine($case,'workspace')
        $null=[IO.Directory]::CreateDirectory($workspace)
        [pscustomobject]@{Workspace=$workspace;Output=[IO.Path]::Combine($case,'outputs.txt')}
    }
}

Describe 'Select-GitHubCiMatrix -TargetsOnly' {
    It 'appends the native Linux targets after the outputs already written, without a byte order mark' {
        $case=& $newCase
        [IO.File]::WriteAllText($case.Output,"existing=value`n",[Text.UTF8Encoding]::new($false))
        $result=Invoke-QuietTestScript -ScriptPath $entry -ArgumentList @('-TargetsOnly','-WorkspaceRoot',$case.Workspace,'-OutputPath',$case.Output) -Environment @{NO_COLOR='1'}
        $result.ExitCode|Should -Be 0 -Because ($result.Output+$result.Error)
        [IO.File]::ReadAllText($case.Output)|Should -BeExactly ("existing=value`n"+$line+"`n")
        [IO.File]::ReadAllBytes($case.Output)[0]|Should -Be ([byte][char]'e')
        $result.Output|Should -Match 'GitHub Linux targets: linux-x64@ubuntu-26\.04, linux-musl-x64@ubuntu-26\.04, linux-arm64@ubuntu-24\.04-arm, linux-musl-arm64@ubuntu-24\.04-arm'
        @(Get-ChildItem -LiteralPath $case.Workspace -Force).Count|Should -Be 0 -Because 'the mode saves no selection and resolves no image'
    }

    It 'writes to GITHUB_OUTPUT when no output path is given' {
        $case=& $newCase
        $result=Invoke-QuietTestScript -ScriptPath $entry -ArgumentList @('-TargetsOnly','-WorkspaceRoot',$case.Workspace) -Environment @{NO_COLOR='1';GITHUB_OUTPUT=$case.Output}
        $result.ExitCode|Should -Be 0 -Because ($result.Output+$result.Error)
        [IO.File]::ReadAllText($case.Output)|Should -BeExactly ($line+"`n")
    }

    It 'gives the workflows a matrix that GitHub can expand into one job per target' {
        $case=& $newCase
        $null=Invoke-QuietTestScript -ScriptPath $entry -ArgumentList @('-TargetsOnly','-OutputPath',$case.Output) -Environment @{NO_COLOR='1'}
        $matrix=([IO.File]::ReadAllText($case.Output).TrimEnd("`n") -creplace '\Amatrix=','')|ConvertFrom-Json
        @($matrix.include).Count|Should -Be 4
        foreach($row in $matrix.include){(@($row.PSObject.Properties.Name) -join ',')|Should -BeExactly 'platform,rid,runner'}
        (@($matrix.include.rid|Sort-Object -Unique)).Count|Should -Be 4
    }

    It 'writes nothing with WhatIf' {
        $case=& $newCase
        [IO.File]::WriteAllText($case.Output,"existing=value`n",[Text.UTF8Encoding]::new($false))
        $result=Invoke-QuietTestScript -ScriptPath $entry -ArgumentList @('-TargetsOnly','-OutputPath',$case.Output,'-WhatIf') -Environment @{NO_COLOR='1'}
        $result.ExitCode|Should -Be 0 -Because ($result.Output+$result.Error)
        [IO.File]::ReadAllText($case.Output)|Should -BeExactly "existing=value`n"
        ($result.Output -replace '\s+',' ')|Should -Match 'Write the native Linux target matrix to the GitHub outputs'
        $result.Output|Should -Not -Match 'GitHub Linux targets:'
    }

    It 'refuses a suite, whose image chains this mode never reads' {
        $case=& $newCase
        $result=Invoke-QuietTestScript -ScriptPath $entry -ArgumentList @('-TargetsOnly','-Suite','Core','-OutputPath',$case.Output) -Environment @{NO_COLOR='1'}
        $result.ExitCode|Should -Not -Be 0
        ($result.Output+$result.Error)|Should -Match 'GitHubMatrixTargetsOnlyTakesNoSuite'
        [IO.File]::Exists($case.Output)|Should -BeFalse
    }

    It 'requires an output file' {
        $result=Invoke-QuietTestScript -ScriptPath $entry -ArgumentList @('-TargetsOnly') -Environment @{NO_COLOR='1';GITHUB_OUTPUT=''}
        $result.ExitCode|Should -Not -Be 0
        ($result.Output+$result.Error)|Should -Match 'GitHubOutputPathRequired'
    }
}
