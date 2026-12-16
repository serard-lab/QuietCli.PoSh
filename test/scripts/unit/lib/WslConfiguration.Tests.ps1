#requires -Version 7.6
BeforeAll {
    Import-Module ([IO.Path]::Combine($PSScriptRoot, '..', '..', 'support', 'TestWorkspace.psm1')) -DisableNameChecking -ErrorAction Stop
    Import-Module ([IO.Path]::Combine($PSScriptRoot, '..', '..', 'support', 'Generators.psm1')) -DisableNameChecking -ErrorAction Stop
    Import-Module ([IO.Path]::Combine($PSScriptRoot, '..', '..', 'support', 'Property.psm1')) -DisableNameChecking -ErrorAction Stop
    $null = Import-QuietTestLibrary -Name 'WslConfiguration'

    function New-WslWorkspace([hashtable]$Templates = @{}) {
        $root = [IO.Path]::Combine($TestDrive, [guid]::NewGuid().ToString('N'))
        [void][IO.Directory]::CreateDirectory([IO.Path]::Combine($root, '.wsl'))
        foreach ($name in $Templates.Keys) { $null = New-QuietTestFile -Path ([IO.Path]::Combine($root, '.wsl', $name)) -Text $Templates[$name] }
        $root
    }
    function New-ProfileDirectory {
        $directory = [IO.Path]::Combine($TestDrive, 'profile-' + [guid]::NewGuid().ToString('N'))
        [void][IO.Directory]::CreateDirectory($directory)
        $directory
    }
    function Write-RawFile([string]$Path, [string]$Text) {
        [IO.File]::WriteAllText($Path, $Text, [Text.UTF8Encoding]::new($false))
        $Path
    }
    function Get-FileNames([string]$Directory) {
        [string[]]@([IO.Directory]::GetFiles($Directory) | ForEach-Object { [IO.Path]::GetFileName($_) } | Sort-Object)
    }
    # Host output of -WhatIf cannot be redirected; a transcript records it.
    function Get-Transcript([scriptblock]$Action) {
        $transcript = [IO.Path]::Combine($TestDrive, [guid]::NewGuid().ToString('N') + '.txt')
        $null = Start-Transcript -LiteralPath $transcript
        try { $null = & $Action } finally { $null = Stop-Transcript }
        ([IO.File]::ReadAllText($transcript)) -replace '\s+', ' '
    }
    # Settings with distinct section/key pairs ignoring case, drawn from small alphabets so that names collide.
    function New-RandomSettings([Random]$Random, [int]$Max = 6) {
        $seen = [Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
        $settings = [Collections.Generic.List[object]]::new()
        for ($index = $Random.Next(0, $Max + 1); $index -gt 0; $index--) {
            $section = New-QuietRandomString -Random $Random -Alphabet 'aAbB' -MinLength 1 -MaxLength 1
            $key = New-QuietRandomString -Random $Random -Alphabet 'xXyY' -MinLength 1 -MaxLength 2
            $value = (New-QuietRandomString -Random $Random -Alphabet 'ab1 =,' -MinLength 0 -MaxLength 4).Trim()
            if ($seen.Add($section + '/' + $key)) { $settings.Add([pscustomobject]@{ Section = $section; Key = $key; Value = $value }) }
        }
        , $settings.ToArray()
    }
    # Renders settings with random spacing, comments, blank lines, line endings and final newline.
    function ConvertTo-RandomIni([Random]$Random, [object[]]$Settings) {
        $lines = [Collections.Generic.List[string]]::new()
        $section = $null
        foreach ($setting in $Settings) {
            if ($Random.Next(0, 4) -eq 0) { $lines.Add(@('', '# note', '; other', '  ')[$Random.Next(0, 4)]) }
            if ($setting.Section -cne $section -or $Random.Next(0, 6) -eq 0) { $lines.Add((' ' * $Random.Next(0, 2)) + '[' + $setting.Section + ']'); $section = $setting.Section }
            $lines.Add((' ' * $Random.Next(0, 2)) + $setting.Key + (' ' * $Random.Next(0, 2)) + '=' + (' ' * $Random.Next(0, 2)) + $setting.Value)
        }
        $newline = @("`n", "`r`n")[$Random.Next(0, 2)]
        ($lines -join $newline) + $(if ($lines.Count -and $Random.Next(0, 2)) { $newline } else { '' })
    }
}

Describe 'ConvertFrom-QuietWslIni' {
    It 'reads sections, keys and trimmed values in order, skipping blanks and comments' {
        $settings = @(ConvertFrom-QuietWslIni -Name t -Text "# head`r`n; other`n`n  [wsl2]  `n memory = 16GB `nswap=`n[boot]`noptions=a=b, c`n")
        $settings.Count | Should -Be 3
        $settings[0].Section, $settings[0].Key, $settings[0].Value | Should -Be @('wsl2', 'memory', '16GB')
        $settings[1].Section, $settings[1].Key | Should -Be @('wsl2', 'swap')
        $settings[1].Value | Should -BeExactly ''
        $settings[2].Section, $settings[2].Key, $settings[2].Value | Should -Be @('boot', 'options', 'a=b, c')
    }

    It 'reads nothing from an empty template' {
        @(ConvertFrom-QuietWslIni -Name t -Text '').Count | Should -Be 0
    }

    It 'keeps a key per section, even when the section and key names concatenate alike' {
        $settings = @(ConvertFrom-QuietWslIni -Name t -Text "[a]`nbc=1`n[ab]`nc=2`n[a]`nc=3`n")
        $settings.Count | Should -Be 3
    }

    It 'rejects <Case>' -ForEach @(
        @{ Case = 'a key before any section'; Text = "memory=1`n"; Line = 1 }
        @{ Case = 'a key set twice in another case'; Text = "[a]`nkey=1`n# c`nKEY=2`n"; Line = 4 }
        @{ Case = 'a key set twice across one repeated section'; Text = "[a]`nk=1`n[b]`n[a]`nk=2`n"; Line = 5 }
        @{ Case = 'a line without equals'; Text = "[a]`nmemory`n"; Line = 2 }
        @{ Case = 'a section name with a space'; Text = "[a b]`n"; Line = 1 }
        @{ Case = 'an empty section name'; Text = "[]`n"; Line = 1 }
        @{ Case = 'text after a header'; Text = "[a] x`n"; Line = 1 }
        @{ Case = 'a key with a space'; Text = "[a]`nmy key=1`n"; Line = 2 }
        @{ Case = 'an empty key'; Text = "[a]`n=1`n"; Line = 2 }
        @{ Case = 'a control character in a value'; Text = "[a]`nk=1`t2`n"; Line = 2 }
        @{ Case = 'a delete character in a value'; Text = "[a]`nk=1$([char]0x7F)`n"; Line = 2 }
        @{ Case = 'a lone carriage return in a value'; Text = "[a]`nk=1`r2`n"; Line = 2 }
    ) {
        { ConvertFrom-QuietWslIni -Name 'file.tpl' -Text $Text } | Should -Throw -ExpectedMessage "WslTemplateInvalid: file.tpl: line $Line"
    }

    It 'reads back every rendered settings list' {
        $null = Invoke-QuietProperty -Name 'wsl-ini-roundtrip' -Seed (Get-QuietTestSeed) -Count 200 -Generator { param($random)
            $settings = New-RandomSettings $random
            [pscustomobject]@{ Settings = $settings; Text = (ConvertTo-RandomIni $random $settings) }
        } -Property { param($case)
            $read = @(ConvertFrom-QuietWslIni -Name t -Text $case.Text)
            if ($read.Count -ne $case.Settings.Count) { return $false }
            for ($index = 0; $index -lt $read.Count; $index++) {
                $expected = $case.Settings[$index]
                if ($read[$index].Section -cne $expected.Section -or $read[$index].Key -cne $expected.Key -or $read[$index].Value -cne $expected.Value) { return $false }
            }
            $true
        }
    }

    It 'either reads arbitrary text or rejects it with a line number' {
        $null = Invoke-QuietProperty -Name 'wsl-ini-fuzz' -Seed (Get-QuietTestSeed) -Count 300 -Generator { param($random)
            New-QuietRandomString -Random $random -Alphabet ("ab=[]#; `t`r`n" + [char]0 + [char]0x7F) -MinLength 0 -MaxLength 40
        } -Property { param($text)
            try { $null = ConvertFrom-QuietWslIni -Name fuzz -Text $text; $true }
            catch { $_.Exception.Message -cmatch '\AWslTemplateInvalid: fuzz: line [1-9][0-9]*\z' }
        }
    }
}

Describe 'Get-QuietWslTemplateText' {
    It 'returns <Case>' -ForEach @(
        @{ Case = 'the whole template with its comments'; Template = "# c`n[a]`nk = v ; note`n`n# [b]`n"; Expected = "# c`n[a]`nk = v ; note`n`n# [b]`n" }
        @{ Case = 'LF for CRLF'; Template = "# c`r`n[a]`r`nk=v`r`n"; Expected = "# c`n[a]`nk=v`n" }
        @{ Case = 'a final LF when it is missing'; Template = "[a]`nk=v"; Expected = "[a]`nk=v`n" }
        @{ Case = 'an empty text for an empty template'; Template = ''; Expected = '' }
    ) {
        $path = New-QuietTestFile -Path ([IO.Path]::Combine($TestDrive, [guid]::NewGuid().ToString('N'), 'x.wsl.conf')) -Text 'placeholder'
        $null = Write-RawFile $path $Template
        Get-QuietWslTemplateText -Path $path | Should -BeExactly $Expected
    }

    It 'rejects an invalid template with its file name' {
        $path = New-QuietTestFile -Path ([IO.Path]::Combine($TestDrive, [guid]::NewGuid().ToString('N'), 'x.wsl.conf')) -Text "k=1`n"
        { Get-QuietWslTemplateText -Path $path } | Should -Throw -ExpectedMessage 'WslTemplateInvalid: x.wsl.conf: line 1'
    }

    It 'returns LF text that ends with LF and reads back the same settings' {
        $null = Invoke-QuietProperty -Name 'wsl-template-text' -Seed (Get-QuietTestSeed) -Count 100 -Generator { param($random)
            ConvertTo-RandomIni $random (New-RandomSettings $random)
        } -Property { param($text)
            $path = Write-RawFile ([IO.Path]::Combine($TestDrive, 'property.wsl.conf')) $text
            $copy = Get-QuietWslTemplateText -Path $path
            if ($copy.Contains("`r") -or ($copy.Length -and !$copy.EndsWith("`n"))) { return $false }
            $before = @(ConvertFrom-QuietWslIni -Name t -Text $text) | ForEach-Object { $_.Section + '/' + $_.Key + '=' + $_.Value }
            $after = @(ConvertFrom-QuietWslIni -Name t -Text $copy) | ForEach-Object { $_.Section + '/' + $_.Key + '=' + $_.Value }
            ($before -join "`n") -ceq ($after -join "`n")
        }
    }
}

Describe 'Get-QuietWslTemplate' {
    It 'lists the Windows template, then distributions in ordinal order, ignoring other files' {
        $root = New-WslWorkspace @{ 'wsl.conf.tpl' = ''; 'b.wsl.conf' = ''; 'B.wsl.conf.bak' = ''; 'A-1.wsl.conf' = ''; 'notes.md' = ''; 'c.WSL.conf' = '' }
        $templates = @(Get-QuietWslTemplate -WorkspaceRoot $root)
        $templates.Kind | Should -Be @('Windows', 'Distribution', 'Distribution')
        $templates.Name | Should -Be @('Windows', 'A-1', 'b')
        $templates[0].Path | Should -BeExactly ([IO.Path]::Combine($root, '.wsl', 'wsl.conf.tpl'))
        $templates[2].Path | Should -BeExactly ([IO.Path]::Combine($root, '.wsl', 'b.wsl.conf'))
    }

    It 'lists distributions alone without a Windows template' {
        @(Get-QuietWslTemplate -WorkspaceRoot (New-WslWorkspace @{ 'x.wsl.conf' = '' })).Name | Should -Be @('x')
    }

    It 'lists nothing in an empty directory' {
        @(Get-QuietWslTemplate -WorkspaceRoot (New-WslWorkspace)).Count | Should -Be 0
    }

    It 'rejects the distribution name of <File>' -ForEach @(@{ File = '.wsl.conf' }, @{ File = '-x.wsl.conf' }, @{ File = 'a b.wsl.conf' }) {
        { Get-QuietWslTemplate -WorkspaceRoot (New-WslWorkspace @{ $File = '' }) } | Should -Throw -ExpectedMessage "WslTemplateNameInvalid: $File"
    }

    It 'fails without a .wsl directory' {
        $root = [IO.Path]::Combine($TestDrive, 'no-wsl')
        { Get-QuietWslTemplate -WorkspaceRoot $root } | Should -Throw -ExpectedMessage ('WslTemplateDirectoryMissing: ' + [IO.Path]::Combine($root, '.wsl'))
    }
}

Describe 'Get-QuietWslDistributionCompletion' {
    It 'completes <Word> with <Expected>' -ForEach @(
        @{ Word = ''; Expected = @('Alpha', 'podman-dev', 'podman-machine-default') }
        @{ Word = 'podman-'; Expected = @('podman-dev', 'podman-machine-default') }
        @{ Word = 'PODMAN-D'; Expected = @('podman-dev') }
        @{ Word = 'al'; Expected = @('Alpha') }
        @{ Word = 'zz'; Expected = @() }
    ) {
        $root = New-WslWorkspace @{ 'wsl.conf.tpl' = ''; 'podman-machine-default.wsl.conf' = ''; 'podman-dev.wsl.conf' = ''; 'Alpha.wsl.conf' = ''; 'notes.md' = '' }
        @(Get-QuietWslDistributionCompletion -WorkspaceRoot $root -WordToComplete $Word) | Should -Be $Expected
    }

    It 'completes every distribution by default' {
        $root = New-WslWorkspace @{ 'a.wsl.conf' = ''; 'b.wsl.conf' = '' }
        Get-QuietWslDistributionCompletion -WorkspaceRoot $root | Should -Be @('a', 'b')
    }

    It 'returns nothing without a .wsl directory' {
        $root = [IO.Path]::Combine($TestDrive, [guid]::NewGuid().ToString('N'))
        [void][IO.Directory]::CreateDirectory($root)
        @(Get-QuietWslDistributionCompletion -WorkspaceRoot $root -WordToComplete '').Count | Should -Be 0
    }
}

Describe 'wsl.exe calls' {
    BeforeAll {
        $script:readScript = 'if [ -e "$1" ]; then exec cat -- "$1"; fi; exit 3'
        $script:writeScript = 'set -e; if [ -e "$1" ]; then [ ! -e "$2" ]; cp -p -- "$1" "$2"; fi; cat > "$1.quiet-new"; mv -f -- "$1.quiet-new" "$1"'
    }
    BeforeEach {
        $script:records = @()
        $script:result = [pscustomobject]@{ Outcome = 'Success'; ExitCode = 0 }
        Mock Invoke-CiProcess -ModuleName WslConfiguration {
            if ($env:WSL_UTF8 -cne '1') { throw 'WSL_UTF8 is not set' }
            foreach ($record in $script:records) { $null = & $OnOutput $record $State }
            $script:result
        }
    }

    It 'lists distributions with UTF-8 messages, dropping NUL, blanks and standard error' {
        $script:records = @(
            [pscustomobject]@{ Stream = 'stdout'; Text = "po`0dman" }
            [pscustomobject]@{ Stream = 'stdout'; Text = '  Ubuntu-24.04 ' }
            [pscustomobject]@{ Stream = 'stdout'; Text = "`0" }
            [pscustomobject]@{ Stream = 'stderr'; Text = 'noise' }
        )
        $names = Get-QuietWslDistribution
        $names | Should -Be @('podman', 'Ubuntu-24.04')
        Should -Invoke Invoke-CiProcess -ModuleName WslConfiguration -Times 1 -Exactly -ParameterFilter {
            $FilePath -ceq 'wsl.exe' -and ($ArgumentList -join '|') -ceq '--list|--quiet' -and $TimeoutSeconds -eq 300 -and $null -eq $InputText
        }
    }

    It 'returns an empty list without distributions' {
        @(Get-QuietWslDistribution).Count | Should -Be 0
    }

    It 'restores WSL_UTF8 to <Case>' -ForEach @(@{ Case = 'its value'; Before = 'before' }, @{ Case = 'unset'; Before = $null }) {
        $saved = $env:WSL_UTF8
        try {
            $env:WSL_UTF8 = $Before
            $null = Get-QuietWslDistribution
            $env:WSL_UTF8 | Should -Be $Before
            Mock Invoke-CiProcess -ModuleName WslConfiguration { throw 'boom' }
            { Get-QuietWslDistribution } | Should -Throw -ExpectedMessage 'boom'
            $env:WSL_UTF8 | Should -Be $Before
        } finally { $env:WSL_UTF8 = $saved }
    }

    It 'reports wsl.exe missing' {
        Mock Invoke-CiProcess -ModuleName WslConfiguration { throw [Management.Automation.CommandNotFoundException]::new('wsl.exe') }
        { Get-QuietWslDistribution } | Should -Throw -ExpectedMessage 'WslUnavailable: wsl.exe was not found.'
    }

    It 'fails a list with the exit code and the first line of standard error' {
        $script:result = [pscustomobject]@{ Outcome = 'Failed'; ExitCode = 5 }
        $script:records = @(
            [pscustomobject]@{ Stream = 'stderr'; Text = ' ' }
            [pscustomobject]@{ Stream = 'stderr'; Text = "  first`0  " }
            [pscustomobject]@{ Stream = 'stderr'; Text = 'second' }
        )
        { Get-QuietWslDistribution } | Should -Throw -ExpectedMessage 'WslListFailed: exit 5: first'
    }

    It 'reads a distribution file as root, joined with LF' {
        $script:records = @([pscustomobject]@{ Stream = 'stdout'; Text = '[boot]' }, [pscustomobject]@{ Stream = 'stdout'; Text = 'systemd=true' })
        Read-QuietWslDistributionFile -Distribution d -Path /etc/wsl.conf | Should -BeExactly "[boot]`nsystemd=true`n"
        Should -Invoke Invoke-CiProcess -ModuleName WslConfiguration -Times 1 -Exactly -ParameterFilter {
            ($ArgumentList -join '|') -ceq ('--distribution|d|--user|root|--exec|sh|-c|' + $script:readScript + '|sh|/etc/wsl.conf') -and $null -eq $InputText
        }
    }

    It 'reads an empty distribution file as empty text' {
        Read-QuietWslDistributionFile -Distribution d -Path /etc/wsl.conf | Should -BeExactly ''
    }

    It 'reads a missing distribution file as null' {
        $script:result = [pscustomobject]@{ Outcome = 'Failed'; ExitCode = 3 }
        Read-QuietWslDistributionFile -Distribution d -Path /etc/wsl.conf | Should -BeNullOrEmpty
        $null -eq (Read-QuietWslDistributionFile -Distribution d -Path /etc/wsl.conf) | Should -BeTrue
    }

    It 'fails a read with the distribution, the exit code and the error' {
        $script:result = [pscustomobject]@{ Outcome = 'Failed'; ExitCode = 1 }
        $script:records = @([pscustomobject]@{ Stream = 'stderr'; Text = 'no such distribution' })
        { Read-QuietWslDistributionFile -Distribution d -Path /etc/wsl.conf } | Should -Throw -ExpectedMessage 'WslDistributionReadFailed: d: exit 1: no such distribution'
    }

    It 'writes <Case> through standard input, as root, after a backup' -ForEach @(@{ Case = 'text'; Text = "[a]`nk=v`n" }, @{ Case = 'empty text'; Text = '' }) {
        # A parameter filter does not see the -ForEach data.
        $script:expectedText = $Text
        $output = Write-QuietWslDistributionFile -Distribution d -Path /etc/wsl.conf -Text $Text -Backup /etc/wsl.conf.bak
        $output | Should -BeNullOrEmpty
        Should -Invoke Invoke-CiProcess -ModuleName WslConfiguration -Times 1 -Exactly -ParameterFilter {
            ($ArgumentList -join '|') -ceq ('--distribution|d|--user|root|--exec|sh|-c|' + $script:writeScript + '|sh|/etc/wsl.conf|/etc/wsl.conf.bak') -and
            $null -ne $InputText -and $InputText -ceq $script:expectedText
        }
    }

    It 'fails a write with the distribution, the exit code and the error' {
        $script:result = [pscustomobject]@{ Outcome = 'Failed'; ExitCode = 2 }
        $script:records = @([pscustomobject]@{ Stream = 'stderr'; Text = 'denied' })
        { Write-QuietWslDistributionFile -Distribution d -Path /etc/wsl.conf -Text '' -Backup b } | Should -Throw -ExpectedMessage 'WslDistributionWriteFailed: d: exit 2: denied'
    }

    It 'terminates a distribution' {
        Stop-QuietWslDistribution -Distribution d | Should -BeNullOrEmpty
        Should -Invoke Invoke-CiProcess -ModuleName WslConfiguration -Times 1 -Exactly -ParameterFilter { ($ArgumentList -join '|') -ceq '--terminate|d' }
    }

    It 'fails a termination with the distribution, the exit code and the error' {
        $script:result = [pscustomobject]@{ Outcome = 'Failed'; ExitCode = 4 }
        $script:records = @([pscustomobject]@{ Stream = 'stderr'; Text = 'not found' })
        { Stop-QuietWslDistribution -Distribution d } | Should -Throw -ExpectedMessage 'WslDistributionStopFailed: d: exit 4: not found'
    }
}

Describe 'Invoke-QuietScriptSetWslConfiguration' {
    BeforeEach {
        Mock Invoke-CiProcess -ModuleName WslConfiguration { throw 'UnexpectedWslCall' }
    }

    Context 'Windows .wslconfig' {
        It 'creates the file from the whole template, comments included' {
            $root = New-WslWorkspace @{ 'wsl.conf.tpl' = "# c`n[wsl2]`nmemory=8GB`n" }
            $profileDirectory = New-ProfileDirectory
            $report = @(Invoke-QuietScriptSetWslConfiguration -WorkspaceRoot $root -Scope Windows -UserProfile $profileDirectory)
            $target = [IO.Path]::Combine($profileDirectory, '.wslconfig')
            $report.Count | Should -Be 1
            $report[0].Kind, $report[0].Name, $report[0].Target, $report[0].Outcome, $report[0].Restart | Should -Be @('Windows', 'Windows', $target, 'Created', 'wsl.exe --shutdown')
            [IO.File]::ReadAllText($target) | Should -BeExactly "# c`n[wsl2]`nmemory=8GB`n"
            [IO.File]::ReadAllBytes($target)[0] | Should -Be ([byte][char]'#') -Because 'the file has no byte order mark'
            Get-FileNames $profileDirectory | Should -Be @('.wslconfig')
        }

        It 'leaves the file intact when its sibling cannot be written' {
            $root = New-WslWorkspace @{ 'wsl.conf.tpl' = "[wsl2]`nmemory=8GB`n" }
            $profileDirectory = New-ProfileDirectory
            $target = Write-RawFile ([IO.Path]::Combine($profileDirectory, '.wslconfig')) "[wsl2]`nmemory=4GB`n"
            [void][IO.Directory]::CreateDirectory($target + '.quiet-new')
            { Invoke-QuietScriptSetWslConfiguration -WorkspaceRoot $root -Scope Windows -UserProfile $profileDirectory } | Should -Throw
            [IO.File]::ReadAllText($target) | Should -BeExactly "[wsl2]`nmemory=4GB`n"
        }

        It 'replaces the file after a backup, dropping every key the template does not set' {
            $root = New-WslWorkspace @{ 'wsl.conf.tpl' = "[wsl2]`nmemory=8GB`n" }
            $profileDirectory = New-ProfileDirectory
            $target = Write-RawFile ([IO.Path]::Combine($profileDirectory, '.wslconfig')) "[wsl2]`r`nmemory=4GB`r`nswap=0`r`n"
            $report = Invoke-QuietScriptSetWslConfiguration -WorkspaceRoot $root -Scope Windows -UserProfile $profileDirectory
            $report.Outcome | Should -BeExactly 'Updated'
            $report.Restart | Should -BeExactly 'wsl.exe --shutdown'
            [IO.File]::ReadAllText($target) | Should -BeExactly "[wsl2]`nmemory=8GB`n"
            $names = Get-FileNames $profileDirectory
            $names.Count | Should -Be 2
            $names[1] | Should -Match '\A\.wslconfig\.\d{8}T\d{6}Z\.bak\z'
            [IO.File]::ReadAllText([IO.Path]::Combine($profileDirectory, $names[1])) | Should -BeExactly "[wsl2]`r`nmemory=4GB`r`nswap=0`r`n"
        }

        It 'leaves an unchanged file alone' {
            $root = New-WslWorkspace @{ 'wsl.conf.tpl' = "[wsl2]`nmemory=8GB`n" }
            $profileDirectory = New-ProfileDirectory
            $null = Write-RawFile ([IO.Path]::Combine($profileDirectory, '.wslconfig')) "[wsl2]`nmemory=8GB`n"
            $report = Invoke-QuietScriptSetWslConfiguration -WorkspaceRoot $root -Scope Windows -UserProfile $profileDirectory
            $report.Outcome | Should -BeExactly 'Unchanged'
            $report.Restart | Should -BeNullOrEmpty
            Get-FileNames $profileDirectory | Should -Be @('.wslconfig')
        }

        It 'never replaces an existing backup' {
            $root = New-WslWorkspace @{ 'wsl.conf.tpl' = "[wsl2]`nmemory=8GB`n" }
            $profileDirectory = New-ProfileDirectory
            $target = Write-RawFile ([IO.Path]::Combine($profileDirectory, '.wslconfig')) "[wsl2]`nmemory=4GB`n"
            # Every second of the next minutes already has a backup.
            $now = [DateTime]::UtcNow
            for ($second = -5; $second -le 120; $second++) { $null = Write-RawFile ($target + '.' + $now.AddSeconds($second).ToString('yyyyMMdd\THHmmss\Z', [Globalization.CultureInfo]::InvariantCulture) + '.bak') 'old backup' }
            { Invoke-QuietScriptSetWslConfiguration -WorkspaceRoot $root -Scope Windows -UserProfile $profileDirectory } | Should -Throw
            [IO.File]::ReadAllText($target) | Should -BeExactly "[wsl2]`nmemory=4GB`n"
        }

        It 'previews a <Case> without writing' -ForEach @(
            @{ Case = 'replacement'; Existing = "[wsl2]`nmemory=4GB`n"; Operation = 'Replace with {0} after a backup to {1}.*.bak' }
            @{ Case = 'creation'; Existing = $null; Operation = 'Create from {0}' }
        ) {
            $root = New-WslWorkspace @{ 'wsl.conf.tpl' = "[wsl2]`nmemory=8GB`n" }
            $template = [IO.Path]::Combine($root, '.wsl', 'wsl.conf.tpl')
            $profileDirectory = New-ProfileDirectory
            $target = [IO.Path]::Combine($profileDirectory, '.wslconfig')
            if ($null -ne $Existing) { $null = Write-RawFile $target $Existing }
            $previewReport = [Collections.Generic.List[object]]::new()
            $transcript = Get-Transcript { foreach ($row in Invoke-QuietScriptSetWslConfiguration -WorkspaceRoot $root -Scope Windows -UserProfile $profileDirectory -WhatIf) { $previewReport.Add($row) } }
            $transcript | Should -BeLike ('*What if: Performing the operation "' + ($Operation -f $template, $target) + '" on target "' + $target + '"*')
            $previewReport.Count | Should -Be 0
            if ($null -eq $Existing) { Get-FileNames $profileDirectory | Should -Be @() } else { Get-FileNames $profileDirectory | Should -Be @('.wslconfig'); [IO.File]::ReadAllText($target) | Should -BeExactly $Existing }
        }

        It 'requires the Windows template for the Windows scope' {
            { Invoke-QuietScriptSetWslConfiguration -WorkspaceRoot (New-WslWorkspace) -Scope Windows -UserProfile (New-ProfileDirectory) } | Should -Throw -ExpectedMessage 'WslTemplateMissing: wsl.conf.tpl'
        }

        It 'names an invalid template' {
            $root = New-WslWorkspace @{ 'wsl.conf.tpl' = "memory=8GB`n" }
            { Invoke-QuietScriptSetWslConfiguration -WorkspaceRoot $root -Scope Windows -UserProfile (New-ProfileDirectory) } | Should -Throw -ExpectedMessage 'WslTemplateInvalid: wsl.conf.tpl: line 1'
        }

        It 'reads .wslconfig from the user profile by default' {
            $template = New-QuietTestFile -Path ([IO.Path]::Combine($TestDrive, 'default', 'wsl.conf.tpl')) -Text "[wsl2]`nmemory=8GB`n"
            Mock Get-QuietWslTemplate -ModuleName WslConfiguration { [pscustomobject]@{ Kind = 'Windows'; Name = 'Windows'; Path = $template } }.GetNewClosure()
            Mock Read-QuietWslWindowsFile -ModuleName WslConfiguration { "[wsl2]`nmemory=8GB`n" }
            $expected = [IO.Path]::Combine([Environment]::GetFolderPath('UserProfile'), '.wslconfig')
            $report = Invoke-QuietScriptSetWslConfiguration -WorkspaceRoot $TestDrive -Scope Windows
            $report.Target | Should -BeExactly $expected
            $report.Outcome | Should -BeExactly 'Unchanged'
            Should -Invoke Read-QuietWslWindowsFile -ModuleName WslConfiguration -Times 1 -Exactly -ParameterFilter { $Path -ceq $expected }
        }
    }

    Context 'scopes' {
        It 'reads the templates of this checkout by default' {
            Mock Get-QuietWslTemplate -ModuleName WslConfiguration { }
            @(Invoke-QuietScriptSetWslConfiguration).Count | Should -Be 0
            $expected = [IO.Path]::GetDirectoryName((Get-QuietTestScriptsRoot))
            Should -Invoke Get-QuietWslTemplate -ModuleName WslConfiguration -Times 1 -Exactly -ParameterFilter { $WorkspaceRoot -ceq $expected }
        }

        It 'does nothing for All without templates, without calling wsl.exe' {
            @(Invoke-QuietScriptSetWslConfiguration -WorkspaceRoot (New-WslWorkspace) -UserProfile (New-ProfileDirectory)).Count | Should -Be 0
        }

        It 'leaves .wslconfig alone for the Distributions scope' {
            $profileDirectory = New-ProfileDirectory
            @(Invoke-QuietScriptSetWslConfiguration -WorkspaceRoot (New-WslWorkspace @{ 'wsl.conf.tpl' = "[wsl2]`nmemory=8GB`n" }) -Scope Distributions -UserProfile $profileDirectory).Count | Should -Be 0
            Get-FileNames $profileDirectory | Should -Be @()
        }

        It 'rejects a scope in another case' {
            { Invoke-QuietScriptSetWslConfiguration -WorkspaceRoot (New-WslWorkspace) -Scope windows } | Should -Throw
        }
    }

    Context 'distributions' {
        BeforeEach {
            Mock Get-QuietWslDistribution -ModuleName WslConfiguration { [string[]]@('a', 'c') }
            Mock Read-QuietWslDistributionFile -ModuleName WslConfiguration {
                switch ($Distribution) { 'a' { "[boot]`nsystemd=false`n" } 'c' { $null } default { throw "unexpected read: $Distribution" } }
            }
            Mock Write-QuietWslDistributionFile -ModuleName WslConfiguration { }
            $script:root = New-WslWorkspace @{ 'wsl.conf.tpl' = "[wsl2]`nmemory=8GB`n"; 'a.wsl.conf' = "[boot]`nsystemd=true`n"; 'b.wsl.conf' = "[boot]`nsystemd=true`n"; 'c.wsl.conf' = "[boot]`nsystemd=true`n" }
            $script:profileDirectory = New-ProfileDirectory
        }

        It 'updates, creates and reports missing distributions after the Windows file' {
            $report = @(Invoke-QuietScriptSetWslConfiguration -WorkspaceRoot $root -UserProfile $profileDirectory)
            $report.Name | Should -Be @('Windows', 'a', 'b', 'c')
            $report.Outcome | Should -Be @('Created', 'Updated', 'Missing', 'Created')
            $report[1].Target, $report[1].Kind, $report[1].Restart | Should -Be @('a:/etc/wsl.conf', 'Distribution', 'wsl.exe --terminate a')
            $report[2].Target | Should -BeExactly 'b:/etc/wsl.conf'
            $report[2].Restart | Should -BeNullOrEmpty
            $report[3].Restart | Should -BeExactly 'wsl.exe --terminate c'
            Should -Invoke Read-QuietWslDistributionFile -ModuleName WslConfiguration -Times 2 -Exactly -ParameterFilter { $Path -ceq '/etc/wsl.conf' }
            Should -Invoke Write-QuietWslDistributionFile -ModuleName WslConfiguration -Times 1 -Exactly -ParameterFilter {
                $Distribution -ceq 'a' -and $Path -ceq '/etc/wsl.conf' -and $Text -ceq "[boot]`nsystemd=true`n" -and $Backup -cmatch '\A/etc/wsl\.conf\.\d{8}T\d{6}Z\.bak\z'
            }
            Should -Invoke Write-QuietWslDistributionFile -ModuleName WslConfiguration -Times 1 -Exactly -ParameterFilter { $Distribution -ceq 'c' -and $Text -ceq "[boot]`nsystemd=true`n" }
            Should -Invoke Write-QuietWslDistributionFile -ModuleName WslConfiguration -Times 2 -Exactly
        }

        It 'leaves an unchanged distribution alone' {
            Mock Read-QuietWslDistributionFile -ModuleName WslConfiguration { "[boot]`nsystemd=true`n" }
            $report = @(Invoke-QuietScriptSetWslConfiguration -WorkspaceRoot $root -Scope Distributions -Distribution a)
            $report.Outcome | Should -Be @('Unchanged')
            $report[0].Restart | Should -BeNullOrEmpty
            Should -Invoke Write-QuietWslDistributionFile -ModuleName WslConfiguration -Times 0 -Exactly
        }

        It 'copies the whole template, comments included, in LF, and drops every other line' {
            Mock Read-QuietWslDistributionFile -ModuleName WslConfiguration { "[boot]`nsystemd=true`ncommand=x`n[network]`nhostname=h`n" }
            $null = Write-RawFile ([IO.Path]::Combine($root, '.wsl', 'a.wsl.conf')) "# note`r`n[boot]`r`nsystemd=true`r`n`r`n# [gpu]`r`n# enabled=false"
            $report = @(Invoke-QuietScriptSetWslConfiguration -WorkspaceRoot $root -Scope Distributions -Distribution a)
            $report.Outcome | Should -Be @('Updated')
            Should -Invoke Write-QuietWslDistributionFile -ModuleName WslConfiguration -Times 1 -Exactly -ParameterFilter { $Text -ceq "# note`n[boot]`nsystemd=true`n`n# [gpu]`n# enabled=false`n" }
        }

        It 'leaves a distribution holding the template with its comments alone' {
            Mock Read-QuietWslDistributionFile -ModuleName WslConfiguration { "# note`n[boot]`nsystemd=true`n" }
            $null = Write-RawFile ([IO.Path]::Combine($root, '.wsl', 'a.wsl.conf')) "# note`r`n[boot]`r`nsystemd=true`r`n"
            $report = @(Invoke-QuietScriptSetWslConfiguration -WorkspaceRoot $root -Scope Distributions -Distribution a)
            $report.Outcome | Should -Be @('Unchanged')
            Should -Invoke Write-QuietWslDistributionFile -ModuleName WslConfiguration -Times 0 -Exactly
        }

        It 'copies an empty template as an empty file' {
            $null = Write-RawFile ([IO.Path]::Combine($root, '.wsl', 'a.wsl.conf')) ''
            $report = @(Invoke-QuietScriptSetWslConfiguration -WorkspaceRoot $root -Scope Distributions -Distribution a)
            $report.Outcome | Should -Be @('Updated')
            Should -Invoke Write-QuietWslDistributionFile -ModuleName WslConfiguration -Times 1 -Exactly -ParameterFilter { $Text -ceq '' }
        }

        It 'rejects an invalid distribution template before reading the distribution' {
            $null = Write-RawFile ([IO.Path]::Combine($root, '.wsl', 'a.wsl.conf')) "systemd=true`n"
            { Invoke-QuietScriptSetWslConfiguration -WorkspaceRoot $root -Scope Distributions -Distribution a } | Should -Throw -ExpectedMessage 'WslTemplateInvalid: a.wsl.conf: line 1'
            Should -Invoke Read-QuietWslDistributionFile -ModuleName WslConfiguration -Times 0 -Exactly
            Should -Invoke Write-QuietWslDistributionFile -ModuleName WslConfiguration -Times 0 -Exactly
        }

        It 'previews a distribution without writing' {
            $template = [IO.Path]::Combine($root, '.wsl', 'a.wsl.conf')
            $transcript = Get-Transcript { Invoke-QuietScriptSetWslConfiguration -WorkspaceRoot $root -Scope Distributions -Distribution a -WhatIf }
            $transcript | Should -BeLike ('*What if: Performing the operation "Replace with ' + $template + ' after a backup to /etc/wsl.conf.*.bak" on target "a:/etc/wsl.conf"*')
            Should -Invoke Write-QuietWslDistributionFile -ModuleName WslConfiguration -Times 0 -Exactly
        }

        It 'handles only the named distributions' {
            $report = @(Invoke-QuietScriptSetWslConfiguration -WorkspaceRoot $root -Scope Distributions -Distribution c, a)
            $report.Name | Should -Be @('a', 'c')
        }

        It 'fails for a named distribution that is not registered' {
            { Invoke-QuietScriptSetWslConfiguration -WorkspaceRoot $root -Scope Distributions -Distribution b } | Should -Throw -ExpectedMessage 'WslDistributionMissing: b'
            Should -Invoke Write-QuietWslDistributionFile -ModuleName WslConfiguration -Times 0 -Exactly
        }

        It 'fails for a named distribution without template' {
            { Invoke-QuietScriptSetWslConfiguration -WorkspaceRoot $root -Scope Distributions -Distribution a, z } | Should -Throw -ExpectedMessage 'WslTemplateMissing: z.wsl.conf'
            Should -Invoke Get-QuietWslDistribution -ModuleName WslConfiguration -Times 0 -Exactly
        }

        It 'lists no distribution without distribution templates' {
            $report = @(Invoke-QuietScriptSetWslConfiguration -WorkspaceRoot (New-WslWorkspace @{ 'wsl.conf.tpl' = "[wsl2]`nmemory=8GB`n" }) -UserProfile $profileDirectory)
            $report.Name | Should -Be @('Windows')
            Should -Invoke Get-QuietWslDistribution -ModuleName WslConfiguration -Times 0 -Exactly
        }

        It 'leaves distributions alone for the Windows scope' {
            $report = @(Invoke-QuietScriptSetWslConfiguration -WorkspaceRoot $root -Scope Windows -UserProfile $profileDirectory)
            $report.Name | Should -Be @('Windows')
            Should -Invoke Get-QuietWslDistribution -ModuleName WslConfiguration -Times 0 -Exactly
        }
    }
}
