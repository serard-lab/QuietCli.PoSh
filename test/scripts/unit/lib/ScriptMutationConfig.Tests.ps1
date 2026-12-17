#requires -Version 7.6
BeforeAll {
    Import-Module ([IO.Path]::Combine($PSScriptRoot,'..','..','support','TestWorkspace.psm1')) -DisableNameChecking -ErrorAction Stop
    $script:module=Import-QuietTestLibrary -Name 'ScriptMutationConfig'
    $script:operators=@('ArithmeticOperator','BinaryOperator','BitwiseOperator','BooleanLiteral','CaseSensitivity','ComparisonOperator','ConditionalBoundary','ConditionForcing','NegationRemoval','NumberBoundary','NumberLiteral','ReturnValue','StringLiteral','StringOperatorRemoval')
    # A workspace with two modules and their tests, and the valid configuration of it as an ordered dictionary.
    $script:newWorkspace={
        $root=[IO.Path]::Combine($TestDrive,'ws-'+[guid]::NewGuid().ToString('N'))
        foreach($relative in 'scripts/lib/Alpha.psm1','scripts/lib/Beta.psm1','test/scripts/unit/lib/Alpha.Tests.ps1','test/scripts/unit/lib/Beta.Tests.ps1','test/scripts/unit/lib/Shared.Tests.ps1'){$null=New-QuietTestFile ([IO.Path]::Combine($root,$relative)) '# fixture'}
        $root
    }
    $script:newDocument={
        [ordered]@{
            '_comment'='fixture'
            mutate=@('scripts/lib/Alpha.psm1','scripts/lib/Beta.psm1')
            tests=[ordered]@{'scripts/lib/Alpha.psm1'=@('test/scripts/unit/lib/Alpha.Tests.ps1','test/scripts/unit/lib/Shared.Tests.ps1');'scripts/lib/Beta.psm1'=@('test/scripts/unit/lib/Beta.Tests.ps1')}
            operators=$script:operators
            sandboxSubtrees=@('scripts','test/scripts','.wsl')
            coveredLinesOnly=$true
            thresholds=[ordered]@{high=100;low=100;break=100}
            reportPath='artifacts/script-mutation/report.json'
            equivalents=[ordered]@{'scripts/lib/Beta.psm1:Get-Beta:0 -> 1'='The value is overwritten before it is read.'}
            '_minutes'=[ordered]@{'scripts/lib/Beta.psm1'=7}
            '_inputs'=[ordered]@{'scripts/lib/Alpha.psm1'=@('build/**','global.json')}
        }
    }
    $script:write={param([string]$Root,$Document)
        $path=[IO.Path]::Combine($Root,'test','scripts','psmutant.config.json')
        [IO.File]::WriteAllText($path,$(if($Document -is [string]){$Document}else{ConvertTo-Json -InputObject $Document -Depth 6}))
        $path
    }
}

Describe 'Get-QuietScriptMutationOperators' {
    It 'names the 14 PSMutant operators once each, in ordinal order' {
        $names=@(Get-QuietScriptMutationOperators)
        $names|Should -Be $script:operators
        @($names|Sort-Object -CaseSensitive -Unique)|Should -Be $names
    }
}

