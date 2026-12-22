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
        if ($i.type -notin 'winget', 'download', 'windhawk', 'arke', 'option', 'open', 'drivers', 'edition', 'registry', 'custom') { "$($i.id): unknown type $($i.type)" }
        foreach ($w in $i.when) { if ($w -notin 'nvidia', 'multimonitor', 'laptop', 'atlas', 'noatlas', 'home') { "$($i.id): unknown when $w" } }
        if ($i.type -eq 'winget' -and -not $i.data.packages) { "$($i.id): no packages" }
        if ($i.type -eq 'registry' -and -not $i.data.values) { "$($i.id): no values" }
        $needed = switch ($i.type) { 'download' { 'path'; if ($i.data.repo) { 'asset' } elseif ($i.data.signer) { 'url' } else { 'url', 'sha256' } } 'windhawk' { 'mod' } 'arke' { 'settings' } 'open' { 'urls' } 'option' { 'on', 'off' } }
        foreach ($field in $needed) { if (-not $i.data.$field) { "$($i.id): no $field" } }
        if ($i.type -eq 'option' -and $i.data.needs -and $i.data.needs -notin $ids) { "$($i.id): needs unknown $($i.data.needs)" }
        foreach ($field in 'title', 'desc') {
            foreach ($lang in 'ru', 'en') { if (-not $i.$field.$lang) { "$($i.id): missing $lang $field" } }
        }
    }
}

# Apps get installed and stay. Everything else can be undone.
function Test-RqmApp($Item) { $Item.type -in 'winget', 'download', 'drivers', 'edition' }

# Without winget: leaves out the apps it would install and what is ticked inside them.
function Select-RqmPossible([object[]]$Items, [hashtable]$Selection, [string[]]$Installed) {
    $out = @{}
    foreach ($i in $Items) {
        $missing = $i.type -eq 'winget' -and -not (Test-RqmInstalled $i $Installed)
        if ($missing -or ($i.parent -and $out[$i.parent] -and $Selection[$i.id])) { $out[$i.id] = $true } else { $i }
    }
}

function Test-RqmInstalled($Item, [string[]]$Installed) {
    if ($Item.type -eq 'download') { Test-RqmDownload $Item.data } elseif ($Item.type -in 'drivers', 'edition') { $false } else { -not @($Item.data.packages | Where-Object { $_ -notin $Installed }).Count }
}

function Select-RqmVisible([object[]]$Items, $System) {
    $facts = @{
        nvidia       = $System.HasNvidia
        multimonitor = $System.MonitorCount -gt 1
        laptop       = $System.IsLaptop
        atlas        = $System.IsAtlas
        noatlas      = -not $System.IsAtlas
        home         = $System.Edition -in $RqmHomeEditions
    }
    $shown = @{}
    foreach ($i in $Items) {
        $fits = -not @($i.when | Where-Object { -not $facts[$_] }).Count
        if ($fits -and (-not $i.parent -or $shown[$i.parent])) { $shown[$i.id] = $true; $i }
    }
}

function New-RqmDefaults([object[]]$Items, $System) {
    $defaults = @{}
    foreach ($i in $Items) { $defaults[$i.id] = [bool]$(if ($System.IsLaptop -and $null -ne $i.defaultLaptop) { $i.defaultLaptop } else { $i.default }) }
    $defaults
}

function New-RqmSelection([object[]]$Items, $System, [hashtable]$Saved) {
    $selection = New-RqmDefaults $Items $System
    foreach ($i in $Items) {
        if ($Saved.ContainsKey($i.id)) { $selection[$i.id] = [bool]$Saved[$i.id] }
        if ($i.parent -and -not $selection[$i.parent]) { $selection[$i.id] = $false }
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
