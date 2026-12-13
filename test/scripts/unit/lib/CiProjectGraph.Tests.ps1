#requires -Version 7.6
BeforeAll {
    Import-Module ([IO.Path]::Combine($PSScriptRoot,'..','..','support','TestWorkspace.psm1')) -DisableNameChecking -ErrorAction Stop
    $graphModule = Import-QuietTestLibrary -Name 'CiProjectGraph'
    $null = Import-QuietTestLibrary -Name 'Ci.Process'
}

Describe 'Read-QuietBuildXml' {
    It 'treats an empty baseline as an empty Project document' {
        $xml = & $graphModule { Read-QuietBuildXml '' }
        $xml.DocumentElement.LocalName | Should -BeExactly 'Project'
        $xml.DocumentElement.ChildNodes.Count | Should -Be 0
    }

    It 'parses a Project document with its children' {
        $xml = & $graphModule { Read-QuietBuildXml '<Project><PropertyGroup><A>1</A></PropertyGroup></Project>' }
        $xml.SelectSingleNode('//PropertyGroup/A').InnerText | Should -BeExactly '1'
    }

    It 'rejects DTD and entity declarations before parsing' {
        { & $graphModule { Read-QuietBuildXml '<!DOCTYPE Project [<!ENTITY x "y">]><Project/>' } } | Should -Throw '*CiBuildXmlDtdRejected*'
        { & $graphModule { Read-QuietBuildXml '<!ENTITY x "y"><Project/>' } } | Should -Throw '*CiBuildXmlDtdRejected*'
    }

    It 'rejects a document whose root is not Project' {
        { & $graphModule { Read-QuietBuildXml '<Other/>' } } | Should -Throw '*CiBuildXmlRootInvalid*'
    }
}

Describe 'Get-QuietPackageDeclarations' {
    It 'keys declarations case-insensitively and reads Include and Update identifiers' {
        $text = @'
<Project>
  <ItemGroup>
    <PackageVersion Include="Newtonsoft.Json" Version="13.0.3" />
    <PackageVersion Update="xunit" Version="2.9.0" />
  </ItemGroup>
</Project>
'@
        $map = & $graphModule { param($t) Get-QuietPackageDeclarations $t } $text
        @($map.Keys | Sort-Object) | Should -Be @('newtonsoft.json','xunit')
        $map['newtonsoft.json'][0] | Should -BeExactly '13.0.3|||'
        $map['xunit'][0] | Should -BeExactly '2.9.0|||'
    }

    It 'reads a version element, the item and parent conditions, and the referenced property values' {
        $text = @'
<Project>
  <PropertyGroup>
    <XunitVersion>2.9.0</XunitVersion>
  </PropertyGroup>
  <ItemGroup Condition="'$(Configuration)'=='Release'">
    <PackageVersion Include="xunit"><Version>$(XunitVersion)</Version></PackageVersion>
  </ItemGroup>
</Project>
'@
        $map = & $graphModule { param($t) Get-QuietPackageDeclarations $t } $text
        $value = $map['xunit'][0]
        $value | Should -BeExactly "`$(XunitVersion)||'`$(Configuration)'=='Release'|<XunitVersion>2.9.0</XunitVersion>"
    }

    It 'ignores entries without an identifier and keeps duplicate declarations' {
        $text = '<Project><ItemGroup><PackageVersion Version="1.0.0" /><PackageVersion Include="a" Version="1" /><PackageVersion Include="a" Version="2" /></ItemGroup></Project>'
        $map = & $graphModule { param($t) Get-QuietPackageDeclarations $t } $text
        @($map.Keys) | Should -Be @('a')
        $map['a'].Count | Should -Be 2
    }
}

Describe 'Get-QuietChangedPackages' {
    BeforeAll {
        $script:central = @'
<Project><ItemGroup>
  <PackageVersion Include="Alpha" Version="1.0.0" />
  <PackageVersion Include="Beta" Version="2.0.0" />
</ItemGroup></Project>
'@
    }

    It 'ignores whitespace and declaration order' {
        $reordered = '<Project><ItemGroup><PackageVersion Include="Beta" Version="2.0.0"/><PackageVersion Include="Alpha" Version="1.0.0"/></ItemGroup></Project>'
        @(& $graphModule { param($a,$b) Get-QuietChangedPackages $a $b } $script:central $reordered) | Should -BeNullOrEmpty
    }

    It 'reports a changed version, an added package and a removed package in sorted order' {
        $after = '<Project><ItemGroup><PackageVersion Include="Alpha" Version="1.1.0" /><PackageVersion Include="Gamma" Version="3.0.0" /></ItemGroup></Project>'
        @(& $graphModule { param($a,$b) Get-QuietChangedPackages $a $b } $script:central $after) | Should -Be @('alpha','beta','gamma')
    }

    It 'treats a missing side as an empty declaration set' {
        @(& $graphModule { param($a,$b) Get-QuietChangedPackages $a $b } '' $script:central) | Should -Be @('alpha','beta')
    }
}

