#requires -Version 7.6
BeforeAll {
    Import-Module ([IO.Path]::Combine($PSScriptRoot,'..','..','support','TestWorkspace.psm1')) -DisableNameChecking -ErrorAction Stop
    $projectsModule = Import-QuietTestLibrary -Name 'WorkspaceProjects'

    # Writes one inert manifest under src/<Group>/<src|test>/<Name>; Quiet is the PrivateData.QuietCli body.
    function New-TestProjectManifest {
        param([string]$Root,[string]$Group,[string]$Name,[string[]]$Required=@(),[string[]]$Functions=@(),[string]$Quiet='')
        $category=if($Name.EndsWith('.Tests.PoSh')){'test'}else{'src'}
        $directory=[IO.Path]::Combine($Root,'src',$Group,$category,$Name)
        [void][IO.Directory]::CreateDirectory($directory)
        $requiredText=($Required|ForEach-Object {"'$_'"}) -join ','
        $functionText=($Functions|ForEach-Object {"'$_'"}) -join ','
        $text=@"
@{
    RootModule = '$Name.psm1'
    ModuleVersion = '1.0.0'
    GUID = '$([guid]::NewGuid().ToString())'
    RequiredModules = @($requiredText)
    FunctionsToExport = @($functionText)
    PrivateData = @{ QuietCli = @{ $Quiet } }
}
"@
        [IO.File]::WriteAllText([IO.Path]::Combine($directory,$Name+'.psd1'),$text,[Text.UTF8Encoding]::new($false))
        [IO.File]::WriteAllText([IO.Path]::Combine($directory,$Name+'.psm1'),'',[Text.UTF8Encoding]::new($false))
    }

    # Standard workspace: Core (publishable) and Git (not publishable), each with its test companion.
    function New-TestWorkspaceProjects {
        param([string]$Root)
        New-TestProjectManifest $Root 'Core' 'FrenchExDev2.QuietCli.Core.PoSh' -Quiet "Publishable = `$true; PackageName = 'FrenchExDev2.QuietCli.Core.PoSh'; TestsModule = 'FrenchExDev2.QuietCli.Core.Tests.PoSh'"
        New-TestProjectManifest $Root 'Core' 'FrenchExDev2.QuietCli.Core.Tests.PoSh' -Required @('FrenchExDev2.QuietCli.Core.PoSh') -Functions @('Invoke-QuietCoreTests') -Quiet "BuildProjects = @(@{ Project = 'fixture/QuietCli.Fixture.csproj'; Outputs = @{ 'net10.0' = 'out' } })"
        New-TestProjectManifest $Root 'Git' 'FrenchExDev2.QuietCli.Git.PoSh' -Required @('FrenchExDev2.QuietCli.Core.PoSh') -Quiet "Publishable = `$false; TestsModule = 'FrenchExDev2.QuietCli.Git.Tests.PoSh'"
        New-TestProjectManifest $Root 'Git' 'FrenchExDev2.QuietCli.Git.Tests.PoSh' -Required @('FrenchExDev2.QuietCli.Git.PoSh') -Functions @('Invoke-QuietGitTests')
    }

    function New-TestRoot {
        $root = [IO.Path]::Combine($TestDrive,'projects-'+[guid]::NewGuid().ToString('N'))
        [void][IO.Directory]::CreateDirectory($root)
        $root
    }
}

Describe 'Get-QuietWorkspaceBuildSelection' {
    BeforeEach {
        $script:root = New-TestRoot
        New-TestWorkspaceProjects $script:root
    }

    It 'selects every project for the All suite' {
        $names = @(& $projectsModule { param($r) Get-QuietWorkspaceBuildSelection $r -Suite All } $script:root)
        $names | Should -Contain 'FrenchExDev2.QuietCli.Core.PoSh'
        $names | Should -Contain 'FrenchExDev2.QuietCli.Git.Tests.PoSh'
    }

    It 'selects a suite test project with its transitive manifest dependencies only' {
        $names = @(& $projectsModule { param($r) Get-QuietWorkspaceBuildSelection $r -Suite Git } $script:root)
        $names | Should -Contain 'FrenchExDev2.QuietCli.Git.Tests.PoSh'
        $names | Should -Contain 'FrenchExDev2.QuietCli.Git.PoSh'
        $names | Should -Contain 'FrenchExDev2.QuietCli.Core.PoSh'
        $names | Should -Not -Contain 'FrenchExDev2.QuietCli.Core.Tests.PoSh'
    }

    It 'selects explicit modules and their dependencies' {
        $names = @(& $projectsModule { param($r,$m) Get-QuietWorkspaceBuildSelection $r -Module $m } $script:root @('FrenchExDev2.QuietCli.Git.Tests.PoSh'))
        $names | Should -Contain 'FrenchExDev2.QuietCli.Core.PoSh'
        $names | Should -Not -Contain 'FrenchExDev2.QuietCli.Core.Tests.PoSh'
    }

    It 'fails when a selected module has no manifest' {
        { & $projectsModule { param($r,$m) Get-QuietWorkspaceBuildSelection $r -Module $m } $script:root @('FrenchExDev2.QuietCli.Missing.Tests.PoSh') } |
            Should -Throw '*WorkspaceBuildModuleMissing*'
    }
}

