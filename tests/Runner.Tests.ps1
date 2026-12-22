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
        $RqmSettleSeconds = 0
        Mock Install-RqmPackage { [pscustomobject]@{ Ok = $true; Message = '' } }
        Mock Test-RqmPackage { $true }
        Mock Write-RqmLog {}
    }
    It 'opens a store app once after installing it, so that it starts with Windows from then on' {
        $RqmTrayIcons = 'TestRegistry:\Tray'
        New-Item "$RqmTrayIcons\1" -Force | Set-ItemProperty -Name ExecutablePath -Value 'C:\a\Other.exe'
        New-Item "$RqmTrayIcons\2" -Force | Set-ItemProperty -Name ExecutablePath -Value 'C:\a\Ear.exe'
        Mock Start-RqmAsUser {}
        $i = App 'ear'
        $i.data | Add-Member start 'Family!Ear'
        $i.data | Add-Member tray 'Ear.exe'
        $i.data | Add-Member welcome $true
        $r = Invoke-RqmPlan @(Step $i 'install') $state $file {}
        $r.Status | Should -Be 'done'
        $r.Message | Should -Be 'open.welcome'
        Should -Invoke Start-RqmAsUser -Times 1 -Exactly -ParameterFilter { $Program -eq 'shell:AppsFolder\Family!Ear' }
        (Get-ItemProperty "$RqmTrayIcons\2").IsPromoted | Should -Be 1
        (Get-ItemProperty "$RqmTrayIcons\1").IsPromoted | Should -BeNullOrEmpty
    }
    It 'prepares the settings of a store app before opening it, but keeps the ones already there' {
        $script:seen = $null
        Mock Start-RqmAsUser { $script:seen = [IO.File]::ReadAllText("$TestDrive\tb\settings.json") }
        $i = App 'tb'
        $i.data | Add-Member start 'Family!TB'
        $i.data | Add-Member json @([pscustomobject]@{ file = "$TestDrive\tb\settings.json"; set = [pscustomobject]@{ 'desktop.accent' = 'acrylic' } })
        $r = Invoke-RqmPlan @(Step $i 'install') $state $file {}
        $r.Status | Should -Be 'done' -Because $r.Detail
        $r.Message | Should -BeNullOrEmpty
        ($script:seen | ConvertFrom-Json).desktop.accent | Should -Be 'acrylic'
        [IO.File]::WriteAllText("$TestDrive\tb\settings.json", '// mine')
        (Invoke-RqmPlan @(Step $i 'install') $state $file {}).Status | Should -Be 'done'
        $script:seen | Should -Be '// mine'
    }
    It 'an app whose tray icon never appears still counts as installed' {
        $RqmTrayIcons = 'TestRegistry:\None'
        Mock Start-RqmAsUser {}
        $i = App 'ear'
        $i.data | Add-Member start 'Family!Ear'
        $i.data | Add-Member tray 'Ear.exe'
        (Invoke-RqmPlan @(Step $i 'install') $state $file {}).Status | Should -Be 'done'
    }
    It 'one failure does not stop the rest, and its child is skipped' {
        Mock Install-RqmPackage { [pscustomobject]@{ Ok = $false; Message = 'code 5' } } -ParameterFilter { $PackageId -eq 'X.steam' }
        Mock Test-RqmPackage { $false } -ParameterFilter { $PackageId -eq 'X.steam' }
        $r = Invoke-RqmPlan @((Step (App 'steam') 'install'), (Step (App 'child' 'steam') 'install'), (Step (App 'discord') 'install')) $state $file {}
        $r.Id | Should -Be @('steam', 'child', 'discord')
        $r.Status | Should -Be @('error', 'skipped', 'done')
        $r[0].Detail | Should -Match 'X.steam.*code 5'
    }
    It 'an app that was already there counts as done, whatever winget says' {
        Mock Install-RqmPackage { [pscustomobject]@{ Ok = $false; Message = 'code 5' } }
        (Invoke-RqmPlan @(Step (App 'steam') 'install') $state $file {}).Status | Should -Be 'done'
    }
    It 'an exception is an error of that item only' {
        Mock Install-RqmPackage { throw 'boom' } -ParameterFilter { $PackageId -eq 'X.steam' }
        $r = Invoke-RqmPlan @((Step (App 'steam') 'install'), (Step (App 'discord') 'install')) $state $file {}
        $r.Status | Should -Be @('error', 'done')
        $r[0].Message | Should -Be 'err.unknown'
        $r[0].Detail | Should -Match 'boom'
    }
    It 'success without the app in place is an error' {
        Mock Test-RqmPackage { $false }
        (Invoke-RqmPlan @(Step (App 'steam') 'install') $state $file {}).Status | Should -Be 'error'
    }
    It 'waits for an app whose installer returns before the app is registered' {
        $RqmSettleSeconds = 30
        $script:asked = 0
        $script:ticks = 0
        $RqmTick = { $script:ticks++ }
        Mock Test-RqmPackage { $script:asked++; $script:asked -ge 3 }
        (Invoke-RqmPlan @(Step (App 'discord') 'install') $state $file {}).Status | Should -Be 'done'
        $script:asked | Should -Be 3
        $script:ticks | Should -BeGreaterThan 0
    }
    It 'puts the 32-bit libraries an app needs in place first' {
        $script:order = @()
        Mock Install-RqmPackage { $script:order += "$PackageId x86=$X86"; [pscustomobject]@{ Ok = $true; Message = '' } }
        $i = App 'ear'; $i.data | Add-Member x86 @('X.lib')
        (Invoke-RqmPlan @(Step $i 'install') $state $file {}).Status | Should -Be 'done'
        $script:order | Should -Be @('X.lib x86=True', 'X.ear x86=False')
    }
    It 'does not wait for an app whose installer failed' {
        $RqmSettleSeconds = 30
        Mock Install-RqmPackage { [pscustomobject]@{ Ok = $false; Code = 5; Message = 'code 5' } }
        Mock Test-RqmPackage { $false }
        (Invoke-RqmPlan @(Step (App 'steam') 'install') $state $file {}).Status | Should -Be 'error'
        Should -Invoke Test-RqmPackage -Times 1 -Exactly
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
    It 'saves the old value before it changes anything' {
        $k = 'TestRegistry:\order'
        [void](New-Item $k); [void](New-ItemProperty $k 'A' -Value 7 -PropertyType DWord)
        $w = [pscustomobject]@{ id = 'w1'; parent = $null; type = 'registry'; after = 'none'; data = [pscustomobject]@{ values = @([pscustomobject]@{ path = $k; name = 'A'; kind = 'DWord'; value = 1 }) } }
        $script:onDisk = $null
        Mock Set-RqmRegistry { $script:onDisk = (Get-RqmState $file).Applied['w1'][0].oldValue; throw 'power cut' }
        [void](Invoke-RqmPlan @(Step $w 'apply') $state $file {})
        $script:onDisk | Should -Be 7
    }
    It 'changes nothing when the old value cannot be saved, and goes on' {
        $k = 'TestRegistry:\locked'
        [void](New-Item $k); [void](New-ItemProperty $k 'A' -Value 7 -PropertyType DWord)
        $w = [pscustomobject]@{ id = 'w1'; parent = $null; type = 'registry'; after = 'none'; data = [pscustomobject]@{ values = @([pscustomobject]@{ path = $k; name = 'A'; kind = 'DWord'; value = 1 }) } }
        Mock Save-RqmState { throw 'file is locked' }
        $r = Invoke-RqmPlan @((Step $w 'apply'), (Step $w 'apply')) $state $file {}
        $r.Status | Should -Be @('error', 'error')
        $r[0].Message | Should -Be 'err.save'
        (Get-ItemProperty $k).A | Should -Be 7
        $state.Applied.ContainsKey('w1') | Should -BeFalse
    }
    It 'a setting that failed for the first time does not count as applied' {
        $w = [pscustomobject]@{ id = 'w1'; parent = $null; type = 'registry'; after = 'none'; data = [pscustomobject]@{ values = @([pscustomobject]@{ path = 'TestRegistry:\f'; name = 'A'; kind = 'DWord'; value = 1 }) } }
        Mock New-ItemProperty { throw 'denied' }
        (Invoke-RqmPlan @(Step $w 'apply') $state $file {}).Status | Should -Be 'error'
        (Get-RqmState $file).Applied.ContainsKey('w1') | Should -BeFalse
    }
    It 'passes the install folder to the apps that need one' {
        $i = App 'bnet'; $i.data | Add-Member location '%ProgramFiles(x86)%\Battle.net'
        [void](Invoke-RqmPlan @(Step $i 'install') $state $file {})
        Should -Invoke Install-RqmPackage -ParameterFilter { $Location -eq '%ProgramFiles(x86)%\Battle.net' }
    }
    It 'reports progress before every step and stops when asked' {
        $script:seen = @()
        $r = Invoke-RqmPlan @((Step (App 'a') 'install'), (Step (App 'b') 'install')) $state $file {
            param($Index, $Results) $script:seen += $Index; if ($Index -eq 1) { 'stop' } }
        $script:seen | Should -Be @(0, 1)
        $r.Status | Should -Be @('done', 'skipped')
    }
}

