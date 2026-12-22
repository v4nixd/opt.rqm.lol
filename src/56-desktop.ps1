$RqmTaskband = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Taskband'
$RqmPinned = "$env:APPDATA\Microsoft\Internet Explorer\Quick Launch\User Pinned\TaskBar"
$RqmBackup = "$env:ProgramFiles\Requiem Optimizer\backup\$([Security.Principal.WindowsIdentity]::GetCurrent().User.Value)"
$RqmUnwantedPins = @(
    'MSEdge', 'Microsoft.WindowsStore_8wekyb3d8bbwe!App', 'Microsoft.OutlookForWindows_8wekyb3d8bbwe!Microsoft.OutlookforWindows'
    'Microsoft.MicrosoftOfficeHub_8wekyb3d8bbwe!Microsoft.MicrosoftOfficeHub', 'Microsoft.Copilot_8wekyb3d8bbwe!App')
# Shortcuts of the apps in the catalog, as their installers name them.
$RqmOwnLinks = @(
    'Steam', 'Discord', 'Helium', 'AyuGram*', 'Arke*', 'BatteryHub*', 'Windhawk', 'WizTree*', 'Lightshot*', 'eclean', '7-Zip*', 'WinRAR*', 'File Converter*'
    'EarTrumpet', 'TranslucentTB', 'Everything*', 'qBittorrent*', 'HWiNFO*', 'MSI Afterburner*', 'RivaTuner*', 'Epic Games*', 'EA', 'EA app', 'Ubisoft Connect*'
    'Battle.net', 'GOG Galaxy*', 'Logitech G HUB*', 'SteelSeries GG*', 'NVIDIA App', 'FACEIT*', 'OBS Studio*', 'Riot Client*', 'AtlasManager*', 'Atlas Manager*', 'Requiem Optimizer*')
$RqmSpotlightIcon = [pscustomobject]@{
    path = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\HideDesktopIcons\NewStartPanel'; name = '{2cc5ca98-6485-489a-920e-b3e88a6ccce3}'; kind = 'DWord'; value = 1
}

# The names inside start at an odd or an even byte, so both are searched.
function Get-RqmPins {
    [byte[]]$bytes = (Read-RqmValue $RqmTaskband 'Favorites').Value
    if (-not $bytes) { return }
    $text = [Text.Encoding]::Unicode.GetString($bytes) + '|' + [Text.Encoding]::Unicode.GetString($bytes, 1, $bytes.Length - 1)
    $RqmUnwantedPins | Where-Object { $text.IndexOf($_, [StringComparison]::OrdinalIgnoreCase) -ge 0 }
}

function Remove-RqmPin([string]$App) {
    $apps = (New-Object -ComObject Shell.Application).NameSpace('shell:::{4234d49b-0245-4df3-b780-3893943456e1}')
    $apps.Items() | Where-Object Path -eq $App | ForEach-Object { $_.InvokeVerb('taskbarunpin') }
}

function Get-RqmTaskband {
    foreach ($name in 'Favorites', 'FavoritesResolve') {
        [byte[]]$bytes = (Read-RqmValue $RqmTaskband $name).Value
        if ($bytes) { [Convert]::ToBase64String($bytes) } else { '' }
    }
}

function Invoke-RqmCustom-taskbar-pins([string]$Action, [object[]]$Records) {
    $links = "$RqmBackup\taskbar"
    switch ($Action) {
        'test' { -not @(Get-RqmPins).Count }
        'read' {
            if ($Records) { return $Records }
            $old = @(Get-RqmTaskband)
            [pscustomobject]@{ oldValue = $old[0]; oldResolve = $old[1]; newValue = $null }
        }
        'apply' {
            $now = @(Get-RqmTaskband)
            # A list the person changed since the last run becomes the one to go back to.
            $fresh = $now[0] -cne $Records[0].newValue
            if ($Records[0].newValue -and $fresh) { $Records[0].oldValue = $now[0]; $Records[0].oldResolve = $now[1] }
            if ($fresh -and (Test-Path -LiteralPath $RqmPinned)) {
                [void](New-Item -ItemType Directory -Force $links -ErrorAction Stop)
                Get-ChildItem -LiteralPath $RqmPinned -Filter *.lnk | Copy-Item -Destination $links -Force -ErrorAction Stop
            }
            foreach ($app in @(Get-RqmPins)) { Remove-RqmPin $app }
            # Explorer writes the change a moment later.
            for ($n = 0; $n -lt 50 -and @(Get-RqmPins).Count; $n++) { Start-Sleep -Milliseconds 100 }
            $Records[0].newValue = @(Get-RqmTaskband)[0]
        }
        'undo' {
            $r = $Records[0]
            # Windows only takes the whole list back, so a list changed since then stays.
            if (-not $r.oldValue -or @(Get-RqmTaskband)[0] -cne $r.newValue) { return [pscustomobject]@{ Restored = 0; Kept = 1 } }
            if (Test-Path -LiteralPath $links) { Get-ChildItem -LiteralPath $links | Copy-Item -Destination $RqmPinned -Force -ErrorAction Stop }
            foreach ($v in @{ Favorites = $r.oldValue; FavoritesResolve = $r.oldResolve }.GetEnumerator()) {
                [void](New-ItemProperty -LiteralPath $RqmTaskband -Name $v.Key -Value ([Convert]::FromBase64String($v.Value)) -PropertyType Binary -Force -ErrorAction Stop)
            }
            [pscustomobject]@{ Restored = 1; Kept = 0 }
        }
    }
}

