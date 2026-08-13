# session-handoff-close.ps1
# A "lay in wait" self-close for the OLD terminal window after a fresh
# Claude Code session takes over.
#
# Copyright (c) 2026 Tyson K. Kreger. All rights reserved.
# Released under the MIT License with attribution. See LICENSE.
#
# WHAT IT DOES
#   When you hand off from a long-running Claude Code session to a fresh one,
#   the old window tends to hang around. Run this at the moment you spawn the
#   new session and it will:
#     1. wait, doing nothing, until a NEW session is genuinely up,
#     2. show a countdown dialog explaining what is about to happen,
#     3. close the OLD window, unless you tell it not to.
#
#   It never closes anything on its own authority. If a new session never
#   appears, it waits forever and closes nothing, so you cannot be left with
#   no window at all.
#
# USAGE
#   powershell -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden `
#       -File session-handoff-close.ps1 -SelfPid <old claude pid> [-Seconds 120]
#
#   -SelfPid   the process id of the OLD claude.exe (the one to close)
#   -Seconds   countdown length before the old window closes (default 120)
#   -ProcessName  which process to watch for (default "claude")

param(
    [int]$SelfPid = 0,
    [string]$SelfStart = '',
    [int]$Seconds = 120,
    [int]$PollSeconds = 5,
    [string]$ProcessName = 'claude'
)

$ErrorActionPreference = 'SilentlyContinue'

if ($SelfPid -le 0) { Write-Host 'handoff-close: no -SelfPid given, refusing to arm'; exit 1 }

$selfProc = Get-Process -Id $SelfPid -ErrorAction SilentlyContinue
if (-not $selfProc) { Write-Host "handoff-close: pid $SelfPid is not running, nothing to guard"; exit 0 }
if (-not $SelfStart) { $SelfStart = $selfProc.StartTime.ToString('o') }
$selfStartDt = [DateTime]::Parse($SelfStart)

# One watcher per pid.
$lock = Join-Path $env:USERPROFILE ".session-handoff-armed-$SelfPid.lock"
if (Test-Path $lock) { Write-Host "handoff-close: already armed for pid $SelfPid"; exit 0 }
Set-Content -Path $lock -Value (Get-Date).ToString('o') -Encoding ASCII
function Remove-Lock { Remove-Item $lock -Force -ErrorAction SilentlyContinue }

# ---------------------------------------------------------------------------
# THE GO SIGNAL: a different session process, started after us, still alive.
#
# Newer Claude Code builds may or may not write ~/.claude/sessions/<pid>.json.
# When that file exists and carries a bridgeSessionId, it is the strongest
# possible confirmation that the new session is really up, so we take it after
# a short settle. When it is absent we fall back to elapsed time on a live,
# newer process. A signal you cannot read must degrade to a weaker signal,
# never to silence.
#
# The no-file settle is deliberately much longer: without the bridge
# confirmation, time is the only evidence the new session booted rather than
# crashing on startup, and closing the old window on a session that died would
# be worse than leaving a window open.
# ---------------------------------------------------------------------------
function Test-FreshSession {
    $sessDir = Join-Path $env:USERPROFILE '.claude\sessions'
    $SETTLE_WITH_FILE = 8
    $SETTLE_NO_FILE   = 75
    $fallback = 0
    foreach ($c in (Get-Process $ProcessName -ErrorAction SilentlyContinue)) {
        if ($c.Id -eq $SelfPid) { continue }
        if ($c.StartTime -le $selfStartDt) { continue }
        $age = ((Get-Date) - $c.StartTime).TotalSeconds
        $sf = Join-Path $sessDir ("{0}.json" -f $c.Id)
        if (Test-Path $sf) {
            if ($age -lt $SETTLE_WITH_FILE) { continue }
            try {
                $j = Get-Content $sf -Raw | ConvertFrom-Json
                if ($j.bridgeSessionId -and $j.bridgeSessionId.ToString().Trim().Length -gt 0) {
                    return $c.Id
                }
            } catch { }
            continue
        }
        if ($age -ge $SETTLE_NO_FILE -and $fallback -eq 0) { $fallback = $c.Id }
    }
    return $fallback
}

