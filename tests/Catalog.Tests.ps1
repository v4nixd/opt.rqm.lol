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
        $items = Get-RqmCatalog $RqmCatalogJson | Where-Object { $_.section -eq 'apps' -and -not $_.parent }
        ($items | Where-Object default).id | Sort-Object | Should -Be @(
            'archivers', 'arke', 'ayugram', 'batteryhub', 'discord', 'eartrumpet', 'eclean', 'fileconverter', 'helium', 'lightshot', 'nvidia', 'steam', 'translucenttb', 'vcredist', 'wiztree')
        $inside = Get-RqmCatalog $RqmCatalogJson | Where-Object { $_.section -eq 'apps' -and $_.parent }
        ($inside | Where-Object { -not $_.default }).id | Sort-Object | Should -Be @(
            'ayugram-auto', 'discord-auto', 'helium-7tv', 'helium-linguist', 'helium-sponsorblock', 'helium-steamdb', 'obs', 'steam-auto')
    }
    It 'every mod option belongs to a mod and changes the same settings on and off' {
        $all = @(Get-RqmCatalog $RqmCatalogJson)
        $options = @($all | Where-Object type -eq 'option')
        $options.Count | Should -BeGreaterThan 5
        foreach ($o in $options) { ($o.data.on.PSObject.Properties.Name | Sort-Object) -join ',' | Should -Be (($o.data.off.PSObject.Properties.Name | Sort-Object) -join ',') }
    }
    It 'reports a <type> item without <what>' -ForEach @(
        @{ type = 'download'; what = 'url'; data = @{ sha256 = '0' * 64; path = 'x' } }
        @{ type = 'download'; what = 'sha256'; data = @{ url = 'https://x'; path = 'x' } }
        @{ type = 'windhawk'; what = 'mod'; data = @{} }
        @{ type = 'option'; what = 'on'; data = @{ off = 1 } }
    ) { (Test-RqmCatalog @(New-Item2 'a' @{ type = $type; data = [pscustomobject]$data })) -join ' ' | Should -Match "a: no $what" }
    It 'reports an option that needs an unknown item' {
        $i = New-Item2 'a' @{ type = 'option'; data = [pscustomobject]@{ on = 1; off = 1; needs = 'zzz' } }
        (Test-RqmCatalog @($i)) -join ' ' | Should -Match 'a: needs unknown zzz'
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
        $s.Edition | Should -Not -BeNullOrEmpty
    }
}
