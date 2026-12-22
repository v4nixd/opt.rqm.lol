$RqmDirectXPath = 'HKCU:\Software\Microsoft\DirectX\UserGpuPreferences'
$RqmHighPerformance = '8c5e7fda-e8bf-4a96-9a85-a6e23a8c635c'

function Merge-RqmDirectXSettings([string]$Text, [string]$Key, [string]$Value) {
    $parts = @($Text -split ';' | Where-Object { $_ -and $_ -notlike "$Key=*" })
    if ($Value) { $parts += "$Key=$Value" }
    -join ($parts | ForEach-Object { "$_;" })
}

function Get-RqmPowerPlan {
    if ("$(powercfg /getactivescheme)" -match '[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}') { $Matches[0] }
}

function Set-RqmPowerPlan([string]$Guid) {
    $output = powercfg /setactive $Guid 2>&1
    if ($LASTEXITCODE) { throw "powercfg: $output" }
}

# read returns undo records without changing anything, apply returns them after the change, undo returns { Restored; Kept }, test returns a bool.
function Invoke-RqmCustom([string]$Id, [string]$Action, [object[]]$Records) {
    & "Invoke-RqmCustom-$Id" $Action $Records
}

function Invoke-RqmCustom-windowed-games([string]$Action, [object[]]$Records) {
    $name = 'DirectXUserGlobalSettings'
    $key = 'SwapEffectUpgradeEnable'
    $text = [string](Read-RqmValue $RqmDirectXPath $name).Value
    $now = if ($text -match "(?:^|;)$key=([^;]*)") { $Matches[1] }
    switch ($Action) {
        'test' { $now -eq '1' }
        'read' { if ($Records) { $Records } else { [pscustomobject]@{ oldValue = $now } } }
        'apply' {
            $old = if ($Records) { $Records[0].oldValue } else { $now }
            $value = [pscustomobject]@{ path = $RqmDirectXPath; name = $name; kind = 'String'; value = Merge-RqmDirectXSettings $text $key '1' }
            [void](Set-RqmRegistry @($value) @())
            [pscustomobject]@{ oldValue = $old }
        }
        'undo' {
            if ($now -eq $Records[0].oldValue) { return [pscustomobject]@{ Restored = 1; Kept = 0 } }
            if ($now -ne '1') { return [pscustomobject]@{ Restored = 0; Kept = 1 } }
            $value = [pscustomobject]@{ path = $RqmDirectXPath; name = $name; kind = 'String'; value = Merge-RqmDirectXSettings $text $key $Records[0].oldValue }
            [void](Set-RqmRegistry @($value) @())
            [pscustomobject]@{ Restored = 1; Kept = 0 }
        }
    }
}

function Invoke-RqmCustom-power-plan([string]$Action, [object[]]$Records) {
    $now = Get-RqmPowerPlan
    switch ($Action) {
        'test' { $now -eq $RqmHighPerformance }
        'read' { if ($Records) { $Records } else { [pscustomobject]@{ oldValue = $now } } }
        'apply' {
            $old = if ($Records) { $Records[0].oldValue } else { $now }
            Set-RqmPowerPlan $RqmHighPerformance
            [pscustomobject]@{ oldValue = $old }
        }
        'undo' {
            if ($now -eq $Records[0].oldValue) { return [pscustomobject]@{ Restored = 1; Kept = 0 } }
            if ($now -ne $RqmHighPerformance) { return [pscustomobject]@{ Restored = 0; Kept = 1 } }
            Set-RqmPowerPlan $Records[0].oldValue
            [pscustomobject]@{ Restored = 1; Kept = 0 }
        }
    }
}
