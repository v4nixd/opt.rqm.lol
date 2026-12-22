function Get-RqmSteam {
    $folder = (Read-RqmValue 'HKLM:\SOFTWARE\WOW6432Node\Valve\Steam' 'InstallPath').Value
    if ($folder) { $folder } else { "${env:ProgramFiles(x86)}\Steam" }
}

# The desktop may be in OneDrive and Steam on another disk.
function Expand-RqmPath([string]$Path) {
    if ($Path -like '%Desktop%*') { $Path = $Path.Replace('%Desktop%', [Environment]::GetFolderPath('Desktop')) }
    if ($Path -like '%Steam%*') { $Path = $Path.Replace('%Steam%', (Get-RqmSteam)) }
    [Environment]::ExpandEnvironmentVariables($Path)
}

# Asks an app to close and waits until it is gone.
function Stop-RqmApp([string]$Process, [string]$Program, [string]$Argument) {
    if (-not (Get-Process $Process -ErrorAction SilentlyContinue)) { return }
    [void](Start-Process $Program $Argument -PassThru)
    for ($n = 0; $n -lt 300; $n++) {
        if (-not (Get-Process $Process -ErrorAction SilentlyContinue)) { return }
        if ($RqmTick) { & $RqmTick }
        Start-Sleep -Milliseconds 100
    }
    throw "err.busy|$Process"
}

# Fills in the address and the hash of the newest release. A fixed address stays as it is.
function Resolve-RqmDownload($Data) {
    if (-not $Data.repo) { return $Data }
    try { $release = Invoke-RestMethod "https://api.github.com/repos/$($Data.repo)/releases/latest" -UseBasicParsing -TimeoutSec 30 -ErrorAction Stop }
    catch { throw "err.network|$($Data.repo): $_" }
    $file = $release.assets | Where-Object name -like $Data.asset | Select-Object -First 1
    if (-not $file) { throw "err.network|$($Data.repo): no $($Data.asset)" }
    if ($file.digest -notmatch '^sha256:[0-9a-f]{64}$') { throw "err.hash|$($Data.repo): no hash for $($file.name)" }
    [pscustomobject]@{ url = $file.browser_download_url; sha256 = $file.digest.Substring(7) }
}

function Expand-RqmZip([string]$Zip, [string]$To, [bool]$Inner) {
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    $temp = "$Zip.files"
    [IO.Compression.ZipFile]::ExtractToDirectory($Zip, $temp)
    $from = if ($Inner) { (Get-ChildItem -LiteralPath $temp -Directory | Select-Object -First 1).FullName } else { $temp }
    [void](New-Item -ItemType Directory -Force $To -ErrorAction Stop)
    Get-ChildItem -LiteralPath $from -Force | Copy-Item -Destination $To -Recurse -Force -ErrorAction Stop
}

# For apps winget does not have. Runs an installer, unpacks a zip or just saves the file.
function Install-RqmDownload($Data) {
    $path = Expand-RqmPath $Data.path
    $dir = Join-Path $RqmDownloads ([guid]::NewGuid())
    [void](New-Item -ItemType Directory -Force $dir)
    try {
        $source = Resolve-RqmDownload $Data
        $file = Join-Path $dir ([uri]$source.url).Segments[-1]
        try { Save-RqmDownload $source.url $file $source.sha256 $source.signer }
        catch { throw "$(if ("$_" -like 'hash mismatch*') { 'err.hash' } else { 'err.network' })|$_" }
        $code = 0
        if ($Data.closeSteam) { Stop-RqmApp 'steam' "$(Get-RqmSteam)\steam.exe" '-shutdown' }
        if ($Data.save) {
            [void](New-Item -ItemType Directory -Force (Split-Path $path))
            Move-Item -LiteralPath $file $path -Force -ErrorAction Stop
        }
        elseif ($Data.unpack) { Expand-RqmZip $file (Expand-RqmPath $Data.unpack) ([bool]$Data.inner) }
        else {
            $options = @{}
            if ($Data.arguments) { $options.ArgumentList = $Data.arguments }
            $p = Start-Process $file -PassThru -ErrorAction Stop @options
            Wait-RqmProcess $p 'install'
            $code = $p.ExitCode
        }
        Write-RqmLog "$($source.url) -> $code"
        if (-not (Test-RqmDownload $Data)) { throw "err.notfound|$($source.url): $code" }
        Set-RqmJsonFiles $Data.json
        if ($Data.shortcut) { New-RqmShortcut "$([Environment]::GetFolderPath('Programs'))\$($Data.shortcut).lnk" $path }
    }
    finally { Remove-Item -LiteralPath $dir -Recurse -Force -ErrorAction SilentlyContinue }
}

