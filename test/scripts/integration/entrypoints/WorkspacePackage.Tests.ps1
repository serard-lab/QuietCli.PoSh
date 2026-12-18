#requires -Version 7.6
#ScriptsImpact: RequiresBuild
# Workspace packaging end to end, on the built checkout: New-WorkspacePackage.ps1 records the source evidence of every
# catalogued project, and Verify-Distribution.ps1 imports only the extracted business modules, in a fresh pwsh, outside
# the checkout. Test-WorkspacePackage.Tests.ps1 covers the verification rules on synthetic packages.
BeforeAll {
    Import-Module ([IO.Path]::Combine($PSScriptRoot,'..','..','support','TestWorkspace.psm1')) -Force -DisableNameChecking -ErrorAction Stop
    $null=Import-QuietTestLibrary -Name 'Common'
    $script:root=Get-QuietTestWorkspaceRoot
    $script:scripts=Get-QuietTestScriptsRoot
    $script:source=Get-QuietWorkspaceIdentity $script:root
    # A relative output resolves against the current location, as from a terminal.
    Push-Location -LiteralPath $TestDrive
    try{$script:packaged=@(& ([IO.Path]::Combine($script:scripts,'New-WorkspacePackage.ps1')) -WorkspaceRoot $script:root -OutputDirectory 'packages' -Confirm:$false)}finally{Pop-Location}
    $script:packages=[IO.Path]::Combine($TestDrive,'packages')
}

Describe 'New-WorkspacePackage.ps1' {
    It 'packages every catalogued project, unpublished, with the evidence of its source' {
        @($script:packaged.Module)|Should -Be @($script:source.Projects.Name)
        @($script:packaged|Where-Object Published)|Should -BeNullOrEmpty
        foreach($project in $script:source.Projects){
            $manifest=Get-Content -LiteralPath ([IO.Path]::Combine($script:packages,$project.Name+'.manifest.json')) -Raw -Encoding utf8|ConvertFrom-Json
            $manifest.Revision|Should -BeExactly $script:source.Repository.Revision
            $manifest.Tree|Should -BeExactly $script:source.Repository.Tree
            $manifest.Dirty|Should -Be $script:source.Repository.Dirty
            $manifest.SourceSHA256|Should -BeExactly $project.SourceSHA256 -Because $project.Name
        }
    }

    It 'writes no internal source lock into the checkout' {
        Test-Path -LiteralPath ([IO.Path]::Combine($script:root,'repositories.lock.json'))|Should -BeFalse
    }

    It 'refuses an existing output directory' {
        {& ([IO.Path]::Combine($script:scripts,'New-WorkspacePackage.ps1')) -WorkspaceRoot $script:root -OutputDirectory $script:packages -Confirm:$false}|Should -Throw -ExpectedMessage 'PackageOutputAlreadyExists'
    }
}

Describe 'Verify-Distribution.ps1' {
    It 'verifies the set and imports exactly the business modules, with their handlers, outside the checkout' {
        $extraction=[IO.Path]::Combine($TestDrive,'extracted-'+[guid]::NewGuid().ToString('N'))
        $run=Invoke-QuietTestScript -ScriptPath ([IO.Path]::Combine($script:scripts,'Verify-Distribution.ps1')) -ArgumentList @('-PackageDirectory',$script:packages,'-ExtractionDirectory',$extraction,'-TestImport') -TimeoutSeconds 600
        $run.ExitCode|Should -Be 0 -Because ($run.Output+$run.Error)
        $report=@($run.Output -split "`r?`n"|Where-Object {$_.StartsWith('{')})[-1]|ConvertFrom-Json
        $report.Verified|Should -BeTrue
        @($report.ImportedModules)|Should -Be @(Get-QuietWorkspaceProjects $script:root|Where-Object {!$_.IsTest}|ForEach-Object Name)
        $report.Handlers|Should -BeGreaterOrEqual 1
    }
}
