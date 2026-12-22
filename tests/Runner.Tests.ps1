Describe 'plan' {
    BeforeAll {
        . "$PSScriptRoot/Load.ps1"
        function App($id, $parent = $null) { [pscustomobject]@{ id = $id; parent = $parent; type = 'winget'; data = [pscustomobject]@{ packages = @("X.$id") } } }
        function Reg($id) { [pscustomobject]@{ id = $id; parent = $null; type = 'registry'; after = 'explorer'; data = [pscustomobject]@{ values = @([pscustomobject]@{ path = 'TestRegistry:\r'; name = $id; kind = 'DWord'; value = 1 }) } } }
        function State($applied = @{}) { [pscustomobject]@{ Lang = 'en'; Selection = @{}; Applied = $applied; Warning = $null } }
        $record = @([pscustomobject]@{ path = 'TestRegistry:\r'; name = 'w1'; existed = $false; oldKind = $null; oldValue = $null; newValue = 1 })
    }
    It 'installs a chosen app that is missing' {
        (New-RqmPlan @(App 'steam') @{ steam = $true } (State) @()).Action | Should -Be 'install'
    }
    It 'leaves out an app that is already installed' {
        @(New-RqmPlan @(App 'steam') @{ steam = $true } (State) @('X.steam')).Count | Should -Be 0
    }
    It 'installs again when one of two packages is missing' {
        $i = App 'zip'; $i.data.packages = @('X.a', 'X.b')
        @(New-RqmPlan @($i) @{ zip = $true } (State) @('X.a')).Count | Should -Be 1
    }
    It 'never removes an unchecked app' {
        @(New-RqmPlan @(App 'steam') @{ steam = $false } (State) @('X.steam')).Count | Should -Be 0
    }
    It 'undoes an unchecked setting that was applied' {
        (New-RqmPlan @(Reg 'w1') @{ w1 = $false } (State @{ w1 = $record }) @()).Action | Should -Be 'undo'
    }
    It 'ignores an unchecked setting that was never applied' {
        @(New-RqmPlan @(Reg 'w1') @{ w1 = $false } (State) @()).Count | Should -Be 0
    }
    It 'leaves out an applied setting that is still in place, repeats one that is not' {
        Mock Test-RqmRegistry { $true }
        @(New-RqmPlan @(Reg 'w1') @{ w1 = $true } (State @{ w1 = $record }) @()).Count | Should -Be 0
        Mock Test-RqmRegistry { $false }
        (New-RqmPlan @(Reg 'w1') @{ w1 = $true } (State @{ w1 = $record }) @()).Action | Should -Be 'apply'
    }
    It 'puts installs first, then settings, then undo' {
        $p = New-RqmPlan @((Reg 'w1'), (Reg 'w2'), (App 'steam')) @{ w1 = $false; w2 = $true; steam = $true } (State @{ w1 = $record }) @()
        $p.Action | Should -Be @('install', 'apply', 'undo')
    }
}

