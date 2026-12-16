#requires -Version 7.6
Import-Module ([IO.Path]::Combine($PSScriptRoot,'Ci.Process.psm1')) -DisableNameChecking -ErrorAction Stop

function ConvertFrom-QuietWslIni {
    <#
    .SYNOPSIS
    Reads a WSL configuration template into its ordered settings, {Section, Key, Value}, and rejects anything else.
    .DESCRIPTION
    A line is blank, a comment starting with # or ;, a [section] header, or key=value inside a section. Section and key
    names are letters, digits, '.', '_' or '-'; the value is the trimmed text after the first '=' and holds no control
    character. A key before any section, a key set twice in one section (ignoring case) or any other line fails with
    the template name and the line number.
    .PARAMETER Text
    Template text.
    .PARAMETER Name
    Template name used in errors.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][AllowEmptyString()][string]$Text,[Parameter(Mandatory)][string]$Name)
    $settings=[Collections.Generic.List[object]]::new()
    $seen=[Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    $section=$null
    $lines=$Text -split '\r?\n'
    for($index=0;$index -lt $lines.Count;$index++){
        $line=$lines[$index].Trim()
        if($line.Length -eq 0 -or $line.StartsWith('#') -or $line.StartsWith(';')){continue}
        $header=[regex]::Match($line,'\A\[([A-Za-z0-9._-]+)\]\z')
        if($header.Success){$section=$header.Groups[1].Value;continue}
        $setting=[regex]::Match($line,'\A([A-Za-z0-9._-]+)\s*=\s*([^\x00-\x1F\x7F]*)\z')
        if(!$setting.Success -or $null -eq $section -or !$seen.Add($section+'/'+$setting.Groups[1].Value)){throw ('WslTemplateInvalid: '+$Name+': line '+($index+1))}
        $settings.Add([pscustomobject]@{Section=$section;Key=$setting.Groups[1].Value;Value=$setting.Groups[2].Value})
    }
    $settings.ToArray()
}

function Get-QuietWslTemplateText {
    <#
    .SYNOPSIS
    Returns the text a WSL template writes to its target: the whole template, comments included, with LF line endings.
    .DESCRIPTION
    The template is validated by ConvertFrom-QuietWslIni first. CRLF becomes LF and the text ends with LF unless it is
    empty. Nothing is merged: WSL applies its own default to every key the template does not set.
    .PARAMETER Path
    Template file.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Path)
    $text=[IO.File]::ReadAllText($Path)
    $null=ConvertFrom-QuietWslIni -Text $text -Name ([IO.Path]::GetFileName($Path))
    $text=$text.Replace("`r`n","`n")
    if($text.Length -and !$text.EndsWith("`n")){$text+="`n"}
    $text
}

function Get-QuietWslTemplate {
    <#
    .SYNOPSIS
    Lists the WSL templates of a checkout: {Kind, Name, Path}, Windows first, then distributions in ordinal order.
    .DESCRIPTION
    .wsl/wsl.conf.tpl is the template of the Windows .wslconfig (Kind Windows). Each .wsl/<distribution>.wsl.conf is
    the template of /etc/wsl.conf in that distribution (Kind Distribution); a distribution name is a letter or digit
    followed by letters, digits, '.', '_' or '-'. Other files are ignored.
    .PARAMETER WorkspaceRoot
    Checkout holding the .wsl directory.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$WorkspaceRoot)
    $directory=[IO.Path]::Combine($WorkspaceRoot,'.wsl')
    if(![IO.Directory]::Exists($directory)){throw ('WslTemplateDirectoryMissing: '+$directory)}
    $windows=[IO.Path]::Combine($directory,'wsl.conf.tpl')
    if([IO.File]::Exists($windows)){[pscustomobject]@{Kind='Windows';Name='Windows';Path=$windows}}
    $suffix='.wsl.conf'
    $files=[string[]]@([IO.Directory]::GetFiles($directory) | ForEach-Object {[IO.Path]::GetFileName($_)} | Where-Object {$_.EndsWith($suffix,[StringComparison]::Ordinal)})
    [Array]::Sort($files,[StringComparer]::Ordinal)
    foreach($file in $files){
        $name=$file.Substring(0,$file.Length-$suffix.Length)
        if($name -cnotmatch '\A[A-Za-z0-9][A-Za-z0-9._-]*\z'){throw ('WslTemplateNameInvalid: '+$file)}
        [pscustomobject]@{Kind='Distribution';Name=$name;Path=[IO.Path]::Combine($directory,$file)}
    }
}

