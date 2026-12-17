#requires -Version 7.6
BeforeAll {
    Import-Module ([IO.Path]::Combine($PSScriptRoot,'..','..','support','TestWorkspace.psm1')) -Force -DisableNameChecking -ErrorAction Stop
    Import-Module ([IO.Path]::Combine($PSScriptRoot,'..','..','support','Generators.psm1')) -Force -DisableNameChecking -ErrorAction Stop
    Import-Module ([IO.Path]::Combine($PSScriptRoot,'..','..','support','Property.psm1')) -Force -DisableNameChecking -ErrorAction Stop
    $null=Import-QuietTestLibrary -Name ScriptsImpact
    $seed=Get-QuietTestSeed
    # A fixture repository: a test runner and a mutation engine with their own libraries, two targets (A reads C as an
    # input), an entry point, a script data file, and tests that reach them directly, through imports, or by header.
    $files=[ordered]@{
        'scripts/Invoke-ScriptsTests.ps1'="Import-Module ([IO.Path]::Combine(`$PSScriptRoot,'lib/Runner.psm1'))"
        'scripts/Invoke-ScriptsMutation.ps1'="Import-Module ([IO.Path]::Combine(`$PSScriptRoot,'lib/Engine.psm1'))"
        'scripts/Entry.ps1'="Import-Module ([IO.Path]::Combine(`$PSScriptRoot,'lib','C.psm1'))"
        'scripts/data.json'='{}'
        'scripts/lib/Runner.psm1'='function Invoke-R { }'
        'scripts/lib/Engine.psm1'='function Invoke-E { }'
        'scripts/lib/A.psm1'="Import-Module ([IO.Path]::Combine(`$PSScriptRoot,'B.psm1'))`nfunction Get-A { }"
        'scripts/lib/B.psm1'='function Get-B { }'
        'scripts/lib/C.psm1'='function Get-C { }'
        'scripts/lib/Unused.psm1'='function Get-U { }'
        'scripts/lib/README.md'='# libs'
        'test/scripts/mutation.targets.psd1'="@{Targets=@(@{Name='A';Module='lib/A.psm1';Functions=@('Get-A');UnitTestFiles=@('unit/A.Tests.ps1');Break=80;Inputs=@('scripts/lib/C.psm1')};@{Name='C';Module='lib/C.psm1';Functions=@('Get-C');UnitTestFiles=@('unit/C.Tests.ps1');Break=80})}"
        'test/scripts/README.md'='# tests'
        'test/scripts/support/Helper.psm1'='function Get-H { }'
        'test/scripts/unit/A.Tests.ps1'="Import-QuietTestLibrary -Name A`nDescribe a { }"
        # D is reached only through C's unit test, not through C's module.
        'scripts/lib/D.psm1'='function Get-D { }'
        'test/scripts/unit/C.Tests.ps1'="`$null=Import-QuietTestLibrary 'C'`n`$null=Import-QuietTestLibrary 'D'`nDescribe c { }"
        'test/scripts/unit/All.Tests.ps1'="#requires -Version 7.6`n#ScriptsImpact: AllScripts`nDescribe all { }"
        'test/scripts/unit/Helper.ps1'='function Get-L { }'
        'test/scripts/unit/Quoted.Tests.ps1'="Describe q { It r { '#ScriptsImpact: AllScripts' } }"
        'test/scripts/integration/Entry.Tests.ps1'="#ScriptsImpact: RequiresBuild`nDescribe e { It r { & ([IO.Path]::Combine(`$root,'Entry.ps1')) } }"
    }
    $newFixture={
        $root=[IO.Path]::Combine($TestDrive,'repo-'+[guid]::NewGuid().ToString('N'))
        foreach($entry in $files.GetEnumerator()){$null=New-QuietTestFile ([IO.Path]::Combine([string[]](@($root)+$entry.Key.Split('/')))) $entry.Value}
        $root
    }
    # Runs a script in a new runspace with no enclosing try, optionally while a file is held without sharing. A .NET read
    # failure then ends the library call only when the library itself stops on errors; otherwise the call goes on and
    # returns a result built without that file. Returns the call's output.
    $withoutTry={param([string]$Locked,[string]$Script,[string]$Root)
        $lock=if($Locked){[IO.File]::Open($Locked,[IO.FileMode]::Open,[IO.FileAccess]::Read,[IO.FileShare]::None)}
        $shell=[powershell]::Create()
        try{
            $null=$shell.AddScript($Script).AddArgument((Get-Module ScriptsImpact).Path).AddArgument($Root)
            $output=try{@($shell.Invoke())}catch{@()}
            ,[object[]]$output
        }finally{$shell.Dispose();if($lock){$lock.Dispose()}}
    }
    $allTests=@('integration/Entry.Tests.ps1','unit/A.Tests.ps1','unit/All.Tests.ps1','unit/C.Tests.ps1','unit/Quoted.Tests.ps1')
    # Paths whose change is decided by what reaches them, so the selection grows with the changed set.
    $selective=@('scripts/Entry.ps1','scripts/lib/A.psm1','scripts/lib/B.psm1','scripts/lib/C.psm1','scripts/lib/Unused.psm1','scripts/lib/README.md','test/scripts/unit/A.Tests.ps1','test/scripts/unit/C.Tests.ps1','test/scripts/integration/Entry.Tests.ps1','test/scripts/README.md')
}

