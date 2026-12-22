Describe 'texts' {
    BeforeAll { . "$PSScriptRoot/Load.ps1" }
    It 'every text has ru and en' {
        foreach ($p in ($RqmStringsJson | ConvertFrom-Json).PSObject.Properties) {
            $p.Value.ru | Should -Not -BeNullOrEmpty -Because $p.Name
            $p.Value.en | Should -Not -BeNullOrEmpty -Because $p.Name
        }
    }
    It 'picks <lang> for <culture>' -ForEach @(
        @{ culture = 'ru-RU'; lang = 'ru' }, @{ culture = 'uk-UA'; lang = 'ru' }
        @{ culture = 'be-BY'; lang = 'ru' }, @{ culture = 'cs-CZ'; lang = 'en' }
    ) { Get-RqmDefaultLanguage $culture | Should -Be $lang }
    It 'returns the text in the asked language' {
        Get-RqmText 'section.windows' 'en' | Should -Be 'Windows'
        Get-RqmText 'section.apps' 'en' | Should -Be 'Apps'
    }
    It 'returns the key when the text is unknown' { Get-RqmText 'no.such' 'ru' | Should -Be 'no.such' }
}
