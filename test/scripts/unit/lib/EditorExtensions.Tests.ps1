#requires -Version 7.6
BeforeAll {
    Import-Module ([IO.Path]::Combine($PSScriptRoot,'..','..','support','TestWorkspace.psm1')) -DisableNameChecking -ErrorAction Stop
    $null=Import-QuietTestLibrary -Name 'EditorExtensions'
    # Identifiers and versions that no real editor registry holds, so the user's own extensions never leak into a result.
    $script:fixtureLines=@('Zeta.Fixture-Tool@1.2.3','alpha.fixture@0.0.1-beta.2','','  ')
    $script:cli=[pscustomobject]@{FilePath='C:\editor\Code.exe';PrefixArguments=@('C:\editor\resources\app\out\cli.js');Channel='Stable';Windows=$true}
    $script:newManifest={
        param($Document)
        $path=[IO.Path]::Combine($TestDrive,'extensions-'+[guid]::NewGuid().ToString('N')+'.json')
        [IO.File]::WriteAllText($path,($Document|ConvertTo-Json -Depth 6))
        $path
    }
}

Describe 'ConvertFrom-EditorExtensionList' {
    It 'returns lowercase identifiers sorted, skipping blank lines' {
        $entries=@(ConvertFrom-EditorExtensionList $script:fixtureLines)
        $entries.Id|Should -Be @('alpha.fixture','zeta.fixture-tool')
        $entries[0].InstalledVersion|Should -BeExactly '0.0.1-beta.2'
        $entries[1].PreRelease|Should -BeFalse
        @(ConvertFrom-EditorExtensionList @())|Should -HaveCount 0
    }

    It 'rejects the record <Line>' -ForEach @(
        @{Line='noversion.id'},@{Line='nopublisher@1.0.0'},@{Line='a.b@1.0'},@{Line='a.b@1.0.0 --force'},@{Line='-a.b@1.0.0'},@{Line='../x.y@1.0.0'},@{Line='a.b@1.0.0@2'}
    ) {
        {ConvertFrom-EditorExtensionList @($Line)}|Should -Throw -ExpectedMessage "EditorExtensionRecordInvalid: $Line"
    }

    It 'rejects an identifier listed twice in any case' {
        {ConvertFrom-EditorExtensionList @('A.b@1.0.0','a.B@2.0.0')}|Should -Throw -ExpectedMessage 'EditorExtensionDuplicate: a.b'
    }

    It 'keeps generated identifiers and versions and rejects them with an injected argument, a line break or a path' {
        Import-Module ([IO.Path]::Combine($PSScriptRoot,'..','..','support','Generators.psm1')) -Force -DisableNameChecking -ErrorAction Stop
        Import-Module ([IO.Path]::Combine($PSScriptRoot,'..','..','support','Property.psm1')) -Force -DisableNameChecking -ErrorAction Stop
        $null=Invoke-QuietProperty -Name 'editor-extension-records' -Seed (Get-QuietTestSeed) -Count 250 -Generator {
            param($random)
            [pscustomobject]@{Id=('Publisher'+$random.Next(0,99999)+'.extension-'+$random.Next(0,9999));Version=('1.'+$random.Next(0,500)+'.'+$random.Next(0,500))}
        } -Property {
            param($case)
            $records=@(ConvertFrom-EditorExtensionList @($case.Id+'@'+$case.Version))
            if($records.Count -ne 1 -or $records[0].Id -cne $case.Id.ToLowerInvariant() -or $records[0].InstalledVersion -cne $case.Version){return $false}
            foreach($bad in @(($case.Id+' --uninstall-extension@'+$case.Version),($case.Id+"`n@"+$case.Version),('../'+$case.Id+'@'+$case.Version))){
                $rejected=$false;try{$null=ConvertFrom-EditorExtensionList @($bad)}catch{$rejected=$true}
                if(!$rejected){return $false}
            }
            $true
        }
    }

    It 'accepts 4096 records and rejects more' {
        @(ConvertFrom-EditorExtensionList @(1..4096|ForEach-Object {"p.e$_@1.0.0"}))|Should -HaveCount 4096
        {ConvertFrom-EditorExtensionList @(1..4097|ForEach-Object {"p.e$_@1.0.0"})}|Should -Throw -ExpectedMessage 'EditorExtensionCountExceeded'
    }
}

