$RqmUrl = 'https://opt.rqm.lol'

function Update-RqmLocalCopy([string]$BaseUrl, [string]$Folder) {
    $file = Join-Path $Folder 'requiem.ps1'
    $new = "$file.new"
    try {
        $ProgressPreference = 'SilentlyContinue'
        [void](New-Item -ItemType Directory -Force $Folder -ErrorAction Stop)
        Invoke-WebRequest "$BaseUrl/version.json" -OutFile $new -UseBasicParsing -ErrorAction Stop
        $hash = ([IO.File]::ReadAllText($new) | ConvertFrom-Json).sha256
        if ($hash -notmatch '^[0-9a-f]{64}$') { throw 'version.json has no hash' }
        if ((Test-Path -LiteralPath $file) -and (Get-RqmCopyHash $file) -eq $hash) { return 'current' }

        Save-RqmDownload "$BaseUrl/requiem.ps1" $new $hash
        # PowerShell 5.1 needs the BOM to read Russian text from a file.
        [IO.File]::WriteAllText($new, [IO.File]::ReadAllText($new), (New-Object Text.UTF8Encoding $true))
        Move-Item -LiteralPath $new $file -Force -ErrorAction Stop
        'updated'
    }
    catch { Write-RqmLog "update: $_"; 'failed' }
    finally { Remove-Item -LiteralPath $new -ErrorAction SilentlyContinue }
}

# The hash of what the server sent: the same text without the BOM.
function Get-RqmCopyHash([string]$Path) {
    $bytes = (New-Object Text.UTF8Encoding $false).GetBytes([IO.File]::ReadAllText($Path))
    $sha = [Security.Cryptography.SHA256]::Create()
    try { -join ($sha.ComputeHash($bytes) | ForEach-Object { $_.ToString('x2') }) } finally { $sha.Dispose() }
}

function Install-RqmLocalCopy([string]$BaseUrl, [string]$Folder) { (Update-RqmLocalCopy $BaseUrl $Folder) -ne 'failed' }

