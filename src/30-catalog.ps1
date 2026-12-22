function Get-RqmCatalog([string]$Json) {
    # PowerShell 5.1 emits a JSON array as one object, so it is unrolled here.
    $parsed = $Json | ConvertFrom-Json
    foreach ($item in $parsed) { $item }
}

function Test-RqmCatalog([object[]]$Items) {
    $ids = [Collections.ArrayList]@($Items | ForEach-Object { $_.id })
    $ids | Group-Object | Where-Object Count -gt 1 | ForEach-Object { "duplicate id: $($_.Name)" }
    foreach ($i in $Items) {
        if ($i.parent -and $i.parent -notin $ids) { "$($i.id): unknown parent $($i.parent)" }
        elseif ($i.parent -and $ids.IndexOf($i.parent) -gt $ids.IndexOf($i.id)) { "$($i.id): parent $($i.parent) must come first" }
        if ($i.section -notin 'before', 'apps', 'mods', 'windows') { "$($i.id): unknown section $($i.section)" }
        if ($i.type -notin 'winget', 'download', 'windhawk', 'option', 'registry', 'custom') { "$($i.id): unknown type $($i.type)" }
        foreach ($w in $i.when) { if ($w -notin 'nvidia', 'multimonitor', 'laptop') { "$($i.id): unknown when $w" } }
        if ($i.type -eq 'winget' -and -not $i.data.packages) { "$($i.id): no packages" }
        if ($i.type -eq 'registry' -and -not $i.data.values) { "$($i.id): no values" }
        $needed = switch ($i.type) { 'download' { 'url', 'sha256', 'path' } 'windhawk' { 'mod' } 'option' { 'on', 'off' } }
        foreach ($field in $needed) { if (-not $i.data.$field) { "$($i.id): no $field" } }
        if ($i.type -eq 'option' -and $i.data.needs -and $i.data.needs -notin $ids) { "$($i.id): needs unknown $($i.data.needs)" }
        foreach ($field in 'title', 'desc') {
            foreach ($lang in 'ru', 'en') { if (-not $i.$field.$lang) { "$($i.id): missing $lang $field" } }
        }
    }
}

# Apps get installed and stay. Everything else can be undone.
function Test-RqmApp($Item) { $Item.type -in 'winget', 'download' }

function Test-RqmInstalled($Item, [string[]]$Installed) {
    if ($Item.type -eq 'download') { Test-RqmDownload $Item.data } else { -not @($Item.data.packages | Where-Object { $_ -notin $Installed }).Count }
}

function Select-RqmVisible([object[]]$Items, $System) {
    $facts = @{
        nvidia       = $System.HasNvidia
        multimonitor = $System.MonitorCount -gt 1
        laptop       = $System.IsLaptop
    }
    $shown = @{}
    foreach ($i in $Items) {
        $fits = -not @($i.when | Where-Object { -not $facts[$_] }).Count
        if ($fits -and (-not $i.parent -or $shown[$i.parent])) { $shown[$i.id] = $true; $i }
    }
}

function New-RqmSelection([object[]]$Items, $System, [hashtable]$Saved) {
    $selection = @{}
    foreach ($i in $Items) {
        $selection[$i.id] =
            if ($Saved.ContainsKey($i.id)) { [bool]$Saved[$i.id] }
            elseif ($System.IsLaptop -and $null -ne $i.defaultLaptop) { [bool]$i.defaultLaptop }
            else { [bool]$i.default }
    }
    $selection
}

# With $Defaults everything below a switched on item goes back to the preset.
function Set-RqmSelection([hashtable]$Selection, [object[]]$Items, [string]$Id, [bool]$Value, [hashtable]$Defaults) {
    $Selection[$Id] = $Value
    if ($Value) {
        $parent = ($Items | Where-Object id -eq $Id).parent
        if ($parent) { Set-RqmSelection $Selection $Items $parent $true }
        if ($Defaults) {
            foreach ($child in $Items | Where-Object { $_.parent -eq $Id -and $Defaults[$_.id] }) { Set-RqmSelection $Selection $Items $child.id $true $Defaults }
        }
    }
    else {
        foreach ($child in $Items | Where-Object parent -eq $Id) { Set-RqmSelection $Selection $Items $child.id $false }
    }
}