Describe 'Read-EditorExtensionManifest' {
    It 'returns the validated entries with their prerelease preference' {
        $path=& $script:newManifest ([ordered]@{SchemaVersion=1;Extensions=@(@{Id='Zeta.Tool';InstalledVersion='1.0.0';PreRelease=$true},@{Id='alpha.tool';InstalledVersion='2.0.0';PreRelease=$false})})
        $entries=@(Read-EditorExtensionManifest $path)
        $entries.Id|Should -Be @('alpha.tool','zeta.tool')
        $entries[1].PreRelease|Should -BeTrue
        $entries[0].PreRelease|Should -BeFalse
    }

    It 'rejects <Case>' -ForEach @(
        @{Case='another schema';Document=@{SchemaVersion=2;Extensions=@()};Error='EditorExtensionManifestInvalid'}
        @{Case='missing extensions';Document=@{SchemaVersion=1};Error='EditorExtensionManifestInvalid'}
        @{Case='an extensions object';Document=@{SchemaVersion=1;Extensions=@{Id='a.b'}};Error='EditorExtensionManifestInvalid'}
        @{Case='an entry without preference';Document=@{SchemaVersion=1;Extensions=@(@{Id='a.b';InstalledVersion='1.0.0'})};Error='EditorExtensionManifestEntryInvalid'}
        @{Case='a string preference';Document=@{SchemaVersion=1;Extensions=@(@{Id='a.b';InstalledVersion='1.0.0';PreRelease='true'})};Error='EditorExtensionManifestEntryInvalid'}
        @{Case='a numeric version';Document=@{SchemaVersion=1;Extensions=@(@{Id='a.b';InstalledVersion=1;PreRelease=$false})};Error='EditorExtensionManifestEntryInvalid'}
        @{Case='an identifier that is an option';Document=@{SchemaVersion=1;Extensions=@(@{Id='--force a.b';InstalledVersion='1.0.0';PreRelease=$false})};Error='EditorExtensionRecordInvalid*'}
    ) {
        $path=& $script:newManifest $Document
        {Read-EditorExtensionManifest $path}|Should -Throw -ExpectedMessage $Error
    }

    It 'rejects a manifest larger than 4 MiB before parsing it' {
        $path=[IO.Path]::Combine($TestDrive,'large.json')
        [IO.File]::WriteAllText($path,'{"SchemaVersion":1,"Extensions":[]}'+(' '*4194304))
        {Read-EditorExtensionManifest $path}|Should -Throw -ExpectedMessage 'EditorExtensionManifestTooLarge'
    }
}

Describe 'Export-EditorExtensionManifest' {
    BeforeEach {
        $script:listed=$script:fixtureLines
        $script:calls=[Collections.Generic.List[string]]::new()
        $script:electron=[Collections.Generic.List[object]]::new()
        Mock Invoke-CiProcess -ModuleName EditorExtensions {
            $script:calls.Add($ArgumentList -join ' ')
            $script:electron.Add($env:ELECTRON_RUN_AS_NODE)
            $lines=if($ArgumentList -ccontains '--version'){@('1.99.0','commit')}else{$script:listed}
            foreach($line in $lines){& $OnOutput ([pscustomobject]@{Stream='stdout';Text=$line}) $State}
            [pscustomobject]@{Outcome='Success';ExitCode=0}
        }
        $target=[IO.Path]::Combine($TestDrive,'export-'+[guid]::NewGuid().ToString('N'),'editor.json')
    }

    It 'writes the identifiers, versions and source editor without running anything before approval' {
        $planned=Export-EditorExtensionManifest $script:cli $target {$false}
        $planned.State|Should -BeExactly 'Planned'
        $script:calls|Should -HaveCount 0
        $result=Export-EditorExtensionManifest $script:cli $target {param($Target,$Action) $Target -ceq $target -and $Action -ceq 'Export Stable extension inventory'}
        $result.State|Should -BeExactly 'Success'
        $result.Count|Should -Be 2
        $text=[IO.File]::ReadAllText($target)
        $text|Should -Not -Match "`r"
        $document=$text|ConvertFrom-Json
        $document.SourceEditor|Should -BeExactly 'Stable'
        $document.SourceEditorVersion|Should -BeExactly '1.99.0'
        $document.Extensions.Id|Should -Be @('alpha.fixture','zeta.fixture-tool')
        @(Read-EditorExtensionManifest $target)|Should -HaveCount 2 -Because 'an export is readable as a manifest'
        $script:calls[0]|Should -BeExactly 'C:\editor\resources\app\out\cli.js --list-extensions --show-versions'
    }

    It 'runs the Windows CLI as Node and restores the Electron variables' {
        $env:ELECTRON_RUN_AS_NODE=$null;$env:VSCODE_DEV='kept'
        try{
            $null=Export-EditorExtensionManifest $script:cli $target {$true}
            $script:electron|Should -Be @('1','1')
            $env:ELECTRON_RUN_AS_NODE|Should -BeNullOrEmpty
            $env:VSCODE_DEV|Should -BeExactly 'kept'
        }finally{$env:VSCODE_DEV=$null}
    }

    It 'refuses to replace the saved inventory with an empty export' {
        $null=New-QuietTestFile $target 'previous'
        $script:listed=@()
        {Export-EditorExtensionManifest $script:cli $target {$true}}|Should -Throw -ExpectedMessage 'EditorExtensionExportEmpty*'
        [IO.File]::ReadAllText($target)|Should -BeExactly 'previous'
    }

    It 'reports a failing CLI with its diagnostics and restores the environment' {
        Mock Invoke-CiProcess -ModuleName EditorExtensions {
            & $OnOutput ([pscustomobject]@{Stream='stderr';Text='bad flag'}) $State
            [pscustomobject]@{Outcome='Failed';ExitCode=2}
        }
        $env:ELECTRON_RUN_AS_NODE=$null
        {Export-EditorExtensionManifest $script:cli $target {$true}}|Should -Throw -ExpectedMessage 'EditorCliFailed: exit 2; bad flag; '
        $env:ELECTRON_RUN_AS_NODE|Should -BeNullOrEmpty
    }

    It 'bounds the CLI output' {
        $script:listed=@(1..8193|ForEach-Object {"p.e$_@1.0.0"})
        {Export-EditorExtensionManifest $script:cli $target {$true}}|Should -Throw -ExpectedMessage '*EditorCliOutputLimitExceeded*'
    }
}

