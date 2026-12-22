Describe 'registry' {
    BeforeAll {
        . "$PSScriptRoot/Load.ps1"
        function V($name, $value, $kind = 'DWord') { [pscustomobject]@{ path = $k; name = $name; kind = $kind; value = $value } }
    }
    BeforeEach { $k = "TestRegistry:\$([guid]::NewGuid())"; [void](New-Item $k) }

    It 'creates a missing key and value, undo removes the value' {
        $k = "$k\deep\er"
        $r = @(Set-RqmRegistry @(V 'A' 0) @())
        (Get-ItemProperty $k).A | Should -Be 0
        $r[0].existed | Should -BeExactly $false
        (Undo-RqmRegistry $r).Restored | Should -Be 1
        (Get-Item $k).GetValueNames() | Should -Not -Contain 'A'
    }
    It 'keeps the other values of an existing key' {
        [void](New-ItemProperty $k 'Other' -Value 9)
        [void](Set-RqmRegistry @(V 'A' 0) @())
        (Get-ItemProperty $k).Other | Should -Be 9
    }
    It 'undo brings back the old value and its kind' {
        [void](New-ItemProperty $k 'B' -Value '400' -PropertyType String)
        [void](Undo-RqmRegistry @(Set-RqmRegistry @(V 'B' 100) @()))
        (Get-ItemProperty $k).B | Should -BeExactly '400'
        (Get-Item $k).GetValueKind('B') | Should -Be 'String'
    }
    It 'applying twice keeps the original value' {
        [void](New-ItemProperty $k 'C' -Value 5 -PropertyType DWord)
        $first = @(Set-RqmRegistry @(V 'C' 0) @())
        $second = @(Set-RqmRegistry @(V 'C' 0) $first)
        $second[0].oldValue | Should -Be 5
    }
    It 'undo leaves a value the person changed' {
        $r = @(Set-RqmRegistry @(V 'D' 0) @())
        Set-ItemProperty $k 'D' 7
        (Undo-RqmRegistry $r).Kept | Should -Be 1
        (Get-ItemProperty $k).D | Should -Be 7
    }
    It 'undo counts a value that is already back as restored, not as changed by the person' {
        $r = @(Set-RqmRegistry @(V 'G' 0) @())
        Remove-ItemProperty $k 'G'
        (Undo-RqmRegistry $r).Kept | Should -Be 0
        [void](New-ItemProperty $k 'H' -Value 5 -PropertyType DWord)
        $r = @(Set-RqmRegistry @(V 'H' 0) @())
        Set-ItemProperty $k 'H' 5
        (Undo-RqmRegistry $r).Kept | Should -Be 0
    }
    It 'undo survives a trip through the state file' {
        [void](New-ItemProperty $k 'E' -Value 3 -PropertyType DWord)
        $s = Get-RqmState "$TestDrive\s.json"
        $s.Applied['x'] = @(Set-RqmRegistry @(V 'E' 1) @())
        Save-RqmState $s "$TestDrive\s.json"
        (Undo-RqmRegistry (Get-RqmState "$TestDrive\s.json").Applied['x']).Restored | Should -Be 1
        (Get-ItemProperty $k).E | Should -Be 3
    }
    It 'a failure half way puts the first values back' {
        Mock New-ItemProperty { throw 'denied' } -ParameterFilter { $Name -eq 'Bad' }
        { Set-RqmRegistry @((V 'Good' 1), (V 'Bad' 1)) @() } | Should -Throw '*denied*'
        (Get-Item $k).GetValueNames() | Should -Not -Contain 'Good'
    }
    It 'tells whether the values are in place' {
        Test-RqmRegistry @(V 'F' 1) | Should -BeFalse
        [void](Set-RqmRegistry @(V 'F' 1) @())
        Test-RqmRegistry @(V 'F' 1) | Should -BeTrue
    }
}

