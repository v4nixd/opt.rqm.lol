# Runs the tests: powershell -NoProfile -ExecutionPolicy Bypass -File tests/run.ps1 [-Path tests/X.Tests.ps1]
param([string[]]$Path = $PSScriptRoot)
$ErrorActionPreference = 'Stop'
$local = Get-ChildItem (Join-Path $PSScriptRoot '../.tools/Pester/*/Pester.psd1') -ErrorAction SilentlyContinue | Select-Object -Last 1
if ($local) { Import-Module $local.FullName } else { Import-Module Pester -MinimumVersion 5.5 }
$c = New-PesterConfiguration
$c.Run.Path = $Path
$c.Run.Exit = $true
$c.Output.Verbosity = 'Detailed'
Invoke-Pester -Configuration $c
