function Read-RqmValue([string]$Path, [string]$Name) {
    $key = if (Test-Path -LiteralPath $Path) { Get-Item -LiteralPath $Path }
    if ($key -and $key.GetValueNames() -contains $Name) {
        [pscustomobject]@{
            Kind  = [string]$key.GetValueKind($Name)
            Value = $key.GetValue($Name, $null, [Microsoft.Win32.RegistryValueOptions]::DoNotExpandEnvironmentNames)
        }
    }
}

function Set-RqmRegistry([object[]]$Values, [object[]]$Previous) {
    $done = @()
    try {
        foreach ($v in $Values) {
            $record = $Previous | Where-Object { $_.path -eq $v.path -and $_.name -eq $v.name } | Select-Object -First 1
            $now = Read-RqmValue $v.path $v.name
            $new = [pscustomobject]@{
                path     = $v.path
                name     = $v.name
                existed  = if ($record) { $record.existed } else { [bool]$now }
                oldKind  = if ($record) { $record.oldKind } else { $now.Kind }
                oldValue = if ($record) { $record.oldValue } else { $now.Value }
                newValue = $v.value
            }
            # New-Item -Force on an existing key would wipe it.
            if (-not (Test-Path -LiteralPath $v.path)) { [void](New-Item $v.path -Force -ErrorAction Stop) }
            [void](New-ItemProperty -LiteralPath $v.path -Name $v.name -Value $v.value -PropertyType $v.kind -Force -ErrorAction Stop)
            $done += $new
        }
    }
    catch {
        [void](Undo-RqmRegistry $done)
        throw
    }
    $done
}

function Undo-RqmRegistry([object[]]$Records) {
    $result = [pscustomobject]@{ Restored = 0; Kept = 0 }
    foreach ($r in $Records) {
        $now = Read-RqmValue $r.path $r.name
        if (-not $now -or [string]$now.Value -cne [string]$r.newValue) { $result.Kept++; continue }
        if ($r.existed) {
            [void](New-ItemProperty -LiteralPath $r.path -Name $r.name -Value $r.oldValue -PropertyType $r.oldKind -Force -ErrorAction Stop)
        }
        else { Remove-ItemProperty -LiteralPath $r.path -Name $r.name -ErrorAction Stop }
        $result.Restored++
    }
    $result
}

function Test-RqmRegistry([object[]]$Values) {
    foreach ($v in $Values) {
        $now = Read-RqmValue $v.path $v.name
        if (-not $now -or [string]$now.Value -cne [string]$v.value) { return $false }
    }
    $true
}
