function Get-RqmState([string]$Path) {
    $state = [pscustomobject]@{ Lang = $null; Selection = @{}; Applied = @{}; Warning = $null }
    if (-not (Test-Path -LiteralPath $Path)) { return $state }
    try {
        $saved = [IO.File]::ReadAllText($Path) | ConvertFrom-Json
        if ($saved -isnot [Management.Automation.PSCustomObject] -or -not $saved.Selection -or -not $saved.Applied) { throw 'not a state file' }
        $state.Lang = $saved.Lang
        foreach ($p in $saved.Selection.PSObject.Properties) { $state.Selection[$p.Name] = $p.Value }
        foreach ($p in $saved.Applied.PSObject.Properties) { $state.Applied[$p.Name] = @($p.Value) }
    }
    catch {
        Move-Item -LiteralPath $Path "$Path.bad" -Force
        $state = [pscustomobject]@{ Lang = $null; Selection = @{}; Applied = @{}; Warning = 'state.broken' }
    }
    $state
}

function Save-RqmState($State, [string]$Path) {
    [void](New-Item -ItemType Directory -Force (Split-Path $Path))
    $json = [pscustomobject]@{ Lang = $State.Lang; Selection = $State.Selection; Applied = $State.Applied } | ConvertTo-Json -Depth 6
    # Written next to the target and swapped in, so a power cut cannot leave half a file.
    [IO.File]::WriteAllText("$Path.new", $json)
    if (Test-Path -LiteralPath $Path) { [IO.File]::Replace("$Path.new", $Path, [NullString]::Value) }
    else { [IO.File]::Move("$Path.new", $Path) }
}
