#requires -Version 7.6
BeforeAll {
    Import-Module ([IO.Path]::Combine($PSScriptRoot,'..','..','support','TestWorkspace.psm1')) -Force -DisableNameChecking -ErrorAction Stop
    $null=Import-QuietTestLibrary -Name ScriptShouldProcess
    $write={param($relative,$text)New-QuietTestFile ([IO.Path]::Combine($TestDrive,'ws',$relative)) $text}
    $null=& $write 'build/script-shouldprocess.json' '{"SchemaVersion":1,"ReadOnlyExceptions":[],"LegacyPaths":[]}'
}

Describe 'Get-QuietScriptShouldProcess test containers' {
    It 'classifies a Pester file with only Pester blocks at top level as TestContainer' {
        $path=& $write 'a/Only.Tests.ps1' "#requires -Version 7.6`nBeforeAll { Remove-Item x }`nDescribe d { It i { } }`nAfterAll { }"
        Get-QuietScriptShouldProcess $path|Should -BeExactly 'TestContainer'
    }
    It 'classifies a module with a literal exported compatibility alias as Library' {
        $path=& $write 'a/Alias.psm1' "function Assert-Thing { }`nSet-Alias -Name Ensure-Thing -Value Assert-Thing`nExport-ModuleMember -Function 'Assert-Thing' -Alias 'Ensure-Thing'"
        Get-QuietScriptShouldProcess $path|Should -BeExactly 'Library'
    }
    It 'classifies an alias that explicitly ignores ambient WhatIf as Library' {
        $path=& $write 'a/WhatIfAlias.psm1' "function Assert-Thing { }`nSet-Alias -Name Ensure-Thing -Value Assert-Thing -WhatIf:`$false`nExport-ModuleMember -Function 'Assert-Thing' -Alias 'Ensure-Thing'"
        Get-QuietScriptShouldProcess $path|Should -BeExactly 'Library'
    }
    It 'does not classify <Case> as TestContainer' -ForEach @(
        @{Case='a top-level effect';Name='Effect.Tests.ps1';Text="Remove-Item x`nDescribe d { It i { } }"}
        @{Case='a param block';Name='Param.Tests.ps1';Text="param(`$x)`nDescribe d { It i { } }"}
        @{Case='a non-test file name';Name='Helper.ps1';Text='Describe d { It i { } }'}
        @{Case='a pipeline after Describe';Name='Pipe.Tests.ps1';Text='Describe d { It i { } } | Out-File x'}
    ) {
        Get-QuietScriptShouldProcess (& $write ('b/'+$Name) $Text)|Should -Not -Be 'TestContainer'
    }

    It 'classifies a declaration-only module with permitted top-level commands as Library' {
        $text=@'
function Get-Fixture { }
Set-StrictMode -Version Latest
Set-Alias -Name Ensure-Fixture -Value Get-Fixture
Import-Module ([IO.Path]::Combine($PSScriptRoot,'Sibling.psm1')) -DisableNameChecking -ErrorAction Stop
Export-ModuleMember -Function Get-Fixture -Alias Ensure-Fixture
'@
        Get-QuietScriptShouldProcess (& $write 'c/Declaration.psm1' $text)|Should -BeExactly 'Library'
    }

    It 'rejects malformed or executable sources before classifying them' {
        $bad=& $write 'd/Broken.ps1' 'param('
        {Get-QuietScriptShouldProcess $bad}|Should -Throw -ExpectedMessage 'ScriptSafetyParseFailed:*'
        $effect=& $write 'd/Effect.psm1' "function Get-Fixture { }`nWrite-Output loaded"
        Get-QuietScriptShouldProcess $effect|Should -BeExactly 'Unclassified'
    }

    It 'requires both a literal local import and a real guarded target for a thin wrapper' {
        $scripts=[IO.Path]::Combine($TestDrive,'thin','scripts')
        $null=New-Item -ItemType Directory -Path ([IO.Path]::Combine($scripts,'lib')) -Force
        $wrapper=[IO.Path]::Combine($scripts,'Invoke-Fixture.ps1')
        $library=[IO.Path]::Combine($scripts,'lib','Fixture.psm1')
        [IO.File]::WriteAllText($library,"function Invoke-QuietScriptFixture { [CmdletBinding(SupportsShouldProcess)]param(); if(!`$PSCmdlet.ShouldProcess('fixture','write')){return} }`n",[Text.UTF8Encoding]::new($false))
        [IO.File]::WriteAllText($wrapper,"[CmdletBinding(SupportsShouldProcess)]param()`nImport-Module ([IO.Path]::Combine(`$PSScriptRoot,'lib/Fixture.psm1')) -DisableNameChecking -ErrorAction Stop`nInvoke-QuietScriptFixture @PSBoundParameters`n",[Text.UTF8Encoding]::new($false))
        Get-QuietScriptShouldProcess $wrapper|Should -BeExactly 'ShouldProcess'
        [IO.File]::WriteAllText($library,"function Invoke-QuietScriptFixture { [CmdletBinding(SupportsShouldProcess)]param(); 'no guard' }`n",[Text.UTF8Encoding]::new($false))
        Get-QuietScriptShouldProcess $wrapper|Should -BeExactly 'Unclassified'
    }

    It 'classifies guarded entry points and declarative syntax with exact boundaries' -ForEach @(
        @{Name='direct guard';Text="[CmdletBinding(SupportsShouldProcess)]param()`nif(!`$PSCmdlet.ShouldProcess('x','write')){return}";Expected='ShouldProcess'}
        @{Name='missing guard';Text='[CmdletBinding(SupportsShouldProcess)]param()';Expected='Unclassified'}
        @{Name='disabled ShouldProcess';Text="[CmdletBinding(SupportsShouldProcess=`$false)]param()`n`$PSCmdlet.ShouldProcess('x','write')";Expected='Unclassified'}
        @{Name='function only';Text='function Get-Fixture { }';Expected='Library'}
        @{Name='invalid strict mode argument';Text="function Get-Fixture { }`nSet-StrictMode (Get-Version)";Expected='Unclassified'}
        @{Name='invalid alias syntax';Text="function Get-Fixture { }`nSet-Alias -Name Ensure-Fixture -Value Get-Fixture -Scope Global";Expected='Unclassified'}
        @{Name='unsupported initializer';Text="function Get-Fixture { }`n`$script:ready=`$true";Expected='Unclassified'}
    ) {
        Get-QuietScriptShouldProcess (& $write ('shape/'+($Name -replace '\s','-')+'.ps1') $Text)|Should -BeExactly $Expected
    }
}

