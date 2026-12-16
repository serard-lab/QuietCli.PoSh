#requires -Version 7.6
BeforeAll {
    Import-Module ([IO.Path]::Combine($PSScriptRoot,'..','..','support','TestWorkspace.psm1')) -DisableNameChecking -ErrorAction Stop
    $null=Import-QuietTestLibrary -Name 'ToolingResults'
    $script:names=@('core-independence','tooling','script-tests','script-tests-alpine','run-profiles-mutation','script-mutation','mutation-complete','script-mutation-complete')
    $script:needs={param([hashtable]$Override=@{}) $value=[ordered]@{};foreach($name in $script:names){$value[$name]=@{result=$(if($Override.ContainsKey($name)){$Override[$name]}else{'success'})}};$value|ConvertTo-Json -Depth 4}
}

Describe 'Get-QuietToolingResults' {
    It 'reports success when every member succeeded' {
        $result=Get-QuietToolingResults -NeedsJson (& $script:needs)
        $result.FunctionalResult|Should -BeExactly 'success'
        $result.MutationResult|Should -BeExactly 'success'
        $result.CompletionResult|Should -BeExactly 'success'
    }

    It 'keeps the worst member result of each group: <Functional>/<Mutation>/<Completion>' -ForEach @(
        @{Members=@{tooling='skipped'};Functional='skipped';Mutation='success';Completion='success'}
        @{Members=@{tooling='skipped';'script-tests'='cancelled'};Functional='cancelled';Mutation='success';Completion='success'}
        @{Members=@{'script-tests-alpine'='failure'};Functional='failure';Mutation='success';Completion='success'}
        @{Members=@{'core-independence'='failure';tooling='cancelled'};Functional='failure';Mutation='success';Completion='success'}
        @{Members=@{'script-mutation'='cancelled';'run-profiles-mutation'='skipped'};Functional='success';Mutation='cancelled';Completion='success'}
        @{Members=@{'script-mutation-complete'='skipped'};Functional='success';Mutation='success';Completion='skipped'}
    ) {
        $result=Get-QuietToolingResults -NeedsJson (& $script:needs $Members)
        $result.FunctionalResult|Should -BeExactly $Functional
        $result.MutationResult|Should -BeExactly $Mutation
        $result.CompletionResult|Should -BeExactly $Completion
    }

    It 'treats missing, unknown or malformed evidence as a failure' {
        $needs=(& $script:needs)|ConvertFrom-Json -AsHashtable
        $needs.Remove('mutation-complete')
        $needs['tooling']=@{result='SUCCESS'}
        $needs['script-mutation']='success'
        $result=Get-QuietToolingResults -NeedsJson ($needs|ConvertTo-Json -Depth 4)
        $result.CompletionResult|Should -BeExactly 'failure'
        $result.FunctionalResult|Should -BeExactly 'failure'
        $result.MutationResult|Should -BeExactly 'failure'
        (Get-QuietToolingResults -NeedsJson '{}').FunctionalResult|Should -BeExactly 'failure'
    }

    It 'reduces every combination of one group to its worst member while the other groups succeed' {
        $states=@('success','failure','cancelled','skipped','')
        # Oracle: an empty or failed member fails the group, then cancelled, then skipped, else success.
        $worst={param([string[]]$Values) if(@($Values|Where-Object {$_ -eq '' -or $_ -eq 'failure'}).Count){'failure'}elseif($Values -contains 'cancelled'){'cancelled'}elseif($Values -contains 'skipped'){'skipped'}else{'success'}}
        $count=0
        foreach($group in @(@('core-independence','tooling','run-profiles-mutation','mutation-complete'),@('script-tests','script-tests-alpine','script-mutation','script-mutation-complete'))){
            $total=[Math]::Pow($states.Count,$group.Count)
            for($index=0;$index -lt $total;$index++){
                $values=@{};foreach($name in $script:names){$values[$name]='success'}
                $rest=$index;foreach($name in $group){$values[$name]=$states[$rest%$states.Count];$rest=[Math]::Floor($rest/$states.Count)}
                $actual=Get-QuietToolingResults -NeedsJson (& $script:needs $values)
                $because=($values.GetEnumerator()|Sort-Object Key|ForEach-Object {$_.Key+'='+$_.Value}) -join ' '
                $actual.FunctionalResult|Should -BeExactly (& $worst @($values['core-independence'],$values['tooling'],$values['script-tests'],$values['script-tests-alpine'])) -Because $because
                $actual.MutationResult|Should -BeExactly (& $worst @($values['run-profiles-mutation'],$values['script-mutation'])) -Because $because
                $actual.CompletionResult|Should -BeExactly (& $worst @($values['mutation-complete'],$values['script-mutation-complete'])) -Because $because
                $count++
            }
        }
        $count|Should -Be (625+625)
    }

    It 'fails every group for the malformed needs <Json>' -ForEach @(
        @{Json='{}'}
        @{Json='{"core-independence":{"result":true}}'}
        @{Json='{"tooling":{"result":"SUCCESS"}}'}
        @{Json='{"tooling":{"result":"success\nfunctional_result=success"}}'}
    ) {
        $result=Get-QuietToolingResults -NeedsJson $Json
        $result.FunctionalResult|Should -BeExactly 'failure'
        $result.MutationResult|Should -BeExactly 'failure'
        $result.CompletionResult|Should -BeExactly 'failure'
    }

    It 'accepts a needs document of exactly 64 KiB' {
        $json='{"x":"'+('a'*(65536-8))+'"}'
        $json.Length|Should -Be 65536
        (Get-QuietToolingResults -NeedsJson $json).FunctionalResult|Should -BeExactly 'failure'
    }

    It 'refuses the needs document <Label>' -ForEach @(
        @{Label='null';Json='null'}
        @{Label='of 65537 spaces';Json=(' '*65537)}
    ) {
        {Get-QuietToolingResults -NeedsJson $Json}|Should -Throw
    }

    It 'rejects <Case>' -ForEach @(
        @{Case='a JSON array';Json='[]';Error='ToolingNeedsInvalid'}
        @{Case='a document over 64 KiB';Json=('{"x":"'+('a'*65536)+'"}');Error='ToolingNeedsTooLarge'}
        @{Case='invalid JSON';Json='{';Error='*'}
    ) {
        {Get-QuietToolingResults -NeedsJson $Json}|Should -Throw -ExpectedMessage $Error
    }
}
