Describe 'the newest file of a GitHub release' {
    BeforeAll {
        . "$PSScriptRoot/Load.ps1"
        $release = [pscustomobject]@{ assets = @(
                [pscustomobject]@{ name = 'app-arm64-setup.exe'; digest = "sha256:$('1' * 64)"; browser_download_url = 'https://x/arm' }
                [pscustomobject]@{ name = 'app-setup.exe'; digest = "sha256:$('2' * 64)"; browser_download_url = 'https://x/app-setup.exe' }
                [pscustomobject]@{ name = 'old.zip'; digest = $null; browser_download_url = 'https://x/old.zip' }) }
        Mock Invoke-RestMethod { $release }
    }
    It 'takes the address and the hash of the named file' {
        $r = Resolve-RqmDownload ([pscustomobject]@{ repo = 'a/b'; asset = 'app-setup.exe' })
        $r.url | Should -Be 'https://x/app-setup.exe'
        $r.sha256 | Should -Be ('2' * 64)
    }
    It 'finds a name with a version in it' {
        (Resolve-RqmDownload ([pscustomobject]@{ repo = 'a/b'; asset = 'app-s*.exe' })).url | Should -Be 'https://x/app-setup.exe'
    }
    It 'refuses a file without a published hash' {
        { Resolve-RqmDownload ([pscustomobject]@{ repo = 'a/b'; asset = 'old.zip' }) } | Should -Throw 'err.hash|*'
    }
    It 'says so when the file is gone' {
        { Resolve-RqmDownload ([pscustomobject]@{ repo = 'a/b'; asset = 'none' }) } | Should -Throw 'err.network|*'
    }
    It 'leaves a fixed address alone' {
        (Resolve-RqmDownload ([pscustomobject]@{ url = 'https://y'; sha256 = 'z' })).url | Should -Be 'https://y'
    }
}

Describe 'a zip' {
    BeforeAll {
        . "$PSScriptRoot/Load.ps1"
        Add-Type -AssemblyName System.IO.Compression.FileSystem
        $RqmDownloads = "$TestDrive\downloads"
        [void](New-Item -ItemType Directory "$TestDrive\src\Top\sub" -Force)
        [IO.File]::WriteAllText("$TestDrive\src\Top\a.txt", 'new')
        [IO.File]::WriteAllText("$TestDrive\src\Top\sub\b.txt", 'b')
        [IO.Compression.ZipFile]::CreateFromDirectory("$TestDrive\src", "$TestDrive\app.zip")
        $hash = (Get-FileHash "$TestDrive\app.zip").Hash
        function Data($with) {
            $d = @{ url = ([uri]"$TestDrive\app.zip").AbsoluteUri; sha256 = $hash; unpack = "$TestDrive\to"; path = "$TestDrive\to\a.txt"; inner = $true }
            foreach ($k in $with.Keys) { $d[$k] = $with[$k] }
            [pscustomobject]$d
        }
    }
    BeforeEach { Remove-Item "$TestDrive\to" -Recurse -ErrorAction SilentlyContinue }
    It 'is unpacked without its top folder, over what is there' {
        [void](New-Item -ItemType Directory "$TestDrive\to")
        [IO.File]::WriteAllText("$TestDrive\to\a.txt", 'old')
        [IO.File]::WriteAllText("$TestDrive\to\mine.txt", 'mine')
        Install-RqmDownload (Data @{})
        [IO.File]::ReadAllText("$TestDrive\to\a.txt") | Should -Be 'new'
        Test-Path "$TestDrive\to\sub\b.txt" | Should -BeTrue
        Test-Path "$TestDrive\to\mine.txt" | Should -BeTrue
        @(Get-ChildItem $RqmDownloads).Count | Should -Be 0
    }
    It 'keeps the top folder when asked to' {
        Install-RqmDownload (Data @{ inner = $false; path = "$TestDrive\to\Top\a.txt" })
        Test-Path "$TestDrive\to\Top\sub\b.txt" | Should -BeTrue
    }
    It 'writes the settings that belong to it' {
        Install-RqmDownload (Data @{ json = [pscustomobject]@{ file = "$TestDrive\to\c.json"; set = [pscustomobject]@{ 'themes.active' = 'Metro' } } })
        ([IO.File]::ReadAllText("$TestDrive\to\c.json") | ConvertFrom-Json).themes.active | Should -Be 'Metro'
    }
    It 'saves a file without starting it' {
        Mock Start-Process {}
        Install-RqmDownload (Data @{ unpack = $null; save = $true; path = "$TestDrive\desk\Manager.exe" })
        (Get-FileHash "$TestDrive\desk\Manager.exe").Hash | Should -Be $hash
        Should -Invoke Start-Process -Times 0
    }
}

