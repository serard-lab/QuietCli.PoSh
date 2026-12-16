#requires -Version 7.6
BeforeAll {
    Import-Module ([IO.Path]::Combine($PSScriptRoot, '..', '..', 'support', 'TestWorkspace.psm1')) -DisableNameChecking -ErrorAction Stop
    $script:mutationModule = Import-QuietTestLibrary -Name 'Invoke-ScriptsMutation'
    $script:libraryPath = $mutationModule.Path
    $script:signLibrary = @'
function Get-Sign {
    param([int]$Value)
    if($Value -gt 0){return 'positive'}
    if($Value -lt 0){return 'negative'}
    'zero'
}
Export-ModuleMember -Function Get-Sign
'@
    $import = "BeforeAll { Import-Module ([IO.Path]::Combine(`$env:QUIETCLI_SCRIPTS_ROOT,'lib','Sign.psm1')) -Force -DisableNameChecking -ErrorAction Stop }`n"
    $script:strongTest = $import + "Describe 'Get-Sign' { It 'classifies <Value>' -ForEach @(@{Value=1;Expected='positive'},@{Value=0;Expected='zero'},@{Value=-1;Expected='negative'}) { Get-Sign `$Value | Should -BeExactly `$Expected } }`n"
    # Run by the real campaign below: a slot worker's TEMP, so its TestDrive, is the campaign directory <run>/tmp.
    $script:tempTest = "Describe 'slot temporary directory' { It 'is the campaign directory' { `$separator=[regex]::Escape([string][IO.Path]::DirectorySeparatorChar); [IO.Path]::GetTempPath() | Should -Match ('run'+`$separator+'tmp'+`$separator+'?$'); `$TestDrive.StartsWith([IO.Path]::GetTempPath()) | Should -BeTrue } }`n"
    function New-MutationFixture([string]$Targets = "@{Name='Sign';Module='lib/Sign.psm1';Functions=@('Get-Sign');UnitTestFiles=@('unit/Sign.Tests.ps1');Break=100}") {
        $root = [IO.Path]::Combine($TestDrive, [guid]::NewGuid().ToString('N'))
        $null = New-QuietTestFile -Path ([IO.Path]::Combine($root, 'scripts', 'lib', 'Sign.psm1')) -Text $signLibrary
        $null = New-QuietTestFile -Path ([IO.Path]::Combine($root, 'tests', 'unit', 'Sign.Tests.ps1')) -Text $strongTest
        $null = New-QuietTestFile -Path ([IO.Path]::Combine($root, 'tests', 'mutation.targets.psd1')) -Text "@{Targets=@($Targets)}`n"
        [pscustomobject]@{
            Root = $root; Scripts = [IO.Path]::Combine($root, 'scripts'); Tests = [IO.Path]::Combine($root, 'tests')
            Targets = [IO.Path]::Combine($root, 'tests', 'mutation.targets.psd1'); Run = [IO.Path]::Combine($root, 'run'); Cache = [IO.Path]::Combine($root, 'cache')
        }
    }
}

Describe 'Write-QuietScriptsMutantSource' {
    BeforeEach {
        $script:path = [IO.Path]::Combine($TestDrive, 'slot-' + [guid]::NewGuid().ToString('N') + '.psm1')
        [IO.File]::WriteAllText($script:path, "original`n")
        $script:waits = 0
    }

    It 'writes the exact bytes without waiting' {
        Mock Wait-QuietScriptsMutantWriteRetry -ModuleName $script:mutationModule.Name { $script:waits++ }
        & $script:mutationModule { param($p) Write-QuietScriptsMutantSource -Path $p -Bytes ([byte[]](0xC3, 0xA9, 0x0A)) } $script:path
        [IO.File]::ReadAllBytes($script:path) | Should -Be @(0xC3, 0xA9, 0x0A)
        $script:waits | Should -Be 0
    }

    It 'retries a file another process holds until it is released' -Skip:(!$IsWindows) {
        $script:hold = [IO.File]::Open($script:path, [IO.FileMode]::Open, [IO.FileAccess]::Read, [IO.FileShare]::Read)
        Mock Wait-QuietScriptsMutantWriteRetry -ModuleName $script:mutationModule.Name { $script:waits++; if ($script:waits -eq 2) { $script:hold.Dispose() } }
        try { & $script:mutationModule { param($p) Write-QuietScriptsMutantSource -Path $p -Bytes ([byte[]](0x6D, 0x0A)) } $script:path } finally { $script:hold.Dispose() }
        $script:waits | Should -Be 2
        [IO.File]::ReadAllText($script:path) | Should -BeExactly "m`n"
    }

    It 'raises the last failure after nine waits on a file that stays held' -Skip:(!$IsWindows) {
        Mock Wait-QuietScriptsMutantWriteRetry -ModuleName $script:mutationModule.Name { $script:waits++ }
        $hold = [IO.File]::Open($script:path, [IO.FileMode]::Open, [IO.FileAccess]::Read, [IO.FileShare]::Read)
        try { { & $script:mutationModule { param($p) Write-QuietScriptsMutantSource -Path $p -Bytes ([byte[]](0x6D)) } $script:path } | Should -Throw '*being used by another process*' } finally { $hold.Dispose() }
        $script:waits | Should -Be 9
        [IO.File]::ReadAllText($script:path) | Should -BeExactly "original`n"
    }

    It 'raises a failure that is not a held file without waiting' {
        Mock Wait-QuietScriptsMutantWriteRetry -ModuleName $script:mutationModule.Name { $script:waits++ }
        $missing = [IO.Path]::Combine($TestDrive, [guid]::NewGuid().ToString('N'), 'absent.psm1')
        { & $script:mutationModule { param($p) Write-QuietScriptsMutantSource -Path $p -Bytes ([byte[]](0x6D)) } $missing } | Should -Throw
        $script:waits | Should -Be 0
    }
}

Describe 'Copy-QuietScriptsMutationTree' {
    It 'copies files and nested directories and returns the copy root' {
        $source = [IO.Path]::Combine($TestDrive, [guid]::NewGuid().ToString('N'))
        $null = New-QuietTestFile -Path ([IO.Path]::Combine($source, 'Root.ps1')) -Text "root`n"
        $null = New-QuietTestFile -Path ([IO.Path]::Combine($source, 'lib', 'deep', 'Deep.psm1')) -Text "deep`n"
        $null = [IO.Directory]::CreateDirectory([IO.Path]::Combine($source, 'empty'))
        $destination = [IO.Path]::Combine($TestDrive, [guid]::NewGuid().ToString('N'), 'slot')
        Copy-QuietScriptsMutationTree -Source $source -Destination $destination | Should -BeExactly $destination
        [IO.File]::ReadAllText([IO.Path]::Combine($destination, 'Root.ps1')) | Should -BeExactly "root`n"
        [IO.File]::ReadAllText([IO.Path]::Combine($destination, 'lib', 'deep', 'Deep.psm1')) | Should -BeExactly "deep`n"
        [IO.Directory]::Exists([IO.Path]::Combine($destination, 'empty')) | Should -Be $true
    }

    It 'skips linked directories' {
        $source = [IO.Path]::Combine($TestDrive, [guid]::NewGuid().ToString('N'))
        $outside = [IO.Path]::Combine($TestDrive, [guid]::NewGuid().ToString('N'))
        $null = New-QuietTestFile -Path ([IO.Path]::Combine($source, 'lib', 'Own.psm1')) -Text "own`n"
        $null = New-QuietTestFile -Path ([IO.Path]::Combine($outside, 'Foreign.psm1')) -Text "foreign`n"
        $null = New-Item -ItemType $(if ($IsWindows) { 'Junction' } else { 'SymbolicLink' }) -Path ([IO.Path]::Combine($source, 'linked')) -Target $outside
        $destination = [IO.Path]::Combine($TestDrive, [guid]::NewGuid().ToString('N'))
        $null = Copy-QuietScriptsMutationTree -Source $source -Destination $destination
        Test-Path -LiteralPath ([IO.Path]::Combine($destination, 'linked')) | Should -Be $false
        [IO.File]::Exists([IO.Path]::Combine($destination, 'lib', 'Own.psm1')) | Should -Be $true
    }

    It 'refuses to overwrite a file already present in the destination' {
        $source = [IO.Path]::Combine($TestDrive, [guid]::NewGuid().ToString('N'))
        $null = New-QuietTestFile -Path ([IO.Path]::Combine($source, 'Root.ps1')) -Text "new`n"
        $destination = [IO.Path]::Combine($TestDrive, [guid]::NewGuid().ToString('N'))
        $null = New-QuietTestFile -Path ([IO.Path]::Combine($destination, 'Root.ps1')) -Text "old`n"
        { Copy-QuietScriptsMutationTree -Source $source -Destination $destination } | Should -Throw
        [IO.File]::ReadAllText([IO.Path]::Combine($destination, 'Root.ps1')) | Should -BeExactly "old`n"
    }
}

Describe 'Get-QuietScriptsMutantMark' {
    It 'marks <Status> as <Expected>' -ForEach @(
        @{ Status = 'Killed'; Expected = [string][char]0x2713 }
        @{ Status = 'Survived'; Expected = [string][char]0x2717 }
        @{ Status = 'Timeout'; Expected = [string][char]0x221E }
        @{ Status = 'Equivalent'; Expected = 'Equivalent' }
        @{ Status = 'killed'; Expected = 'killed' }
    ) {
        & $script:mutationModule { param($Status) Get-QuietScriptsMutantMark -Status $Status } $Status | Should -BeExactly $Expected
    }
}
Describe 'Copy-QuietScriptsMutationInputs' {
    BeforeEach {
        $script:workspace = [IO.Path]::Combine($TestDrive, [guid]::NewGuid().ToString('N'))
        $script:scripts = [IO.Path]::Combine($workspace, 'scripts')
        $script:slot = [IO.Path]::Combine($TestDrive, [guid]::NewGuid().ToString('N'))
        $null = New-QuietTestFile -Path ([IO.Path]::Combine($workspace, 'src', 'Core', 'resources', 'lock.json')) -Text "lock`n"
        $null = New-QuietTestFile -Path ([IO.Path]::Combine($workspace, 'src', 'Core', 'resources', 'yaml', 'Parser.dll')) -Text "parser`n"
        $null = New-QuietTestFile -Path ([IO.Path]::Combine($scripts, 'lib', 'Own.psm1')) -Text "own`n"
        $null = New-QuietTestFile -Path ([IO.Path]::Combine($slot, 'scripts', 'lib', 'Own.psm1')) -Text "mutant`n"
    }

    It 'copies each input outside the scripts beside the slot copy and returns its repository path' {
        $copied = Copy-QuietScriptsMutationInputs -WorkspaceRoot $workspace -ScriptsRoot $scripts -Inputs @('src/Core/resources/lock.json', 'src/Core/resources/yaml/**') -SlotRoot $slot
        $copied | Should -BeExactly @('src/Core/resources/lock.json', 'src/Core/resources/yaml/Parser.dll')
        [IO.File]::ReadAllText([IO.Path]::Combine($slot, 'src', 'Core', 'resources', 'lock.json')) | Should -BeExactly "lock`n"
        [IO.File]::ReadAllText([IO.Path]::Combine($slot, 'src', 'Core', 'resources', 'yaml', 'Parser.dll')) | Should -BeExactly "parser`n"
    }

    It 'leaves the scripts copy alone and overwrites an earlier input copy' {
        $null = New-QuietTestFile -Path ([IO.Path]::Combine($slot, 'src', 'Core', 'resources', 'lock.json')) -Text "stale`n"
        $copied = Copy-QuietScriptsMutationInputs -WorkspaceRoot $workspace -ScriptsRoot $scripts -Inputs @('scripts/lib/Own.psm1', 'src/Core/resources/lock.json') -SlotRoot $slot
        $copied | Should -BeExactly @('src/Core/resources/lock.json')
        [IO.File]::ReadAllText([IO.Path]::Combine($slot, 'scripts', 'lib', 'Own.psm1')) | Should -BeExactly "mutant`n"
        [IO.File]::ReadAllText([IO.Path]::Combine($slot, 'src', 'Core', 'resources', 'lock.json')) | Should -BeExactly "lock`n"
    }

    It 'returns an empty list without inputs or without a match' -ForEach @(
        @{ Inputs = @() }
        @{ Inputs = @('src/Core/resources/missing.json') }
    ) {
        $copied = Copy-QuietScriptsMutationInputs -WorkspaceRoot $workspace -ScriptsRoot $scripts -Inputs $Inputs -SlotRoot $slot
        $copied.Count | Should -Be 0
        [IO.Directory]::Exists([IO.Path]::Combine($slot, 'src')) | Should -Be $false
    }
}

