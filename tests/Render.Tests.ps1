Describe 'menu frame' {
    BeforeAll {
        . "$PSScriptRoot/Load.ps1"
        $system = [pscustomobject]@{ Build = 26200; Edition = 'Professional'; IsLaptop = $false; HasNvidia = $true; MonitorCount = 2; IsAtlas = $true }
        $items = @(Select-RqmVisible @(Get-RqmCatalog $RqmCatalogJson) $system)
        function View([hashtable]$With = @{}) {
            $v = New-RqmView $items $system (New-RqmSelection $items $system @{}) 'en' 100 30 $true
            foreach ($k in $With.Keys) { $v.$k = $With[$k] }
            $v
        }
        function Text($frame) { ($frame -join "`n") -replace "$([char]27)\[[0-9;]*m" }
        $check = "[$([char]0x25A0)]"
    }
    It 'fills the window exactly: <w> x <h>, <screen>' -ForEach @(
        @{ w = 90; h = 28; screen = 'menu' }, @{ w = 100; h = 30; screen = 'menu' }, @{ w = 237; h = 61; screen = 'menu' }
        @{ w = 100; h = 30; screen = 'summary' }, @{ w = 100; h = 30; screen = 'progress' }, @{ w = 90; h = 28; screen = 'checking' }, @{ w = 100; h = 30; screen = 'result' }
        @{ w = 40; h = 10; screen = 'menu' }, @{ w = 1; h = 1; screen = 'menu' }
    ) {
        foreach ($lang in 'ru', 'en') {
            $v = View @{ Width = $w; Height = $h; Screen = $screen; Lang = $lang }
            $v.Plan = @(New-RqmPlan $items $v.Selection ([pscustomobject]@{ Applied = @{} }) @())
            $v.Results = @($v.Plan | ForEach-Object { [pscustomobject]@{ Id = $_.Item.id; Status = 'error'; Message = 'err.hash'; Detail = 'winget 0x8A150011 ' * 20; After = 'reboot' } })
            $frame = @(Format-RqmFrame $v)
            $frame.Count | Should -Be $h
            foreach ($l in $frame) { Get-RqmVisibleLength $l | Should -Be $w }
        }
    }
    It 'asks for a bigger window' { Text (Format-RqmFrame (View @{ Width = 89 })) | Should -Match '90.28' }
    It 'emits no escape codes without color' {
        $f = (Format-RqmFrame (View @{ Color = $false })) -join ''
        $f.Contains([char]27) | Should -BeFalse
        $f.Contains("$check Steam") | Should -BeTrue
    }
    It 'shows the title, the PC and only sections that have items' {
        $t = Text (Format-RqmFrame (View))
        $t | Should -Match 'REQUIEM OPTIMIZER'
        $t | Should -Match 'Windows 11 Pro'
        $t | Should -Match 'Apps\s+Mods\s+Windows'
        $t | Should -Not -Match 'Before Atlas'
    }
    It 'scrolls so the cursor stays visible' {
        $v = View @{ Height = 28 }
        $v.Cursor = @(Get-RqmSectionItems $v).id.IndexOf('steelseries')
        $t = Text (Format-RqmFrame $v)
        $t | Should -Match 'SteelSeries GG'
        $v.Height = 28; $v.Section = 'windows'; $v.Cursor = 0
        Text (Format-RqmFrame $v) | Should -Match 'Taskbar icons on the left'
    }
    It 'keeps the column divider straight below a short list' {
        $body = (Text (Format-RqmFrame (View @{ Section = 'windows'; Height = 40 }))) -split "`n" | Select-Object -Skip 4 -First 33
        @($body | ForEach-Object { $_.IndexOf([char]0x2502, 2) } | Sort-Object -Unique).Count | Should -Be 1
    }
    It 'describes the item under the cursor in the chosen language' {
        Text (Format-RqmFrame (View @{ Cursor = 1 })) | Should -Match 'Voice, chat'
        Text (Format-RqmFrame (View @{ Cursor = 1; Lang = 'ru' })) | Should -Not -Match 'Voice, chat'
    }
    It 'marks what is already installed' {
        Text (Format-RqmFrame (View @{ Installed = @('Valve.Steam') })) | Should -Match 'Steam.*installed'
    }
    It 'the summary counts and warns about a restart' {
        $v = View @{ Screen = 'summary' }
        $v.Plan = @(New-RqmPlan $items $v.Selection ([pscustomobject]@{ Applied = @{} }) @())
        $t = Text (Format-RqmFrame $v)
        foreach ($a in @('Install', 'install'), @('Change', 'apply')) { $t | Should -Match "$($a[0]): $(@($v.Plan | Where-Object Action -eq $a[1]).Count)\s" }
        $t | Should -Match 'restart'
        $t | Should -Match 'license'
        $v.Plan = @($v.Plan | Where-Object Action -eq 'apply')
        Text (Format-RqmFrame $v) | Should -Not -Match 'license'
    }
    It 'the result shows the error of the chosen line and the log path' {
        $v = View @{ Screen = 'result'; LogPath = 'C:\log.txt'; Cursor = 0 }
        $v.Results = @([pscustomobject]@{ Id = 'steam'; Status = 'error'; Message = 'err.hash'; Detail = 'Valve.Steam: winget 0x8A150011'; After = $null }, [pscustomobject]@{ Id = 'discord'; Status = 'done'; Message = $null; After = $null })
        $t = Text (Format-RqmFrame $v)
        $t | Should -Match '0x8A150011'
        $t | Should -Match 'did not match'
        $t | Should -Match 'C:\\log.txt'
        $t | Should -Match 'Done: 1'
    }
    It 'wraps words and cuts a word that is too long' {
        Split-RqmText 'one two three' 7 | Should -Be @('one two', 'three')
        Split-RqmText 'abcdefghij k' 4 | Should -Be @('abcd', 'efgh', 'ij k')
        @(Split-RqmText '' 4).Count | Should -Be 0
    }
    It 'every text the menu uses exists' {
        $keys = [regex]::Matches((Get-ChildItem "$PSScriptRoot/../src" -Filter *.ps1 | ForEach-Object { [IO.File]::ReadAllText($_.FullName) }) -join "`n",
            "'((?:section|key|menu|sum|run|undo|res|state|boot|small|err|open|drivers|atlas)\.[a-z.]+)'") | ForEach-Object { $_.Groups[1].Value } | Sort-Object -Unique
        $keys.Count | Should -BeGreaterThan 15
        foreach ($k in $keys) { Get-RqmText $k 'en' | Should -Not -Be $k -Because 'it must be in strings.json' }
    }
}

