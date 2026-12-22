function Set-RqmViewPlan($View, [object[]]$Plan) {
    if (-not $Plan) { $View.Notice = 'menu.nothing'; return }
    $View.Plan = $Plan
    $View.Screen = 'summary'
}

function Get-RqmRetryPlan([object[]]$Plan, [object[]]$Results) {
    $again = @($Results | Where-Object Status -ne 'done' | ForEach-Object { $_.Id })
    $Plan | Where-Object { $_.Item.id -in $again }
}

function Test-RqmNeedsExplorer([object[]]$Results) {
    [bool]@($Results | Where-Object { $_.Status -eq 'done' -and $_.After -eq 'explorer' }).Count
}

function Save-RqmChoice($View, $State, [string]$StatePath) {
    foreach ($id in $View.Selection.Keys) { $State.Selection[$id] = $View.Selection[$id] }
    $State.Lang = $View.Lang
    Save-RqmState $State $StatePath
}

# Changes the view and returns what the loop has to do: none, plan, run, retry or quit.
# Looks at the key, not the character, so it works in any keyboard layout.
function Step-RqmApp($View, [ConsoleKeyInfo]$Key) {
    $k = [string]$Key.Key
    $stopKey = $k -eq 'C' -and ($Key.Modifiers -band [ConsoleModifiers]::Control)
    if ($View.Screen -eq 'progress') {
        if ($View.Stop -ne 'yes') { $View.Stop = if (-not $stopKey) { $null } elseif ($View.Stop -eq 'ask') { 'yes' } else { 'ask' } }
        return 'none'
    }
    if ($stopKey) { return 'quit' }
    $View.Notice = $null
    if ($k -eq 'L') { $View.Lang = if ($View.Lang -eq 'ru') { 'en' } else { 'ru' }; return 'none' }

    if ($View.Screen -eq 'summary') {
        if ($k -eq 'Enter') { return 'run' }
        if ($k -eq 'Escape') { $View.Screen = 'menu' }
        return 'none'
    }

    $items = @(if ($View.Screen -eq 'menu') { Get-RqmSectionItems $View } else { $View.Results })
    switch ($k) {
        'UpArrow' { $View.Cursor = ($View.Cursor + $items.Count - 1) % $items.Count }
        'DownArrow' { $View.Cursor = ($View.Cursor + 1) % $items.Count }
        'Home' { $View.Cursor = 0 }
        'End' { $View.Cursor = $items.Count - 1 }
        'Escape' { return 'quit' }
    }
    if ($View.Screen -eq 'result') {
        if ($k -eq 'R' -and 'error' -in $View.Results.Status) { return 'retry' }
        if ($k -eq 'Enter') { $View.Screen = 'menu'; $View.Cursor = 0 }
        return 'none'
    }

    switch ($k) {
        { $_ -in 'LeftArrow', 'RightArrow' } {
            $sections = @(Get-RqmSections $View)
            $move = if ($k -eq 'RightArrow') { 1 } else { $sections.Count - 1 }
            $View.Section = $sections[($sections.IndexOf($View.Section) + $move) % $sections.Count]
            $View.Cursor = 0
        }
        'Spacebar' {
            $id = $items[$View.Cursor].id
            Set-RqmSelection $View.Selection $View.Items $id (-not $View.Selection[$id])
        }
        'S' { return 'plan' }
    }
    'none'
}

function Show-RqmFrame($View) {
    $lines = @(Format-RqmFrame $View)
    if ($Host.UI.SupportsVirtualTerminal) {
        $e = [char]27
        $n = 0
        [Console]::Write((($lines | ForEach-Object { $n++; "$e[$n;1H$_" }) -join '') + "$e[0m")
        return
    }
    # shortcut: the old console scrolls when its last cell is filled, so the bottom line is left out there.
    for ($n = 0; $n -lt $lines.Count - 1; $n++) { [Console]::SetCursorPosition(0, $n); [Console]::Write($lines[$n]) }
}

function Test-RqmKey { [Console]::KeyAvailable }
function Read-RqmKey { [Console]::ReadKey($true) }

# Keys pressed while the menu was busy must not confirm a screen nobody has seen yet.
function Clear-RqmKeys { while (Test-RqmKey) { [void](Read-RqmKey) } }

# Reads waiting keys and the window size. Returns the last action other than 'none'.
function Read-RqmInput($View) {
    $action = 'none'
    $dirty = $false
    if ([Console]::WindowWidth -ne $View.Width -or [Console]::WindowHeight -ne $View.Height) {
        $View.Width = [Console]::WindowWidth
        $View.Height = [Console]::WindowHeight
        [Console]::Clear()
        $dirty = $true
    }
    while ($action -eq 'none' -and (Test-RqmKey)) {
        $action = Step-RqmApp $View (Read-RqmKey)
        $dirty = $true
    }
    if ($dirty) { Show-RqmFrame $View }
    $action
}

# In the classic console a click starts a text selection, and that freezes the program until a key is pressed.
function Get-RqmConsoleMode([int]$Mode) { ($Mode -band -bnot 0x40) -bor 0x80 }

# .NET already has these calls inside. Declaring them again would need a compiler run at every start.
function Read-RqmConsoleMode {
    try {
        $native = [object].Assembly.GetType('Microsoft.Win32.Win32Native')
        $flags = [Reflection.BindingFlags]'NonPublic, Static'
        $call = @($native.GetMethod('GetStdHandle', $flags).Invoke($null, @(-10)), 0)
        if ($native.GetMethod('GetConsoleMode', $flags).Invoke($null, $call)) { $call[1] } else { 0 }
    }
    catch { Write-RqmLog "console: $_"; 0 }
}

