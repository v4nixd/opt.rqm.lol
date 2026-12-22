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
    It 'offers Home to Pro only on Home, and never ticks it by itself' {
        foreach ($e in 'Core', 'CoreSingleLanguage', 'CoreCountrySpecific') {
            $v = View (Pc @{ Edition = $e })
            'home-pro' | Should -BeIn $v.Items.id
            $v.Selection['home-pro'] | Should -BeFalse
        }
        # The N editions need another key, and Atlas has replaced Windows by then.
        foreach ($pc in (Pc), (Pc @{ Edition = 'CoreN' }), (Pc @{ Edition = 'Core'; IsAtlas = $true })) { 'home-pro' | Should -Not -BeIn (View $pc).Items.id }
    }
    It 'changes the edition last: Windows may restart right away' {
        $v = View (Pc @{ Edition = 'Core' })
        $v.Selection['home-pro'] = $true
        $plan = @(New-RqmPlan (Select-RqmStart $v) $v.Selection ([pscustomobject]@{ Applied = @{} }) @())
        $plan[-1].Item.id | Should -Be 'home-pro'
        $v.Plan = $plan
        (Format-RqmSummary $v 100) -join "`n" | Should -Match ([regex]::Escape((Get-RqmText 'sum.edition' 'ru')))
    }
    It 'does not try to go back to Home when it is unticked' {
        $v = View (Pc @{ Edition = 'Core' })
        @(New-RqmPlan (Select-RqmStart $v) @{ 'home-pro' = $false } ([pscustomobject]@{ Applied = @{ 'home-pro' = @() } }) @()) | Should -BeNullOrEmpty
    }
    It 'the PC signature only writes texts Windows shows' {
        $i = $all | Where-Object id -eq 'pc-signature'
        $i.section | Should -Be 'windows'
        $i.data.values.name | Should -Be @('Manufacturer', 'Model', 'SupportURL')
    }
    It 'leaves the widgets to Atlas, which has them off already and whose setting Windows protects' {
        'widgets' | Should -BeIn (View (Pc)).Items.id
        'widgets' | Should -Not -BeIn (View (Pc @{ IsAtlas = $true })).Items.id
        ($all | Where-Object id -eq 'w2').data.values.name | Should -Not -Contain 'AllowNewsAndInterests'
    }
    It 'ticks the translucent Start menu and the builder signature from the start' {
        foreach ($id in 'mod-start', 'pc-signature') { ($all | Where-Object id -eq $id).default | Should -BeTrue -Because $id }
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
        $RqmArke = "$TestDrive\arke.exe"
        Mock Start-RqmArke {}
        Mock Stop-RqmArke {}
        Mock Restore-RqmExplorer {}
        Mock Invoke-RqmArke { $script:calls += $Argument }
    }
    BeforeEach { $script:calls = @(); 'x' | Set-Content $RqmArke }
    It 'is registered without a question, and taken back on undo' {
        $set = @{ open_folders_in_arke = $true }
        $before = @(Get-RqmArkeRecords $set @())
        Set-RqmArkeSettings $set
        $calls | Should -Be @('--register-elevated')
        $script:calls = @()
        Undo-RqmArkeSettings $before
        $calls | Should -Be @('--unregister-elevated')
    }
    It 'undo does nothing once Arke was uninstalled' {
        $before = @(Get-RqmArkeRecords @{ theme = 'dark' } @())
        Set-RqmArkeSettings @{ theme = 'dark' }
        Remove-Item $RqmArke
        $script:calls = @()
        Undo-RqmArkeSettings $before
        $calls | Should -BeNullOrEmpty
        Should -Invoke Restore-RqmExplorer -Times 0 -Exactly
    }
    It 'is taken back when only the folders are unticked' {
        Set-RqmArkeSettings @{ open_folders_in_arke = $true }
        $script:calls = @()
        Set-RqmArkeSettings @{ open_folders_in_arke = $false; theme = 'dark' }
        $calls | Should -Be @('--unregister-elevated')
        Should -Invoke Restore-RqmExplorer -Times 1 -Exactly
    }
    It 'is not touched when folders stay in Explorer' {
        Remove-Item $RqmArkeSettings -ErrorAction SilentlyContinue
        Set-RqmArkeSettings @{ open_folders_in_arke = $false; theme = 'dark' }
        $calls | Should -BeNullOrEmpty
    }
}

Describe 'without winget' {
    BeforeAll {
        . "$PSScriptRoot/Load.ps1"
        $items = @(Get-RqmCatalog $RqmCatalogJson)
        $all = @{}
        foreach ($i in $items) { $all[$i.id] = $true }
    }
    It 'nothing that needs a missing app runs' {
        $ids = @(Select-RqmPossible $items $all @()).id
        foreach ($id in 'steam', 'millennium', 'millennium-theme', 'helium-default', 'lightshot-snip', 'lightshot-key') { $ids | Should -Not -Contain $id }
        foreach ($id in 'arke', 'arke-set', 'w1', 'windhawk') { $ids | Should -Contain $id }
    }
    It 'what belongs to an installed app still runs, and an unticked setting can go back' {
        $lightshot = @($items | Where-Object id -eq 'lightshot')[0].data.packages
        @(Select-RqmPossible $items $all $lightshot).id | Should -Contain 'lightshot-snip'
        $some = $all.Clone(); $some['lightshot-snip'] = $false
        @(Select-RqmPossible $items $some @()).id | Should -Contain 'lightshot-snip'
    }
}

Describe 'the disk for the network driver' {
    BeforeAll { . "$PSScriptRoot/Load.ps1" }
    It 'is a fixed disk rather than the stick that Atlas will wipe' {
        Mock Get-CimInstance {
            [pscustomobject]@{ DeviceID = 'E:'; DriveType = 2; FreeSpace = 9GB }
            [pscustomobject]@{ DeviceID = 'F:'; DriveType = 3; FreeSpace = 9GB }
        }
        Get-RqmOtherDrive | Should -Be 'F:\'
    }
}

Describe 'Home to Pro' {
    BeforeAll {
        . "$PSScriptRoot/Load.ps1"
        Mock Wait-RqmProcess { }
        Mock Write-RqmLog { }
    }
    It 'gives Windows the public Pro key' {
        Mock Start-Process { [pscustomobject]@{ ExitCode = 0 } }
        Mock Get-RqmEdition { 'Core' }
        { Set-RqmPro } | Should -Not -Throw
        Should -Invoke Start-Process -Times 1 -Exactly -ParameterFilter { $FilePath -like '*\System32\changepk.exe' -and "$ArgumentList" -match '^/ProductKey VK7JG(-[0-9A-Z]{5}){4}$' }
    }
    It 'says what to do when Windows refuses' {
        Mock Start-Process { [pscustomobject]@{ ExitCode = 0x803FA067 } }
        Mock Get-RqmEdition { 'Core' }
        { Set-RqmPro } | Should -Throw 'err.edition|*803FA067*'
    }
    It 'believes the edition, not the exit code' {
        Mock Start-Process { [pscustomobject]@{ ExitCode = 1 } }
        Mock Get-RqmEdition { 'Professional' }
        { Set-RqmPro } | Should -Not -Throw
    }
}