function Get-QuietWslDistributionCompletion {
    <#
    .SYNOPSIS
    Returns the distributions that have a .wsl/<distribution>.wsl.conf template and start with a typed word, ignoring
    case, for the Tab completion of -Distribution. Returns nothing when the checkout has no .wsl directory.
    .PARAMETER WorkspaceRoot
    Checkout holding the .wsl directory.
    .PARAMETER WordToComplete
    Text typed so far; empty completes every distribution.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$WorkspaceRoot,[AllowEmptyString()][string]$WordToComplete='')
    if(![IO.Directory]::Exists([IO.Path]::Combine($WorkspaceRoot,'.wsl'))){return}
    @(Get-QuietWslTemplate -WorkspaceRoot $WorkspaceRoot) |
        Where-Object {$_.Kind -ceq 'Distribution' -and $_.Name.StartsWith($WordToComplete,[StringComparison]::OrdinalIgnoreCase)} |
        ForEach-Object {$_.Name}
}

function Invoke-QuietWslCommand {
    <#
    .SYNOPSIS
    Runs wsl.exe with UTF-8 messages and returns {Outcome, ExitCode, Output, Error}: its standard output lines and the
    first line of its standard error.
    .PARAMETER ArgumentList
    Exact wsl.exe argument vector.
    .PARAMETER InputText
    Optional standard input.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][string[]]$ArgumentList,[AllowEmptyString()][string]$InputText)
    $state=[pscustomobject]@{Output=[Collections.Generic.List[string]]::new();Error=$null}
    $parameters=@{FilePath='wsl.exe';ArgumentList=$ArgumentList;TimeoutSeconds=300;State=$state;OnOutput={param($record,$state)
        # wsl.exe writes its own messages in UTF-16 unless WSL_UTF8 is set; dropping NUL keeps an old wsl.exe readable.
        $text=$record.Text.Replace([string][char]0,'')
        if($record.Stream -ceq 'stdout'){$state.Output.Add($text)}elseif($null -eq $state.Error -and $text.Trim().Length){$state.Error=$text.Trim()}
    }}
    if($PSBoundParameters.ContainsKey('InputText')){$parameters.InputText=$InputText}
    $previous=$env:WSL_UTF8
    $env:WSL_UTF8='1'
    try{$result=Invoke-CiProcess @parameters}
    catch [Management.Automation.CommandNotFoundException]{throw 'WslUnavailable: wsl.exe was not found.'}
    finally{$env:WSL_UTF8=$previous}
    [pscustomobject]@{Outcome=$result.Outcome;ExitCode=$result.ExitCode;Output=[string[]]$state.Output.ToArray();Error=$state.Error}
}

function Get-QuietWslDistribution {
    <#
    .SYNOPSIS
    Returns the names of the WSL distributions registered for the current user.
    #>
    [CmdletBinding()]
    param()
    $result=Invoke-QuietWslCommand -ArgumentList @('--list','--quiet')
    if($result.Outcome -cne 'Success'){throw ('WslListFailed: exit '+$result.ExitCode+': '+$result.Error)}
    [string[]]@($result.Output | ForEach-Object {$_.Trim()} | Where-Object {$_.Length})
}

function Stop-QuietWslDistribution {
    <#
    .SYNOPSIS
    Terminates a running WSL distribution (wsl.exe --terminate); a stopped one stays stopped.
    .PARAMETER Distribution
    Registered distribution name.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Distribution)
    $result=Invoke-QuietWslCommand -ArgumentList @('--terminate',$Distribution)
    if($result.Outcome -cne 'Success'){throw ('WslDistributionStopFailed: '+$Distribution+': exit '+$result.ExitCode+': '+$result.Error)}
}

