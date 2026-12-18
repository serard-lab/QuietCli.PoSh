#requires -Version 7.6
BeforeAll {
    Import-Module ([IO.Path]::Combine($PSScriptRoot, '..', '..', 'support', 'TestWorkspace.psm1')) -DisableNameChecking -ErrorAction Stop
    $script:module = Import-QuietTestLibrary -Name 'WorkspaceJson'
    # The mutation worker loads its own WorkspaceJson too, so Mock -ModuleName would be ambiguous: the double replaces the retry
    # adapter inside the imported module itself, counts its calls and is restored after the test.
    # The double and the counted call both run inside this imported instance. The global name Write-WorkspaceJson can
    # designate another one (a support module defines its own, other files mock it in their libraries), and Get-Command
    # -CommandType Function ignores the aliases the call resolves first: a double put elsewhere would count nothing.
    $script:countWaits = { & $script:module { $script:waits = 0; $script:realWait = ${function:script:Wait-QuietWorkspaceJsonRetry}; ${function:script:Wait-QuietWorkspaceJsonRetry} = { $script:waits++ } } }
    $script:restoreWaits = { & $script:module { ${function:script:Wait-QuietWorkspaceJsonRetry} = $script:realWait; $script:waits } }
    $script:writeCounted = { param([string]$Path, $Value) & $script:module { param($Path, $Value) Write-WorkspaceJson -Path $Path -Value $Value } $Path $Value }
    $script:read = { param([string]$Path) [IO.File]::ReadAllBytes($Path) }
    $script:leftovers = { param([string]$Directory) @([IO.Directory]::GetFiles($Directory, '*.tmp')) }
}

