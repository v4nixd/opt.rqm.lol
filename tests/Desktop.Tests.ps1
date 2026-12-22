Describe 'taskbar pins' {
    BeforeAll {
        . "$PSScriptRoot/Load.ps1"
        $RqmTaskband = 'TestRegistry:\Taskband'
        $RqmPinned = "$TestDrive\pinned"
        $RqmBackup = "$TestDrive\backup"
        # The real value has a one-byte header, so the names inside start at an odd offset.
        function Set-Pins([string[]]$Names) {
            [byte[]]$bytes = @(0) + [Text.Encoding]::Unicode.GetBytes($Names -join "`0")
            [void](New-Item $RqmTaskband -Force)
            [void](New-ItemProperty $RqmTaskband -Name Favorites -Value $bytes -PropertyType Binary -Force)
            [void](New-ItemProperty $RqmTaskband -Name FavoritesResolve -Value $bytes -PropertyType Binary -Force)
        }
        $store = 'Microsoft.WindowsStore_8wekyb3d8bbwe!App'
    }
    BeforeEach {
        [void](New-Item -ItemType Directory -Force $RqmPinned)
        'edge' | Set-Content "$RqmPinned\Microsoft Edge.lnk"
        Set-Pins 'Explorer', 'MSEdge', $store
        Mock Remove-RqmPin { Set-Pins 'Explorer'; Remove-Item "$RqmPinned\Microsoft Edge.lnk" -ErrorAction SilentlyContinue }
    }
    It 'finds the ones to remove and leaves the rest' {
        Get-RqmPins | Should -Be @('MSEdge', $store)
        Set-Pins 'Explorer', 'Steam'
        Get-RqmPins | Should -BeNullOrEmpty
    }
    It 'come back after undo, also when the state went through the file' {
        $r = @(Invoke-RqmCustom 'taskbar-pins' 'read')
        Invoke-RqmCustom 'taskbar-pins' 'apply' $r
        Invoke-RqmCustom 'taskbar-pins' 'test' | Should -BeTrue
        $r = @($r | ConvertTo-Json | ConvertFrom-Json)
        (Invoke-RqmCustom 'taskbar-pins' 'undo' $r).Restored | Should -Be 1
        Get-RqmPins | Should -Be @('MSEdge', $store)
        Get-Content "$RqmPinned\Microsoft Edge.lnk" | Should -Be 'edge'
    }
    It 'a second run keeps what the person pinned in between' {
        $r = @(Invoke-RqmCustom 'taskbar-pins' 'read')
        Invoke-RqmCustom 'taskbar-pins' 'apply' $r
        Set-Pins 'Explorer', 'Firefox', 'MSEdge'
        $r = @(Invoke-RqmCustom 'taskbar-pins' 'read' $r)
        Invoke-RqmCustom 'taskbar-pins' 'apply' $r
        (Invoke-RqmCustom 'taskbar-pins' 'undo' $r).Restored | Should -Be 1
        [byte[]]$now = (Get-ItemProperty $RqmTaskband).Favorites
        [Text.Encoding]::Unicode.GetString($now, 1, $now.Length - 1) | Should -Match 'Firefox'
    }
    It 'undo leaves the taskbar alone when the person pinned something since' {
        $r = @(Invoke-RqmCustom 'taskbar-pins' 'read')
        Invoke-RqmCustom 'taskbar-pins' 'apply' $r
        Set-Pins 'Explorer', 'Helium'
        (Invoke-RqmCustom 'taskbar-pins' 'undo' $r).Kept | Should -Be 1
        [byte[]]$now = (Get-ItemProperty $RqmTaskband).Favorites
        [Text.Encoding]::Unicode.GetString($now, 1, $now.Length - 1) | Should -Match 'Helium'
        Get-RqmPins | Should -BeNullOrEmpty
    }
}