Describe 'Sync-EditorExtensionManifest' {
    BeforeEach {
        $script:installedLines=@('alpha.tool@1.0.0')
        $script:failing=@()
        $script:installs=[Collections.Generic.List[string]]::new()
        Mock Invoke-CiProcess -ModuleName EditorExtensions {
            $arguments=@($ArgumentList|Select-Object -Skip 1)
            if($arguments[0] -ceq '--list-extensions'){foreach($line in $script:installedLines){& $OnOutput ([pscustomobject]@{Stream='stdout';Text=$line}) $State};return [pscustomobject]@{Outcome='Success';ExitCode=0}}
            $script:installs.Add($arguments -join ' ')
            [pscustomobject]@{Outcome=$(if($arguments[1] -cin $script:failing){'Failed'}else{'Success'});ExitCode=0}
        }
        $script:entries=@(
            [pscustomobject]@{Id='alpha.tool';InstalledVersion='1.0.0';PreRelease=$false}
            [pscustomobject]@{Id='beta.tool';InstalledVersion='2.0.0';PreRelease=$true}
        )
    }

    It 'installs only the missing extensions, including required ones, and respects prerelease preferences' {
        $result=Sync-EditorExtensionManifest -Cli $script:cli -Entries $script:entries -AdditionalExtension 'Gamma.Tool','alpha.tool' -ShouldApply {$true}
        $result.State|Should -BeExactly 'Success'
        $result.Results.Id|Should -Be @('alpha.tool','beta.tool','gamma.tool')
        $result.Results.State|Should -Be @('AlreadyInstalled','Success','Success')
        $script:installs|Should -Be @('--install-extension beta.tool --pre-release','--install-extension gamma.tool')
    }

    It 'forces the latest version of every listed extension with Update' {
        $result=Sync-EditorExtensionManifest -Cli $script:cli -Entries $script:entries -Update -ShouldApply {$true}
        $result.Results.Action|Should -Be @('EnsureLatest','EnsureLatest')
        $script:installs|Should -Be @('--install-extension alpha.tool --force','--install-extension beta.tool --force --pre-release')
    }

    It 'plans without starting the editor under Preview' {
        $result=Sync-EditorExtensionManifest -Cli $script:cli -Entries $script:entries -ShouldApply {$true} -Preview
        $result.State|Should -BeExactly 'Planned'
        $result.Results.State|Should -Be @('Planned','Planned')
        Should -Invoke Invoke-CiProcess -ModuleName EditorExtensions -Exactly 0
    }

    It 'plans without starting the editor under Preview even when approval would be given' {
        foreach($approval in @({$true},{$false})){
            $result=Sync-EditorExtensionManifest -Cli $script:cli -Entries $script:entries -Update -Preview -ShouldApply $approval
            $result.State|Should -BeExactly 'Planned'
        }
        Should -Invoke Invoke-CiProcess -ModuleName EditorExtensions -Exactly 0
    }

    It 'plans the extensions whose installation is declined' {
        $script:asked=[Collections.Generic.List[string]]::new()
        $result=Sync-EditorExtensionManifest -Cli $script:cli -Entries $script:entries -ShouldApply {param($Target,$Action) $script:asked.Add("$Target $Action");$false}
        $result.State|Should -BeExactly 'Planned'
        $script:asked|Should -Be @('Stable/beta.tool InstallMissing')
        $script:installs|Should -HaveCount 0
    }

    It 'continues after a failed installation and reports it' {
        $script:failing=@('beta.tool')
        $result=Sync-EditorExtensionManifest -Cli $script:cli -Entries $script:entries -AdditionalExtension 'gamma.tool' -ShouldApply {$true}
        $result.State|Should -BeExactly 'Failed'
        $result.Failed|Should -Be 1
        ($result.Results|Where-Object Id -EQ 'beta.tool').Error|Should -BeLike 'EditorCliFailed: exit 0*'
        ($result.Results|Where-Object Id -EQ 'gamma.tool').State|Should -BeExactly 'Success'
    }

    It 'rejects an invalid required identifier' {
        {Sync-EditorExtensionManifest -Cli $script:cli -Entries @() -AdditionalExtension '--force' -ShouldApply {$true} -Preview}|Should -Throw -ExpectedMessage 'EditorExtensionRecordInvalid*'
    }
}

