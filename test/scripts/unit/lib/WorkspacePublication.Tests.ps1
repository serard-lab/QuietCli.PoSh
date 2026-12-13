#requires -Version 7.6
BeforeAll {
    Import-Module ([IO.Path]::Combine($PSScriptRoot,'..','..','support','TestWorkspace.psm1')) -DisableNameChecking -ErrorAction Stop
    $null=Import-QuietTestLibrary -Name 'WorkspacePublication'
}

Describe 'Invoke-WorkspacePublication' {
    BeforeEach {
        $root=[IO.Path]::Combine($TestDrive,'ws-'+[guid]::NewGuid().ToString('N'))
        $output=[IO.Path]::Combine($root,'lib','engine')
        $null=New-QuietTestFile ([IO.Path]::Combine($output,'Engine.dll')) 'old engine'
        $null=New-QuietTestFile ([IO.Path]::Combine($output,'win-x64','Engine.dll')) 'other RID slot'
        $script:published=[ordered]@{'Engine.dll'='new engine';'Engine.deps.json'='deps';'runtimes/linux-x64/native.so'='native'}
        $script:nativeCalls=[Collections.Generic.List[object]]::new()
        Mock Invoke-WorkspaceNative -ModuleName WorkspacePublication {
            param($FilePath,$Arguments,$WorkingDirectory)
            $script:nativeCalls.Add([pscustomobject]@{FilePath=$FilePath;Arguments=@($Arguments);WorkingDirectory=$WorkingDirectory})
            $staging=$Arguments[[Array]::IndexOf($Arguments,'-o')+1]
            foreach($entry in $script:published.GetEnumerator()){
                $path=[IO.Path]::Combine($staging,$entry.Key)
                [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($path))
                [IO.File]::WriteAllText($path,$entry.Value)
            }
            [pscustomobject]@{ExitCode=0}
        }
        $script:arguments={param([string]$Output=$output) @('publish','src/Engine.csproj','-c','Release','-o',$Output,'--no-build')}
        $script:read={param([string]$Relative) [IO.File]::ReadAllText([IO.Path]::Combine($output,$Relative))}
    }

    It 'publishes into a fresh directory, then replaces only the published files' {
        $result=Invoke-WorkspacePublication -Arguments (& $script:arguments) -WorkspaceRoot $root -Confirm:$false
        $result.ExitCode|Should -Be 0
        & $script:read 'Engine.dll'|Should -BeExactly 'new engine'
        & $script:read 'runtimes/linux-x64/native.so'|Should -BeExactly 'native'
        & $script:read 'win-x64/Engine.dll'|Should -BeExactly 'other RID slot'
        @(Get-ChildItem -LiteralPath $output -Force -Directory|Where-Object Name -like '.quiet-*')|Should -HaveCount 0
        $call=$script:nativeCalls[0]
        $call.FilePath|Should -BeExactly 'dotnet'
        $call.WorkingDirectory|Should -BeExactly $root
        $call.Arguments[5]|Should -Match '[\\/]\.quiet-publish-[0-9a-f]{32}$'
        $call.Arguments[0..4]|Should -Be @('publish','src/Engine.csproj','-c','Release','-o')
    }

    It 'restores every previous file when a replacement fails' {
        # A directory where a published file must go makes its move fail after earlier files were installed.
        [void][IO.Directory]::CreateDirectory([IO.Path]::Combine($output,'runtimes','linux-x64','native.so'))
        {Invoke-WorkspacePublication -Arguments (& $script:arguments) -WorkspaceRoot $root -Confirm:$false}|Should -Throw
        & $script:read 'Engine.dll'|Should -BeExactly 'old engine'
        Test-Path -LiteralPath ([IO.Path]::Combine($output,'Engine.deps.json'))|Should -BeFalse
        @(Get-ChildItem -LiteralPath $output -Force -Directory|Where-Object Name -like '.quiet-*')|Should -HaveCount 0
    }

    It 'keeps the current distribution when the native publication fails or publishes nothing' {
        Mock Invoke-WorkspaceNative -ModuleName WorkspacePublication {throw 'WorkspaceNativeFailed: dotnet'}
        {Invoke-WorkspacePublication -Arguments (& $script:arguments) -WorkspaceRoot $root -Confirm:$false}|Should -Throw -ExpectedMessage 'WorkspaceNativeFailed: dotnet'
        & $script:read 'Engine.dll'|Should -BeExactly 'old engine'
        $script:published=[ordered]@{}
        Mock Invoke-WorkspaceNative -ModuleName WorkspacePublication {[pscustomobject]@{ExitCode=0}}
        {Invoke-WorkspacePublication -Arguments (& $script:arguments) -WorkspaceRoot $root -Confirm:$false}|Should -Throw -ExpectedMessage 'WorkspacePublicationEmpty'
        & $script:read 'Engine.dll'|Should -BeExactly 'old engine'
        @(Get-ChildItem -LiteralPath $output -Force -Directory|Where-Object Name -like '.quiet-*')|Should -HaveCount 0
    }

    It 'rejects <Case> before any effect' -ForEach @(
        @{Case='another dotnet verb';Arguments={@('build','-o',$output)};Error='WorkspacePublicationArgumentsInvalid'}
        @{Case='a missing output';Arguments={@('publish','x.csproj')};Error='WorkspacePublicationArgumentsInvalid'}
        @{Case='an output option without value';Arguments={@('publish','-o')};Error='WorkspacePublicationArgumentsInvalid'}
        @{Case='two outputs';Arguments={@('publish','-o',$output,'-o',$output)};Error='WorkspacePublicationArgumentsInvalid'}
        @{Case='a relative output';Arguments={@('publish','-o','lib/engine')};Error='WorkspacePublicationOutputNotAbsolute'}
        @{Case='the workspace itself';Arguments={@('publish','-o',$root)};Error='WorkspacePublicationOutsideWorkspace'}
        @{Case='a sibling directory';Arguments={@('publish','-o',($root+'-other'))};Error='WorkspacePublicationOutsideWorkspace'}
        @{Case='an escaping output';Arguments={@('publish','-o',[IO.Path]::Combine($root,'..','elsewhere'))};Error='WorkspacePublicationOutsideWorkspace'}
    ) {
        {Invoke-WorkspacePublication -Arguments (& $Arguments) -WorkspaceRoot $root -Confirm:$false}|Should -Throw -ExpectedMessage $Error
        Should -Invoke Invoke-WorkspaceNative -ModuleName WorkspacePublication -Exactly 0
    }

    It 'refuses an output reached through a directory link' -Skip:(!$IsWindows) {
        $target=[IO.Path]::Combine($TestDrive,'target-'+[guid]::NewGuid().ToString('N'))
        [void][IO.Directory]::CreateDirectory($target)
        $null=New-Item -ItemType Junction -Path ([IO.Path]::Combine($root,'linked')) -Target $target
        {Invoke-WorkspacePublication -Arguments (& $script:arguments ([IO.Path]::Combine($root,'linked','engine'))) -WorkspaceRoot $root -Confirm:$false}|Should -Throw -ExpectedMessage 'WorkspacePublicationLinkedDirectory'
        Should -Invoke Invoke-WorkspaceNative -ModuleName WorkspacePublication -Exactly 0
    }

    It 'publishes nothing under WhatIf' {
        Invoke-WorkspacePublication -Arguments (& $script:arguments) -WorkspaceRoot $root -WhatIf
        Should -Invoke Invoke-WorkspaceNative -ModuleName WorkspacePublication -Exactly 0
        & $script:read 'Engine.dll'|Should -BeExactly 'old engine'
        @(Get-ChildItem -LiteralPath $output -Force -Directory|Where-Object Name -like '.quiet-*')|Should -HaveCount 0
    }
}