Describe 'Get-QuietEvaluatedProjectInputs' {
    BeforeEach {
        $script:workspace = [IO.Path]::Combine($TestDrive,'workspace-' + [guid]::NewGuid().ToString('N'))
        [void][IO.Directory]::CreateDirectory($script:workspace)
        $script:msbuildCalls = [Collections.Generic.List[object]]::new()
        $script:msbuildText = '{"Items":{"PackageReference":[]}}'
        $script:msbuildOutcome = 'Success'
        Mock Invoke-CiProcess -ModuleName 'CiProjectGraph' {
            $script:msbuildCalls.Add([pscustomobject]@{ FilePath=$FilePath; ArgumentList=@($ArgumentList); WorkingDirectory=$WorkingDirectory })
            & $OnOutput @{Stream='stdout';Text=$script:msbuildText} $State
            @{Outcome=$script:msbuildOutcome;ExitCode=0}
        }
    }

    It 'evaluates the project once per declared framework with dotnet msbuild and returns the parsed items' {
        $project = [pscustomobject]@{ Path='src/App/App.csproj'; Frameworks=@('net10.0','net11.0') }

        $results = @(& $graphModule { param($w,$p) Get-QuietEvaluatedProjectInputs -WorkspaceRoot $w -Project $p } $script:workspace $project)

        $results.Count | Should -Be 2
        $results[0].Items.PackageReference.Count | Should -Be 0
        $script:msbuildCalls.Count | Should -Be 2
        $script:msbuildCalls[0].FilePath | Should -BeExactly 'dotnet'
        $script:msbuildCalls[0].WorkingDirectory | Should -BeExactly $script:workspace
        $script:msbuildCalls[0].ArgumentList[0] | Should -BeExactly 'msbuild'
        $script:msbuildCalls[0].ArgumentList | Should -Contain '-p:Configuration=Release'
        $script:msbuildCalls[0].ArgumentList | Should -Contain '-p:TargetFramework=net10.0'
        $script:msbuildCalls[1].ArgumentList | Should -Contain '-p:TargetFramework=net11.0'
    }

    It 'evaluates once without a target framework when none is declared or the framework is a property' {
        $project = [pscustomobject]@{ Path='src/App/App.csproj'; Frameworks=@() }
        @(& $graphModule { param($w,$p) Get-QuietEvaluatedProjectInputs -WorkspaceRoot $w -Project $p } $script:workspace $project).Count | Should -Be 1
        $script:msbuildCalls[0].ArgumentList | Should -Not -Contain '-p:TargetFramework='

        $script:msbuildCalls.Clear()
        $property = [pscustomobject]@{ Path='src/App/App.csproj'; Frameworks=@('$(TargetFrameworks)') }
        @(& $graphModule { param($w,$p) Get-QuietEvaluatedProjectInputs -WorkspaceRoot $w -Project $p } $script:workspace $property).Count | Should -Be 1
        @($script:msbuildCalls[0].ArgumentList | Where-Object { $_ -like '-p:TargetFramework=*' }).Count | Should -Be 0
    }

    It 'fails with the project path when msbuild evaluation fails' {
        $script:msbuildOutcome = 'Failed'
        $project = [pscustomobject]@{ Path='src/App/App.csproj'; Frameworks=@() }
        { & $graphModule { param($w,$p) Get-QuietEvaluatedProjectInputs -WorkspaceRoot $w -Project $p } $script:workspace $project } |
            Should -Throw '*CiProjectEvaluationFailed: src/App/App.csproj*'
    }

    It 'stops when the evaluation output exceeds the 4 MiB budget' {
        $script:msbuildText = 'x' * 4194305
        $project = [pscustomobject]@{ Path='src/App/App.csproj'; Frameworks=@() }
        { & $graphModule { param($w,$p) Get-QuietEvaluatedProjectInputs -WorkspaceRoot $w -Project $p } $script:workspace $project } |
            Should -Throw '*CiEvaluationOutputBudget*'
    }
}
