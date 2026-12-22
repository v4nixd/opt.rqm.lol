Describe 'controls' {
    BeforeAll {
        . "$PSScriptRoot/Load.ps1"
        $system = [pscustomobject]@{ Build = 26200; Edition = 'Professional'; IsLaptop = $false; HasNvidia = $true; MonitorCount = 2; IsAtlas = $true }
        $items = @(Select-RqmVisible @(Get-RqmCatalog $RqmCatalogJson) $system)
        # The character is always a Cyrillic one: only the key itself may matter.
        function Press([string]$Key, [switch]$Ctrl) { Step-RqmApp $v (New-Object ConsoleKeyInfo ([char]0x044B), ([ConsoleKey]$Key), $false, $false, ([bool]$Ctrl)) }
        $step = [pscustomobject]@{ Item = $items[0]; Action = 'install' }
        function Result($status) { [pscustomobject]@{ Id = 'steam'; Status = $status; Message = $null; After = $null } }
    }
    BeforeEach {
        $v = New-RqmView $items $system (New-RqmSelection $items $system @{}) 'ru' 100 30 $true
        $last = @(Get-RqmSectionItems $v).Count - 1
    }

    It 'enter opens and closes what is inside an item' {
        $ids = { @(Get-RqmSectionItems $v).id }
        & $ids | Should -Not -Contain 'millennium'
        Press Enter
        & $ids | Should -Contain 'millennium'
        & $ids | Should -Not -Contain 'millennium-theme'
        $v.Cursor = (& $ids).IndexOf('millennium')
        Press Enter
        & $ids | Should -Contain 'millennium-theme'
        $v.Cursor = (& $ids).IndexOf('millennium-theme')
        Press Enter
        & $ids | Should -Not -Contain 'millennium-theme'
        (& $ids)[$v.Cursor] | Should -Be 'millennium'
        $v.Cursor = 0
        Press Enter
        & $ids | Should -Not -Contain 'millennium'
    }
    It 'enter on an item with nothing inside does nothing' {
        $v.Cursor = @(Get-RqmSectionItems $v).id.IndexOf('wiztree')
        $before = $v.Cursor
        Press Enter | Should -Be 'none'
        $v.Cursor | Should -Be $before
    }

    It 'right and left go round the sections and reset the cursor' {
        $v.Cursor = 5
        Press RightArrow; $v.Section | Should -Be 'mods'; $v.Cursor | Should -Be 0
        Press RightArrow; $v.Section | Should -Be 'windows'
        Press RightArrow; $v.Section | Should -Be 'apps'
        Press LeftArrow; $v.Section | Should -Be 'windows'
    }
    It 'up and down go round the list' {
        Press UpArrow; $v.Cursor | Should -Be $last
        Press DownArrow; $v.Cursor | Should -Be 0
    }
    It 'home and end jump' {
        Press End; $v.Cursor | Should -Be $last
        Press Home; $v.Cursor | Should -Be 0
    }
    It 'space toggles the item under the cursor' {
        Press Spacebar; $v.Selection['steam'] | Should -BeFalse
        Press Spacebar; $v.Selection['steam'] | Should -BeTrue
    }
    It 'L switches the language both ways' {
        Press L; $v.Lang | Should -Be 'en'
        Press L; $v.Lang | Should -Be 'ru'
    }
    It 'S asks for a plan' { Press S | Should -Be 'plan' }
    It 'escape in the menu quits, a stray key does nothing' {
        Press Escape | Should -Be 'quit'
        Press Q | Should -Be 'none'
        Press C -Ctrl | Should -Be 'quit'
    }
    It 'the summary: enter runs, escape goes back' {
        $v.Screen = 'summary'
        Press Enter | Should -Be 'run'
        Press Escape | Should -Be 'none'
        $v.Screen | Should -Be 'menu'
    }
    It 'a plan with nothing in it stays in the menu and says so' {
        Set-RqmViewPlan $v @()
        $v.Screen | Should -Be 'menu'
        $v.Notice | Should -Be 'menu.nothing'
        Press DownArrow
        $v.Notice | Should -BeNullOrEmpty
    }
    It 'a plan with steps opens the summary' {
        Set-RqmViewPlan $v @($step)
        $v.Screen | Should -Be 'summary'
        $v.Plan.Count | Should -Be 1
    }
    It 'stopping needs a second Ctrl+C, another key cancels it' {
        $v.Screen = 'progress'
        Press C -Ctrl; $v.Stop | Should -Be 'ask'
        Press Spacebar; $v.Stop | Should -BeNullOrEmpty
        Press C -Ctrl; Press C -Ctrl; $v.Stop | Should -Be 'yes'
        Press Spacebar; $v.Stop | Should -Be 'yes'
    }
    It 'the result: R retries only when something failed' {
        $v.Screen = 'result'; $v.Results = @(Result 'done')
        Press R | Should -Be 'none'
        $v.Results = @(Result 'error')
        Press R | Should -Be 'retry'
        Press Enter | Should -Be 'none'
        $v.Screen | Should -Be 'menu'
    }
    It 'the result cursor moves over results, not menu items' {
        $v.Screen = 'result'; $v.Results = @((Result 'done'), (Result 'error'))
        Press DownArrow; Press DownArrow; $v.Cursor | Should -Be 0
        Press UpArrow; $v.Cursor | Should -Be 1
    }
    It 'retry takes failed and skipped steps, not finished ones' {
        $plan = @('a', 'b', 'c' | ForEach-Object { [pscustomobject]@{ Item = [pscustomobject]@{ id = $_ }; Action = 'install' } })
        $res = @(@('a', 'done'), @('b', 'error'), @('c', 'skipped') | ForEach-Object { [pscustomobject]@{ Id = $_[0]; Status = $_[1] } })
        @(Get-RqmRetryPlan $plan $res | ForEach-Object { $_.Item.id }) | Should -Be @('b', 'c')
    }
}