Describe 'Invoke-QuietScriptInvokeScriptsMutation' {
    BeforeEach {
        $script:fixture = New-MutationFixture
        $script:workerState = 'Success'
        $script:workerReport = [ordered]@{ Passed = $true; Incomplete = $false; Targets = @([ordered]@{ Name = 'Sign'; Score = 100; Break = 100; Passed = $true; Killed = 9; Timeout = 0; Survived = 0; CompileError = 0; Equivalent = 0; Cached = 0 }) }
        Mock Write-Host -ModuleName 'Invoke-ScriptsMutation' {}
        Mock Initialize-QuietTestTools -ModuleName 'Invoke-ScriptsMutation' { [pscustomobject]@{ PesterModulePath = 'C:/tools/Pester.psd1' } }
        # Never touch the real Defender preferences, even from an elevated session.
        Mock Enter-QuietDefenderTemporaryExclusion -ModuleName 'Invoke-ScriptsMutation' { $null }
        Mock Exit-QuietDefenderTemporaryExclusion -ModuleName 'Invoke-ScriptsMutation' {}
        Mock Test-QuietScriptsMutationWindowsHost -ModuleName 'Invoke-ScriptsMutation' { $true }
        Mock Invoke-QuietScriptsSupervisedWorker -ModuleName 'Invoke-ScriptsMutation' {
            if ($null -ne $script:workerReport) { [IO.File]::WriteAllText([IO.Path]::Combine($RunDirectory, 'report.json'), ($script:workerReport | ConvertTo-Json -Depth 6)) }
            [pscustomobject]@{ State = [pscustomobject]@{ State = $script:workerState } }
        }
        $script:common = @{ WorkspaceRoot = $fixture.Root; ScriptsRoot = $fixture.Scripts; TestsRoot = $fixture.Tests; TargetsPath = $fixture.Targets; Headless = $true; Seed = 4242; RunDirectory = $fixture.Run; CacheDirectory = $fixture.Cache }
    }

    It 'rejects conflicting cache options (<Case>)' -ForEach @(
        @{ Case = 'NoCache with PruneCache'; Options = @{ NoCache = $true; PruneCache = $true } }
        @{ Case = 'NoCache with NoInputCache'; Options = @{ NoCache = $true; NoInputCache = $true } }
    ) {
        { Invoke-QuietScriptInvokeScriptsMutation @common @Options } | Should -Throw -ExpectedMessage 'ScriptMutationCacheOptionsConflict'
        Should -Invoke Initialize-QuietTestTools -ModuleName 'Invoke-ScriptsMutation' -Times 0 -Exactly
    }

    It 'rejects a missing <Root>' -ForEach @(
        @{ Root = 'scripts-root'; Key = 'ScriptsRoot' }
        @{ Root = 'tests-root'; Key = 'TestsRoot' }
    ) {
        $common[$Key] = [IO.Path]::Combine($fixture.Root, 'missing')
        { Invoke-QuietScriptInvokeScriptsMutation @common } | Should -Throw -ExpectedMessage "ScriptMutationPathInvalid: $Root"
    }

    It 'rejects an unknown target before preparing tools' {
        { Invoke-QuietScriptInvokeScriptsMutation @common -Target 'Sign', 'Other' } | Should -Throw -ExpectedMessage 'ScriptMutationTargetUnknown: Other'
        Should -Invoke Initialize-QuietTestTools -ModuleName 'Invoke-ScriptsMutation' -Times 0 -Exactly
    }

    It 'rejects a stale equivalent declaration before preparing tools' {
        $fixture = New-MutationFixture "@{Name='Sign';Module='lib/Sign.psm1';Functions=@('Get-Sign');UnitTestFiles=@('unit/Sign.Tests.ps1');Break=100;Equivalent=@(@{Function='Get-Sign';Mutator='StringLiteral';Original=`"'absent'`";Replacement=`"''`";Reason='A declaration that matches no mutant of the function.'})}"
        $common.ScriptsRoot = $fixture.Scripts; $common.TestsRoot = $fixture.Tests; $common.TargetsPath = $fixture.Targets; $common.RunDirectory = $fixture.Run
        { Invoke-QuietScriptInvokeScriptsMutation @common } | Should -Throw -ExpectedMessage 'ScriptMutationEquivalentStale*'
        Should -Invoke Initialize-QuietTestTools -ModuleName 'Invoke-ScriptsMutation' -Times 0 -Exactly
    }

    It 'rejects an existing run directory' {
        $null = [IO.Directory]::CreateDirectory($fixture.Run)
        { Invoke-QuietScriptInvokeScriptsMutation @common } | Should -Throw -ExpectedMessage 'TestRunDirectoryExists'
        Should -Invoke Invoke-QuietScriptsSupervisedWorker -ModuleName 'Invoke-ScriptsMutation' -Times 0 -Exactly
    }

    It 'resolves a relative run directory against the current location, not the process directory' {
        # Push-Location moves the PowerShell location only: the process directory stays where the host started.
        $common.RunDirectory = 'relative-run'
        Push-Location -LiteralPath $fixture.Root
        try { $null = Invoke-QuietScriptInvokeScriptsMutation @common }
        finally { Pop-Location }
        $request = Get-Content -LiteralPath ([IO.Path]::Combine($fixture.Root, 'relative-run', 'request.json')) -Raw | ConvertFrom-Json -AsHashtable
        $request.RunDirectory | Should -BeExactly ([IO.Path]::Combine($fixture.Root, 'relative-run'))
        $request.TempDirectory | Should -BeExactly ([IO.Path]::Combine($fixture.Root, 'relative-run', 'tmp'))
    }

    It 'writes the campaign request and reports a passed campaign' {
        $result = Invoke-QuietScriptInvokeScriptsMutation @common -ThrottleLimit 3 -TimeoutSeconds 99 -RecycleAfter 7 -PruneCache -Offline
        $result.State | Should -BeExactly 'Success'
        $result.Passed | Should -Be $true
        $result.Incomplete | Should -Be $false
        $result.ExitCode | Should -Be 0
        $result.Seed | Should -Be 4242
        $result.Markdown | Should -BeExactly ([IO.Path]::Combine($fixture.Run, 'report.md'))
        $result.Targets[0].Name | Should -BeExactly 'Sign'
        $request = Get-Content -LiteralPath ([IO.Path]::Combine($fixture.Run, 'request.json')) -Raw | ConvertFrom-Json -AsHashtable
        $request.ThrottleLimit | Should -Be 3
        $request.RecycleAfter | Should -Be 7
        $request.PruneCache | Should -Be $true
        $request.NoInputCache | Should -Be $false
        $request.CacheDirectory | Should -BeExactly ([IO.Path]::GetFullPath($fixture.Cache))
        $request.PesterModulePath | Should -BeExactly 'C:/tools/Pester.psd1'
        $request.Targets[0].Functions | Should -Be @('Get-Sign')
        $request.TempDirectory | Should -BeExactly ([IO.Path]::Combine([IO.Path]::GetFullPath($fixture.Run), 'tmp'))
        [IO.Directory]::Exists($request.TempDirectory) | Should -Be $false
        Should -Invoke Invoke-QuietScriptsSupervisedWorker -ModuleName 'Invoke-ScriptsMutation' -Times 1 -Exactly -ParameterFilter {
            $ModulePath -ceq $script:libraryPath -and $WorkerFunction -ceq 'Invoke-QuietScriptsMutationWorker' -and $Headless -and $TimeoutSeconds -eq 99
        }
        Should -Invoke Write-Host -ModuleName 'Invoke-ScriptsMutation' -Times 1 -Exactly -ParameterFilter { $Object -like 'Scripts mutation: targets=Sign mutants=* throttle=3 seed=4242 cache=on,prune run=*' }
        Should -Invoke Write-Host -ModuleName 'Invoke-ScriptsMutation' -Times 1 -Exactly -ParameterFilter { $Object -like 'Mutation score: Sign 100 % (break 100 %) killed=9 timeout=0 survived=0 compile=0 equivalent=0 cached=0' }
    }

    It 'turns the cache off with NoCache and keeps only the selected targets' {
        $fixture = New-MutationFixture "@{Name='Sign';Module='lib/Sign.psm1';Functions=@('Get-Sign');UnitTestFiles=@('unit/Sign.Tests.ps1');Break=100};@{Name='Twin';Module='lib/Sign.psm1';Functions=@('Get-Sign');UnitTestFiles=@('unit/Sign.Tests.ps1');Break=100}"
        $common.ScriptsRoot = $fixture.Scripts; $common.TestsRoot = $fixture.Tests; $common.TargetsPath = $fixture.Targets; $common.RunDirectory = $fixture.Run
        $null = Invoke-QuietScriptInvokeScriptsMutation @common -NoCache -Target Twin
        $request = Get-Content -LiteralPath ([IO.Path]::Combine($fixture.Run, 'request.json')) -Raw | ConvertFrom-Json -AsHashtable
        $request.CacheDirectory | Should -BeExactly ''
        @($request.Targets.Name) | Should -Be @('Twin')
        Should -Invoke Write-Host -ModuleName 'Invoke-ScriptsMutation' -Times 1 -Exactly -ParameterFilter { $Object -like 'Scripts mutation: targets=Twin * cache=off run=*' }
    }

    It 'fails a campaign whose <Case>' -ForEach @(
        @{ Case = 'report is missing'; Report = $null; State = 'Crash' }
        @{ Case = 'targets miss their break'; Report = [ordered]@{ Passed = $false; Incomplete = $false; Targets = @() }; State = 'Failed' }
        @{ Case = 'worker failed despite a passed report'; Report = [ordered]@{ Passed = $true; Incomplete = $false; Targets = @() }; State = 'Crash' }
    ) {
        $script:workerReport = $Report
        $script:workerState = $State
        $result = Invoke-QuietScriptInvokeScriptsMutation @common
        $result.ExitCode | Should -Be 1
        $result.State | Should -BeExactly $State
        $result.Incomplete | Should -Be ($null -eq $Report)
    }

    It 'excludes the campaign temporary directory until it ends, deletes it first, even when the worker <Case>' -ForEach @(
        @{ Case = 'succeeds'; Headless = $true; Throws = $false }
        @{ Case = 'throws'; Headless = $true; Throws = $true }
        @{ Case = 'succeeds in an interactive run'; Headless = $false; Throws = $false }
    ) {
        $temporary = [IO.Path]::Combine([IO.Path]::GetFullPath($fixture.Run), 'tmp')
        $script:existedAtExit = $null
        Mock Enter-QuietDefenderTemporaryExclusion -ModuleName 'Invoke-ScriptsMutation' { [pscustomobject]@{ Path = $Path; Guardian = 42 } }
        Mock Exit-QuietDefenderTemporaryExclusion -ModuleName 'Invoke-ScriptsMutation' { $script:existedAtExit = [IO.Directory]::Exists($Exclusion.Path) }
        $script:workerThrows = $Throws
        Mock Invoke-QuietScriptsSupervisedWorker -ModuleName 'Invoke-ScriptsMutation' {
            # A fixture git object is read-only: the deletion must still succeed.
            $request = Get-Content -LiteralPath $RequestPath -Raw | ConvertFrom-Json -AsHashtable
            $object = [IO.Path]::Combine($request.TempDirectory, 'slots', '0', 'objects', 'ab')
            $null = [IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($object)); [IO.File]::WriteAllText($object, 'x')
            [IO.File]::SetAttributes($object, [IO.FileAttributes]::ReadOnly)
            if ($script:workerThrows) { throw 'FixtureWorkerDied' }
            [IO.File]::WriteAllText([IO.Path]::Combine($RunDirectory, 'report.json'), ($script:workerReport | ConvertTo-Json -Depth 6))
            [pscustomobject]@{ State = [pscustomobject]@{ State = 'Success' } }
        }
        $common.Headless = $Headless
        if ($Throws) { { Invoke-QuietScriptInvokeScriptsMutation @common } | Should -Throw -ExpectedMessage 'FixtureWorkerDied' }
        else { (Invoke-QuietScriptInvokeScriptsMutation @common).ExitCode | Should -Be 0 }
        [IO.Directory]::Exists($temporary) | Should -Be $false
        $script:existedAtExit | Should -Be $false
        Should -Invoke Enter-QuietDefenderTemporaryExclusion -ModuleName 'Invoke-ScriptsMutation' -Times 1 -Exactly -ParameterFilter { $Path -ceq $temporary -and $StaleRoot -ceq [IO.Path]::GetDirectoryName([IO.Path]::GetFullPath($script:fixture.Run)) -and $AllowElevationPrompt -eq !$Headless -and $null -ne $Confirm -and !$Confirm.IsPresent }
        Should -Invoke Exit-QuietDefenderTemporaryExclusion -ModuleName 'Invoke-ScriptsMutation' -Times 1 -Exactly -ParameterFilter { $Exclusion.Path -ceq $temporary -and $Exclusion.Guardian -eq 42 -and $null -ne $Confirm -and !$Confirm.IsPresent }
        Should -Invoke Write-Host -ModuleName 'Invoke-ScriptsMutation' -Times 1 -Exactly -ParameterFilter { $Object -ceq "Defender exclusion: $temporary until the campaign ends (elevated guardian)" }
        Should -Invoke Write-Host -ModuleName 'Invoke-ScriptsMutation' -Times 1 -Exactly -ParameterFilter { $Object -ceq 'Defender exclusion: removed' }
    }

    It 'reports an exclusion that could not be applied or removed, and a directory it could not delete, and runs anyway' {
        Mock Enter-QuietDefenderTemporaryExclusion -ModuleName 'Invoke-ScriptsMutation' { throw 'FixtureDenied' }
        (Invoke-QuietScriptInvokeScriptsMutation @common).ExitCode | Should -Be 0
        Should -Invoke Write-Host -ModuleName 'Invoke-ScriptsMutation' -Times 1 -Exactly -ParameterFilter { $Object -ceq 'Defender exclusion: not applied (FixtureDenied)' }
        Should -Invoke Write-Host -ModuleName 'Invoke-ScriptsMutation' -Times 1 -Exactly -ParameterFilter { $Object -clike 'Defender exclusion:*' }
        Should -Invoke Exit-QuietDefenderTemporaryExclusion -ModuleName 'Invoke-ScriptsMutation' -Times 0 -Exactly
        $fixture = New-MutationFixture
        $common.RunDirectory = $fixture.Run; $common.ScriptsRoot = $fixture.Scripts; $common.TestsRoot = $fixture.Tests; $common.TargetsPath = $fixture.Targets
        $temporary = [IO.Path]::Combine([IO.Path]::GetFullPath($fixture.Run), 'tmp')
        Mock Enter-QuietDefenderTemporaryExclusion -ModuleName 'Invoke-ScriptsMutation' { [pscustomobject]@{ Path = $Path; Guardian = $null } }
        Mock Exit-QuietDefenderTemporaryExclusion -ModuleName 'Invoke-ScriptsMutation' { throw 'FixtureBusy' }
        Mock Remove-QuietScriptsTemporaryDirectory -ModuleName 'Invoke-ScriptsMutation' { throw 'FixtureLocked' }
        (Invoke-QuietScriptInvokeScriptsMutation @common).ExitCode | Should -Be 0
        Should -Invoke Write-Host -ModuleName 'Invoke-ScriptsMutation' -Times 1 -Exactly -ParameterFilter { $Object -ceq "Temporary directory: removal failed (FixtureLocked); delete $temporary" }
        Should -Invoke Write-Host -ModuleName 'Invoke-ScriptsMutation' -Times 1 -Exactly -ParameterFilter { $Object -ceq 'Defender exclusion: removal failed (FixtureBusy); the next run removes it' }
        Should -Invoke Remove-QuietScriptsTemporaryDirectory -ModuleName 'Invoke-ScriptsMutation' -Times 1 -Exactly -ParameterFilter { $Path -ceq $temporary }
    }

    It 'says why no exclusion was applied: <Case>' -ForEach @(
        @{ Case = 'unelevated headless run'; Headless = $true; Reason = 'needs an elevated session' }
        @{ Case = 'interactive run without Defender'; Headless = $false; Reason = 'needs Microsoft Defender and its PowerShell cmdlets' }
    ) {
        $common.Headless = $Headless
        $null = Invoke-QuietScriptInvokeScriptsMutation @common
        Should -Invoke Write-Host -ModuleName 'Invoke-ScriptsMutation' -Times 1 -Exactly -ParameterFilter { $Object -ceq "Defender exclusion: not applied ($Reason)" }
        Should -Invoke Exit-QuietDefenderTemporaryExclusion -ModuleName 'Invoke-ScriptsMutation' -Times 0 -Exactly
        [IO.Directory]::Exists([IO.Path]::Combine($fixture.Run, 'tmp')) | Should -Be $false
    }

    It 'leaves Defender alone with -NoDefenderExclusion and still deletes the temporary directory' {
        $null = Invoke-QuietScriptInvokeScriptsMutation @common -NoDefenderExclusion
        Should -Invoke Enter-QuietDefenderTemporaryExclusion -ModuleName 'Invoke-ScriptsMutation' -Times 0 -Exactly
        Should -Invoke Write-Host -ModuleName 'Invoke-ScriptsMutation' -Times 0 -Exactly -ParameterFilter { $Object -clike 'Defender exclusion:*' }
        [IO.Directory]::Exists([IO.Path]::Combine($fixture.Run, 'tmp')) | Should -Be $false
    }

    It 'runs Headless elsewhere than Windows without any exclusion, and refuses a visible monitor there' {
        Mock Test-QuietScriptsMutationWindowsHost -ModuleName 'Invoke-ScriptsMutation' { $false }
        $null = Invoke-QuietScriptInvokeScriptsMutation @common
        Should -Invoke Enter-QuietDefenderTemporaryExclusion -ModuleName 'Invoke-ScriptsMutation' -Times 0 -Exactly
        Should -Invoke Write-Host -ModuleName 'Invoke-ScriptsMutation' -Times 0 -Exactly -ParameterFilter { $Object -clike 'Defender exclusion:*' }
        $common.Headless = $false; $common.RunDirectory = [IO.Path]::Combine($fixture.Root, 'other')
        { Invoke-QuietScriptInvokeScriptsMutation @common } | Should -Throw -ExpectedMessage 'Use the Windows host launcher for a visible local monitor; Headless is reserved for CI.'
        Should -Invoke Initialize-QuietTestTools -ModuleName 'Invoke-ScriptsMutation' -Times 1 -Exactly
    }

    It 'rebuilds an incomplete report from the journal of a worker that left none, naming the survivors reached' {
        $script:workerState = 'Timeout'
        $script:mutantsOfSign = @(& $script:mutationModule { param($Text) Get-QuietScriptMutants -Text $Text -Functions @('Get-Sign') -Module 'lib/Sign.psm1' } $script:signLibrary.Replace("`r`n", "`n"))
        Mock Invoke-QuietScriptsSupervisedWorker -ModuleName 'Invoke-ScriptsMutation' {
            $journal = [IO.Path]::Combine($RunDirectory, 'mutants.jsonl')
            foreach ($index in 0, 1) {
                $mutant = $script:mutantsOfSign[$index]
                $line = [ordered]@{ Id = $mutant.Id; Target = 'Sign'; Function = $mutant.Function; Mutator = $mutant.Mutator; Line = $mutant.Line; Column = $mutant.Column; Original = $mutant.Original; Replacement = $mutant.Replacement; Status = @('Survived', 'Killed')[$index]; Seconds = 1; Cached = $false; Key = ('b' * 64) }
                [IO.File]::AppendAllText($journal, ($line | ConvertTo-Json -Compress) + "`n")
            }
            [IO.File]::AppendAllText($journal, '{"Id":"cut')
            [pscustomobject]@{ State = [pscustomobject]@{ State = $script:workerState } }
        }
        $result = Invoke-QuietScriptInvokeScriptsMutation @common
        $result.ExitCode | Should -Be 1
        $result.State | Should -BeExactly 'Timeout'
        $result.Incomplete | Should -BeTrue
        $result.Passed | Should -BeFalse
        $report = Get-Content -LiteralPath $result.Report -Raw | ConvertFrom-Json
        $report.Seed | Should -Be 4242
        $report.Crash.Target | Should -BeExactly 'Sign'
        $report.Crash.Error | Should -BeExactly 'ScriptMutationWorkerStopped: state=Timeout without a report; rebuilt from mutants.jsonl'
        $report.Partial.Recorded | Should -Be 2
        $report.Partial.Total | Should -Be $script:mutantsOfSign.Count
        @($report.Partial.Survivors.Id) | Should -Be @($script:mutantsOfSign[0].Id)
        @((Get-Content -LiteralPath ([IO.Path]::Combine($fixture.Run, 'mutants.json')) -Raw | ConvertFrom-Json).Mutants).Count | Should -Be 2
        [IO.File]::ReadAllText($result.Markdown) | Should -Match '## Partial target: Sign'
        Should -Invoke Write-Host -ModuleName 'Invoke-ScriptsMutation' -Times 1 -Exactly -ParameterFilter { $Object -ceq 'Mutation report: rebuilt from 2 recorded outcomes in mutants.jsonl' }
        Should -Invoke Write-Host -ModuleName 'Invoke-ScriptsMutation' -Times 1 -Exactly -ParameterFilter { $Object -like ('Mutation partial: Sign recorded=2/{0} killed=1 timeout=0 survived=1; survivors in *report.md' -f $script:mutantsOfSign.Count) }
    }

    It 'scores the targets a killed worker finished from its journal' {
        $script:workerState = 'Timeout'
        $script:mutantsOfSign = @(& $script:mutationModule { param($Text) Get-QuietScriptMutants -Text $Text -Functions @('Get-Sign') -Module 'lib/Sign.psm1' } $script:signLibrary.Replace("`r`n", "`n"))
        Mock Invoke-QuietScriptsSupervisedWorker -ModuleName 'Invoke-ScriptsMutation' {
            $journal = [IO.Path]::Combine($RunDirectory, 'mutants.jsonl')
            foreach ($mutant in $script:mutantsOfSign) { [IO.File]::AppendAllText($journal, ([ordered]@{ Id = $mutant.Id; Target = 'Sign'; Status = 'Killed'; Key = ('c' * 64) } | ConvertTo-Json -Compress) + "`n") }
            [pscustomobject]@{ State = [pscustomobject]@{ State = $script:workerState } }
        }
        $result = Invoke-QuietScriptInvokeScriptsMutation @common
        $report = Get-Content -LiteralPath $result.Report -Raw | ConvertFrom-Json
        $report.Incomplete | Should -BeTrue -Because 'a worker without its own report never passes'
        $report.Passed | Should -BeFalse
        $result.ExitCode | Should -Be 1
        @($report.Targets.Name) | Should -Be @('Sign')
        $report.Targets[0].Killed | Should -Be $script:mutantsOfSign.Count
        $report.Crash.Target | Should -BeExactly ''
        $report.PSObject.Properties['Partial'] | Should -BeNullOrEmpty
    }

    It 'reports a journal it cannot rebuild a report from' {
        $script:workerState = 'Crash'
        Mock Invoke-QuietScriptsSupervisedWorker -ModuleName 'Invoke-ScriptsMutation' {
            [IO.File]::WriteAllText([IO.Path]::Combine($RunDirectory, 'mutants.jsonl'), "not json`n")
            [pscustomobject]@{ State = [pscustomobject]@{ State = 'Crash' } }
        }
        $result = Invoke-QuietScriptInvokeScriptsMutation @common
        $result.Incomplete | Should -BeTrue
        [IO.File]::Exists($result.Report) | Should -BeFalse
        Should -Invoke Write-Host -ModuleName 'Invoke-ScriptsMutation' -Times 1 -Exactly -ParameterFilter { $Object -ceq 'Partial report failed: ScriptMutationJournalInvalid: 1' }
    }

    It 'keeps the report the worker wrote' {
        $result = Invoke-QuietScriptInvokeScriptsMutation @common
        $result.Passed | Should -BeTrue
        Should -Invoke Write-Host -ModuleName 'Invoke-ScriptsMutation' -Times 0 -ParameterFilter { $Object -like 'Mutation report: rebuilt*' }
        Should -Invoke Write-Host -ModuleName 'Invoke-ScriptsMutation' -Times 0 -ParameterFilter { $Object -like 'Mutation partial:*' }
    }

    It 'gives the worker a deadline before the supervisor timeout and no journal to resume by default' {
        $before = [DateTimeOffset]::UtcNow
        $null = Invoke-QuietScriptInvokeScriptsMutation @common -TimeoutSeconds 7200
        $request = Get-Content -LiteralPath ([IO.Path]::Combine($fixture.Run, 'request.json')) -Raw | ConvertFrom-Json -AsHashtable
        $deadline = [DateTimeOffset]$request.DeadlineUtc
        $deadline | Should -BeGreaterOrEqual $before.AddSeconds(6899)
        $deadline | Should -BeLessOrEqual ([DateTimeOffset]::UtcNow.AddSeconds(6900))
        $request.ResumeJournal | Should -BeExactly ''
        Should -Invoke Write-Host -ModuleName 'Invoke-ScriptsMutation' -Times 0 -ParameterFilter { $Object -like 'Resume:*' }
    }

    It 'resumes from an earlier run journal and keeps its seed unless one is given' {
        $previous = [IO.Path]::Combine($fixture.Root, 'previous')
        [void][IO.Directory]::CreateDirectory($previous)
        [IO.File]::WriteAllText([IO.Path]::Combine($previous, 'request.json'), '{"Seed":777}')
        [IO.File]::WriteAllText([IO.Path]::Combine($previous, 'mutants.jsonl'), '{"Id":"x","Target":"Sign","Status":"Killed","Key":"k"}' + "`n")
        $options = $common.Clone(); $options.Remove('Seed')
        $result = Invoke-QuietScriptInvokeScriptsMutation @options -Resume $previous
        $result.Seed | Should -Be 777
        $request = Get-Content -LiteralPath ([IO.Path]::Combine($fixture.Run, 'request.json')) -Raw | ConvertFrom-Json
        $request.ResumeJournal | Should -BeExactly ([IO.Path]::Combine($previous, 'mutants.jsonl'))
        $request.Seed | Should -Be 777
        Should -Invoke Write-Host -ModuleName 'Invoke-ScriptsMutation' -Times 1 -Exactly -ParameterFilter { $Object -ceq ('Resume: 1 recorded outcomes in {0}; an outcome is reused only under its current key' -f [IO.Path]::Combine($previous, 'mutants.jsonl')) }

        $given = $common.Clone(); $given.RunDirectory = [IO.Path]::Combine($fixture.Root, 'run-given')
        (Invoke-QuietScriptInvokeScriptsMutation @given -Resume $previous).Seed | Should -Be 4242
        [IO.File]::Delete([IO.Path]::Combine($previous, 'request.json'))
        $options.RunDirectory = [IO.Path]::Combine($fixture.Root, 'run-unknown')
        (Invoke-QuietScriptInvokeScriptsMutation @options -Resume $previous).Seed | Should -BeGreaterThan 0
    }

    It 'resolves a relative resume directory against the current location' {
        $previous = [IO.Path]::Combine($fixture.Root, 'previous')
        $null = New-QuietTestFile -Path ([IO.Path]::Combine($previous, 'mutants.jsonl')) -Text ''
        Push-Location -LiteralPath $fixture.Root
        try { $null = Invoke-QuietScriptInvokeScriptsMutation @common -Resume 'previous' } finally { Pop-Location }
        (Get-Content -LiteralPath ([IO.Path]::Combine($fixture.Run, 'request.json')) -Raw | ConvertFrom-Json).ResumeJournal | Should -BeExactly ([IO.Path]::Combine($previous, 'mutants.jsonl'))
    }

    It 'rejects <Case> before creating the run directory' -ForEach @(
        @{ Case = 'resume with NoCache'; Options = @{ NoCache = $true }; Journal = 'ok'; Expected = 'ScriptMutationResumeConflict' }
        @{ Case = 'resume with NoInputCache'; Options = @{ NoInputCache = $true }; Journal = 'ok'; Expected = 'ScriptMutationResumeConflict' }
        @{ Case = 'a resume directory without journal'; Options = @{}; Journal = $null; Expected = 'ScriptMutationResumeInvalid: *previous' }
        @{ Case = 'a damaged resume journal'; Options = @{}; Journal = "{`n"; Expected = 'ScriptMutationJournalInvalid: 1' }
    ) {
        $previous = [IO.Path]::Combine($fixture.Root, 'previous')
        [void][IO.Directory]::CreateDirectory($previous)
        if ($Journal -ceq 'ok') { [IO.File]::WriteAllText([IO.Path]::Combine($previous, 'mutants.jsonl'), '') } elseif ($Journal) { [IO.File]::WriteAllText([IO.Path]::Combine($previous, 'mutants.jsonl'), $Journal) }
        { Invoke-QuietScriptInvokeScriptsMutation @common @Options -Resume $previous } | Should -Throw -ExpectedMessage $Expected
        [IO.Directory]::Exists($fixture.Run) | Should -BeFalse
        Should -Invoke Initialize-QuietTestTools -ModuleName 'Invoke-ScriptsMutation' -Times 0
    }

    It 'reports where an incomplete campaign stopped' {
        $script:workerState = 'Crash'
        $script:workerReport = [ordered]@{ Passed = $false; Incomplete = $true; Targets = @(); Crash = [ordered]@{ Target = 'Sign'; NotRun = @('A', 'B'); Error = 'slot crashed' } }
        $result = Invoke-QuietScriptInvokeScriptsMutation @common
        $result.Incomplete | Should -Be $true
        Should -Invoke Write-Host -ModuleName 'Invoke-ScriptsMutation' -Times 1 -Exactly -ParameterFilter { $Object -ceq 'Mutation stopped: target=Sign not-run=A,B; slot crashed' }
    }
}

