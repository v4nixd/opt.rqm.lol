$RqmMinWidth = 90
$RqmMinHeight = 28
$RqmPalette = @{
    back = '10;10;10'; text = '217;217;217'; muted = '138;138;144'; border = '69;69;74'; row = '71;71;71'
    accent = '128;203;196'; good = '163;198;121'; warn = '213;176;95'; bad = '200;94;96'; link = '110;186;215'; shine = '214;242;239'
}
$RqmStatusColor = @{ done = 'good'; error = 'bad'; skipped = 'muted' }
$RqmGlyph = @{}
foreach ($g in @{
        h = 0x2500; v = 0x2502; tl = 0x256D; tr = 0x256E; bl = 0x2570; br = 0x256F; ml = 0x251C; mr = 0x2524
        thick = 0x2501; thumb = 0x2503; box = 0x25A0; pointer = 0x203A; dots = 0x2026; dot = 0x00B7; full = 0x2588; empty = 0x2591
    }.GetEnumerator()) { $RqmGlyph[$g.Key] = [string][char]$g.Value }

function New-RqmView([object[]]$Items, $System, [hashtable]$Selection, [string]$Lang, [int]$Width, [int]$Height, [bool]$Color) {
    [pscustomobject]@{
        Screen = 'menu'; Width = $Width; Height = $Height; Lang = $Lang; Color = $Color
        Items = $Items; System = $System; Selection = $Selection
        Section = $Items[0].section; Cursor = 0; Open = @{ windhawk = $true }
        Installed = @(); Applied = @{}; Notice = $null
        Plan = @(); Results = @(); Step = 0; Tick = 0; Stop = $null; LogPath = $null; NoWinget = $false
        Now = 0.0; RunStart = 0.0; Stage = New-RqmStage 'find' 0; Part = 0.0; Shown = 0.0; Scanning = $false
    }
}

function Get-RqmVisibleLength([string]$Text) { ($Text -replace "$([char]27)\[[0-9;]*m").Length }

function Get-RqmSections($View) {
    foreach ($s in 'before', 'apps', 'mods', 'windows') { if (@($View.Items | Where-Object section -eq $s).Count) { $s } }
}

# Items inside a closed one are left out.
function Get-RqmSectionItems($View) {
    $shown = @{}
    foreach ($i in $View.Items | Where-Object section -eq $View.Section) {
        if (-not $i.parent -or ($shown[$i.parent] -and $View.Open[$i.parent])) { $shown[$i.id] = $true; $i }
    }
}

function Split-RqmText([string]$Text, [int]$Width) {
    foreach ($paragraph in $Text -split "`n") {
        $line = ''
        foreach ($word in $paragraph -split '\s+' | Where-Object { $_ }) {
            if ($line -and $line.Length + 1 + $word.Length -gt $Width) { $line; $line = '' }
            while ($word.Length -gt $Width) { $word.Substring(0, $Width); $word = $word.Substring($Width) }
            $line = if ($line) { "$line $word" } else { $word }
        }
        if ($line) { $line }
    }
}

# Cuts or pads to an exact width. Must run before colors are added.
function Format-RqmCell([string]$Text, [int]$Width) {
    if ($Width -le 0) { return '' }
    if ($Text.Length -le $Width) { return $Text.PadRight($Width) }
    if ($Width -eq 1) { return $Text.Substring(0, 1) }
    $Text.Substring(0, $Width - 1) + $RqmGlyph.dots
}

function Add-RqmColor([string]$Text, [string]$Name) {
    if (-not $script:RqmUseColor) { return $Text }
    $e = [char]27
    "$e[38;2;$($RqmPalette[$Name])m$Text$e[38;2;$($RqmPalette.text)m"
}

function Add-RqmRowColor([string]$Text) {
    if (-not $script:RqmUseColor) { return $Text }
    $e = [char]27
    "$e[48;2;$($RqmPalette.row)m$Text$e[48;2;$($RqmPalette.back)m"
}

function Format-RqmStatus([string]$Status, [string]$Lang) {
    Add-RqmColor (Get-RqmText "res.one.$Status" $Lang) $RqmStatusColor[$Status]
}

