#requires -Version 7.6
BeforeAll {
    Import-Module ([IO.Path]::Combine($PSScriptRoot, '..', '..', 'support', 'TestWorkspace.psm1')) -DisableNameChecking -ErrorAction Stop
    $null = Import-QuietTestLibrary -Name 'Watch-Tests'
    $library = (Get-Module 'Watch-Tests').Path
    # The monitor writes straight to the console and loops while the console is interactive. A child pwsh with
    # redirected output takes the non-interactive path: one 110x20 frame per call, then return.
    function New-WatchRun {
        param([string]$Name, [object]$Status, [string]$Stdout, [string]$Stderr)
        $directory = [IO.Path]::Combine($TestDrive, $Name)
        $null = New-Item -ItemType Directory -Path $directory
        if ($Status -is [string]) { [IO.File]::WriteAllText([IO.Path]::Combine($directory, 'status.json'), $Status) }
        elseif ($null -ne $Status) { [IO.File]::WriteAllText([IO.Path]::Combine($directory, 'status.json'), ($Status | ConvertTo-Json -Depth 6)) }
        if ($null -ne $Stdout) { [IO.File]::WriteAllText([IO.Path]::Combine($directory, 'worker.stdout.log'), $Stdout) }
        if ($null -ne $Stderr) { [IO.File]::WriteAllText([IO.Path]::Combine($directory, 'worker.stderr.log'), $Stderr) }
        $directory
    }
    $started = '2026-12-12T10:00:00.0000000+00:00'
    $finished = '2026-12-12T10:01:05.0000000+00:00'
    $script:dirs = [ordered]@{
        Missing = New-WatchRun 'missing' $null
        Malformed = New-WatchRun 'malformed' '{ not json'
        Single = New-WatchRun 'single' ([ordered]@{
                Project = 'FrenchExDev2.QuietCli.Core.Tests.PoSh'; Task = 'Tests Core'; Workspace = 'C:/ws'; ProjectDirectory = 'C:/ws/core'
                Platform = 'win-x64'; State = 'Running'; StartedUtc = $started; FinishedUtc = $finished; ProcessId = 4242
                Passed = 3; Failed = $null; Case = 'case-one'; Error = "`e[31mred`e[0m"
            }) (((1..10) | ForEach-Object { "out-$_" }) -join "`n") "err-1`nerr-2`npartial"
        Runs = New-WatchRun 'runs' ([ordered]@{
                Project = 'P'; Task = 'T'; Workspace = 'W'; ProjectDirectory = 'D'; Platform = 'linux'; State = 'Success'
                StartedUtc = $started; FinishedUtc = $finished; ContainerId = 'abc123'; Passed = 1; Failed = 0; Case = 'c'
                Runs = @(
                    [ordered]@{ Platform = 'linux-x64'; State = 'Success'; StartedUtc = $started; FinishedUtc = $finished; Identity = 'job-1' }
                    [ordered]@{ Platform = 'linux-arm64'; State = 'Pending'; StartedUtc = $null; Identity = 'job-2' }
                )
            })
        Container = New-WatchRun 'container' ([ordered]@{
                Project = 'P'; Task = 'T'; Workspace = 'W'; ProjectDirectory = 'D'; Platform = 'linux-musl-x64'; State = 'Failed'
                StartedUtc = $started; FinishedUtc = $finished; ContainerId = 'c0ffee'; ProcessId = 1; Passed = $null; Failed = 2
                Case = ('x' * 200); Runs = @()
            })
        Wide = New-WatchRun 'wide' ([ordered]@{
                Project = 'P'; Task = 'T'; Workspace = ('漢' * 60); ProjectDirectory = ('e' + [char]0x301) * 3; Platform = 'p'; State = 'Running'
                StartedUtc = $started; FinishedUtc = $finished; ProcessId = 7; Passed = 0; Failed = 0; Case = "two`nlines"
            })
    }
    $driver = [IO.Path]::Combine($TestDrive, 'drive-watch.ps1')
    [IO.File]::WriteAllText($driver, @'
param([string]$Library, [string]$Directories)
[Console]::OutputEncoding = [Text.UTF8Encoding]::new($false)
Import-Module $Library -DisableNameChecking -ErrorAction Stop
foreach ($directory in $Directories.Split('|')) {
    [Console]::WriteLine('=== ' + [IO.Path]::GetFileName($directory))
    Invoke-QuietScriptWatchTests -RunDirectory $directory
}
[Console]::WriteLine('=== end')
'@)
    $start = [Diagnostics.ProcessStartInfo]::new([IO.Path]::Combine($PSHOME, $(if ($IsWindows) { 'pwsh.exe' } else { 'pwsh' })))
    foreach ($argument in @('-NoProfile', '-NonInteractive', '-File', $driver, '-Library', $library, '-Directories', ($dirs.Values -join '|'))) { $start.ArgumentList.Add($argument) }
    $start.RedirectStandardOutput = $true; $start.RedirectStandardError = $true; $start.UseShellExecute = $false
    $start.StandardOutputEncoding = [Text.UTF8Encoding]::new($false)
    $process = [Diagnostics.Process]::Start($start)
    $errorTask = $process.StandardError.ReadToEndAsync()
    $text = $process.StandardOutput.ReadToEnd()
    if (!$process.WaitForExit(60000)) { $process.Kill($true); throw 'WatchDriverTimeout' }
    $script:driverError = $errorTask.GetAwaiter().GetResult()
    $script:frames = @{}
    $current = $null
    foreach ($line in ($text -split '\r?\n')) {
        if ($line -cmatch '\A=== (?<name>\S+)\z') { $current = $Matches.name; $frames[$current] = [Collections.Generic.List[string]]::new(); continue }
        if ($null -ne $current) { $frames[$current].Add($line) }
    }
    function Get-Frame([string]$Name) { @($frames[$Name] | Where-Object { $_ -ne '' }) }
    # A line longer than the frame (a deep TestDrive path) is clipped to one column less, followed by an ellipsis.
    function Format-Padded([string]$Text, [int]$Width = 110) { if ($Text.Length -gt $Width) { $Text.Substring(0, $Width - 1) + '…' } else { $Text + (' ' * ($Width - $Text.Length)) } }
    function Format-Row([string[]]$Cells, [switch]$Data) {
        $widths = @(50, 12, 10, 12, 8, 8)
        $formatted = for ($i = 0; $i -lt 6; $i++) { if ($Data -and $i -ge 2) { $Cells[$i].PadLeft($widths[$i]) } else { $Cells[$i].PadRight($widths[$i]) } }
        Format-Padded ('|' + ($formatted -join '|') + '|')
    }
}

Describe 'Invoke-QuietScriptWatchTests' {
    It 'renders every scenario without error' {
        $driverError | Should -BeNullOrEmpty
        $frames.Keys | Sort-Object | Should -BeExactly @('container', 'end', 'malformed', 'missing', 'runs', 'single', 'wide')
    }

    It 'renders nothing until a readable status exists' {
        Get-Frame 'missing' | Should -BeNullOrEmpty
        Get-Frame 'malformed' | Should -BeNullOrEmpty
    }

    It 'renders a single run with its identity, counts, error and report activity' {
        $frame = Get-Frame 'single'
        $border = '─' * 50 + '┬' + '─' * 12 + '┬' + '─' * 10 + '┬' + '─' * 12 + '┬' + '─' * 8 + '┬' + '─' * 8
        $frame[0..10] | Should -BeExactly @(
            Format-Padded 'Projet : FrenchExDev2.QuietCli.Core.Tests.PoSh | Tâche : Tests Core'
            Format-Padded 'C:/ws'
            Format-Padded 'C:/ws/core'
            Format-Padded ('┌' + $border + '┐')
            Format-Row @('Platform', 'State', 'Duration', 'Process', 'Passed', 'Failed')
            Format-Row @('win-x64', 'Running', '1m5s', '4242', '3', '-') -Data
            Format-Padded ('└' + $border.Replace('┬', '┴') + '┘')
            Format-Padded 'case-one'
            Format-Padded "Rapport : $($dirs.Single)"
            ("`e[31mred`e[0m" + ' ' * 107)
            Format-Padded 'Report activity | bytes=79 | lines=11 (not test counts)'
        )
    }

    It 'fills the remaining height with the tail of each worker log and its pending line' {
        $frame = Get-Frame 'single'
        $frame.Count | Should -Be 19
        $frame[11..18] | Should -BeExactly @(
            (6..10 | ForEach-Object { Format-Padded "out-$_" })
            Format-Padded 'err-1'
            Format-Padded 'err-2'
            Format-Padded 'partial'
        )
    }

    It 'lists the jobs of a multi-run status' {
        $frame = Get-Frame 'runs'
        $frame[4..7] | Should -BeExactly @(
            Format-Row @('Platform', 'State', 'Duration', 'Job', 'Passed', 'Failed')
            Format-Row @('linux-x64', 'Success', '1m5s', 'job-1', '-', '-') -Data
            Format-Row @('linux-arm64', 'Pending', '-', 'job-2', '-', '-') -Data
            Format-Padded ('└' + ('─' * 50) + '┴' + ('─' * 12) + '┴' + ('─' * 10) + '┴' + ('─' * 12) + '┴' + ('─' * 8) + '┴' + ('─' * 8) + '┘')
        )
        $frame[10] | Should -BeExactly (Format-Padded 'Report activity | bytes=0 | lines=0 (not test counts)')
        $frame.Count | Should -Be 11
    }

    It 'identifies a container run and clips an overlong case' {
        $frame = Get-Frame 'container'
        $frame[5] | Should -BeExactly (Format-Row @('linux-musl-x64', 'Failed', '1m5s', 'c0ffee', '-', '2') -Data)
        $frame[7] | Should -BeExactly (('x' * 109) + '…')
    }

    It 'measures wide characters and combining marks and flattens line breaks' {
        $frame = Get-Frame 'wide'
        $frame[1] | Should -BeExactly (('漢' * 54) + '…' + ' ')
        $frame[2] | Should -BeExactly ((('e' + [char]0x301) * 3) + (' ' * 107))
        $frame[7] | Should -BeExactly (Format-Padded 'two lines')
    }
}