Describe 'Read-QuietScriptMutationConfig' {
    BeforeEach {
        $root=& $script:newWorkspace
        $document=& $script:newDocument
    }

    It 'returns each module with its tests, minutes, inputs and equivalents, in mutate order' {
        $config=Read-QuietScriptMutationConfig -Path (& $script:write $root $document) -WorkspaceRoot $root
        $config.Path|Should -BeExactly ([IO.Path]::Combine($root,'test','scripts','psmutant.config.json'))
        $config.Document['_comment']|Should -BeExactly 'fixture'
        @($config.Modules.Name)|Should -Be @('Alpha','Beta')
        $alpha,$beta=$config.Modules
        $alpha.Path|Should -BeExactly 'scripts/lib/Alpha.psm1'
        $alpha.Module|Should -BeExactly 'lib/Alpha.psm1'
        $alpha.ModulePath|Should -BeExactly ([IO.Path]::Combine($root,'scripts','lib','Alpha.psm1'))
        $alpha.UnitTestFiles|Should -Be @('unit/lib/Alpha.Tests.ps1','unit/lib/Shared.Tests.ps1')
        $alpha.Minutes|Should -Be 1
        $alpha.Inputs|Should -Be @('build/**','global.json')
        $alpha.Equivalents.Count|Should -Be 0
        $beta.Minutes|Should -Be 7
        $beta.Inputs.Count|Should -Be 0
        @($beta.Equivalents.Keys)|Should -Be @('scripts/lib/Beta.psm1:Get-Beta:0 -> 1')
    }

    It 'accepts a configuration without equivalents, minutes or inputs' {
        foreach($key in 'equivalents','_minutes','_inputs'){$document.Remove($key)}
        $config=Read-QuietScriptMutationConfig -Path (& $script:write $root $document) -WorkspaceRoot $root
        @($config.Modules.Minutes)|Should -Be @(1,1)
    }

    It 'reports a missing file' {
        {Read-QuietScriptMutationConfig -Path ([IO.Path]::Combine($root,'none.json')) -WorkspaceRoot $root}|Should -Throw -ExpectedMessage 'ScriptMutationConfigMissing: *none.json'
    }

    It 'rejects <Case>' -ForEach @(
        @{Case='text that is not JSON';Error='syntax';Edit={'{'}}
        @{Case='a JSON array';Error='syntax';Edit={'[1]'}}
        @{Case='an empty mutate';Error='mutate';Edit={param($d)$d.mutate=@();$d}}
        @{Case='a mutate path outside scripts/lib';Error='mutate';Edit={param($d)$d.mutate=@('scripts/Alpha.psm1','scripts/lib/Beta.psm1');$d}}
        @{Case='a missing module';Error='mutate';Edit={param($d)$d.mutate=@('scripts/lib/Alpha.psm1','scripts/lib/Gamma.psm1');$d}}
        @{Case='a module listed twice';Error='mutate';Edit={param($d)$d.mutate=@('scripts/lib/Alpha.psm1','scripts/lib/alpha.psm1');$d}}
        @{Case='a non-string module';Error='mutate';Edit={param($d)$d.mutate=@('scripts/lib/Alpha.psm1',3);$d}}
        @{Case='tests that are not an object';Error='tests';Edit={param($d)$d.tests=@('x');$d}}
        @{Case='tests for another module';Error='tests';Edit={param($d)$d.tests.Remove('scripts/lib/Beta.psm1');$d.tests['scripts/lib/Gamma.psm1']=@('test/scripts/unit/lib/Beta.Tests.ps1');$d}}
        @{Case='a module without tests';Error='tests';Edit={param($d)$d.tests.Remove('scripts/lib/Beta.psm1');$d}}
        @{Case='an empty test list';Error='tests';Edit={param($d)$d.tests['scripts/lib/Beta.psm1']=@();$d}}
        @{Case='an integration test';Error='tests';Edit={param($d)$d.tests['scripts/lib/Beta.psm1']=@('test/scripts/integration/lib/Beta.Tests.ps1');$d}}
        @{Case='a missing test file';Error='tests';Edit={param($d)$d.tests['scripts/lib/Beta.psm1']=@('test/scripts/unit/lib/Gamma.Tests.ps1');$d}}
        @{Case='13 operators';Error='operators';Edit={param($d)$d.operators=@($d.operators|Select-Object -Skip 1);$d}}
        @{Case='an operator listed twice';Error='operators';Edit={param($d)$d.operators=@($d.operators)+'StringLiteral';$d}}
        @{Case='an unknown operator';Error='operators';Edit={param($d)$d.operators=@($d.operators|Select-Object -Skip 1)+'Unknown';$d}}
        @{Case='mutants on uncovered lines';Error='coverage';Edit={param($d)$d.coveredLinesOnly=$false;$d}}
        @{Case='no coverage setting';Error='coverage';Edit={param($d)$d.Remove('coveredLinesOnly');$d}}
        @{Case='another sandbox';Error='sandbox';Edit={param($d)$d.sandboxSubtrees=@('scripts');$d}}
        @{Case='a break below 100';Error='threshold';Edit={param($d)$d.thresholds.break=99;$d}}
        @{Case='a textual break';Error='threshold';Edit={param($d)$d.thresholds.break='100';$d}}
        @{Case='no thresholds';Error='threshold';Edit={param($d)$d.Remove('thresholds');$d}}
        @{Case='equivalents that are not an object';Error='equivalents';Edit={param($d)$d.equivalents=@('x');$d}}
        @{Case='an equivalent of another file';Error='equivalents';Edit={param($d)$d.equivalents=[ordered]@{'scripts/lib/Gamma.psm1:F:a -> b'='The value is overwritten before it is read.'};$d}}
        @{Case='an equivalent without a description';Error='equivalents';Edit={param($d)$d.equivalents=[ordered]@{'scripts/lib/Beta.psm1:F'='The value is overwritten before it is read.'};$d}}
        @{Case='a short reason';Error='equivalents';Edit={param($d)$d.equivalents=[ordered]@{'scripts/lib/Beta.psm1:F:a -> b'='  too short           '};$d}}
        @{Case='a non-string reason';Error='equivalents';Edit={param($d)$d.equivalents=[ordered]@{'scripts/lib/Beta.psm1:F:a -> b'=12};$d}}
        @{Case='zero minutes';Error='minutes';Edit={param($d)$d['_minutes']['scripts/lib/Beta.psm1']=0;$d}}
        @{Case='1000 minutes';Error='minutes';Edit={param($d)$d['_minutes']['scripts/lib/Beta.psm1']=1000;$d}}
        @{Case='textual minutes';Error='minutes';Edit={param($d)$d['_minutes']['scripts/lib/Beta.psm1']='7';$d}}
        @{Case='minutes of another file';Error='minutes';Edit={param($d)$d['_minutes']=[ordered]@{'scripts/lib/Gamma.psm1'=2};$d}}
        @{Case='minutes that are not an object';Error='minutes';Edit={param($d)$d['_minutes']=@(1);$d}}
        @{Case='inputs that are not an object';Error='inputs';Edit={param($d)$d['_inputs']=@('x');$d}}
        @{Case='inputs of another file';Error='inputs';Edit={param($d)$d['_inputs']=[ordered]@{'scripts/lib/Gamma.psm1'=@('x')};$d}}
        @{Case='an empty input list';Error='inputs';Edit={param($d)$d['_inputs']['scripts/lib/Alpha.psm1']=@();$d}}
        @{Case='an input above the workspace';Error='inputs';Edit={param($d)$d['_inputs']['scripts/lib/Alpha.psm1']=@('../x');$d}}
        @{Case='an input listed twice';Error='inputs';Edit={param($d)$d['_inputs']['scripts/lib/Alpha.psm1']=@('x','x');$d}}
        @{Case='an absolute input';Error='inputs';Edit={param($d)$d['_inputs']['scripts/lib/Alpha.psm1']=@('/etc/x');$d}}
    ) {
        $path=& $script:write $root (& $Edit $document)
        {Read-QuietScriptMutationConfig -Path $path -WorkspaceRoot $root}|Should -Throw -ExpectedMessage "ScriptMutationConfigInvalid: $Error"
    }

    It 'validates the repository configuration' {
        $workspace=Get-QuietTestWorkspaceRoot
        $config=Read-QuietScriptMutationConfig -Path ([IO.Path]::Combine($workspace,'test','scripts','psmutant.config.json')) -WorkspaceRoot $workspace
        $config.Modules.Count|Should -BeGreaterThan 0
        @($config.Modules|Where-Object {$_.Name -ceq 'ScriptMutationConfig'}).Count|Should -Be 1
    }
}

