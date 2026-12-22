Describe 'what winget is doing' {
    BeforeAll {
        . "$PSScriptRoot/Load.ps1"
        $full = [string][char]0x2588; $empty = [string][char]0x2592
    }
    It 'before the first bar it is still looking' {
        (Read-RqmWingetProgress '').Phase | Should -Be 'find'
        (Read-RqmWingetProgress "   - `r   \ `r`nFound Steam [Valve.Steam]").Phase | Should -Be 'find'
    }
    It 'reads the last download size, in any units' {
        $p = Read-RqmWingetProgress "$full$empty  1024 KB /  124 MB`r$full$full$empty  13.0 MB /  124 MB"
        $p.Phase | Should -Be 'download'
        $p.Got | Should -Be (13 * 1MB)
        $p.Total | Should -Be (124 * 1MB)
    }
    It 'a finished download means the installer is running, whatever language winget speaks' {
        (Read-RqmWingetProgress "$full  157 MB /  157 MB`r`nAnything at all").Phase | Should -Be 'install'
    }
    It 'reads the percent of a Store style package' {
        $p = Read-RqmWingetProgress "$full$empty  45%"
        $p.Phase | Should -Be 'install'
        $p.Percent | Should -Be 45
    }
}

Describe 'the current step' {
    BeforeAll {
        . "$PSScriptRoot/Load.ps1"
        function Bar($got, $total) { "$([char]0x2588)$([char]0x2592)  $got MB / $total MB" }
        function App($id) { [pscustomobject]@{ Item = [pscustomobject]@{ id = $id }; Action = 'install' } }
    }
    BeforeEach {
        $v = [pscustomobject]@{ Now = 0.0; Stage = New-RqmStage 'find' 0; Part = 0.0; Shown = 0.0; Step = 0; Plan = @() }
    }
    It 'measures speed over the last seconds' {
        $v.Now = 10; Update-RqmStage $v 'install' (Bar 10 100)
        $v.Now = 12; Update-RqmStage $v 'install' (Bar 30 100)
        $v.Stage.Speed | Should -Be (10 * 1MB)
        $v.Part | Should -BeGreaterThan 0.2
    }
    It 'a stalled download slows down instead of keeping its old speed' {
        $v.Now = 10; Update-RqmStage $v 'install' (Bar 10 100)
        $v.Now = 12; Update-RqmStage $v 'install' (Bar 30 100)
        $v.Now = 30; Update-RqmStage $v 'install' (Bar 30 100)
        $v.Stage.Speed | Should -Be (1MB)
    }
    It 'the second package of one item does not move the bar back' {
        $v.Now = 1; Update-RqmStage $v 'install' (Bar 100 100)
        $before = $v.Part
        $v.Now = 2; Update-RqmStage $v 'install' (Bar 1 50)
        $v.Part | Should -Be $before
        $v.Stage.Phase | Should -Be 'download'
        $v.Stage.Since | Should -Be 2
    }
    It 'checking has its own phase' {
        Update-RqmStage $v 'check' ''
        $v.Stage.Phase | Should -Be 'check'
    }
    It 'an app counts for more than a setting in the whole' {
        $v.Plan = @((App 'a'), [pscustomobject]@{ Item = $null; Action = 'apply' })
        $v.Step = 1
        Get-RqmOverall $v | Should -BeGreaterThan 0.8
        $v.Step = 2
        Get-RqmOverall $v | Should -Be 1
        $v.Step = 0; $v.Part = 0
        Get-RqmOverall $v | Should -Be 0
    }
}

Describe 'numbers and bars' {
    BeforeAll { . "$PSScriptRoot/Load.ps1" }
    It 'time <s> is <text>' -ForEach @(@{ s = 0; text = '0:00' }, @{ s = 5.9; text = '0:05' }, @{ s = 84; text = '1:24' }, @{ s = 3725; text = '1:02:05' }) {
        Format-RqmTime $s | Should -BeExactly $text
    }
    It 'sizes follow the language' {
        Format-RqmMb (12.34 * 1MB) 'en' | Should -BeExactly '12.3'
        Format-RqmMb (12.34 * 1MB) 'ru' | Should -BeExactly '12,3'
        Format-RqmMb (157.2 * 1MB) 'ru' | Should -BeExactly '157'
    }
    It 'every bar has its exact width at every frame, with and without color' {
        foreach ($script:RqmUseColor in $true, $false) {
            foreach ($part in -1, 0, 0.013, 0.5, 0.999, 1, 2) {
                foreach ($frame in 0, 7, 33) { Get-RqmVisibleLength (Format-RqmBar $part 40 $frame) | Should -Be 40 }
            }
            foreach ($frame in 0..80) { Get-RqmVisibleLength (Format-RqmPulse 40 $frame) | Should -Be 40 }
        }
    }
    It 'a full bar is full and an empty one is empty' {
        $script:RqmUseColor = $false
        Format-RqmBar 1 10 0 | Should -BeExactly ([string][char]0x2588 * 10)
        Format-RqmBar 0.35 10 0 | Should -BeExactly ([string][char]0x2588 * 3 + [char]0x258C + [string][char]0x2591 * 6)
        Format-RqmBar 0 10 0 | Should -BeExactly ([string][char]0x2591 * 10)
    }
}