function Read-QuietWslDistributionFile {
    <#
    .SYNOPSIS
    Returns the text of a file inside a WSL distribution, read as root, or $null when the file does not exist.
    .DESCRIPTION
    Lines are joined with LF and the text ends with LF unless the file is empty.
    .PARAMETER Distribution
    Registered distribution name.
    .PARAMETER Path
    Absolute path inside the distribution.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Distribution,[Parameter(Mandatory)][string]$Path)
    $script='if [ -e "$1" ]; then exec cat -- "$1"; fi; exit 3'
    $result=Invoke-QuietWslCommand -ArgumentList @('--distribution',$Distribution,'--user','root','--exec','sh','-c',$script,'sh',$Path)
    if($result.ExitCode -eq 3){return}
    if($result.Outcome -cne 'Success'){throw ('WslDistributionReadFailed: '+$Distribution+': exit '+$result.ExitCode+': '+$result.Error)}
    if(!$result.Output.Count){return ''}
    ($result.Output -join "`n")+"`n"
}

function Write-QuietWslDistributionFile {
    <#
    .SYNOPSIS
    Replaces a file inside a WSL distribution, as root, after copying an existing one to a backup path.
    .DESCRIPTION
    The text goes to a sibling file through standard input, then is renamed over the target, so a failed write leaves
    the previous file in place. An existing backup is never replaced: the write then fails.
    .PARAMETER Distribution
    Registered distribution name.
    .PARAMETER Path
    Absolute path inside the distribution.
    .PARAMETER Text
    New content, at most 16 KiB.
    .PARAMETER Backup
    Absolute path that receives a copy of the existing file.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Distribution,[Parameter(Mandatory)][string]$Path,[Parameter(Mandatory)][AllowEmptyString()][string]$Text,[Parameter(Mandatory)][string]$Backup)
    $script='set -e; if [ -e "$1" ]; then [ ! -e "$2" ]; cp -p -- "$1" "$2"; fi; cat > "$1.quiet-new"; mv -f -- "$1.quiet-new" "$1"'
    $result=Invoke-QuietWslCommand -ArgumentList @('--distribution',$Distribution,'--user','root','--exec','sh','-c',$script,'sh',$Path,$Backup) -InputText $Text
    if($result.Outcome -cne 'Success'){throw ('WslDistributionWriteFailed: '+$Distribution+': exit '+$result.ExitCode+': '+$result.Error)}
}

function Read-QuietWslWindowsFile {
    <#
    .SYNOPSIS
    Returns the text of a Windows file, or $null when it does not exist.
    .PARAMETER Path
    File to read.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Path)
    if([IO.File]::Exists($Path)){[IO.File]::ReadAllText($Path)}
}

function Write-QuietWslWindowsFile {
    <#
    .SYNOPSIS
    Replaces a Windows file with UTF-8 text after copying an existing one to a backup path.
    .DESCRIPTION
    The text goes to a sibling file, then is renamed over the target, so a failed write leaves the previous file. An
    existing backup is never replaced: the write then fails.
    .PARAMETER Path
    Target file.
    .PARAMETER Text
    New content.
    .PARAMETER Backup
    File that receives a copy of the existing target.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Path,[Parameter(Mandatory)][AllowEmptyString()][string]$Text,[Parameter(Mandatory)][string]$Backup)
    if([IO.File]::Exists($Path)){[IO.File]::Copy($Path,$Backup)}
    $next=$Path+'.quiet-new'
    [IO.File]::WriteAllText($next,$Text,[Text.UTF8Encoding]::new($false))
    [IO.File]::Move($next,$Path,$true)
}

