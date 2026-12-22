function Get-RqmSystemInfo {
    $cv = Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion'
    $chassis = @(Get-CimInstance Win32_SystemEnclosure | ForEach-Object { $_.ChassisTypes })
    Add-Type -AssemblyName System.Windows.Forms
    $tpm = Get-CimInstance -Namespace root\cimv2\Security\MicrosoftTpm Win32_Tpm -ErrorAction SilentlyContinue
    $usb = Get-CimInstance Win32_PnPEntity -Filter "PNPDeviceID LIKE 'USB%VID%'" -Property PNPDeviceID
    [pscustomobject]@{
        Build        = [int]$cv.CurrentBuildNumber
        Edition      = [string]$cv.EditionID
        IsLaptop     = [bool]($chassis | Where-Object { $_ -in 8, 9, 10, 14, 30, 31, 32 })
        HasNvidia    = [bool](Get-CimInstance Win32_VideoController | Where-Object PNPDeviceID -like '*VEN_10DE*')
        MonitorCount = [Windows.Forms.Screen]::AllScreens.Count
        IsAtlas      = Test-Path "$env:windir\AtlasDesktop"
        Tpm          = "$($tpm.SpecVersion)" -like '2.*'
        Uefi         = Test-Path 'HKLM:\SYSTEM\CurrentControlSet\Control\SecureBoot\State'
        FreeGB       = [int][Math]::Floor((Get-CimInstance Win32_LogicalDisk -Filter "DeviceID = '$env:SystemDrive'").FreeSpace / 1GB)
        Vendors      = @($usb | ForEach-Object { if ($_.PNPDeviceID -match 'VID_([0-9A-F]{4})') { $Matches[1] } } | Select-Object -Unique)
        PluggedIn    = [Windows.Forms.SystemInformation]::PowerStatus.PowerLineStatus -ne 'Offline'
    }
}