function Test-RqmDownload($Data) { Test-Path -LiteralPath (Expand-RqmPath $Data.path) }

function New-RqmShortcut([string]$Path, [string]$Target) {
    $link = (New-Object -ComObject WScript.Shell).CreateShortcut($Path)
    $link.TargetPath = $Target
    $link.WorkingDirectory = Split-Path $Target
    $link.Save()
}

function Read-RqmJson([string]$Path) {
    if (Test-Path -LiteralPath $Path) { [IO.File]::ReadAllText($Path) | ConvertFrom-Json -ErrorAction Stop } else { [pscustomobject]@{} }
}

function Save-RqmJson([string]$Path, $Data) {
    [void](New-Item -ItemType Directory -Force (Split-Path $Path) -ErrorAction Stop)
    [IO.File]::WriteAllText("$Path.new", ($Data | ConvertTo-Json -Depth 50), (New-Object Text.UTF8Encoding $false))
    Move-Item -LiteralPath "$Path.new" $Path -Force -ErrorAction Stop
}

# A dot in a name goes one level down. A list gets the new entries added, everything else is replaced.
function Set-RqmJson([string]$Path, [hashtable]$Settings) {
    $data = Read-RqmJson $Path
    foreach ($name in $Settings.Keys) {
        $at = $data
        $parts = $name -split '\.'
        foreach ($p in $parts | Select-Object -SkipLast 1) {
            if ($null -eq $at.$p) { $at | Add-Member $p ([pscustomobject]@{}) -Force }
            $at = $at.$p
        }
        $value = $Settings[$name]
        if ($value -is [array]) { $value = @(@($at.($parts[-1])) + $value | Where-Object { $null -ne $_ } | Select-Object -Unique) }
        $at | Add-Member $parts[-1] $value -Force
    }
    Save-RqmJson $Path $data
}

function Set-RqmJsonFiles([object[]]$Files) {
    foreach ($j in $Files) {
        $set = @{}
        foreach ($p in $j.set.PSObject.Properties) { $set[$p.Name] = $p.Value }
        Set-RqmJson (Expand-RqmPath $j.file) $set
    }
}

# Through the desktop, so the app does not get the admin rights of this program.
function Start-RqmAsUser([string]$Program, [string]$Arguments) {
    try {
        $desktop = (New-Object -ComObject Shell.Application).Windows().FindWindowSW(0, 0, 8, [ref]0, 1)
        $desktop.Document.Application.ShellExecute($Program, $Arguments)
    }
    catch { Write-RqmLog "start $Program`: $_"; Start-Process explorer.exe "`"$Program`"" }
}

$RqmTrayIcons = 'HKCU:\Control Panel\NotifyIconSettings'

# A store app starts with Windows only after it has been opened once.
# $Tray is the program whose icon goes next to the clock instead of the hidden part of the tray.
function Open-RqmStoreApp([string]$AppId, [string]$Tray) {
    Start-RqmAsUser "shell:AppsFolder\$AppId" ''
    if (-not $Tray) { return }
    $clock = [Diagnostics.Stopwatch]::StartNew()
    do {
        if ($RqmTick) { & $RqmTick 'check' }
        Start-Sleep -Milliseconds 40
        $icon = Get-ChildItem $RqmTrayIcons -ErrorAction SilentlyContinue | Where-Object { $_.GetValue('ExecutablePath') -like "*\$Tray" }
    } until ($icon -or $clock.Elapsed.TotalSeconds -ge [Math]::Min(20, $RqmSettleSeconds))
    if ($icon) { foreach ($i in $icon) { [void](New-ItemProperty $i.PSPath -Name IsPromoted -Value 1 -PropertyType DWord -Force) } } else { Write-RqmLog "no tray icon of $Tray" }
}

function Get-RqmRegisteredApp([string]$Name) {
    foreach ($root in 'HKCU:', 'HKLM:') {
        $key = Get-Item "$root\Software\RegisteredApplications" -ErrorAction SilentlyContinue
        if ($key) { $key.GetValueNames() | Where-Object { $_ -like "$Name*" } }
    }
}

# {Name} stands for an app as Windows registered it: the end of that name differs from PC to PC.
function Resolve-RqmPage([string]$Url) {
    if ($Url -match '\{(.+)\}') { $Url.Replace($Matches[0], [string](Get-RqmRegisteredApp $Matches[1] | Select-Object -First 1)) } else { $Url }
}

function Open-RqmPage([string]$Url) {
    $Url = Resolve-RqmPage $Url
    $helium = "$env:LOCALAPPDATA\imput\Helium\Application\chrome.exe"
    if ($Url -like 'http*' -and (Test-Path -LiteralPath $helium)) { Start-RqmAsUser $helium $Url } else { Start-RqmAsUser $Url '' }
}
