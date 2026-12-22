$root = Split-Path $PSScriptRoot
foreach ($f in Get-ChildItem "$root/src" -Filter *.ps1 | Where-Object Name -ne '99-main.ps1' | Sort-Object Name) { . $f.FullName }
$RqmStringsJson = [IO.File]::ReadAllText("$root/catalog/strings.json")
$RqmCatalogJson = if (Test-Path "$root/catalog/catalog.json") { [IO.File]::ReadAllText("$root/catalog/catalog.json") }
