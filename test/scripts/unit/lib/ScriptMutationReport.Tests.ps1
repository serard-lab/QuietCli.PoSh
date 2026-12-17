#requires -Version 7.6
BeforeAll {
    Import-Module ([IO.Path]::Combine($PSScriptRoot, '..', '..', 'support', 'TestWorkspace.psm1')) -DisableNameChecking -ErrorAction Stop
    $null = Import-QuietTestLibrary -Name 'ScriptMutationReport'
    # A full PSMutant report of the given per-file rows.
    $script:newReport = {
        param([object[]]$Rows, [object[]]$Mutants = @(), [int]$Uncovered = 0, [int]$Reused = 0)
        $sum = { param($Name) [int](($Rows | ForEach-Object { $_[$Name] } | Measure-Object -Sum).Sum) }
        $total = & $sum 'total'
        [ordered]@{
            mutationScore = if ($total) { [Math]::Round(100 * (& $sum 'killed') / $total, 2) } else { 100 }
            total = $total; killed = (& $sum 'killed'); survived = (& $sum 'survived'); timedOut = (& $sum 'timedOut')
            skippedAsUncovered = $Uncovered; reused = $Reused; staleEquivalents = @(); runtimeErrors = 0; perFile = @($Rows); mutants = @($Mutants)
        }
    }
    $script:row = {
        param([string]$File, [int]$Killed, [int]$Survived = 0, [int]$TimedOut = 0)
        [ordered]@{ file = $File; score = [Math]::Round(100 * $Killed / ($Killed + $Survived), 2); killed = $Killed; survived = $Survived; total = $Killed + $Survived; timedOut = $TimedOut }
    }
}

Describe 'Format-QuietScriptsMutationScore' {
    It 'formats <Score> as <Expected>' -ForEach @(
        @{ Score = 100; Expected = '100 %' }
        @{ Score = 87.5; Expected = '87.5 %' }
        @{ Score = 0; Expected = '0 %' }
        @{ Score = '66.67'; Expected = '66.67 %' }
    ) {
        Format-QuietScriptsMutationScore $Score | Should -BeExactly $Expected
    }

    It 'says no mutant for a module without one' {
        Format-QuietScriptsMutationScore $null | Should -BeExactly 'no mutant'
    }

    It 'writes a dot whatever the culture' {
        $culture = [Globalization.CultureInfo]::CurrentCulture
        try {
            [Globalization.CultureInfo]::CurrentCulture = [Globalization.CultureInfo]::GetCultureInfo('fr-FR')
            Format-QuietScriptsMutationScore 12.25 | Should -BeExactly '12.25 %'
        } finally { [Globalization.CultureInfo]::CurrentCulture = $culture }
    }
}

