Describe 'mods' {
    BeforeAll {
        . "$PSScriptRoot/Load.ps1"
        $RqmModsPath = 'TestRegistry:\Mods'
        function Mod($id, $settings) { [pscustomobject]@{ id = $id; parent = 'windhawk'; type = 'windhawk'; after = $null; data = [pscustomobject]@{ mod = "m-$id"; settings = [pscustomobject]$settings } } }
        function Option($id, $parent, $on, $off, $needs) {
            $data = @{ on = [pscustomobject]$on; off = [pscustomobject]$off }
            if ($needs) { $data.needs = $needs }
            [pscustomobject]@{ id = $id; parent = $parent; type = 'option'; data = [pscustomobject]$data }
        }
        function Store($mod, $off, [hashtable]$settings) {
            [void](New-Item "$RqmModsPath\$mod\Settings" -Force)
            Set-ItemProperty "$RqmModsPath\$mod" Disabled $off
            foreach ($k in $settings.Keys) { Set-ItemProperty "$RqmModsPath\$mod\Settings" $k $settings[$k] }
        }
        function State($applied = @{}) { [pscustomobject]@{ Lang = 'en'; Selection = @{}; Applied = $applied; Warning = $null } }
        $items = @(
            (Mod 'tray' @{ width = 12 })
            (Option 'tray-bell' 'tray' @{ bell = 'always' } @{ bell = 'never' })
            (Option 'tray-volume' 'tray' @{ volume = 1 } @{ volume = 0 } 'eartrumpet')
        )
    }
    BeforeEach {
        Remove-Item $RqmModsPath -Recurse -ErrorAction SilentlyContinue
        $script:calls = @()
        # Does to the registry what the real command does.
        Mock Invoke-RqmWindhawk {
            $script:calls += , $Arguments
            $a = $Arguments
            if ($a[1] -eq 'install') { Store $a[2] 1 @{ width = 0; bell = 'never'; volume = 0 } }
            elseif ($a[1] -in 'enable', 'disable') { Set-ItemProperty "$RqmModsPath\$($a[2])" Disabled ([int]($a[1] -eq 'disable')) }
            elseif ($a[2] -eq 'set') { foreach ($pair in $a[4..99]) { $k, $v = $pair -split '=', 2; Set-ItemProperty "$RqmModsPath\$($a[3])\Settings" $k $v } }
        }
    }

    It 'puts the ticked options together with the fixed settings' {
        $s = Resolve-RqmMod $items[0] $items @{ tray = $true; 'tray-bell' = $true; 'tray-volume' = $true; eartrumpet = $true }
        $s.width | Should -Be 12
        $s.bell | Should -Be 'always'
        $s.volume | Should -Be 1
        (Resolve-RqmMod $items[0] $items @{ tray = $true; 'tray-bell' = $false }).bell | Should -Be 'never'
    }
    It 'an option that needs another item stays off without it' {
        (Resolve-RqmMod $items[0] $items @{ 'tray-volume' = $true; eartrumpet = $false }).volume | Should -Be 0
    }
    It 'plans one step for a mod and none for its options' {
        $p = @(New-RqmPlan $items @{ tray = $true; 'tray-bell' = $true; 'tray-volume' = $false } (State) @())
        $p.Count | Should -Be 1
        $p[0].Action | Should -Be 'apply'
        $p[0].Settings.bell | Should -Be 'always'
    }
    It 'plans the mod again when an option changed' {
        Store 'm-tray' 0 @{ width = 12; bell = 'always'; volume = 0 }
        $applied = State @{ tray = @([pscustomobject]@{ existed = $false }) }
        @(New-RqmPlan $items @{ tray = $true; 'tray-bell' = $true } $applied @()).Count | Should -Be 0
        @(New-RqmPlan $items @{ tray = $true; 'tray-bell' = $false } $applied @()).Count | Should -Be 1
    }
    It 'installs switched off, sets it up, then switches it on' {
        $state = State
        $step = @(New-RqmPlan $items @{ tray = $true; 'tray-bell' = $true } $state @())[0]
        Invoke-RqmStep $step $state "$TestDrive\s.json"
        ($calls | ForEach-Object { if ($_[1] -eq 'settings') { 'set' } else { $_[1] } }) | Should -Be @('install', 'set', 'enable')
        $calls[0] | Should -Contain '--disabled'
        Test-RqmMod 'm-tray' $step.Settings | Should -BeTrue
        $state.Applied['tray'][0].existed | Should -BeFalse
    }
    It 'undo switches off a mod that was not there before' {
        Store 'm-tray' 0 @{ width = 12 }
        $state = State @{ tray = @([pscustomobject]@{ existed = $false; enabled = $false; settings = $null }) }
        Invoke-RqmStep ([pscustomobject]@{ Item = $items[0]; Action = 'undo' }) $state "$TestDrive\s.json"
        (Get-RqmMod 'm-tray').Enabled | Should -BeFalse
        $state.Applied.ContainsKey('tray') | Should -BeFalse
    }
    It 'undo gives back the settings of a mod the person already had' {
        Store 'm-tray' 0 @{ width = 30; bell = 'never'; volume = 0 }
        $state = State
        $step = @(New-RqmPlan $items @{ tray = $true; 'tray-bell' = $true } $state @())[0]
        Invoke-RqmStep $step $state "$TestDrive\s.json"
        $calls[0][1] | Should -Be 'settings' # it is there, nothing to install
        (Get-RqmMod 'm-tray').Settings.width | Should -Be 12
        $saved = Get-RqmState "$TestDrive\s.json"
        Invoke-RqmStep ([pscustomobject]@{ Item = $items[0]; Action = 'undo' }) $saved "$TestDrive\s.json"
        $m = Get-RqmMod 'm-tray'
        $m.Settings.width | Should -Be 30
        $m.Settings.bell | Should -Be 'never'
        $m.Enabled | Should -BeTrue
    }
    It 'undo of a mod the person removed does nothing' {
        $state = State @{ tray = @([pscustomobject]@{ existed = $false; enabled = $false; settings = $null }) }
        Invoke-RqmStep ([pscustomobject]@{ Item = $items[0]; Action = 'undo' }) $state "$TestDrive\s.json"
        $calls.Count | Should -Be 0
    }
}

