#requires -Version 7.6
BeforeAll {
    Import-Module ([IO.Path]::Combine($PSScriptRoot,'..','..','support','TestWorkspace.psm1')) -DisableNameChecking -ErrorAction Stop
    $null=Import-QuietTestLibrary -Name Resources
    function New-ResourceFixture {
        param([string]$RelativePath='resources/fixture.bin',[string]$Package='fixture-package',[byte[]]$Bytes=@(1,2,3))
        $root=[IO.Path]::Combine($TestDrive,('resource-'+[guid]::NewGuid().ToString('N')))
        $module=[IO.Path]::Combine($root,'FrenchExDev2.QuietCli.Core.PoSh')
        $resource=[IO.Path]::Combine($module,$RelativePath)
        [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($resource))
        [IO.File]::WriteAllBytes($resource,$Bytes)
        $hash=(Get-FileHash -LiteralPath $resource -Algorithm SHA256).Hash
        $lock=[ordered]@{SchemaVersion=1;Files=@(@{Path=$RelativePath;SHA256=$hash;Package=$Package});Packages=@()}
        [IO.File]::WriteAllText([IO.Path]::Combine($module,'resources','dependencies.lock.json'),($lock|ConvertTo-Json -Depth 5),[Text.UTF8Encoding]::new($false))
        [pscustomobject]@{Root=$root;Path=$resource;Bytes=$Bytes;RelativePath=$RelativePath;Hash=$hash}
    }
}

Describe 'Assert-QuietResource' {
    It 'returns Ready only for an exactly declared file with matching bytes' {
        $fixture=New-ResourceFixture
        $result=Assert-QuietResource -WorkspaceRoot $fixture.Root -RelativePath $fixture.RelativePath
        $result.State|Should -BeExactly 'Ready'
        $result.SHA256|Should -BeExactly $fixture.Hash
        $result.Restored|Should -BeFalse
        $result.Loaded|Should -BeFalse
    }

    It 'rejects undeclared paths, traversal and duplicate declarations' {
        $fixture=New-ResourceFixture
        {Assert-QuietResource -WorkspaceRoot $fixture.Root -RelativePath 'resources/other.bin'}|Should -Throw -ExpectedMessage 'ResourceNotDeclared: resources/other.bin'
        {Assert-QuietResource -WorkspaceRoot $fixture.Root -RelativePath 'resources/../escape.bin'}|Should -Throw -ExpectedMessage 'ResourceNotDeclared: resources/../escape.bin'
        $module=[IO.Path]::GetDirectoryName([IO.Path]::GetDirectoryName($fixture.Path))
        $lock=[IO.File]::ReadAllText([IO.Path]::Combine($module,'resources','dependencies.lock.json'))|ConvertFrom-Json
        $lock.Files=@($lock.Files)+@($lock.Files[0])
        [IO.File]::WriteAllText([IO.Path]::Combine($module,'resources','dependencies.lock.json'),($lock|ConvertTo-Json -Depth 5),[Text.UTF8Encoding]::new($false))
        {Assert-QuietResource -WorkspaceRoot $fixture.Root -RelativePath $fixture.RelativePath}|Should -Throw -ExpectedMessage ('ResourceNotDeclared: '+$fixture.RelativePath)
    }

    It 'previews restoration for missing and checksum-mismatched package resources without writing' {
        $missing=New-ResourceFixture
        [IO.File]::Delete($missing.Path)
        $preview=Assert-QuietResource -WorkspaceRoot $missing.Root -RelativePath $missing.RelativePath -WhatIf
        $preview.State|Should -BeExactly 'Planned'
        (Test-Path -LiteralPath $missing.Path)|Should -BeFalse

        $mismatch=New-ResourceFixture
        [IO.File]::WriteAllBytes($mismatch.Path,[byte[]]@(9,8,7))
        $before=[IO.File]::ReadAllBytes($mismatch.Path)
        $preview=Assert-QuietResource -WorkspaceRoot $mismatch.Root -RelativePath $mismatch.RelativePath -WhatIf
        $preview.State|Should -BeExactly 'Planned'
        [Convert]::ToBase64String([IO.File]::ReadAllBytes($mismatch.Path))|Should -BeExactly ([Convert]::ToBase64String($before))
    }

    It 'never restores a missing source-built PTY resource' {
        $fixture=New-ResourceFixture -RelativePath 'resources/pty/bridge.dll' -Package 'quietcli-pty'
        [IO.File]::Delete($fixture.Path)
        {Assert-QuietResource -WorkspaceRoot $fixture.Root -RelativePath $fixture.RelativePath}|Should -Throw -ExpectedMessage 'SourceBuiltResourceMissing:*'
    }

    It 'rejects a preloaded type whose assembly does not match the pinned resource' {
        $fixture=New-ResourceFixture
        {Assert-QuietResource -WorkspaceRoot $fixture.Root -RelativePath $fixture.RelativePath -AssemblyType System.Xml.XmlDocument}|Should -Throw -ExpectedMessage 'ResourceAssemblyConflict:*'
    }
}