Describe 'the mods section' {
    BeforeAll {
        . "$PSScriptRoot/Load.ps1"
        $system = [pscustomobject]@{ Build = 26200; Edition = 'Professional'; IsLaptop = $false; HasNvidia = $true; MonitorCount = 2; IsAtlas = $true }
        $items = @(Select-RqmVisible @(Get-RqmCatalog $RqmCatalogJson) $system)
        function Text { ((Format-RqmFrame $v) -join "`n") -replace "$([char]27)\[[0-9;]*m" }
    }
    BeforeEach { $v = New-RqmView $items $system (New-RqmSelection $items $system @{}) 'en' 100 40 $true; $v.Section = 'mods' }
    It 'indents a mod under Windhawk and an option under its mod' {
        $v.Open['mod-tray'] = $true
        $lines = (Text) -split "`n"
        $at = foreach ($t in 'Windhawk', 'Clean tray', 'Hide battery') { (@($lines | Where-Object { $_ -match "\[.\] $t" })[0]).IndexOf('[') }
        $at[1] - $at[0] | Should -Be 4
        $at[2] - $at[1] | Should -Be 4
    }
    It 'says how much is inside a closed item' {
        Text | Should -Match 'Clean tray.*4 inside'
        $v.Open['mod-tray'] = $true
        Text | Should -Not -Match '4 inside'
    }
    It 'says that an unchecked mod will be switched off' {
        $v.Applied = @{ 'mod-click' = @() }
        $v.Selection['mod-click'] = $false
        $v.Cursor = 1
        Text | Should -Match 'the mod will be switched off'
        Text | Should -Match 'Middle click to close.*undo'
    }
}