Describe 'Invoke-QuietScriptsMutationWorker' {
    It 'rejects a request without a temporary directory (<Case>) before changing TEMP' -ForEach @(
        @{ Case = 'missing'; Request = @{} }
        @{ Case = 'blank'; Request = @{ TempDirectory = ' ' } }
    ) {
        $path = [IO.Path]::Combine($TestDrive, [guid]::NewGuid().ToString('N') + '.json')
        $Request.RunDirectory = $TestDrive
        [IO.File]::WriteAllText($path, ($Request | ConvertTo-Json))
        $before = $env:TEMP
        { Invoke-QuietScriptsMutationWorker -RequestPath $path } | Should -Throw -ExpectedMessage 'ScriptMutationRequestInvalid: TempDirectory'
        $env:TEMP | Should -BeExactly $before
    }
}

Describe 'Invoke-QuietScriptsMutationWorker campaign' {
    BeforeAll {
        $workspace = [IO.Path]::GetFullPath([IO.Path]::Combine($PSScriptRoot, '..', '..', '..', '..'))
        $script:available = [IO.File]::Exists([IO.Path]::Combine($workspace, '.cache', 'test-tools', 'Pester', 'Pester.psd1'))
        $script:workspace = $workspace
    }

    It 'kills every mutant of a strongly tested target in a supervised headless worker' {
        if (!$available) { Set-ItResult -Skipped -Because 'the pinned Pester is not cached (run Initialize-TestTools.ps1)'; return }
        $fixture = New-MutationFixture "@{Name='Sign';Module='lib/Sign.psm1';Functions=@('Get-Sign');UnitTestFiles=@('unit/Sign.Tests.ps1','unit/Temp.Tests.ps1');Break=100}"
        $null = New-QuietTestFile -Path ([IO.Path]::Combine($fixture.Tests, 'unit', 'Temp.Tests.ps1')) -Text $tempTest
        Mock Write-Host -ModuleName 'Invoke-ScriptsMutation' {}
        $result = Invoke-QuietScriptInvokeScriptsMutation -WorkspaceRoot $workspace -ScriptsRoot $fixture.Scripts -TestsRoot $fixture.Tests -TargetsPath $fixture.Targets -Headless -Offline -Seed 4242 -ThrottleLimit 2 -RunDirectory $fixture.Run -CacheDirectory $fixture.Cache -TimeoutSeconds 600 -NoDefenderExclusion
        $result.ExitCode | Should -Be 0 -Because ([IO.File]::ReadAllText([IO.Path]::Combine($fixture.Run, 'worker.stdout.log')))
        $report = Get-Content -LiteralPath $result.Report -Raw | ConvertFrom-Json
        $report.Targets[0].Survived | Should -Be 0
        $report.Targets[0].Killed | Should -BeGreaterThan 5
        (Get-Content -LiteralPath ([IO.Path]::Combine($fixture.Run, 'status.json')) -Raw | ConvertFrom-Json).State | Should -BeExactly 'Success'
        [IO.File]::ReadAllText([IO.Path]::Combine($fixture.Scripts, 'lib', 'Sign.psm1')) | Should -BeExactly $signLibrary.Replace("`r`n", "`n")
        [IO.Directory]::Exists([IO.Path]::Combine($fixture.Run, 'tmp')) | Should -Be $false
    }
}