# Two columns: a scrolling list on the left, wrapped text on the right.
# Rows are { Mark; Text; Note; Color }, right lines are { Text; Color }.
function Format-RqmColumns([object[]]$Rows, [int]$Cursor, [object[]]$Right, [int]$Width, [int]$Height) {
    $left = [Math]::Min(48, [int][Math]::Floor($Width * 0.52))
    $rest = $Width - $left - 3
    $top = [Math]::Max(0, [Math]::Min($Cursor - [int][Math]::Floor($Height / 2), $Rows.Count - $Height))
    $scrolls = $Rows.Count -gt $Height
    $thumbSize = if ($scrolls) { [Math]::Max(1, [int]($Height * $Height / $Rows.Count)) }
    $thumbTop = if ($scrolls) { [int](($Height - $thumbSize) * $top / ($Rows.Count - $Height)) }
    for ($n = 0; $n -lt $Height; $n++) {
        $cell = ' ' * $left
        if ($top + $n -lt $Rows.Count) {
            $row = $Rows[$top + $n]
            $here = $top + $n -eq $Cursor
            $pointer = if ($here) { $RqmGlyph.pointer } else { ' ' }
            $room = $left - $row.Mark.Length - $row.Note.Length - 3
            $cell = (Add-RqmColor "$pointer " 'accent') + (Add-RqmColor $row.Mark $row.Color) + (Format-RqmCell $row.Text $room) +
                ' ' + (Add-RqmColor $row.Note $row.Color)
            if ($here) { $cell = Add-RqmRowColor $cell }
        }
        $bar = Add-RqmColor $RqmGlyph.v 'border'
        if ($scrolls -and $n -ge $thumbTop -and $n -lt $thumbTop + $thumbSize) { $bar = Add-RqmColor $RqmGlyph.thumb 'muted' }
        $side = if ($n -lt $Right.Count) { Add-RqmColor (Format-RqmCell $Right[$n].Text $rest) $Right[$n].Color } else { ' ' * $rest }
        "$cell $bar $side"
    }
}

function New-RqmLines([string]$Text, [string]$Color, [int]$Width) {
    foreach ($l in Split-RqmText $Text ([Math]::Max(10, [Math]::Min(70, $Width)))) { [pscustomobject]@{ Text = $l; Color = $Color } }
}

# The right side of the menu: what the item under the cursor is.
function Format-RqmMenuText($View, [int]$Width) {
    $lang = $View.Lang
    $item = @(Get-RqmSectionItems $View)[$View.Cursor]
    $gap = [pscustomobject]@{ Text = ''; Color = 'text' }
    if ($View.Notice) { New-RqmLines (Get-RqmText $View.Notice $lang) 'warn' $Width; $gap }
    New-RqmLines $item.title.$lang 'accent' $Width
    $gap
    if ($item.checks) {
        $bad = @(Get-RqmAtlasChecks $View.System | Where-Object { -not $_.Ok })
        if (-not $bad) { New-RqmLines (Get-RqmText 'atlas.ok' $lang) 'good' $Width }
        foreach ($c in $bad) { New-RqmLines (Get-RqmText $c.Key $lang) 'bad' $Width }
        $gap
    }
    New-RqmLines $item.desc.$lang 'text' $Width
    if ($item.after -in 'signout', 'reboot') { $gap; New-RqmLines (Get-RqmText "menu.$($item.after)" $lang) 'muted' $Width }
    if ($View.Selection[$item.id]) { return }
    if (Test-RqmApp $item) { if (Test-RqmInstalled $item $View.Installed) { $gap; New-RqmLines (Get-RqmText 'menu.stays' $lang) 'muted' $Width } }
    elseif ($item.type -ne 'open' -and $View.Applied.ContainsKey($item.id)) { $gap; New-RqmLines (Get-RqmText $(if ($item.type -eq 'windhawk') { 'menu.modoff' } else { 'menu.undo' }) $lang) 'warn' $Width }
}

function Format-RqmMenu($View, [int]$Width, [int]$Height) {
    $lang = $View.Lang
    $items = @(Get-RqmSectionItems $View)
    $depth = @{}
    $rows = foreach ($i in $items) {
        $on = $View.Selection[$i.id]
        $app = Test-RqmApp $i
        $ready = if ($app) { Test-RqmInstalled $i $View.Installed } else { $View.Applied.ContainsKey($i.id) }
        $note =
            if (-not $ready) { if ($i.vendor -and $i.vendor -in $View.System.Vendors) { 'menu.device' } }
            elseif ($i.type -eq 'open') { 'menu.opened' }
            elseif ($app) { if ($i.data.save) { 'menu.saved' } else { 'menu.installed' } }
            elseif ($on) { 'menu.applied' } else { 'menu.back' }
        $note = if ($note) { Get-RqmText $note $lang } else { '' }
        $depth[$i.id] = if ($i.parent) { $depth[$i.parent] + 1 } else { 0 }
        $count = if ($View.Open[$i.id]) { 0 } else { @($View.Items | Where-Object parent -eq $i.id).Count }
        $inside = if ($count) { " $($RqmGlyph.dot) $((Get-RqmText 'menu.inside' $lang) -f $count)" } else { '' }
        $indent = '    ' * $depth[$i.id]
        $color = if ($on) { 'accent' } else { 'muted' }
        $mark = if ($on) { $RqmGlyph.box } else { ' ' }
        [pscustomobject]@{ Mark = "$indent[$mark] "; Text = "$($i.title.$lang)$inside"; Note = $note; Color = $color }
    }
    $rest = $Width - [Math]::Min(48, [int][Math]::Floor($Width * 0.52)) - 3
    $right = @(Format-RqmMenuText $View $rest)
    Format-RqmColumns @($rows) $View.Cursor $right $Width $Height
}