# ---------------------------------------------------------------------------
# Close the old session cooperatively.
#
# Do NOT force-kill the shell host. A -Force kill severs Windows Terminal's pty
# connection abnormally and WT, under its closeOnExit=automatic default, KEEPS
# the tab showing "[process exited with code 4294967295]". That dead corpse tab
# then has to be closed by hand, which defeats the whole point.
#
# Instead stop the session process and let the shell exit on its own. For that
# to close the tab you want BOTH of these on the launcher side:
#   1. launch with `cmd /c` (not /k), so the shell exits when the session does
#   2. Windows Terminal settings: profiles.defaults closeOnExit = always
# ---------------------------------------------------------------------------
function Close-OldSession([int]$targetPid) {
    $cp  = Get-CimInstance Win32_Process -Filter "ProcessId = $targetPid" -ErrorAction SilentlyContinue
    $par = $null
    if ($cp) { $par = Get-CimInstance Win32_Process -Filter ("ProcessId = " + $cp.ParentProcessId) -ErrorAction SilentlyContinue }

    Stop-Process -Id $targetPid -ErrorAction SilentlyContinue
    Start-Sleep -Milliseconds 1500
    if (Get-Process -Id $targetPid -ErrorAction SilentlyContinue) {
        Stop-Process -Id $targetPid -Force -ErrorAction SilentlyContinue
        Start-Sleep -Milliseconds 800
    }

    # Legacy `cmd /k` launches leave the shell open after the session dies.
    # Close those so the tab does not linger. A `cmd /c` launch never gets here.
    if ($par) {
        $hostStill = Get-Process -Id $par.ProcessId -ErrorAction SilentlyContinue
        if ($hostStill -and ($par.Name -eq 'cmd.exe' -or $par.Name -eq 'powershell.exe' -or $par.Name -eq 'pwsh.exe')) {
            Stop-Process -Id $par.ProcessId -Force -ErrorAction SilentlyContinue
        }
    }
}

# --- Lay in wait for the go signal ---
$freshPid = 0
while ($true) {
    if (-not (Get-Process -Id $SelfPid -ErrorAction SilentlyContinue)) { Remove-Lock; exit 0 }
    $freshPid = Test-FreshSession
    if ($freshPid -gt 0) { break }
    Start-Sleep -Seconds $PollSeconds
}

# --- The countdown dialog ---
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing

$skull = @'
@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@
@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@
@@@@@@@@@@@@@@@@@@@#@@@@@@@@@@@@@@@@@@
@@@@@@@@@@@@@@          -@@@@@@@@@@@@@
@@@@@@@@@@@@              #@@@@@@@@@@@
@@@@@@@@@@@-               @@@@@@@@@@@
@@@@@@@@@@@.               @@@@@@@@@@@
@@@@@@@@@@@-   ..    ..    @@@@@@@@@@@
@@@@@@@@@@@@ -@@@@  @@@@@ -@@@@@@@@@@@
@@@@@@@@@@@@@ %@@: : +@@: @@@@@@@@@@@@
@@@@@@@@@@@@@     @@*     @@@@@@@@@@@@
@@@@@@@@@@. @@@@      :@@@= @@@@@@@@@@
@@@@@@@@@@   @@@#    :@@@=   @@@@@@@@@
@@@@@@@@@      -@@@@@@@.      @@@@@@@@
@@@@@@@@@@@@@@@-      .%@@@@@@@@@@@@@@
@@@@@@@@@@@@@@@.  :*   +@@@@@@@@@@@@@@
@@@@@@@@@      @@@@@@@@-      @@@@@@@@
@@@@@@@@@@   @@@@@@@@@@@@%  .@@@@@@@@@
@@@@@@@@@@+=@@@@@@@@@@@@@@@-@@@@@@@@@@
@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@
@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@
'@

$form               = New-Object System.Windows.Forms.Form
$form.Text          = "session handoff - old window closing"
$form.Size          = New-Object System.Drawing.Size(560, 753)
$form.StartPosition = 'CenterScreen'
$form.TopMost       = $true
$form.BackColor     = [System.Drawing.Color]::FromArgb(18, 18, 22)
$form.ForeColor     = [System.Drawing.Color]::Gainsboro
$form.FormBorderStyle = 'FixedDialog'
$form.MaximizeBox   = $false
$form.MinimizeBox   = $false