Describe 'Mutation helpers by platform' {
    It 'names <Platform> as the Equivalent declarations do' -ForEach @(@{ Platform = 'Windows' }, @{ Platform = 'Linux' }, @{ Platform = 'MacOS' }) {
        Invoke-QuietTestAsPlatform -Module $script:mutationModule -Platform $Platform -ScriptBlock { & $script:mutationModule { Get-QuietScriptsMutationPlatform } } | Should -BeExactly $Platform
    }

    It 'waits before the next write attempt' {
        $watch = [Diagnostics.Stopwatch]::StartNew()
        & $script:mutationModule { Wait-QuietScriptsMutantWriteRetry }
        $watch.ElapsedMilliseconds | Should -BeGreaterOrEqual 40
    }
}

Describe 'Get-QuietScriptsMutantPlatformStatus' {
    BeforeAll {
        $script:platformStatus = { param([string]$Status, [string]$Platform, [int]$Line)
            & $script:mutationModule { param($s, $p, $l) Get-QuietScriptsMutantPlatformStatus -Mutant ([pscustomobject]@{ Line = $l }) -Status $s -Platform $p -WindowsOnly @(3, 7) } $Status $Platform $Line
        }
    }

    It 'counts a survivor on a Windows-only line as an equivalent on <Platform>' -ForEach @(@{ Platform = 'Linux' }, @{ Platform = 'MacOS' }) {
        $outcome = & $script:platformStatus 'Survived' $Platform 7
        $outcome.Status | Should -BeExactly 'Equivalent'
        $outcome.Reason | Should -BeLike '*windows-only*'
    }

    It 'keeps <Status> on <Platform> at line <Line>' -ForEach @(
        @{ Status = 'Survived'; Platform = 'Windows'; Line = 7 }
        @{ Status = 'Survived'; Platform = 'Linux'; Line = 4 }
        @{ Status = 'Killed'; Platform = 'Linux'; Line = 3 }
        @{ Status = 'Timeout'; Platform = 'Linux'; Line = 3 }
    ) {
        $outcome = & $script:platformStatus $Status $Platform $Line
        $outcome.Status | Should -BeExactly $Status
        $outcome.Reason | Should -BeNullOrEmpty
    }
}

Describe 'Mutant journal' {
    BeforeEach {
        $script:journal = [IO.Path]::Combine($TestDrive, [guid]::NewGuid().ToString('N') + '.jsonl')
        $script:outcome = [pscustomobject][ordered]@{ Target = 'Sign'; Id = 'abc'; Module = 'lib/Sign.psm1'; Function = 'Get-Sign'; Mutator = 'StringLiteral'; StartOffset = 3; EndOffset = 9; Line = 4; Column = 12; Original = "'é|`n'"; Replacement = "''"; Status = 'Survived'; Seconds = 1.5; Cached = $false; Key = ('a' * 64) }
    }

    It 'appends one UTF-8 line ended by LF per outcome, with the journal fields in order' {
        Add-QuietScriptsMutantJournal -Path $journal -Result $outcome
        $second = $outcome.PSObject.Copy(); $second.Id = 'def'; $second.Status = 'Equivalent'; $second | Add-Member -NotePropertyName Reason -NotePropertyValue 'same behaviour'
        Add-QuietScriptsMutantJournal -Path $journal -Result $second
        $bytes = [IO.File]::ReadAllBytes($journal)
        $bytes[0] | Should -Be ([byte][char]'{') -Because 'no byte order mark'
        $text = [Text.UTF8Encoding]::new($false).GetString($bytes)
        $text.EndsWith("}`n") | Should -BeTrue
        $text.Split("`n").Count | Should -Be 3
        $text.Contains("`r") | Should -BeFalse
        $entries = @(Read-QuietScriptsMutantJournal -Path $journal)
        @($entries[0].PSObject.Properties.Name) | Should -Be @('Id', 'Target', 'Function', 'Mutator', 'Line', 'Column', 'Original', 'Replacement', 'Status', 'Seconds', 'Cached', 'Key')
        @($entries[1].PSObject.Properties.Name)[-1] | Should -BeExactly 'Reason'
        $entries[1].Status | Should -BeExactly 'Equivalent'
        $entries[1].Reason | Should -BeExactly 'same behaviour'
        $entries[0].Original | Should -BeExactly "'é|`n'"
        $entries[0].Seconds | Should -Be 1.5
        $entries[0].Cached | Should -BeFalse
        $entries[0].Line | Should -Be 4
        $entries[0].Key | Should -BeExactly ('a' * 64)
    }

    It 'accepts a hashtable outcome' {
        Add-QuietScriptsMutantJournal -Path $journal -Result @{ Id = 'h'; Target = 'T'; Status = 'Killed'; Key = 'k' }
        (Read-QuietScriptsMutantJournal -Path $journal)[0].Status | Should -BeExactly 'Killed'
    }

    It 'lets another reader keep the journal open while it is written' {
        Add-QuietScriptsMutantJournal -Path $journal -Result $outcome
        $reader = [IO.File]::Open($journal, [IO.FileMode]::Open, [IO.FileAccess]::Read, [IO.FileShare]::ReadWrite)
        try { Add-QuietScriptsMutantJournal -Path $journal -Result $outcome } finally { $reader.Dispose() }
        @(Read-QuietScriptsMutantJournal -Path $journal).Count | Should -Be 2
    }

    It 'returns no outcome for a missing or empty journal' {
        @(Read-QuietScriptsMutantJournal -Path $journal).Count | Should -Be 0
        [IO.File]::WriteAllText($journal, '')
        @(Read-QuietScriptsMutantJournal -Path $journal).Count | Should -Be 0
    }

    It 'skips a last line cut short (<Case>)' -ForEach @(
        @{ Case = 'a cut object'; Tail = '{"Id":"x","Tar' }
        @{ Case = 'a whole object without its LF'; Tail = '{"Id":"x","Target":"T","Status":"Killed","Key":"k"}' }
    ) {
        Add-QuietScriptsMutantJournal -Path $journal -Result $outcome
        [IO.File]::AppendAllText($journal, $Tail)
        @(Read-QuietScriptsMutantJournal -Path $journal | ForEach-Object Id) | Should -Be @('abc')
    }

    It 'rejects <Case> with its line number' -ForEach @(
        @{ Case = 'a damaged line'; Line = '{"Id":' }
        @{ Case = 'an empty line'; Line = '' }
        @{ Case = 'a value that is not an object'; Line = '[1]' }
        @{ Case = 'a line without Id'; Line = '{"Target":"T","Status":"Killed","Key":"k"}' }
        @{ Case = 'a line without Target'; Line = '{"Id":"x","Status":"Killed","Key":"k"}' }
        @{ Case = 'a line without Status'; Line = '{"Id":"x","Target":"T","Key":"k"}' }
        @{ Case = 'a line without Key'; Line = '{"Id":"x","Target":"T","Status":"Killed"}' }
        @{ Case = 'a line with an empty Key'; Line = '{"Id":"x","Target":"T","Status":"Killed","Key":""}' }
    ) {
        Add-QuietScriptsMutantJournal -Path $journal -Result $outcome
        [IO.File]::AppendAllText($journal, $Line + "`n")
        Add-QuietScriptsMutantJournal -Path $journal -Result $outcome
        { Read-QuietScriptsMutantJournal -Path $journal } | Should -Throw -ExpectedMessage 'ScriptMutationJournalInvalid: 2'
    }
}

