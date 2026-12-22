Describe 'state' {
    BeforeAll { . "$PSScriptRoot/Load.ps1" }
    BeforeEach { $path = "$TestDrive\$([guid]::NewGuid())\state.json" }
    It 'starts empty when there is no file' {
        $s = Get-RqmState $path
        $s.Applied.Count | Should -Be 0
        $s.Selection.Count | Should -Be 0
        $s.Warning | Should -BeNullOrEmpty
    }
    It 'saves and reads back without loss' {
        $s = Get-RqmState $path
        $s.Lang = 'en'
        $s.Selection['steam'] = $false
        $s.Applied['w1'] = @(@{ path = 'HKCU:\X'; name = 'A'; existed = $false; oldKind = $null; oldValue = $null; newValue = 0 })
        Save-RqmState $s $path
        Save-RqmState $s $path
        $r = Get-RqmState $path
        $r.Lang | Should -Be 'en'
        $r.Selection['steam'] | Should -BeExactly $false
        @($r.Applied['w1']).Count | Should -Be 1
        $r.Applied['w1'][0].existed | Should -BeExactly $false
        $r.Applied['w1'][0].newValue | Should -BeExactly 0
    }
    It 'sets a broken file aside and warns (<text>)' -ForEach @(@{ text = '{"Applied":' }, @{ text = '' }, @{ text = '[1]' }) {
        [void](New-Item (Split-Path $path) -ItemType Directory)
        [IO.File]::WriteAllText($path, $text)
        $s = Get-RqmState $path
        $s.Warning | Should -Be 'state.broken'
        $s.Applied.Count | Should -Be 0
        [IO.File]::ReadAllText("$path.bad") | Should -Be $text
        Test-Path $path | Should -BeFalse
    }
}