Describe 'a setting Windows protects' {
    BeforeAll { . "$PSScriptRoot/Load.ps1" }
    It 'is reported as <type> with what to do' -ForEach @(@{ type = 'UnauthorizedAccessException' }, @{ type = 'Security.SecurityException' }) {
        Mock Save-RqmState { }
        Mock Write-RqmLog { }
        Mock Set-RqmRegistry { throw (New-Object $type 'denied') }
        $w = [pscustomobject]@{ id = 'w1'; parent = $null; type = 'registry'; after = 'none'; data = [pscustomobject]@{ values = @([pscustomobject]@{ path = 'TestRegistry:\p'; name = 'A'; kind = 'DWord'; value = 1 }) } }
        $state = [pscustomobject]@{ Applied = @{} }
        $r = @(Invoke-RqmPlan @([pscustomobject]@{ Item = $w; Action = 'apply' }) $state 'x' { })
        $r[0].Message | Should -Be 'err.denied'
        $r[0].Detail | Should -Match 'denied'
        $state.Applied.ContainsKey('w1') | Should -BeFalse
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
    It 'the log keeps what winget said, without spinners and progress bars' {
        $bar = "$([char]0x2588)$([char]0x2592)  1.00 MB / 2.00 MB"
        Get-RqmLogText "   - `r   \ `r`n$bar`r`nFound Steam [Valve.Steam]`r`n`r`n   | `r   Successfully installed`r`n" |
            Should -BeExactly "Found Steam [Valve.Steam]`r`nSuccessfully installed"
    }
    It 'keeps a download only when its hash matches' {
        [IO.File]::WriteAllText("$TestDrive\source", 'data')
        $url = ([uri]"$TestDrive\source").AbsoluteUri
        $good = '3a6eb0790f39ac87c94f3856b2dd2c5d110e6811602261a9a923d3bb23adc8b7'
        Save-RqmDownload $url "$TestDrive\ok.bin" $good | Should -BeNullOrEmpty # it would end up in the result screen
        [IO.File]::ReadAllText("$TestDrive\ok.bin") | Should -BeExactly 'data'
        { Save-RqmDownload $url "$TestDrive\bad.bin" ('0' * 64) } | Should -Throw '*hash*'
        Test-Path "$TestDrive\bad.bin" | Should -BeFalse
        { Save-RqmDownload $url "$TestDrive\none.bin" '' } | Should -Throw '*hash*'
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
    It 'shows what a program prints while it still runs' {
        $script:seen = @()
        $RqmTick = { param($Doing, $Text) $script:seen += "$Doing $Text" }
        $r = Invoke-RqmConsole 'cmd.exe' @('/c', '"echo first& ping -n 4 127.0.0.1 >nul& echo last& exit 5"')
        $r.Code | Should -Be 5
        $r.Output | Should -Match 'first'
        $r.Output | Should -Match 'last'
        @($script:seen | Where-Object { $_ -match '^install (?s:.*)first' -and $_ -notmatch 'last' }).Count | Should -BeGreaterThan 0
    }

    It 'fails when the program cannot start' {
        (Invoke-RqmConsole 'no-such-program.exe' @('x')).Code | Should -Not -Be 0
    }

    It 'installs in a console of its own' {
        Mock Get-RqmWingetPath { 'winget.exe' }
        Mock Invoke-RqmConsole { [pscustomobject]@{ Code = 7; Output = 'x' } }
        (Invoke-RqmWinget @('install', '--id', 'A.B')).Code | Should -Be 7
        Should -Invoke Invoke-RqmConsole -Times 1 -Exactly -ParameterFilter { $Program -eq 'winget.exe' -and $Arguments[2] -eq 'A.B' }
    }

    It 'explains exit code <code> as <key>' -ForEach @(
        @{ code = 0x8A150008; key = 'err.network' }, @{ code = 0x80072EE7; key = 'err.network' }, @{ code = 0x8A150107; key = 'err.network' }
        @{ code = 0x80190194; key = 'err.gone' }, @{ code = 0x8A150011; key = 'err.hash' }, @{ code = 0x8A150101; key = 'err.busy' }, @{ code = 0x8A150105; key = 'err.disk' }
        @{ code = 0x8A15010A; key = 'err.reboot' }, @{ code = 0x8A150001; key = 'err.unknown' }, @{ code = 0; key = 'err.unknown' }
    ) { Get-RqmWingetError $code | Should -Be $key }
    It 'quotes the install folder and expands it' {
        Mock Invoke-RqmWinget { $script:arguments = $Arguments; [pscustomobject]@{ Code = 0; Output = '' } }
        [void](Install-RqmPackage 'A.B' '%ProgramFiles(x86)%\Battle.net')
        "$arguments" | Should -Match ([regex]::Escape("--location `"${env:ProgramFiles(x86)}\Battle.net`""))
        [void](Install-RqmPackage 'A.B')
        "$arguments" | Should -Not -Match 'location|architecture'
        [void](Install-RqmPackage 'A.B' -X86)
        # Without --force winget sees the 64-bit library and does nothing.
        "$arguments" | Should -Match '--architecture x86 --force'
    }
    It 'accepts winget <version>: <ok>' -ForEach @(
        @{ version = 'v1.30.320'; ok = $true }, @{ version = 'v1.4.10173'; ok = $true }, @{ version = 'v1.2.10271'; ok = $false }
        @{ version = ''; ok = $false }, @{ version = 'v2.0.1-preview'; ok = $true }
    ) { Test-RqmWingetVersion $version | Should -Be $ok }
    It 'runs winget from its protected folder, not from the one any program can write to' {
        Get-RqmWingetPath | Should -BeLike "$env:ProgramFiles\WindowsApps\Microsoft.DesktopAppInstaller_*\winget.exe"
    }
    It 'a winget that cannot start does not stop the program' {
        Mock Get-RqmWingetPath { "$TestDrive\broken.exe" }
        [IO.File]::WriteAllText("$TestDrive\broken.exe", 'not a program')
        Start-RqmScan | Should -BeNullOrEmpty
    }
}