Describe 'Write-WorkspaceJson' {
    BeforeEach {
        $script:directory = [IO.Path]::Combine($TestDrive, [guid]::NewGuid().ToString('N'))
    }

    It 'creates missing directories and writes BOM-free UTF-8 JSON with LF line endings' {
        $path = [IO.Path]::Combine($directory, 'a', 'b', 'state.json')
        Write-WorkspaceJson -Path $path -Value ([ordered]@{ Name = 'é'; Items = @(1, 2) })
        $bytes = & $script:read $path
        $bytes[0] | Should -Be ([byte][char]'{')
        $bytes | Should -Not -Contain ([byte]13)
        $text = [Text.UTF8Encoding]::new($false, $true).GetString($bytes)
        $text | Should -BeExactly ("{`n  ""Name"": ""é"",`n  ""Items"": [`n    1,`n    2`n  ]`n}")
        & $script:leftovers ([IO.Path]::GetDirectoryName($path)) | Should -HaveCount 0
    }

    It 'escapes carriage returns inside values, so the file keeps LF and the values read back unchanged' {
        $path = [IO.Path]::Combine($directory, 'state.json')
        $value = "é漢 1`r`nvalue`rnext"
        & $script:writeCounted $path @{ Value = $value; Empty = ''; Items = @(1, 2) }
        $bytes = & $script:read $path
        $bytes | Should -Not -Contain ([byte]13)
        $read = [Text.UTF8Encoding]::new($false, $true).GetString($bytes) | ConvertFrom-Json
        $read.Value | Should -BeExactly $value
        $read.Empty | Should -BeExactly ''
        @($read.Items) | Should -Be @(1, 2)
    }

    It 'writes through one temporary sibling named <file>.<32 hex>.tmp' {
        [void][IO.Directory]::CreateDirectory($directory)
        $path = [IO.Path]::Combine($directory, 'state.json')
        $watcher = [IO.FileSystemWatcher]::new($directory)
        $source = 'workspace-json-' + [guid]::NewGuid().ToString('N')
        $null = Register-ObjectEvent -InputObject $watcher -EventName Created -SourceIdentifier $source
        $watcher.EnableRaisingEvents = $true
        $created = [Collections.Generic.List[string]]::new()
        try {
            Write-WorkspaceJson -Path $path -Value 1
            while ($raised = Wait-Event -SourceIdentifier $source -Timeout 2) { $created.Add($raised.SourceEventArgs.Name); Remove-Event -EventIdentifier $raised.EventIdentifier }
        } finally { Unregister-Event -SourceIdentifier $source; $watcher.Dispose() }
        @($created | Where-Object { $_ -cne 'state.json' }) | Should -HaveCount 1
        @($created | Where-Object { $_ -cne 'state.json' })[0] | Should -MatchExactly '\Astate\.json\.[0-9a-f]{32}\.tmp\z'
        @([IO.Directory]::GetFiles($directory) | ForEach-Object { [IO.Path]::GetFileName($_) }) | Should -Be @('state.json')
    }

    It 'resolves a relative path against the current location' {
        [void][IO.Directory]::CreateDirectory($directory)
        Push-Location -LiteralPath $directory
        try { Write-WorkspaceJson -Path 'relative.json' -Value 1 } finally { Pop-Location }
        [IO.File]::ReadAllText([IO.Path]::Combine($directory, 'relative.json')) | Should -BeExactly '1'
    }

    It 'keeps 32 levels of nesting' {
        $value = 'leaf'
        foreach ($level in 1..31) { $value = @{ N = $value } }
        $path = [IO.Path]::Combine($directory, 'deep.json')
        Write-WorkspaceJson -Path $path -Value $value
        $read = [IO.File]::ReadAllText($path) | ConvertFrom-Json -AsHashtable -Depth 64
        foreach ($level in 1..31) { $read = $read.N }
        $read | Should -BeExactly 'leaf'
    }

    It 'replaces an existing file in one move' {
        $path = [IO.Path]::Combine($directory, 'state.json')
        Write-WorkspaceJson -Path $path -Value @{ A = 1 }
        Write-WorkspaceJson -Path $path -Value 'second'
        [IO.File]::ReadAllText($path) | Should -BeExactly '"second"'
        & $script:leftovers $directory | Should -HaveCount 0
    }

    It 'refuses a parent path that is a file, and leaves that file intact' {
        [void][IO.Directory]::CreateDirectory($directory)
        $blocked = [IO.Path]::Combine($directory, 'blocked')
        [IO.File]::WriteAllText($blocked, 'preserve', [Text.UTF8Encoding]::new($false))
        { Write-WorkspaceJson -Path ([IO.Path]::Combine($blocked, 'nested', 'state.json')) -Value 1 } | Should -Throw
        [IO.File]::ReadAllText($blocked) | Should -BeExactly 'preserve'
        & $script:leftovers $directory | Should -HaveCount 0
    }

    It 'returns nothing to the pipeline, on creation and on replacement' {
        $path = [IO.Path]::Combine($directory, 'é漢', 'state.json')
        @(Write-WorkspaceJson -Path $path -Value @{ Message = "é漢`nsecond line" }) | Should -HaveCount 0
        @(Write-WorkspaceJson -Path $path -Value @{ Message = 'é漢' }) | Should -HaveCount 0
        ([IO.File]::ReadAllText($path) | ConvertFrom-Json).Message | Should -BeExactly 'é漢'
    }

    It 'removes its temporary file when the destination cannot be replaced' {
        $path = [IO.Path]::Combine($directory, 'state.json')
        [void][IO.Directory]::CreateDirectory($path)
        { Write-WorkspaceJson -Path $path -Value 1 } | Should -Throw
        & $script:leftovers $directory | Should -HaveCount 0
        [IO.Directory]::Exists($path) | Should -BeTrue
    }

    It 'retries on Windows while the destination is <Case>, then replaces it' -Skip:(!$IsWindows) -ForEach @(
        @{ Case = 'opened without sharing'; ReadOnly = $false; Holder = { param($p, $ready) $h = [IO.File]::Open($p, 'Open', 'Read', 'None'); $ready.Set(); Start-Sleep -Milliseconds 40; $h.Dispose() } }
        @{ Case = 'read-only'; ReadOnly = $true; Holder = { param($p, $ready) $ready.Set(); Start-Sleep -Milliseconds 40; [IO.File]::SetAttributes($p, [IO.FileAttributes]::Normal) } }
    ) {
        $path = [IO.Path]::Combine($directory, 'state.json')
        Write-WorkspaceJson -Path $path -Value 'first'
        if ($ReadOnly) { [IO.File]::SetAttributes($path, [IO.FileAttributes]::ReadOnly) }
        # Another runspace holds the destination and releases it after 40 ms, well inside the five 20 ms retries.
        $ready = [Threading.ManualResetEventSlim]::new($false)
        $runner = [powershell]::Create()
        try {
            $async = $runner.AddScript($Holder).AddArgument($path).AddArgument($ready).BeginInvoke()
            $ready.Wait(10000) | Should -BeTrue
            Write-WorkspaceJson -Path $path -Value 'second'
            $null = $runner.EndInvoke($async)
        } finally { $runner.Dispose(); $ready.Dispose(); [IO.File]::SetAttributes($path, [IO.FileAttributes]::Normal) }
        [IO.File]::ReadAllText($path) | Should -BeExactly '"second"'
        & $script:leftovers $directory | Should -HaveCount 0
    }

    It 'gives up on Windows after its retries when the destination stays locked' -Skip:(!$IsWindows) {
        $path = [IO.Path]::Combine($directory, 'state.json')
        Write-WorkspaceJson -Path $path -Value 'first'
        $handle = [IO.File]::Open($path, 'Open', 'Read', 'None')
        $clock = [Diagnostics.Stopwatch]::StartNew()
        try { { Write-WorkspaceJson -Path $path -Value 'second' } | Should -Throw } finally { $handle.Dispose() }
        # Five real waits of 20 ms separate the six attempts.
        $clock.ElapsedMilliseconds | Should -BeGreaterOrEqual 90
        & $script:countWaits
        $handle = [IO.File]::Open($path, 'Open', 'Read', 'None')
        try { { & $script:writeCounted $path 'third' } | Should -Throw } finally { $handle.Dispose(); $waits = & $script:restoreWaits }
        $waits | Should -Be 5
        [IO.File]::ReadAllText($path) | Should -BeExactly '"first"'
        & $script:leftovers $directory | Should -HaveCount 0
    }

    It 'does not retry when the destination does not exist yet' -Skip:(!$IsWindows) {
        # A missing parent is recreated, so an absent destination can only fail for another reason: a directory in its place.
        $path = [IO.Path]::Combine($directory, 'state.json')
        [void][IO.Directory]::CreateDirectory($path)
        & $script:countWaits
        try { { & $script:writeCounted $path 1 } | Should -Throw } finally { $waits = & $script:restoreWaits }
        # Counted rather than timed: a busy machine can take longer than one wait without any retry.
        $waits | Should -Be 0
    }
}
