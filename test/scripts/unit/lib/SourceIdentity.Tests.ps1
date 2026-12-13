#requires -Version 7.6
BeforeAll {
    Import-Module ([IO.Path]::Combine($PSScriptRoot,'..','..','support','TestWorkspace.psm1')) -DisableNameChecking -ErrorAction Stop
    $identityModule = Import-QuietTestLibrary -Name 'SourceIdentity'
    $script:pesterAssembly = (Get-ChildItem -LiteralPath (Split-Path (Get-Module Pester).Path) -Recurse -Filter 'Pester.dll' -File |
        Where-Object { $_.FullName -match 'net8\.0' } | Select-Object -First 1).FullName

    function New-TestWorkspace {
        $root = [IO.Path]::Combine($TestDrive,'ws-'+[guid]::NewGuid().ToString('N'))
        $project = [IO.Path]::Combine($root,'src','Core','src','FrenchExDev2.QuietCli.Core.PoSh')
        [void][IO.Directory]::CreateDirectory($project)
        [IO.File]::WriteAllText([IO.Path]::Combine($root,'global.json'),'{"sdk":{"version":"10.0.100"}}',[Text.UTF8Encoding]::new($false))
        [IO.File]::WriteAllText([IO.Path]::Combine($root,'Directory.Packages.props'),'<Project><ItemGroup><PackageVersion Include="Newtonsoft.Json" Version="13.0.3" /></ItemGroup></Project>',[Text.UTF8Encoding]::new($false))
        [IO.File]::WriteAllText([IO.Path]::Combine($project,'Program.cs'),'class Program {}',[Text.UTF8Encoding]::new($false))
        [IO.File]::WriteAllText([IO.Path]::Combine($project,'Proj.csproj'),'<Project Sdk="Microsoft.NET.Sdk"><ItemGroup><Compile Include="Program.cs" /><PackageReference Include="Newtonsoft.Json" /></ItemGroup></Project>',[Text.UTF8Encoding]::new($false))
        [pscustomobject]@{ Root=$root; Project='src/Core/src/FrenchExDev2.QuietCli.Core.PoSh/Proj.csproj'; Directory=$project }
    }
}

Describe 'Get-QuietManifestDigest' {
    It 'is independent of record order and produces a 64-digit hex digest' {
        $a = [pscustomobject]@{Path='a.cs';SHA256='AA'}
        $b = [pscustomobject]@{Path='b.cs';SHA256='BB'}
        $forward = & $identityModule { param($files) Get-QuietManifestDigest $files } @($a,$b)
        $reverse = & $identityModule { param($files) Get-QuietManifestDigest $files } @($b,$a)
        $forward | Should -BeExactly $reverse
        $forward | Should -Match '\A[0-9A-F]{64}\z'
    }

    It 'changes when a path or a content hash changes' {
        $base = @([pscustomobject]@{Path='a.cs';SHA256='AA'})
        $renamed = @([pscustomobject]@{Path='b.cs';SHA256='AA'})
        $edited = @([pscustomobject]@{Path='a.cs';SHA256='AB'})
        $digest = & $identityModule { param($f) Get-QuietManifestDigest $f } $base
        (& $identityModule { param($f) Get-QuietManifestDigest $f } $renamed) | Should -Not -BeExactly $digest
        (& $identityModule { param($f) Get-QuietManifestDigest $f } $edited) | Should -Not -BeExactly $digest
    }
}