Describe 'Select-QuietScriptMutationModules' {
    BeforeAll {
        $root=& $script:newWorkspace
        $script:config=Read-QuietScriptMutationConfig -Path (& $script:write $root (& $script:newDocument)) -WorkspaceRoot $root
    }

    It 'returns every module when no name is given' {
        @((Select-QuietScriptMutationModules -Config $script:config).Name)|Should -Be @('Alpha','Beta')
        @((Select-QuietScriptMutationModules -Config $script:config -Name @('',' ')).Name)|Should -Be @('Alpha','Beta')
    }

    It 'keeps the configuration order of the named modules' {
        @((Select-QuietScriptMutationModules -Config $script:config -Name 'Beta','Alpha').Name)|Should -Be @('Alpha','Beta')
        @((Select-QuietScriptMutationModules -Config $script:config -Name 'Beta').Name)|Should -Be @('Beta')
    }

    It 'rejects an unknown or differently cased name' {
        {Select-QuietScriptMutationModules -Config $script:config -Name 'Gamma'}|Should -Throw -ExpectedMessage 'ScriptMutationTargetUnknown: Gamma'
        {Select-QuietScriptMutationModules -Config $script:config -Name 'alpha'}|Should -Throw -ExpectedMessage 'ScriptMutationTargetUnknown: alpha'
    }
}

