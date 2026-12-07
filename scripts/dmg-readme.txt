Ditto — a little Claude Code companion that lives around your Mac's notch
========================================================================

INSTALL
1. Drag Ditto onto the Applications folder in this window.
2. Open your Applications folder, RIGHT-click (or Control-click) Ditto and choose "Open",
   then "Open" again. This is needed once: the app isn't signed with an Apple developer
   certificate, so macOS asks before the first launch.
   - If macOS only offers "Done" / "Move to Bin": open System Settings → Privacy & Security,
     scroll down and click "Open Anyway" next to Ditto.
   - If it says the app "is damaged", run this once in Terminal, then open it again:
       xattr -dr com.apple.quarantine /Applications/Ditto.app

WHAT YOU NEED
- macOS 14 or later. Best on a MacBook with a notch (it also works without one).
- Claude Code installed and signed in (the `claude` command, or the Claude desktop app's
  Code tab). Ditto shows your 5-hour usage and what your Claude Code sessions are doing.

FIRST LAUNCH
- The pill appears around the notch. Click it for stats, history and Settings (gear icon):
  pick a mascot (Clawd, Clippy, HAL 9000, WALL-E, R2-D2, Pac-Man, Marvin, soot sprites),
  sounds, launch at login, which side the mascot sits on.
- If macOS asks whether Ditto may use "Claude Code-credentials" in your keychain, choose
  "Always Allow": that's how it reads your usage with Claude Code's sign-in. Nothing else
  leaves your Mac — sessions are read from Claude Code's local files.
- Click the mascot to poke it (careful: it has a temper).

UNINSTALL
Quit it (click the pill, then "Quit" at the bottom right of the panel), then move /Applications/Ditto.app to the Bin.

Made for fun, for personal use. The pop-culture mascots are fan homages to characters owned by
their creators.
