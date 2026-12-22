$RqmTimeoutMinutes = 30
$RqmSettleSeconds = 60
$RqmStallSeconds = 60
# Only admins can write here, so nothing can swap an installer between the check and its start.
$RqmDownloads = "$env:ProgramFiles\Requiem Optimizer\downloads"

function Write-RqmLog([string]$Text) {
    if (-not $RqmLogPath) { return }
    $safe = $Text -replace [regex]::Escape($env:USERNAME), '%USERNAME%'
    Add-Content -LiteralPath $RqmLogPath -Encoding UTF8 -Value "$(Get-Date -Format 'HH:mm:ss') $safe"
}

# winget draws spinners and progress bars, they only bury the useful lines.
function Get-RqmLogText([string]$Text) {
    @($Text -split '[\r\n]+' | Where-Object { $_ -match '\w' -and $_ -notmatch '[\u2588-\u2592]' } | ForEach-Object { $_.Trim() }) -join "`r`n"
}

# Downloads in the background and tells $RqmTick how far it is, in the words Read-RqmWingetProgress knows.
function Receive-RqmFile([string]$Url, [string]$Path) {
    $request = [Net.WebRequest]::Create($Url)
    $file = [IO.File]::Create($Path)
    try {
        $clock = [Diagnostics.Stopwatch]::StartNew()
        $task = $request.GetResponseAsync()
        $response = $null
        $size = $last = 0
        while ($true) {
            if ($task.IsCompleted) {
                if ($response) { [void]$task.GetAwaiter().GetResult(); break }
                $response = $task.GetAwaiter().GetResult()
                $size = $response.ContentLength
                $task = $response.GetResponseStream().CopyToAsync($file, 1MB)
            }
            if ($file.Position -ne $last) { $last = $file.Position; $clock.Restart() }
            if ($clock.Elapsed.TotalSeconds -gt $RqmStallSeconds) { throw "no answer: $Url" }
            if ($RqmTick) { & $RqmTick 'install' $(if ($size -gt 0) { "$last B / $size B" }) }
            Start-Sleep -Milliseconds 40
        }
        if ($size -gt 0) {
            if ($file.Length -ne $size) { throw "cut off: $Url" }
            if ($RqmTick) { & $RqmTick 'install' "$size B / $size B" }
        }
    }
    finally {
        $request.Abort()
        if ($response) { $response.Dispose() }
        $file.Dispose()
    }
}

