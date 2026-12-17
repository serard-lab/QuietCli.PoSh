#requires -Version 7.6
BeforeAll {
    Import-Module ([IO.Path]::Combine($PSScriptRoot,'..','..','support','TestWorkspace.psm1')) -DisableNameChecking -ErrorAction Stop
    Import-Module ([IO.Path]::Combine($PSScriptRoot,'..','..','support','Generators.psm1')) -DisableNameChecking -ErrorAction Stop
    Import-Module ([IO.Path]::Combine($PSScriptRoot,'..','..','support','Property.psm1')) -DisableNameChecking -ErrorAction Stop
    # GitHubWorkflowMap reuses the WorkflowDocumentation already loaded, so the doubles of the tests bind to the copy it calls.
    $documentationModule = Import-QuietTestLibrary -Name WorkflowDocumentation
    $mapModule = Import-QuietTestLibrary -Name GitHubWorkflowMap
}

Describe 'GitHub workflow map links' {
    It 'resolves local references case-sensitively and ignores external and missing paths' {
        $catalogue = [Collections.Specialized.OrderedDictionary]::new([StringComparer]::Ordinal)
        $catalogue.Add('.github/workflows/ci.yml','local')
        (& $mapModule { param($items) Get-QuietWorkflowMapTarget './.github/workflows/ci.yml' $items } $catalogue) | Should -BeExactly 'local'
        foreach ($reference in @('owner/repo/.github/workflows/ci.yml@main','./.github/workflows/CI.yml','./missing','')) {
            (& $mapModule { param($ref,$items) Get-QuietWorkflowMapTarget $ref $items } $reference $catalogue) | Should -BeNullOrEmpty
        }
    }

    It 'escapes labels for both Mermaid and Markdown' {
        (& $mapModule { Format-QuietWorkflowMapText '"<>#&;' -Mermaid }) | Should -BeExactly '#34;#60;#62;#35;#38;#59;'
        (& $mapModule { Format-QuietWorkflowMapText "élan|[vue]`r`nétape" }) | Should -BeExactly 'élan&#124;&#91;vue&#93; étape'
        (& $mapModule { Format-QuietWorkflowMapText 'plain' }) | Should -BeExactly 'plain'
    }

    It 'generates Mermaid hyperlinks with local fragments and rejects invalid node IDs and destinations' {
        (& $mapModule { Format-QuietWorkflowMapClick 'j42' 'workflow-ci-yml-4-job-j42' }) |
            Should -BeExactly '    click j42 href "#workflow-ci-yml-4-job-j42" "Open section" _self'
        { & $mapModule { Format-QuietWorkflowMapClick 'j 42' 'workflow-ci' } } | Should -Throw
        { & $mapModule { Format-QuietWorkflowMapClick 'j42' 'https://example.com/' } } | Should -Throw
    }
}

Describe 'Get-QuietWorkflowScriptPaths' {
    It 'retains literal scripts in first-seen order and normalizes slash direction' {
        $actual = @(Get-QuietWorkflowScriptPaths 'pwsh ./scripts/B.ps1; Import-Module scripts\lib\A.psm1; ./scripts/B.ps1')
        $actual -join '|' | Should -BeExactly 'scripts/B.ps1|scripts/lib/A.psm1'
    }

    It 'recognizes seeded valid names and ignores traversal and malformed script lookalikes' {
        $null = Invoke-QuietProperty -Name 'literal workflow script paths' -Seed (Get-QuietTestSeed) -Count 50 -Generator {
            param($random)
            'Build-'+$random.Next(1,10000)+'.ps1'
        } -Property {
            param($name)
            $literal = 'scripts/'+$name
            @(Get-QuietWorkflowScriptPaths "./$literal ; ./scripts/sub/../$name ; ./$literal.bak ; otherscripts/$name ; ./$literal") -join '|' | Should -BeExactly $literal
        }
    }

}

Describe 'Format-QuietWorkflowLiteral' {
    It 'encodes math and Markdown delimiters before parsing while preserving literal display' {
        $value = '${{ a_b && (x || y) && g(''https://test.invalid/[path]*~''<`>\@) }}'
        $encoded = Format-QuietWorkflowLiteral $value
        $encoded | Should -BeExactly '<code>&#36;{{ a&#95;b &#38;&#38; (x &#124;&#124; y) &#38;&#38; g(''https&#58;//test.invalid/&#91;path&#93;&#42;&#126;''&#60;&#96;&#62;&#92;&#64;) }}</code>'
        $html = (ConvertFrom-Markdown -InputObject $encoded).Html
        $html | Should -Match '<code>\$\{\{ a_b &amp;&amp; \(x \|\| y\)'
    }

    It 'leaves missing values empty and folds only line breaks' {
        (Format-QuietWorkflowLiteral '') | Should -BeExactly ''
        (Format-QuietWorkflowLiteral '  ') | Should -BeExactly ''
        (Format-QuietWorkflowLiteral "a  b`r`nc`rd`ne") | Should -BeExactly '<code>a  b c d e</code>'
    }
}

