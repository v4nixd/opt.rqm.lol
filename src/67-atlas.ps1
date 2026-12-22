$RqmDriverFolder = 'Requiem Drivers'

# The system disk is wiped by the new Windows, so only another one will do.
# A stick comes last: it is likely to become the Atlas stick.
function Get-RqmOtherDrive {
    Get-CimInstance Win32_LogicalDisk -Filter 'DriveType = 2 OR DriveType = 3' |
        Where-Object { $_.DeviceID -ne $env:SystemDrive -and $_.FreeSpace -gt 1GB } |
        Sort-Object DriveType -Descending | Select-Object -First 1 | ForEach-Object { "$($_.DeviceID)\" }
}

function Export-RqmDriver([string]$Inf, [string]$To) {
    $output = pnputil.exe /export-driver $Inf $To 2>&1
    if ($LASTEXITCODE) { throw "pnputil $Inf`: $output" }
}

# Without its network driver a new Windows cannot go online to get anything else.
function Save-RqmNetDrivers {
    # oem*.inf came from the PC maker. All others are part of Windows.
    $infs = @(Get-CimInstance Win32_PnPSignedDriver -Filter "DeviceClass = 'NET'" | Where-Object InfName -like 'oem*' | Select-Object -ExpandProperty InfName -Unique)
    if (-not $infs) { return 'drivers.builtin' }
    $drive = Get-RqmOtherDrive
    if (-not $drive) { throw 'err.drive|' }
    foreach ($inf in $infs) {
        $to = Join-Path $drive "$RqmDriverFolder\$($inf -replace '\.inf$')"
        [void](New-Item -ItemType Directory -Force $to -ErrorAction Stop)
        Export-RqmDriver $inf $to
    }
    'drivers.saved'
}

# The N editions are left out: their Pro takes another key.
$RqmHomeEditions = 'Core', 'CoreSingleLanguage', 'CoreCountrySpecific'

function Get-RqmEdition { [string](Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion').EditionID }

# The key is the public one Microsoft gives out for this. It changes the edition and activates nothing.
function Set-RqmPro {
    $p = Start-Process "$env:windir\System32\changepk.exe" -ArgumentList '/ProductKey VK7JG-NPHTM-C97JM-9MPGT-3V66T' -PassThru -ErrorAction Stop
    Wait-RqmProcess $p 'install'
    $code = '0x{0:X8}' -f $p.ExitCode
    Write-RqmLog "changepk -> $code"
    if ($p.ExitCode -and (Get-RqmEdition) -in $RqmHomeEditions) { throw "err.edition|changepk: $code" }
}

# What Atlas needs, as { Ok; Key }. Only the installer of Atlas knows for sure.
function Get-RqmAtlasChecks($System) {
    [pscustomobject]@{ Ok = $System.Edition -notmatch '^(Core|EnterpriseS|IoTEnterpriseS|Server)'; Key = 'atlas.edition' }
    [pscustomobject]@{ Ok = $System.Tpm; Key = 'atlas.tpm' }
    [pscustomobject]@{ Ok = $System.Uefi; Key = 'atlas.uefi' }
    [pscustomobject]@{ Ok = $System.FreeGB -ge 10; Key = 'atlas.space' }
    if ($System.IsLaptop) { [pscustomobject]@{ Ok = $System.PluggedIn; Key = 'atlas.power' } }
}