function New-RqmLauncher([string]$Desktop, [string]$ScriptPath) {
    if (-not $Desktop) { return }
    $bat = Join-Path $Desktop 'Requiem Optimizer.bat'
    if (Test-Path -LiteralPath $bat) { return }
    $path = $ScriptPath.Replace($env:ProgramFiles, '%ProgramFiles%')
    [IO.File]::WriteAllText($bat, "@echo off`r`npowershell -NoProfile -ExecutionPolicy Bypass -File `"$path`"`r`n")
}

function Test-RqmSupported([int]$Build, [string]$Architecture) { $Build -ge 22000 -and $Architecture -eq 'AMD64' }

function Get-RqmElevatedCommand([string]$ScriptPath, [string]$Sid) {
    $run = if ($ScriptPath) { "& '$($ScriptPath.Replace("'", "''"))'" } else { "irm $RqmUrl | iex" }
    # Without the first part the admin window would load modules from the user's Documents, where any program can put them.
    "`$env:PSModulePath=`$PSHOME+'\Modules'; `$RqmUserSid='$Sid'; $run"
}

# One file per Windows user: most settings belong to the user, and so do their old values.
function Get-RqmStatePath([string]$Folder, [string]$Sid) { Join-Path $Folder "state-$Sid.json" }

# $AskedSid is set only in the window opened by the admin prompt.
function Get-RqmBootAction([bool]$Supported, [bool]$Ready, [string]$AskedSid, [string]$Sid) {
    if (-not $Supported) { 'boot.unsupported' }
    elseif ($AskedSid -and $AskedSid -ne $Sid) { 'boot.otheruser' }
    elseif ($Ready) { 'go' }
    elseif ($AskedSid) { 'boot.declined' }
    else { 'elevate' }
}

function Stop-RqmBoot([string]$Key, [string]$Lang, [string]$Detail) {
    Write-Host "`n  $(Get-RqmText $Key $Lang)" -ForegroundColor Yellow
    if ($Detail) { Write-Host "  $Detail" }
    [void](Read-Host "`n  $(Get-RqmText 'boot.close' $Lang)")
}

function Start-Requiem {
    $folder = Join-Path $env:ProgramFiles 'Requiem Optimizer'
    if ($RqmUpdateOnly) { [void](Update-RqmLocalCopy $RqmUrl $folder); return }

    [Console]::OutputEncoding = New-Object Text.UTF8Encoding $false
    $lang = Get-RqmDefaultLanguage (Get-UICulture).Name
    $user = [Security.Principal.WindowsIdentity]::GetCurrent()
    $admin = ([Security.Principal.WindowsPrincipal]$user).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
    # PowerShell 7 and 32-bit PowerShell get reopened in the regular one, the only one this is tested in.
    $ready = $admin -and $PSVersionTable.PSVersion.Major -eq 5 -and [Environment]::Is64BitProcess
    $arch = if ($env:PROCESSOR_ARCHITEW6432) { $env:PROCESSOR_ARCHITEW6432 } else { $env:PROCESSOR_ARCHITECTURE }
    $action = Get-RqmBootAction (Test-RqmSupported ([Environment]::OSVersion.Version.Build) $arch) $ready $RqmUserSid $user.User.Value

    if ($action -eq 'elevate') {
        $system = if ([Environment]::Is64BitProcess) { 'System32' } else { 'Sysnative' }
        $command = Get-RqmElevatedCommand $PSCommandPath $user.User.Value
        try {
            Start-Process "$env:windir\$system\WindowsPowerShell\v1.0\powershell.exe" -Verb RunAs -ErrorAction Stop -ArgumentList "-NoProfile -ExecutionPolicy Bypass -Command `"$command`""
        }
        catch { Stop-RqmBoot 'boot.declined' $lang }
        return
    }
    if ($action -ne 'go') { Stop-RqmBoot $action $lang; return }

    $mutex = New-Object Threading.Mutex $false, 'Global\RequiemOptimizer'
    $mine = try { $mutex.WaitOne(0) } catch [Threading.AbandonedMutexException] { $true }
    if (-not $mine) { Stop-RqmBoot 'boot.running' $lang; return }
    $modules = $env:PSModulePath
    try {
        $env:PSModulePath = "$PSHOME\Modules"
        Write-Host "`n  $(Get-RqmText 'boot.loading' $lang)"
        $Host.UI.RawUI.WindowTitle = 'Requiem Optimizer'
        # Next to the script, where only admins can write: the undo records are replayed with admin rights.
        [void](New-Item -ItemType Directory -Force "$folder\logs" -ErrorAction Stop)
        $RqmLogPath = "$folder\logs\$(Get-Date -Format 'yyyy-MM-dd_HHmmss').log"
        Write-RqmLog "Requiem Optimizer $RqmVersion"
        if ($PSCommandPath) {
            # Checks in the background, the new version is used from the next start.
            [void](Start-Job { $RqmUpdateOnly = $true; . $args[0] } -ArgumentList $PSCommandPath)
        }
        elseif (-not (Install-RqmLocalCopy $RqmUrl $folder)) { Write-RqmLog 'no local copy' }
        if (Test-Path -LiteralPath "$folder\requiem.ps1") { New-RqmLauncher ([Environment]::GetFolderPath('Desktop')) "$folder\requiem.ps1" }
        $statePath = Get-RqmStatePath $folder $user.User.Value
        Start-RqmApp (Get-RqmState $statePath) $statePath
    }
    catch {
        Write-RqmLog "crash: $_`r`n$($_.ScriptStackTrace)"
        Stop-RqmBoot 'boot.crash' $lang "$_`n  $RqmLogPath"
    }
    finally {
        $env:PSModulePath = $modules
        $mutex.ReleaseMutex()
        $mutex.Dispose()
    }
}