Describe 'Get-QuietScriptsMutationOutcome' {
    BeforeAll {
        $script:modules = @(
            [pscustomobject]@{ Name = 'Alpha'; Path = 'scripts/lib/Alpha.psm1' }
            [pscustomobject]@{ Name = 'Beta'; Path = 'scripts/lib/Beta.psm1' }
        )
    }

    It 'fails without a report' {
        $outcome = Get-QuietScriptsMutationOutcome -Report $null -Modules $script:modules
        $outcome.Passed | Should -BeFalse
        $outcome.Reasons | Should -Be @('no report')
        $outcome.Score | Should -BeNullOrEmpty
        $outcome.Total, $outcome.Killed, $outcome.Survived, $outcome.TimedOut, $outcome.Uncovered, $outcome.Reused | Should -Be @(0, 0, 0, 0, 0, 0)
        @($outcome.Files).Count | Should -Be 0
        @($outcome.Survivors).Count | Should -Be 0
    }

    It 'passes a full report in which every selected module scores 100 %, a module without mutant included' {
        $report = & $script:newReport @((& $script:row 'scripts/lib/Alpha.psm1' 5 0 1)) @() 3 2 | ConvertTo-Json -Depth 6 | ConvertFrom-Json
        $outcome = Get-QuietScriptsMutationOutcome -Report $report -Modules $script:modules
        $outcome.Passed | Should -BeTrue
        @($outcome.Reasons).Count | Should -Be 0
        $outcome.Score | Should -Be 100
        $outcome.Total, $outcome.Killed, $outcome.Survived, $outcome.TimedOut, $outcome.Uncovered, $outcome.Reused | Should -Be @(5, 5, 0, 1, 3, 2)
        $alpha, $beta = $outcome.Files
        $alpha.Name, $alpha.File, $alpha.Score, $alpha.Total, $alpha.Killed, $alpha.Survived, $alpha.TimedOut | Should -Be @('Alpha', 'scripts/lib/Alpha.psm1', 100, 5, 5, 0, 1)
        $beta.Name, $beta.File, $beta.Total, $beta.Killed, $beta.Survived, $beta.TimedOut | Should -Be @('Beta', 'scripts/lib/Beta.psm1', 0, 0, 0, 0)
        $beta.Score | Should -BeNullOrEmpty
    }

    It 'passes a module whose every mutant is declared equivalent, which PSMutant scores 0' {
        $empty = [ordered]@{ file = 'scripts/lib/Beta.psm1'; score = 0; killed = 0; survived = 0; total = 0; timedOut = 0 }
        $report = & $script:newReport @((& $script:row 'scripts/lib/Alpha.psm1' 2), $empty) | ConvertTo-Json -Depth 6 | ConvertFrom-Json
        $outcome = Get-QuietScriptsMutationOutcome -Report $report -Modules $script:modules
        $outcome.Passed | Should -BeTrue
        @($outcome.Reasons).Count | Should -Be 0
        $beta = $outcome.Files[1]
        $beta.Name, $beta.Total, $beta.Killed, $beta.Survived, $beta.TimedOut | Should -Be @('Beta', 0, 0, 0, 0)
        $beta.Score | Should -BeNullOrEmpty
    }

    It 'fails <Case>' -ForEach @(
        @{ Case = 'a partial report'; Change = { param($r) $r.mode = 'Partial' }; Expected = @('mode Partial') }
        @{ Case = 'a module below 100 %'; Change = { param($r) $r.perFile = @((& $script:row 'scripts/lib/Alpha.psm1' 7 1)) }; Expected = @('Alpha 87.5 %, 1 survived') }
        @{ Case = 'a survivor that the rounded score hides'; Change = { param($r) $row = & $script:row 'scripts/lib/Alpha.psm1' 1999 1; $row.score = 100; $r.perFile = @($row) }; Expected = @('Alpha 100 %, 1 survived') }
        @{ Case = 'a score below 100 % without a survivor'; Change = { param($r) $row = & $script:row 'scripts/lib/Alpha.psm1' 4; $row.score = 99.9; $r.perFile = @($row) }; Expected = @('Alpha 99.9 %, 0 survived') }
        @{ Case = 'a row of an unselected file'; Change = { param($r) $r.perFile = @($r.perFile) + @((& $script:row 'scripts/lib/Gamma.psm1' 2)) }; Expected = @('unselected file scripts/lib/Gamma.psm1') }
        @{ Case = 'a row whose path differs in case'; Change = { param($r) $r.perFile = @((& $script:row 'scripts/lib/alpha.psm1' 2)) }; Expected = @('unselected file scripts/lib/alpha.psm1') }
        @{ Case = 'stale equivalents'; Change = { param($r) $r.staleEquivalents = @('scripts/lib/Alpha.psm1:Get-Alpha:1 -> 2', 'scripts/lib/Alpha.psm1:Get-Alpha:3 -> 4') }; Expected = @('2 stale equivalents') }
        @{ Case = 'runtime errors'; Change = { param($r) $r.runtimeErrors = 3 }; Expected = @('3 runtime errors') }
        @{ Case = 'every condition at once'; Change = { param($r) $r.mode = 'Changed'; $r.perFile = @((& $script:row 'scripts/lib/Beta.psm1' 1 1), (& $script:row 'scripts/lib/Gamma.psm1' 1)); $r.staleEquivalents = @('x'); $r.runtimeErrors = 1 }; Expected = @('mode Changed', 'Beta 50 %, 1 survived', 'unselected file scripts/lib/Gamma.psm1', '1 stale equivalents', '1 runtime errors') }
    ) {
        $report = & $script:newReport @((& $script:row 'scripts/lib/Alpha.psm1' 4))
        $report.mode = $null
        & $Change $report
        $outcome = Get-QuietScriptsMutationOutcome -Report ($report | ConvertTo-Json -Depth 6 | ConvertFrom-Json) -Modules $script:modules
        $outcome.Passed | Should -BeFalse
        $outcome.Reasons | Should -Be $Expected
    }

    It 'ignores an empty stale-equivalent entry' {
        $report = & $script:newReport @((& $script:row 'scripts/lib/Alpha.psm1' 4))
        $report.staleEquivalents = @('')
        (Get-QuietScriptsMutationOutcome -Report ($report | ConvertTo-Json -Depth 6 | ConvertFrom-Json) -Modules $script:modules).Passed | Should -BeTrue
    }

    It 'lists every survivor and nothing else' {
        $mutants = @(
            [ordered]@{ Id = 1; Function = 'Get-Alpha'; File = 'scripts/lib/Alpha.psm1'; Line = 3; Operator = 'StringLiteral'; Description = "'a' -> ''"; Status = 'Survived'; KilledBy = $null }
            [ordered]@{ Id = 2; Function = 'Get-Alpha'; File = 'scripts/lib/Alpha.psm1'; Line = 4; Operator = 'ReturnValue'; Description = 'return $null'; Status = 'Killed'; KilledBy = 'kills' }
            [ordered]@{ Id = 3; Function = 'Get-Alpha'; File = 'scripts/lib/Alpha.psm1'; Line = 5; Operator = 'NumberLiteral'; Description = '0 -> 1'; Status = 'survived'; KilledBy = $null }
        )
        $report = & $script:newReport @((& $script:row 'scripts/lib/Alpha.psm1' 2 1)) $mutants
        $outcome = Get-QuietScriptsMutationOutcome -Report ($report | ConvertTo-Json -Depth 6 | ConvertFrom-Json) -Modules $script:modules
        @($outcome.Survivors).Count | Should -Be 1
        $survivor = $outcome.Survivors[0]
        @($survivor.PSObject.Properties.Name) | Should -Be @('File', 'Line', 'Function', 'Operator', 'Description')
        $survivor.File, $survivor.Line, $survivor.Function, $survivor.Operator, $survivor.Description | Should -Be @('scripts/lib/Alpha.psm1', 3, 'Get-Alpha', 'StringLiteral', "'a' -> ''")
    }
}