Describe 'a JSON settings file' {
    BeforeAll {
        . "$PSScriptRoot/Load.ps1"
        function Read-It { [IO.File]::ReadAllText($file) | ConvertFrom-Json }
    }
    BeforeEach { $file = "$TestDrive\$([guid]::NewGuid())\s.json" }
    It 'is made when it is not there' {
        Set-RqmJson $file @{ theme = 'dark'; 'a.b' = $true }
        (Read-It).theme | Should -Be 'dark'
        (Read-It).a.b | Should -BeTrue
    }
    It 'keeps everything it was not asked to change' {
        [void](New-Item -ItemType Directory (Split-Path $file))
        [IO.File]::WriteAllText($file, '{"pinned":["C:\\x"],"none":[],"nothing":null,"width":0.0,"deep":{"a":{"b":{"c":{"d":1}}}},"theme":"light"}')
        Set-RqmJson $file @{ theme = 'dark' }
        $j = Read-It
        $j.theme | Should -Be 'dark'
        , $j.pinned | Should -BeOfType [array]
        $j.pinned[0] | Should -Be 'C:\x'
        $j.none.Count | Should -Be 0
        $j.PSObject.Properties.Name | Should -Contain 'nothing'
        $j.deep.a.b.c.d | Should -Be 1
    }
    It 'adds to a list instead of replacing it' {
        Set-RqmJson $file @{ 'plugins.on' = @('one') }
        Set-RqmJson $file @{ 'plugins.on' = @('two') }
        Set-RqmJson $file @{ 'plugins.on' = @('two') }
        (Read-It).plugins.on | Should -Be @('one', 'two')
    }
    It 'leaves a broken file as it is and says so' {
        [void](New-Item -ItemType Directory (Split-Path $file))
        [IO.File]::WriteAllText($file, '{"broken')
        { Set-RqmJson $file @{ a = 1 } } | Should -Throw
        [IO.File]::ReadAllText($file) | Should -Be '{"broken'
    }
    It 'has no BOM' {
        Set-RqmJson $file @{ a = 1 }
        [IO.File]::ReadAllBytes($file)[0] | Should -Be 0x7B
    }
}