$title           = New-Object System.Windows.Forms.Label
$title.Text      = "Handing off to a fresh session"
$title.Font      = New-Object System.Drawing.Font('Segoe UI', 14, [System.Drawing.FontStyle]::Bold)
$title.ForeColor = [System.Drawing.Color]::FromArgb(0, 204, 255)
$title.TextAlign = 'MiddleCenter'
$title.Location  = New-Object System.Drawing.Point(0, 14)
$title.Size      = New-Object System.Drawing.Size(544, 32)
$form.Controls.Add($title)

$blurb           = New-Object System.Windows.Forms.Label
$blurb.Text      = "A new session window is up and running. This old one is finished," + [Environment]::NewLine +
                   "so it will shut itself down and leave the new window in charge." + [Environment]::NewLine +
                   "Nothing is lost. Keep it open if you still need to read it."
$blurb.Font      = New-Object System.Drawing.Font('Segoe UI', 10)
$blurb.ForeColor = [System.Drawing.Color]::FromArgb(238, 238, 242)
$blurb.TextAlign = 'MiddleCenter'
$blurb.Location  = New-Object System.Drawing.Point(0, 48)
$blurb.Size      = New-Object System.Drawing.Size(544, 62)
$form.Controls.Add($blurb)

$made            = New-Object System.Windows.Forms.Label
$made.Text       = "session-handoff  -  created 260727  -  auto-fire tip below"
$made.Font       = New-Object System.Drawing.Font('Segoe UI', 9)
$made.ForeColor  = [System.Drawing.Color]::FromArgb(190, 190, 200)
$made.TextAlign  = 'MiddleCenter'
$made.Location   = New-Object System.Drawing.Point(0, 112)
$made.Size       = New-Object System.Drawing.Size(544, 22)
$form.Controls.Add($made)

$skullBox           = New-Object System.Windows.Forms.Label
$skullBox.Text      = $skull
$skullBox.Font      = New-Object System.Drawing.Font('Consolas', 9, [System.Drawing.FontStyle]::Bold)
$skullBox.ForeColor = [System.Drawing.Color]::FromArgb(235, 235, 240)
$skullBox.TextAlign = 'MiddleCenter'
$skullBox.Location  = New-Object System.Drawing.Point(0, 138)
$skullBox.Size      = New-Object System.Drawing.Size(544, 300)
$form.Controls.Add($skullBox)

$msg           = New-Object System.Windows.Forms.Label
$msg.Text      = "This original session window closes in"
$msg.Font      = New-Object System.Drawing.Font('Segoe UI', 12, [System.Drawing.FontStyle]::Bold)
$msg.ForeColor = [System.Drawing.Color]::FromArgb(255, 120, 120)
$msg.TextAlign = 'MiddleCenter'
$msg.Location  = New-Object System.Drawing.Point(0, 444)
$msg.Size      = New-Object System.Drawing.Size(544, 28)
$form.Controls.Add($msg)

$counter           = New-Object System.Windows.Forms.Label
$counter.Font      = New-Object System.Drawing.Font('Consolas', 30, [System.Drawing.FontStyle]::Bold)
$counter.ForeColor = [System.Drawing.Color]::White
$counter.TextAlign = 'MiddleCenter'
$counter.Location  = New-Object System.Drawing.Point(0, 472)
$counter.Size      = New-Object System.Drawing.Size(544, 52)
$form.Controls.Add($counter)

$copy           = New-Object System.Windows.Forms.Label
$copy.Text      = "Copyright (c) 2026 Tyson K. Kreger. All rights reserved." + [Environment]::NewLine +
                  "MIT licensed with attribution"
$copy.Font      = New-Object System.Drawing.Font('Segoe UI', 8)
$copy.ForeColor = [System.Drawing.Color]::FromArgb(130, 130, 140)
$copy.TextAlign = 'MiddleCenter'
$copy.Location  = New-Object System.Drawing.Point(0, 528)
$copy.Size      = New-Object System.Drawing.Size(544, 36)
$form.Controls.Add($copy)