Describe 'Get-QuietSourceFiles' {
    BeforeEach {
        $script:tree = [IO.Path]::Combine($TestDrive,'tree-'+[guid]::NewGuid().ToString('N'))
        foreach ($dir in 'sub','scripts/lib','lib','.git','artifacts','bin','excluded') {
            [void][IO.Directory]::CreateDirectory([IO.Path]::Combine($script:tree,$dir))
        }
        foreach ($file in 'a.txt','sub/b.json','scripts/lib/r.psm1','lib/q.psm1','.git/config','artifacts/y.txt','bin/z.dll','x.json.bak-1','excluded/e.txt') {
            [IO.File]::WriteAllText([IO.Path]::Combine($script:tree,$file),'content')
        }
    }

    It 'lists source files in ordinal order with bytes and SHA-256, pruning generated and backup paths' {
        $files = @(& $identityModule { param($r) Get-QuietSourceFiles $r } $script:tree)
        @($files.Path) | Should -Be @('a.txt','excluded/e.txt','scripts/lib/r.psm1','sub/b.json')
        $files[0].Bytes | Should -Be 7
        $files[0].SHA256 | Should -Match '\A[0-9A-F]{64}\z'
    }

    It 'identifies every script helper, including non-ASCII names, and no generated library' {
        $root=[IO.Path]::Combine($TestDrive,'helpers-'+[guid]::NewGuid().ToString('N'))
        $expected=@(foreach($index in 1..16){'scripts/lib/module-é漢-'+$index+'.psm1'})
        foreach($relative in $expected+@('Core/lib/generated.dll','scripts/bin/generated.dll','scripts/obj/generated.dll','artifacts/result.json','.git/private')){
            $path=[IO.Path]::Combine($root,$relative)
            [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($path))
            [IO.File]::WriteAllText($path,"# $relative`n",[Text.UTF8Encoding]::new($false))
        }
        $files=@(& $identityModule { param($r) Get-QuietSourceFiles $r } $root)
        @($files.Path|Sort-Object)|Should -Be @($expected|Sort-Object)
        foreach($relative in $expected){
            $before=& $identityModule { param($r) Get-QuietManifestDigest @(Get-QuietSourceFiles $r) } $root
            [IO.File]::AppendAllText([IO.Path]::Combine($root,$relative),"# changed`n",[Text.UTF8Encoding]::new($false))
            (& $identityModule { param($r) Get-QuietManifestDigest @(Get-QuietSourceFiles $r) } $root)|Should -Not -BeExactly $before -Because $relative
        }
    }

    It 'excludes the named top-level children' {
        $files = @(& $identityModule { param($r) Get-QuietSourceFiles $r @('excluded') } $script:tree)
        @($files.Path) | Should -Not -Contain 'excluded/e.txt'
        @($files.Path) | Should -Contain 'a.txt'
    }

    It 'rejects a reparse point such as a directory junction' -Skip:(-not $IsWindows) {
        New-Item -ItemType Junction -Path ([IO.Path]::Combine($script:tree,'link')) -Target ([IO.Path]::Combine($script:tree,'sub')) | Out-Null
        { & $identityModule { param($r) Get-QuietSourceFiles $r } $script:tree } | Should -Throw '*SourceLinkNotAllowed*'
    }
}

Describe 'Read-QuietRepositoryValue' {
    BeforeEach {
        Mock Invoke-CiProcess -ModuleName 'SourceIdentity' {
            $script:gitArguments = @($ArgumentList)
            if ($script:gitOutcome -eq 'Success') { & $OnOutput @{Stream='stdout';Text="abc123`n"} $State }
            @{Outcome=$script:gitOutcome;ExitCode=0}
        }
        $script:gitOutcome = 'Success'
    }

    It 'returns the trimmed Git output and passes the checkout as safe.directory' {
        $value = & $identityModule { param($p) Read-QuietRepositoryValue $p @('rev-parse','--verify','HEAD') } $TestDrive
        $value | Should -BeExactly 'abc123'
        $script:gitArguments[0] | Should -BeExactly '-c'
        $script:gitArguments[1] | Should -Be ('safe.directory=' + [IO.Path]::GetFullPath($TestDrive))
        $script:gitArguments[2..4] -join ' ' | Should -BeExactly 'rev-parse --verify HEAD'
    }

    It 'returns null for an unborn or failed revision instead of a fabricated value' {
        $script:gitOutcome = 'Failed'
        (& $identityModule { param($p) Read-QuietRepositoryValue $p @('rev-parse','--verify','HEAD') } $TestDrive) | Should -BeNullOrEmpty
    }
}

