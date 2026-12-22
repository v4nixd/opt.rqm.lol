function Get-RqmCatalog([string]$Json) {
    # PowerShell 5.1 emits a JSON array as one object, so it is unrolled here.
    $parsed = $Json | ConvertFrom-Json
    foreach ($item in $parsed) { $item }
}

function Test-RqmCatalog([object[]]$Items) {
    $ids = @($Items | ForEach-Object { $_.id })
    $ids | Group-Object | Where-Object Count -gt 1 | ForEach-Object { "duplicate id: $($_.Name)" }
    foreach ($i in $Items) {
        if ($i.parent -and $i.parent -notin $ids) { "$($i.id): unknown parent $($i.parent)" }
        if ($i.section -notin 'before', 'apps', 'mods', 'windows') { "$($i.id): unknown section $($i.section)" }
        if ($i.type -notin 'winget', 'registry', 'custom') { "$($i.id): unknown type $($i.type)" }
        foreach ($w in $i.when) { if ($w -notin 'nvidia', 'multimonitor', 'laptop') { "$($i.id): unknown when $w" } }
        if ($i.type -eq 'winget' -and -not $i.data.packages) { "$($i.id): no packages" }
        if ($i.type -eq 'registry' -and -not $i.data.values) { "$($i.id): no values" }
        foreach ($field in 'title', 'desc') {
            foreach ($lang in 'ru', 'en') { if (-not $i.$field.$lang) { "$($i.id): missing $lang $field" } }
        }
    }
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
