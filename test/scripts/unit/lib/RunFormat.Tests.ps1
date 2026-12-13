#requires -Version 7.6
BeforeAll {
    Import-Module ([IO.Path]::Combine($PSScriptRoot,'..','..','support','TestWorkspace.psm1')) -DisableNameChecking -ErrorAction Stop
    Import-Module ([IO.Path]::Combine($PSScriptRoot,'..','..','support','Generators.psm1')) -DisableNameChecking -ErrorAction Stop
    Import-Module ([IO.Path]::Combine($PSScriptRoot,'..','..','support','Property.psm1')) -DisableNameChecking -ErrorAction Stop
    $null=Import-QuietTestLibrary -Name 'RunFormat'
}

Describe 'Format-RunDuration' {
    It 'formats <Value> as <Expected>' -ForEach @(
        @{Value=$null;Expected='-'}
        @{Value=[double]::NaN;Expected='-'}
        @{Value=0;Expected='0ms'}
        @{Value=12;Expected='12ms'}
        @{Value=999.4;Expected='999ms'}
        @{Value=999.5;Expected='1s'}
        @{Value=59000;Expected='59s'}
        @{Value=60000;Expected='1m'}
        @{Value=90000;Expected='1m30s'}
        @{Value=7200000;Expected='2h'}
        @{Value=7500000;Expected='2h5m'}
        @{Value=7530000;Expected='2h5m'}
        @{Value=-12;Expected='-12ms'}
        @{Value=-90000;Expected='-1m30s'}
        @{Value='2500';Expected='2s'}
    ) {
        Format-RunDuration $Value|Should -BeExactly $Expected
    }

    It 'is symmetric around zero' {
        $null=Invoke-QuietProperty -Name 'duration sign symmetry' -Seed (Get-QuietTestSeed) -Count 200 -Generator {param($r) [double]($r.Next(1,100000000))} -Property {
            param($value) (Format-RunDuration (-$value)) -ceq ('-'+(Format-RunDuration $value))
        }
    }
}

Describe 'Format-RunDataSize' {
    It 'formats <Bytes> (signed <Signed>) as <Expected>' -ForEach @(
        @{Bytes=$null;Signed=$false;Expected='-'}
        @{Bytes=[double]::NaN;Signed=$true;Expected='-'}
        @{Bytes=0;Signed=$false;Expected='0.00 MiB'}
        @{Bytes=0;Signed=$true;Expected='+0.00 MiB'}
        @{Bytes=1048576;Signed=$false;Expected='1.00 MiB'}
        @{Bytes=1572864;Signed=$true;Expected='+1.50 MiB'}
        @{Bytes=-1048576;Signed=$true;Expected='-1.00 MiB'}
        @{Bytes=-1048576;Signed=$false;Expected='-1.00 MiB'}
    ) {
        Format-RunDataSize -Bytes $Bytes -Signed:$Signed|Should -BeExactly $Expected
    }

    It 'uses the invariant culture' {
        $culture=[Globalization.CultureInfo]::CurrentCulture
        try{
            [Globalization.CultureInfo]::CurrentCulture=[Globalization.CultureInfo]::GetCultureInfo('fr-FR')
            Format-RunDataSize 1572864|Should -BeExactly '1.50 MiB'
        }finally{[Globalization.CultureInfo]::CurrentCulture=$culture}
    }
}