Describe 'New-QuietScriptMutationRunConfig' {
    BeforeAll {
        $root=& $script:newWorkspace
        $script:config=Read-QuietScriptMutationConfig -Path (& $script:write $root (& $script:newDocument)) -WorkspaceRoot $root
    }

    It 'keeps the PSMutant keys of the selected modules and sets the run' {
        $run=New-QuietScriptMutationRunConfig -Config $script:config -Modules @(Select-QuietScriptMutationModules -Config $script:config -Name 'Beta') -ReportPath 'C:/runs/r/report.json' -Workers 3 -TimeoutSeconds 900
        @($run.Keys|Where-Object {$_.StartsWith('_')}).Count|Should -Be 0
        $run.mutate|Should -Be @('scripts/lib/Beta.psm1')
        @($run.tests.Keys)|Should -Be @('scripts/lib/Beta.psm1')
        $run.tests['scripts/lib/Beta.psm1']|Should -Be @('test/scripts/unit/lib/Beta.Tests.ps1')
        @($run.equivalents.Keys)|Should -Be @('scripts/lib/Beta.psm1:Get-Beta:0 -> 1')
        $run.operators|Should -Be $script:operators
        $run.coveredLinesOnly|Should -BeTrue
        $run.workers|Should -Be 3
        $run.reportPath|Should -BeExactly 'C:/runs/r/report.json'
        $run.runTimeoutSeconds|Should -Be 900
        $script:config.Document.Contains('workers')|Should -BeFalse -Because 'the configuration read stays unchanged'
    }

    It 'drops the equivalents of modules left out, and defaults to the processors less one' {
        $run=New-QuietScriptMutationRunConfig -Config $script:config -Modules @(Select-QuietScriptMutationModules -Config $script:config -Name 'Alpha') -ReportPath 'r.json'
        $run.Contains('equivalents')|Should -BeFalse
        $run.workers|Should -Be 0
        $run.runTimeoutSeconds|Should -Be 3600
        $run.tests['scripts/lib/Alpha.psm1']|Should -Be @('test/scripts/unit/lib/Alpha.Tests.ps1','test/scripts/unit/lib/Shared.Tests.ps1')
    }
}