Describe 'the progress screen' {
    BeforeAll {
        . "$PSScriptRoot/Load.ps1"
        $system = [pscustomobject]@{ Build = 26200; Edition = 'Professional'; IsLaptop = $false; HasNvidia = $true; MonitorCount = 2; IsAtlas = $false }
        $items = @(Get-RqmCatalog $RqmCatalogJson | Where-Object { $_.section -ne 'before' -and -not $_.parent })
        function Text($frame) { ($frame -join "`n") -replace "$([char]27)\[[0-9;]*m" }
    }
    BeforeEach {
        $v = New-RqmView $items $system (New-RqmSelection $items $system @{}) 'en' 100 30 $true
        $v.Plan = @(New-RqmPlan $items $v.Selection ([pscustomobject]@{ Applied = @{} }) @())
        $v.Screen = 'progress'; $v.Step = 1; $v.Now = 90; $v.RunStart = 6
        $v.Results = @([pscustomobject]@{ Id = 'steam'; Status = 'done'; Message = $null; Detail = $null; After = $null; Seconds = 29.4 })
    }
    It 'shows percent, size, speed and the time left of a download' {
        $v.Stage = New-RqmStage 'download' 80
        $v.Stage.Got = 100MB; $v.Stage.Total = 200MB; $v.Stage.Speed = 10MB
        $t = Text (Format-RqmFrame $v)
        $t | Should -Match 'Discord'
        $t | Should -Match '50%'
        $t | Should -Match '100 of 200 MB'
        $t | Should -Match '10\.0 MB/s'
        $t | Should -Match '0:10 left'
        $t | Should -Match "1 of $($v.Plan.Count)"
        $t | Should -Match '1:24'
    }
    It 'shows how long an installer has been running' {
        $v.Stage = New-RqmStage 'install' 78
        Text (Format-RqmFrame $v) | Should -Match '0:12'
    }
    It 'shows how long finished items took' { Text (Format-RqmFrame $v) | Should -Match 'Steam\s+done\s+0:29' }
    It 'every phase has a text' {
        foreach ($p in 'find', 'download', 'install', 'check', 'apply', 'undo') { Get-RqmText "run.$p" 'ru' | Should -Not -Be "run.$p" }
    }
    It 'the live part is the top of the full screen, line by line' {
        $body = @(Format-RqmFrame $v)[4..13] | ForEach-Object { (Text $_).Substring(2, 96).TrimEnd() }
        $live = @(Format-RqmLive $v 96) | ForEach-Object { (Text $_).TrimEnd() }
        $live.Count | Should -Be 10
        $live | Should -Be $body
    }
    It 'each step reports its time' {
        Mock Invoke-RqmStep {}
        Mock Write-RqmLog {}
        $r = Invoke-RqmPlan @($v.Plan[0]) ([pscustomobject]@{ Lang = 'en'; Selection = @{}; Applied = @{} }) "$TestDrive\s.json" {}
        $r.Seconds | Should -BeGreaterOrEqual 0
        $r.PSObject.Properties.Name | Should -Contain 'Seconds'
    }
}

Describe 'the bar as winget draws it in a console' {
    BeforeAll { . "$PSScriptRoot/Load.ps1" }
    It 'reads a bar that ends in a part of a block' {
        $p = Read-RqmWingetProgress ([string][char]0x2588 * 2 + [char]0x258B + '       7.83 MB / 85.8 MB')
        $p.Phase | Should -Be 'download'
        $p.Got | Should -Be (7.83 * 1MB)
        $p = Read-RqmWingetProgress ([string][char]0x2588 * 2 + [char]0x258B + '       42%')
        $p.Phase | Should -Be 'install'
        $p.Percent | Should -Be 42
    }

    It 'keeps what it knows while the file is empty for a moment' {
        $view = [pscustomobject]@{ Now = 1.0; Stage = New-RqmStage 'find' 0; Part = 0.0 }
        Update-RqmStage $view 'install' '10.0 MB / 20.0 MB'
        Update-RqmStage $view 'install' ''
        $view.Stage.Phase | Should -Be 'download'
    }
}