Describe 'the Windhawk command' {
    BeforeAll { . "$PSScriptRoot/Load.ps1" }
    It 'keeps spaces and percent signs in a value' {
        $RqmWindhawk = 'cmd.exe'
        $script:line = $null
        Mock Start-Process { $script:line = $ArgumentList; throw 'stop' }
        { Invoke-RqmWindhawk @('mod', 'settings', 'set', 'x', 'TopLine=%time% | %date%', 'Bottom=') } | Should -Throw
        "$line" | Should -BeExactly 'mod settings set x "TopLine=%time% | %date%" Bottom='
    }
    It 'explains exit code <code> as <key>' -ForEach @(@{ code = 6; key = 'err.network' }, @{ code = 5; key = 'err.unknown' }) {
        $RqmWindhawk = 'cmd.exe'
        { Invoke-RqmWindhawk @('/c', "exit $code") } | Should -Throw "$key|*"
    }
}

Describe 'a download from a fixed address' {
    BeforeAll {
        . "$PSScriptRoot/Load.ps1"
        $RqmDownloads = "$TestDrive\downloads"
        $source = "$TestDrive\setup.cmd"
        [IO.File]::WriteAllText($source, "@echo done> `"$TestDrive\installed.txt`"")
        $hash = (Get-FileHash $source).Hash
        function Item($sha = $hash, $url = ([uri]$source).AbsoluteUri, $path = "$TestDrive\installed.txt") {
            [pscustomobject]@{ id = 'x'; parent = $null; type = 'download'; data = [pscustomobject]@{ url = $url; sha256 = $sha; arguments = @('/S'); path = $path } }
        }
        function State { [pscustomobject]@{ Lang = 'en'; Selection = @{}; Applied = @{}; Warning = $null } }
    }
    BeforeEach { Remove-Item "$TestDrive\installed.txt" -ErrorAction SilentlyContinue }
    It 'is planned until its file is there' {
        @(New-RqmPlan @(Item) @{ x = $true } (State) @()).Action | Should -Be 'install'
        [IO.File]::WriteAllText("$TestDrive\installed.txt", '')
        @(New-RqmPlan @(Item) @{ x = $true } (State) @()).Count | Should -Be 0
    }
    It 'downloads, installs and leaves nothing behind' {
        $script:seen = @()
        $RqmTick = { param($Doing, $Text) $script:seen += "$Text" }
        $state = State
        Invoke-RqmStep ([pscustomobject]@{ Item = Item; Action = 'install' }) $state "$TestDrive\s.json"
        Test-Path "$TestDrive\installed.txt" | Should -BeTrue
        $size = (Get-Item $source).Length
        $seen | Should -Contain "$size B / $size B"
        @(Get-ChildItem $RqmDownloads).Count | Should -Be 0
        $state.Applied.ContainsKey('x') | Should -BeTrue
    }
    It 'does not start a file with another hash' {
        { Invoke-RqmStep ([pscustomobject]@{ Item = Item ('0' * 64); Action = 'install' }) (State) "$TestDrive\s.json" } | Should -Throw 'err.hash|*'
        Test-Path "$TestDrive\installed.txt" | Should -BeFalse
    }
    It 'says so when there is nothing to download' {
        { Invoke-RqmStep ([pscustomobject]@{ Item = Item $hash 'file:///C:/no/such/file'; Action = 'install' }) (State) "$TestDrive\s.json" } | Should -Throw 'err.network|*'
    }
    It 'says so when the installer did not install' {
        { Invoke-RqmStep ([pscustomobject]@{ Item = Item $hash ([uri]$source).AbsoluteUri "$TestDrive\never"; Action = 'install' }) (State) "$TestDrive\s.json" } | Should -Throw 'err.notfound|*'
    }
}