Describe 'Get-QuietScriptsTestFiles' {
    It 'lists the unit and integration test files relative to the tests root, in ordinal order' {
        $root=& $newFixture
        Get-QuietScriptsTestFiles ([IO.Path]::Combine($root,'test','scripts'))|Should -Be $allTests
    }

    It 'returns nothing for a tests root without unit or integration directory' {
        @(Get-QuietScriptsTestFiles ([IO.Path]::Combine($TestDrive,'missing-'+[guid]::NewGuid().ToString('N')))).Count|Should -Be 0
    }
}

Describe 'Get-QuietScriptsImpact' {
    BeforeAll {$root=& $newFixture}

    It 'for <Path>, selects tests <Tests> and targets <Targets>' -ForEach @(
        @{Path='scripts/lib/B.psm1';Tests='unit/A.Tests.ps1,unit/All.Tests.ps1';Targets='A'}
        @{Path='scripts/lib/C.psm1';Tests='integration/Entry.Tests.ps1,unit/All.Tests.ps1,unit/C.Tests.ps1';Targets='A,C'}
        @{Path='scripts/lib/A.psm1';Tests='unit/A.Tests.ps1,unit/All.Tests.ps1';Targets='A'}
        @{Path='scripts/Entry.ps1';Tests='integration/Entry.Tests.ps1,unit/All.Tests.ps1';Targets=''}
        @{Path='scripts/lib/Unused.psm1';Tests='unit/All.Tests.ps1';Targets=''}
        @{Path='scripts/lib/D.psm1';Tests='unit/All.Tests.ps1,unit/C.Tests.ps1';Targets='C'}
        @{Path='test/scripts/unit/A.Tests.ps1';Tests='unit/A.Tests.ps1,unit/All.Tests.ps1';Targets='A'}
        @{Path='test/scripts/integration/Entry.Tests.ps1';Tests='integration/Entry.Tests.ps1,unit/All.Tests.ps1';Targets=''}
        @{Path='scripts/lib/README.md';Tests='';Targets=''}
        @{Path='test/scripts/README.md';Tests='';Targets=''}
    ) {
        $impact=Get-QuietScriptsImpact -WorkspaceRoot $root -ChangedPaths @($Path)
        $impact.SchemaVersion|Should -Be 1
        $impact.AllTests|Should -BeFalse
        $impact.AllTargets|Should -BeFalse
        $impact.TestFiles -join ','|Should -BeExactly $Tests
        $impact.MutationTargets -join ','|Should -BeExactly $Targets
        ,$impact.TestFiles|Should -BeOfType [string[]]
        ,$impact.MutationTargets|Should -BeOfType [string[]]
    }

    It 'names one reason per selection, each starting with the changed path: <Path> is <Why>' -ForEach @(
        @{Path='scripts/lib/B.psm1';Name='unit/A.Tests.ps1';Selection='script-test';Why='ReachesScript'}
        @{Path='scripts/lib/B.psm1';Name='unit/All.Tests.ps1';Selection='script-test';Why='ReadsEveryScript'}
        @{Path='test/scripts/unit/C.Tests.ps1';Name='unit/C.Tests.ps1';Selection='script-test';Why='TestChanged'}
        @{Path='scripts/lib/C.psm1';Name='A';Selection='script-mutation';Why='ReachesTarget'}
    ) {
        $impact=Get-QuietScriptsImpact -WorkspaceRoot $root -ChangedPaths @($Path)
        @($impact.Reasons).Count|Should -Be ($impact.TestFiles.Count+$impact.MutationTargets.Count)
        $rows=@($impact.Reasons|Where-Object {$_.Name -ceq $Name})
        $rows.Count|Should -Be 1
        $rows[0].Selection|Should -BeExactly $Selection
        $rows[0].Reason|Should -BeExactly ($Path+': '+$Why)
    }

    It 'does not take a quoted header for a declaration of its own' {
        $impact=Get-QuietScriptsImpact -WorkspaceRoot $root -ChangedPaths @('scripts/lib/Unused.psm1')
        $impact.TestFiles|Should -Not -Contain 'unit/Quoted.Tests.ps1'
    }

    It 'selects every test and every target when <Path> changes (<Why>)' -ForEach @(
        @{Path='scripts/data.json';Why='ScriptData'}
        @{Path='scripts/lib/Gone.psm1';Why='DeletedScriptInput'}
        @{Path='test/scripts/unit/Gone.Tests.ps1';Why='DeletedScriptInput'}
        @{Path='test/scripts/support/Helper.psm1';Why='SharedTestInput'}
        @{Path='test/scripts/mutation.targets.psd1';Why='SharedTestInput'}
        @{Path='test/scripts/unit/Helper.ps1';Why='SharedTestInput'}
        @{Path='scripts/lib/Runner.psm1';Why='TestRunnerChanged'}
        @{Path='scripts/Invoke-ScriptsTests.ps1';Why='TestRunnerChanged'}
    ) {
        $impact=Get-QuietScriptsImpact -WorkspaceRoot $root -ChangedPaths @('scripts/lib/B.psm1',$Path)
        $impact.AllTests|Should -BeTrue
        $impact.AllTargets|Should -BeTrue
        $impact.TestFiles|Should -Be $allTests
        $impact.MutationTargets -join ','|Should -BeExactly 'A,C'
        @($impact.Reasons|Where-Object {$_.Reason -cne ($Path+': '+$Why)}).Count|Should -Be 0 -Because 'the first reason that selects everything explains every selection'
    }

    It 'selects every target, and only the tests that reach it, when <Path> changes the mutation engine' -ForEach @(
        @{Path='scripts/lib/Engine.psm1'}
        @{Path='scripts/Invoke-ScriptsMutation.ps1'}
    ) {
        $impact=Get-QuietScriptsImpact -WorkspaceRoot $root -ChangedPaths @($Path)
        $impact.AllTests|Should -BeFalse
        $impact.AllTargets|Should -BeTrue
        $impact.TestFiles -join ','|Should -BeExactly 'unit/All.Tests.ps1'
        $impact.MutationTargets -join ','|Should -BeExactly 'A,C'
        @($impact.Reasons|Where-Object Selection -CEQ 'script-mutation'|ForEach-Object Reason|Sort-Object -Unique)|Should -Be @($Path+': MutationEngineChanged')
    }

    It 'selects only the added or edited catalogue entries and their tests (<Action>)' -ForEach @(
        @{Action='addition';Expected='C'}
        @{Action='threshold';Expected='A'}
        @{Action='formatting';Expected=''}
    ) {
        $path='test/scripts/mutation.targets.psd1'
        $current=$files[$path]
        $baseline=switch($Action){
            'addition' {"@{Targets=@(@{Name='A';Module='lib/A.psm1';Functions=@('Get-A');UnitTestFiles=@('unit/A.Tests.ps1');Break=80;Inputs=@('scripts/lib/C.psm1')})}"}
            'threshold' {$current.Replace("Break=80;Inputs","Break=79;Inputs")}
            'formatting' {$current.Replace("Name='C';Module='lib/C.psm1'","Module='lib/C.psm1'; Name='C'")}
        }
        $impact=Get-QuietScriptsImpact -WorkspaceRoot $root -ChangedPaths @($path) -PreviousMutationCatalogue $baseline
        $impact.AllTests | Should -BeFalse
        $impact.AllTargets | Should -BeFalse
        ($impact.MutationTargets -join ',') | Should -BeExactly $Expected
        $expectedTest=if($Expected){"unit/$Expected.Tests.ps1"}else{''}
        ($impact.TestFiles -join ',') | Should -BeExactly $expectedTest
        foreach($reason in $impact.Reasons){$reason.Reason | Should -BeExactly "${path}: MutationTargetChanged"}
    }

    It 'keeps the shared-input fallback for a removed target or malformed baseline' {
        $path='test/scripts/mutation.targets.psd1'
        $withRemovedTarget=$files[$path].Replace("Name='A'","Name='Removed'").Replace("Name='C'","Name='A'")
        foreach($baseline in $withRemovedTarget,'throw "not a literal catalogue"'){
            $impact=Get-QuietScriptsImpact -WorkspaceRoot $root -ChangedPaths @($path) -PreviousMutationCatalogue $baseline
            $impact.AllTests | Should -BeTrue
            $impact.AllTargets | Should -BeTrue
        }
    }

    It 'combines catalogue targets with the tests and targets reached by changed scripts' {
        $path='test/scripts/mutation.targets.psd1'
        $baseline=$files[$path].Replace("Break=80;Inputs","Break=79;Inputs")
        $impact=Get-QuietScriptsImpact -WorkspaceRoot $root -ChangedPaths @($path,'scripts/lib/D.psm1') -PreviousMutationCatalogue $baseline
        ($impact.TestFiles -join ',') | Should -BeExactly 'unit/A.Tests.ps1,unit/All.Tests.ps1,unit/C.Tests.ps1'
        ($impact.MutationTargets -join ',') | Should -BeExactly 'A,C'
    }

    It 'selects nothing for no change' {
        $impact=Get-QuietScriptsImpact -WorkspaceRoot $root -ChangedPaths @()
        $impact.TestFiles.Count+$impact.MutationTargets.Count+@($impact.Reasons).Count|Should -Be 0
        $impact.AllTests -or $impact.AllTargets|Should -BeFalse
    }

    It 'keeps the first reason that selects everything when <Later> follows it' -ForEach @(
        @{Later='test/scripts/support/Helper.psm1'}
        @{Later='scripts/lib/Runner.psm1'}
    ) {
        $impact=Get-QuietScriptsImpact -WorkspaceRoot $root -ChangedPaths @('scripts/data.json',$Later)
        $impact.TestFiles|Should -Be $allTests
        $impact.MutationTargets -join ','|Should -BeExactly 'A,C'
        @($impact.Reasons|ForEach-Object Reason|Sort-Object -Unique)|Should -Be @('scripts/data.json: ScriptData')
    }

    It 'reads no reference and matches no input when no script changed' {
        Mock -ModuleName ScriptsImpact Get-QuietScriptMutationReferences {throw 'ReferencesRead'}
        Mock -ModuleName ScriptsImpact Test-QuietScriptMutationInputMatch {throw 'InputsMatched'}
        $none=Get-QuietScriptsImpact -WorkspaceRoot $root -ChangedPaths @()
        $docs=Get-QuietScriptsImpact -WorkspaceRoot $root -ChangedPaths @('scripts/lib/README.md','test/scripts/README.md')
        $none.TestFiles.Count+$none.MutationTargets.Count+$docs.TestFiles.Count+$docs.MutationTargets.Count|Should -Be 0
        Should -Invoke -ModuleName ScriptsImpact Get-QuietScriptMutationReferences -Times 0 -Exactly
        Should -Invoke -ModuleName ScriptsImpact Test-QuietScriptMutationInputMatch -Times 0 -Exactly
    }

    It 'scans each file once for the whole selection' {
        $scanned=[Collections.Generic.List[string]]::new()
        $real=& (Get-Module ScriptsImpact) {Get-Command Get-QuietScriptMutationReferences}
        Mock -ModuleName ScriptsImpact Get-QuietScriptMutationReferences {$scanned.Add($Path);& $real -ScriptsRoot $ScriptsRoot -Path $Path}
        $impact=Get-QuietScriptsImpact -WorkspaceRoot $root -ChangedPaths @('scripts/lib/B.psm1','scripts/lib/D.psm1')
        $impact.TestFiles -join ','|Should -BeExactly 'unit/A.Tests.ps1,unit/All.Tests.ps1,unit/C.Tests.ps1'
        @($scanned|Group-Object|Where-Object Count -GT 1).Count|Should -Be 0
        $scanned|Should -Contain ([IO.Path]::GetFullPath([IO.Path]::Combine($root,'scripts','lib','B.psm1'))) -Because 'a file reached from a start is scanned too'
    }

    Context 'on a variant of the fixture' {
        BeforeAll {
            # The fixture with some files replaced, added or, for a null value, left out.
            $variant={param([hashtable]$Changes)
                $variantRoot=[IO.Path]::Combine($TestDrive,'variant-'+[guid]::NewGuid().ToString('N'))
                $merged=[ordered]@{};foreach($entry in $files.GetEnumerator()){$merged[$entry.Key]=$entry.Value}
                foreach($entry in $Changes.GetEnumerator()){$merged[$entry.Key]=$entry.Value}
                foreach($entry in $merged.GetEnumerator()){if($null -ne $entry.Value){$null=New-QuietTestFile ([IO.Path]::Combine([string[]](@($variantRoot)+$entry.Key.Split('/')))) $entry.Value}}
                $variantRoot
            }
            $reasonOf={param($Impact,[string]$Name)@($Impact.Reasons|Where-Object Name -CEQ $Name|ForEach-Object Reason) -join '|'}
        }

        It 'selects everything as a runner change when a support module names the changed script' {
            $variantRoot=& $variant @{'test/scripts/support/Helper.psm1'="Import-QuietTestLibrary -Name B`nfunction Get-H { }"}
            $impact=Get-QuietScriptsImpact -WorkspaceRoot $variantRoot -ChangedPaths @('scripts/lib/B.psm1')
            $impact.AllTests|Should -BeTrue
            $impact.AllTargets|Should -BeTrue
            & $reasonOf $impact 'unit/C.Tests.ps1'|Should -BeExactly 'scripts/lib/B.psm1: TestRunnerChanged'
        }

        It 'selects a target whose module alone reaches the changed script' {
            $variantRoot=& $variant @{
                'scripts/lib/E.psm1'="Import-QuietTestLibrary -Name Unused`nfunction Get-E { }"
                'test/scripts/unit/E.Tests.ps1'='Describe e { }'
                'test/scripts/mutation.targets.psd1'="@{Targets=@(@{Name='E';Module='lib/E.psm1';Functions=@('Get-E');UnitTestFiles=@('unit/E.Tests.ps1');Break=80})}"
            }
            $impact=Get-QuietScriptsImpact -WorkspaceRoot $variantRoot -ChangedPaths @('scripts/lib/Unused.psm1')
            $impact.MutationTargets -join ','|Should -BeExactly 'E'
            & $reasonOf $impact 'E'|Should -BeExactly 'scripts/lib/Unused.psm1: ReachesTarget'
            $impact.TestFiles -join ','|Should -BeExactly 'unit/All.Tests.ps1' -Because 'the unit test of E names nothing'
        }

        It 'selects a target when its second unit test file changes' {
            $variantRoot=& $variant @{'test/scripts/mutation.targets.psd1'="@{Targets=@(@{Name='A';Module='lib/A.psm1';Functions=@('Get-A');UnitTestFiles=@('unit/C.Tests.ps1','unit/A.Tests.ps1');Break=80})}"}
            $impact=Get-QuietScriptsImpact -WorkspaceRoot $variantRoot -ChangedPaths @('test/scripts/unit/A.Tests.ps1')
            & $reasonOf $impact 'A'|Should -BeExactly 'test/scripts/unit/A.Tests.ps1: ReachesTarget'
        }

        It 'names the first changed path that one of the Inputs globs matches' {
            $variantRoot=& $variant @{
                'scripts/tools/One.ps1'='# one'
                'scripts/tools/Two.ps1'='# two'
                'test/scripts/mutation.targets.psd1'="@{Targets=@(@{Name='C';Module='lib/C.psm1';Functions=@('Get-C');UnitTestFiles=@('unit/C.Tests.ps1');Break=80;Inputs=@('scripts/tools/*.ps1')})}"
            }
            $impact=Get-QuietScriptsImpact -WorkspaceRoot $variantRoot -ChangedPaths @('scripts/tools/Two.ps1','scripts/tools/One.ps1')
            & $reasonOf $impact 'C'|Should -BeExactly 'scripts/tools/Two.ps1: ReachesTarget'
        }

        It 'reports a missing <Name> only when a script changed' -ForEach @(
            @{Name='Invoke-ScriptsTests.ps1'}
            @{Name='Invoke-ScriptsMutation.ps1'}
        ) {
            $variantRoot=& $variant @{('scripts/'+$Name)=$null}
            {Get-QuietScriptsImpact -WorkspaceRoot $variantRoot -ChangedPaths @('scripts/lib/B.psm1')}|Should -Throw -ExpectedMessage ('ScriptMutationCacheModuleMissing: '+$Name)
            (Get-QuietScriptsImpact -WorkspaceRoot $variantRoot -ChangedPaths @('scripts/lib/README.md')).TestFiles.Count|Should -Be 0
        }
    }

    It 'stops at an unreadable test file instead of returning a partial selection' {
        $script='param($Module,$Root) Import-Module $Module -DisableNameChecking; Get-QuietScriptsImpact -WorkspaceRoot $Root -ChangedPaths @(''scripts/lib/Unused.psm1'')'
        $readable=& $withoutTry '' $script $root
        $readable.Count|Should -Be 1
        $readable[0].TestFiles -join ','|Should -BeExactly 'unit/All.Tests.ps1'
        (& $withoutTry ([IO.Path]::Combine($root,'test','scripts','unit','Quoted.Tests.ps1')) $script $root).Count|Should -Be 0
    }

    It 'rejects the unsafe path <Case>' -ForEach @(
        @{Case='empty';Path=''}
        @{Case='rooted';Path='/scripts/lib/A.psm1'}
        @{Case='backslash';Path='scripts\lib\A.psm1'}
        @{Case='parent';Path='scripts/../src/x.ps1'}
        @{Case='NUL';Path="scripts/lib/A.psm1$([char]0)"}
    ) {
        {Get-QuietScriptsImpact -WorkspaceRoot $root -ChangedPaths @('scripts/lib/B.psm1',$Path)}|Should -Throw -ExpectedMessage 'ScriptsImpactPathInvalid'
    }

    It 'rejects <Path>, outside scripts/ and test/scripts/' -ForEach @(
        @{Path='src/Core/x.ps1'}
        @{Path='test/other/x.Tests.ps1'}
        @{Path='Scripts/lib/A.psm1'}
        @{Path='scriptsx/A.psm1'}
    ) {
        {Get-QuietScriptsImpact -WorkspaceRoot $root -ChangedPaths @($Path)}|Should -Throw -ExpectedMessage ('ScriptsImpactPathOutsideScripts: '+$Path)
    }

    It 'only grows when a change is added, whatever the order of the changes' {
        Invoke-QuietProperty -Name 'scripts impact is monotonic and order invariant' -Seed $seed -Count 25 -Generator {
            param([Random]$Random)
            $first=[string[]](Get-QuietRandomSubset -Random $Random -Items $selective)
            [pscustomobject]@{First=$first;Added=(Get-QuietRandomItem -Random $Random -Items $selective);Shuffled=[string[]](Get-QuietShuffle -Random $Random -Items (@($first)+@('scripts/lib/B.psm1')))}
        } -Property {
            param($Case)
            $before=Get-QuietScriptsImpact -WorkspaceRoot $root -ChangedPaths @($Case.First)
            $after=Get-QuietScriptsImpact -WorkspaceRoot $root -ChangedPaths (@($Case.First)+@($Case.Added))
            foreach($name in $before.TestFiles){if($name -cnotin $after.TestFiles){throw "test $name lost"}}
            foreach($name in $before.MutationTargets){if($name -cnotin $after.MutationTargets){throw "target $name lost"}}
            $ordered=Get-QuietScriptsImpact -WorkspaceRoot $root -ChangedPaths (@($Case.First)+@('scripts/lib/B.psm1'))
            $shuffled=Get-QuietScriptsImpact -WorkspaceRoot $root -ChangedPaths @($Case.Shuffled)
            ($ordered.TestFiles -join ',') -ceq ($shuffled.TestFiles -join ',') -and ($ordered.MutationTargets -join ',') -ceq ($shuffled.MutationTargets -join ',')
        }|Should -Be 25
    }
}