$tip           = New-Object System.Windows.Forms.Label
$tip.Text      = "Tip: tell your Claude to auto-run this at a context percentage you pick."
$tip.Font      = New-Object System.Drawing.Font('Segoe UI', 9)
$tip.ForeColor = [System.Drawing.Color]::FromArgb(190, 190, 200)
$tip.TextAlign = 'MiddleCenter'
$tip.Location  = New-Object System.Drawing.Point(0, 564)
$tip.Size      = New-Object System.Drawing.Size(544, 22)
$form.Controls.Add($tip)

$keep              = New-Object System.Windows.Forms.Button
$keep.Text         = "Keep the OLD window open"
$keep.Font         = New-Object System.Drawing.Font('Segoe UI', 11, [System.Drawing.FontStyle]::Bold)
$keep.Size         = New-Object System.Drawing.Size(320, 46)
$keep.Location     = New-Object System.Drawing.Point(112, 596)
$keep.BackColor    = [System.Drawing.Color]::FromArgb(40, 90, 50)
$keep.ForeColor    = [System.Drawing.Color]::White
$keep.FlatStyle    = 'Flat'
$form.Controls.Add($keep)

$killNow           = New-Object System.Windows.Forms.Button
$killNow.Text      = "Close the OLD window NOW"
$killNow.Font      = New-Object System.Drawing.Font('Segoe UI', 11, [System.Drawing.FontStyle]::Bold)
$killNow.Size      = New-Object System.Drawing.Size(320, 46)
$killNow.Location  = New-Object System.Drawing.Point(112, 652)
$killNow.BackColor = [System.Drawing.Color]::FromArgb(150, 40, 40)
$killNow.ForeColor = [System.Drawing.Color]::White
$killNow.FlatStyle = 'Flat'
$form.Controls.Add($killNow)

$script:remaining = $Seconds
$script:aborted   = $false
# THE FLAG IS $script:killNowClicked, NOT $script:killNow, AND THAT MATTERS.
# This script has no enclosing function, so script scope IS local scope here.
# Naming the flag $script:killNow would OVERWRITE the Button object created
# above with a Boolean, and the next line's $killNow.Add_Click(...) would fail
# with "[System.Boolean] does not contain a method named 'Add_Click'". The
# handler would never attach and the button would be silently inert: it draws,
# it depresses, and nothing happens. That exact bug shipped in the original and
# went unnoticed through 15 runs, because every log line still looked healthy.
$script:killNowClicked = $false

$keep.Add_Click({ $script:aborted = $true; $form.Close() })
$killNow.Add_Click({ $script:killNowClicked = $true; $timer.Stop(); $form.Close() })

$timer          = New-Object System.Windows.Forms.Timer
$timer.Interval = 1000
$timer.Add_Tick({
    $script:remaining--
    $mm = [int][Math]::Floor($script:remaining / 60)
    $ss = $script:remaining % 60
    $counter.Text = "{0}:{1:D2}" -f $mm, $ss
    if ($script:remaining -le 10) { $counter.ForeColor = [System.Drawing.Color]::FromArgb(255, 80, 80) }
    if ($script:remaining -le 0) { $timer.Stop(); $form.Close() }
})

$mm0 = [int][Math]::Floor($script:remaining / 60)
$ss0 = $script:remaining % 60
$counter.Text = "{0}:{1:D2}" -f $mm0, $ss0

$timer.Start()
[System.Windows.Forms.Application]::Run($form)
$timer.Stop()

if ($script:aborted) {
    Remove-Lock
    # Re-arm so a later handoff still triggers a close.
    Start-Process -FilePath 'powershell.exe' -ArgumentList @(
        '-NoProfile','-ExecutionPolicy','Bypass','-WindowStyle','Hidden',
        '-File', $MyInvocation.MyCommand.Path,
        '-SelfPid', $SelfPid, '-SelfStart', $SelfStart, '-Seconds', $Seconds
    ) | Out-Null
    exit 0
}

Remove-Lock
if (Get-Process -Id $SelfPid -ErrorAction SilentlyContinue) { Close-OldSession $SelfPid }
exit 0