function Invoke-QuietScriptSetWslConfiguration {
    <#
    .SYNOPSIS
    Copies the WSL templates of a checkout to the Windows .wslconfig and to /etc/wsl.conf of each distribution.
    .DESCRIPTION
    .wsl/wsl.conf.tpl replaces <UserProfile>/.wslconfig; .wsl/<distribution>.wsl.conf replaces /etc/wsl.conf of that
    distribution, written as root through wsl.exe. Each template is validated, then copied whole by
    Get-QuietWslTemplateText, comments included and with LF line endings; nothing is merged, since WSL applies its own
    default to every key a template does not set. A file that would not change is not written. A file that changes is
    first copied to <file>.<UTC stamp>.bak. A distribution that has a template but is not registered is reported
    Missing, unless it was named, which fails. Reading a distribution starts it. Returns one {Kind, Name, Target, Outcome, Restart} per
    template applied or found missing; a change declined by -WhatIf or -Confirm returns nothing. Target is the
    .wslconfig path or <distribution>:/etc/wsl.conf, Outcome is Created, Updated, Unchanged or Missing, and Restart the
    command that applies a change.
    .PARAMETER WorkspaceRoot
    Checkout holding the .wsl directory; defaults to this checkout.
    .PARAMETER Scope
    All (default), Windows or Distributions.
    .PARAMETER Distribution
    Only these distributions; each needs its template and must be registered.
    .PARAMETER UserProfile
    Folder holding .wslconfig; defaults to the user profile.
    #>
    [CmdletBinding(SupportsShouldProcess)]
    param(
        [string]$WorkspaceRoot=[IO.Path]::GetDirectoryName([IO.Path]::GetDirectoryName($PSScriptRoot)),
        [ValidateSet('All','Windows','Distributions',IgnoreCase=$false)][string]$Scope='All',
        [ValidatePattern('\A[A-Za-z0-9][A-Za-z0-9._-]*\z')][string[]]$Distribution=@(),
        [string]$UserProfile=[Environment]::GetFolderPath('UserProfile')
    )
    $templates=@(Get-QuietWslTemplate -WorkspaceRoot $WorkspaceRoot)
    $work=[Collections.Generic.List[object]]::new()
    if($Scope -cin @('All','Windows')){
        $windows=@($templates | Where-Object {$_.Kind -ceq 'Windows'})
        if(!$windows.Count -and $Scope -ceq 'Windows'){throw 'WslTemplateMissing: wsl.conf.tpl'}
        foreach($template in $windows){
            $path=[IO.Path]::Combine($UserProfile,'.wslconfig')
            $work.Add([pscustomobject]@{Template=$template;Path=$path;Target=$path;Restart='wsl.exe --shutdown';Missing=$false})
        }
    }
    if($Scope -cin @('All','Distributions')){
        $chosen=@($templates | Where-Object {$_.Kind -ceq 'Distribution'})
        foreach($name in $Distribution){if(@($chosen | Where-Object {$_.Name -ceq $name}).Count -eq 0){throw ('WslTemplateMissing: '+$name+'.wsl.conf')}}
        if($Distribution.Count){$chosen=@($chosen | Where-Object {$Distribution -ccontains $_.Name})}
        $registered=@(if($chosen.Count){Get-QuietWslDistribution})
        foreach($template in $chosen){
            $missing=$registered -cnotcontains $template.Name
            if($missing -and $Distribution.Count){throw ('WslDistributionMissing: '+$template.Name)}
            $path='/etc/wsl.conf'
            $work.Add([pscustomobject]@{Template=$template;Path=$path;Target=$template.Name+':'+$path;Restart='wsl.exe --terminate '+$template.Name;Missing=$missing})
        }
    }
    $stamp=[DateTime]::UtcNow.ToString('yyyyMMdd\THHmmss\Z',[Globalization.CultureInfo]::InvariantCulture)
    foreach($item in $work){
        $template=$item.Template
        $windowsTarget=$template.Kind -ceq 'Windows'
        $report=[pscustomobject]@{Kind=$template.Kind;Name=$template.Name;Target=$item.Target;Outcome='Missing';Restart=$null}
        if($item.Missing){$report;continue}
        $text=Get-QuietWslTemplateText -Path $template.Path
        $current=if($windowsTarget){Read-QuietWslWindowsFile -Path $item.Path}else{Read-QuietWslDistributionFile -Distribution $template.Name -Path $item.Path}
        if($null -ne $current -and $text -ceq $current){$report.Outcome='Unchanged';$report;continue}
        $backup=$item.Path+'.'+$stamp+'.bak'
        $action=if($null -eq $current){'Create from '+$template.Path}else{'Replace with '+$template.Path+' after a backup to '+$backup}
        if(!$PSCmdlet.ShouldProcess($item.Target,$action)){continue}
        if($windowsTarget){Write-QuietWslWindowsFile -Path $item.Path -Text $text -Backup $backup}
        else{Write-QuietWslDistributionFile -Distribution $template.Name -Path $item.Path -Text $text -Backup $backup}
        $report.Outcome=if($null -eq $current){'Created'}else{'Updated'}
        $report.Restart=$item.Restart
        $report
    }
}

Export-ModuleMember -Function ConvertFrom-QuietWslIni,Get-QuietWslDistributionCompletion,Get-QuietWslTemplateText,Get-QuietWslTemplate,Get-QuietWslDistribution,Stop-QuietWslDistribution,Read-QuietWslDistributionFile,Write-QuietWslDistributionFile,Invoke-QuietScriptSetWslConfiguration
