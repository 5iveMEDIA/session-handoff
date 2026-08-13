# session-handoff

Close the old terminal window automatically when you hand off to a fresh
Claude Code session.

Long Claude Code sessions eventually fill up their context. The usual move is to
start a fresh session, and the usual result is that the old window sits there
forever. Do that a few times a day on a few machines and you come back to twenty
dead windows.

This closes the old one for you, safely, and tells you what it is doing first.

## What it looks like

When a fresh session is confirmed up, the old window gets this:

```
            Handing off to a fresh session

   A new session window is up and running. This old one is
   finished, so it will shut itself down and leave the new
   window in charge. Nothing is lost. Keep it open if you
   still need to read it.

                    [ skull art ]

           This original session window closes in
                        1:39

            [ Keep the OLD window open ]
            [ Close the OLD window NOW ]
```

Green keeps the old window. Red closes it immediately instead of waiting out the
countdown. Do nothing and it closes when the timer hits zero.

## Why it is safe

It never closes anything on its own authority.

It waits for proof that a new session is genuinely running: a different session
process, started after this one, still alive. When Claude Code writes
`~/.claude/sessions/<pid>.json` with a `bridgeSessionId`, that is the strongest
confirmation available and it is used after a short settle. When that file is
absent, which is the case on newer builds, it falls back to a much longer
elapsed-time check, because without the bridge confirmation, time is the only
evidence the new session actually booted rather than crashing on startup.

If a new session never appears, it waits forever and closes nothing. You cannot
end up with no window at all.

## Install

Copy `session-handoff-close.ps1` anywhere. Then, at the moment you spawn a new
session, arm it against the OLD session's process id:

```
powershell -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden `
    -File session-handoff-close.ps1 -SelfPid <old claude pid> -Seconds 120
```

Options:

```
-SelfPid       process id of the OLD session to close (required)
-Seconds       countdown length, default 120
-PollSeconds   how often to check for the new session, default 5
-ProcessName   process to watch for, default "claude"
```

## Making the tab actually close

Stopping the session process is only half of it. If your launcher runs
`cmd /k`, the shell stays open after the session exits and the tab lingers. And
if something force-kills the shell from outside, Windows Terminal sees an
abnormal disconnect and keeps the tab showing
`[process exited with code 4294967295]`, which you then have to close by hand.

Two settings fix that, and you want both:

1. Launch with `cmd /c`, not `cmd /k`, so the shell exits when the session does.
2. In Windows Terminal settings, set `profiles.defaults.closeOnExit` to
   `always`.

With those in place the script stops the session, the shell exits on its own,
and the tab closes cleanly.

## Auto-firing it at a context percentage

You do not have to trigger handoffs by hand. Tell your Claude to watch the
session context and run this once it crosses a threshold you choose. There is no
correct number: pick one that matches how you work, or talk it through with your
Claude and settle on one together. Somewhere in the 60 to 80 percent range is a
reasonable place to start experimenting.

## Licence

MIT with an attribution requirement. See `LICENSE`. Keep visible credit to
Tyson K. Kreger in anything you distribute or build on top of.
