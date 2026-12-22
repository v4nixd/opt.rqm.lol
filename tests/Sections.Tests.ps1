Describe 'the shipped catalog' {
    BeforeAll {
        . "$PSScriptRoot/Load.ps1"
        $all = @(Get-RqmCatalog $RqmCatalogJson)
        function Pc($more = @{}) {
            $s = [ordered]@{ Build = 26200; Edition = 'Professional'; IsLaptop = $false; HasNvidia = $true; MonitorCount = 2; IsAtlas = $false; Tpm = $true; Uefi = $true; FreeGB = 100; PluggedIn = $true; Vendors = @() }
            foreach ($k in $more.Keys) { $s[$k] = $more[$k] }
            [pscustomobject]$s
        }
        function View($pc, $lang = 'ru', $width = 90, $height = 28) {
            $items = @(Select-RqmVisible $all $pc)
            $v = New-RqmView $items $pc (New-RqmSelection $items $pc @{}) $lang $width $height $false
            foreach ($i in $items) { $v.Open[$i.id] = $true }
            $v
        }
    }
    It 'shows "before Atlas" first, and not at all once Atlas is there' {
        (View (Pc)).Section | Should -Be 'before'
        (View (Pc @{ IsAtlas = $true })).Section | Should -Be 'apps'
    }
    It 'starting there runs only its own items, starting elsewhere runs all the others' {
        $v = View (Pc)
        (Select-RqmStart $v).section | Select-Object -Unique | Should -Be 'before'
        $v.Section = 'mods'
        (Select-RqmStart $v).section | Select-Object -Unique | Should -Be @('apps', 'mods', 'windows')
    }
    It 'the clock never shows the weekday, and has one line without the weather' {
        ($all | Where-Object id -like 'mod-clock*' | ConvertTo-Json -Depth 9) | Should -Not -Match '%weekday%'
        $mod = $all | Where-Object id -eq 'mod-clock'
        $off = Resolve-RqmMod $mod $all @{ 'mod-clock' = $true; 'mod-clock-weather' = $false }
        $off.BottomLine | Should -BeExactly ''
        $off.'DateStyle.Hidden' | Should -Be 1
        $on = Resolve-RqmMod $mod $all @{ 'mod-clock' = $true; 'mod-clock-weather' = $true }
        $on.BottomLine | Should -Be '%weather%'
        $on.'DateStyle.Hidden' | Should -Be 0
    }
    It 'a child of something that is off by default is off too' {
        $pc = Pc @{ IsAtlas = $true }
        $v = View $pc
        $v.Selection['faceit'] | Should -BeFalse
        $v.Selection['faceit-vbs'] | Should -BeFalse
        Set-RqmSelection $v.Selection $v.Items 'faceit' $true (New-RqmDefaults $v.Items $pc)
        $v.Selection['faceit-vbs'] | Should -BeTrue
    }
    It 'says what this PC lacks for Atlas' {
        (Get-RqmAtlasChecks (Pc) | Where-Object { -not $_.Ok }) | Should -BeNullOrEmpty
        (Get-RqmAtlasChecks (Pc @{ Edition = 'Core'; Tpm = $false; IsLaptop = $true; PluggedIn = $false }) | Where-Object { -not $_.Ok }).Key | Should -Be @('atlas.edition', 'atlas.tpm', 'atlas.power')
        (Get-RqmAtlasChecks (Pc @{ Edition = 'EnterpriseS' }) | Where-Object { -not $_.Ok }).Key | Should -Be 'atlas.edition'
        $v = View (Pc @{ Edition = 'Core' }) 'en'
        (Format-RqmFrame $v) -join "`n" | Should -Match 'Home'
    }
    It 'marks the app for a device that is plugged in' {
        $v = View (Pc @{ Vendors = @('046D') }) 'en' 100 60
        $v.Section = 'apps'
        (Format-RqmFrame $v | Where-Object { $_ -match 'G HUB' }) | Should -Match 'device found'
        (Format-RqmFrame $v | Where-Object { $_ -match 'SteelSeries' }) | Should -Not -Match 'device found'
    }
    It 'every description fits the smallest window in <lang>' -ForEach @(@{ lang = 'ru' }, @{ lang = 'en' }) {
        foreach ($pc in (Pc), (Pc @{ IsAtlas = $true; Edition = 'Core'; IsLaptop = $true; Tpm = $false })) {
            $v = View $pc $lang
            foreach ($s in @(Get-RqmSections $v)) {
                $v.Section = $s
                $count = @(Get-RqmSectionItems $v).Count
                for ($n = 0; $n -lt $count; $n++) {
                    $v.Cursor = $n
                    @(Format-RqmMenuText $v 39).Count | Should -BeLessOrEqual 21 -Because "$s $n"
                }
            }
        }
    }
    It 'keeps paragraphs apart' {
        Split-RqmText "one two`nthree" 20 | Should -Be @('one two', 'three')
    }
}

