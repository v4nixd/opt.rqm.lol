Describe 'catalog' {
    BeforeAll {
        . "$PSScriptRoot/Load.ps1"
        function New-Item2([string]$Id, [hashtable]$With = @{}) {
            $i = [ordered]@{
                id = $Id; section = 'apps'; parent = $null; default = $true; when = @(); type = 'winget'
                data = [pscustomobject]@{ packages = @('A.B') }
                title = [pscustomobject]@{ ru = 'x'; en = 'x' }; desc = [pscustomobject]@{ ru = 'x'; en = 'x' }
            }
            foreach ($k in $With.Keys) { $i[$k] = $With[$k] }
            [pscustomobject]$i
        }
        $amd = [pscustomobject]@{ HasNvidia = $false; MonitorCount = 1; IsLaptop = $false }
        $rtx = [pscustomobject]@{ HasNvidia = $true; MonitorCount = 2; IsLaptop = $false }
    }
    It 'the shipped catalog has no errors' {
        $items = Get-RqmCatalog $RqmCatalogJson
        $items.Count | Should -BeGreaterThan 20
        Test-RqmCatalog $items | Should -BeNullOrEmpty
    }
    It 'the shipped preset matches what was agreed' {
        $items = Get-RqmCatalog $RqmCatalogJson | Where-Object section -eq 'apps'
        ($items | Where-Object default).id | Sort-Object | Should -Be @(
            'archivers', 'discord', 'eartrumpet', 'fileconverter', 'helium', 'lightshot', 'steam', 'translucenttb', 'vcredist', 'wiztree')
    }
    It 'reports a duplicate id' {
        (Test-RqmCatalog @((New-Item2 'steam'), (New-Item2 'steam'))) -join ' ' | Should -Match 'duplicate id: steam'
    }
    It 'reports an unknown parent' {
        (Test-RqmCatalog @(New-Item2 'a' @{ parent = 'nope' })) -join ' ' | Should -Match 'a: unknown parent nope'
    }
    It 'reports a missing translation' {
        $i = New-Item2 'a' @{ desc = [pscustomobject]@{ ru = 'x'; en = '' } }
        (Test-RqmCatalog @($i)) -join ' ' | Should -Match 'a: missing en desc'
    }
    It 'reports an unknown <field>' -ForEach @(
        @{ field = 'section'; value = 'zzz' }, @{ field = 'type'; value = 'zzz' }, @{ field = 'when'; value = @('zzz') }
    ) { (Test-RqmCatalog @(New-Item2 'a' @{ $field = $value })) -join ' ' | Should -Match "a: unknown $field zzz" }
    It 'reports a winget item without packages' {
        $i = New-Item2 'a' @{ data = [pscustomobject]@{ packages = @() } }
        (Test-RqmCatalog @($i)) -join ' ' | Should -Match 'a: no packages'
    }
    It 'hides an NVIDIA item without the card' {
        $nv = New-Item2 'nv' @{ when = @('nvidia') }
        @(Select-RqmVisible @($nv) $amd).Count | Should -Be 0
        @(Select-RqmVisible @($nv) $rtx).Count | Should -Be 1
    }
    It 'hides a child together with its parent' {
        $nv = New-Item2 'nv' @{ when = @('nvidia') }
        $child = New-Item2 'child' @{ parent = 'nv' }
        @(Select-RqmVisible @($nv, $child) $amd).Count | Should -Be 0
    }
    It 'needs every condition' {
        $both = New-Item2 'both' @{ when = @('nvidia', 'laptop') }
        @(Select-RqmVisible @($both) $rtx).Count | Should -Be 0
    }
    It 'reads this PC' {
        $s = Get-RqmSystemInfo
        $s.Build | Should -BeGreaterThan 19000
        $s.MonitorCount | Should -BeGreaterOrEqual 1
        $s.IsX64 | Should -BeTrue
        $s.Edition | Should -Not -BeNullOrEmpty
    }
}
