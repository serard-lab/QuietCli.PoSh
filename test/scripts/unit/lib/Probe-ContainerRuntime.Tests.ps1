#requires -Version 7.6
BeforeAll {
    Import-Module ([IO.Path]::Combine($PSScriptRoot, '..', '..', 'support', 'TestWorkspace.psm1')) -DisableNameChecking -ErrorAction Stop
    $null = Import-QuietTestLibrary -Name 'Probe-ContainerRuntime'
    $script:rid = [Runtime.InteropServices.RuntimeInformation]::RuntimeIdentifier
    # A real native library of this host that does not export sqlite3_libversion: loading succeeds, the export does not.
    $script:hostLibrary = [IO.Path]::Combine([Runtime.InteropServices.RuntimeEnvironment]::GetRuntimeDirectory(), 'libSystem.Native.so')
    function New-ProbeAssets([hashtable]$Files, [object[]]$Inventory) {
        $root = [IO.Path]::Combine($TestDrive, [guid]::NewGuid().ToString('N'))
        foreach ($name in $Files.Keys) {
            $path = [IO.Path]::Combine($root, $name, 'libe_sqlite3.so')
            $null = [IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($path))
            if ($Files[$name] -is [byte[]]) { [IO.File]::WriteAllBytes($path, $Files[$name]) } else { [IO.File]::Copy($Files[$name], $path) }
        }
        $null = New-QuietTestFile -Path ([IO.Path]::Combine($root, 'assets.json')) -Text (ConvertTo-Json -InputObject @($Inventory) -Depth 4)
        $root
    }
    function Get-ProbeHash([string]$Path) { (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash }
}

Describe 'Invoke-QuietScriptProbeContainerRuntime' {
    It 'rejects a non-Linux expected runtime identifier' {
        { Invoke-QuietScriptProbeContainerRuntime -OutputPath ([IO.Path]::Combine($TestDrive, 'r.json')) -AssetsRoot $TestDrive -ExpectedRuntimeIdentifier 'win-x64' -WhatIf } | Should -Throw
    }

    It 'previews without reading assets or writing a report' {
        $output = [IO.Path]::Combine($TestDrive, [guid]::NewGuid().ToString('N') + '.json')
        Invoke-QuietScriptProbeContainerRuntime -OutputPath $output -AssetsRoot ([IO.Path]::Combine($TestDrive, 'absent')) -ExpectedRuntimeIdentifier 'linux-x64' -WhatIf
        [IO.File]::Exists($output) | Should -Be $false
    }

    Context 'On a Linux host' -Skip:(!$IsLinux) {
        It 'reports the host identity and classifies each requested native asset' {
            $otherFamily = if ($rid -like 'linux-musl-*') { $rid.Replace('linux-musl-', 'linux-') } else { $rid.Replace('linux-', 'linux-musl-') }
            $assets = New-ProbeAssets @{ $rid = $hostLibrary; $otherFamily = $hostLibrary } @(
                @{ Rid = $rid; SHA256 = (Get-ProbeHash $hostLibrary) }
                @{ Rid = $otherFamily; SHA256 = (Get-ProbeHash $hostLibrary) }
            )
            $output = [IO.Path]::Combine($TestDrive, [guid]::NewGuid().ToString('N') + '.json')
            Invoke-QuietScriptProbeContainerRuntime -OutputPath $output -AssetsRoot $assets -ExpectedRuntimeIdentifier $otherFamily -Confirm:$false
            $text = [IO.File]::ReadAllText($output)
            $text | Should -Not -Match "`r"
            $report = $text | ConvertFrom-Json
            $report.Phase | Should -BeExactly 'Complete'
            $report.Linux | Should -Be $true
            $report.RuntimeIdentifier | Should -BeExactly $rid
            $report.FrameworkMajor | Should -Be ([Environment]::Version.Major)
            $report.HostExecutable | Should -BeExactly ([Environment]::ProcessPath)
            $report.Libc | Should -BeIn @('Gnu', 'Musl')
            $report.ElfMachine | Should -BeGreaterThan 0
            $report.OSRelease.ID | Should -Not -BeNullOrEmpty
            $report.RawNative.Outcome | Should -BeExactly 'Failed'
            $report.RawNative.HashMatches | Should -Be $true
            $report.RawNative.Error | Should -Match 'sqlite3_libversion'
            $report.ExpectedNative.Outcome | Should -BeExactly 'SkippedIncompatibleHost'
            $report.ExpectedNative.SHA256 | Should -BeExactly (Get-ProbeHash $hostLibrary)
        }

        It 'refuses to load an asset that is <Case>' -ForEach @(
            @{ Case = 'missing'; Expected = 'Missing' }
            @{ Case = 'altered'; Expected = 'IntegrityFailure' }
            @{ Case = 'declared twice'; Expected = 'IntegrityFailure' }
            @{ Case = 'not declared'; Expected = 'IntegrityFailure' }
        ) {
            $hash = Get-ProbeHash $hostLibrary
            $inventory = switch ($Case) {
                'altered' { @(@{ Rid = $rid; SHA256 = ('0' * 64) }) }
                'declared twice' { @(@{ Rid = $rid; SHA256 = $hash }, @{ Rid = $rid; SHA256 = $hash }) }
                'not declared' { @(@{ Rid = 'linux-other'; SHA256 = $hash }) }
                default { @(@{ Rid = $rid; SHA256 = $hash }) }
            }
            $files = if ($Case -eq 'missing') { @{} } else { @{ $rid = $hostLibrary } }
            $assets = New-ProbeAssets $files $inventory
            $output = [IO.Path]::Combine($TestDrive, [guid]::NewGuid().ToString('N') + '.json')
            Invoke-QuietScriptProbeContainerRuntime -OutputPath $output -AssetsRoot $assets -ExpectedRuntimeIdentifier $rid -Confirm:$false
            $report = Get-Content -LiteralPath $output -Raw | ConvertFrom-Json
            $report.RawNative.Outcome | Should -BeExactly $Expected
            $report.RawNative.HashMatches | Should -Be $false
            $report.ExpectedNative.Outcome | Should -BeExactly $Expected
        }

        It 'skips an asset built for another machine' {
            $foreign = [byte[]]::new(64)
            [byte[]](127, 69, 76, 70, 2, 1) | ForEach-Object -Begin { $index = 0 } -Process { $foreign[$index++] = $_ }
            $machine = if ([Runtime.InteropServices.RuntimeInformation]::ProcessArchitecture -eq 'Arm64') { 62 } else { 183 }
            [BitConverter]::GetBytes([uint16]$machine).CopyTo($foreign, 18)
            [BitConverter]::GetBytes([uint16]56).CopyTo($foreign, 54)
            $path = [IO.Path]::Combine($TestDrive, [guid]::NewGuid().ToString('N') + '.so')
            [IO.File]::WriteAllBytes($path, $foreign)
            $assets = New-ProbeAssets @{ $rid = $foreign } @(@{ Rid = $rid; SHA256 = (Get-ProbeHash $path) })
            $output = [IO.Path]::Combine($TestDrive, [guid]::NewGuid().ToString('N') + '.json')
            Invoke-QuietScriptProbeContainerRuntime -OutputPath $output -AssetsRoot $assets -ExpectedRuntimeIdentifier $rid -Confirm:$false
            (Get-Content -LiteralPath $output -Raw | ConvertFrom-Json).RawNative.Outcome | Should -BeExactly 'SkippedIncompatibleHost'
        }
    }
}