function Format-RqmSummary($View, [int]$Width) {
    $lang = $View.Lang
    Add-RqmColor (Format-RqmCell (Get-RqmText 'sum.title' $lang) $Width) 'accent'
    ''
    foreach ($action in 'install', 'apply', 'undo') {
        $steps = @($View.Plan | Where-Object Action -eq $action)
        if (-not $steps) { continue }
        Format-RqmCell "$(Get-RqmText "sum.$action" $lang): $($steps.Count)" $Width
        foreach ($l in Split-RqmText (($steps | ForEach-Object { $_.Item.title.$lang }) -join ', ') ($Width - 2)) { Add-RqmColor (Format-RqmCell "  $l" $Width) 'muted' }
        ''
    }
    if ('install' -in $View.Plan.Action) { Add-RqmColor (Format-RqmCell (Get-RqmText 'sum.license' $lang) $Width) 'muted' }
    if ($View.NoWinget) { foreach ($l in Split-RqmText (Get-RqmText 'menu.nowinget' $lang) $Width) { Add-RqmColor (Format-RqmCell $l $Width) 'warn' } }
    $after = @($View.Plan | ForEach-Object { $_.Item.after })
    foreach ($a in 'explorer', 'signout', 'reboot', 'edition') {
        if ($a -in $after) { foreach ($l in Split-RqmText (Get-RqmText "sum.$a" $lang) $Width) { Add-RqmColor (Format-RqmCell $l $Width) 'warn' } }
    }
}

function Format-RqmProgress($View, [int]$Width, [int]$Height) {
    $lang = $View.Lang
    $live = @(Format-RqmLive $View $Width)
    $live
    $room = $Height - $live.Count
    $first = [Math]::Max(0, [Math]::Min($View.Step - [int][Math]::Floor($room / 2), $View.Plan.Count - $room))
    for ($n = $first; $n -lt $View.Plan.Count -and $n -lt $first + $room; $n++) {
        $title = Format-RqmCell $View.Plan[$n].Item.title.$lang 40
        if ($n -lt $View.Results.Count) {
            $r = $View.Results[$n]
            $time = if ($r.Seconds -ge 1) { '   ' + (Add-RqmColor (Format-RqmTime $r.Seconds) 'muted') } else { '' }
            "  $title $(Format-RqmStatus $r.Status $lang)$time"
        }
        elseif ($n -eq $View.Step) { Add-RqmColor "$($RqmGlyph.pointer) $title" 'accent' }
        else { '  ' + (Add-RqmColor $title 'muted') }
    }
}

function Format-RqmResult($View, [int]$Width, [int]$Height) {
    $lang = $View.Lang
    $counts = foreach ($s in 'done', 'skipped', 'error') {
        $n = @($View.Results | Where-Object Status -eq $s).Count
        if ($n) { "$(Get-RqmText "res.$s" $lang): $n" }
    }
    $done = @($View.Results | Where-Object Status -eq 'done')
    $note = if ('edition' -in $done.After) { 'res.edition' } elseif ('reboot' -in $done.After) { 'sum.reboot' } elseif ('signout' -in $done.After) { 'sum.signout' }
    $head = @(
        Add-RqmColor (Format-RqmCell "$(Get-RqmText 'res.title' $lang) $($RqmGlyph.dot) $(Format-RqmTime ($View.Now - $View.RunStart))" $Width) 'accent'
        Format-RqmCell ($counts -join "  $($RqmGlyph.dot)  ") $Width
        if ($note) { foreach ($l in Split-RqmText (Get-RqmText $note $lang) $Width) { Add-RqmColor (Format-RqmCell $l $Width) 'warn' } }
        ''
    )
    $rows = foreach ($r in $View.Results) {
        [pscustomobject]@{ Mark = ''; Text = ($View.Items | Where-Object id -eq $r.Id).title.$lang; Note = Get-RqmText "res.one.$($r.Status)" $lang; Color = $RqmStatusColor[$r.Status] }
    }
    $rest = $Width - [Math]::Min(48, [int][Math]::Floor($Width * 0.52)) - 3
    $gap = [pscustomobject]@{ Text = ''; Color = 'text' }
    $r = $View.Results[$View.Cursor]
    $right = @(
        if ($r.Message) { New-RqmLines (Get-RqmText $r.Message $lang) 'text' $rest; $gap }
        if ($r.Detail) { New-RqmLines $r.Detail 'muted' $rest; $gap }
        New-RqmLines "$(Get-RqmText 'res.log' $lang): $($View.LogPath)" 'muted' $rest
    )
    $head
    Format-RqmColumns @($rows) $View.Cursor $right $Width ($Height - $head.Count)
}