Describe 'GitHub workflow map helpers' {
    It 'links a target on another volume by its absolute URI' -Skip:(!$IsWindows) {
        (& $mapModule { Format-QuietWorkflowMapLink 'C:\reports' 'D:\checkout\README.md' }) | Should -BeExactly 'file:///D:/checkout/README.md'
    }

    It 'labels a local reference outside the catalogue' {
        $catalogue = [Collections.Specialized.OrderedDictionary]::new([StringComparer]::Ordinal)
        (& $mapModule { param($items) Format-QuietWorkflowMapReference './.github/actions/missing' $items } $catalogue) | Should -BeExactly './.github/actions/missing (local path outside the catalogue or missing)'
    }

    It 'links a script to its documentation, else to its source, and skips a missing one' {
        $root = [IO.Path]::Combine($TestDrive, 'steps-' + [guid]::NewGuid().ToString('N'))
        $null = New-QuietTestFile ([IO.Path]::Combine($root, 'docs', 'scripts', 'Doc.md')) '# Doc'
        $null = New-QuietTestFile ([IO.Path]::Combine($root, 'scripts', 'Source.ps1')) '# Source'
        $catalogue = [Collections.Specialized.OrderedDictionary]::new([StringComparer]::Ordinal)
        $steps = @(@{ name = 'one'; run = './scripts/Doc.ps1; ./scripts/Source.ps1' }, @{ name = 'two'; run = './scripts/Missing.ps1' })
        $rows = @(& $mapModule { param($s, $c, $r) Get-QuietWorkflowMapStepRows -Steps $s -Entries $c -Root $r -Directory $r } $steps $catalogue $root)
        $rows[0] | Should -BeLike '| 1 | one | [[]scripts/Doc.ps1](docs/scripts/Doc.md), [[]scripts/Source.ps1](scripts/Source.ps1) |*'
        $rows[1] | Should -BeLike '| 2 | two | ?run? |*'
    }

    It 'refuses a step that is not a mapping' {
        $catalogue = [Collections.Specialized.OrderedDictionary]::new([StringComparer]::Ordinal)
        { & $mapModule { param($c) Get-QuietWorkflowMapStepRows -Steps @('run: x') -Entries $c -Root $TestDrive -Directory $TestDrive } $catalogue } | Should -Throw -ExpectedMessage 'WorkflowMapInvalidStep'
    }
}

Describe 'New-QuietGitHubWorkflowMap' {
    BeforeAll {
        # The pinned parser lives in the Core resources of the checkout, which a mutation sandbox does not copy: the
        # resource is resolved against the workspace the runner names, by the real function behind the alias.
        $script:realEnsure = & $documentationModule { (Import-Module ([IO.Path]::Combine((Split-Path $ExecutionContext.SessionState.Module.Path -Parent), 'Resources.psm1')) -DisableNameChecking -ErrorAction Stop -PassThru).ExportedFunctions['Assert-QuietResource'] }
        $script:resourceRoot = Get-QuietTestWorkspaceRoot
        Mock Ensure-QuietResource -ModuleName WorkflowDocumentation { & $script:realEnsure -WorkspaceRoot $script:resourceRoot @PesterBoundParameters }
    }

    BeforeEach {
        $script:root = [IO.Path]::Combine($TestDrive, 'map-' + [guid]::NewGuid().ToString('N'))
        $script:write = { param([string]$Relative, [string]$Text) $null = New-QuietTestFile ([IO.Path]::Combine($root, $Relative)) $Text }
        $script:output = [IO.Path]::Combine($root, 'docs', 'map.md')
        & $write '.github/workflows/ci.yml' "on: push`njobs:`n  build:`n    runs-on: ubuntu-latest`n    steps:`n      - uses: ./.github/actions/node`n"
    }

    It 'refuses a checkout without workflows' {
        $empty = [IO.Path]::Combine($TestDrive, 'empty-' + [guid]::NewGuid().ToString('N'))
        [void][IO.Directory]::CreateDirectory($empty)
        { New-QuietGitHubWorkflowMap -WorkspaceRoot $empty -OutputPath ([IO.Path]::Combine($empty, 'map.md')) } | Should -Throw -ExpectedMessage 'WorkflowMapNoWorkflows'
    }

    It 'describes a non-composite action by its type and appends the credits link' {
        & $write '.github/actions/node/action.yml' "name: node`nruns:`n  using: node20`n  main: index.js`n"
        & $write 'CREDITS.md' '# Credits'
        $markdown = (New-QuietGitHubWorkflowMap -WorkspaceRoot $root -OutputPath $output -Confirm:$false).Markdown
        $markdown | Should -Match 'Type · node20'
        $markdown | Should -Match ([regex]::Escape('../CREDITS.md'))
    }

    It 'refuses <Case>' -ForEach @(
        @{ Case = 'two action files in one directory'; Files = @(@('.github/actions/node/action.yml', "runs:`n  using: composite`n  steps: []`n"), @('.github/actions/node/action.yaml', "runs:`n  using: composite`n  steps: []`n")); Code = 'WorkflowMapDuplicateLocalPath: .github/actions/node' }
        @{ Case = 'a workflow without jobs'; Files = @(, @('.github/workflows/bad.yml', "on: push`n")); Code = 'WorkflowMapInvalidYaml: .github/workflows/bad.yml' }
        @{ Case = 'a dependency on an unknown job'; Files = @(, @('.github/workflows/needs.yml', "on: push`njobs:`n  a:`n    runs-on: x`n    needs: ghost`n")); Code = 'WorkflowMapUnknownJob: needs.yml/a needs ghost' }
        @{ Case = 'an action without runs'; Files = @(, @('.github/actions/node/action.yml', "name: node`n")); Code = 'WorkflowMapInvalidAction: node' }
    ) {
        foreach ($file in $Files) { & $write $file[0] $file[1] }
        { New-QuietGitHubWorkflowMap -WorkspaceRoot $root -OutputPath $output -Confirm:$false } | Should -Throw -ExpectedMessage $Code
    }
}
