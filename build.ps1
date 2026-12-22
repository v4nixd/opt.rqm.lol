# Joins src/ and catalog/ into dist/requiem.ps1. Runs in Windows PowerShell 5.1 and PowerShell 7.
param(
    [ValidatePattern('^\d+\.\d+\.\d+$')]
    [string]$Version = [IO.File]::ReadAllText("$PSScriptRoot/VERSION").Trim()
)
$ErrorActionPreference = 'Stop'

function Read-Source([string]$Path) { [IO.File]::ReadAllText($Path).Replace("`r`n", "`n").TrimEnd() }
function ConvertTo-Embedded([string]$Name, [string]$Path) {
    $json = Read-Source $Path
    [void]($json | ConvertFrom-Json)
    if ($json -match "(?m)^'@") { throw "$Path has a line that would end the here-string" }
    "`$$Name = @'`n$json`n'@"
}

$parts = @(
    "`$RqmVersion = '$Version'"
    ConvertTo-Embedded 'RqmStringsJson' "$PSScriptRoot/catalog/strings.json"
    ConvertTo-Embedded 'RqmCatalogJson' "$PSScriptRoot/catalog/catalog.json"
    Get-ChildItem "$PSScriptRoot/src" -Filter *.ps1 | Sort-Object Name | ForEach-Object { Read-Source $_.FullName }
)

$dist = "$PSScriptRoot/dist"
[void](New-Item -ItemType Directory -Force $dist)
$utf8 = New-Object Text.UTF8Encoding $false
[IO.File]::WriteAllText("$dist/requiem.ps1", ($parts -join "`n`n") + "`n", $utf8)
$hash = (Get-FileHash "$dist/requiem.ps1" -Algorithm SHA256).Hash.ToLower()
[IO.File]::WriteAllText("$dist/version.json", "{`"version`":`"$Version`",`"sha256`":`"$hash`"}`n", $utf8)