Describe 'runner' {
    BeforeAll {
        . "$PSScriptRoot/Load.ps1"
        function App($id, $parent = $null) { [pscustomobject]@{ id = $id; parent = $parent; type = 'winget'; data = [pscustomobject]@{ packages = @("X.$id") } } }
        function Step($item, $action) { [pscustomobject]@{ Item = $item; Action = $action } }
    }
    BeforeEach {
        $state = [pscustomobject]@{ Lang = 'en'; Selection = @{}; Applied = @{}; Warning = $null }
        $file = "$TestDrive\state.json"
        Mock Install-RqmPackage { [pscustomobject]@{ Ok = $true; Message = '' } }
        Mock Test-RqmPackage { $true }
        Mock Write-RqmLog {}
    }
    It 'one failure does not stop the rest, and its child is skipped' {
        Mock Install-RqmPackage { [pscustomobject]@{ Ok = $false; Message = 'code 5' } } -ParameterFilter { $PackageId -eq 'X.steam' }
        Mock Test-RqmPackage { $false } -ParameterFilter { $PackageId -eq 'X.steam' }
        $r = Invoke-RqmPlan @((Step (App 'steam') 'install'), (Step (App 'child' 'steam') 'install'), (Step (App 'discord') 'install')) $state $file {}
        $r.Id | Should -Be @('steam', 'child', 'discord')
        $r.Status | Should -Be @('error', 'skipped', 'done')
        $r[0].Message | Should -Match 'code 5'
    }
    It 'an app that was already there counts as done, whatever winget says' {
        Mock Install-RqmPackage { [pscustomobject]@{ Ok = $false; Message = 'code 5' } }
        (Invoke-RqmPlan @(Step (App 'steam') 'install') $state $file {}).Status | Should -Be 'done'
    }
    It 'an exception is an error of that item only' {
        Mock Install-RqmPackage { throw 'boom' } -ParameterFilter { $PackageId -eq 'X.steam' }
        $r = Invoke-RqmPlan @((Step (App 'steam') 'install'), (Step (App 'discord') 'install')) $state $file {}
        $r.Status | Should -Be @('error', 'done')
        $r[0].Message | Should -Match 'boom'
    }
    It 'success without the app in place is an error' {
        Mock Test-RqmPackage { $false }
        (Invoke-RqmPlan @(Step (App 'steam') 'install') $state $file {}).Status | Should -Be 'error'
    }
    It 'applies a setting, records the undo and saves it at once' {
        $k = 'TestRegistry:\run'
        $w = [pscustomobject]@{ id = 'w1'; parent = $null; type = 'registry'; after = 'explorer'; data = [pscustomobject]@{ values = @([pscustomobject]@{ path = $k; name = 'A'; kind = 'DWord'; value = 1 }) } }
        $r = Invoke-RqmPlan @(Step $w 'apply') $state $file {}
        $r.Status | Should -Be 'done'
        $r.After | Should -Be 'explorer'
        (Get-RqmState $file).Applied['w1'][0].newValue | Should -Be 1
        $r = Invoke-RqmPlan @(Step $w 'undo') $state $file {}
        $r.Status | Should -Be 'done'
        (Get-Item $k).GetValueNames() | Should -Not -Contain 'A'
        (Get-RqmState $file).Applied.ContainsKey('w1') | Should -BeFalse
    }
    It 'says so when undo leaves a value the person changed' {
        $k = 'TestRegistry:\kept'
        $w = [pscustomobject]@{ id = 'w1'; parent = $null; type = 'registry'; after = 'none'; data = [pscustomobject]@{ values = @([pscustomobject]@{ path = $k; name = 'A'; kind = 'DWord'; value = 1 }) } }
        [void](Invoke-RqmPlan @(Step $w 'apply') $state $file {})
        Set-ItemProperty $k 'A' 5
        $r = Invoke-RqmPlan @(Step $w 'undo') $state $file {}
        $r.Status | Should -Be 'done'
        $r.Message | Should -Be 'undo.kept'
    }
    It 'reports progress before every step and stops when asked' {
        $script:seen = @()
        $r = Invoke-RqmPlan @((Step (App 'a') 'install'), (Step (App 'b') 'install')) $state $file {
            param($Index, $Results) $script:seen += $Index; if ($Index -eq 1) { 'stop' } }
        $script:seen | Should -Be @(0, 1)
        $r.Status | Should -Be @('done', 'skipped')
    }
}

Describe 'winget' {
    BeforeAll { . "$PSScriptRoot/Load.ps1" }
    It 'reads package ids from an export file' {
        $f = "$TestDrive\e.json"
        [IO.File]::WriteAllText($f, '{"Sources":[{"Packages":[{"PackageIdentifier":"Valve.Steam"},{"PackageIdentifier":"7zip.7zip"}]},{"Packages":[]}]}')
        Read-RqmExport $f | Should -Be @('Valve.Steam', '7zip.7zip')
    }
    It 'a missing or broken export file means nothing is known to be installed' {
        @(Read-RqmExport "$TestDrive\none.json").Count | Should -Be 0
        [IO.File]::WriteAllText("$TestDrive\b.json", '{')
        @(Read-RqmExport "$TestDrive\b.json").Count | Should -Be 0
    }
    It 'reads a file that something else still holds open' {
        [IO.File]::WriteAllText("$TestDrive\held", 'abc')
        $hold = New-Object IO.FileStream "$TestDrive\held", 'Open', 'ReadWrite', 'ReadWrite'
        try { Read-RqmFile "$TestDrive\held" | Should -BeExactly 'abc' } finally { $hold.Dispose() }
    }
    It 'the log hides the user name' {
        $RqmLogPath = "$TestDrive\l.log"
        Write-RqmLog "C:\Users\$env:USERNAME\AppData"
        [IO.File]::ReadAllText($RqmLogPath) | Should -Not -Match ([regex]::Escape($env:USERNAME))
        [IO.File]::ReadAllText($RqmLogPath) | Should -Match '%USERNAME%'
    }
    It 'keeps a download only when its hash matches' {
        Mock Invoke-WebRequest { [IO.File]::WriteAllText($OutFile, 'data') }
        $good = '3a6eb0790f39ac87c94f3856b2dd2c5d110e6811602261a9a923d3bb23adc8b7'
        Save-RqmDownload 'https://x/y' "$TestDrive\ok.bin" $good
        Test-Path "$TestDrive\ok.bin" | Should -BeTrue
        { Save-RqmDownload 'https://x/y' "$TestDrive\bad.bin" ('0' * 64) } | Should -Throw '*hash*'
        Test-Path "$TestDrive\bad.bin" | Should -BeFalse
        { Save-RqmDownload 'https://x/y' "$TestDrive\none.bin" '' } | Should -Throw '*hash*'
    }
    It 'runs winget, returns its exit code and output, and ticks while waiting' {
        $script:ticks = 0
        $RqmTick = { $script:ticks++ }
        $r = Invoke-RqmWinget @('--version')
        $r.Code | Should -Be 0
        $r.Output | Should -Match 'v\d+\.\d+'
        (Invoke-RqmWinget @('no-such-command')).Code | Should -Not -Be 0
        $script:ticks | Should -BeGreaterThan 0
    }
}