function Get-RqmDesktops { [Environment]::GetFolderPath('Desktop'); [Environment]::GetFolderPath('CommonDesktopDirectory') }

function Test-RqmOwnLink([string]$Name) { [bool]@($RqmOwnLinks | Where-Object { $Name -like $_ }).Count }

# Moves shortcuts away once. Files and folders are never touched, and shortcuts added later stay.
function Invoke-RqmCustom-clean-desktop([string]$Action, [object[]]$Records) {
    switch ($Action) {
        'test' { $true }
        'read' {
            if ($Records) { return $Records }
            Get-RqmRegistryRecords @($RqmSpotlightIcon) @()
            $n = 0
            foreach ($desktop in Get-RqmDesktops) {
                $n++
                Get-ChildItem -LiteralPath $desktop -File | Where-Object { $_.Extension -in '.lnk', '.url' -and -not (Test-RqmOwnLink $_.BaseName) } |
                    ForEach-Object { [pscustomobject]@{ from = $_.FullName; to = "$RqmBackup\desktop$n\$($_.Name)" } }
            }
        }
        'apply' {
            $moved = @()
            try {
                foreach ($r in $Records | Where-Object from) {
                    if (-not (Test-Path -LiteralPath $r.from)) { continue }
                    [void](New-Item -ItemType Directory -Force (Split-Path $r.to) -ErrorAction Stop)
                    Move-Item -LiteralPath $r.from $r.to -Force -ErrorAction Stop
                    $moved += $r
                }
                [void](Set-RqmRegistry @($RqmSpotlightIcon) @($Records | Where-Object path))
            }
            catch {
                # The runner forgets a step that failed, so nothing may stay in the backup.
                foreach ($r in $moved) { Move-Item -LiteralPath $r.to $r.from -ErrorAction Continue }
                throw
            }
        }
        'undo' {
            $result = Undo-RqmRegistry @($Records | Where-Object path)
            foreach ($r in $Records | Where-Object from) {
                if ((Test-Path -LiteralPath $r.from) -or -not (Test-Path -LiteralPath $r.to)) { $result.Kept++; continue }
                Move-Item -LiteralPath $r.to $r.from -ErrorAction Stop
                $result.Restored++
            }
            $result
        }
    }
}

function Get-RqmSnippingTool { Get-AppxPackage Microsoft.ScreenSketch }
function Remove-RqmSnippingTool { Get-RqmSnippingTool | Remove-AppxPackage -ErrorAction Stop }
function Add-RqmSnippingTool { Add-AppxPackage -RegisterByFamilyName -MainPackage Microsoft.ScreenSketch_8wekyb3d8bbwe -ErrorAction Stop }

function Invoke-RqmCustom-snipping-tool([string]$Action, [object[]]$Records) {
    $ProgressPreference = 'SilentlyContinue' # its progress bar would draw over the menu
    $there = [bool](Get-RqmSnippingTool)
    switch ($Action) {
        'test' { -not $there }
        'read' { if ($Records) { $Records } else { [pscustomobject]@{ oldValue = $there } } }
        'apply' { if ($there) { Remove-RqmSnippingTool } }
        'undo' {
            if ($Records[0].oldValue -and -not $there) { Add-RqmSnippingTool }
            [pscustomobject]@{ Restored = 1; Kept = 0 }
        }
    }
}