Describe 'Get-QuietBinaryInputs' {
    BeforeEach {
        $script:ws = New-TestWorkspace
    }

    It 'lists the project sources, global.json and the effective package declarations' {
        $inputs = @(& $identityModule { param($w,$p) Get-QuietBinaryInputs $w $p } $script:ws.Root $script:ws.Project)
        $paths = @($inputs.Path)
        $paths | Should -Contain 'src/Core/src/FrenchExDev2.QuietCli.Core.PoSh/Program.cs'
        $paths | Should -Contain 'global.json'
        $packages = $inputs | Where-Object Path -EQ 'Directory.Packages.props'
        $packages.HashKind | Should -BeExactly 'EffectivePackageDeclarations'
        $packages.SHA256 | Should -Match '\A[0-9A-F]{64}\z'
    }

    It 'rejects a DTD before resolving any reference' {
        [IO.File]::WriteAllText([IO.Path]::Combine($script:ws.Directory,'Proj.csproj'),'<!DOCTYPE Project><Project Sdk="Microsoft.NET.Sdk" />')
        { & $identityModule { param($w,$p) Get-QuietBinaryInputs $w $p } $script:ws.Root $script:ws.Project } | Should -Throw '*BinaryInputDtdRejected*'
    }

    It 'rejects a compile item that uses a wildcard' {
        [IO.File]::WriteAllText([IO.Path]::Combine($script:ws.Directory,'Proj.csproj'),'<Project Sdk="Microsoft.NET.Sdk"><ItemGroup><Compile Include="*.cs" /></ItemGroup></Project>')
        { & $identityModule { param($w,$p) Get-QuietBinaryInputs $w $p } $script:ws.Root $script:ws.Project } | Should -Throw '*BinaryInputExpressionUnsupported*'
    }

    It 'rejects a project reference that leaves the workspace' {
        [IO.File]::WriteAllText([IO.Path]::Combine($script:ws.Directory,'Proj.csproj'),'<Project Sdk="Microsoft.NET.Sdk"><ItemGroup><ProjectReference Include="..\..\..\..\..\..\..\..\..\outside.csproj" /></ItemGroup></Project>')
        { & $identityModule { param($w,$p) Get-QuietBinaryInputs $w $p } $script:ws.Root $script:ws.Project } | Should -Throw '*BinaryInputOutsideWorkspace*'
    }
}