function Set-RqmConsoleMode([int]$Mode) {
    if (-not $Mode) { return }
    try {
        $native = [object].Assembly.GetType('Microsoft.Win32.Win32Native')
        $flags = [Reflection.BindingFlags]'NonPublic, Static'
        $in = $native.GetMethod('GetStdHandle', $flags).Invoke($null, @(-10))
        [void]$native.GetMethod('SetConsoleMode', $flags).Invoke($null, @($in, $Mode))
    }
    catch { Write-RqmLog "console: $_" }
}

function Restart-RqmExplorer {
    $session = (Get-Process -Id $PID).SessionId
    Get-Process explorer -ErrorAction SilentlyContinue | Where-Object SessionId -eq $session | Stop-Process -Force
    # Windows starts it again without admin rights. Starting it from here is only a fallback.
    for ($n = 0; $n -lt 50; $n++) {
        Start-Sleep -Milliseconds 100
        if (Get-Process explorer -ErrorAction SilentlyContinue | Where-Object SessionId -eq $session) { return }
    }
    Start-Process explorer.exe
}

function Invoke-RqmRun($View, $State, [string]$StatePath, [object[]]$Plan) {
    $View.Plan = $Plan
    $View.Results = @()
    $View.Step = 0
    $View.Stop = $null
    $View.Screen = 'progress'
    # Invoke-RqmWinget calls this while it waits.
    $RqmTick = {
        $View.Tick++
        [void](Read-RqmInput $View)
        if ($View.Tick % 4 -eq 0) { Show-RqmFrame $View }
    }
    $results = @(Invoke-RqmPlan $Plan $State $StatePath {
            param($Index, $Results)
            $View.Step = $Index
            $View.Results = @($Results)
            [void](Read-RqmInput $View)
            Show-RqmFrame $View
            if ($View.Stop -eq 'yes') { 'stop' }
        })
    if (Test-RqmNeedsExplorer $results) { Restart-RqmExplorer }
    $View.Results = $results
    $View.Cursor = [Math]::Max(0, @($results.Status).IndexOf('error'))
    $View.Screen = 'result'
    Clear-RqmKeys
}

# From the menu to the summary: checks winget and what is installed, then builds the plan.
function Invoke-RqmPrepare($View, $State, $Scan) {
    $View.Notice = 'menu.checking'
    Show-RqmFrame $View
    $wantsApps = @($View.Items | Where-Object { $_.type -eq 'winget' -and $View.Selection[$_.id] }).Count
    $View.NoWinget = [bool]($wantsApps -and -not (Initialize-RqmWinget))
    if (-not $Scan) { $Scan = Start-RqmScan }
    if ($Scan) {
        # Without an answer in a minute nothing counts as installed. winget itself then skips what is there.
        [void]$Scan.Process.WaitForExit(60000)
        $View.Installed = @(Read-RqmScan $Scan)
    }
    $View.Notice = $null
    $items = @($View.Items | Where-Object { -not $View.NoWinget -or $_.type -ne 'winget' })
    Set-RqmViewPlan $View @(New-RqmPlan $items $View.Selection $State $View.Installed)
    if ($View.NoWinget -and $View.Screen -eq 'menu') { $View.Notice = 'menu.nowinget' }
    Clear-RqmKeys
}

function Start-RqmApp($State, [string]$StatePath) {
    $system = Get-RqmSystemInfo
    $items = @(Select-RqmVisible @(Get-RqmCatalog $RqmCatalogJson) $system)
    $lang = if ($State.Lang -in 'ru', 'en') { $State.Lang } else { Get-RqmDefaultLanguage (Get-UICulture).Name }
    $vt = $Host.UI.SupportsVirtualTerminal
    $view = New-RqmView $items $system (New-RqmSelection $items $system $State.Selection) $lang ([Console]::WindowWidth) ([Console]::WindowHeight) ($vt -and -not $env:NO_COLOR)
    $view.Applied = $State.Applied
    $view.LogPath = $RqmLogPath
    $view.Notice = $State.Warning

    $e = [char]27
    $before = [Console]::OutputEncoding
    $mode = Read-RqmConsoleMode
    $scan = $null
    try {
        [Console]::OutputEncoding = New-Object Text.UTF8Encoding $false
        [Console]::TreatControlCAsInput = $true
        if ($mode) { Set-RqmConsoleMode (Get-RqmConsoleMode (Read-RqmConsoleMode)) }
        [Console]::CursorVisible = $false
        if ($vt) { [Console]::Write("$e[?1049h") } else { [Console]::Clear() }
        $scan = Start-RqmScan
        Show-RqmFrame $view
        while ($true) {
            if ($scan -and $scan.Process.HasExited) {
                $view.Installed = @(Read-RqmScan $scan)
                $scan = $null
                Show-RqmFrame $view
            }
            $action = Read-RqmInput $view
            switch ($action) {
                'plan' { Invoke-RqmPrepare $view $State $scan; $scan = $null }
                'run' { Save-RqmChoice $view $State $StatePath; Invoke-RqmRun $view $State $StatePath $view.Plan }
                'retry' { Invoke-RqmRun $view $State $StatePath @(Get-RqmRetryPlan $view.Plan $view.Results) }
                'quit' { Save-RqmChoice $view $State $StatePath; return }
            }
            if ($action -in 'run', 'retry') { $scan = Start-RqmScan }
            if ($action -eq 'none') { Start-Sleep -Milliseconds 30 } else { Show-RqmFrame $view }
        }
    }
    finally {
        if ($scan) { Stop-RqmScan $scan }
        if ($vt) { [Console]::Write("$e[0m$e[?1049l") } else { [Console]::Clear() }
        [Console]::CursorVisible = $true
        [Console]::TreatControlCAsInput = $false
        Set-RqmConsoleMode $mode
        [Console]::OutputEncoding = $before
    }
}
