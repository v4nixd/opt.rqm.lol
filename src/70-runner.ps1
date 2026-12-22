function Test-RqmItem($Item, [hashtable]$Settings) {
    if ($Item.type -eq 'registry') { Test-RqmRegistry $Item.data.values }
    elseif ($Item.type -eq 'windhawk') { Test-RqmMod $Item.data.mod $Settings }
    elseif ($Item.type -eq 'arke') { Test-RqmArkeSettings $Settings }
    elseif ($Item.type -eq 'open') { $true }
    else { Invoke-RqmCustom $Item.data.handler 'test' }
}

function New-RqmPlan([object[]]$Items, [hashtable]$Selection, $State, [string[]]$Installed) {
    $install = @(); $apply = @(); $undo = @()
    foreach ($i in $Items) {
        if ($i.type -eq 'option') { continue } # part of its mod
        $applied = $State.Applied.ContainsKey($i.id)
        if (Test-RqmApp $i) {
            if ($Selection[$i.id] -and -not (Test-RqmInstalled $i $Installed)) { $install += [pscustomobject]@{ Item = $i; Action = 'install' } }
        }
        elseif ($Selection[$i.id]) {
            $settings = if ($i.type -in 'windhawk', 'arke') { Resolve-RqmMod $i $Items $Selection }
            if (-not $applied -or -not (Test-RqmItem $i $settings)) { $apply += [pscustomobject]@{ Item = $i; Action = 'apply'; Settings = $settings } }
        }
        elseif ($applied -and $i.type -ne 'open') { $undo += [pscustomobject]@{ Item = $i; Action = 'undo' } }
    }
    $install + $apply + $undo
}

# Returns a message key, or nothing. Throws 'err.key|detail' when the step failed.
function Invoke-RqmStep($Step, $State, [string]$StatePath) {
    $i = $Step.Item
    $records = @($State.Applied[$i.id] | Where-Object { $_ })
    switch ($Step.Action) {
        'install' {
            if ($i.type -eq 'download') { Install-RqmDownload $i.data }
            if ($i.type -eq 'drivers') { Save-RqmNetDrivers }
            if ($i.type -eq 'edition') { Set-RqmPro }
            # winget takes the 64-bit library for the 32-bit one an app asks for. The app's own install shows if this helped.
            foreach ($id in $i.data.x86) { [void](Install-RqmPackage $id -X86) }
            foreach ($id in $i.data.packages) {
                $r = Install-RqmPackage $id $i.data.location
                # winget also reports "already installed" as a failure, so the check below decides.
                if (-not (Wait-RqmPackage $id $r.Ok)) {
                    $key = if ($r.Ok) { 'err.notfound' } else { Get-RqmWingetError $r.Code }
                    throw "$key|$id`: $($r.Message)"
                }
            }
            $State.Applied[$i.id] = @()
            if ($i.data.start) {
                Set-RqmJsonFiles @($i.data.json | Where-Object { $_ -and -not (Test-Path -LiteralPath (Expand-RqmPath $_.file)) })
                Open-RqmStoreApp $i.data.start $i.data.tray
                if ($i.data.welcome) { 'open.welcome' }
            }
        }
        'apply' {
            $had = $State.Applied.ContainsKey($i.id)
            $before = @(
                if ($i.type -eq 'registry') { Get-RqmRegistryRecords $i.data.values $records }
                elseif ($i.type -eq 'windhawk') { Get-RqmModRecord $i.data.mod $Step.Settings $records }
                elseif ($i.type -eq 'arke') { Get-RqmArkeRecords $Step.Settings $records }
                elseif ($i.type -ne 'open') { Invoke-RqmCustom $i.data.handler 'read' $records }
            )
            try {
                # On disk before the change: a crash in between must not lose the old value.
                $State.Applied[$i.id] = $before
                try { Save-RqmState $State $StatePath } catch { throw "err.save|$_" }
                if ($i.type -eq 'registry') { [void](Set-RqmRegistry $i.data.values $before) }
                elseif ($i.type -eq 'windhawk') { Set-RqmMod $i.data.mod $Step.Settings }
                elseif ($i.type -eq 'arke') { Set-RqmArkeSettings $Step.Settings }
                elseif ($i.type -eq 'open') { foreach ($url in $i.data.urls) { Open-RqmPage $url } }
                else { [void](Invoke-RqmCustom $i.data.handler 'apply' $before) }
            }
            catch {
                if ($had) { $State.Applied[$i.id] = $records } else { $State.Applied.Remove($i.id) }
                throw
            }
            if (-not (Test-RqmItem $i $Step.Settings)) { throw 'err.notkept|' }
            if ($i.type -eq 'open') { 'open.next' }
        }
        'undo' {
            $u = if ($i.type -eq 'registry') { Undo-RqmRegistry $records } elseif ($i.type -eq 'windhawk') { Undo-RqmMod $i.data.mod $records } elseif ($i.type -eq 'arke') { Undo-RqmArkeSettings $records } else { Invoke-RqmCustom $i.data.handler 'undo' $records }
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
        $r = [pscustomobject]@{ Id = $step.Item.id; Status = 'done'; Message = $null; Detail = $null; After = $step.Item.after; Seconds = 0.0 }
        $clock = [Diagnostics.Stopwatch]::StartNew()
        if (-not $stopped -and (& $OnProgress $n $results) -eq 'stop') { $stopped = $true }
        $parent = $results | Where-Object { $_.Id -eq $step.Item.parent -and $_.Status -ne 'done' }
        if ($stopped) { $r.Status = 'skipped'; $r.Message = 'run.stopped' }
        elseif ($parent) { $r.Status = 'skipped'; $r.Message = 'run.parent' }
        else {
            try { $r.Message = Invoke-RqmStep $step $State $StatePath }
            catch {
                $r.Status = 'error'
                if ("$_" -match '^(err\.[a-z]+)\|(.*)') { $r.Message = $Matches[1]; $r.Detail = $Matches[2] }
                else {
                    # Windows guards a few settings against scripts, whatever rights they have.
                    $denied = $_.Exception -is [UnauthorizedAccessException] -or $_.Exception -is [Security.SecurityException]
                    $r.Message = if ($denied) { 'err.denied' } else { 'err.unknown' }
                    $r.Detail = "$_"
                }
            }
            try { Save-RqmState $State $StatePath }
            catch { if ($r.Status -eq 'done') { $r.Status = 'error'; $r.Message = 'err.save'; $r.Detail = "$_" } }
        }
        Write-RqmLog "$($step.Action) $($r.Id): $($r.Status) $($r.Message) $($r.Detail)"
        $r.Seconds = $clock.Elapsed.TotalSeconds
        $results += $r
    }
    $results
}