function Save-RqmDownload([string]$Url, [string]$Path, [string]$Sha256) {
    Receive-RqmFile $Url $Path
    if ((Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash -ne $Sha256) {
        Remove-Item -LiteralPath $Path
        throw "hash mismatch: $Url"
    }
}

# A finished process can leave its output file open for a moment, a plain read would fail then.
function Read-RqmFile([string]$Path) {
    $reader = New-Object IO.StreamReader (New-Object IO.FileStream $Path, 'Open', 'Read', 'ReadWrite, Delete')
    try { $reader.ReadToEnd() } finally { $reader.Dispose() }
}

# The usual winget.exe lies in a folder any program can write to. This one only Windows can change.
function Get-RqmWingetPath {
    Get-AppxPackage Microsoft.DesktopAppInstaller |
        Where-Object { $_.PackageFamilyName -eq 'Microsoft.DesktopAppInstaller_8wekyb3d8bbwe' -and $_.InstallLocation -like "$env:ProgramFiles\WindowsApps\*" } |
        ForEach-Object { "$($_.InstallLocation)\winget.exe" } | Where-Object { Test-Path -LiteralPath $_ } | Select-Object -First 1
}

# Older versions do not know --disable-interactivity.
function Test-RqmWingetVersion([string]$Text) { $Text -match 'v(\d+\.\d+)' -and [version]$Matches[1] -ge [version]'1.4' }

function Test-RqmWinget {
    if (-not (Get-RqmWingetPath)) { return $false }
    try { Test-RqmWingetVersion (Invoke-RqmWinget @('--version')).Output } catch { Write-RqmLog "winget: $_"; $false }
}

function Get-RqmWingetError([int]$Code) {
    switch -Regex ('{0:X8}' -f $Code) {
        '^80072|^8A150008$|^8A15000F$|^8A150107$' { return 'err.network' }
        '^8A150011$' { return 'err.hash' }
        '^8A15010[123]$' { return 'err.busy' }
        '^8A150105$' { return 'err.disk' }
        '^8A15010[9AB]$' { return 'err.reboot' }
    }
    'err.unknown'
}

# Waits in short steps and tells $RqmTick what goes on, so the screen can keep moving.
function Wait-RqmProcess($Process, [string]$Doing, [string]$File) {
    [void]$Process.Handle # without this PowerShell 5.1 loses the exit code
    $clock = [Diagnostics.Stopwatch]::StartNew()
    while (-not $Process.HasExited) {
        if ($RqmTick) { if ($File) { & $RqmTick $Doing (Read-RqmFile $File) } else { & $RqmTick $Doing } }
        Start-Sleep -Milliseconds 40
        if ($clock.Elapsed.TotalMinutes -gt $RqmTimeoutMinutes) {
            taskkill.exe /PID $Process.Id /T /F | Out-Null
            throw "winget: no answer for $RqmTimeoutMinutes minutes"
        }
    }
}

# winget holds its progress back until the end when it writes to a file. In a console it does not,
# so a hidden console runs it and copies its screen to a file. No double quotes: this is a command line.
$RqmConsoleScript = @'
$ErrorActionPreference = 'Stop'
$raw = $Host.UI.RawUI
$raw.BufferSize = New-Object Management.Automation.Host.Size 160, 500
$p = Start-Process $env:RQM_PROGRAM -ArgumentList $env:RQM_ARGUMENTS -NoNewWindow -PassThru
$null = $p.Handle
do {
    $done = $p.WaitForExit(200)
    $y = $raw.CursorPosition.Y
    $cells = $raw.GetBufferContents((New-Object Management.Automation.Host.Rectangle 0, 0, 159, $y))
    $lines = for ($r = 0; $r -le $y; $r++) { (-join $(for ($c = 0; $c -lt 160; $c++) { $cells[$r, $c].Character })).TrimEnd() }
    try { [IO.File]::WriteAllBytes($env:RQM_SCREEN, [Text.Encoding]::UTF8.GetBytes($lines -join [Environment]::NewLine)) } catch { if ($done) { throw } }
} until ($done)
exit $p.ExitCode
'@

function Invoke-RqmConsole([string]$Program, [string[]]$Arguments) {
    $screen = [IO.Path]::GetTempFileName()
    try {
        $env:RQM_PROGRAM = $Program
        $env:RQM_ARGUMENTS = "$Arguments"
        $env:RQM_SCREEN = $screen
        $p = Start-Process "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe" -WindowStyle Hidden -PassThru -ErrorAction Stop `
            -ArgumentList '-NoProfile', '-Command', "`"$RqmConsoleScript`""
        Wait-RqmProcess $p 'install' $screen
        [pscustomobject]@{ Code = $p.ExitCode; Output = Read-RqmFile $screen }
    }
    finally {
        Remove-Item Env:RQM_PROGRAM, Env:RQM_ARGUMENTS, Env:RQM_SCREEN -ErrorAction SilentlyContinue
        Remove-Item -LiteralPath $screen -ErrorAction SilentlyContinue
    }
}

function Invoke-RqmProgram([string]$Program, $Arguments, [string]$Doing) {
    $out = [IO.Path]::GetTempFileName()
    $err = [IO.Path]::GetTempFileName()
    try {
        $p = Start-Process $Program -ArgumentList $Arguments -NoNewWindow -PassThru -RedirectStandardOutput $out -RedirectStandardError $err -ErrorAction Stop
        Wait-RqmProcess $p $Doing
        [pscustomobject]@{ Code = $p.ExitCode; Output = (Read-RqmFile $out) + (Read-RqmFile $err) }
    }
    finally { Remove-Item -LiteralPath $out, $err -ErrorAction SilentlyContinue }
}

function Invoke-RqmWinget([string[]]$Arguments) {
    $winget = Get-RqmWingetPath
    $r = if ($Arguments[0] -eq 'install') { Invoke-RqmConsole $winget $Arguments } else { Invoke-RqmProgram $winget $Arguments 'check' }
    Write-RqmLog "winget $Arguments -> $($r.Code)`r`n$(Get-RqmLogText $r.Output)"
    $r
}

function Install-RqmPackage([string]$PackageId, [string]$Location, [switch]$X86) {
    $where = @(
        if ($Location) { '--location', "`"$([Environment]::ExpandEnvironmentVariables($Location))`"" }
        if ($X86) { '--architecture', 'x86', '--force' }
    )
    $r = Invoke-RqmWinget (@('install', '--id', $PackageId, '-e', '--source', 'winget', '--silent',
        '--accept-package-agreements', '--accept-source-agreements', '--disable-interactivity') + $where)
    [pscustomobject]@{ Ok = $r.Code -eq 0; Code = $r.Code; Message = 'winget 0x{0:X8}' -f $r.Code }
}

# For apps winget does not have: a fixed file from a fixed address.
function Install-RqmDownload($Data) {
    $dir = Join-Path $RqmDownloads ([guid]::NewGuid())
    [void](New-Item -ItemType Directory -Force $dir)
    try {
        $file = Join-Path $dir ([uri]$Data.url).Segments[-1]
        try { Save-RqmDownload $Data.url $file $Data.sha256 }
        catch { throw "$(if ("$_" -like 'hash mismatch*') { 'err.hash' } else { 'err.network' })|$_" }
        $p = Start-Process $file -ArgumentList $Data.arguments -PassThru -ErrorAction Stop
        Wait-RqmProcess $p 'install'
        Write-RqmLog "$($Data.url) -> $($p.ExitCode)"
        if (-not (Test-RqmDownload $Data)) { throw "err.notfound|$($Data.url): $($p.ExitCode)" }
    }
    finally { Remove-Item -LiteralPath $dir -Recurse -Force -ErrorAction SilentlyContinue }
}

function Test-RqmDownload($Data) { Test-Path -LiteralPath ([Environment]::ExpandEnvironmentVariables($Data.path)) }

function Test-RqmPackage([string]$PackageId) {
    (Invoke-RqmWinget @('list', '--id', $PackageId, '-e', '--source', 'winget', '--accept-source-agreements', '--disable-interactivity')).Code -eq 0
}

# Some installers, Discord for one, return before the app is registered in Windows.
function Wait-RqmPackage([string]$PackageId, [bool]$Installed) {
    $clock = [Diagnostics.Stopwatch]::StartNew()
    while (-not (Test-RqmPackage $PackageId)) {
        if (-not $Installed -or $clock.Elapsed.TotalSeconds -ge $RqmSettleSeconds) { return $false }
        for ($n = 0; $n -lt 25; $n++) {
            if ($RqmTick) { & $RqmTick 'check' }
            Start-Sleep -Milliseconds 40
        }
    }
    $true
}

function Read-RqmExport([string]$Path) {
    try {
        $data = Read-RqmFile $Path | ConvertFrom-Json
        foreach ($s in $data.Sources) { foreach ($p in $s.Packages) { $p.PackageIdentifier } }
    }
    catch { Write-RqmLog "export: $_" }
}

# Asking winget what is installed takes seconds, so it runs beside the menu.
function Start-RqmScan {
    $winget = Get-RqmWingetPath
    if (-not $winget) { return }
    $file = Join-Path ([IO.Path]::GetTempPath()) "rqm-$([guid]::NewGuid())"
    try {
        $p = Start-Process $winget -NoNewWindow -PassThru -RedirectStandardOutput "$file.out" -RedirectStandardError "$file.err" -ErrorAction Stop -ArgumentList @(
            'export', '-o', "`"$file.json`"", '--source', 'winget', '--accept-source-agreements', '--disable-interactivity')
        [pscustomobject]@{ Process = $p; File = $file }
    }
    catch {
        Write-RqmLog "scan: $_"
        Remove-Item "$file.out", "$file.err" -ErrorAction SilentlyContinue
    }
}

function Stop-RqmScan($Scan) {
    if (-not $Scan.Process.HasExited) { Stop-Process -Id $Scan.Process.Id -Force -ErrorAction SilentlyContinue; [void]$Scan.Process.WaitForExit(3000) }
    foreach ($ext in 'json', 'out', 'err') { Remove-Item -LiteralPath "$($Scan.File).$ext" -Force -ErrorAction SilentlyContinue }
}

function Read-RqmScan($Scan) {
    # The exit code is not zero when some apps have no winget package, the file is still good.
    Read-RqmExport "$($Scan.File).json"
    Stop-RqmScan $Scan
}

function Initialize-RqmWinget {
    if (Test-RqmWinget) { return $true }
    $dir = Join-Path ([IO.Path]::GetTempPath()) "rqm-$([guid]::NewGuid())"
    [void](New-Item -ItemType Directory $dir)
    try {
        $release = Invoke-RestMethod 'https://api.github.com/repos/microsoft/winget-cli/releases/latest' -UseBasicParsing -ErrorAction Stop
        foreach ($name in 'DesktopAppInstaller_Dependencies.zip', 'Microsoft.DesktopAppInstaller_8wekyb3d8bbwe.msixbundle') {
            $asset = $release.assets | Where-Object name -eq $name
            Save-RqmDownload $asset.browser_download_url "$dir\$name" ($asset.digest -replace '^sha256:')
        }
        Expand-Archive "$dir\DesktopAppInstaller_Dependencies.zip" "$dir\deps"
        $deps = (Get-ChildItem "$dir\deps\x64" -Filter *.appx).FullName
        Add-AppxPackage "$dir\Microsoft.DesktopAppInstaller_8wekyb3d8bbwe.msixbundle" -DependencyPath $deps -ForceApplicationShutdown -ErrorAction Stop
        Test-RqmWinget
    }
    catch { Write-RqmLog "winget setup: $_"; $false }
    finally { Remove-Item -LiteralPath $dir -Recurse -Force -ErrorAction SilentlyContinue }
}
