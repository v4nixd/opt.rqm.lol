$RqmClock = [Diagnostics.Stopwatch]::StartNew()
function Get-RqmNow { $RqmClock.Elapsed.TotalSeconds }

# Looks only at the bars and numbers: the words depend on the language of Windows.
function Read-RqmWingetProgress([string]$Text) {
    $p = [pscustomobject]@{ Phase = 'find'; Got = 0.0; Total = 0.0; Percent = 0 }
    $unit = @{ B = 1; KB = 1KB; MB = 1MB; GB = 1GB }
    $sizes = [regex]::Match($Text, '([\d.,]+) (B|KB|MB|GB)\s*/\s*([\d.,]+) (B|KB|MB|GB)', 'RightToLeft')
    if ($sizes.Success) {
        $number = { param($s) [double]::Parse(($s -replace ',', '.'), [Globalization.CultureInfo]::InvariantCulture) }
        $p.Got = (& $number $sizes.Groups[1].Value) * $unit[$sizes.Groups[2].Value]
        $p.Total = (& $number $sizes.Groups[3].Value) * $unit[$sizes.Groups[4].Value]
        $p.Phase = if ($p.Got -lt $p.Total) { 'download' } else { 'install' }
    }
    $percent = [regex]::Match($Text, '[\u2588-\u2592]\s+(\d{1,3})%', 'RightToLeft')
    if ($percent.Success) { $p.Phase = 'install'; $p.Percent = [int]$percent.Groups[1].Value }
    $p
}

function New-RqmStage([string]$Phase, [double]$Now) {
    [pscustomobject]@{ Phase = $Phase; Since = $Now; Got = 0.0; Total = 0.0; Percent = 0; Speed = 0.0; Samples = @() }
}

# $Doing is install, with what winget has printed so far, or the name of another phase.
function Update-RqmStage($View, [string]$Doing, [string]$Text) {
    $now = $View.Now
    if ($Doing -ne 'install') {
        if ($View.Stage.Phase -ne $Doing) { $View.Stage = New-RqmStage $Doing $now }
        return
    }
    if (-not $Text) { return } # the console has not drawn anything yet
    $p = Read-RqmWingetProgress $Text
    if ($p.Phase -ne $View.Stage.Phase -or $p.Total -ne $View.Stage.Total) { $View.Stage = New-RqmStage $p.Phase $now }
    $s = $View.Stage
    $s.Got = $p.Got; $s.Total = $p.Total; $s.Percent = $p.Percent
    if ($p.Phase -eq 'download') {
        # The speed is that of the last few seconds. winget reports about once a second.
        if (-not $s.Samples -or $s.Samples[-1].Got -ne $p.Got) { $s.Samples = @($s.Samples | Select-Object -Last 5) + [pscustomobject]@{ At = $now; Got = $p.Got } }
        $first = $s.Samples[0]; $last = $s.Samples[-1]
        $until = if ($now - $last.At -gt 3) { $now } else { $last.At }
        if ($until -gt $first.At) { $s.Speed = ($last.Got - $first.Got) / ($until - $first.At) }
    }
    $part = if ($p.Phase -eq 'download') { 0.7 * $p.Got / $p.Total } elseif ($p.Phase -eq 'install') { 0.7 + 0.25 * $p.Percent / 100 } else { 0 }
    $View.Part = [Math]::Max($View.Part, $part)
}

function Get-RqmOverall($View) {
    $all = 0; $done = 0.0; $n = 0
    foreach ($step in $View.Plan) {
        $weight = if ($step.Action -eq 'install') { 10 } else { 1 }
        $all += $weight
        if ($n -lt $View.Step) { $done += $weight } elseif ($n -eq $View.Step) { $done += $weight * $View.Part }
        $n++
    }
    if ($all) { $done / $all } else { 0 }
}

function Format-RqmTime([double]$Seconds) {
    $t = [TimeSpan]::FromSeconds([Math]::Floor([Math]::Max(0.0, $Seconds)))
    if ($t.TotalHours -ge 1) { '{0}:{1:00}:{2:00}' -f [int][Math]::Floor($t.TotalHours), $t.Minutes, $t.Seconds } else { '{0}:{1:00}' -f $t.Minutes, $t.Seconds }
}

function Format-RqmMb([double]$Bytes, [string]$Lang) {
    $n = $Bytes / 1MB
    $text = $n.ToString($(if ($n -ge 100) { '0' } else { '0.0' }), [Globalization.CultureInfo]::InvariantCulture)
    if ($Lang -eq 'ru') { $text -replace '\.', ',' } else { $text }
}

# These four are in every console font.
function Get-RqmSpinner([int]$Frame) { [string][char](0x2580, 0x2590, 0x2584, 0x258C)[[Math]::Floor($Frame / 2) % 4] }