Describe 'downloads' {
    BeforeAll { . "$PSScriptRoot/Load.ps1" }
    It 'knows the desktop and the Steam folder' {
        Mock Get-RqmSteam { 'D:\Steam' }
        Expand-RqmPath '%Steam%\millennium' | Should -Be 'D:\Steam\millennium'
        Expand-RqmPath '%Desktop%\a.exe' | Should -Be "$([Environment]::GetFolderPath('Desktop'))\a.exe"
        Expand-RqmPath '%windir%\a' | Should -Be "$env:windir\a"
    }
    It 'a file signed by someone else is refused' {
        Mock Get-AuthenticodeSignature { [pscustomobject]@{ Status = 'Valid'; SignerCertificate = [pscustomobject]@{ Subject = 'CN=Someone, C=SE' } } }
        { Test-RqmSigner 'x.exe' 'eclean Labs AB' } | Should -Throw 'hash mismatch*'
        Mock Get-AuthenticodeSignature { [pscustomobject]@{ Status = 'HashMismatch'; SignerCertificate = [pscustomobject]@{ Subject = 'CN=eclean Labs AB, C=SE' } } }
        { Test-RqmSigner 'x.exe' 'eclean Labs AB' } | Should -Throw 'hash mismatch*'
        Mock Get-AuthenticodeSignature { [pscustomobject]@{ Status = 'Valid'; SignerCertificate = [pscustomobject]@{ Subject = 'CN=eclean Labs AB, C=SE' } } }
        { Test-RqmSigner 'x.exe' 'eclean Labs AB' } | Should -Not -Throw
    }
    It 'a page can name an app Windows registered under a longer name' {
        Mock Get-RqmRegisteredApp { 'Helium.ABC' }
        Resolve-RqmPage 'ms-settings:defaultapps?registeredAppUser={Helium}' | Should -Be 'ms-settings:defaultapps?registeredAppUser=Helium.ABC'
        Resolve-RqmPage 'https://a' | Should -Be 'https://a'
    }
}

Describe 'Arke for programs run as administrator' {
    BeforeAll {
        . "$PSScriptRoot/Load.ps1"
        $RqmArkeSettings = "$TestDrive\settings.json"
        Mock Start-RqmArke {}
        Mock Stop-RqmArke {}
        Mock Restore-RqmExplorer {}
        Mock Invoke-RqmArke { $script:calls += $Argument }
    }
    BeforeEach { $script:calls = @() }
    It 'is registered without a question, and taken back on undo' {
        $set = @{ open_folders_in_arke = $true }
        $before = @(Get-RqmArkeRecords $set @())
        Set-RqmArkeSettings $set
        $calls | Should -Be @('--register-elevated')
        $script:calls = @()
        Undo-RqmArkeSettings $before
        $calls | Should -Be @('--unregister-elevated')
    }
    It 'is not touched when folders stay in Explorer' {
        Remove-Item $RqmArkeSettings -ErrorAction SilentlyContinue
        Set-RqmArkeSettings @{ open_folders_in_arke = $false; theme = 'dark' }
        $calls | Should -Not -Contain '--register-elevated'
    }
}
