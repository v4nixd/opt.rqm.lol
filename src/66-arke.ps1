$RqmArke = "$env:LOCALAPPDATA\Programs\Arke\arke.exe"
$RqmArkeSettings = "$env:APPDATA\Arke\settings.json"

# Arke writes its settings when it closes, so they are changed only while it is not running.
function Stop-RqmArke { Stop-RqmApp 'arke' $RqmArke '--quit' }
function Start-RqmArke { Start-RqmAsUser $RqmArke '--background' }

function Invoke-RqmArke([string]$Argument) {
    $p = Start-Process $RqmArke "$Argument `"$RqmArke`"" -PassThru
    if (-not $p.WaitForExit(15000) -or $p.ExitCode) { Write-RqmLog "arke $Argument`: $($p.ExitCode)" }
}

function Restore-RqmExplorer {
    Start-RqmAsUser $RqmArke '--restore-explorer'
    Start-Sleep -Milliseconds 500
    for ($n = 0; $n -lt 150 -and (Get-Process arke -ErrorAction SilentlyContinue); $n++) { Start-Sleep -Milliseconds 100 }
}

# Gives folders back to Explorer, also for programs run as administrator.
function Undo-RqmArkeFolders { Restore-RqmExplorer; Invoke-RqmArke '--unregister-elevated' }

function Test-RqmArkeSettings([hashtable]$Settings) {
    $now = Read-RqmJson $RqmArkeSettings
    -not @($Settings.Keys | Where-Object { "$($now.$_)" -cne "$($Settings[$_])" }).Count
}

# An earlier record wins: it holds the value from before the program.
function Get-RqmArkeRecords([hashtable]$Settings, [object[]]$Previous) {
    $now = Read-RqmJson $RqmArkeSettings
    $Previous
    foreach ($k in $Settings.Keys | Where-Object { $_ -notin $Previous.name }) {
        [pscustomobject]@{ name = $k; existed = $now.PSObject.Properties.Name -contains $k; oldValue = $now.$k }
    }
}

function Set-RqmArkeSettings([hashtable]$Settings) {
    Stop-RqmArke
    $had = (Read-RqmJson $RqmArkeSettings).open_folders_in_arke
    $new = $Settings.Clone()
    # Without these a first start shows the welcome page and may take the file for an older format.
    if (-not (Test-Path -LiteralPath $RqmArkeSettings)) { $new.version = 4; $new.onboarding_done = $true }
    Set-RqmJson $RqmArkeSettings $new
    # Programs run as administrator only see this entry. Arke's own settings page would ask for approval to add it.
    if ($Settings.open_folders_in_arke) { Invoke-RqmArke '--register-elevated' } elseif ($had) { Undo-RqmArkeFolders }
    Start-RqmArke
}

function Undo-RqmArkeSettings([object[]]$Records) {
    if (-not (Test-Path -LiteralPath $RqmArkeSettings) -or -not (Test-Path -LiteralPath $RqmArke)) { return }
    Stop-RqmArke
    $data = Read-RqmJson $RqmArkeSettings
    foreach ($r in $Records) {
        if ($r.existed) { $data | Add-Member $r.name $r.oldValue -Force } else { $data.PSObject.Properties.Remove($r.name) }
    }
    Save-RqmJson $RqmArkeSettings $data
    if (-not $data.open_folders_in_arke) { Undo-RqmArkeFolders }
    Start-RqmArke
}
