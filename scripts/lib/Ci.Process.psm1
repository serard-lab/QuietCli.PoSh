function Initialize-CiConsoleEncoding {
    <#
    .SYNOPSIS
    Initializes UTF-8 only when the normal profile is absent or explicitly disabled, immediately before process I/O.
    #>
    $allHosts=if($PROFILE){$PROFILE.CurrentUserAllHosts}
    $currentHost=if($PROFILE){$PROFILE.CurrentUserCurrentHost}
    $disabled=@([Environment]::GetCommandLineArgs() | Where-Object {$_ -in @('-NoProfile','-nop')}).Count -gt 0
    if($disabled -or ((!$allHosts -or !(Test-Path -LiteralPath $allHosts)) -and (!$currentHost -or !(Test-Path -LiteralPath $currentHost)))){
        $encoding=[Text.UTF8Encoding]::new($false)
        [Console]::InputEncoding=$encoding;[Console]::OutputEncoding=$encoding;$script:OutputEncoding=$encoding
    }
}
function ConvertTo-CiArgument {
    <#
    .SYNOPSIS
    Quotes one value for a Start-Process argument string following the CommandLineToArgvW rules.
    .DESCRIPTION
    Start-Process joins an argument array with spaces and does not quote. This escapes embedded
    quotes, doubles the backslashes that precede a quote (or the closing quote), and wraps the
    value, so a path ending in a backslash or containing a quote cannot alter the argument vector.
    .PARAMETER Value
    Exact argument value.
    #>
    [CmdletBinding()]param([Parameter(Mandatory)][AllowEmptyString()][string]$Value)
    $builder=[Text.StringBuilder]::new('"')
    $backslashes=0
    foreach($character in $Value.ToCharArray()){
        if($character -eq '\'){$backslashes++;continue}
        if($character -eq '"'){[void]$builder.Append('\',($backslashes*2+1)).Append('"')}
        else{[void]$builder.Append('\',$backslashes).Append($character)}
        $backslashes=0
    }
    [void]$builder.Append('\',($backslashes*2)).Append('"')
    $builder.ToString()
}
function New-CiProcessInstance {
    [Diagnostics.Process]::new()
}
function Start-CiProcessInstance {
    param([Parameter(Mandatory)][Diagnostics.Process]$Process)
    $Process.Start()
}
function Invoke-DisposeCiProcessInstance {
    param([Parameter(Mandatory)][Diagnostics.Process]$Process)
    $Process.Dispose()
}
function Stop-CiProcessTree {
    # Best-effort cleanup: a tree that cannot be killed must not hide the outcome or error already being returned.
    param([Parameter(Mandatory)][Diagnostics.Process]$Process)
    try{$Process.Kill($true)}catch{$null = $_.Exception.Message; Write-Verbose ('Ignored cleanup or optional metadata error: ' + $_.Exception.Message)}
}
function Start-CiProcess {
    <#
    .SYNOPSIS
    Starts an owned asynchronous process with inherited streams and an exact argument vector.
    .PARAMETER FilePath
    Explicit executable; never resolved through an alias or shell.
    .PARAMETER ArgumentList
    Native argument vector, without shell quoting or interpolation.
    .PARAMETER WorkingDirectory
    Already prepared checkout used by the child.
    #>
    [CmdletBinding(SupportsShouldProcess)]
    param([Parameter(Mandatory)][string]$FilePath,[string[]]$ArgumentList,[string]$WorkingDirectory)
    if(!$PSCmdlet.ShouldProcess($FilePath,'Start owned process with inherited output streams')){return}
    Initialize-CiConsoleEncoding
    $application=Get-Command $FilePath -CommandType Application -ErrorAction Stop|Select-Object -First 1
    $start=[Diagnostics.ProcessStartInfo]::new($application.Source)
    $start.UseShellExecute=$false;$start.CreateNoWindow=$true;$start.WorkingDirectory=$WorkingDirectory
    foreach($argument in $ArgumentList){[void]$start.ArgumentList.Add($argument)}
    $process=New-CiProcessInstance;$process.StartInfo=$start
    try{if(!(Start-CiProcessInstance -Process $process)){throw 'CiProcessStartFailed'};$process}catch{Invoke-DisposeCiProcessInstance -Process $process;throw}
}
function Invoke-CiProcess {
    <#
    .SYNOPSIS
    Runs an explicit tool with asynchronous stream draining and an owned-process deadline.
    .DESCRIPTION
    Uses only PowerShell and System.Diagnostics. It never discovers or loads QuietCli modules,
    constructs a shell command, retains a full output capture, or retries a failed operation.
    .PARAMETER FilePath
    Native executable resolved as an application, never as a PowerShell alias or function.
    .PARAMETER ArgumentList
    Exact native argument vector.
    .PARAMETER WorkingDirectory
    Explicit working directory, defaulting to the caller's current location.
    .PARAMETER TimeoutSeconds
    Wall-clock deadline; only the owned process tree is terminated.
    .PARAMETER OnOutput
    Optional observer receiving a line record and State. Otherwise output streams to the CI log.
    .PARAMETER State
    Caller-owned progress or metadata state; it is never serialized by this function.
    .PARAMETER InputText
    Optional bounded stdin payload, excluded from returned metadata and logs.
    .PARAMETER MaxRecordChars
    Maximum unterminated record size, independent of total output volume.
    #>
    [CmdletBinding()]param(
        [Parameter(Mandatory)][string]$FilePath,
        [AllowEmptyCollection()][string[]]$ArgumentList=@(),
        [string]$WorkingDirectory=(Get-Location).Path,
        [ValidateRange(1,7200)][int]$TimeoutSeconds=600,
        [scriptblock]$OnOutput,
        $State,
        [AllowEmptyString()][string]$InputText,
        [ValidateRange(1024,1048576)][int]$MaxRecordChars=131072
    )
    Initialize-CiConsoleEncoding
    $application=Get-Command $FilePath -CommandType Application -ErrorAction Stop|Select-Object -First 1
    $start=[Diagnostics.ProcessStartInfo]::new($application.Source)
    $start.WorkingDirectory=$WorkingDirectory;$start.UseShellExecute=$false;$start.CreateNoWindow=$true
    $start.RedirectStandardOutput=$true;$start.RedirectStandardError=$true
    $start.RedirectStandardInput=$PSBoundParameters.ContainsKey('InputText')
    if($start.RedirectStandardInput){$start.StandardInputEncoding=[Text.UTF8Encoding]::new($false)}
    if($start.RedirectStandardInput -and [Text.Encoding]::UTF8.GetByteCount($InputText) -gt 16384){throw 'CiInputTooLarge'}
    $start.StandardOutputEncoding=[Text.Encoding]::UTF8;$start.StandardErrorEncoding=[Text.Encoding]::UTF8
    foreach($argument in $ArgumentList){$start.ArgumentList.Add($argument)}
    $emit={param($stream,$line)
        if($OnOutput){$null=& $OnOutput ([pscustomobject]@{Stream=$stream;Text=$line}) $State}
        elseif($stream -eq 'stderr'){[void][Console]::Error.WriteLineAsync($line).GetAwaiter().GetResult()}
        else{[void][Console]::Out.WriteLineAsync($line).GetAwaiter().GetResult()}
    }
    $process=[Diagnostics.Process]::new();$process.StartInfo=$start
    $watch=[Diagnostics.Stopwatch]::StartNew();$outcome='Success';$started=$false;$exitCode=-1
    try{
        $started=$process.Start()
        if($start.RedirectStandardInput){
            [void]$process.StandardInput.WriteAsync($InputText).WaitAsync([TimeSpan]::FromSeconds(5)).GetAwaiter().GetResult()
            [void]$process.StandardInput.FlushAsync().WaitAsync([TimeSpan]::FromSeconds(5)).GetAwaiter().GetResult()
            $process.StandardInput.Close()
        }
        $readers=@{stdout=$process.StandardOutput;stderr=$process.StandardError}
        $buffers=@{stdout=[char[]]::new(4096);stderr=[char[]]::new(4096)}
        $pending=@{stdout='';stderr=''}
        $tasks=@{stdout=$readers.stdout.ReadAsync($buffers.stdout,0,4096);stderr=$readers.stderr.ReadAsync($buffers.stderr,0,4096)}
        while($tasks.Count){
            if($watch.Elapsed.TotalSeconds -gt $TimeoutSeconds){if(!$process.HasExited){$process.Kill($true)};$outcome='Timeout';break}
            foreach($stream in @($tasks.Keys)){
                if(!$tasks[$stream].IsCompleted){continue}
                $count=$tasks[$stream].GetAwaiter().GetResult()
                if(!$count){if($pending[$stream].Length){& $emit $stream $pending[$stream]};$tasks.Remove($stream);continue}
                $text=$pending[$stream]+[string]::new($buffers[$stream],0,$count)
                while(($newline=$text.IndexOf("`n",[StringComparison]::Ordinal)) -ge 0){
                    if($newline -gt $MaxRecordChars){throw 'CiRecordTooLarge'}
                    & $emit $stream $text.Substring(0,$newline).TrimEnd("`r")
                    $text=$text.Substring($newline+1)
                }
                if($text.Length -gt $MaxRecordChars){throw 'CiRecordTooLarge'}
                $pending[$stream]=$text
                $tasks[$stream]=$readers[$stream].ReadAsync($buffers[$stream],0,4096)
            }
            if($tasks.Count){[void][Threading.Tasks.Task]::Delay(5).GetAwaiter().GetResult()}
        }
        if(!$process.HasExited){
            try{[void]$process.WaitForExitAsync().WaitAsync([TimeSpan]::FromSeconds(3)).GetAwaiter().GetResult()}
            catch [TimeoutException]{if($outcome -ne 'Timeout'){throw}}
        }
        if($process.HasExited){$exitCode=$process.ExitCode}
        if($exitCode -ne 0 -and $outcome -eq 'Success'){$outcome='Failed'}
        [pscustomobject]@{FilePath=$application.Source;Outcome=$outcome;ExitCode=$exitCode;ElapsedMs=$watch.Elapsed.TotalMilliseconds}
    }finally{if($started -and !$process.HasExited){Stop-CiProcessTree -Process $process};$process.Dispose()}
}

Export-ModuleMember -Function 'Initialize-CiConsoleEncoding','ConvertTo-CiArgument','Start-CiProcess','Invoke-CiProcess'
