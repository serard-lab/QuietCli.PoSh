#requires -Version 7.6

BeforeAll {
    Import-Module ([IO.Path]::Combine($PSScriptRoot,'..','..','support','TestWorkspace.psm1')) -DisableNameChecking -ErrorAction Stop
    $source=Get-QuietTestScriptsRoot
    $scripts=[IO.Path]::Combine($TestDrive,'scripts')
    $library=[IO.Path]::Combine($scripts,'lib')
    $null=New-Item -Path $library -ItemType Directory -Force
    foreach($name in 'RunProfiler.psm1','RunEncoding.psm1'){
        Copy-Item -LiteralPath ([IO.Path]::Combine($source,'lib',$name)) -Destination $library
    }
    $null=New-QuietTestFile ([IO.Path]::Combine($scripts,'Initialize-Profilers.ps1')) @'
[CmdletBinding(SupportsShouldProcess)]
param($OutputDirectory,$Module)
if($PSBoundParameters['Confirm']){throw 'UnexpectedProfilerConfirmation'}
@{ProfilerModulePath=[IO.Path]::Combine($OutputDirectory,$Module+'.psd1')}
'@
    $fixtureModule=Import-Module ([IO.Path]::Combine($library,'RunProfiler.psm1')) -PassThru -DisableNameChecking -ErrorAction Stop
}

AfterAll {
    if($fixtureModule){Remove-Module -ModuleInfo $fixtureModule -Force}
}

Describe 'Invoke-QuietProfiledTestCommand' {
    It 'keeps tests in the tracing process, returns their output, and restores the worker environment' {
        Mock Invoke-RunProfiled -ModuleName RunProfiler {
            & $ScriptBlock
            $null=New-Item -Path $OutputDirectory -ItemType Directory -Force
            $path=[IO.Path]::Combine($OutputDirectory,$Label+'.profile.json')
            [IO.File]::WriteAllText($path,'{}',[Text.UTF8Encoding]::new($false))
            $path
        }
        $before=$env:QUIETCLI_TEST_CASE_WORKER
        try{
            $env:QUIETCLI_TEST_CASE_WORKER='previous-worker'
            $result=Invoke-QuietProfiledTestCommand -TestCommand {"worker=$env:QUIETCLI_TEST_CASE_WORKER"; 'summary'} -WorkspaceRoot $TestDrive -RunDirectory $TestDrive -Suite Box
            $env:QUIETCLI_TEST_CASE_WORKER|Should -BeExactly 'previous-worker'
        }finally{$env:QUIETCLI_TEST_CASE_WORKER=$before}
        $result.Output|Should -BeExactly @('worker=1','summary')
        $result.Profiling.State|Should -BeExactly 'Success'
        $result.Profiling.Companion|Should -BeExactly 'Box'
        $result.Profiling.Report|Should -BeExactly ([IO.Path]::Combine($TestDrive,'profiling','Box.profile.json'))
        Should -Invoke Invoke-RunProfiled -ModuleName RunProfiler -Exactly -Times 1 -ParameterFilter {
            $Label -ceq 'Box' -and $ProfilerModulePath -ceq [IO.Path]::Combine($TestDrive,'.cache','profilers','profiler.psd1')
        }
    }

    It 'requires a written trace before reporting success and restores the worker environment on failure' {
        Mock Invoke-RunProfiled -ModuleName RunProfiler { [IO.Path]::Combine($OutputDirectory,'missing.json') }
        $before=$env:QUIETCLI_TEST_CASE_WORKER
        {Invoke-QuietProfiledTestCommand -TestCommand {'summary'} -WorkspaceRoot $TestDrive -RunDirectory $TestDrive -Suite Box} | Should -Throw '*CompanionProfilingReportMissing*'
        $env:QUIETCLI_TEST_CASE_WORKER|Should -Be $before
    }
}

Describe 'Resolve-RunProfilerModule' {
    BeforeAll {
        $newManifest={param([string]$Version)
            New-QuietTestFile ([IO.Path]::Combine($TestDrive,'profiler-'+[guid]::NewGuid().ToString('N'),'Profiler','Profiler.psd1')) "@{ ModuleVersion = '$Version'; RootModule = 'Profiler.psm1' }"
        }
    }
    BeforeEach {
        $saved=$env:QUIETCLI_PROFILER_MODULE
        $env:QUIETCLI_PROFILER_MODULE=$null
    }
    AfterEach {
        $env:QUIETCLI_PROFILER_MODULE=$saved
    }

    It 'accepts an explicit pinned manifest and returns its full path' {
        $path=& $newManifest '4.3.0'
        $relative=[IO.Path]::GetRelativePath((Get-Location).ProviderPath,$path)
        Resolve-RunProfilerModule -Path $relative|Should -BeExactly $path
    }

    It 'rejects another Profiler version' {
        $path=& $newManifest '4.2.0'
        {Resolve-RunProfilerModule -Path $path}|Should -Throw -ExpectedMessage 'RunProfilerVersionMismatch: expected 4.3.0, found 4.2.0'
    }

    It 'uses QUIETCLI_PROFILER_MODULE when no path is given' {
        $env:QUIETCLI_PROFILER_MODULE=& $newManifest '4.3.0'
        Resolve-RunProfilerModule|Should -BeExactly $env:QUIETCLI_PROFILER_MODULE
    }

    It 'prefers an explicit path over the environment' {
        $env:QUIETCLI_PROFILER_MODULE=& $newManifest '4.2.0'
        $explicit=& $newManifest '4.3.0'
        Resolve-RunProfilerModule -Path $explicit|Should -BeExactly $explicit
    }

    It 'explains how to install the profiler when the selected manifest is missing' {
        {Resolve-RunProfilerModule -Path ([IO.Path]::Combine($TestDrive,'missing','Profiler.psd1'))}|Should -Throw -ExpectedMessage 'RunProfilerNotFound: run scripts/Initialize-Profilers.ps1*'
        $env:QUIETCLI_PROFILER_MODULE=[IO.Path]::Combine($TestDrive,'also-missing.psd1')
        {Resolve-RunProfilerModule}|Should -Throw -ExpectedMessage 'RunProfilerNotFound*'
    }

    It 'does not accept a directory as the manifest' {
        $directory=[IO.Path]::Combine($TestDrive,'not-a-file-'+[guid]::NewGuid().ToString('N'))
        [void][IO.Directory]::CreateDirectory($directory)
        {Resolve-RunProfilerModule -Path $directory}|Should -Throw -ExpectedMessage 'RunProfilerNotFound*'
    }
}