Describe 'Get-QuietWorkspaceDotNetHost' {
    BeforeEach {
        $script:root = New-TestRoot
        New-TestWorkspaceProjects $script:root
        [IO.File]::WriteAllText([IO.Path]::Combine($script:root,'global.json'),'{"sdk":{"version":"10.0.100"}}',[Text.UTF8Encoding]::new($false))
    }

    It 'returns nothing without a global.json pin' {
        Remove-Item -LiteralPath ([IO.Path]::Combine($script:root,'global.json'))
        @(& $projectsModule { param($r) Get-QuietWorkspaceDotNetHost $r } $script:root).Count | Should -Be 0
    }

    It 'rejects an SDK pin that is not a plain version' {
        [IO.File]::WriteAllText([IO.Path]::Combine($script:root,'global.json'),'{"sdk":{"version":"10.0/../x"}}')
        { & $projectsModule { param($r) Get-QuietWorkspaceDotNetHost $r } $script:root } | Should -Throw '*WorkspaceSdkVersionInvalid*'
    }

    It 'returns nothing when the pinned SDK has no installation receipt' {
        $sdkDirectory = [IO.Path]::Combine($script:root,'.dotnet','10.0.100')
        [void][IO.Directory]::CreateDirectory($sdkDirectory)
        [IO.File]::WriteAllText([IO.Path]::Combine($sdkDirectory,'dotnet'),'')
        @(& $projectsModule { param($r) Get-QuietWorkspaceDotNetHost $r } $script:root).Count | Should -Be 0
    }

    It 'returns the host when the receipt, runtime and fixture framework match' {
        $sdkDirectory = [IO.Path]::Combine($script:root,'.dotnet','10.0.100')
        [void][IO.Directory]::CreateDirectory([IO.Path]::Combine($sdkDirectory,'shared','Microsoft.NETCore.App','10.0.0'))
        $hostName = if ($IsWindows) { 'dotnet.exe' } else { 'dotnet' }
        [IO.File]::WriteAllText([IO.Path]::Combine($sdkDirectory,$hostName),'')
        $rid = [Runtime.InteropServices.RuntimeInformation]::RuntimeIdentifier
        [IO.File]::WriteAllText([IO.Path]::Combine($sdkDirectory,'frenchexdev-install.json'),(@{SdkVersion='10.0.100';Rid=$rid}|ConvertTo-Json),[Text.UTF8Encoding]::new($false))

        $selected = & $projectsModule { param($r) Get-QuietWorkspaceDotNetHost $r } $script:root
        $selected.SdkVersion | Should -BeExactly '10.0.100'
        $selected.FixtureFramework | Should -BeExactly 'net10.0'
        [IO.Path]::GetFullPath($selected.Path) | Should -BeExactly ([IO.Path]::GetFullPath([IO.Path]::Combine($sdkDirectory,$hostName)))
    }

    It 'returns nothing when the receipt was made for another runtime identifier' {
        $sdkDirectory = [IO.Path]::Combine($script:root,'.dotnet','10.0.100')
        [void][IO.Directory]::CreateDirectory([IO.Path]::Combine($sdkDirectory,'shared','Microsoft.NETCore.App','10.0.0'))
        [IO.File]::WriteAllText([IO.Path]::Combine($sdkDirectory,'dotnet'),'')
        [IO.File]::WriteAllText([IO.Path]::Combine($sdkDirectory,'frenchexdev-install.json'),(@{SdkVersion='10.0.100';Rid='other-rid'}|ConvertTo-Json),[Text.UTF8Encoding]::new($false))
        @(& $projectsModule { param($r) Get-QuietWorkspaceDotNetHost $r } $script:root).Count | Should -Be 0
    }
}