Describe 'Resolve-DevelopmentEditorCli' {
    BeforeEach {
        $base=[IO.Path]::Combine($TestDrive,'code-'+[guid]::NewGuid().ToString('N'))
    }

    It 'requires an existing editor' {
        {Resolve-DevelopmentEditorCli -EditorPath ([IO.Path]::Combine($base,'Code.exe'))}|Should -Throw -ExpectedMessage 'EditorExecutableNotFound: Stable; supply -EditorPath.'
        {Resolve-DevelopmentEditorCli -Insiders -EditorPath ([IO.Path]::Combine($base,'missing'))}|Should -Throw -ExpectedMessage 'EditorExecutableNotFound: Insiders; supply -EditorPath.'
    }

    It 'runs the Linux CLI directly' -Skip:$IsWindows {
        $editor=New-QuietTestFile ([IO.Path]::Combine($base,'code')) ''
        $cli=Resolve-DevelopmentEditorCli -EditorPath $editor
        $cli.FilePath|Should -BeExactly $editor
        $cli.PrefixArguments|Should -HaveCount 0
        $cli.Windows|Should -BeFalse
    }

    Context 'on Windows' -Skip:(!$IsWindows) {
        It 'uses the CLI script beside the native executable' {
            $editor=New-QuietTestFile ([IO.Path]::Combine($base,'Code.exe')) ''
            $script=New-QuietTestFile ([IO.Path]::Combine($base,'resources','app','out','cli.js')) ''
            $cli=Resolve-DevelopmentEditorCli -EditorPath $editor
            # The library composes the script path with forward slashes, which Windows accepts; the resolved file is what matters.
            [IO.Path]::GetFullPath($cli.PrefixArguments[0])|Should -BeExactly $script
            $cli.Channel|Should -BeExactly 'Stable'
            $cli.Windows|Should -BeTrue
        }

        It 'follows the versioned CLI named by the channel wrapper' {
            $editor=New-QuietTestFile ([IO.Path]::Combine($base,'Code - Insiders.exe')) ''
            $null=New-QuietTestFile ([IO.Path]::Combine($base,'old1','resources','app','out','cli.js')) ''
            $script=New-QuietTestFile ([IO.Path]::Combine($base,'abc123','resources','app','out','cli.js')) ''
            $null=New-QuietTestFile ([IO.Path]::Combine($base,'bin','code-insiders.cmd')) "@echo off`r`n`"%~dp0..\Code - Insiders.exe`" `"%~dp0..\abc123\resources\app\out\cli.js`" %*`r`n"
            (Resolve-DevelopmentEditorCli -Insiders -EditorPath $editor).PrefixArguments|Should -Be @($script)
        }

        It 'selects the only versioned CLI without a usable wrapper, and refuses to guess between several' {
            $editor=New-QuietTestFile ([IO.Path]::Combine($base,'Code.exe')) ''
            $null=New-QuietTestFile ([IO.Path]::Combine($base,'bin','code.cmd')) '"%~dp0..\..\outside\resources\app\out\cli.js"'
            $script=New-QuietTestFile ([IO.Path]::Combine($base,'v1','resources','app','out','cli.js')) ''
            [IO.Path]::GetFullPath((Resolve-DevelopmentEditorCli -EditorPath $editor).PrefixArguments[0])|Should -BeExactly $script
            $null=New-QuietTestFile ([IO.Path]::Combine($base,'v2','resources','app','out','cli.js')) ''
            {Resolve-DevelopmentEditorCli -EditorPath $editor}|Should -Throw -ExpectedMessage 'EditorCliLayoutAmbiguous*'
        }

        It 'requires the native executable rather than a CMD wrapper' {
            $wrapper=New-QuietTestFile ([IO.Path]::Combine($base,'bin','code.cmd')) ''
            {Resolve-DevelopmentEditorCli -EditorPath $wrapper}|Should -Throw -ExpectedMessage 'EditorNativeExecutableRequired*'
        }
    }
}