Describe 'custom settings' {
    BeforeAll { . "$PSScriptRoot/Load.ps1" }
    It 'the DirectX string changes only its own key' {
        Merge-RqmDirectXSettings 'AutoHDREnable=0;VRROptimizeEnable=0;' 'SwapEffectUpgradeEnable' '1' |
            Should -BeExactly 'AutoHDREnable=0;VRROptimizeEnable=0;SwapEffectUpgradeEnable=1;'
        Merge-RqmDirectXSettings 'SwapEffectUpgradeEnable=0;AutoHDREnable=1;' 'SwapEffectUpgradeEnable' '1' |
            Should -BeExactly 'AutoHDREnable=1;SwapEffectUpgradeEnable=1;'
        Merge-RqmDirectXSettings '' 'SwapEffectUpgradeEnable' '1' | Should -BeExactly 'SwapEffectUpgradeEnable=1;'
        Merge-RqmDirectXSettings 'A=1;SwapEffectUpgradeEnable=1;' 'SwapEffectUpgradeEnable' $null | Should -BeExactly 'A=1;'
    }
    It 'windowed games: apply, test, undo keep the rest of the string' {
        $RqmDirectXPath = 'TestRegistry:\dx'
        [void](New-Item $RqmDirectXPath)
        [void](New-ItemProperty $RqmDirectXPath 'DirectXUserGlobalSettings' -Value 'AutoHDREnable=0;')
        Invoke-RqmCustom 'windowed-games' 'test' | Should -BeFalse
        $r = @(Invoke-RqmCustom 'windowed-games' 'apply' @())
        Invoke-RqmCustom 'windowed-games' 'test' | Should -BeTrue
        Set-ItemProperty $RqmDirectXPath 'DirectXUserGlobalSettings' 'AutoHDREnable=1;SwapEffectUpgradeEnable=1;'
        (Invoke-RqmCustom 'windowed-games' 'undo' $r).Restored | Should -Be 1
        (Get-ItemProperty $RqmDirectXPath).DirectXUserGlobalSettings | Should -BeExactly 'AutoHDREnable=1;'
    }
    It 'power plan: remembers the plan that was active and brings it back' {
        $script:active = '381b4222-f694-41f0-9685-ff5bb260df2e'
        Mock Get-RqmPowerPlan { $script:active }
        Mock Set-RqmPowerPlan { $script:active = $Guid }
        $r = @(Invoke-RqmCustom 'power-plan' 'apply' @())
        $script:active | Should -Be '8c5e7fda-e8bf-4a96-9a85-a6e23a8c635c'
        $r = @(Invoke-RqmCustom 'power-plan' 'apply' $r)
        [void](Invoke-RqmCustom 'power-plan' 'undo' $r)
        $script:active | Should -Be '381b4222-f694-41f0-9685-ff5bb260df2e'
    }
    It 'power plan: leaves a plan the person picked later' {
        $script:active = '381b4222-f694-41f0-9685-ff5bb260df2e'
        Mock Get-RqmPowerPlan { $script:active }
        Mock Set-RqmPowerPlan { $script:active = $Guid }
        $r = @(Invoke-RqmCustom 'power-plan' 'apply' @())
        $script:active = 'aaaaaaaa-0000-0000-0000-000000000000'
        (Invoke-RqmCustom 'power-plan' 'undo' $r).Kept | Should -Be 1
        $script:active | Should -Be 'aaaaaaaa-0000-0000-0000-000000000000'
    }
    It 'reading the old value changes nothing' {
        $script:active = '381b4222-f694-41f0-9685-ff5bb260df2e'
        Mock Get-RqmPowerPlan { $script:active }
        Mock Set-RqmPowerPlan { $script:active = $Guid }
        $r = @(Invoke-RqmCustom 'power-plan' 'read' @())
        $r[0].oldValue | Should -Be '381b4222-f694-41f0-9685-ff5bb260df2e'
        $script:active | Should -Be '381b4222-f694-41f0-9685-ff5bb260df2e'
        (Invoke-RqmCustom 'power-plan' 'undo' $r).Kept | Should -Be 0
    }
    It 'reads the active power plan of this PC' { Get-RqmPowerPlan | Should -Match '^[0-9a-f-]{36}$' }
    It 'the shipped windows preset matches what was agreed' {
        $w = Get-RqmCatalog $RqmCatalogJson | Where-Object section -eq 'windows'
        ($w | Where-Object { -not $_.default }).id | Should -Be @('w7', 'pc-signature')
        $w.Count | Should -Be 21
        ($w | Where-Object id -eq 'power-plan').defaultLaptop | Should -BeExactly $false
        foreach ($i in $w) { $i.after | Should -BeIn 'none', 'explorer', 'signout', 'reboot' -Because $i.id }
    }
}
