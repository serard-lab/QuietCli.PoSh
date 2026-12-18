#requires -Version 7.6
BeforeAll {
    Import-Module ([IO.Path]::Combine($PSScriptRoot,'..','..','support','TestWorkspace.psm1')) -DisableNameChecking -ErrorAction Stop
    # The fixture profile runner writes the verdicts the Fixture* arguments ask for instead of measuring.
    $fixtureRunner = New-QuietTestFile ([IO.Path]::Combine($TestDrive,'scripts','Invoke-RunProfile.ps1')) @'
param([string]$Name,[hashtable]$Arguments,[string]$LogLevel,[string]$LogPath)
$aa = $Arguments.CandidateLabel -ceq 'aa-control'
if (!$aa -and $Arguments.FixtureFailure) { throw 'FixtureColdStartFailure' }
$summary = [ordered]@{
    Import = @{ Verdict = if ($aa -and $Arguments.FixtureAaVerdict) { $Arguments.FixtureAaVerdict } else { 'inconclusive' } }
    'First call' = @{ Verdict = 'inconclusive' }
    'Second call' = @{ Verdict = if ($aa -and $Arguments.FixtureSecondVerdict) { $Arguments.FixtureSecondVerdict } else { 'inconclusive' } }
}
@{ Parameters = $Arguments; Summary = $summary } | ConvertTo-Json -Depth 6 | Set-Content -LiteralPath $Arguments.OutputPath -Encoding utf8
'@
    $script:gate = Import-QuietTestLibrary -Name 'Invoke-ColdStartGate'
    $script:realRunner = & $script:gate { ${function:Get-QuietColdStartRunProfileScript} }
    (& $script:gate { Get-QuietColdStartRunProfileScript }) | Should -BeLike '*Invoke-RunProfile.ps1'
    & $script:gate { param($Path) ${function:script:Get-QuietColdStartRunProfileScript} = [scriptblock]::Create("'$($Path.Replace("'", "''"))'") } $fixtureRunner
}

AfterAll {
    if ($script:gate) { & $script:gate { param($Definition) ${function:script:Get-QuietColdStartRunProfileScript} = $Definition } $script:realRunner }
}

Describe 'Cold-start comparison and control' {
    BeforeEach {
        $artifacts = [IO.Path]::Combine($TestDrive,[guid]::NewGuid().ToString('N'))
        $baseline = [IO.Path]::Combine($TestDrive,'baseline.psd1')
        $candidate = [IO.Path]::Combine($TestDrive,'candidate.psd1')
        $options = @{ BaselineModule = $baseline; CandidateModule = $candidate; ArtifactsDirectory = $artifacts; LogLevel = 'Off' }
    }

    It 'runs direct A/B even with a malformed A/A cache and accepts inconclusive measurement verdicts' {
        $machine = [Environment]::MachineName.ToLowerInvariant() -replace '[^a-z0-9-]', '-'
        $cache = New-QuietTestFile ([IO.Path]::Combine($artifacts,"aa-coldstart-100-$machine.json")) 'malformed'
        Invoke-QuietScriptInvokeColdStartGate @options -SkipAaControl
        $report = Get-ChildItem -LiteralPath $artifacts -Filter 'ab-*.json' -File
        $report.Count | Should -Be 1
        $data = Get-Content -LiteralPath $report.FullName -Raw -Encoding utf8 | ConvertFrom-Json
        $data.Parameters.BaselineModule | Should -BeExactly $baseline
        $data.Parameters.CandidateModule | Should -BeExactly $candidate
        $data.Summary.Import.Verdict | Should -BeExactly 'inconclusive'
        (Get-Content -LiteralPath $cache -Raw -Encoding utf8) | Should -BeExactly 'malformed'
    }

    It 'uses the selected baseline as both sides of the default A/A control' {
        Invoke-QuietScriptInvokeColdStartGate @options
        $report = Get-ChildItem -LiteralPath $artifacts -Filter 'aa-*.json' -File
        $report.Count | Should -Be 1
        $data = Get-Content -LiteralPath $report.FullName -Raw -Encoding utf8 | ConvertFrom-Json
        $data.Parameters.BaselineModule | Should -BeExactly $baseline
        $data.Parameters.CandidateModule | Should -BeExactly $baseline
        @(Get-ChildItem -LiteralPath $artifacts -Filter 'ab-*.json' -File).Count | Should -Be 1
    }

    It 'rejects an A/A control with a <Verdict> phase and publishes no A/B report' -ForEach @(
        @{ Verdict = 'slower' }
        @{ Verdict = 'faster' }
        @{ Verdict = 'too-few-pairs' }
    ) {
        { Invoke-QuietScriptInvokeColdStartGate @options -Arguments @{ FixtureAaVerdict = $Verdict } } |
            Should -Throw "ColdStartNoiseFloorUnstable: A/A control is not conclusive on this machine (Import=$Verdict); fix noise before trusting any A/B result from it. See *"
        @(Get-ChildItem -LiteralPath $artifacts -Filter 'ab-*.json' -File).Count | Should -Be 0
    }

    It 'propagates a direct comparison failure and leaves no report' {
        { Invoke-QuietScriptInvokeColdStartGate @options -SkipAaControl -Arguments @{ FixtureFailure = $true } } |
            Should -Throw '*FixtureColdStartFailure*'
        @(Get-ChildItem -LiteralPath $artifacts -Filter '*.json' -File).Count | Should -Be 0
    }

    It 'identifies each rejected A/A phase separately' {
        { Invoke-QuietScriptInvokeColdStartGate @options -Arguments @{ FixtureAaVerdict = 'slower'; FixtureSecondVerdict = 'faster' } } |
            Should -Throw '*Import=slower, Second call=faster*'
    }

    It 'previews a direct comparison without creating the artifact directory' {
        Invoke-QuietScriptInvokeColdStartGate @options -SkipAaControl -WhatIf
        $artifacts | Should -Not -Exist
    }
}

Describe 'Cold-start control cache' {
    BeforeEach {
        $artifacts = [IO.Path]::Combine($TestDrive,[guid]::NewGuid().ToString('N'))
        $options = @{ BaselineModule = [IO.Path]::Combine($TestDrive,'baseline.psd1'); CandidateModule = [IO.Path]::Combine($TestDrive,'candidate.psd1'); ArtifactsDirectory = $artifacts; LogLevel = 'Off' }
        $machine = [Environment]::MachineName.ToLowerInvariant() -replace '[^a-z0-9-]', '-'
        $cache = [IO.Path]::Combine($artifacts,"aa-coldstart-100-$machine.json")
    }

    It 'reuses a fresh clean control and remeasures it when forced' {
        Invoke-QuietScriptInvokeColdStartGate @options
        $first = (Get-Item -LiteralPath $cache).LastWriteTimeUtc
        [IO.File]::SetLastWriteTimeUtc($cache,$first.AddMinutes(-5))
        Invoke-QuietScriptInvokeColdStartGate @options
        (Get-Item -LiteralPath $cache).LastWriteTimeUtc | Should -Be $first.AddMinutes(-5)
        Invoke-QuietScriptInvokeColdStartGate @options -Force
        (Get-Item -LiteralPath $cache).LastWriteTimeUtc | Should -BeGreaterThan $first.AddMinutes(-5)
    }

    It 'remeasures a control that is <Name>' -ForEach @(
        @{ Name = 'stale'; Verdict = 'inconclusive'; AgeDays = 20 }
        @{ Name = 'not clean'; Verdict = 'slower'; AgeDays = 0 }
    ) {
        $null = New-QuietTestFile $cache (@{ Summary = @{ Import = @{ Verdict = $Verdict } } } | ConvertTo-Json -Depth 4)
        [IO.File]::SetLastWriteTimeUtc($cache,[DateTime]::UtcNow.AddDays(-$AgeDays).AddMinutes(-1))
        Invoke-QuietScriptInvokeColdStartGate @options
        $data = Get-Content -LiteralPath $cache -Raw -Encoding utf8 | ConvertFrom-Json
        $data.Parameters.CandidateLabel | Should -BeExactly 'aa-control'
    }

    It 'forwards the package-size switch to both runs without changing the caller arguments' {
        $arguments = @{ Runs = 3 }
        Invoke-QuietScriptInvokeColdStartGate @options -Arguments $arguments -MeasurePackageSize -CandidateLabel 'ready to/run'
        $arguments.Contains('MeasurePackageSize') | Should -BeFalse
        (Get-Content -LiteralPath $cache -Raw -Encoding utf8 | ConvertFrom-Json).Parameters.MeasurePackageSize | Should -BeTrue
        $report = @(Get-ChildItem -LiteralPath $artifacts -Filter 'ab-coldstart-100-ready-to-run-*.json' -File)
        $report.Count | Should -Be 1
        $data = Get-Content -LiteralPath $report[0].FullName -Raw -Encoding utf8 | ConvertFrom-Json
        $data.Parameters.MeasurePackageSize | Should -BeTrue
        $data.Parameters.Runs | Should -Be 3
        $data.Parameters.CandidateLabel | Should -BeExactly 'ready to/run'
    }

    It 'logs the conclusive control and the counters' {
        $log = [IO.Path]::Combine($TestDrive,'gate-'+[guid]::NewGuid().ToString('N')+'.log')
        $options.LogLevel = 'Info'
        $null = Invoke-QuietScriptInvokeColdStartGate @options -LogPath $log 6>&1
        $text = Get-Content -LiteralPath $log -Raw -Encoding utf8
        $text | Should -Match 'Import=conclusive'
        $text | Should -Match 'aa\.measured'
    }

    It 'previews with the checkout defaults' {
        $preview = Invoke-QuietScriptInvokeColdStartGate -CandidateModule ([IO.Path]::Combine($TestDrive,'candidate.psd1')) -LogLevel Off -WhatIf
        $preview | Should -BeNullOrEmpty
    }
}