Describe 'Get-QuietScriptsMutationDeadline' {
    It 'keeps <Margin> s of a <Timeout> s campaign to stop and report' -ForEach @(
        @{ Timeout = 60; Margin = 30 }
        @{ Timeout = 600; Margin = 30 }
        @{ Timeout = 601; Margin = 31 }
        @{ Timeout = 620; Margin = 31 }
        @{ Timeout = 1000; Margin = 50 }
        @{ Timeout = 3600; Margin = 180 }
        @{ Timeout = 6000; Margin = 300 }
        @{ Timeout = 7200; Margin = 300 }
        @{ Timeout = 20; Margin = 20 }
    ) {
        $now = [DateTimeOffset]::new(2026, 12, 16, 10, 0, 0, [TimeSpan]::Zero)
        (Get-QuietScriptsMutationDeadline -TimeoutSeconds $Timeout -Now $now) | Should -Be $now.AddSeconds($Timeout - $Margin)
    }
}

Describe 'Get-QuietScriptsMutationJournalProgress' {
    BeforeAll {
        $script:three = @([pscustomobject]@{ Name = 'A' }, [pscustomobject]@{ Name = 'B' }, [pscustomobject]@{ Name = 'C' })
        function New-Outcome([string]$Target, [string]$Id) { [pscustomobject]@{ Target = $Target; Id = $Id } }
    }

    It 'finds <Case>' -ForEach @(
        @{ Case = 'every target finished'; Ids = @('A:1', 'A:2', 'B:1', 'B:2', 'C:1'); Finished = 3; Current = ''; Total = -1 }
        @{ Case = 'the target it stopped in'; Ids = @('A:1', 'A:2', 'B:1'); Finished = 1; Current = 'B'; Total = 2 }
        @{ Case = 'the first target without an outcome'; Ids = @(); Finished = 0; Current = 'A'; Total = 2 }
        @{ Case = 'a repeated outcome counted once'; Ids = @('A:1', 'A:1', 'B:1'); Finished = 0; Current = 'A'; Total = 2 }
        @{ Case = 'a target without mutants finished'; Ids = @('A:1', 'A:2', 'B:1', 'B:2'); Finished = 3; Current = ''; Total = -1; Totals = @(2, 2, 0) }
        @{ Case = 'outcomes of a target named in another case counted apart'; Ids = @('A:1', 'a:2', 'B:1'); Finished = 0; Current = 'A'; Total = 2 }
    ) {
        $totals = if ($Totals) { [int[]]$Totals } else { [int[]]@(2, 2, 1) }
        $results = @($Ids | ForEach-Object { $pair = $_.Split(':'); New-Outcome $pair[0] $pair[1] }) + @($null)
        $progress = Get-QuietScriptsMutationJournalProgress -Targets $three -Results $results -Totals $totals
        $progress.Finished | Should -Be $Finished
        $progress.Current | Should -BeExactly $Current
        $progress.Total | Should -Be $Total
    }

    It 'distinguishes ids by case' {
        $progress = Get-QuietScriptsMutationJournalProgress -Targets @($three[0]) -Results @((New-Outcome 'A' 'x'), (New-Outcome 'A' 'X')) -Totals @(2)
        $progress.Finished | Should -Be 1
    }

    It 'has nothing to finish without targets' {
        $progress = Get-QuietScriptsMutationJournalProgress -Targets @() -Totals @()
        $progress.Finished | Should -Be 0
        $progress.Current | Should -BeExactly ''
        $progress.Total | Should -Be -1
    }

    It 'rejects totals that do not match the targets' {
        { Get-QuietScriptsMutationJournalProgress -Targets $three -Totals @(1, 2) } | Should -Throw -ExpectedMessage 'ScriptMutationJournalTotalsInvalid'
    }
}

Describe 'New-QuietScriptsMutationStopReport' {
    BeforeAll {
        $script:stopTargets = @(
            @{ Name = 'A'; Module = 'lib/A.psm1'; Functions = @('Get-A', 'Set-A'); Break = 100 }
            @{ Name = 'B'; Module = 'lib/B.psm1'; Functions = @('Get-B', 'Set-B'); Break = 90 }
            @{ Name = 'C'; Module = 'lib/C.psm1'; Functions = @('Get-C'); Break = 100 }
        )
        function New-StopOutcome([string]$Target, [string]$Id, [string]$Status, [bool]$Cached = $false) {
            [pscustomobject]@{ Target = $Target; Id = $Id; Function = 'Get-' + $Target; Mutator = 'StringLiteral'; Line = 3; Column = 5; Original = "'x'"; Replacement = "''"; Status = $Status; Cached = $Cached; Reason = $(if ($Status -ceq 'Equivalent') { 'why' }) }
        }
        $script:stopResults = @(
            (New-StopOutcome 'A' '1' 'Killed'), (New-StopOutcome 'A' '2' 'Killed' $true)
            (New-StopOutcome 'B' '3' 'Survived'), (New-StopOutcome 'B' '4' 'Killed' $true), (New-StopOutcome 'B' '5' 'Timeout'), (New-StopOutcome 'B' '6' 'Equivalent'), (New-StopOutcome 'B' '7' 'CompileError')
        )
    }

    It 'scores the finished targets, names the stop and adds the partial target unscored' {
        $report = New-QuietScriptsMutationStopReport -Targets $stopTargets -Results $stopResults -Seed 7 -Reason 'ScriptMutationDeadline: x' -Finished 1 -Current 'B' -Total 9
        $report.Incomplete | Should -BeTrue
        $report.Passed | Should -BeFalse
        $report.Seed | Should -Be 7
        @($report.Targets.Name) | Should -Be @('A')
        $report.Targets[0].Mutants | Should -Be 2
        $report.Targets[0].Functions | Should -Be 2 -Because 'every function of a finished target is counted'
        $report.Targets[0].Break | Should -Be 100
        $report.Crash.Target | Should -BeExactly 'B'
        $report.Crash.Error | Should -BeExactly 'ScriptMutationDeadline: x'
        @($report.Crash.NotRun) | Should -Be @('C')
        $partial = $report.Partial
        @($partial.PSObject.Properties.Name) | Should -Be @('Name', 'Module', 'Recorded', 'Total', 'Killed', 'Survived', 'Timeout', 'CompileError', 'Equivalent', 'Cached', 'Survivors', 'Equivalents')
        $partial.Name | Should -BeExactly 'B'
        $partial.Module | Should -BeExactly 'lib/B.psm1'
        $partial.Recorded | Should -Be 5
        $partial.Total | Should -Be 9
        @($partial.Killed, $partial.Survived, $partial.Timeout, $partial.CompileError, $partial.Equivalent, $partial.Cached) | Should -Be @(1, 1, 1, 1, 1, 1)
        @($partial.Survivors.Id) | Should -Be @('3')
        $partial.Survivors[0].Line | Should -Be 3
        @($partial.Equivalents.Reason) | Should -Be @('why')
    }

    It 'leaves the total unknown when it is not given' {
        (New-QuietScriptsMutationStopReport -Targets $stopTargets -Results $stopResults -Reason 'r' -Finished 1 -Current 'B').Partial.Total | Should -BeNullOrEmpty
        (New-QuietScriptsMutationStopReport -Targets $stopTargets -Results $stopResults -Reason 'r' -Finished 1 -Current 'B' -Total 0).Partial.Total | Should -Be 0
    }

    It 'adds no partial target when <Case>' -ForEach @(
        @{ Case = 'the stop is outside any target'; Finished = 3; Current = ''; NotRun = @() }
        @{ Case = 'the target it stopped in recorded nothing'; Finished = 2; Current = 'C'; NotRun = @() }
        @{ Case = 'nothing was recorded'; Finished = 0; Current = 'A'; NotRun = @('B', 'C') }
    ) {
        $results = if ($Current -ceq 'A') { @() } else { $stopResults }
        $report = New-QuietScriptsMutationStopReport -Targets $stopTargets -Results $results -Reason 'r' -Finished $Finished -Current $Current
        $report.PSObject.Properties['Partial'] | Should -BeNullOrEmpty
        @($report.Targets).Count | Should -Be $Finished
        @($report.Crash.NotRun) | Should -Be $NotRun
        $report.Crash.Target | Should -BeExactly $Current
        $report.Incomplete | Should -BeTrue
        $report.Passed | Should -BeFalse
    }

    It 'stops outside any target when -Current is not given' {
        $report = New-QuietScriptsMutationStopReport -Targets $stopTargets -Results $stopResults -Reason 'r' -Finished 1
        $report.Crash.Target | Should -BeExactly ''
        @($report.Crash.NotRun) | Should -Be @('B', 'C')
        $report.PSObject.Properties['Partial'] | Should -BeNullOrEmpty
    }

    It 'is rejected by the shard assertion' {
        $authoritative = @($stopTargets | ForEach-Object { [pscustomobject]@{ Name = $_.Name; Module = $_.Module; Functions = $_.Functions; Break = $_.Break } })
        $report = New-QuietScriptsMutationStopReport -Targets $stopTargets -Results $stopResults -Reason 'r' -Finished 1 -Current 'B' -Total 9
        $parsed = $report | ConvertTo-Json -Depth 8 | ConvertFrom-Json
        { & $script:mutationModule { param($Targets, $Reports) Assert-QuietScriptMutationShards -Targets $Targets -Reports $Reports } $authoritative @($parsed) } | Should -Throw -ExpectedMessage '*ScriptMutationShardIncomplete: B*'
    }
}

Describe 'Write-QuietScriptsMutationReports' {
    BeforeEach { $script:reportRun = [IO.Path]::Combine($TestDrive, [guid]::NewGuid().ToString('N')); [void][IO.Directory]::CreateDirectory($script:reportRun) }

    It 'writes the report, the outcomes and a Markdown section naming the survivors of the partial target' {
        $results = @(
            [pscustomobject]@{ Target = 'B'; Id = '3'; Function = 'Get-B'; Mutator = 'StringLiteral'; Line = 8; Column = 2; Original = "'a|b'"; Replacement = "''"; Status = 'Survived'; Cached = $false }
            [pscustomobject]@{ Target = 'B'; Id = '4'; Function = 'Get-B'; Mutator = 'BooleanLiteral'; Line = 9; Column = 1; Original = '$true'; Replacement = '$false'; Status = 'Killed'; Cached = $false }
        )
        $report = New-QuietScriptsMutationStopReport -Targets @(@{ Name = 'B'; Module = 'lib/B.psm1'; Functions = @('Get-B'); Break = 100 }) -Results $results -Seed 3 -Reason 'stop' -Current 'B' -Total 5
        Write-QuietScriptsMutationReports -RunDirectory $reportRun -Report $report -Results $results
        $json = Get-Content -LiteralPath ([IO.Path]::Combine($reportRun, 'report.json')) -Raw | ConvertFrom-Json
        $json.Partial.Recorded | Should -Be 2
        @((Get-Content -LiteralPath ([IO.Path]::Combine($reportRun, 'mutants.json')) -Raw | ConvertFrom-Json).Mutants.Id) | Should -Be @('3', '4')
        $bytes = [IO.File]::ReadAllBytes([IO.Path]::Combine($reportRun, 'report.md'))
        $bytes[0] | Should -Be ([byte][char]'#')
        $markdown = [Text.Encoding]::UTF8.GetString($bytes)
        $markdown | Should -Match 'Verdict: \*\*incomplete\*\*'
        # The section starts after a blank line, whatever ends the scored part.
        $expected = "`n`n## Partial target: B`n`n2 of 5 mutants recorded before the stop, not scored: killed=1, timeout=0, survived=1, compile errors=0, equivalent=0, cached=0.`n`n| Location | Function | Mutator | Before | After |`n| --- | --- | --- | --- | --- |`n| ``lib/B.psm1:8:2`` | Get-B | StringLiteral | ``'a\|b'`` | ``''`` |`n"
        $markdown.EndsWith($expected) | Should -BeTrue -Because $markdown
    }

    It 'escapes a backtick, a line break and a carriage return of a survivor' {
        $results = @([pscustomobject]@{ Target = 'B'; Id = '3'; Function = 'Get-B'; Mutator = 'StringLiteral'; Line = 8; Column = 2; Original = "'a``b`r`nc'"; Replacement = "''"; Status = 'Survived'; Cached = $false })
        $report = New-QuietScriptsMutationStopReport -Targets @(@{ Name = 'B'; Module = 'lib/B.psm1'; Functions = @('Get-B'); Break = 100 }) -Results $results -Reason 'stop' -Current 'B' -Total 1
        Write-QuietScriptsMutationReports -RunDirectory $reportRun -Report $report -Results $results
        [IO.File]::ReadAllText([IO.Path]::Combine($reportRun, 'report.md')).EndsWith("| ``'a'b  c'`` | ``''`` |`n") | Should -BeTrue
    }

    It 'shows an unknown total and no table without a survivor' {
        $results = @([pscustomobject]@{ Target = 'B'; Id = '4'; Function = 'Get-B'; Mutator = 'BooleanLiteral'; Line = 9; Column = 1; Original = '$true'; Replacement = '$false'; Status = 'Killed'; Cached = $false })
        $report = New-QuietScriptsMutationStopReport -Targets @(@{ Name = 'B'; Module = 'lib/B.psm1'; Functions = @('Get-B'); Break = 100 }) -Results $results -Reason 'stop' -Current 'B'
        Write-QuietScriptsMutationReports -RunDirectory $reportRun -Report $report -Results $results
        $markdown = [IO.File]::ReadAllText([IO.Path]::Combine($reportRun, 'report.md'))
        $markdown.EndsWith("`n## Partial target: B`n`n1 of ? mutants recorded before the stop, not scored: killed=1, timeout=0, survived=0, compile errors=0, equivalent=0, cached=0.`n") | Should -BeTrue -Because $markdown
    }

    It 'writes a complete report without a partial section' {
        $report = & $script:mutationModule { New-QuietScriptMutationReport -Targets @([pscustomobject]@{ Name = 'B'; Module = 'lib/B.psm1'; Functions = [string[]]@('Get-B'); Break = 100 }) -Results @() -Seed 1 }
        Write-QuietScriptsMutationReports -RunDirectory $reportRun -Report $report
        [IO.File]::ReadAllText([IO.Path]::Combine($reportRun, 'report.md')) | Should -Not -Match 'Partial target'
        @((Get-Content -LiteralPath ([IO.Path]::Combine($reportRun, 'mutants.json')) -Raw | ConvertFrom-Json).Mutants).Count | Should -Be 0
    }
}
Describe 'Invoke-QuietScriptInvokeScriptsMutation defaults' {
    It 'generates a seed and places the run and the cache under the workspace' {
        $fixture = New-MutationFixture
        $script:supervised = $null
        Use-QuietTestFunctionDouble -Module $script:mutationModule -Doubles @{
            'Write-Host' = { param($Object) }
            'Initialize-QuietTestTools' = { param($WorkspaceRoot, $Tool, [switch]$Offline) [pscustomobject]@{ PesterModulePath = 'C:/tools/Pester.psd1' } }
            'Test-QuietScriptsMutationWindowsHost' = { $false }
            'Get-QuietReportRoot' = { param($WorkspaceRoot, $Category) [IO.Path]::Combine($WorkspaceRoot, 'reports', $Category) }
            'Invoke-QuietScriptsSupervisedWorker' = { param($ModulePath, $WorkerFunction, $RequestPath, $RunDirectory, $WorkspaceRoot, [switch]$Headless, $TimeoutSeconds)
                $script:supervised = Get-Content -LiteralPath $RequestPath -Raw | ConvertFrom-Json
                [pscustomobject]@{ State = [pscustomobject]@{ State = 'Failed' } } }
        } -Action {
            $result = Invoke-QuietScriptInvokeScriptsMutation -WorkspaceRoot $fixture.Root -ScriptsRoot $fixture.Scripts -TestsRoot $fixture.Tests -TargetsPath $fixture.Targets -Headless
            $result.Seed | Should -BeGreaterThan 0
            $result.RunDirectory.StartsWith($fixture.Root) | Should -BeTrue
            $result.Incomplete | Should -BeTrue
            $script:supervised.CacheDirectory | Should -BeExactly ([IO.Path]::Combine($fixture.Root, '.cache', 'script-mutation'))
        }
    }
}