Describe 'Get-QuietWorkspaceTestSuites' {
    BeforeEach {
        $script:root = New-TestRoot
        New-TestWorkspaceProjects $script:root
    }

    It 'maps each product to its declared test companion and runner' {
        $suites = @(& $projectsModule { param($r) Get-QuietWorkspaceTestSuites $r } $script:root)
        ($suites | Where-Object Name -EQ 'Git').Command | Should -BeExactly 'Invoke-QuietGitTests'
        ($suites | Where-Object Name -EQ 'Git').TestsModule | Should -BeExactly 'FrenchExDev2.QuietCli.Git.Tests.PoSh'
        ($suites | Where-Object Name -EQ 'Core').Command | Should -BeExactly 'Invoke-QuietCoreTests'
    }

    It 'rejects a product without a declared test companion' {
        New-TestProjectManifest $script:root 'Vagrant' 'FrenchExDev2.QuietCli.Vagrant.PoSh'
        { & $projectsModule { param($r) Get-QuietWorkspaceTestSuites $r } $script:root } | Should -Throw '*WorkspaceTestModuleUndeclared: FrenchExDev2.QuietCli.Vagrant.PoSh*'
    }

    It 'rejects a runner that the test companion does not export' {
        New-TestProjectManifest $script:root 'Vagrant' 'FrenchExDev2.QuietCli.Vagrant.PoSh' -Quiet "TestsModule = 'FrenchExDev2.QuietCli.Vagrant.Tests.PoSh'"
        New-TestProjectManifest $script:root 'Vagrant' 'FrenchExDev2.QuietCli.Vagrant.Tests.PoSh' -Required @('FrenchExDev2.QuietCli.Vagrant.PoSh') -Functions @('Something-Else')
        { & $projectsModule { param($r) Get-QuietWorkspaceTestSuites $r } $script:root } | Should -Throw '*WorkspaceTestRunnerNotExported: Invoke-QuietVagrantTests*'
    }
}

Describe 'Get-QuietWorkspacePackages' {
    BeforeEach {
        $script:root = New-TestRoot
        New-TestWorkspaceProjects $script:root
    }

    It 'classifies each project with an explicit publication reason' {
        $packages = @(& $projectsModule { param($r) Get-QuietWorkspacePackages -WorkspaceRoot $r } $script:root)
        ($packages | Where-Object Name -EQ 'FrenchExDev2.QuietCli.Core.PoSh').Reason | Should -BeExactly 'ExplicitlyPublishable'
        ($packages | Where-Object Name -EQ 'FrenchExDev2.QuietCli.Git.PoSh').Reason | Should -BeExactly 'PublicationDisabled'
        ($packages | Where-Object Name -EQ 'FrenchExDev2.QuietCli.Git.Tests.PoSh').Reason | Should -BeExactly 'TestProject'
    }

    It 'denies publication of a business module without a declaration' {
        New-TestProjectManifest $script:root 'Vagrant' 'FrenchExDev2.QuietCli.Vagrant.PoSh'
        $package = @(& $projectsModule { param($r) Get-QuietWorkspacePackages -WorkspaceRoot $r } $script:root) | Where-Object Name -EQ 'FrenchExDev2.QuietCli.Vagrant.PoSh'
        $package.Publishable | Should -BeFalse
        $package.Reason | Should -BeExactly 'PublicationNotDeclared'
    }

    It 'filters to publishable or non-publishable packages' {
        $publishable = @(& $projectsModule { param($r) Get-QuietWorkspacePackages -WorkspaceRoot $r -Publishable } $script:root)
        $publishable.Name | Should -Be @('FrenchExDev2.QuietCli.Core.PoSh')

        $excluded = @(& $projectsModule { param($r) Get-QuietWorkspacePackages -WorkspaceRoot $r -NonPublishable } $script:root)
        $excluded.Name | Should -Not -Contain 'FrenchExDev2.QuietCli.Core.PoSh'
        $excluded.Name | Should -Contain 'FrenchExDev2.QuietCli.Core.Tests.PoSh'
    }

    It 'rejects the two filters together' {
        { & $projectsModule { param($r) Get-QuietWorkspacePackages -WorkspaceRoot $r -Publishable -NonPublishable } $script:root } | Should -Throw '*WorkspacePackageFiltersAreExclusive*'
    }

    It 'rejects a non-boolean publication flag' {
        New-TestProjectManifest $script:root 'Vagrant' 'FrenchExDev2.QuietCli.Vagrant.PoSh' -Quiet "Publishable = 'yes'"
        { & $projectsModule { param($r) Get-QuietWorkspacePackages -WorkspaceRoot $r } $script:root } | Should -Throw '*WorkspacePublishableMustBeBoolean: FrenchExDev2.QuietCli.Vagrant.PoSh*'
    }

    It 'rejects a package name that is not a publishable identifier' {
        New-TestProjectManifest $script:root 'Vagrant' 'FrenchExDev2.QuietCli.Vagrant.PoSh' -Quiet "Publishable = `$false; PackageName = 'bad name'"
        { & $projectsModule { param($r) Get-QuietWorkspacePackages -WorkspaceRoot $r } $script:root } | Should -Throw '*WorkspacePackageNameInvalid*'
    }
}