Describe 'Write-QuietBuildManifest and Test-QuietBuildManifest' {
    BeforeEach {
        $script:ws = New-TestWorkspace
        $script:output = 'src/Core/src/FrenchExDev2.QuietCli.Core.PoSh/lib/inprocess'
        $script:outputDirectory = [IO.Path]::Combine($script:ws.Root,'src','Core','src','FrenchExDev2.QuietCli.Core.PoSh','lib','inprocess')
        [void][IO.Directory]::CreateDirectory($script:outputDirectory)
        Copy-Item -LiteralPath $script:pesterAssembly -Destination ([IO.Path]::Combine($script:outputDirectory,'QuietCli.Engine.dll'))
        $script:inputs = @(& $identityModule { param($w,$p) Get-QuietBinaryInputs $w $p } $script:ws.Root $script:ws.Project)
    }

    It 'records the source digest and the output binaries, then verifies them' {
        & $identityModule { param($w,$p,$o,$i) Write-QuietBuildManifest -WorkspaceRoot $w -Project $p -Output $o -Inputs $i } $script:ws.Root $script:ws.Project $script:output $script:inputs

        $manifest = & $identityModule { param($w,$o) Test-QuietBuildManifest $w $o } $script:ws.Root $script:output
        $manifest.SchemaVersion | Should -Be 1
        $manifest.Project | Should -BeExactly $script:ws.Project
        $manifest.SourceSHA256 | Should -BeExactly (& $identityModule { param($i) Get-QuietManifestDigest $i } $script:inputs)
        @($manifest.Binaries.Path) | Should -Be @('QuietCli.Engine.dll')
    }

    It 'rejects a binary modified after the manifest was written' {
        & $identityModule { param($w,$p,$o,$i) Write-QuietBuildManifest -WorkspaceRoot $w -Project $p -Output $o -Inputs $i } $script:ws.Root $script:ws.Project $script:output $script:inputs
        [IO.File]::AppendAllText([IO.Path]::Combine($script:outputDirectory,'QuietCli.Engine.dll'),'tamper')
        { & $identityModule { param($w,$o) Test-QuietBuildManifest $w $o } $script:ws.Root $script:output } | Should -Throw '*BuildBinaryMismatch*'
    }

    It 'rejects output built from sources that changed since they were captured' {
        & $identityModule { param($w,$p,$o,$i) Write-QuietBuildManifest -WorkspaceRoot $w -Project $p -Output $o -Inputs $i } $script:ws.Root $script:ws.Project $script:output $script:inputs
        [IO.File]::WriteAllText([IO.Path]::Combine($script:ws.Directory,'Program.cs'),'class Changed {}')
        { & $identityModule { param($w,$o) Test-QuietBuildManifest $w $o } $script:ws.Root $script:output } | Should -Throw '*StaleBuild*'
    }

    It 'treats a changed central package declaration as stale until it is restored' {
        & $identityModule { param($w,$p,$o,$i) Write-QuietBuildManifest -WorkspaceRoot $w -Project $p -Output $o -Inputs $i } $script:ws.Root $script:ws.Project $script:output $script:inputs
        $packages=[IO.Path]::Combine($script:ws.Root,'Directory.Packages.props')
        $original=[IO.File]::ReadAllBytes($packages)
        [IO.File]::WriteAllText($packages,'<Project><!-- changed dependency declaration --></Project>',[Text.UTF8Encoding]::new($false))
        { & $identityModule { param($w,$o) Test-QuietBuildManifest $w $o } $script:ws.Root $script:output } | Should -Throw '*StaleBuild*'
        [IO.File]::WriteAllBytes($packages,$original)
        (& $identityModule { param($w,$o) Test-QuietBuildManifest $w $o } $script:ws.Root $script:output).Project | Should -BeExactly $script:ws.Project
    }

    It 'refuses to record a manifest when the sources changed during the build' {
        [IO.File]::WriteAllText([IO.Path]::Combine($script:ws.Directory,'Program.cs'),'class Edited {}')
        { & $identityModule { param($w,$p,$o,$i) Write-QuietBuildManifest -WorkspaceRoot $w -Project $p -Output $o -Inputs $i } $script:ws.Root $script:ws.Project $script:output $script:inputs } |
            Should -Throw '*SourcesChangedDuringBuild*'
    }

    It 'requires a ReadyToRun native header when ReadyToRun is declared' {
        { & $identityModule { param($w,$p,$o,$i) Write-QuietBuildManifest -WorkspaceRoot $w -Project $p -Output $o -Inputs $i -ReadyToRun } $script:ws.Root $script:ws.Project $script:output $script:inputs } |
            Should -Throw '*ReadyToRunImageMissing*'
    }

    It 'reports a missing manifest' {
        { & $identityModule { param($w,$o) Test-QuietBuildManifest $w $o } $script:ws.Root $script:output } | Should -Throw '*BuildManifestMissing*'
    }
}

Describe 'Get-QuietWorkspaceIdentity' {
    It 'requires discovered project manifests before recording an identity' {
        $root = [IO.Path]::Combine($TestDrive,'plain-'+[guid]::NewGuid().ToString('N'))
        [void][IO.Directory]::CreateDirectory($root)
        [IO.File]::WriteAllText([IO.Path]::Combine($root,'README.md'),'# plain')

        { & $identityModule { param($w) Get-QuietWorkspaceIdentity -WorkspaceRoot $w } $root } | Should -Throw '*WorkspaceProjectsNotFound*'
    }
}