Describe 'ConvertTo-QuietScriptsMutationMarkdown' {
    It 'renders a failed outcome with its reasons, modules and survivors' {
        $outcome = [pscustomobject]@{
            Passed = $false; Reasons = @('Alpha 87.5 %, 1 survived', 'x|y', "two`r`nlines"); Total = 9; Killed = 7; TimedOut = 1; Survived = 1; Uncovered = 2; Reused = 3
            Files = @(
                [pscustomobject]@{ Name = 'Alpha'; Score = 87.5; Total = 8; Killed = 7; TimedOut = 1; Survived = 1 }
                [pscustomobject]@{ Name = 'Beta'; Score = $null; Total = 0; Killed = 0; TimedOut = 0; Survived = 0 }
            )
            Survivors = @([pscustomobject]@{ File = 'scripts/lib/Alpha.psm1'; Line = 4; Function = 'Get-A|B'; Operator = 'StringLiteral'; Description = "'a' -> ``x``" })
        }
        $expected = @(
            '# Script mutation (PSMutant)'
            ''
            'Failed: state Success, 9 mutants, 7 killed, 1 timed out, 1 survived, 2 not covered by the tests, 3 verdicts reused from the previous report.'
            '- Alpha 87.5 %, 1 survived'
            '- x\|y'
            '- two  lines'
            ''
            '| Module | Score | Mutants | Killed | Timed out | Survived |'
            '| --- | ---: | ---: | ---: | ---: | ---: |'
            '| Alpha | 87.5 % | 8 | 7 | 1 | 1 |'
            '| Beta | no mutant | 0 | 0 | 0 | 0 |'
            ''
            '## Survivors'
            ''
            "- scripts/lib/Alpha.psm1:4 Get-A\|B StringLiteral: ``'a' -> 'x'``"
        ) -join "`n"
        ConvertTo-QuietScriptsMutationMarkdown -Outcome $outcome -State 'Success' | Should -BeExactly ($expected + "`n")
    }

    It 'says <Verdict> for a passed outcome in state <State>, without a survivors section' -ForEach @(
        @{ State = 'Success'; Verdict = 'Passed' }
        @{ State = 'Timeout'; Verdict = 'Failed' }
        @{ State = 'success'; Verdict = 'Failed' }
    ) {
        $outcome = [pscustomobject]@{ Passed = $true; Reasons = @(); Total = 2; Killed = 2; TimedOut = 0; Survived = 0; Uncovered = 0; Reused = 0; Files = @([pscustomobject]@{ Name = 'Alpha'; Score = 100; Total = 2; Killed = 2; TimedOut = 0; Survived = 0 }); Survivors = @() }
        $text = ConvertTo-QuietScriptsMutationMarkdown -Outcome $outcome -State $State
        $text.Split("`n")[2] | Should -BeExactly "${Verdict}: state $State, 2 mutants, 2 killed, 0 timed out, 0 survived, 0 not covered by the tests, 0 verdicts reused from the previous report."
        $text | Should -Not -Match 'Survivors'
        $text | Should -Match '\| Alpha \| 100 % \| 2 \| 2 \| 0 \| 0 \|'
    }

    It 'counts zero for every count an outcome lacks' {
        $text = ConvertTo-QuietScriptsMutationMarkdown -Outcome ([pscustomobject]@{ Passed = $false; Reasons = @('no report'); Files = @([pscustomobject]@{ Name = 'Alpha'; Score = $null }) }) -State 'Crash'
        $text.Split("`n")[2] | Should -BeExactly 'Failed: state Crash, 0 mutants, 0 killed, 0 timed out, 0 survived, 0 not covered by the tests, 0 verdicts reused from the previous report.'
        $text | Should -Match '\| Alpha \| no mutant \| 0 \| 0 \| 0 \| 0 \|'
    }

    It 'formats a fractional score with a dot whatever the culture' {
        $culture = [Globalization.CultureInfo]::CurrentCulture
        try {
            [Globalization.CultureInfo]::CurrentCulture = [Globalization.CultureInfo]::GetCultureInfo('fr-FR')
            $outcome = [pscustomobject]@{ Passed = $false; Reasons = @(); Total = 3; Killed = 2; TimedOut = 0; Survived = 1; Uncovered = 0; Reused = 0; Files = @([pscustomobject]@{ Name = 'Alpha'; Score = 66.67; Total = 3; Killed = 2; TimedOut = 0; Survived = 1 }); Survivors = @() }
            ConvertTo-QuietScriptsMutationMarkdown -Outcome $outcome -State 'Failed' | Should -Match '\| Alpha \| 66\.67 % \|'
        } finally { [Globalization.CultureInfo]::CurrentCulture = $culture }
    }
}