Describe 'Arke settings' {
    BeforeAll {
        . "$PSScriptRoot/Load.ps1"
        $RqmArke = "$TestDrive\arke.exe"
        $RqmArkeSettings = "$TestDrive\arke\settings.json"
        'x' | Set-Content $RqmArke
        $item = [pscustomobject]@{ id = 'arke-set'; parent = $null; type = 'arke'; data = [pscustomobject]@{ settings = [pscustomobject]@{ theme = 'dark'; open_folders_in_arke = $true } } }
        function State { [pscustomobject]@{ Lang = 'en'; Selection = @{}; Applied = @{}; Warning = $null } }
        function Read-It { [IO.File]::ReadAllText($RqmArkeSettings) | ConvertFrom-Json }
        Mock Start-RqmArke { $script:calls += 'start' }
        Mock Stop-RqmArke { $script:calls += 'stop' }
        Mock Restore-RqmExplorer { $script:calls += 'explorer' }
        Mock Invoke-RqmArke { $script:calls += $Argument }
    }
    BeforeEach { $script:calls = @(); Remove-Item "$TestDrive\arke" -Recurse -ErrorAction SilentlyContinue }
    It 'are written while Arke is closed' {
        $state = State
        $step = @(New-RqmPlan @($item) @{ 'arke-set' = $true } $state @())[0]
        Invoke-RqmStep $step $state "$TestDrive\s.json"
        $calls | Should -Be @('stop', '--register-elevated', 'start')
        (Read-It).theme | Should -Be 'dark'
        (Read-It).version | Should -Be 4
        @(New-RqmPlan @($item) @{ 'arke-set' = $true } $state @()).Count | Should -Be 0
    }
    It 'undo gives back the old ones and hands folders back to Explorer' {
        [void](New-Item -ItemType Directory "$TestDrive\arke")
        [IO.File]::WriteAllText($RqmArkeSettings, '{"version":4,"theme":"light","open_folders_in_arke":false,"pinned":["a"]}')
        $state = State
        Invoke-RqmStep (@(New-RqmPlan @($item) @{ 'arke-set' = $true } $state @())[0]) $state "$TestDrive\s.json"
        (Read-It).theme | Should -Be 'dark'
        $saved = Get-RqmState "$TestDrive\s.json"
        $script:calls = @()
        Invoke-RqmStep ([pscustomobject]@{ Item = $item; Action = 'undo' }) $saved "$TestDrive\s.json"
        (Read-It).theme | Should -Be 'light'
        (Read-It).open_folders_in_arke | Should -BeFalse
        (Read-It).pinned | Should -Be 'a'
        $calls | Should -Be @('stop', 'explorer', '--unregister-elevated', 'start')
    }
    It 'undo removes what was not there before' {
        $state = State
        Invoke-RqmStep (@(New-RqmPlan @($item) @{ 'arke-set' = $true } $state @())[0]) $state "$TestDrive\s.json"
        Invoke-RqmStep ([pscustomobject]@{ Item = $item; Action = 'undo' }) (Get-RqmState "$TestDrive\s.json") "$TestDrive\s.json"
        (Read-It).PSObject.Properties.Name | Should -Not -Contain 'theme'
    }
}

Describe 'pages the person finishes by hand' {
    BeforeAll {
        . "$PSScriptRoot/Load.ps1"
        $item = [pscustomobject]@{ id = 'ext'; parent = $null; type = 'open'; data = [pscustomobject]@{ urls = @('https://a', 'https://b') } }
    }
    It 'are opened once and the result says what is left to do' {
        $script:opened = @()
        Mock Open-RqmPage { $script:opened += $Url }
        $state = [pscustomobject]@{ Lang = 'en'; Selection = @{}; Applied = @{}; Warning = $null }
        $step = @(New-RqmPlan @($item) @{ ext = $true } $state @())[0]
        Invoke-RqmStep $step $state "$TestDrive\s.json" | Should -Be 'open.next'
        $opened | Should -Be @('https://a', 'https://b')
        @(New-RqmPlan @($item) @{ ext = $true } $state @()).Count | Should -Be 0
        @(New-RqmPlan @($item) @{ ext = $false } $state @()).Count | Should -Be 0
    }
}

Describe 'network drivers' {
    BeforeAll {
        . "$PSScriptRoot/Load.ps1"
        $drivers = @(
            [pscustomobject]@{ InfName = 'oem7.inf'; DeviceName = 'Wi-Fi' }, [pscustomobject]@{ InfName = 'oem7.inf'; DeviceName = 'Wi-Fi 2' }
            [pscustomobject]@{ InfName = 'netvwifi.inf'; DeviceName = 'Virtual' })
    }
    It 'saves each driver once to another disk' {
        Mock Get-CimInstance { $drivers }
        Mock Get-RqmOtherDrive { "$TestDrive\usb\" }
        $script:infs = @()
        Mock Export-RqmDriver { $script:infs += $Inf }
        Save-RqmNetDrivers
        $infs | Should -Be @('oem7.inf')
        Test-Path "$TestDrive\usb\Requiem Drivers" | Should -BeTrue
    }
    It 'asks for a USB stick when there is only one disk' {
        Mock Get-CimInstance { $drivers }
        Mock Get-RqmOtherDrive { }
        { Save-RqmNetDrivers } | Should -Throw 'err.drive|*'
    }
    It 'says so when Windows brings its own driver' {
        Mock Get-CimInstance { $drivers[2] }
        Mock Get-RqmOtherDrive { "$TestDrive\usb2\" }
        Save-RqmNetDrivers | Should -Be 'drivers.builtin'
    }
}