# The filled part has a light that runs along it, so a slow download does not look stuck.
function Format-RqmBar([double]$Part, [int]$Width, [int]$Frame) {
    $half = [int][Math]::Floor([Math]::Max(0.0, [Math]::Min(1.0, $Part)) * $Width * 2)
    $filled = [Math]::Floor($half / 2)
    $edge = if ($half % 2) { [string][char]0x258C } else { '' }
    $from = [Math]::Max(0, [Math]::Min($filled, $Frame % ($Width + 10) - 4))
    $to = [Math]::Max(0, [Math]::Min($filled, $Frame % ($Width + 10)))
    $g = $RqmGlyph
    (Add-RqmColor ($g.full * $from) 'accent') + (Add-RqmColor ($g.full * ($to - $from)) 'shine') +
        (Add-RqmColor ($g.full * ($filled - $to) + $edge) 'accent') + (Add-RqmColor ($g.empty * ($Width - $filled - $edge.Length)) 'border')
}

# For work that does not tell how far it is.
function Format-RqmPulse([int]$Width, [int]$Frame) {
    $size = [Math]::Min(8, $Width)
    $room = [Math]::Max(1, $Width - $size)
    $at = $Frame % (2 * $room)
    if ($at -gt $room) { $at = 2 * $room - $at }
    $at = [Math]::Min($at, $Width - $size)
    (Add-RqmColor ($RqmGlyph.empty * $at) 'border') + (Add-RqmColor ($RqmGlyph.full * $size) 'accent') + (Add-RqmColor ($RqmGlyph.empty * ($Width - $size - $at)) 'border')
}

function Format-RqmTitle($View) {
    $title = ' REQUIEM OPTIMIZER '
    $at = $View.Tick % 40
    if (-not ($View.Scanning -or $View.Screen -in 'progress', 'checking') -or $at -ge $title.Length) { return Add-RqmColor $title 'accent' }
    $size = [Math]::Min(3, $title.Length - $at)
    (Add-RqmColor $title.Substring(0, $at) 'accent') + (Add-RqmColor $title.Substring($at, $size) 'text') + (Add-RqmColor $title.Substring($at + $size) 'accent')
}

# The moving lines on top of the progress and checking screens. Always 10, so they can be redrawn alone.
function Format-RqmLive($View, [int]$Width) {
    $lang = $View.Lang
    $frame = $View.Tick
    $spin = Add-RqmColor (Get-RqmSpinner $frame) 'accent'
    $gap = '   '
    if ($View.Screen -eq 'checking') {
        Add-RqmColor (Format-RqmCell (Get-RqmText 'check.title' $lang) $Width) 'accent'
        ''
        "$(Format-RqmPulse ([Math]::Min(60, $Width - 12)) $frame)$gap$(Format-RqmTime ($View.Now - $View.RunStart))"
        ''
        $text = @(Split-RqmText (Get-RqmText 'menu.checking' $lang) $Width)
        for ($n = 0; $n -lt 6; $n++) { if ($n -lt $text.Count) { Add-RqmColor $text[$n] 'muted' } else { '' } }
        return
    }

    $total = $View.Plan.Count
    $bar = [Math]::Min(60, $Width - 42)
    $elapsed = (Get-RqmText 'run.elapsed' $lang) -f (Format-RqmTime ($View.Now - $View.RunStart))
    Add-RqmColor (Format-RqmCell (Get-RqmText 'run.title' $lang) $Width) 'accent'
    ''
    (Format-RqmBar $View.Shown $bar $frame) + (' {0,4}' -f "$([int][Math]::Floor($View.Shown * 100))%") + $gap +
        (Add-RqmColor ("$((Get-RqmText 'run.of' $lang) -f [Math]::Min($View.Step, $total), $total)$gap$elapsed") 'muted')
    ''
    if ($View.Step -lt $total) {
        $s = $View.Stage
        $since = Format-RqmTime ($View.Now - $s.Since)
        "$spin $(Format-RqmCell $View.Plan[$View.Step].Item.title.$lang ([Math]::Min(40, $Width - 2)))".TrimEnd()
        if ($s.Phase -eq 'download' -and $s.Total) {
            "  $(Format-RqmBar ($s.Got / $s.Total) $bar $frame)" + (' {0,4}' -f "$([int][Math]::Floor(100 * $s.Got / $s.Total))%")
            $info = @(Get-RqmText 'run.download' $lang; (Get-RqmText 'run.size' $lang) -f (Format-RqmMb $s.Got $lang), (Format-RqmMb $s.Total $lang))
            if ($s.Speed -gt 0) {
                $info += (Get-RqmText 'run.speed' $lang) -f (Format-RqmMb $s.Speed $lang)
                $info += (Get-RqmText 'run.left' $lang) -f (Format-RqmTime (($s.Total - $s.Got) / $s.Speed))
            }
        }
        else {
            if ($s.Percent) { "  $(Format-RqmBar ($s.Percent / 100) $bar $frame)" + (' {0,4}' -f "$($s.Percent)%") } else { "  $(Format-RqmPulse $bar $frame)" }
            $info = @((Get-RqmText "run.$($s.Phase)" $lang), $since)
        }
        Add-RqmColor (Format-RqmCell "  $($info -join $gap)" $Width).TrimEnd() 'muted'
    }
    else { "$spin $(Get-RqmText 'run.finish' $lang)"; ''; '' }
    ''
    $hint = switch ($View.Stop) { 'ask' { 'run.confirm' } 'yes' { 'run.stopping' } default { 'run.wait' } }
    Add-RqmColor (Format-RqmCell (Get-RqmText $hint $lang) $Width).TrimEnd() $(if ($View.Stop) { 'warn' } else { 'muted' })
    ''
}