Describe 'clean desktop' {
    BeforeAll {
        . "$PSScriptRoot/Load.ps1"
        $RqmBackup = "$TestDrive\backup"
        $RqmSpotlightIcon = [pscustomobject]@{ path = 'TestRegistry:\Icons'; name = '{x}'; kind = 'DWord'; value = 1 }
        Mock Get-RqmDesktops { "$TestDrive\me", "$TestDrive\all" }
    }
    BeforeEach {
        Remove-Item "$TestDrive\*" -Recurse -Force
        foreach ($f in 'me\Steam.lnk', 'me\Old game.url', 'me\report.docx', 'me\Requiem Optimizer.bat', 'me\Photos\a.lnk', 'all\Microsoft Edge.lnk', 'all\Old game.url') {
            [void](New-Item -ItemType File -Force "$TestDrive\$f" -Value $f)
        }
    }
    It 'moves away only shortcuts of other apps, never files or folders' {
        $r = @(Invoke-RqmCustom 'clean-desktop' 'read')
        Invoke-RqmCustom 'clean-desktop' 'apply' $r
        (Get-ChildItem "$TestDrive\me").Name | Sort-Object | Should -Be @('Photos', 'report.docx', 'Requiem Optimizer.bat', 'Steam.lnk')
        Test-Path "$TestDrive\me\Photos\a.lnk" | Should -BeTrue
        @(Get-ChildItem "$TestDrive\all").Count | Should -Be 0
        (Get-ItemProperty 'TestRegistry:\Icons').'{x}' | Should -Be 1
    }
    It 'undo puts every shortcut back where it was' {
        $r = @(Invoke-RqmCustom 'clean-desktop' 'read')
        Invoke-RqmCustom 'clean-desktop' 'apply' $r
        $u = Invoke-RqmCustom 'clean-desktop' 'undo' @($r | ConvertTo-Json | ConvertFrom-Json | ForEach-Object { $_ })
        $u.Kept | Should -Be 0
        Get-Content "$TestDrive\me\Old game.url" | Should -Be 'me\Old game.url'
        Get-Content "$TestDrive\all\Old game.url" | Should -Be 'all\Old game.url'
        Test-Path "$TestDrive\all\Microsoft Edge.lnk" | Should -BeTrue
    }
    It 'puts everything back when one shortcut cannot be moved' {
        $r = @(Invoke-RqmCustom 'clean-desktop' 'read')
        $lock = [IO.File]::Open("$TestDrive\all\Microsoft Edge.lnk", 'Open', 'Read', 'None')
        try { { Invoke-RqmCustom 'clean-desktop' 'apply' $r } | Should -Throw } finally { $lock.Close() }
        foreach ($f in 'me\Old game.url', 'all\Old game.url', 'all\Microsoft Edge.lnk') { Test-Path "$TestDrive\$f" | Should -BeTrue -Because $f }
    }
    It 'undo does not overwrite a shortcut made since' {
        $r = @(Invoke-RqmCustom 'clean-desktop' 'read')
        Invoke-RqmCustom 'clean-desktop' 'apply' $r
        'new' | Set-Content "$TestDrive\me\Old game.url"
        (Invoke-RqmCustom 'clean-desktop' 'undo' $r).Kept | Should -Be 1
        Get-Content "$TestDrive\me\Old game.url" | Should -Be 'new'
    }
    It 'runs once: shortcuts the person adds later stay' {
        $r = @(Invoke-RqmCustom 'clean-desktop' 'read')
        Invoke-RqmCustom 'clean-desktop' 'apply' $r
        'x' | Set-Content "$TestDrive\me\My game.lnk"
        Invoke-RqmCustom 'clean-desktop' 'test' | Should -BeTrue
    }
    It 'keeps the shortcut of every app in the catalog that makes one' {
        foreach ($n in 'Steam', 'Discord', 'Helium', 'AyuGram', 'Arke', 'BatteryHub', 'Windhawk', 'WizTree', 'Epic Games Launcher', 'HWiNFO64', 'HWiNFO 64', 'NVIDIA App', 'eclean', 'AtlasManager') {
            Test-RqmOwnLink $n | Should -BeTrue -Because $n
        }
        Test-RqmOwnLink 'Microsoft Edge' | Should -BeFalse
    }
}

Describe 'Snipping Tool' {
    BeforeAll { . "$PSScriptRoot/Load.ps1" }
    It 'is removed and comes back' {
        $script:there = $true
        Mock Get-RqmSnippingTool { if ($script:there) { 'pkg' } }
        Mock Remove-RqmSnippingTool { $script:there = $false }
        Mock Add-RqmSnippingTool { $script:there = $true }
        $r = @(Invoke-RqmCustom 'snipping-tool' 'read')
        Invoke-RqmCustom 'snipping-tool' 'apply' $r
        Invoke-RqmCustom 'snipping-tool' 'test' | Should -BeTrue
        (Invoke-RqmCustom 'snipping-tool' 'undo' $r).Restored | Should -Be 1
        $there | Should -BeTrue
    }
    It 'stays away on undo when it was never there' {
        Mock Get-RqmSnippingTool {}
        Mock Add-RqmSnippingTool {}
        $r = @(Invoke-RqmCustom 'snipping-tool' 'read')
        [void](Invoke-RqmCustom 'snipping-tool' 'undo' $r)
        Should -Invoke Add-RqmSnippingTool -Times 0
    }
}