function Format-RqmPcLine($View, [int]$Width) {
    $s = $View.System
    $edition = @{ Professional = 'Pro'; Core = 'Home' }[$s.Edition]
    if (-not $edition) { $edition = $s.Edition }
    $pc = @("Windows 11 $edition", $s.Build)
    if ($s.IsAtlas) { $pc += 'AtlasOS' }
    if ($s.HasNvidia) { $pc += 'NVIDIA' }
    if ($View.Scanning) { $pc += "$(Get-RqmSpinner $View.Tick) $(Get-RqmText 'menu.scanning' $View.Lang)" }
    Add-RqmColor (Format-RqmCell ($pc -join " $($RqmGlyph.dot) ") $Width) 'muted'
}

function Format-RqmFrame($View) {
    $script:RqmUseColor = $View.Color
    $w = $View.Width
    $h = $View.Height
    $lang = $View.Lang
    $g = $RqmGlyph
    $e = [char]27
    $open = if ($View.Color) { "$e[48;2;$($RqmPalette.back)m$e[38;2;$($RqmPalette.text)m" } else { '' }

    if ($w -lt $RqmMinWidth -or $h -lt $RqmMinHeight) {
        for ($n = 0; $n -lt $h; $n++) {
            $text = if ($n -eq [int][Math]::Floor(($h - 1) / 2)) { Get-RqmText 'small.window' $lang } else { '' }
            $open + (Format-RqmCell $text $w)
        }
        return
    }

    $inner = $w - 4
    $side = Add-RqmColor $g.v 'border'
    $tabs = ''
    $under = $g.h * ($w - 2)
    foreach ($id in Get-RqmSections $View) {
        $name = Get-RqmText "section.$id" $lang
        if ($id -eq $View.Section -and $View.Screen -eq 'menu') {
            $at = 1 + (Get-RqmVisibleLength $tabs)
            $left = $under.Substring(0, $at)
            $right = $under.Substring($at + $name.Length)
            $tabs += Add-RqmColor $name 'accent'
            $under = (Add-RqmColor $left 'border') + (Add-RqmColor ($g.thick * $name.Length) 'accent') + (Add-RqmColor $right 'border')
        }
        else { $tabs += Add-RqmColor $name 'muted' }
        $tabs += '    '
    }

    $body = $h - 7
    $lines = @(switch ($View.Screen) {
            'menu' { Format-RqmMenu $View $inner $body }
            'summary' { Format-RqmSummary $View $inner }
            'checking' { Format-RqmLive $View $inner }
            'progress' { Format-RqmProgress $View $inner $body }
            'result' { Format-RqmResult $View $inner $body }
        })
    $keys = switch ($View.Screen) {
        'menu' { 'key.section', 'key.move', 'key.toggle', 'key.open', 'key.start', 'key.lang', 'key.quit' }
        'summary' { 'key.confirm', 'key.back' }
        'checking' { 'key.wait' }
        'progress' { 'key.stop' }
        'result' { 'key.move'; if ('error' -in $View.Results.Status) { 'key.retry' }; 'key.menu'; 'key.quit' }
    }
    $keys = ($keys | ForEach-Object { Get-RqmText $_ $lang }) -join '   '

    $title = Format-RqmTitle $View
    $version = " $RqmVersion "
    $open + (Add-RqmColor "$($g.tl)$($g.h)" 'border') + $title +
        (Add-RqmColor ($g.h * ($w - 4 - (Get-RqmVisibleLength $title) - $version.Length) + $version + "$($g.h)$($g.tr)") 'border')
    "$open$side $(Format-RqmPcLine $View $inner) $side"
    "$open$side $tabs$(' ' * ($inner - (Get-RqmVisibleLength $tabs))) $side"
    $open + (Add-RqmColor $g.ml 'border') + (Add-RqmColor $under 'border') + (Add-RqmColor $g.mr 'border')
    for ($n = 0; $n -lt $body; $n++) {
        $line = if ($n -lt $lines.Count) { $lines[$n] } else { '' }
        "$open$side $line$(' ' * ($inner - (Get-RqmVisibleLength $line))) $side"
    }
    $open + (Add-RqmColor ($g.ml + $g.h * ($w - 2) + $g.mr) 'border')
    "$open$side $(Add-RqmColor (Format-RqmCell $keys $inner) 'muted') $side"
    $open + (Add-RqmColor ($g.bl + $g.h * ($w - 2) + $g.br) 'border')
}
