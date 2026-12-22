Describe 'selection' {
    BeforeAll {
        . "$PSScriptRoot/Load.ps1"
        $items = @(
            [pscustomobject]@{ id = 'steam'; parent = $null; default = $true }
            [pscustomobject]@{ id = 'discord'; parent = $null; default = $true }
            [pscustomobject]@{ id = 'power-plan'; parent = $null; default = $true; defaultLaptop = $false }
            [pscustomobject]@{ id = 'parent'; parent = $null; default = $false }
            [pscustomobject]@{ id = 'child'; parent = 'parent'; default = $false }
            [pscustomobject]@{ id = 'grandchild'; parent = 'child'; default = $false }
        )
        $pc = [pscustomobject]@{ IsLaptop = $false }
        $laptop = [pscustomobject]@{ IsLaptop = $true }
    }
    It 'the first run takes the preset' {
        $s = New-RqmSelection $items $pc @{}
        $s['steam'] | Should -BeTrue
        $s['parent'] | Should -BeFalse
    }
    It 'an item the person switched off stays off' {
        (New-RqmSelection $items $pc @{ steam = $false })['steam'] | Should -BeFalse
    }
    It 'an item that is new in the catalog takes the preset value' {
        (New-RqmSelection $items $pc @{ steam = $false })['discord'] | Should -BeTrue
    }
    It 'a laptop uses defaultLaptop' {
        (New-RqmSelection $items $laptop @{})['power-plan'] | Should -BeFalse
        (New-RqmSelection $items $pc @{})['power-plan'] | Should -BeTrue
    }
    It 'switching a parent off switches off everything below it' {
        $s = @{ parent = $true; child = $true; grandchild = $true }
        Set-RqmSelection $s $items 'parent' $false
        $s['child'] | Should -BeFalse
        $s['grandchild'] | Should -BeFalse
    }
    It 'switching a child on switches on everything above it' {
        $s = @{ parent = $false; child = $false; grandchild = $false }
        Set-RqmSelection $s $items 'grandchild' $true
        $s['child'] | Should -BeTrue
        $s['parent'] | Should -BeTrue
    }
    It 'reports a parent listed after its child, the menu would hide the child' {
        (Test-RqmCatalog @($items[4], $items[3])) -join ' ' | Should -Match 'child: parent parent must come first'
    }
}