Describe 'before the summary' {
    BeforeAll {
        . "$PSScriptRoot/Load.ps1"
        $system = [pscustomobject]@{ Build = 26200; Edition = 'Professional'; IsLaptop = $false; HasNvidia = $true; MonitorCount = 2; IsAtlas = $true }
        $items = @(Select-RqmVisible @(Get-RqmCatalog $RqmCatalogJson) $system)
        $state = [pscustomobject]@{ Lang = 'en'; Selection = @{}; Applied = @{}; Warning = $null }
    }
    BeforeEach {
        $v = New-RqmView $items $system (New-RqmSelection $items $system @{}) 'en' 100 30 $true
        $script:keys = 2
        Mock Test-RqmKey { $script:keys -gt 0 }
        Mock Read-RqmKey { $script:keys--; New-Object ConsoleKeyInfo ([char]13), ([ConsoleKey]::Enter), $false, $false, $false }
        Mock Show-RqmFrame {}
        Mock Show-RqmLive {}
        Mock Start-RqmScan {}
        Mock Initialize-RqmWinget { $true }
        Mock Invoke-RqmPlan { @([pscustomobject]@{ Id = 'steam'; Status = 'done'; Message = $null; Detail = $null; After = 'none' }) }
    }
    It 'keys pressed while it was checking are thrown away' {
        Invoke-RqmPrepare $v $state $null
        $v.Screen | Should -Be 'summary'
        $script:keys | Should -Be 0
    }
    It 'keys pressed at the end of a run do not skip the result' {
        Invoke-RqmRun $v $state "$TestDrive\s.json" @([pscustomobject]@{ Item = $items[0]; Action = 'install' })
        $v.Screen | Should -Be 'result'
        $script:keys | Should -Be 0
    }
    It 'without winget the settings still go on, and the summary says why there are no apps' {
        Mock Initialize-RqmWinget { $false }
        Invoke-RqmPrepare $v $state $null
        ($v.Plan.Item | Where-Object type -eq 'winget') | Should -BeNullOrEmpty
        $v.Plan.Count | Should -BeGreaterThan 10
        ((Format-RqmFrame $v) -join "`n") -replace "$([char]27)\[[0-9;]*m" | Should -Match 'Could not set up winget'
    }
    It 'without winget and without settings it stays in the menu with the reason' {
        Mock Initialize-RqmWinget { $false }
        foreach ($i in $items | Where-Object type -ne 'winget') { $v.Selection[$i.id] = $false }
        Invoke-RqmPrepare $v $state $null
        $v.Screen | Should -Be 'menu'
        $v.Notice | Should -Be 'menu.nowinget'
    }
}

Describe 'restart of the shell' {
    BeforeAll { . "$PSScriptRoot/Load.ps1" }
    It 'happens only after a finished step that needs it' {
        Test-RqmNeedsExplorer @([pscustomobject]@{ Status = 'error'; After = 'explorer' }) | Should -BeFalse
        Test-RqmNeedsExplorer @([pscustomobject]@{ Status = 'done'; After = 'reboot' }) | Should -BeFalse
        Test-RqmNeedsExplorer @([pscustomobject]@{ Status = 'done'; After = 'explorer' }) | Should -BeTrue
    }
}

Describe 'the choice is remembered' {
    BeforeAll { . "$PSScriptRoot/Load.ps1" }
    It 'keeps saved choices of items that this PC does not show now' {
        $state = Get-RqmState "$TestDrive\s.json"
        $state.Selection['two-monitors'] = $false
        $v = [pscustomobject]@{ Selection = @{ steam = $false }; Lang = 'en' }
        Save-RqmChoice $v $state "$TestDrive\s.json"
        $r = Get-RqmState "$TestDrive\s.json"
        $r.Selection['two-monitors'] | Should -BeExactly $false
        $r.Selection['steam'] | Should -BeExactly $false
        $r.Lang | Should -Be 'en'
    }
}

Describe 'the console window' {
    BeforeAll { . "$PSScriptRoot/Load.ps1" }
    It 'a mouse click must not freeze the program: quick edit goes off, the rest stays' {
        Get-RqmConsoleMode 0x1F7 | Should -Be 0x1B7
        Get-RqmConsoleMode 0x07 | Should -Be 0x87
    }
    It 'without a console it does nothing' {
        { Set-RqmConsoleMode 0 } | Should -Not -Throw
    }
}