Describe 'Invoke-QuietScriptsMutationWorker in process' {
    BeforeAll {
        $script:workspaceRoot = [IO.Path]::GetFullPath([IO.Path]::Combine($PSScriptRoot, '..', '..', '..', '..'))
        $script:otherTest = "Describe 'Unrelated' { It 'passes' { 1 | Should -Be 1 } }`n"
        $script:realMutantSource = & $script:mutationModule { Get-Command New-QuietScriptMutantSource -CommandType Function }
        $script:mutants = @(& $script:mutationModule { param($Text) Get-QuietScriptMutants -Text $Text -Functions @('Get-Sign') -Module 'lib/Sign.psm1' } $script:signLibrary.Replace("`r`n", "`n"))
        $first = $script:mutants[0]
        $script:equivalent = @{ Function = $first.Function; Mutator = $first.Mutator; Original = $first.Original; Replacement = $first.Replacement; Reason = 'A fixture declaration covering the first mutant.' }
        $script:lastMutantId = [string]$script:mutants[$script:mutants.Count - 1].Id
        # One slot job's outcome: baselines and focus checks pass unless a test changes them; mutants follow the plan.
        $script:policy = { param($Job)
            $outcome = [ordered]@{ State = 'Success'; Passed = 4; Failed = 0; Seconds = 1; TimedOut = $false; Error = $null; Failures = @() }
            $planned = switch ($Job.Name) {
                'baseline' { $script:baselineOutcome }
                'baseline-reuse' { $script:reuseOutcome }
                { $_ -cin @('Get-Sign', 'Get-Parity') } { $script:focusOutcome }
                default { $script:mutantCalls++; if ($script:mutantPlan.ContainsKey($script:mutantCalls)) { $script:mutantPlan[$script:mutantCalls] } else { $script:mutantDefault } }
            }
            foreach ($key in @($planned.Keys)) { $outcome[$key] = $planned[$key] }
            [pscustomobject]$outcome
        }
        $script:slotDoubles = @{
            'Write-Host' = { param($Object) $script:hostLines.Add([string]$Object) }
            'Start-QuietScriptsMutationSlot' = { param($Index, $Directory, $ScriptsRoot, $TestsRoot, $WorkspaceRoot, $PesterModulePath, $Seed)
                if ($script:startFails -contains $Index) { throw "slot $Index refused" }
                [void][IO.Directory]::CreateDirectory($Directory)
                [IO.File]::WriteAllText([IO.Path]::Combine($Directory, 'worker.stderr.log'), 'slot diagnostic')
                [pscustomobject]@{ Index = $Index; Directory = $Directory; Alive = $true; Jobs = 0; Job = $null; Waited = $false } }
            'Stop-QuietScriptsMutationSlot' = { param($Slot, $GraceMilliseconds)
                if ($script:stopFails) { throw 'stop refused' }
                if ($script:holdSlots -and !$script:held) {
                    $slotsRoot = [IO.Path]::GetDirectoryName([IO.Path]::GetDirectoryName($Slot.Directory))
                    if ($IsWindows) { $script:held = [IO.File]::Open([IO.Path]::Combine($slotsRoot, 'held.lock'), [IO.FileMode]::Create, [IO.FileAccess]::Write, [IO.FileShare]::None) }
                    else { $script:held = [IO.Path]::GetDirectoryName($slotsRoot); [IO.File]::SetUnixFileMode($script:held, [IO.UnixFileMode]'UserRead, UserExecute') }
                } }
            'Submit-QuietScriptsMutationJob' = { param($Slot, $Name, $UnitTestFiles, [switch]$Bail, $Phases, $TimeoutSeconds, [switch]$Live)
                $Slot.Job = [pscustomobject]@{ Name = $Name; Bail = [bool]$Bail; Phases = @($Phases); Live = [bool]$Live }
                if ($Live) { $script:liveJobs.Add($Name) }
                $script:submitted.Add($Name) }
            'Receive-QuietScriptsMutationJob' = { param($Slot)
                # The first poll of every job finds it still running.
                # It also records the monitor's Case at that first poll.
                # A live job (a focus check) prints one test while it runs and one more before its result.
                $log = [IO.Path]::Combine($Slot.Directory, 'worker.stdout.log')
                if (!$Slot.Waited) {
                    $Slot.Waited = $true; $script:pollCases.Add((Get-Content -LiteralPath ([IO.Path]::Combine($script:currentRun, 'status.json')) -Raw | ConvertFrom-Json).Case)
                    if ($Slot.Job.Live) { [IO.File]::AppendAllText($log, "Describing Sign`n  [+] $($Slot.Job.Name) one 3ms (1ms|2ms)`n") }
                    return
                }
                if ($Slot.Job.Live) { [IO.File]::AppendAllText($log, "  [-] $($Slot.Job.Name) two 4ms (1ms|3ms)`n") }
                $Slot.Waited = $false
                $job = $Slot.Job; $Slot.Job = $null; $Slot.Jobs++
                & $script:policy $job }
            'Wait-QuietScriptsMutationJob' = { param($Slot, $PollMilliseconds, $OnPoll)
                # The slot prints the detailed output of the job to its log, in two writes around a poll.
                $log = [IO.Path]::Combine($Slot.Directory, 'worker.stdout.log')
                # An unrelated block of 2 s runs first, then the block of Get-Sign: its mutants gain 2 s each from the split.
                [IO.File]::AppendAllText($log, "Describing Unrelated`n  [+] $($Slot.Job.Name) one 2s (1s|1s)`n")
                # The monitor's Case after each poll, as the run's status.json holds it.
                $readCase = { $script:liveCases.Add((Get-Content -LiteralPath ([IO.Path]::Combine($script:currentRun, 'status.json')) -Raw | ConvertFrom-Json).Case) }
                if ($OnPoll) { $null = & $OnPoll; & $readCase }
                [IO.File]::AppendAllText($log, "Describing Get-Sign`n  [-] $($Slot.Job.Name) two 4ms (1ms|3ms)`n" + $script:moreBaseline)
                if ($OnPoll) { $null = & $OnPoll; & $readCase }
                $job = $Slot.Job; $Slot.Job = $null; $Slot.Jobs++
                # A worker can exit right after saving its result: the next job then needs a fresh slot.
                if ($script:dieAfter -ceq $job.Name) { $Slot.Alive = $false }
                & $script:policy $job }
            'New-QuietScriptMutantSource' = { param($Text, $Mutant)
                if ([string]$Mutant.Id -ceq $script:brokenId) { return [pscustomobject]@{ Compiles = $false; Text = '' } }
                & $script:realMutantSource -Text $Text -Mutant $Mutant }
        }
        function Invoke-WorkerFixture {
            param($Fixture, [string]$Run, [switch]$NoCache, [switch]$NoInputCache, [switch]$PruneCache, [hashtable]$Extra = @{}, [string[]]$Functions = @('Get-Sign'), [string[]]$Files = @('unit/Sign.Tests.ps1', 'unit/Other.Tests.ps1'), [int]$Throttle = 2, [int]$Recycle = 3, [hashtable]$RequestExtra = @{})
            $request = [ordered]@{
                WorkspaceRoot = $script:workspaceRoot; ScriptsRoot = $Fixture.Scripts; TestsRoot = $Fixture.Tests; RunDirectory = $Run; TempDirectory = [IO.Path]::Combine($Run, 'tmp')
                Seed = 4242; ThrottleLimit = $Throttle; PesterModulePath = 'C:/tools/Pester.psd1'; CacheDirectory = $(if ($NoCache) { '' } else { $Fixture.Cache }); NoInputCache = [bool]$NoInputCache; PruneCache = [bool]$PruneCache; RecycleAfter = $Recycle
                Targets = @([ordered]@{ Name = 'Sign'; Module = 'lib/Sign.psm1'; Functions = $Functions; UnitTestFiles = $Files; Break = 100; Inputs = [string[]]@(); Equivalent = @($script:equivalent) })
            }
            foreach ($key in $RequestExtra.Keys) { $request[$key] = $RequestExtra[$key] }
            [void][IO.Directory]::CreateDirectory($Run)
            $requestPath = [IO.Path]::Combine($Run, 'request.json')
            [IO.File]::WriteAllText($requestPath, ($request | ConvertTo-Json -Depth 8))
            $script:mutantCalls = 0; $script:submitted = [Collections.Generic.List[string]]::new(); $script:hostLines = [Collections.Generic.List[string]]::new(); $script:liveJobs = [Collections.Generic.List[string]]::new(); $script:liveCases = [Collections.Generic.List[string]]::new(); $script:pollCases = [Collections.Generic.List[string]]::new(); $script:currentRun = $Run
            $doubles = $script:slotDoubles.Clone(); foreach ($key in $Extra.Keys) { $doubles[$key] = $Extra[$key] }
            Use-QuietTestFunctionDouble -Module $script:mutationModule -Doubles $doubles -Action { Invoke-QuietScriptsMutationWorker -RequestPath $requestPath }
            [pscustomobject]@{
                Status = Get-Content -LiteralPath ([IO.Path]::Combine($Run, 'status.json')) -Raw | ConvertFrom-Json
                Report = $(if ([IO.File]::Exists([IO.Path]::Combine($Run, 'report.json'))) { Get-Content -LiteralPath ([IO.Path]::Combine($Run, 'report.json')) -Raw | ConvertFrom-Json })
                Mutants = $(if ([IO.File]::Exists([IO.Path]::Combine($Run, 'mutants.json'))) { @((Get-Content -LiteralPath ([IO.Path]::Combine($Run, 'mutants.json')) -Raw | ConvertFrom-Json).Mutants) })
                Journal = @(Read-QuietScriptsMutantJournal -Path ([IO.Path]::Combine($Run, 'mutants.jsonl')))
            }
        }
    }

    BeforeEach {
        $script:savedTemporary = @{ TEMP = $env:TEMP; TMP = $env:TMP; TMPDIR = $env:TMPDIR; Rendering = $PSStyle.OutputRendering }
        $script:moreBaseline = ''
        $script:baselineOutcome = @{}; $script:reuseOutcome = @{}; $script:focusOutcome = @{}; $script:mutantPlan = @{}; $script:mutantDefault = @{ State = 'Failed'; Passed = 0; Failed = 1 }
        $script:startFails = @(); $script:stopFails = $false; $script:holdSlots = $false; $script:held = $null; $script:brokenId = ''; $script:dieAfter = ''
        $script:fixture = New-MutationFixture
        $null = New-QuietTestFile -Path ([IO.Path]::Combine($script:fixture.Tests, 'unit', 'Other.Tests.ps1')) -Text $script:otherTest
    }

    AfterEach {
        $env:TEMP = $script:savedTemporary.TEMP; $env:TMP = $script:savedTemporary.TMP; $env:TMPDIR = $script:savedTemporary.TMPDIR
        $PSStyle.OutputRendering = $script:savedTemporary.Rendering
        if ($script:held -is [IO.Stream]) { $script:held.Dispose() } elseif ($script:held) { [IO.File]::SetUnixFileMode($script:held, [IO.UnixFileMode]'UserRead, UserWrite, UserExecute') }
    }

    It 'runs the baselines, recycles slots, replays a corrupted job and records every status, then reuses the cache' {
        $script:brokenId = $script:lastMutantId
        $script:mutantPlan = @{
            1 = @{ State = 'Corrupted'; Error = 'damaged state' }
            2 = @{ State = 'Crash'; Error = 'worker exited' }
            3 = @{ State = 'Success'; Passed = 4 }
            4 = @{ State = 'Timeout'; TimedOut = $true; Passed = 0 }
        }
        $first = Invoke-WorkerFixture $script:fixture ([IO.Path]::Combine($script:fixture.Root, 'run-1')) -PruneCache
        $first.Status.State | Should -BeExactly 'Failed'
        $ran = @($first.Mutants | Where-Object { !$_.Cached -and $_.Status -cnotin @('Equivalent', 'CompileError') }).Count
        $ran | Should -BeGreaterThan 0
        $first.Status.Expected | Should -Be $ran -Because 'the monitor total counts the mutants that run'
        $first.Status.ExpectedPartial | Should -BeFalse -Because 'the only target is planned'
        ($first.Status.Passed + $first.Status.Failed) | Should -Be $ran
        foreach ($counter in 'Killed', 'Survived', 'Timeout') {
            $first.Status.Counters.$counter | Should -Be @($first.Mutants | Where-Object { !$_.Cached -and $_.Status -ceq $counter }).Count -Because "the monitor's $counter column counts the mutants that ran"
        }
        $first.Status.Counters.Cached | Should -Be 0
        @($first.Status.Counters.PSObject.Properties.Name) | Should -Be @('Killed', 'Survived', 'Timeout', 'Cached')
        $mutated = @($script:hostLines | Where-Object { $_ -cmatch '\A\[[^\]]+\]\[Sign \d' })
        $mutated.Count | Should -BeGreaterThan 0
        $marks = '[' + [char]0x2713 + [char]0x2717 + [char]0x221E + ']'
        $mutated | ForEach-Object { $_ | Should -Match ('\A\[' + $marks + '\]\[Sign \d+/\d+\]\[\w+ L\d+\] (\d+ms|\d+s|\d+m(\d+s)?|\d+h(\d+m)?)\z') -Because 'a mutant line has the shape of a test result line, mark, label and subject, then the time the mutant took' }
        @($mutated | Where-Object { $_.StartsWith('[' + [char]0x2713 + ']') } | Where-Object { !$_.EndsWith('] 1s') }) | Should -BeNullOrEmpty -Because 'a killed mutant shows the second its job took'
        foreach ($mark in [char]0x2713, [char]0x2717, [char]0x221E) { @($mutated | Where-Object { $_.Contains([string]$mark) }).Count | Should -BeGreaterThan 0 -Because 'the plan kills, lets survive and times out mutants' }
        $statuses = @($first.Mutants | ForEach-Object Status)
        foreach ($expected in 'Equivalent', 'CompileError', 'Survived', 'Timeout', 'Killed') { $statuses | Should -Contain $expected }
        $script:submitted | Should -Contain 'baseline-reuse'
        @($script:liveJobs) | Should -Be @('baseline', 'baseline-reuse', 'Get-Sign') -Because 'the baselines and the focus checks print their tests; the mutants stay silent'
        # Each baseline relays its own lines once, from where the previous job left the slot's log.
        @($script:hostLines | Where-Object { $_ -match '^\[.\]\[Sign baseline\]' }) | Should -BeExactly @(('[' + [char]0x2713 + '][Sign baseline][Unrelated > baseline one] 2s'), ('[' + [char]0x2717 + '][Sign baseline][Get-Sign > baseline two] 4ms'))
        @($script:hostLines | Where-Object { $_ -match '^\[.\]\[Sign baseline-reuse\]' }) | Should -BeExactly @(('[' + [char]0x2713 + '][Sign baseline-reuse][Unrelated > baseline-reuse one] 2s'), ('[' + [char]0x2717 + '][Sign baseline-reuse][Get-Sign > baseline-reuse two] 4ms'))
        $case = 'Baseline Sign (' + @($first.Mutants).Count + ' mutants, 0 cached) | '
        @($script:liveCases) | Should -BeExactly @(($case + 'baseline: 1 ' + [char]0x2713 + ', 0 ' + [char]0x2717), ($case + 'baseline: 1 ' + [char]0x2713 + ', 1 ' + [char]0x2717), ($case + 'baseline-reuse: 1 ' + [char]0x2713 + ', 0 ' + [char]0x2717), ($case + 'baseline-reuse: 1 ' + [char]0x2713 + ', 1 ' + [char]0x2717)) -Because 'the monitor counts each baseline''s tests as they end'
        @($script:hostLines | Where-Object { $_ -cmatch '\A\[.\]\[Sign baseline' }).Count | Should -Be 4 -Because 'no other line relays a baseline test'
        @($script:hostLines | Where-Object { $_ -clike '*focus*' -and $_ -cnotlike 'Progress:*' }) | Should -BeExactly @(('[' + [char]0x2713 + '][Sign focus Get-Sign][Sign > Get-Sign one] 3ms'), ('[' + [char]0x2717 + '][Sign focus Get-Sign][Sign > Get-Sign two] 4ms'), ('[' + [char]0x2713 + '][Sign focus 1/1][Get-Sign] 1s')) -Because 'a focus check prints its tests as they end, then its outcome and the time it took'
        $counts = { param($Passed, $Failed) ' | {0} {1}, {2} {3}' -f $Passed, [char]0x2713, $Failed, [char]0x2717 }
        @($script:pollCases)[0..1] | Should -BeExactly @(('Focus Sign | 0/1 checked, 1 running' + (& $counts 0 0)), ('Focus Sign | 1/1 checked, 0 running' + (& $counts 1 1))) -Because 'the monitor follows the checks and their tests, then shows them done until a mutant ends'
        @($script:hostLines | Where-Object { $_ -like 'Cache: pruned * unused documents, kept * keys' }).Count | Should -Be 1
        @($script:hostLines | Where-Object { $_ -like 'Progress: Replay Sign*' }).Count | Should -Be 1
        [IO.Directory]::GetFiles([IO.Path]::Combine($script:fixture.Root, 'run-1', 'logs')).Count | Should -BeGreaterThan 0
        [IO.Directory]::Exists([IO.Path]::Combine($script:fixture.Root, 'run-1', 'tmp', 'slots')) | Should -BeFalse
        $env:TEMP | Should -BeExactly ([IO.Path]::Combine($script:fixture.Root, 'run-1', 'tmp'))

        # The baseline and the killed and survived outcomes are reused; the timed-out mutant runs again.
        $script:mutantPlan = @{}
        $second = Invoke-WorkerFixture $script:fixture ([IO.Path]::Combine($script:fixture.Root, 'run-2'))
        $script:submitted | Should -Not -Contain 'baseline'
        @($script:hostLines | Where-Object { $_ -like 'Progress: Baseline Sign reused*' }).Count | Should -Be 1
        @($second.Mutants | Where-Object Cached).Count | Should -BeGreaterThan 0
        $second.Status.Counters.Cached | Should -Be @($second.Mutants | Where-Object Cached).Count
        $second.Status.Expected | Should -Be @($second.Mutants | Where-Object { !$_.Cached -and $_.Status -cnotin @('Equivalent', 'CompileError') }).Count -Because 'a cached outcome does not run'

        # Every outcome is cached now: nothing runs.
        $null = Invoke-WorkerFixture $script:fixture ([IO.Path]::Combine($script:fixture.Root, 'run-3'))
        @($script:hostLines | Where-Object { $_ -like 'Progress: Cached Sign*' }).Count | Should -Be 1
        $script:submitted.Count | Should -Be 0
    }

    It 'records off Windows a survivor on a Windows-only line as an equivalent with its reason' {
        $script:mutantDefault = @{ State = 'Success'; Passed = 4; Failed = 0 }
        $script:mutantPlan = @{ 1 = @{ State = 'Failed'; Passed = 0; Failed = 1 } }
        $lines = [int[]]@($script:mutants | ForEach-Object { [int]$_.Line } | Sort-Object -Unique)
        $read = [Collections.Generic.List[string]]::new()
        $extra = @{ 'Get-QuietScriptsMutationPlatform' = { 'Linux' }; 'Get-QuietScriptsCoverageExclusions' = { param($Path) $read.Add($Path); , $lines }.GetNewClosure() }
        $run = Invoke-WorkerFixture $script:fixture ([IO.Path]::Combine($script:fixture.Root, 'run-linux')) -NoCache -Extra $extra
        $read | Should -Be @([IO.Path]::Combine($script:fixture.Scripts, 'lib/Sign.psm1'))
        @($run.Mutants | ForEach-Object Status | Sort-Object -Unique) | Should -Be @('Equivalent', 'Killed') -Because 'a killed mutant stays killed'
        $converted = @($run.Mutants | Where-Object Reason -CEQ 'Off Windows no test reaches this line marked windows-only; a Windows run mutates it.')
        $converted.Count | Should -Be ($script:mutants.Count - 2) -Because 'the first mutant is a declared equivalent with its own reason, and one is killed'
        $run.Status.State | Should -BeExactly 'Success'
    }
    It 'drops a focus split that does not pass every baseline test and ignores saved outcomes with NoInputCache' {
        # A library saved with a BOM, two functions with their own test blocks, one slot that dies after the baseline.
        [IO.File]::WriteAllText([IO.Path]::Combine($script:fixture.Scripts, 'lib', 'Sign.psm1'), $script:signLibrary.Replace("Export-ModuleMember -Function Get-Sign", "function Get-Parity { param([int]`$Value) if(`$Value % 2){'odd'}else{'even'} }`nExport-ModuleMember -Function Get-Sign, Get-Parity"), [Text.UTF8Encoding]::new($true))
        $null = New-QuietTestFile -Path ([IO.Path]::Combine($script:fixture.Tests, 'unit', 'Parity.Tests.ps1')) -Text "Describe 'Get-Parity' { It 'is even' { 1 | Should -Be 1 } }`n"
        $script:focusOutcome = @{ State = 'Crash'; Passed = 0; Error = 'worker exited' }
        $script:dieAfter = 'baseline'
        $script:moreBaseline = "Describing Get-Parity`n  [+] parity 1ms`n"
        $result = Invoke-WorkerFixture $script:fixture ([IO.Path]::Combine($script:fixture.Root, 'run')) -NoInputCache -Functions @('Get-Sign', 'Get-Parity') -Files @('unit/Sign.Tests.ps1', 'unit/Parity.Tests.ps1', 'unit/Other.Tests.ps1') -Throttle 1 -Recycle 2
        $script:hostLines | Should -Contain 'Cache: skipping saved outcomes and baselines; writing fresh results.'
        @($script:hostLines | Where-Object { $_ -like 'Progress: Focus skipped*' }) | Should -BeNullOrEmpty -Because 'both functions reach their own tests after a 2 s block, more than the 1 s suite'
        @($script:hostLines | Where-Object { $_ -like 'Progress: Focus dropped Sign | Get-Sign*' }).Count | Should -Be 1
        $failed = '\A\[' + [char]0x2717 + '\]\[Sign focus (?<done>[12])/2\]\[Get-(Sign|Parity)\] 1s\z'
        @($script:hostLines | Where-Object { $_ -cmatch $failed } | ForEach-Object { ([regex]::Match($_, $failed)).Groups['done'].Value }) | Should -BeExactly @('1', '2') -Because 'a check that does not pass every baseline test is marked failed'
        $counts = ' | {0} {1}, {2} {3}'
        @($script:pollCases)[0..1] | Should -BeExactly @(('Focus Sign | 0/2 checked, 1 running' + ($counts -f 0, [char]0x2713, 0, [char]0x2717)), ('Focus Sign | 1/2 checked, 1 running' + ($counts -f 1, [char]0x2713, 1, [char]0x2717))) -Because 'the counts add up the tests of every check so far'
        $result.Status.State | Should -BeExactly 'Success'
    }

    It 'skips the focus check of a function whose split would gain less than one full run, and runs its mutants unsplit' {
        # A 100 s suite: Get-Sign's mutants reach their tests after 2 s each, far less than the run a check costs.
        $script:baselineOutcome = @{ Seconds = 100 }; $script:reuseOutcome = @{ Seconds = 100 }
        $script:mutantDefault = @{ State = 'Failed'; Passed = 0; Failed = 1 }
        $run = Invoke-WorkerFixture $script:fixture ([IO.Path]::Combine($script:fixture.Root, 'run-skip')) -NoCache
        $count = @($run.Mutants | Where-Object { $_.Status -cnotin @('Equivalent', 'CompileError') }).Count
        $count | Should -BeGreaterThan 0
        @($script:hostLines | Where-Object { $_ -like 'Progress: Focus skipped*' }) | Should -BeExactly @("Progress: Focus skipped Sign | Get-Sign mutants=$count offset=2s gain=$(2 * $count)s suite=100s")
        @($script:liveJobs) | Should -Be @('baseline', 'baseline-reuse') -Because 'no focus check runs'
        @($script:hostLines | Where-Object { $_ -like 'Progress: Baseline Sign passed*' }) | Should -BeLike '* focused=0/1'
        $run.Status.State | Should -BeExactly 'Success'
    }

    It 'stops with a partial report when <Case>' -ForEach @(
        @{ Case = 'the baseline fails a test'; Baseline = @{ State = 'Failed'; Passed = 3; Failed = 1; Failures = @(@{ Name = 'classifies'; File = 'unit/Sign.Tests.ps1'; Message = 'expected positive'; StackTrace = 'at line 1' }) }; Reuse = @{}; Plan = @{}; Expected = 'ScriptMutationBaselineFailed: Sign state=Failed*classifies (unit/Sign.Tests.ps1): expected positive*at line 1*' }
        @{ Case = 'the baseline crashes'; Baseline = @{ State = 'Crash'; Passed = 0; Error = 'worker exited' }; Reuse = @{}; Plan = @{}; Expected = 'ScriptMutationBaselineFailed: Sign state=Crash passed=0 failed=0; worker exited*' }
        @{ Case = 'the second baseline differs'; Baseline = @{}; Reuse = @{ Passed = 3 }; Plan = @{}; Expected = 'ScriptMutationSlotStateLeak: Sign first=4 second=3*' }
        @{ Case = 'the second baseline fails a test'; Baseline = @{}; Reuse = @{ State = 'Failed'; Passed = 3; Failed = 1; Failures = @(@{ Name = 'remembers'; File = 'unit/Sign.Tests.ps1'; Message = 'state kept'; StackTrace = 'at line 2' }) }; Plan = @{}; Expected = 'ScriptMutationSlotStateLeak: Sign first=4 second=3 state=Failed; remembers (unit/Sign.Tests.ps1): state kept*at line 2*' }
        @{ Case = 'a replayed job is corrupted again'; Baseline = @{}; Reuse = @{}; Plan = @{}; Default = @{ State = 'Corrupted'; Error = 'damaged' }; Expected = 'ScriptMutationSlotCorrupted: Sign *' }
    ) {
        $script:baselineOutcome = $Baseline; $script:reuseOutcome = $Reuse; $script:mutantPlan = $Plan
        if ($Default) { $script:mutantDefault = $Default }
        $result = Invoke-WorkerFixture $script:fixture ([IO.Path]::Combine($script:fixture.Root, 'run')) -NoCache
        $result.Status.State | Should -BeExactly 'Crash'
        $result.Status.Error | Should -BeLike $Expected
        $result.Status.Case | Should -BeExactly 'Mutation campaign stopped in Sign; 0 of 1 targets finished'
        $result.Report.Crash.NotRun | Should -BeNullOrEmpty
        $result.Report.Crash.Target | Should -BeExactly 'Sign'
    }

    It 'reports a slot that cannot start, a partial report it cannot write and slots it cannot stop or delete' {
        $script:startFails = @(1); $script:stopFails = $true
        $result = Invoke-WorkerFixture $script:fixture ([IO.Path]::Combine($script:fixture.Root, 'run')) -NoCache -Extra @{ 'New-QuietScriptMutationReport' = { param($Targets, $Results, $Seed, $Crash) throw 'report refused' } }
        $result.Status.State | Should -BeExactly 'Crash'
        $result.Status.Case | Should -BeExactly 'Mutation campaign stopped; 0 of 1 targets finished'
        $result.Report | Should -BeNullOrEmpty
        $script:hostLines | Should -Contain 'Partial report failed: report refused'
        $script:hostLines | Should -Contain 'Slot stop failed: stop refused'

        $script:startFails = @(); $script:stopFails = $false; $script:holdSlots = $true
        $null = Invoke-WorkerFixture $script:fixture ([IO.Path]::Combine($script:fixture.Root, 'run-held')) -NoCache
        @($script:hostLines | Where-Object { $_ -like 'Slot cleanup failed: *' }).Count | Should -Be 1
    }

    It 'journals every final outcome once, in the order recorded, with the key of the cache' {
        $script:brokenId = $script:lastMutantId
        $script:mutantPlan = @{ 1 = @{ State = 'Corrupted'; Error = 'damaged state' }; 2 = @{ State = 'Success'; Passed = 4 }; 3 = @{ State = 'Timeout'; TimedOut = $true; Passed = 0 } }
        $result = Invoke-WorkerFixture $script:fixture ([IO.Path]::Combine($script:fixture.Root, 'run'))
        $result.Journal.Count | Should -Be $result.Mutants.Count
        @($result.Journal | ForEach-Object Id) | Should -Be @($result.Mutants | ForEach-Object Id) -Because 'the corrupted job is journaled once, after its replay'
        @($result.Journal | ForEach-Object Status) | Should -Be @($result.Mutants | ForEach-Object Status)
        @($result.Journal | ForEach-Object Key) | Should -Be @($result.Mutants | ForEach-Object Key)
        @($result.Journal | Where-Object { $_.Key -cnotmatch '\A[0-9a-f]{64}\z' }).Count | Should -Be 0
        $cached = @([IO.Directory]::EnumerateFiles($script:fixture.Cache, '*.json', [IO.SearchOption]::AllDirectories) | ForEach-Object { [IO.Path]::GetFileNameWithoutExtension($_) })
        $saved = @($result.Journal | Where-Object { $_.Status -cin @('Killed', 'Survived') })
        $saved.Count | Should -BeGreaterThan 0
        @($saved | Where-Object { $cached -cnotcontains $_.Key }).Count | Should -Be 0 -Because 'a journaled key is the cache key'
        @($result.Journal | Where-Object Status -CEQ 'Equivalent')[0].Reason | Should -BeExactly 'A fixture declaration covering the first mutant.'
    }

    It 'stops scheduling at its deadline with the Timeout state and a partial report of the outcomes reached' {
        $script:clock = 0
        $extra = @{ 'Get-QuietScriptsMutationUtcNow' = { $script:clock++; if ($script:clock -gt 3) { [DateTimeOffset]::new(2030, 1, 1, 0, 0, 0, [TimeSpan]::Zero) } else { [DateTimeOffset]::new(2020, 1, 1, 0, 0, 0, [TimeSpan]::Zero) } } }
        $result = Invoke-WorkerFixture $script:fixture ([IO.Path]::Combine($script:fixture.Root, 'run')) -NoCache -Extra $extra -RequestExtra @{ DeadlineUtc = '2025-01-01T00:00:00.0000000+00:00' }
        $result.Status.State | Should -BeExactly 'Timeout'
        $result.Status.Error | Should -BeLike 'ScriptMutationDeadline: stopped scheduling at 2025-01-01T00:00:00*'
        @($script:hostLines | Where-Object { $_ -like 'Worker deadline: ScriptMutationDeadline: *' }).Count | Should -Be 1
        @($script:hostLines | Where-Object { $_ -like 'Worker error: *' }).Count | Should -Be 0
        $result.Report.Incomplete | Should -BeTrue
        $result.Report.Passed | Should -BeFalse
        $result.Report.Crash.Target | Should -BeExactly 'Sign'
        $result.Report.Partial.Name | Should -BeExactly 'Sign'
        $result.Report.Partial.Total | Should -Be $script:mutants.Count
        $result.Report.Partial.Recorded | Should -Be $result.Journal.Count
        $result.Report.Partial.Recorded | Should -BeLessThan $script:mutants.Count
        @($result.Journal | Where-Object { $_.Status -cin @('Killed', 'Survived', 'Timeout') }).Count | Should -BeGreaterThan 0 -Because 'outcomes received before the deadline are kept'
        $result.Journal.Count | Should -Be $result.Mutants.Count
        $script:submitted | Should -Contain 'baseline' -Because 'the deadline was not reached before the baseline'
        [IO.Directory]::Exists([IO.Path]::Combine($script:fixture.Root, 'run', 'tmp', 'slots')) | Should -BeFalse
    }

    It 'stops before the baseline when the deadline is already past' {
        $result = Invoke-WorkerFixture $script:fixture ([IO.Path]::Combine($script:fixture.Root, 'run')) -NoCache -RequestExtra @{ DeadlineUtc = [DateTimeOffset]::UtcNow.AddMinutes(-1).ToString('o') }
        $result.Status.State | Should -BeExactly 'Timeout'
        $script:submitted.Count | Should -Be 0
        $result.Journal.Count | Should -BeGreaterThan 0
        @($result.Journal | Where-Object { $_.Status -cnotin @('Equivalent', 'CompileError') }).Count | Should -Be 0 -Because 'only the outcomes known without a run are recorded'
        $result.Report.Partial.Recorded | Should -Be $result.Journal.Count
    }

    It 'ignores a deadline still ahead' {
        $result = Invoke-WorkerFixture $script:fixture ([IO.Path]::Combine($script:fixture.Root, 'run')) -NoCache -RequestExtra @{ DeadlineUtc = [DateTimeOffset]::UtcNow.AddHours(1).ToString('o') }
        $result.Status.State | Should -BeExactly 'Success'
        $result.Report.Incomplete | Should -BeFalse
    }

    It 'resumes only the Killed, Survived and Timeout outcomes recorded under the current key' {
        $script:brokenId = $script:lastMutantId
        $script:mutantPlan = @{ 1 = @{ State = 'Success'; Passed = 4 }; 2 = @{ State = 'Timeout'; TimedOut = $true; Passed = 0 } }
        $first = Invoke-WorkerFixture $script:fixture ([IO.Path]::Combine($script:fixture.Root, 'run-1')) -NoCache
        $journal = [IO.Path]::Combine($script:fixture.Root, 'run-1', 'mutants.jsonl')
        $ran = @($first.Journal | Where-Object { $_.Status -cin @('Killed', 'Survived', 'Timeout') })
        @($ran | ForEach-Object Status | Sort-Object -Unique) | Should -Be @('Killed', 'Survived', 'Timeout')
        # A stale line: the same mutant under another key is never reused.
        $stale = $ran[0]
        $lines = @([IO.File]::ReadAllLines($journal) | Where-Object { ($_ | ConvertFrom-Json).Id -cne $stale.Id })
        $changed = $stale.PSObject.Copy(); $changed.Key = ('0' * 64)
        [IO.File]::WriteAllText($journal, (($lines + ($changed | ConvertTo-Json -Compress)) -join "`n") + "`n")
        $script:mutantPlan = @{}
        $second = Invoke-WorkerFixture $script:fixture ([IO.Path]::Combine($script:fixture.Root, 'run-2')) -NoCache -RequestExtra @{ ResumeJournal = $journal }
        @($script:submitted | Where-Object { $_ -cnotlike 'baseline*' -and $_ -cne 'Get-Sign' }) | Should -Be @($stale.Id)
        foreach ($entry in @($ran | Where-Object Id -CNE $stale.Id)) {
            $again = @($second.Journal | Where-Object Id -CEQ $entry.Id)[0]
            $again.Status | Should -BeExactly $entry.Status
            $again.Seconds | Should -Be $entry.Seconds
            $again.Cached | Should -BeTrue
            $again.Key | Should -BeExactly $entry.Key
        }
        @($second.Journal | Where-Object Id -CEQ $stale.Id)[0].Cached | Should -BeFalse
        @($script:hostLines | Where-Object { $_ -ceq ('Progress: Resumed Sign | reused={0} from {1}' -f ($ran.Count - 1), $journal) }).Count | Should -Be 1
        $second.Status.Counters.Cached | Should -Be ($ran.Count - 1)
        @($second.Journal | Where-Object Status -CEQ 'CompileError').Count | Should -Be 1 -Because 'a compile error is recomputed, not resumed'

        # A recorded Equivalent or CompileError never replaces a run.
        $index = 0
        $odd = @($ran | ForEach-Object { $copy = $_.PSObject.Copy(); $copy.Status = @('Equivalent', 'CompileError')[$index++ % 2]; $copy | ConvertTo-Json -Compress })
        [IO.File]::WriteAllText($journal, ($odd -join "`n") + "`n")
        $third = Invoke-WorkerFixture $script:fixture ([IO.Path]::Combine($script:fixture.Root, 'run-3')) -NoCache -RequestExtra @{ ResumeJournal = $journal }
        @($third.Journal | Where-Object Cached).Count | Should -Be 0
        @($script:hostLines | Where-Object { $_ -like 'Progress: Resumed*' }).Count | Should -Be 0
    }
    It 'keeps the complete report when pruning the cache fails' {
        $result = Invoke-WorkerFixture $script:fixture ([IO.Path]::Combine($script:fixture.Root, 'run')) -PruneCache -Files @('unit/Sign.Tests.ps1') -Extra @{ 'Remove-QuietScriptMutantCacheUnused' = { param($Directory, $Keys) throw 'prune refused' } }
        $result.Status.State | Should -BeExactly 'Crash'
        $result.Status.Error | Should -BeLike 'prune refused*'
        $result.Status.Case | Should -BeExactly 'Mutation campaign stopped; 1 of 1 targets finished'
        $result.Report.Crash | Should -BeNullOrEmpty
        @($result.Report.Targets).Count | Should -Be 1
    }
}
