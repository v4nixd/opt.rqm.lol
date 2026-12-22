Describe 'local copy' {
    BeforeAll {
        . "$PSScriptRoot/Load.ps1"
        $url = 'https://example.invalid'
        $utf8 = New-Object Text.UTF8Encoding $false
        $script:remote = "Write-Host '$([char]0x041F)'"
        function Hash([string]$Text) {
            $sha = [Security.Cryptography.SHA256]::Create()
            -join ($sha.ComputeHash($utf8.GetBytes($Text)) | ForEach-Object { $_.ToString('x2') })
        }
    }
    BeforeEach {
        $dir = "$TestDrive\$([guid]::NewGuid())"
        $script:version = "{`"version`":`"1.0.0`",`"sha256`":`"$(Hash $remote)`"}"
        Mock Invoke-WebRequest {
            $text = if ("$Uri" -like '*version.json') { $script:version } else { $script:remote }
            [IO.File]::WriteAllText($OutFile, $text, $utf8)
        }
    }
    It 'is saved with a BOM, without it PowerShell 5.1 breaks Russian text' {
        Install-RqmLocalCopy $url $dir | Should -BeTrue
        $bytes = [IO.File]::ReadAllBytes("$dir\requiem.ps1")
        $bytes[0..2] | Should -Be @(0xEF, 0xBB, 0xBF)
        [IO.File]::ReadAllText("$dir\requiem.ps1") | Should -BeExactly $remote
        @(Get-ChildItem $dir).Count | Should -Be 1
    }
    It 'is current after an install, updated when the server has another one' {
        [void](Install-RqmLocalCopy $url $dir)
        Update-RqmLocalCopy $url $dir | Should -Be 'current'
        [IO.File]::WriteAllText("$dir\requiem.ps1", 'old')
        Update-RqmLocalCopy $url $dir | Should -Be 'updated'
        [IO.File]::ReadAllText("$dir\requiem.ps1") | Should -BeExactly $remote
    }
    It 'a <case> does not replace the file' -ForEach @(
        @{ case = 'wrong hash'; json = "{`"version`":`"1.0.0`",`"sha256`":`"$('0' * 64)`"}" }
        @{ case = 'missing hash'; json = '{"version":"1.0.0"}' }
        @{ case = 'web page instead of the version'; json = '<html>' }
    ) {
        [void](New-Item $dir -ItemType Directory)
        [IO.File]::WriteAllText("$dir\requiem.ps1", 'old')
        $script:version = $json
        Update-RqmLocalCopy $url $dir | Should -Be 'failed'
        [IO.File]::ReadAllText("$dir\requiem.ps1") | Should -Be 'old'
        @(Get-ChildItem $dir).Count | Should -Be 1
    }
    It 'no network: failed, without an exception' {
        Mock Invoke-WebRequest { throw 'no network' }
        Update-RqmLocalCopy $url $dir | Should -Be 'failed'
        Install-RqmLocalCopy $url $dir | Should -BeFalse
    }
}

Describe 'launcher' {
    BeforeAll { . "$PSScriptRoot/Load.ps1" }
    It 'starts the local copy and never replaces an existing file' {
        New-RqmLauncher $TestDrive "$env:ProgramFiles\Requiem Optimizer\requiem.ps1"
        $bat = "$TestDrive\Requiem Optimizer.bat"
        [IO.File]::ReadAllText($bat) | Should -Match ([regex]::Escape('-File "%ProgramFiles%\Requiem Optimizer\requiem.ps1"'))
        [IO.File]::WriteAllText($bat, 'mine')
        New-RqmLauncher $TestDrive 'C:\x.ps1'
        [IO.File]::ReadAllText($bat) | Should -Be 'mine'
    }
    It 'does nothing when the desktop folder is unknown' { { New-RqmLauncher '' 'C:\x.ps1' } | Should -Not -Throw }
}

Describe 'start' {
    BeforeAll { . "$PSScriptRoot/Load.ps1" }
    It 'every Windows user has an own undo file' {
        Get-RqmStatePath 'C:\x' 'S-1-5-21-1' | Should -Be 'C:\x\state-S-1-5-21-1.json'
    }
    It 'supports only Windows 11 x64: build <build>, <arch>' -ForEach @(
        @{ build = 22631; arch = 'AMD64'; ok = $true }, @{ build = 19045; arch = 'AMD64'; ok = $false }, @{ build = 26100; arch = 'ARM64'; ok = $false }
    ) { Test-RqmSupported $build $arch | Should -Be $ok }
    It 'asks again for admin rights with the same user in mind' {
        Get-RqmElevatedCommand '' 'S-1-5-21-1' | Should -BeExactly "`$env:PSModulePath=`$PSHOME+'\Modules'; `$RqmUserSid='S-1-5-21-1'; irm https://opt.rqm.lol | iex"
        Get-RqmElevatedCommand "C:\O'Neil\r.ps1" 'S-1-5-21-1' | Should -BeExactly "`$env:PSModulePath=`$PSHOME+'\Modules'; `$RqmUserSid='S-1-5-21-1'; & 'C:\O''Neil\r.ps1'"
    }
    It 'stops with an explanation: <expected>' -ForEach @(
        @{ supported = $false; admin = $true; sid = $null; expected = 'boot.unsupported' }
        @{ supported = $true; admin = $false; sid = $null; expected = 'elevate' }
        @{ supported = $true; admin = $true; sid = 'S-1-0-0'; expected = 'boot.otheruser' }
        @{ supported = $true; admin = $false; sid = 'S-1-0-0'; expected = 'boot.otheruser' }
        @{ supported = $true; admin = $false; sid = 'S-1-5-7'; expected = 'boot.declined' }
        @{ supported = $true; admin = $true; sid = 'S-1-5-7'; expected = 'go' }
        @{ supported = $true; admin = $true; sid = $null; expected = 'go' }
    ) { Get-RqmBootAction $supported $admin $sid 'S-1-5-7' | Should -Be $expected }
}