Describe 'Format-RunTable' {
    It 'renders a box-drawing table with right-aligned columns' {
        $lines=Format-RunTable -Headers @('Name','N') -Rows @(@('a','1'),@('bb','22')) -RightAligned @(1) -Width 80
        $lines|Should -Be @(
            '┌──────┬────┐'
            '│ Name │  N │'
            '├──────┼────┤'
            '│ a    │  1 │'
            '│ bb   │ 22 │'
            '└──────┴────┘')
    }

    It 'shrinks the widest columns with an ellipsis to fit the width' {
        $lines=Format-RunTable -Headers @('Key','Value') -Rows @(,@('abcdefghijkl','x')) -Width 15
        $lines[1]|Should -BeExactly '│ Key  │ Val… │'
        $lines[3]|Should -BeExactly '│ abc… │ x    │'
        $lines|ForEach-Object {$_.Length|Should -Be 15}
    }

    It 'never shrinks a column below four characters' {
        $lines=Format-RunTable -Headers @('Alpha','Beta') -Rows @() -Width 5
        $lines[1]|Should -BeExactly '│ Alp… │ Beta │'
    }

    It 'keeps every line the same width for generated tables' {
        $null=Invoke-QuietProperty -Name 'table lines share one width' -Seed (Get-QuietTestSeed) -Count 60 -Generator {
            param($r)
            $columns=$r.Next(1,5)
            [pscustomobject]@{
                Width=$r.Next(10,120)
                Headers=@(1..$columns|ForEach-Object {New-QuietRandomString -Random $r -MaxLength 15})
                Rows=@(1..$r.Next(0,5)|ForEach-Object {,@(1..$columns|ForEach-Object {New-QuietRandomString -Random $r -MinLength 0 -MaxLength 30})})
            }
        } -Property {
            param($case)
            $lines=@(Format-RunTable -Headers $case.Headers -Rows $case.Rows -RightAligned @(0) -Width $case.Width)
            $lines.Count -eq $case.Rows.Count+4 -and @($lines|ForEach-Object Length|Sort-Object -Unique).Count -eq 1
        }
    }

    It 'chooses an automatic width when none is given' {
        $lines=Format-RunTable -Headers @('A') -Rows @(,@('x'))
        $lines[0]|Should -BeExactly '┌───┐'
    }
}

Describe 'Format-RunCounters' {
    It 'sorts counters and renders .ms values as durations' {
        $lines=Format-RunCounters -Counters @{'zeta.ms'=90000;'alpha'=3;'beta.count'=12} -Width 80
        $lines[3]|Should -BeExactly '│ alpha      │     3 │'
        $lines[4]|Should -BeExactly '│ beta.count │    12 │'
        $lines[5]|Should -BeExactly '│ zeta.ms    │ 1m30s │'
    }
}

Describe 'ConvertTo-RunSingleQuoted' {
    It 'quotes <Value>' -ForEach @(
        @{Value='';Expected="''"}
        @{Value='plain';Expected="'plain'"}
        @{Value="it's";Expected="'it''s'"}
        @{Value="a‘b’c‚d‛e";Expected="'a‘‘b’’c‚‚d‛‛e'"}
        @{Value='$x `n';Expected="'`$x ``n'"}
    ) {
        ConvertTo-RunSingleQuoted $Value|Should -BeExactly $Expected
    }

    It 'rejects control characters' -ForEach @(@{Text="a`nb"},@{Text="a`tb"},@{Text="a$([char]0x7F)b"},@{Text="$([char]0)"}) {
        {ConvertTo-RunSingleQuoted $Text}|Should -Throw -ExpectedMessage 'RunLiteralControlCharacter'
    }

    It 'round-trips through the PowerShell parser without executing anything' {
        $null=Invoke-QuietProperty -Name 'single-quoted literal round trip' -Seed (Get-QuietTestSeed) -Count 300 -Generator {
            param($r) New-QuietRandomString -Random $r -Alphabet "ab'‘’‚‛`$`"(){}@;# " -MinLength 0 -MaxLength 20
        } -Property {
            param($text)
            $tokens=$null;$errors=$null
            $ast=[Management.Automation.Language.Parser]::ParseInput((ConvertTo-RunSingleQuoted $text),[ref]$tokens,[ref]$errors)
            $constant=$ast.Find({param($node) $node -is [Management.Automation.Language.StringConstantExpressionAst]},$true)
            $errors.Count -eq 0 -and $constant.StringConstantType -eq 'SingleQuoted' -and $constant.Value -ceq $text
        }
    }
}
