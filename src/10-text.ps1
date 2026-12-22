function Get-RqmDefaultLanguage([string]$Culture) {
    if ($Culture -match '^(ru|uk|be)\b') { 'ru' } else { 'en' }
}

function Get-RqmText([string]$Key, [string]$Lang) {
    if (-not $script:RqmStrings) { $script:RqmStrings = $RqmStringsJson | ConvertFrom-Json }
    $entry = $script:RqmStrings.$Key
    if ($entry) { $entry.$Lang } else { $Key }
}