Describe 'Test-QuietScriptsTestsRequireBuild' {
    BeforeAll {$testsRoot=[IO.Path]::Combine((& $newFixture),'test','scripts')}

    It 'requires the build for <Case>: <Expected>' -ForEach @(
        @{Case='every test';Kind='All';Path=@();Expected=$true}
        @{Case='the unit tests';Kind='Unit';Path=@();Expected=$false}
        @{Case='the integration tests';Kind='Integration';Path=@();Expected=$true}
        @{Case='a kind in lower case';Kind='integration';Path=@();Expected=$true}
        @{Case='the directory that holds the declaring file';Kind='All';Path=@('integration');Expected=$true}
        @{Case='a directory with separators';Kind='All';Path=@('\integration\');Expected=$true}
        @{Case='a file with a Windows separator';Kind='All';Path=@('integration\Entry.Tests.ps1');Expected=$true}
        @{Case='the declaring file';Kind='All';Path=@('integration/Entry.Tests.ps1');Expected=$true}
        @{Case='a partial directory name';Kind='All';Path=@('integ');Expected=$false}
        @{Case='other files';Kind='All';Path=@('unit','unit/A.Tests.ps1');Expected=$false}
        @{Case='a declaring file outside the kind';Kind='Unit';Path=@('integration/Entry.Tests.ps1');Expected=$false}
        @{Case='a path that names no test';Kind='All';Path=@('unit/Missing.Tests.ps1');Expected=$false}
    ) {
        Test-QuietScriptsTestsRequireBuild -TestsRoot $testsRoot -Kind $Kind -Path $Path|Should -BeExactly $Expected
    }

    It 'requires the build for every test by default' {
        Test-QuietScriptsTestsRequireBuild -TestsRoot $testsRoot|Should -BeTrue
    }

    It 'ignores a quoted header' {
        Test-QuietScriptsTestsRequireBuild -TestsRoot $testsRoot -Path @('unit/Quoted.Tests.ps1')|Should -BeFalse
    }
}

Describe 'Resolve-QuietScriptsCiSelection' {
    BeforeAll {$root=& $newFixture}

    It 'expands the full scope to every test, kept as all, and every target in catalogue order' {
        $selection=Resolve-QuietScriptsCiSelection -WorkspaceRoot $root -Scope full -Tests all -Targets all
        $selection.AllTests|Should -BeTrue
        $selection.TestFiles|Should -Be $allTests
        $selection.MutationTargets -join ','|Should -BeExactly 'A,C'
        $selection.RequiresBuild|Should -BeTrue -Because 'integration/Entry.Tests.ps1 declares the build'
    }
    It 'deals the selected targets <Targets> into <Count> batches with <Alone> alone: <Expected>' -ForEach @(
        @{Targets='all';Count=8;Alone=@();Expected='batch-01=A;batch-02=C'}
        @{Targets='all';Count=1;Alone=@();Expected='batch-01=A,C'}
        @{Targets='["C"]';Count=2;Alone=@();Expected='batch-02=C'}
        @{Targets='all';Count=2;Alone=@('C');Expected='batch-01=C;batch-02=A'}
        @{Targets='[]';Count=8;Alone=@();Expected=''}
    ) {
        $selection=Resolve-QuietScriptsCiSelection -WorkspaceRoot $root -Scope scripts -Tests '[]' -Targets $Targets -MutationBatchCount $Count -MutationAlone $Alone
        (@($selection.MutationBatches|ForEach-Object {$_.Name+'='+($_.Targets -join ',')}) -join ';')|Should -BeExactly $Expected
        ,$selection.MutationBatches|Should -BeOfType [object[]] -Because 'one batch still serializes as a JSON array'
    }

    It 'deals into eight batches with no target alone unless told otherwise' {
        $selection=Resolve-QuietScriptsCiSelection -WorkspaceRoot $root -Scope full -Tests all -Targets all
        (@($selection.MutationBatches|ForEach-Object {$_.Name+'='+($_.Targets -join ',')}) -join ';')|Should -BeExactly 'batch-01=A;batch-02=C'
    }

    It 'rejects <Case> when dealing the batches' -ForEach @(
        @{Case='an unknown alone target';Count=8;Alone=@('B');Message='ScriptMutationBatchTargetUnknown: B'}
        @{Case='an alone target given twice';Count=8;Alone=@('A','A');Message='ScriptMutationBatchTargetDuplicate'}
        @{Case='no batch left for the other target';Count=1;Alone=@('A');Message='ScriptMutationBatchCountInvalid'}
    ) {
        {Resolve-QuietScriptsCiSelection -WorkspaceRoot $root -Scope scripts -Tests '[]' -Targets all -MutationBatchCount $Count -MutationAlone $Alone}|Should -Throw -ExpectedMessage $Message
    }

    It 'keeps the scripts selection <Tests> / <Targets> in catalogue order, building only for a test that declares it' -ForEach @(
        @{Tests='["unit/C.Tests.ps1","unit/A.Tests.ps1"]';Targets='["C","A"]';Files='unit/A.Tests.ps1,unit/C.Tests.ps1';Names='A,C';Build=$false}
        @{Tests='["integration/Entry.Tests.ps1"]';Targets='[]';Files='integration/Entry.Tests.ps1';Names='';Build=$true}
        @{Tests='[]';Targets='["C"]';Files='';Names='C';Build=$false}
        @{Tests='[]';Targets='all';Files='';Names='A,C';Build=$false}
    ) {
        $selection=Resolve-QuietScriptsCiSelection -WorkspaceRoot $root -Scope scripts -Tests $Tests -Targets $Targets
        $selection.AllTests|Should -BeFalse
        $selection.TestFiles -join ','|Should -BeExactly $Files
        $selection.MutationTargets -join ','|Should -BeExactly $Names
        $selection.RequiresBuild|Should -Be $Build
        ,$selection.TestFiles|Should -BeOfType [string[]]
        ,$selection.MutationTargets|Should -BeOfType [string[]]
    }

    It 'rejects <Case>' -ForEach @(
        @{Case='an unknown scope';Scope='Full';Tests='all';Targets='all';Message='ToolingScopeInvalid'}
        @{Case='a full scope with selected tests';Scope='full';Tests='[]';Targets='all';Message='ToolingFullScopeSelectsAll'}
        @{Case='a full scope with selected targets';Scope='full';Tests='all';Targets='["A"]';Message='ToolingFullScopeSelectsAll'}
        @{Case='a value that is not JSON';Scope='scripts';Tests='All';Targets='all';Message='ScriptsCiSelectionInvalid'}
        @{Case='a JSON string';Scope='scripts';Tests='"unit/A.Tests.ps1"';Targets='all';Message='ScriptsCiSelectionInvalid'}
        @{Case='a JSON object';Scope='scripts';Tests='all';Targets='{"A":1}';Message='ScriptsCiSelectionInvalid'}
        @{Case='a number in the list';Scope='scripts';Tests='[1]';Targets='all';Message='ScriptsCiSelectionInvalid'}
        @{Case='an empty name';Scope='scripts';Tests='all';Targets='[""]';Message='ScriptsCiSelectionInvalid'}
        @{Case='an unknown test file';Scope='scripts';Tests='["unit/Helper.ps1"]';Targets='all';Message='ScriptsCiTestUnknown: unit/Helper.ps1'}
        @{Case='a test name of another case';Scope='scripts';Tests='["unit/a.Tests.ps1"]';Targets='all';Message='ScriptsCiTestUnknown: unit/a.Tests.ps1'}
        @{Case='an unknown target';Scope='scripts';Tests='all';Targets='["A","B"]';Message='ScriptsCiTargetUnknown: B'}
    ) {
        {Resolve-QuietScriptsCiSelection -WorkspaceRoot $root -Scope $Scope -Tests $Tests -Targets $Targets}|Should -Throw -ExpectedMessage $Message
    }

    It 'runs the tests with the worker counts <Workers>: <Expected>' -ForEach @(
        @{Workers='[]';Expected='0'}
        @{Workers='[1]';Expected='1'}
        @{Workers='[11,1,64]';Expected='11,1,64'}
    ) {
        $selection=Resolve-QuietScriptsCiSelection -WorkspaceRoot $root -Scope full -Tests all -Targets all -Workers $Workers
        $selection.TestWorkers -join ','|Should -BeExactly $Expected
        ,$selection.TestWorkers|Should -BeOfType [int[]]
        (Resolve-QuietScriptsCiSelection -WorkspaceRoot $root -Scope full -Tests all -Targets all).TestWorkers|Should -BeExactly @(0) -Because 'the runner then derives the count from its processors'
    }

    It 'rejects the worker counts <Workers>' -ForEach @(
        @{Workers='three'},@{Workers='3'},@{Workers='{"a":1}'},@{Workers='["3"]'},@{Workers='[1.5]'},@{Workers='[0]'},@{Workers='[65]'},@{Workers='[3,0]'},@{Workers='[3,3]'},@{Workers='[null]'}
    ) {
        {Resolve-QuietScriptsCiSelection -WorkspaceRoot $root -Scope full -Tests all -Targets all -Workers $Workers}|Should -Throw -ExpectedMessage 'ScriptsCiWorkersInvalid'
    }

    It 'stops at an unreadable selected test file instead of guessing the build' {
        $script='param($Module,$Root) Import-Module $Module -DisableNameChecking; Resolve-QuietScriptsCiSelection -WorkspaceRoot $Root -Scope scripts -Tests ''["integration/Entry.Tests.ps1"]'' -Targets ''[]'''
        $readable=& $withoutTry '' $script $root
        $readable.Count|Should -Be 1
        $readable[0].RequiresBuild|Should -BeTrue
        (& $withoutTry ([IO.Path]::Combine($root,'test','scripts','integration','Entry.Tests.ps1')) $script $root).Count|Should -Be 0
    }

    It 'fails only with a typed error on fuzzed selections' {
        Invoke-QuietProperty -Name 'fuzzed CI selections fail typed' -Seed $seed -Count 60 -Generator {
            param([Random]$Random)
            $pieces=@('[',']','"','unit/A.Tests.ps1','A',',','{','}','null','1','all',' ',"`n",'\u0000','..')
            -join @(1..($Random.Next(1,8))|ForEach-Object {Get-QuietRandomItem -Random $Random -Items $pieces})
        } -Property {
            param([string]$Case)
            foreach($pair in @(@($Case,'all'),@('all',$Case))){
                try{$null=Resolve-QuietScriptsCiSelection -WorkspaceRoot $root -Scope scripts -Tests $pair[0] -Targets $pair[1]}
                catch{if($_.Exception.Message -cnotmatch '^(ScriptsCiSelectionInvalid|ScriptsCiTestUnknown: |ScriptsCiTargetUnknown: )'){throw $_}}
            }
            $true
        }|Should -Be 60
    }
}

Describe 'Get-QuietScriptMutationBatches' {
    BeforeAll {
        $catalogue=[string[]]@('T01','T02','T03','T04','T05','T06','T07','T08','T09','T10','T11')
        $format={param([object[]]$Batches)(@($Batches|ForEach-Object {$_.Name+'='+($_.Targets -join ',')}) -join ';')}
    }

    It 'deals <Case>' -ForEach @(
        @{Case='the catalogue in its order, one batch after the other';Selected='*';Count=3;Alone=@();Expected='batch-01=T01,T04,T07,T10;batch-02=T02,T05,T08,T11;batch-03=T03,T06,T09'}
        @{Case='every target into one batch';Selected='*';Count=1;Alone=@();Expected='batch-01=T01,T02,T03,T04,T05,T06,T07,T08,T09,T10,T11'}
        @{Case='each alone target into a batch of its own, in catalogue order';Selected='*';Count=4;Alone=@('T09','T02');Expected='batch-01=T02;batch-02=T09;batch-03=T01,T04,T06,T08,T11;batch-04=T03,T05,T07,T10'}
        @{Case='more batches than targets without an empty batch';Selected='T01,T02';Count=99;Alone=@();Expected='batch-01=T01;batch-02=T02'}
        @{Case='a selection without moving a target to another batch';Selected='T11,T03,T04';Count=3;Alone=@();Expected='batch-01=T04;batch-02=T11;batch-03=T03'}
        @{Case='a selected alone target and nothing else';Selected='T09';Count=4;Alone=@('T09','T02');Expected='batch-02=T09'}
        @{Case='a two-digit batch name in ordinal order';Selected='T10,T11';Count=11;Alone=@();Expected='batch-10=T10;batch-11=T11'}
        @{Case='no batch for an empty selection';Selected='';Count=3;Alone=@();Expected=''}
    ) {
        $names=[string[]]@(if($Selected -ceq '*'){$catalogue}else{$Selected.Split(',',[StringSplitOptions]::RemoveEmptyEntries)})
        & $format @(Get-QuietScriptMutationBatches -Catalogue $catalogue -Selected $names -Count $Count -Alone $Alone)|Should -BeExactly $Expected
    }

    It 'deals into eight batches and leaves no target alone by default' {
        & $format @(Get-QuietScriptMutationBatches -Catalogue $catalogue -Selected $catalogue)|Should -BeExactly 'batch-01=T01,T09;batch-02=T02,T10;batch-03=T03,T11;batch-04=T04;batch-05=T05;batch-06=T06;batch-07=T07;batch-08=T08'
    }

    It 'gives every alone target a batch when no other target is left' {
        & $format @(Get-QuietScriptMutationBatches -Catalogue @('A','B') -Selected @('A','B') -Count 2 -Alone @('B','A'))|Should -BeExactly 'batch-01=A;batch-02=B'
    }

    It 'returns typed names and targets, a single target included' {
        $batches=@(Get-QuietScriptMutationBatches -Catalogue $catalogue -Selected @('T05') -Count 3)
        $batches.Count|Should -Be 1
        $batches[0].Name|Should -BeOfType [string]
        ,$batches[0].Targets|Should -BeOfType [string[]]
        ($batches[0].PSObject.Properties.Name -join ',')|Should -BeExactly 'Name,Targets'
        (ConvertTo-Json -InputObject $batches -Compress)|Should -BeExactly '[{"Name":"batch-02","Targets":["T05"]}]'
    }

    It 'tells names apart by case' {
        & $format @(Get-QuietScriptMutationBatches -Catalogue @('a','A','b') -Selected @('A') -Count 2 -Alone @('A'))|Should -BeExactly 'batch-01=A'
        {Get-QuietScriptMutationBatches -Catalogue @('a','b') -Selected @('A') -Count 2}|Should -Throw -ExpectedMessage 'ScriptMutationBatchTargetUnknown: A'
    }

    It 'rejects <Case>' -ForEach @(
        @{Case='a catalogue name given twice';Catalogue=@('A','B','A');Selected=@('A');Count=2;Alone=@();Message='ScriptMutationBatchTargetDuplicate'}
        @{Case='a selected name given twice';Catalogue=@('A','B');Selected=@('B','B');Count=2;Alone=@();Message='ScriptMutationBatchTargetDuplicate'}
        @{Case='an alone name given twice';Catalogue=@('A','B');Selected=@('A');Count=2;Alone=@('B','B');Message='ScriptMutationBatchTargetDuplicate'}
        @{Case='a selected name outside the catalogue';Catalogue=@('A','B');Selected=@('C');Count=2;Alone=@();Message='ScriptMutationBatchTargetUnknown: C'}
        @{Case='an alone name outside the catalogue';Catalogue=@('A','B');Selected=@('A');Count=2;Alone=@('D');Message='ScriptMutationBatchTargetUnknown: D'}
        @{Case='more alone targets than batches';Catalogue=@('A','B','C');Selected=@('A');Count=2;Alone=@('A','B','C');Message='ScriptMutationBatchCountInvalid'}
        @{Case='no batch left for the targets that are not alone';Catalogue=@('A','B','C');Selected=@('A');Count=2;Alone=@('A','B');Message='ScriptMutationBatchCountInvalid'}
    ) {
        {Get-QuietScriptMutationBatches -Catalogue $Catalogue -Selected $Selected -Count $Count -Alone $Alone}|Should -Throw -ExpectedMessage $Message
    }

    It 'rejects <Count> batches' -ForEach @(@{Count=0},@{Count=100}) {
        {Get-QuietScriptMutationBatches -Catalogue @('A') -Selected @('A') -Count $Count}|Should -Throw
    }

    It 'keeps every target in its batch whatever is selected, and moves none when a target is appended' {
        Invoke-QuietProperty -Name 'stable mutation batches' -Seed $seed -Count 60 -Generator {
            param([Random]$Random)
            $size=$Random.Next(1,30)
            $all=[string[]]@(1..$size|ForEach-Object {'N{0:00}' -f $_})
            $count=$Random.Next(1,10)
            $alone=[string[]]@($all|Where-Object {$Random.Next(0,6) -eq 0}|Select-Object -First ([Math]::Max(0,$count-1)))
            [pscustomobject]@{All=$all;Count=$count;Alone=$alone;Selected=[string[]]@($all|Where-Object {$Random.Next(0,2) -eq 0})}
        } -Property {
            param($Case)
            $whole=@(Get-QuietScriptMutationBatches -Catalogue $Case.All -Selected $Case.All -Count $Case.Count -Alone $Case.Alone)
            $batchOfTarget=@{};foreach($batch in $whole){foreach($name in $batch.Targets){$batchOfTarget[$name]=$batch.Name}}
            if($batchOfTarget.Count -ne $Case.All.Count){throw 'a target is missing or dealt twice'}
            foreach($batch in $whole){if(@($batch.Targets|Where-Object {$_ -cin $Case.Alone}).Count -and $batch.Targets.Count -ne 1){throw 'an alone target shares its batch'}}
            $sizes=@($whole|Where-Object {$_.Targets[0] -cnotin $Case.Alone}|ForEach-Object {$_.Targets.Count})
            if($sizes.Count -and (($sizes|Measure-Object -Maximum).Maximum-($sizes|Measure-Object -Minimum).Minimum) -gt 1){
                # Batches left empty are not returned, so only the returned sizes are compared.
                throw 'the shared batches are not balanced'
            }
            $seen=[Collections.Generic.List[string]]::new()
            foreach($batch in @(Get-QuietScriptMutationBatches -Catalogue $Case.All -Selected $Case.Selected -Count $Case.Count -Alone $Case.Alone)){
                foreach($name in $batch.Targets){if($batchOfTarget[$name] -cne $batch.Name){throw 'the selection moved a target'};$seen.Add($name)}
            }
            if(($seen -join ',') -cne (@($Case.All|Where-Object {$_ -cin $Case.Selected}) -join ',') -and (@($seen|Sort-Object) -join ',') -cne (@($Case.Selected|Sort-Object) -join ',')){throw 'the selection is not dealt exactly'}
            foreach($batch in @(Get-QuietScriptMutationBatches -Catalogue ($Case.All+'Z99') -Selected $Case.All -Count $Case.Count -Alone $Case.Alone)){
                foreach($name in $batch.Targets){if($batchOfTarget[$name] -cne $batch.Name){throw 'an appended target moved another'}}
            }
            $true
        }|Should -Be 60
    }
}
