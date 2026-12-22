function Get-RqmSystemInfo {
    $cv = Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion'
    $chassis = @(Get-CimInstance Win32_SystemEnclosure | ForEach-Object { $_.ChassisTypes })
    Add-Type -AssemblyName System.Windows.Forms
    [pscustomobject]@{
        Build        = [int]$cv.CurrentBuildNumber
        Edition      = [string]$cv.EditionID
        IsX64        = $env:PROCESSOR_ARCHITECTURE -eq 'AMD64'
        IsLaptop     = [bool]($chassis | Where-Object { $_ -in 8, 9, 10, 14, 30, 31, 32 })
        HasNvidia    = [bool](Get-CimInstance Win32_VideoController | Where-Object PNPDeviceID -like '*VEN_10DE*')
        MonitorCount = [Windows.Forms.Screen]::AllScreens.Count
        IsAtlas      = Test-Path "$env:windir\AtlasDesktop"
    }
}
