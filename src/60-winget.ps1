$RqmTimeoutMinutes = 30

function Write-RqmLog([string]$Text) {
    if (-not $RqmLogPath) { return }
    $safe = $Text -replace [regex]::Escape($env:USERNAME), '%USERNAME%'
    Add-Content -LiteralPath $RqmLogPath -Encoding UTF8 -Value "$(Get-Date -Format 'HH:mm:ss') $safe"
}

function Save-RqmDownload([string]$Url, [string]$Path, [string]$Sha256) {
    $ProgressPreference = 'SilentlyContinue'
    Invoke-WebRequest $Url -OutFile $Path -UseBasicParsing -ErrorAction Stop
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

# Waits in short steps and calls $RqmTick, so the menu can keep moving.
function Invoke-RqmWinget([string[]]$Arguments) {
    $out = [IO.Path]::GetTempFileName()
    $err = [IO.Path]::GetTempFileName()
    try {
        $p = Start-Process winget.exe -ArgumentList $Arguments -NoNewWindow -PassThru -RedirectStandardOutput $out -RedirectStandardError $err -ErrorAction Stop
        [void]$p.Handle # without this PowerShell 5.1 loses the exit code
        $clock = [Diagnostics.Stopwatch]::StartNew()
        while (-not $p.HasExited) {
            if ($RqmTick) { & $RqmTick }
            Start-Sleep -Milliseconds 100
            if ($clock.Elapsed.TotalMinutes -gt $RqmTimeoutMinutes) {
                Stop-Process -Id $p.Id -Force
                throw "winget: no answer for $RqmTimeoutMinutes minutes"
            }
        }
        $text = (Read-RqmFile $out) + (Read-RqmFile $err)
        Write-RqmLog "winget $Arguments -> $($p.ExitCode)`r`n$text"
        [pscustomobject]@{ Code = $p.ExitCode; Output = $text }
    }
    finally { Remove-Item -LiteralPath $out, $err -ErrorAction SilentlyContinue }
}

function Install-RqmPackage([string]$PackageId) {
    $r = Invoke-RqmWinget @('install', '--id', $PackageId, '-e', '--source', 'winget', '--silent',
        '--accept-package-agreements', '--accept-source-agreements', '--disable-interactivity')
    [pscustomobject]@{ Ok = $r.Code -eq 0; Message = 'winget 0x{0:X8}' -f $r.Code }
}

function Test-RqmPackage([string]$PackageId) {
    (Invoke-RqmWinget @('list', '--id', $PackageId, '-e', '--accept-source-agreements', '--disable-interactivity')).Code -eq 0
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
    if (-not (Get-Command winget.exe -ErrorAction SilentlyContinue)) { return }
    $file = Join-Path ([IO.Path]::GetTempPath()) "rqm-$([guid]::NewGuid())"
    $p = Start-Process winget.exe -NoNewWindow -PassThru -RedirectStandardOutput "$file.out" -RedirectStandardError "$file.err" -ArgumentList @(
        'export', '-o', "`"$file.json`"", '--source', 'winget', '--accept-source-agreements', '--disable-interactivity')
    [pscustomobject]@{ Process = $p; File = $file }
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
    if (Get-Command winget.exe -ErrorAction SilentlyContinue) { return $true }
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
        Add-AppxPackage "$dir\Microsoft.DesktopAppInstaller_8wekyb3d8bbwe.msixbundle" -DependencyPath $deps -ErrorAction Stop
        [bool](Get-Command winget.exe -ErrorAction SilentlyContinue)
    }
    catch { Write-RqmLog "winget setup: $_"; $false }
    finally { Remove-Item -LiteralPath $dir -Recurse -Force -ErrorAction SilentlyContinue }
}