Describe 'Get-QuietWorkspaceSuiteNames and New-QuietWorkspaceSuiteParameter' {
    BeforeEach {
        $script:root = New-TestRoot
        New-TestWorkspaceProjects $script:root
    }

    It 'lists the discovered suites with the host orchestration modes' {
        $names = @(& $projectsModule { param($r) Get-QuietWorkspaceSuiteNames $r } $script:root)
        $names | Should -Contain 'Core'
        $names | Should -Contain 'Git'
        $names | Should -Contain 'All'
        $names | Should -Contain 'RealStatus'
    }

    It 'omits host-only modes from the container scope' {
        $names = @(& $projectsModule { param($r) Get-QuietWorkspaceSuiteNames $r -Scope Container } $script:root)
        $names | Should -Contain 'All'
        $names | Should -Not -Contain 'RealStatus'
    }

    It 'rejects a product whose suite name collides with an orchestration mode' {
        New-TestProjectManifest $script:root 'All' 'FrenchExDev2.QuietCli.All.PoSh' -Quiet "TestsModule = 'FrenchExDev2.QuietCli.All.Tests.PoSh'"
        New-TestProjectManifest $script:root 'All' 'FrenchExDev2.QuietCli.All.Tests.PoSh' -Required @('FrenchExDev2.QuietCli.All.PoSh') -Functions @('Invoke-QuietAllTests')
        { & $projectsModule { param($r) Get-QuietWorkspaceSuiteNames $r } $script:root } | Should -Throw '*WorkspaceSuiteNameConflict: All*'
    }

    It 'builds a Suite parameter whose ValidateSet is the same list' {
        $dictionary = & $projectsModule { param($r) New-QuietWorkspaceSuiteParameter $r } $script:root
        $parameter = $dictionary['Suite']
        $parameter.ParameterType | Should -Be ([string])
        $valid = @($parameter.Attributes | Where-Object { $_ -is [Management.Automation.ValidateSetAttribute] })[0].ValidValues
        $valid | Should -Contain 'Git'
        $valid | Should -Contain 'All'
    }
}

Describe 'Get-QuietWorkspaceSuiteSelection' {
    BeforeEach {
        $script:root = New-TestRoot
        New-TestWorkspaceProjects $script:root
    }

    It 'expands All to every discovered suite' {
        $selected = @(& $projectsModule { param($r) Get-QuietWorkspaceSuiteSelection $r } $script:root)
        @($selected.Name) | Should -Be @('Core','Git')
    }

    It 'selects one named suite with its project and command' {
        $selected = @(& $projectsModule { param($r) Get-QuietWorkspaceSuiteSelection $r -Suite Git } $script:root)
        $selected.Count | Should -Be 1
        $selected[0].Command | Should -BeExactly 'Invoke-QuietGitTests'
        $selected[0].TestsModule | Should -BeExactly 'FrenchExDev2.QuietCli.Git.Tests.PoSh'
    }

    It 'rejects an unknown suite' {
        { & $projectsModule { param($r) Get-QuietWorkspaceSuiteSelection $r -Suite Nope } $script:root } | Should -Throw '*WorkspaceCompanionSuiteUnknown: Nope*'
    }
}
