#requires -Version 7.6

BeforeAll {
    foreach ($helper in @('TestWorkspace', 'Generators', 'Property')) {
        Import-Module ([IO.Path]::Combine($PSScriptRoot, '..', '..', 'support', "$helper.psm1")) -DisableNameChecking -ErrorAction Stop
    }
    $null = Import-QuietTestLibrary -Name Sync-DocsCredits
    $null = Import-QuietTestLibrary -Name ResourceDocumentation
    $seed = Get-QuietTestSeed
}

Describe 'Credits for documentation files' {
    BeforeEach {
        $fixture = [IO.Path]::Combine($TestDrive, [guid]::NewGuid().ToString('N'))
        $docs = [IO.Path]::Combine($fixture, 'docs')
        $null = [IO.Directory]::CreateDirectory($docs)
        $credits = New-QuietTestFile ([IO.Path]::Combine($fixture, 'CREDITS.md')) '# Credits'
        $arguments = @{ RootPath = $fixture; DocsPath = $docs; CreditsPath = $credits }
    }

    It 'covers Markdown throughout docs and ignores files outside docs and root README files' {
        $null = Invoke-QuietProperty -Name 'credits for docs Markdown' -Seed $seed -Count 8 -Generator {
            param($random)
            New-QuietRandomString $random -Alphabet 'abcxyz01234 -é' -MinLength 1 -MaxLength 16
        } -Property {
            param($name)
            $caseRoot = [IO.Path]::Combine($fixture, [guid]::NewGuid().ToString('N'))
            $caseDocs = [IO.Path]::Combine($caseRoot, 'docs')
            $null = [IO.Directory]::CreateDirectory($caseDocs)
            $caseCredits = New-QuietTestFile ([IO.Path]::Combine($caseRoot, 'CREDITS.md')) '# Credits'
            $caseArguments = @{ RootPath = $caseRoot; DocsPath = $caseDocs; CreditsPath = $caseCredits }
            $guide = New-QuietTestFile ([IO.Path]::Combine($caseDocs, 'nested', ($name + '.md'))) '# Guide'
            $rootReadme = New-QuietTestFile ([IO.Path]::Combine($caseRoot, 'README-guide.md')) '# Root README'
            $excluded = @(
                New-QuietTestFile ([IO.Path]::Combine($caseRoot, 'notes.md')) '# Other root Markdown'
                New-QuietTestFile ([IO.Path]::Combine($caseRoot, 'readmes', 'README-legacy.md')) '# Legacy'
                New-QuietTestFile ([IO.Path]::Combine($caseDocs, 'nested', 'notes.txt')) '# Not Markdown'
            )

            { Invoke-QuietScriptSyncDocsCredits @caseArguments -Apply -WhatIf } | Should -Throw '*DocsCreditsNonCompliant*'
            [IO.File]::ReadAllText($guide, [Text.Encoding]::UTF8) | Should -BeExactly '# Guide'

            $null = Invoke-QuietScriptSyncDocsCredits @caseArguments -Apply -Confirm:$false
            $report = @(Invoke-QuietScriptSyncDocsCredits @caseArguments -NoRecurse)
            $report.Count | Should -Be 1
            @($report | Where-Object Path -EQ $guide).Count | Should -Be 0
            ($report | Where-Object Path -EQ $rootReadme).State | Should -BeExactly 'UpToDate'
            $report = @(Invoke-QuietScriptSyncDocsCredits @caseArguments)
            $report.Count | Should -Be 2 -Because ($report.Path -join ', ')
            ($report | Where-Object Path -EQ $guide).State | Should -BeExactly 'UpToDate'
            ($report | Where-Object Path -EQ $rootReadme).State | Should -BeExactly 'UpToDate'
            @($report | Where-Object Path -In $excluded).Count | Should -Be 0
            [IO.File]::ReadAllText($guide, [Text.Encoding]::UTF8) | Should -Match '\[CREDITS\.md\]\(\.\./\.\./CREDITS\.md\)'
        }
    }

    It 'accepts a fixture without additional documents' {
        @(Invoke-QuietScriptSyncDocsCredits @arguments).Count | Should -Be 0
    }
}

Describe 'Resource inventory links' {
    It 'links to the relocated guide and root credits when the workspace declares Core resources' {
        $root = [IO.Path]::Combine($TestDrive, 'inventory')
        $module = [IO.Path]::Combine($root, 'src/Core/src/FrenchExDev2.QuietCli.Core.PoSh')
        $null = New-QuietTestFile ([IO.Path]::Combine($module, 'resources/dependencies.lock.json')) '{"Files":[],"Packages":[]}'

        $body = Get-QuietResourceDocumentation -WorkspaceRoot $root
        $body.TrimEnd().Split("`n")[-1] | Should -BeExactly '[Resource contract](../README-resources.md) · [CREDITS.md](../../CREDITS.md).'
    }
}