Describe 'Inputs globs' {
    BeforeEach {
        $root=[IO.Path]::Combine($TestDrive,'in-'+[guid]::NewGuid().ToString('N'))
        foreach($relative in 'build/a.json','build/deep/b.yaml','global.json','src/Core/test/T/x.psd1','src/Core/test/T/deep/y.psd1','docs/z.md'){$null=New-QuietTestFile ([IO.Path]::Combine($root,$relative)) $relative}
    }

    It 'matches <Path> against <Pattern>: <Expected>' -ForEach @(
        @{Pattern='global.json';Path='global.json';Expected=$true}
        @{Pattern='global.json';Path='sub/global.json';Expected=$false}
        @{Pattern='build/**';Path='build/deep/b.yaml';Expected=$true}
        @{Pattern='build/**';Path='builder/a.json';Expected=$false}
        @{Pattern='src/*/test/*/*.psd1';Path='src/Core/test/T/x.psd1';Expected=$true}
        @{Pattern='src/*/test/*/*.psd1';Path='src/Core/test/T/deep/y.psd1';Expected=$false}
        @{Pattern='src/**/y.psd1';Path='src/Core/test/T/deep/y.psd1';Expected=$true}
        @{Pattern='a.b';Path='aXb';Expected=$false}
        @{Pattern='Build/**';Path='build/a.json';Expected=$false}
    ) {
        Test-QuietScriptMutationInputMatch -Inputs @('docs/none',$Pattern) -RelativePath $Path|Should -Be $Expected
    }

    It 'matches nothing without patterns' {
        Test-QuietScriptMutationInputMatch -RelativePath 'global.json'|Should -BeFalse
    }

    It 'lists the files that the patterns name' {
        $files=@(Get-QuietScriptMutationInputFiles -WorkspaceRoot $root -Inputs @('build/**','global.json','missing.json','src/*/test/*/*.psd1'))
        @($files|ForEach-Object {[IO.Path]::GetRelativePath($root,$_).Replace('\','/')}|Sort-Object -CaseSensitive)|Should -Be @('build/a.json','build/deep/b.yaml','global.json','src/Core/test/T/x.psd1')
        @(Get-QuietScriptMutationInputFiles -WorkspaceRoot $root).Count|Should -Be 0
    }

    It 'fingerprints the paths and bytes of the named files' {
        $inputs=@('build/**','global.json')
        $first=Get-QuietScriptMutationInputsFingerprint -WorkspaceRoot $root -Inputs $inputs
        $first|Should -Match '^[0-9a-f]{64}$'
        Get-QuietScriptMutationInputsFingerprint -WorkspaceRoot $root -Inputs @('global.json','build/**')|Should -BeExactly $first -Because 'the order of the patterns does not matter'
        Get-QuietScriptMutationInputsFingerprint -WorkspaceRoot $root -Inputs $inputs|Should -BeExactly $first
        $null=New-QuietTestFile ([IO.Path]::Combine($root,'docs','z.md')) 'changed outside the inputs'
        Get-QuietScriptMutationInputsFingerprint -WorkspaceRoot $root -Inputs $inputs|Should -BeExactly $first
        [IO.File]::WriteAllText([IO.Path]::Combine($root,'build','deep','b.yaml'),'changed')
        $edited=Get-QuietScriptMutationInputsFingerprint -WorkspaceRoot $root -Inputs $inputs
        $edited|Should -Not -BeExactly $first
        $null=New-QuietTestFile ([IO.Path]::Combine($root,'build','c.json')) 'new'
        Get-QuietScriptMutationInputsFingerprint -WorkspaceRoot $root -Inputs $inputs|Should -Not -BeExactly $edited
    }

    It 'counts a pattern without a match by its text' {
        $none=Get-QuietScriptMutationInputsFingerprint -WorkspaceRoot $root -Inputs @('nothing/**')
        $none|Should -Not -BeExactly (Get-QuietScriptMutationInputsFingerprint -WorkspaceRoot $root -Inputs @('other/**'))
        $none|Should -Not -BeExactly (Get-QuietScriptMutationInputsFingerprint -WorkspaceRoot $root)
    }

    It 'renames a file: same bytes, another fingerprint' {
        $before=Get-QuietScriptMutationInputsFingerprint -WorkspaceRoot $root -Inputs @('build/**')
        [IO.File]::Move([IO.Path]::Combine($root,'build','a.json'),[IO.Path]::Combine($root,'build','renamed.json'))
        Get-QuietScriptMutationInputsFingerprint -WorkspaceRoot $root -Inputs @('build/**')|Should -Not -BeExactly $before
    }
}
