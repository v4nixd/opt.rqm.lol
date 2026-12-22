$RqmWindhawk = "$env:ProgramFiles\Windhawk\windhawk-cli.exe"
$RqmModsPath = 'HKLM:\SOFTWARE\Windhawk\Engine\Mods'

# The settings a mod has to get: its fixed ones and those of its options.
function Resolve-RqmMod($Item, [object[]]$Items, [hashtable]$Selection) {
    $settings = @{}
    foreach ($p in $Item.data.settings.PSObject.Properties) { $settings[$p.Name] = $p.Value }
    foreach ($o in $Items | Where-Object { $_.type -eq 'option' -and $_.parent -eq $Item.id }) {
        $on = $Selection[$o.id] -and (-not $o.data.needs -or $Selection[$o.data.needs])
        foreach ($p in $(if ($on) { $o.data.on } else { $o.data.off }).PSObject.Properties) { $settings[$p.Name] = $p.Value }
    }
    $settings
}

# Reads the registry, the command would take a noticeable time for every mod. Only the command writes.
function Get-RqmMod([string]$Mod) {
    $key = "$RqmModsPath\$Mod"
    if (-not (Test-Path -LiteralPath $key)) { return }
    $settings = @{}
    if (Test-Path -LiteralPath "$key\Settings") {
        $stored = Get-Item -LiteralPath "$key\Settings"
        foreach ($n in $stored.GetValueNames()) { $settings[$n] = $stored.GetValue($n) }
    }
    [pscustomobject]@{ Enabled = -not (Read-RqmValue $key 'Disabled').Value; Settings = $settings }
}

function Test-RqmMod([string]$Mod, [hashtable]$Settings) {
    $now = Get-RqmMod $Mod
    [bool]$now -and $now.Enabled -and -not @($Settings.Keys | Where-Object { "$($now.Settings[$_])" -cne "$($Settings[$_])" }).Count
}

function Invoke-RqmWindhawk([string[]]$Arguments) {
    # shortcut: no value may hold a double quote or end in a backslash, quote properly when one has to.
    $line = ($Arguments | ForEach-Object { if ($_ -match '\s') { "`"$_`"" } else { $_ } }) -join ' '
    $r = Invoke-RqmProgram $RqmWindhawk $line 'mod'
    Write-RqmLog "windhawk $line -> $($r.Code)`r`n$(Get-RqmLogText $r.Output)"
    if ($r.Code) { throw "$(if ($r.Code -eq 6) { 'err.network' } else { 'err.unknown' })|windhawk $($r.Code): $($r.Output)" }
}

# What undo needs. An earlier record wins: it holds the mod as it was before the program.
function Get-RqmModRecord([string]$Mod, [hashtable]$Settings, [object[]]$Previous) {
    $now = Get-RqmMod $Mod
    $record = if ($Previous) { $Previous[0] } else { [pscustomobject]@{ existed = [bool]$now; enabled = [bool]$now.Enabled; settings = [pscustomobject]@{} } }
    if ($record.existed) {
        foreach ($k in $Settings.Keys) {
            if ($k -notin $record.settings.PSObject.Properties.Name -and $null -ne $now.Settings[$k]) { $record.settings | Add-Member $k $now.Settings[$k] }
        }
    }
    $record
}

function Set-RqmModSettings([string]$Mod, [hashtable]$Settings) {
    if ($Settings.Count) { Invoke-RqmWindhawk (@('mod', 'settings', 'set', $Mod) + @($Settings.Keys | ForEach-Object { "$_=$($Settings[$_])" })) }
}

function Set-RqmMod([string]$Mod, [hashtable]$Settings) {
    # Off until it is set up, so the taskbar does not show the mod's own defaults for a moment.
    if (-not (Get-RqmMod $Mod)) { Invoke-RqmWindhawk @('mod', 'install', $Mod, '--disabled') }
    Set-RqmModSettings $Mod $Settings
    Invoke-RqmWindhawk @('mod', 'enable', $Mod)
}

function Undo-RqmMod([string]$Mod, [object[]]$Records) {
    if (-not (Get-RqmMod $Mod)) { return }
    $record = $Records[0]
    if ($record.existed) {
        $old = @{}
        foreach ($p in $record.settings.PSObject.Properties) { $old[$p.Name] = $p.Value }
        Set-RqmModSettings $Mod $old
    }
    if (-not $record.existed -or -not $record.enabled) { Invoke-RqmWindhawk @('mod', 'disable', $Mod) }
}