Describe 'Test-QuietScriptShouldProcessPolicy test containers' {
    It 'accepts containers under test/scripts and counts them' {
        $null=& $write 'test/scripts/unit/x/Ok.Tests.ps1' 'Describe d { It i { } }'
        (Test-QuietScriptShouldProcessPolicy -WorkspaceRoot ([IO.Path]::Combine($TestDrive,'ws'))).TestContainers|Should -BeGreaterOrEqual 1
    }
    It 'still requires ShouldProcess for a container outside test/scripts' {
        $root=[IO.Path]::Combine($TestDrive,'outside');$null=New-QuietTestFile ([IO.Path]::Combine($root,'build','script-shouldprocess.json')) '{"SchemaVersion":1,"ReadOnlyExceptions":[],"LegacyPaths":[]}'
        $null=New-QuietTestFile ([IO.Path]::Combine($root,'tools','Elsewhere.Tests.ps1')) 'Describe d { It i { } }'
        {Test-QuietScriptShouldProcessPolicy -WorkspaceRoot $root}|Should -Throw -ExpectedMessage 'ScriptShouldProcessRequired: tools/Elsewhere.Tests.ps1*'
    }

    It 'rejects malformed frozen legacy entries and reviewed exceptions' -ForEach @(
        @{Name='absolute legacy path';Policy='{"SchemaVersion":1,"ReadOnlyExceptions":[],"LegacyPaths":["/outside.ps1"]}';ExpectedError='ScriptShouldProcessLegacyPathInvalid'}
        @{Name='invalid legacy extension';Policy='{"SchemaVersion":1,"ReadOnlyExceptions":[],"LegacyPaths":["tools/file.txt"]}';ExpectedError='ScriptShouldProcessLegacyPathInvalid'}
        @{Name='bad exception hash';Policy='{"SchemaVersion":1,"LegacyPaths":[],"ReadOnlyExceptions":[{"Path":"scripts/Read.ps1","SHA256":"bad","Reason":"A sufficiently long reason for a read only exception."}]}';ExpectedError='ScriptShouldProcessExceptionInvalid'}
        @{Name='short exception reason';Policy='{"SchemaVersion":1,"LegacyPaths":[],"ReadOnlyExceptions":[{"Path":"scripts/Read.ps1","SHA256":"AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA","Reason":"short"}]}';ExpectedError='ScriptShouldProcessExceptionInvalid'}
    ) {
        $root=[IO.Path]::Combine($TestDrive,('bad-policy-'+[guid]::NewGuid().ToString('N')))
        $null=New-QuietTestFile ([IO.Path]::Combine($root,'build','script-shouldprocess.json')) $Policy
        {Test-QuietScriptShouldProcessPolicy -WorkspaceRoot $root}|Should -Throw -ExpectedMessage $ExpectedError
    }

    It 'accepts a content-bound read-only exception only when its hash matches' {
        $root=[IO.Path]::Combine($TestDrive,'exception-policy')
        $source='Get-Content fixture.txt'
        $null=New-QuietTestFile ([IO.Path]::Combine($root,'scripts','Read.ps1')) $source
        $hash=(Get-FileHash -LiteralPath ([IO.Path]::Combine($root,'scripts','Read.ps1')) -Algorithm SHA256).Hash
        $policy=@{SchemaVersion=1;LegacyPaths=@();ReadOnlyExceptions=@(@{Path='scripts/Read.ps1';SHA256=$hash;Reason='This entry is a read-only inventory fixture for tests.'})}
        $null=New-QuietTestFile ([IO.Path]::Combine($root,'build','script-shouldprocess.json')) ($policy|ConvertTo-Json -Depth 4 -Compress)
        (Test-QuietScriptShouldProcessPolicy -WorkspaceRoot $root).ReviewedReadOnly|Should -Be 1
        [IO.File]::WriteAllText([IO.Path]::Combine($root,'scripts','Read.ps1'),'Write-Output changed',[Text.UTF8Encoding]::new($false))
        {Test-QuietScriptShouldProcessPolicy -WorkspaceRoot $root}|Should -Throw -ExpectedMessage 'ScriptShouldProcessExceptionStale: scripts/Read.ps1'
    }

    It 'rejects missing policy, unsupported schema, duplicate legacy entries and duplicate exceptions' {
        $missing=[IO.Path]::Combine($TestDrive,'policy-missing')
        {Test-QuietScriptShouldProcessPolicy -WorkspaceRoot $missing}|Should -Throw -ExpectedMessage 'ScriptShouldProcessPolicyMissing'
        $root=[IO.Path]::Combine($TestDrive,'policy-invalid')
        $null=New-QuietTestFile ([IO.Path]::Combine($root,'build','script-shouldprocess.json')) '{"SchemaVersion":2,"LegacyPaths":[],"ReadOnlyExceptions":[]}'
        {Test-QuietScriptShouldProcessPolicy -WorkspaceRoot $root}|Should -Throw -ExpectedMessage 'ScriptShouldProcessPolicyInvalid'
        $null=New-QuietTestFile ([IO.Path]::Combine($root,'build','script-shouldprocess.json')) '{"SchemaVersion":1,"LegacyPaths":["scripts/Old.ps1","scripts/Old.ps1"],"ReadOnlyExceptions":[]}'
        {Test-QuietScriptShouldProcessPolicy -WorkspaceRoot $root}|Should -Throw -ExpectedMessage 'ScriptShouldProcessLegacyPathInvalid'
        $exception=@{Path='scripts/Read.ps1';SHA256=('A'*64);Reason='A sufficiently long reason for a read only exception.'}
        $policy=@{SchemaVersion=1;LegacyPaths=@();ReadOnlyExceptions=@($exception,$exception)}
        $null=New-QuietTestFile ([IO.Path]::Combine($root,'build','script-shouldprocess.json')) ($policy|ConvertTo-Json -Depth 4 -Compress)
        {Test-QuietScriptShouldProcessPolicy -WorkspaceRoot $root}|Should -Throw -ExpectedMessage 'ScriptShouldProcessExceptionInvalid'
    }

    It 'counts legacy entries, declarative libraries and guarded scripts while ignoring non-source files' {
        $root=[IO.Path]::Combine($TestDrive,'policy-counts')
        $null=New-QuietTestFile ([IO.Path]::Combine($root,'build','script-shouldprocess.json')) '{"SchemaVersion":1,"ReadOnlyExceptions":[],"LegacyPaths":["scripts/Legacy.ps1"]}'
        $null=New-QuietTestFile ([IO.Path]::Combine($root,'scripts','Legacy.ps1')) 'Write-Output legacy'
        $null=New-QuietTestFile ([IO.Path]::Combine($root,'scripts','Invoke-Guard.ps1')) "[CmdletBinding(SupportsShouldProcess)]param()`nif(!`$PSCmdlet.ShouldProcess('x','write')){return}"
        $null=New-QuietTestFile ([IO.Path]::Combine($root,'scripts','lib','Library.psm1')) 'function Get-Fixture { }'
        $null=New-QuietTestFile ([IO.Path]::Combine($root,'test','scripts','unit','Fixture.Tests.ps1')) 'Describe fixture { It works { } }'
        $null=New-QuietTestFile ([IO.Path]::Combine($root,'build','readme.txt')) 'ignored'
        $result=Test-QuietScriptShouldProcessPolicy -WorkspaceRoot $root
        $result.Guarded|Should -Be 1
        $result.Libraries|Should -Be 1
        $result.TestContainers|Should -Be 1
        $result.LegacyUnqualified|Should -Be 1
    }
}