Describe 'Assert-QuietScriptMutationShards' {
    BeforeAll {
        $script:required = @(
            [pscustomobject]@{ Name = 'Alpha'; Path = 'scripts/lib/Alpha.psm1' }
            [pscustomobject]@{ Name = 'Beta'; Path = 'scripts/lib/Beta.psm1' }
            [pscustomobject]@{ Name = 'Gamma'; Path = 'scripts/lib/Gamma.psm1' }
        )
        # The result.json of one batch, as the driver writes it and the check reads it back.
        $script:newResult = {
            param([string[]]$Names, [string]$State = 'Success', [bool]$Passed = $true)
            $files = foreach ($name in $Names) { [ordered]@{ Name = $name; File = "scripts/lib/$name.psm1"; Score = 100; Total = 4; Killed = 4; Survived = 0; TimedOut = 1 } }
            [ordered]@{ SchemaVersion = 1; State = $State; Seed = 7; Modules = @($Names); Passed = $Passed; Reasons = @(); Files = @($files) } | ConvertTo-Json -Depth 5 | ConvertFrom-Json
        }
    }

    It 'returns the receipt of batches that cover every module once, in configuration order' {
        $receipt = Assert-QuietScriptMutationShards -Modules $script:required -Results @((& $script:newResult 'Gamma', 'Alpha'), (& $script:newResult 'Beta'))
        $receipt.SchemaVersion | Should -Be 1
        $receipt.Passed | Should -BeTrue
        @($receipt.Targets.Name) | Should -Be @('Alpha', 'Beta', 'Gamma')
        $alpha = $receipt.Targets[0]
        @($alpha.PSObject.Properties.Name) | Should -Be @('Name', 'File', 'Score', 'Total', 'Killed', 'Survived', 'TimedOut')
        $alpha.File, $alpha.Score, $alpha.Total, $alpha.Killed, $alpha.Survived, $alpha.TimedOut | Should -Be @('scripts/lib/Alpha.psm1', 100, 4, 4, 0, 1)
    }

    It 'accepts a module without mutant, whose score is null' {
        $result = & $script:newResult 'Alpha', 'Beta', 'Gamma'
        $result.Files[1].Score = $null; $result.Files[1].Total = 0
        $receipt = Assert-QuietScriptMutationShards -Modules $script:required -Results @($result)
        $receipt.Targets[1].Score | Should -BeNullOrEmpty
        $receipt.Targets[1].Total | Should -Be 0
    }

    It 'rejects <Case>' -ForEach @(
        @{ Case = 'no result'; Results = { @() }; Expected = 'ScriptMutationShardReportsMissing; ScriptMutationShardMissing: Alpha; ScriptMutationShardMissing: Beta; ScriptMutationShardMissing: Gamma' }
        @{ Case = 'only null results'; Results = { @($null) }; Expected = 'ScriptMutationShardReportsMissing; ScriptMutationShardMissing: Alpha; ScriptMutationShardMissing: Beta; ScriptMutationShardMissing: Gamma' }
        @{ Case = 'a missing module'; Results = { @((& $script:newResult 'Alpha', 'Beta')) }; Expected = 'ScriptMutationShardMissing: Gamma' }
        @{ Case = 'a module of two batches'; Results = { @((& $script:newResult 'Alpha', 'Beta'), (& $script:newResult 'Beta', 'Gamma')) }; Expected = 'ScriptMutationShardDuplicate: Beta' }
        @{ Case = 'an unknown module'; Results = { @((& $script:newResult 'Alpha', 'Beta', 'Gamma', 'Delta')) }; Expected = 'ScriptMutationShardUnknown: Delta' }
        @{ Case = 'a module name in another case'; Results = { @((& $script:newResult 'Alpha', 'beta', 'Gamma')) }; Expected = 'ScriptMutationShardUnknown: beta; ScriptMutationShardMissing: Beta' }
        @{ Case = 'a failed batch'; Results = { @((& $script:newResult 'Alpha'), (& $script:newResult 'Beta', 'Gamma' -State 'Failed' -Passed $false)) }; Expected = 'ScriptMutationShardFailed: Beta; ScriptMutationShardFailed: Gamma' }
        @{ Case = 'a batch whose gate failed'; Results = { @((& $script:newResult 'Alpha', 'Beta', 'Gamma' -Passed $false)) }; Expected = 'ScriptMutationShardFailed: Alpha; ScriptMutationShardFailed: Beta; ScriptMutationShardFailed: Gamma' }
        @{ Case = 'a batch that timed out'; Results = { @((& $script:newResult 'Alpha', 'Beta', 'Gamma' -State 'Timeout')) }; Expected = 'ScriptMutationShardFailed: Alpha; ScriptMutationShardFailed: Beta; ScriptMutationShardFailed: Gamma' }
        @{ Case = 'a batch in lower-case state'; Results = { @((& $script:newResult 'Alpha', 'Beta', 'Gamma' -State 'success')) }; Expected = 'ScriptMutationShardFailed: Alpha; ScriptMutationShardFailed: Beta; ScriptMutationShardFailed: Gamma' }
        @{ Case = 'a Passed value that is not a boolean'; Results = { $r = & $script:newResult 'Alpha', 'Beta', 'Gamma'; $r.Passed = 'true'; @($r) }; Expected = 'ScriptMutationShardFailed: Alpha; ScriptMutationShardFailed: Beta; ScriptMutationShardFailed: Gamma' }
        @{ Case = 'a module reported for another file'; Results = { $r = & $script:newResult 'Alpha', 'Beta', 'Gamma'; $r.Files[0].File = 'scripts/lib/Old.psm1'; @($r) }; Expected = 'ScriptMutationShardStale: Alpha' }
        @{ Case = 'a module without its row'; Results = { $r = & $script:newResult 'Alpha', 'Beta', 'Gamma'; $r.Files = @($r.Files[1], $r.Files[2]); @($r) }; Expected = 'ScriptMutationShardStale: Alpha' }
        @{ Case = 'another schema version'; Results = { $r = & $script:newResult 'Alpha', 'Beta', 'Gamma'; $r.SchemaVersion = 2; @($r) }; Expected = 'ScriptMutationShardReportInvalid; ScriptMutationShardMissing: Alpha; ScriptMutationShardMissing: Beta; ScriptMutationShardMissing: Gamma' }
        @{ Case = 'a result without modules'; Results = { $r = & $script:newResult 'Alpha', 'Beta', 'Gamma'; $r.Modules = @(); @($r) }; Expected = 'ScriptMutationShardReportInvalid; ScriptMutationShardMissing: Alpha; ScriptMutationShardMissing: Beta; ScriptMutationShardMissing: Gamma' }
        @{ Case = 'every issue at once'; Results = { @((& $script:newResult 'Alpha', 'Delta'), (& $script:newResult 'Alpha' -State 'Crash' -Passed $false)) }; Expected = 'ScriptMutationShardUnknown: Delta; ScriptMutationShardDuplicate: Alpha; ScriptMutationShardMissing: Beta; ScriptMutationShardMissing: Gamma' }
    ) {
        { Assert-QuietScriptMutationShards -Modules $script:required -Results (& $Results) } | Should -Throw -ExpectedMessage $Expected
    }
}
