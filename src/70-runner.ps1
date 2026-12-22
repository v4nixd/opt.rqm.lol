function Test-RqmItem($Item) {
    if ($Item.type -eq 'registry') { Test-RqmRegistry $Item.data.values }
    else { Invoke-RqmCustom $Item.data.handler 'test' }
}

function New-RqmPlan([object[]]$Items, [hashtable]$Selection, $State, [string[]]$Installed) {
    $install = @(); $apply = @(); $undo = @()
    foreach ($i in $Items) {
        $applied = $State.Applied.ContainsKey($i.id)
        if ($i.type -eq 'winget') {
            $missing = @($i.data.packages | Where-Object { $_ -notin $Installed })
            if ($Selection[$i.id] -and $missing) { $install += [pscustomobject]@{ Item = $i; Action = 'install' } }
        }
        elseif ($Selection[$i.id]) {
            if (-not $applied -or -not (Test-RqmItem $i)) { $apply += [pscustomobject]@{ Item = $i; Action = 'apply' } }
        }
        elseif ($applied) { $undo += [pscustomobject]@{ Item = $i; Action = 'undo' } }
    }
    $install + $apply + $undo
}

# Returns a message key, or nothing. Throws when the step failed.
function Invoke-RqmStep($Step, $State) {
    $i = $Step.Item
    $records = @($State.Applied[$i.id] | Where-Object { $_ })
    switch ($Step.Action) {
        'install' {
            foreach ($id in $i.data.packages) {
                $r = Install-RqmPackage $id
                # winget also reports "already installed" as a failure, so the check below decides.
                if (-not (Test-RqmPackage $id)) { throw "$id`: $(if ($r.Ok) { 'not found after install' } else { $r.Message })" }
            }
            $State.Applied[$i.id] = @()
        }
        'apply' {
            $State.Applied[$i.id] = @(
                if ($i.type -eq 'registry') { Set-RqmRegistry $i.data.values $records }
                else { Invoke-RqmCustom $i.data.handler 'apply' $records }
            )
            if (-not (Test-RqmItem $i)) { throw 'the value did not stick' }
        }
        'undo' {
            $u = if ($i.type -eq 'registry') { Undo-RqmRegistry $records } else { Invoke-RqmCustom $i.data.handler 'undo' $records }
            $State.Applied.Remove($i.id)
            if ($u.Kept) { 'undo.kept' }
        }
    }
}

# $OnProgress gets the step index and the results so far. Returning 'stop' skips the rest.
function Invoke-RqmPlan([object[]]$Plan, $State, [string]$StatePath, [scriptblock]$OnProgress) {
    $results = @()
    $stopped = $false
    for ($n = 0; $n -lt $Plan.Count; $n++) {
        $step = $Plan[$n]
        $r = [pscustomobject]@{ Id = $step.Item.id; Status = 'done'; Message = $null; After = $step.Item.after }
        if (-not $stopped -and (& $OnProgress $n $results) -eq 'stop') { $stopped = $true }
        $parent = $results | Where-Object { $_.Id -eq $step.Item.parent -and $_.Status -ne 'done' }
        if ($stopped) { $r.Status = 'skipped'; $r.Message = 'run.stopped' }
        elseif ($parent) { $r.Status = 'skipped'; $r.Message = 'run.parent' }
        else {
            try { $r.Message = Invoke-RqmStep $step $State }
            catch { $r.Status = 'error'; $r.Message = "$_" }
            Save-RqmState $State $StatePath
        }
        Write-RqmLog "$($step.Action) $($r.Id): $($r.Status) $($r.Message)"
        $results += $r
    }
    $results
}
