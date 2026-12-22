Describe 'build' {
    BeforeAll {
        $root = Split-Path $PSScriptRoot
        & "$root/build.ps1" -Version '1.2.3'
        $out = "$root/dist/requiem.ps1"
    }
    It 'produces a script that parses without errors' {
        $e = $null
        [void][Management.Automation.Language.Parser]::ParseInput([IO.File]::ReadAllText($out), [ref]$null, [ref]$e)
        $e.Count | Should -Be 0
    }
    It 'writes no BOM, which would break irm | iex' {
        [IO.File]::ReadAllBytes($out)[0] | Should -Not -Be 0xEF
    }
    It 'version.json matches the script' {
        $v = [IO.File]::ReadAllText("$root/dist/version.json") | ConvertFrom-Json
        $v.version | Should -Be '1.2.3'
        $v.sha256 | Should -BeExactly (Get-FileHash $out -Algorithm SHA256).Hash.ToLower()
    }
    It 'embeds the version and texts' {
        $text = [IO.File]::ReadAllText($out)
        $text | Should -Match "\`$RqmVersion = '1\.2\.3'"
        $text | Should -Match '\$RqmStringsJson = @'''
        $text | Should -Match '\$RqmCatalogJson = @'''
    }
    It 'rejects a version that could inject code' {
        { & "$root/build.ps1" -Version "1'; evil" } | Should -Throw
    }
    It 'keeps sources ASCII, PowerShell 5.1 misreads anything else' {
        foreach ($f in Get-ChildItem "$root/src", "$root/tests" -Filter *.ps1) {
            [IO.File]::ReadAllText($f.FullName) | Should -Not -Match '[^\x00-\x7F]' -Because $f.Name
        }
    }
}
