# Ditto (formerly Clawdio) — local changes (personal build)

Upstream: https://github.com/NoahSmo/clawdio (commit 9ccd9b8, 2026-09-30, MIT).
Installed build: /Applications/Ditto.app (process "Ditto"). Log: ~/Library/Logs/Clawdio.log.
The Swift package, its target and the debug binary are still called Clawdio (.build/debug/Clawdio); only the app
bundle is Ditto.

## Build
macOS 27 SDK breaks the SwiftUI macros this project uses; build against the 26.5 SDK:

    export SDKROOT=/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk
    ./scripts/build-app.sh && ditto build/Ditto.app /Applications/Ditto.app && touch /Applications/Ditto.app

Do not install the Homebrew cask: it would replace this build with the stock layout.

## What differs from upstream
- Notch layout: mascot in one wing; in the other the limit bars (the turn timer that used to sit under the 5h bar was
  removed on 2026-10-15, see "Codex" below). Fable stays in the expanded panel. Rows kept at 70 pt.
- Several sessions (2026-10-13): the badge shows how many sessions share the headline state; hovering the pill
  shows a card of active sessions, most urgent first (approval › replied › working) with elapsed times.
- Year pass account check: the account (from ~/.claude.json `oauthAccount`) is stored with the pass when it is
  created; a pass for another account, or made before this was tracked, is flagged (panel footer, Settings) and
  not used. Renew from Settings → Year pass.
- Pixel sprites removed (Sprites/, PixelArt, SpriteClip, palette, director, --export-sprites, sprite viewer,
  make-icon/make-social/make-characters scripts). AppIcon.icns is now drawn from the vector Clawd (see App icon).
- Mascot wing 54 pt instead of 78 (2026-10-13, `NotchGeometry.mascotWingWidth`): Clawd sits against the notch, his
  badge on his outer side (mirrored on the left). Window and `collapsedSize` stay symmetric; `MorphShape` draws each
  wing at its own width and slides back to centre for the popup; the hover area is trimmed to match.
- Team plan (2026-10-13): no overall 7-day limit. 7-day rows (weekly/Opus/Sonnet) are dropped in
  `UsageSnapshot.init(rows:)` (Data/UsageModel.swift `hiddenRows`). The Fable bar reads the usage API's `limits`
  list (`weekly_scoped`, `scope.model.display_name` = "Fable"; Data/UsageAPI.swift). Only the usage API reports it:
  while a fallback source is in use the Fable bar shows "–". Debug: `CLAWDIO_DUMP_USAGE=1` prints the raw response.
- Clawd is drawn in vector, not pixels (UI/Avatar/ClawdView.swift, 2026-10-13): shapes + gradients on the same
  16-unit grid, spring animations, props per tool (book, laptop, terminal, globe, mini Clawds). `AvatarView` routes
  Clawd there; Rocky still uses the pixel sprites (smoothed Scale2x ×3, PixelArt.swift). Pose gallery:
  `Clawdio --snapshot <dir>` (debug build) writes clawd-vector.png. System font by default.
- "Waiting for your reply" is acknowledged once the chat app is frontmost; working outranks an unseen reply
  (Sessions/SessionStore.swift). Permission mode is read from the desktop app's transcripts (SessionScanner).
- Usage sources (Data/UsageModel.swift):
  1. usage API with Claude Code's sign-in (free, every 2 min);
  2. a Claude Code ping (`claude -p`, Data/ClaudeCLI.swift) when the 8-hour access token has run out — Claude Code
     renews it itself — or while the usage API is rate-limited; the ping's `rate_limit_event` carries the numbers;
  3. local copies: ~/.claude/clawdio-rate-limits.json (status line script) and the desktop app's
     plan-usage-history.json.
  4. the year pass (Data/YearPass.swift): a `claude setup-token` token (valid one year, can only send messages),
     stored in the Keychain entry "Clawdio-year-pass" via /usr/bin/security. Used only when Claude Code's sign-in is
     gone: a ping with `CLAUDE_CODE_OAUTH_TOKEN` set, every 10 minutes. Created 2026-10-05, valid until 2027-10-05.
     Renew or set up from Settings → Year pass (or `Clawdio --setup-year-pass`). To remove it:
     `security delete-generic-password -s Clawdio-year-pass` (and revoke it in your Claude account settings).
- Staying connected (2026-10-13): a "sign in again" answer from Claude Code is only believed after 3 in a row,
  15+ minutes apart, while the sign-in is still stated valid (it used to lock Clawdio out for 6 h after a wake-up
  hiccup); same for the year pass, whose refusal is re-checked after 6 h. A network monitor (NWPathMonitor) and the
  wake notification drop any offline back-off and refresh at once. Claude Code runs time out on the wall clock, so
  sleep no longer stretches them.
- Status badges are vector (UI/StatusBadge.swift): "…" bubble = replied, "!" bubble = needs you. No badge while
  working (the turn timer shows it); the spinner remains only as the row icon in the hover card.
- Resources (2026-10-13): every mascot is drawn as one GPU layer (`drawingGroup()`, with a margin so hops aren't
  clipped); no blur filters (soft shadows/sheens are `SoftEllipse` gradients); pop-culture mascots' ambient motion at
  15 fps; HAL's glow changes opacity/scale only. The window's mouse pass-through is only set when it changes (it ran
  on every mouse move anywhere on screen). Tool cards removed from all mascots (looked like a
  white square at notch size; the timer and bubble say what's going on).
- Mascot lines: ~470 in all (MascotVoice.swift), dealt from shuffled decks per character and moment (`LineDeck`):
  no line repeats before its pool is used up.
- A session waiting on Claude (prompt sent, or a reply streaming) stays "working" for 15 min of transcript silence,
  not 2 (Sessions/SessionScanner.swift): long thinking or a big file being written made it look idle.
- Background agents / workflows (2026-10-13): a conversation whose sub-agents (`<session>/subagents/agent-*.jsonl`,
  `subagents/workflows/wf_*/agent-*.jsonl`) are still at work counts as working (Clawd's mini helpers), even after it
  ended its turn or its own transcript went quiet; approval still wins; the hover card says "N agents"
  (`AgentSession.runningAgents`). Finished = `end_turn`, a `toolEndsTurn` result or "[Request interrupted"; 15 min of
  silence = gone; 45 s handover until the conversation is notified. Recency, the 30-min cutoff and the poll cadence
  count the agents' writes. Only agent files written in the last 15 min are read (64 KB tails, cached by mtime/size).
  Debug: `Clawdio --scan-sessions` (states and agent counts, no titles).
- Pop-culture mascots (2026-10-13): HAL 9000, WALL-E, R2-D2, Pac-Man, Marvin, soot sprites — one behaviour engine
  (UI/Avatar/MascotView.swift: pose, gestures, signature move, 30 fps timeline only while something moves) and one
  drawing each (MascotFigures.swift). Personal-use homages; keep out of anything published.
- Pac-Man line fix (2026-10-13): mouth drawn shut below 0.15 (no hairline seam in needs-you/asleep/birth push), one
  ghost in his lane instead of a column of three (read as a dashed line beside him at notch size), turns round in one
  frame (the animated flip squeezed him through a vertical sliver).
- Mascots talk (UI/Avatar/MascotVoice.swift): a line when a session starts, one every ~1–1.5 min while it works
  (by tool), on done and on needs-you; the session details go on the bubble's second line. Toggle: Settings →
  "Mascot talks". Lines are original, in each character's manner.
- Mute mutes the mascots too (2026-11-12, the owner: "the mute icon should mute the notifications that come from the
  mascots"). The footer's speaker used to stop the sound only; now it is `SessionStore.setMuted`: sound off and speech
  bubbles off, and both back on the next click. Bubbles come back as they were before the mute (UserDefaults
  `clawdio.bubbleBeforeMute`; "Mascot talks" off stays off, and switched back on in Settings while muted they stay
  on). Settings still sets sound and "Mascot talks" each on its own; Cooldown's lines show regardless. Tooltip "Mute
  sounds and mascot bubbles", four languages. Log: "mute: on|off (sound …, bubbles …)".
- Birth at launch: only one mascot on screen (the resting one waits, `mascotReady`); the pusher stops inside each
  wall, then walks to his spot beside the notch and hands over (`birthDone`). Debug: --snapshot writes
  birth-frames.png (the birth frozen at each keyframe, `NotchRootView.frozenBirth`).
- Hover card rows lead with what's happening (your prompt / its question / its answer), then tool · conversation ·
  project. Prompt and turn start are remembered per working session (`SessionStore.turnSeen`).
- Click the mascot (notch or popup): it reacts in character and says something (`SessionStore.poke`, `Poke`);
  four clicks within 6 s and it gets annoyed. Clicking elsewhere on the pill still opens the panel.
- Poke meltdown (2026-10-14): ten clicks within 10 s (`Poke.meltdownClicks`/`meltdownWindow`) and the mascot does its
  signature collapse — Pac-Man the arcade death then "READY!", HAL powers down, WALL-E folds into his cube, R2-D2 keels
  over and reboots, Marvin lies down flat, the soot sprites scatter and peek back, Clawd flops into a dizzy puddle,
  Clippy unbends into a straight wire — with a `meltdown` line. What it holds or shows while working (Clawd's prop,
  WALL-E's cube and EVE, HAL's sister units, the soot sprites' star candy) is put away for the collapse. Then it sulks for ~25 s (30 s from the 10th click;
  `SessionStore.sulking` → `\.mascotSulking`, `MascotPose/ClawdPose/ClippyPose.sulk`): turned away or eyes shut, no
  gestures, no timeline, no work chatter. Clicks get a short `sulk` line and a huff and don't count. Never while a
  session needs you (capped at annoyed); a request arriving mid-meltdown cuts it short. Pose steps only (`collapse`,
  `ready`, `dazed`/`orbit`, `unbent`), no new timers: release bench working 3.5–5 %, idle 0–1 % (as before), sulking
  0 %. Debug: --snapshot writes meltdown.png; CLAWDIO_BUBBLE=meltdown|sulk; `--bench-mascot <character> sulk`.
- Bubble second line says what's happening: your prompt on start, the tool's work while working, Claude's last
  words when done; the conversation's name only when several were active in the last 10 minutes.
- Debug captures: `CLAWDIO_NO_USAGE=1` skips the usage request; mascots-vector.png shows every mascot's moods.
- Avatars (2026-10-13): Clawd and Clippy, both vector (ClawdView.swift, ClippyView.swift). The Rocky
  characters and their sprites were removed. Clippy is a personal-use homage to Microsoft's Office assistant;
  keep it out of anything published.
- Credentials: only `claudeAiOauth` from the "Claude Code-credentials" Keychain entry is ever used; no token is
  ever logged (Data/ClaudeCredentials.swift).
- Sign-in from the panel (`claude auth login`), sign-in and pass validity shown in Settings.
- Launch at login: registered through SMAppService (the switch in Settings); turned on 2026-10-05.

## Cooldown (2026-10-30)
The Mac half of the user's Android screen-time app "Cooldown" (its source and SYNC.md live in a Claude scratch
session folder, `…/scratch-2026-10-29-ef01e3/`). Sources/Clawdio/Cooldown/:
- Groups of apps and websites with a session length and a cooldown (`CooldownStore`, `CooldownModel`). Bringing one of a
  group's apps to the front, or one of its sites in Safari, Chrome, Brave, Edge, Arc or Vivaldi, starts the session;
  when it runs out the group's apps are hidden and the site's tab is pointed at about:blank (AppleScript,
  `CooldownBrowsers`; macOS asks once per browser — Info.plist `NSAppleEventsUsageDescription`). During the cooldown
  opening them is turned away the same way. Optional schedule (limits only on some days and hours) and pauses
  (15 min, 1 hour, rest of today, until resumed). Times are wall-clock milliseconds, as on the phone.
- The mascot says it in its bubble (`SessionStore.announceCooldown`, kind `.cooldown`, its own line, shown even with
  bubbles off, never over an approval request): "15 seconds left on YouTube!", "Time's up! … is cooling down.",
  "Not yet! … is cooling down." (with the time left on the second line).
- Notch panel: hourglass button in the band → `PopupPage.cooldown` (`CooldownPage`): every group with its ring, status
  and time left. "Open" → the Cooldown window (`CooldownWindow`: groups, Swift Charts stats, settings).
- Passcode lock (`CooldownLock`): existed until 2026-11-16, then removed at the owner's request, the same day as on
  the phone (phone 1.23).
- Sync with the phone (`CooldownSync`, SYNC.md): ntfy.sh topic derived from a pairing code; AES-GCM + raw DEFLATE;
  per-group last-writer-wins on `updatedAt`, tombstones for deletions; apps stay per device.
- Pairing (later on 2026-10-30): Settings → "Show QR code" makes a code and shows it as a QR code
  (`CooldownPairing.qrImage`, CoreImage) for the phone's "Scan QR code" (phone 1.7, Google's code scanner); typing the
  phone's code still works. Which side takes the other's groups no longer depends on who showed the code: a device
  where no group limits an app or a site adopts (`CooldownStore.limitsSomething`), otherwise both merge, so pairing
  never wipes groups in use. A local change ends an adopt wait. The last message time is kept
  (`clawdio.cooldown.syncLastReceived`), so the status survives a restart; the QR code hides once the phone answers.
- Timer rings stay plain arcs: wavy "squiggly" rings (like Android's wavy progress indicator) were tried on both apps
  the same day and reverted at the user's request.
- Breather (2026-10-31, phone 1.9; after one sec, Grüning et al., PNAS 2023, whose 10 s breathing delay with the try
  count and a dismiss option cut opens; the dismiss option did most of the work): opening a ready group's app or
  site first covers every screen (`CooldownBreather`: borderless non-activating panels at screen-saver level,
  blurred) with a random quote centre stage (`CooldownQuotes`: 250 quotes by authors who died before 1956, generated
  from quotes.json by quotes-gen.py next to the phone app's source, the same list as the phone's; New York italic on a
  faint glow of the group's colour, a soft grey quote mark), the app's icon and "3rd time today". Then "Not now" (white
  pill; Return/Esc; hides the app or blanks the site, counted as `letGo`) or "Open for N min", a neutral glass pill that
  fills with soft silver as the wait passes ("Open in 7 s") and only then works; it starts the session, which still
  ends on its own (friction alone cuts opens, not minutes). The first version had a breathing circle and a question
  about what comes after (MindPhone); on 2026-11-01 the user chose the quote alone, a visible wait and neutral colours
  over the group colour on the button. Until 2026-11-02 each
  earlier try in the last hour added 10 s, up to 60 s; the user chose a fixed wait (the group's own length), since
  only fixed waits were tested and the growth also charged for letting go. Going to another app answers "Not now". `breatherSeconds` is a
  synced group field (default 10, 0 = off; Rules → Breather); while a breather is up or just let go, the "already
  open" session start in `tick` stays off. `Clawdio --cooldown-breather <png>` draws it (debug builds). Fixed the same
  evening: the backdrop started zero-sized, so autoresizing stretched the breather to twice the screen and pushed it
  into a corner; it's now built at screen size, and `--cooldown-selftest` checks the panel's geometry.
- Stats (2026-11-01, phone 1.14): time with a group's app or site in front is counted (`unbooked`, booked into the
  `.seconds` stat every minute; not while the screens sleep or are locked, or a breather is up) and synced as the 7th
  stats counter. The Stats page leads with time a day in the limited apps and sites and its change against the same
  number of days before, then a daily chart stacked by group (stacked by hand for the 2 pt gaps) with a dashed line
  for the previous period, tiles for the let-go rate (let go ÷ (let go + sessions)), opens, sessions and blocked
  tries with their changes and sparklines, and each group's time and change. Days before a stat was first counted
  have no data rather than zero (`CooldownStore.firstDay`). The phone also reads Android's usage records (Usage
  access) to fill in app time for the past week and to show the daily average from before Cooldown. `Clawdio
  --cooldown-stats <png> [--dark]` draws the page on made-up numbers (debug builds, nothing saved).
- Stats redesign (2026-11-02, phone 1.16) after research into screen-time and health/fitness stats screens and the
  evidence on feedback: averages and comparisons use full days only (today shows separately, as "today so far" and a
  lighter column). A tinted verdict card leads ("Down 27%" with a white arrow on a status disc, then the before and now
  bars); "Time won back" says what the time could become (films, podcast episodes, book chapters); the daily chart is
  one accent color with a takeaway headline and the dashed line for before; a few highlight sentences; "Let go" is a
  count with a dot per breather, not a rate (the rate falls as remaining opens get deliberate: Haliburton et al., CHI
  2024); "Reached for" (opened + blocked) a day; groups. The phone also shows when in the day the apps are used, from
  Android's event log. The Mac compares with the days before only (no records from before Cooldown).
- Quotes (2026-11-02): the deck is saved (UserDefaults `cooldownQuoteDeck`/`Recent`/`Count`), so restarts and updates
  don't reshuffle; a new deck starts with quotes not among the last 60 and keeps an author 4 quotes apart.
  `--cooldown-selftest` checks it on a scratch defaults suite.
- No pausing (2026-11-10, phone 1.19, the owner: "lock pausing altogether"). Pauses had become the main way around
  the limits (31 of 72 min of Doom in a day came right after one). The Pause section, "Resume now", the `.paused`
  phase and `pausedUntil` are gone on both apps; an older phone's `pausedUntil` is ignored when it arrives. The same
  day (phone 1.20) "Hold to end early" went too, at the owner's request. The stats keep their `paused` counter for
  past days.
- Emergency unlocks (2026-11-16, phone 1.21): each group allows 1–5 a day (`emergencyUnlocks`, Rules picker, default
  1). In a cooldown the window shows "Hold for an emergency unlock" and how many are left; it ends the cooldown. Uses
  are the stats' old "ended early" counter (renamed `emergencyUnlock`), summed over all devices, so the phone's and
  the Mac's share one daily allowance.
- Emergency unlock keeps the countdown (2026-11-25, phone 1.26, the owner: the timer "should proceed to count down
  from the previous normal unlock"): a use opens one session now (`sessionEndsAt = now + session`, counted in
  `.sessions` too) and keeps `cooldownEndsAt`, so after the session the group is back in the same cooldown until the
  same time, or ready if that time came during the session. Before, it zeroed both and the next open started a fresh
  session and a full new cooldown. The 15 s warning says "Then it's unlocked" when no cooldown is left; the cooldown
  ring is a share of the whole cooldown, so it carries on rather than refilling. `--cooldown-selftest` checks the
  timeline; the phone has EmergencyUnlockTimelineTest (Robolectric needs JDK 17 with `sdk = [35]`: Homebrew openjdk@17).
- Data: ~/Library/Application Support/Clawdio/Cooldown/{groups,stats}.json; sync state in UserDefaults
  (`clawdio.cooldown.sync*`, device id `clawdio.cooldown.device`). Diagnostics go to Clawdio.log ("cooldown …").
- `Clawdio --cooldown-selftest`: SYNC.md's test vector, the QR code read back with Vision, a message sealed by the
  phone's codec, schedules and phases.

## Diagnostics
    /Applications/Clawdio.app/Contents/MacOS/Clawdio --status        # sign-in dates, launch at login
    /Applications/Clawdio.app/Contents/MacOS/Clawdio --ping-claude   # one ping, prints usage
    open -a Clawdio --args --test-renewal                            # exercises the renewal path once
    open -a Clawdio --args --test-pass                               # reads through the year pass once
    /Applications/Clawdio.app/Contents/MacOS/Clawdio --year-pass-selftest   # Keychain + hidden-terminal plumbing, dummy value
- Review follow-ups (2026-10-13): workflow runs are only skipped once their completion record
  (<session>/workflows/<runId>.json) exists; the headline/timer prefer a conversation working itself over one only
  waiting on agents, and reply/approval ages use the conversation's own writes (`AgentSession.ownActivity`);
  Pac-Man's mouth snaps shut below 0.24 and his helper ghost sits at x 1.4; the birth turn is instant except for
  Clawd/Clippy. Idle CPU: mascots don't redraw while asleep; the "z z z" run at 10 fps and settle after 2 min.
- CPU, measured (2026-10-14, release, `Clawdio --bench-mascot <character> [idle]` draws one mascot off-screen for 25 s
  so `top -pid` can measure it): pop-culture mascots animate in bursts while working (`moving`: ~1.5 s of motion,
  ~2 s still), on a plain timer (`.periodic`) rather than a display-linked timeline — Pac-Man 10% → ~5%, soot ~9% →
  ~5%, HAL ~8% → ~5%. Clawd and Clippy are no longer flattened (drawingGroup cost them more than it saved: Clawd
  ~4.4% → ~3%). Idle/asleep: ~0–1%.
- Turn timer start (2026-10-14): the turn starts at the newest user entry carrying `turnOrigin` ("human", or
  "task_notification" when background work reports back), whatever its text. Before, a prompt made only of pasted
  content was skipped as "not real" and the timer counted from the previous prompt (1:20 at the start). Messages sent
  mid-turn (no `turnOrigin`) no longer restart it; transcripts without the marker fall back to when Clawdio first saw
  the session working. Pasted content counts as the prompt text (its wrapper is removed, other tags still dropped).
- Exact states from Claude Code (2026-10-14, Sessions/LiveStatusFiles.swift): each running Claude Code keeps
  ~/.claude/sessions/<pid>.json with its session id and status (busy / idle / waiting + `waitingFor`; the CLI's
  "shell" — idle with a background shell task running — reads as idle). Only those files are read (never the .key files or sockets), on the 2 s poll; a file is decoded again only when its mtime/size
  change (a half-written one leaves the last good copy standing); a record counts while its process runs (kill(pid, 0),
  start time = `procStart`, not stopped with Ctrl-Z: a suspended CLI leaves its last status standing), spare/parked
  ones are skipped. Busy → working however quiet the transcript (long think,
  long command, agents); waiting → needs you at once, the reason in the bubble/hover card (`AgentSession.waitingFor`,
  `SessionStore.ask`: "May I go online?", "I need your input!", "One of my agents needs your OK!"…), except
  "dialog open" (a terminal dialog you opened); idle → the transcript tells replied from idle (its working/approval
  guesses don't stand, unless a prompt came after the status stamp). No record → the transcript heuristics as before.
  Busy/waiting sessions stay in the notch past the 30-min cutoff (`AgentSession.isRecent`), busy ones keep the 2 s
  poll; a needs-you row's age counts from Claude Code's stamp (`askedAt`). `--scan-sessions` prints each status.
- "Done, but…" (2026-10-14, Sessions/TurnVerdict.swift): when a turn has ended, `TurnJudge` reads it once from the
  tail `SessionScanner.summarize` already has (only when the last entry is a finished answer or an interruption, only
  for transcripts written in the last 30 min; cached with the summary). Outcomes: clean; failed (the turn's newest test
  run or build failed, or it ended right after a failing command); blocked (`toolDenialKind` / `permissionDecision.decision == "reject"` among the last
  4 tool results, the tool not working since); cut short (API error, output limit); interrupted by you (silent).
  A bad finish: pale amber bubble with the character's `done.failed` / `done.blocked` line, then "✕ Tests failed ·
  swift test" / "✋ Auto mode blocked · git push" and Claude's gist; Basso instead of Glass; `AvatarMood.worried`
  instead of the cheer (Clawd slumps, Clippy's brows go "/ \", the others dim/droop, Marvin sighs; Pac-Man, mouth shut,
  gets a heavy lid and a brow raised at the front). It stays on the reply's hover-card row (amber ✕ / ✋, the trouble
  leading its second line) and in the panel's status line until you answer. Debug: CLAWDIO_BUBBLE=failed|blocked,
  `--scan-sessions` prints `turn:`, `--bench-mascot <character> worried`, `Clawdio --verdict-selftest` (made-up turns).
  Judging a shell line (review fix, 2026-10-14): it is split into commands with the operator after each (quotes
  respected, here-document bodies skipped); its newest build/test decides (`swift build && swift test` → "Tests
  failed"). That check is blamed by the exit status only when nothing but `&&` follows it, by failure lines only when
  only filters follow (`| tail`, `| grep`, `|| true`, `; echo`), and never when the output carries its own success
  line ("Build complete!" once per build in the line, "** BUILD SUCCEEDED **", cargo's "Finished"; tests: "All tests
  passed", "with 0 failures", "N passed"… and no failure count). Otherwise "Command failed · <the command that made
  the line fail>": after the last `;`/`||`/`&`, each pipeline's last command, the first that can fail (not cd, echo,
  tail…), past a check that passed; a loop or `if` at the end counts as its body's last command. Exit 1 from a
  question (grep, rg, diff, cmp, test/[, pgrep, which, `command -v`, git diff/grep) is an answer, not a failure.
- Approval reminders (2026-10-14, Sessions/ApprovalReminders.swift): a request still unanswered 3, 8 and 15 min after
  it was made gets the orange bubble again (a `reminder` line in the mascot's voice, then e.g. "May I use Bash? ·
  Waiting 8 min"), the approval sound (sound toggle respected) and a bigger insist move (`AvatarView.remind`: Clawd
  waves and hops twice, Clippy wiggles and hops, Pac-Man hops, chomps, hops; HAL flares twice), then nothing more.
  Per session, counted from `AgentSession.askedAt` (Claude Code's waiting stamp, else the conversation's own last
  write): a new request starts over; an answered one is forgotten and its reminder bubble goes. Opening the panel
  restarts every count (`SessionStore.setPanelOpen`, from `NotchController`); reminders are ≥ 60 s apart, wait while a
  new request's bubble is up, and marks already past at launch are skipped. Runs on the existing 2/6 s poll, no timer.
  Debug: `Clawdio --remind-selftest` (the schedule on a simulated clock), `CLAWDIO_BUBBLE=remind`.
- Session dots (2026-10-14, UI/SessionDots.swift): with two or more active sessions (`SessionStore.active`, the hover
  card's list), the timer row's glyph gives way to one dot per session, most urgent first: orange with a glow (needs
  you), white (replied), coral (working), a coral ring (only its agents at work). 4.5 pt, at most 4; beyond that 3 dots
  and "+N" (needs-you dots are never the ones left out). One session or none: the glyph stays, the notch as before.
  Static, apart from a short fade when a dot comes, goes or changes; no timer, it follows the existing poll. The
  stale-usage dimming (numbers > 20 min old) now applies to the 5h bar only, not to the timer row. Debug: --snapshot
  writes dots-<side>.png (made-up sessions, at rest and hovered; the last row's hover card whole, with a "done, but…" reply); the forced-headline captures show no dots.
- Limit alerts and pace (2026-10-14, Data/LimitPace.swift): when the 5h window crosses 80 % and then 95 % — or sooner
  when the usage API's `severity` (Claude Code's `status` for pings) says so — the mascot's bubble says so, in the 5h
  bar's amber / red (new per-character `limit` voice pools; second line "5h limit at 82% · at this pace 100% ~3:40 PM"
  or "· resets 5:00 PM"), with Submarine / Basso. Once each per window, only from a reading < 15 min old; never over
  an approval or reminder bubble (held until it goes); a new turn's hello doesn't replace it; "Mascot talks" and the
  sound toggle apply. Forecast: the window's readings (only ones with `resets_at`) are kept in UserDefaults
  `clawdio.limitPace` (times and percents, ≤ 240) and cleared when the window resets; the pace is the last hour's (or
  since the window began, from 0 %), so a pause slows it down; the ETA is rounded up to 5 min. Shown on hover (last
  line of the card: amber "At this pace: 100% ~15:40" + %/h, else dim "At this pace it lasts · ~64% by 17:00"; the
  card also appears with no sessions when the window runs out) and in the panel's 5h row ("· 100% ~15:40 at this
  pace" / "· lasts at this pace", plus a faint bar extension to where the pace leads by the reset). Runs at the end of
  `UsageModel.refresh()` (30 s), no timer; the collapsed wing doesn't read it. The log line "usage API limits: …"
  lists the limit kinds and severity words the API sends (undocumented, so read leniently: a severity that isn't a
  string is ignored and never costs the 5h number or the Fable bar; `UsageResponse.sessionLimit`,
  `LimitLevel(severity:)`). The red bubble's second line is drawn darker (~4.6:1 on the red). Debug: `Clawdio --pace-selftest` (forecast, alerts, severity decoding),
  `CLAWDIO_PACE=out|lasts`, `CLAWDIO_BUBBLE=limit80|limit95`.
- App icon (2026-10-14): drawn from the vector Clawd (Debug/IconMaker.swift, `AppIconArt`): arms out on a notch-black
  tile lit along its sides and bottom by the pill's halo colours (`HaloBorder.cycle`), on Apple's icon grid (824 px
  tile in 1024, same silhouette as the old pixel icon). `./scripts/make-icon.sh` (debug build, `Clawdio --make-icon
  <dir>`) draws every size from 16 to 1024 px, packs Resources/AppIcon.icns with iconutil and refreshes docs/icon.png;
  preview in build/icon-preview.png. Re-run it after changing ClawdFigure. After installing, `touch
  /Applications/Clawdio.app` so Finder and the Dock drop the cached icon.
- Panel hero (2026-10-14): no card behind the mascot any more (it was a 5% white fill plus a teal wash that showed
  even with the glow off — a grey/teal box). The mascot and its status line stand on the panel's own background,
  centred at full width.

- Sharing (2026-10-15): `scripts/make-dmg.sh` builds dist/Clawdio.dmg — universal app (arm64 + x86_64, built one
  architecture at a time because both land in the same products folder), Applications shortcut and "Read me first.txt"
  (scripts/dmg-readme.txt: install, Gatekeeper steps for an ad-hoc signed app, requirements, uninstall).
- Mascot at the wing's outer edge (2026-10-15): he stands `NotchGeometry.mascotEdgePad` (8 pt) inside the pill's outer
  edge, his badge on his inner side (towards the notch); the birth walk ends there (`mascotHome`), the speech bubble's
  tail points at him. Before, he stood against the notch and the pill ran ~24 pt past him.

- Renamed Ditto (2026-10-15, after the owner's nickname DiTo): CFBundleName / CFBundleDisplayName / CFBundleExecutable
  "Ditto", build/Ditto.app, dist/Ditto.dmg, "Launch Ditto at login" (all four languages), the DMG read-me. The bundle
  id stays dev.clawdio.notch, so settings, the login item and the year pass (Keychain "Clawdio-year-pass") carry over;
  data paths stay as they were (~/Library/Application Support/Clawdio, ~/Library/Logs/Clawdio.log). New icon
  (UI/Avatar/DittoFigure.swift, drawn by Debug/IconMaker.swift): a little robot whose eyes are ditto marks (〃), with
  an antenna bulb and ear discs, on the same dark glowing tile. `./scripts/make-icon.sh` redraws it.
- Mascot picker (2026-10-15, UI/SettingsPage.swift): Settings shows one row — the current mascot, its name and
  "21 to choose from". Tapping it swaps Settings for the picker: four shelves as tabs (`MascotGroup`: Desktop ·
  Movies · TV · Games; a coral dot marks the current mascot's shelf), one shelf's grid at a time (at most eight, two
  rows, no scrolling), and Done. Debug: `CLAWDIO_PICKER=movies` opens it in --snapshot. (Five shelves since 2026-10-30,
  AI first: see "Four new characters".)
- Livelier mascots (2026-10-15). Shared cues (`MascotCues`, UI/Avatar/AvatarView.swift) reach Clawd, Clippy and every
  `MascotView` character:
  - Roaming (UI/NotchRootView.swift, `CollapsedContent.roam`): idle or waiting, it strolls 7–18 pt towards the notch
    every 12–28 s and back (30–60 s at night; not once it is dozing); thinking, it paces 5–11 pt; when a session needs
    you it steps 14 pt forward and stays until that's answered. Home first on any change (hover, bubble, state), so
    the bubble's tail still points at it. Reduce Motion turns roaming off. Every character strides while it walks
    (`MascotScene.walking`; Clawd and Clippy step and tilt; WALL-E's treads roll, R2 waddles, Pac-Man chomps…).
  - Peeking at the numbers: when the 5h percentage changes (at most every 5 min, never over a bubble or an
    approval) it walks behind the notch until its head shows on the far side, looks at the 5h bar for 1.8 s, and
    walks back.
  - Walking across when you switch sides (Settings → position): it waits in the old wing until the panel has closed,
    then strides behind the notch to the new wing (`NotchRootView.walkAcross`).
  - Eyes follow the pointer while it hovers the pill (`NotchState.gaze`, set in `NotchController.updateHover`, 0.1
    steps, only on change); they come back when it leaves.
  - Looks up when the panel opens (the hero mascot) and glances down at a speech bubble when one appears.
  - Leaning on the pill's outer edge, now and then (more often when drowsy).
  - Facepalm on a bad finish (failed / blocked "done, but…"), in character: Clawd's hand over his eyes, Clippy bends
    his wire over his, HAL's lid drops, WALL-E's grabber, R2's dome droops, Pac-Man shuts his eye and sweats, Marvin's
    hand to his forehead, the soot sprites huddle.
  - Putting the tool away when work ends: Clawd closes the laptop's lid, shuts the book, minimises the terminal,
    rolls the globe away (`PutAway`); his hands stay with him.
  - Late night (00:00–05:00): slower blinks, yawns, dozing off 2.5× sooner, rarer strolls. No nightcap.
  Debug galleries: facepalm / walk frames in mascots-vector.png; facepalm, yawn, lean, walk and the put-away frames
  in clawd-vector.png and clippy-vector.png.
- Thirteen new characters (2026-10-15, UI/Avatar/Cast/, one file each: figure + voice; CastKit.swift has the figure
  contract): Bender, C-3PO, Johnny 5, Claptrap, Mr. Handy (robots); GLaDOS, the Portal turret, TARS, Max Headroom,
  Dalek, K-9 (computers and AIs); Happy Mac and Clarus the dogcow (classic Mac). Each has every pose (tools, done,
  "done, but", needs you, signature, facepalm, walk, asleep, sulk) and its own meltdown, and 160–200 lines of its own
  (each pool ≥ 6 per tool, one bubble line each, catchphrases only, PG). Drawn by one agent each, then reviewed by
  another (notch-size legibility, every pose distinct, voice, CPU) and fixed. Several figures are `Animatable` (`var s`)
  so their staged moves (cartwheel, head popping off, power-down) play frame by frame; they redraw at display rate only
  while a pose animates. CPU per character, release `--bench-mascot`: 2.4–4.6 % working, 0.5–1.4 % idle (HAL ~3 / ~0.9).
  Style (MascotStyle): C-3PO, K-9, the turret, TARS, GLaDOS, Max, the Dalek and Happy Mac don't hop; GLaDOS takes HAL's
  slow power-down meltdown; TARS knocks instead of cartwheeling while a session needs you. Picker shelves: Desktop
  (Clawd, Clippy, Happy Mac, Clarus) · Movies (HAL, WALL-E, R2-D2, C-3PO, Johnny 5, TARS, Marvin, soot sprites) · TV
  (Bender, K-9, Dalek, Max Headroom) · Games (Pac-Man, GLaDOS, turret, Claptrap, Mr. Handy).
- A sulking mascot ignores the pointer and the bubbles (no gaze, no glance) until the sulk ends.
- Task timer counts the whole task (2026-10-15). It counted from the newest turn start, and agents/workflows reporting
  back (`turnOrigin` "task_notification"), other sessions' messages ("peer") and compaction summaries (marked "human"
  with `isCompactSummary`) each start a turn; in long tasks the prompt also scrolled out of the 400 KB tail read and the
  timer fell back to when Clawdio first saw it working. Now: `AgentSession.taskStart` = your newest prompt
  (`Entry.isYourPrompt`: turnOrigin "human", not a compaction summary); `turnStart` (any origin) stays for the state
  check. Beyond the tail, `SessionScanner.taskStart(of:)` searches the file backwards for `"turnOrigin":"human"`, 1 MB at
  a time, decoding only candidate lines, remembering how far it got (only new bytes next time; markers cut by a chunk
  boundary or a half-written line are found once complete; a shrunk or replaced file — inode — is searched again; the
  64 MB budget per call resumes where it stopped). `SessionStore.trackTasks` keeps the start while the session stays
  busy (working or asking you): across approvals, agents reporting back, and a prompt sent while its agents still work;
  a session back at work after > 5 min idle with no new prompt (a late notification, /compact) counts from that turn.
  Debug: `Clawdio --task-start-selftest` (83 checks on synthetic transcripts); `--scan-sessions [count] [days]` prints
  turnStart and taskStart.
- Side-switch walk: the walker stands in the old wing as soon as the panel closes (no flash of the mascot on the new
  side first). Roaming walks are cancellation-safe (`walkID`) and never start during a peek.
- Put-away: Clawd's hands are drawn apart from his prop (`PropView.Part`), so they stay with him while the tool goes.

- Codex (2026-10-15): Ditto follows OpenAI's Codex (the CLI, the Codex app — /Applications/ChatGPT.app, bundle id
  com.openai.codex — and the IDE extension) beside Claude Code. Settings → Agents: Claude / Codex / Both (not chosen:
  whatever is installed, `AgentChoice.installed`: ~/.claude/projects and/or ~/.codex/sessions). Codex only: Claude's
  usage isn't asked for at all and its rows, sign-in and year-pass rows are hidden.
  - Sessions (Sessions/CodexScanner.swift): $CODEX_HOME (~/.codex)/sessions/YYYY/MM/DD/rollout-*.jsonl, the end of each
    (256 KB, up to 4 MB for a long turn), newest entry first, cached by mtime/size. Working: a turn under way
    (`task_started`, no `task_complete` / `turn_aborted` yet), the step it is on for the mascot's prop (newest call or
    `item_completed`: exec/shell/js → Bash, apply_patch / FileChange → Edit, view_image → Read, web search → WebSearch,
    spawn_agent… → Agent; wait/sleep keep the step before). Needs you: an unanswered `request_user_input(_async)` (your
    answer is a `user` message tagged "user.*"), an approval request Codex logged (`exec_approval_request`…: current
    Codex doesn't log them, handled should it start), or a call asking to leave the sandbox (`require_escalated`) still
    without output after 3 s while approvals go to you (`approval_policy` not "never" and `approvals_reviewer` "user" —
    "auto_review" means Codex's own reviewer decides; "untrusted": any quiet command after 15 s). Replied:
    `task_complete` (its `last_agent_message` is the bubble's gist). Idle: `turn_aborted` (you stopped it), 15 min of
    silence, or 1 min of silence with no Codex process left (`CodexProcesses`: a process named codex… or ChatGPT,
    sysctl, at most every 10 s and only for a quiet open turn). Task start (`taskStart`): the first message of yours
    (`item_completed` UserMessage) in the newest turn that has one — turns started by agents reporting back belong to
    the task before. Approval settings and that message are searched further back when a long turn hides them (1 MB
    chunks, 32 MB a call, only bytes added since). Threads spawned by another (`session_meta.source.subagent.thread_spawn`)
    count as its agents (`runningAgents`, 45 s handover, as for Claude Code); auto-review threads (`guardian`) are skipped.
    Titles: session_index.jsonl (`thread_name`, newest line), else your first message. Codex compresses rollouts it is
    done with (`.jsonl.zst`, no zstd on macOS): those are never read — they are not live anyway. Listing: the whole tree
    every 30 s (an old thread taken up again writes to its first day's folder; ~13 ms for ~500 rollouts), otherwise one
    stat per known rollout plus today's and yesterday's folders (~0.5 ms). Only sessions/ and session_index.jsonl are
    opened: never auth.json or Codex's databases. The hover card and history say "Codex"; the Codex app counts as a chat
    app for "reply seen"; bubbles: "May I run this command?", "May I edit these files?", "I have a question for you!".
  - Plan limits (Data/CodexLimits.swift): the newest `token_count.rate_limits` per `limit_id` (`primary`/`secondary`:
    `used_percent`, `window_minutes`, `resets_at`; older Codex `resets_in_seconds`), kept in UserDefaults
    `clawdio.codexLimits` (a compressed rollout can't be read again). Panel rows "Codex · 5 h", "Codex · Weekly",
    "Codex · Monthly" (the Go plan reports one 30-day window), with "· 40 min ago" once a reading is older than 30 min; a
    window that has reset since shows 0 % and no reset time. Codex only: footer "Codex Plus · updated …". Settings →
    Notch bar: Claude 5h or one of Codex's windows; with both agents followed, the chosen bar is on top and the other
    agent's under it (Codex's label in blue, `CodexLimits.tint`; "cx –" until a first reading). Codex's bar is never
    dimmed for its age (it only moves when you use Codex). Pace forecast and 80/95 % alerts stay Claude-only.
  - Tested live with the Codex app's CLI (`codex exec`, a 15 s command): working · Bash, then replied; limits read.
    Note: the configured model `gpt-6.1-sol` is refused for ChatGPT sign-ins by the CLI (`-m gpt-5.6-luna` works).
  - Debug: `Clawdio --codex-selftest` (67 checks on made-up rollouts: every state, agents, limits, names, task start,
    a 6 MB turn, appends, no process, history); `--scan-sessions` also prints Codex threads (ids, states, tool names,
    timings) and limits; `CLAWDIO_CODEX=1 Clawdio --snapshot <dir>` writes codex-*.png (made-up threads and limits).
- Task timer removed (2026-10-15, at the owner's request: it kept miscounting). The notch's second row no longer shows
  a timer: with both agents followed it holds the other agent's limit bar; otherwise, with several sessions active,
  the session dots (one bar alone is centred). The hover card's working rows show no clock either (the spinner says
  it). What says "working" now is a busy bubble beside the mascot, in the badge's place (UI/StatusBadge.swift): a dark
  bubble tinted and ringed with the agent's colour (coral for Claude, blue for Codex) whose three dots turn white one
  after the other — stepped, ~3 redraws a second while shown, still with Reduce Motion; with several sessions working
  it carries their number. Also in the panel's hero. The task-start plumbing (`taskStart`, `trackTasks`,
  `--task-start-selftest`) stays: it still picks the prompt shown in bubbles and the hover card.
  **Back as an option the same day** (see "Task timer option" below).

- Task timer option (2026-10-15, the owner: removing it completely was a mistake). Settings → "Task timer in the
  notch" (`AppSettings.taskTimer`, UserDefaults `clawdio.taskTimer`, on by default). On: the timer row is back under the
  main bar (`TurnTimer`, `SessionStore.workTimerStart`: the working session's task start, as before the removal), with
  the session dots in its glyph's place; with two agents' bars it takes the second row only while a session works (the
  other bar comes back when nothing works); the hover card's working rows show their clock again. Off: as it was after
  the removal. The busy bubble stays either way.

- CPU while sessions work (2026-10-15). Measured with an optimised build with the debug switches
  (`swift build -c release -Xswiftc -DDEBUG`, `Clawdio --bench-notch <s>` in an app bundle, the installed Ditto quit
  meanwhile, `top -l 61 -s 1`, one character pinned with `-clawdio.avatar <name>`; this session busy throughout, so the
  mascot was in its working state). Where it went, Bender, ~10–12 % average, bursts to 25–65 %:
  - the mascot: ~70 % of it. Each redraw of a big figure costs 3.5–5 ms of main thread (SwiftUI updating the figure's
    graph, then the whole window's display list); ~12 redraws/s while working (its 15 fps bursts plus pose changes);
    pose changes (blinks, hops, signature moves) played by SwiftUI at the display's 120 Hz made the 25–65 % bursts;
  - the rest of the notch at rest: 2–4 % (busy dots 3.3 ticks/s, a constraints pass on every frame, scans);
  - Claude scan (2 s poll) ~0.4–0.6 %; Codex scan 0.05 %; token stats: 1.7–2.5 s at launch, then a minute's pass re-read
    every changed transcript whole (a busy 30 MB one: 85 ms a minute).
  Not a regression from the Codex work (the parent session's A/B said so too).
  Fixes:
  - Pose changes on the mascot's own clock (UI/Avatar/PoseMotion.swift): `set(curve) { … }` keeps the change
    (`PoseMotion`) and the avatar's timeline draws it at `PoseCurve.fps` (30), along SwiftUI's own curves (`UnitCurve`,
    `Spring`), instead of `withAnimation` at 120 Hz. MascotView, ClawdView, ClippyView; Clawd/Clippy keep a SwiftUI
    animation only when eyes or the prop change (their transitions want one). One timeline per avatar, ticking only
    while something moves (`MascotTicks`); the figure's own motion now starts from 0 each burst (no jump at the start).
    Measured alone it trims the bursts (max 42 % → 19 %) but not the average.
  - Frame cache (`MascotFrames`, MascotView.swift): each frame a pop-culture mascot draws is kept as a picture
    (ImageRenderer) keyed by everything that changes it (pose, tool, time on whole frames…); the bursts replay the same
    frames, so after ~30 s nothing is rendered again — a frame is a picture swap. First 2 s of nonstop motion only
    (long walks, the birth: live), at most 400 pictures (~11 MB). Debug: CLAWDIO_FRAME_CACHE=0.
  - The notch's hosting view no longer works out window size limits (`sizingOptions = []`), and the four sparkles are
    only built while they show.
  - Token stats read only what a transcript appended since the last pass (`LogScanner.read`, 85 ms → 2 ms a minute
    for a busy 30 MB one; `Clawdio --bench-logscan <transcript>` times it on a temp copy). Same totals.
  - The sleeping "z z z" run on a plain 10 fps timer (an `.animation` timeline wakes at 120 Hz to check).
  Results (60 s each, same conditions; numbers in "Final numbers" below). Not done (follow-up): a cached frame still
  costs ~2 ms of SwiftUI updating the whole notch window; moving the mascot into its own layer (Core Animation playing
  the cached pictures) would take most of that away, at some risk to masking and z-order.
  Debug tools: `Probe` (Debug/Probe.swift; CLAWDIO_PROBE=1 prints scan times, redraw counts and main-thread busy time
  every 30 s; CLAWDIO_CPU_OFF=mascot,ambient,dots,badge,bars,mask,logscan,gestures,script switches parts off),
  `--bench-notch`, CLAWDIO_POSE_FPS, CLAWDIO_CAPTURE=<dir> (+ _START/_EVERY/_COUNT: frames of Ditto's own window).
  Release builds compile `Probe` to no-ops.

- Antigravity (2026-10-15): Settings → Agents is now three on/off chips — Claude, Codex, Antigravity, any of them
  (`AgentChoice` is a set, stored "claude,codex,antigravity"; the old "both" reads as Claude + Codex; Antigravity is off
  until you tap it). Sessions/AntigravityScanner.swift reads ~/.gemini/antigravity/conversations/<id>.db (one SQLite
  database per conversation) and conversation_summaries.db (titles, workspace, parent), read-only; of a step only its
  kind, status and creation time (metadata field 1) — never its text. States: a step WAITING (status 9) → needs you;
  pending/running/generating/queued (1, 2, 8, 11) → working on the newest step's tool (21 command → Bash, 5/24 → Edit,
  8/9/7/25 → Read, 33 → WebSearch, 31 → WebFetch, 85/127 → Agent, 82 notify-user → AskUserQuestion); last step done or
  failed → replied; cancelled/interrupted → idle; quiet 15 min, or 1 min with Antigravity closed, while a step was under
  way → idle. Conversations spawned by another count as its agents. Enum numbers read from the protobuf descriptors in
  Antigravity 2.23's language server. Its databases are in WAL mode: opened read-only when a -wal file exists (the app
  is running), else `immutable=1` (nobody writes them then; a plain read-only open fails). Violet busy bubble
  (`AgentSource.tint`), "Antigravity · …" in the lists, its own working line in the panel. No thread view (text isn't
  read). Not tested against a live Antigravity run yet (its CLI needs the app open); `Clawdio --antigravity-selftest`
  (18 checks on made-up databases with the real schema) and `--scan-sessions` (lists them) cover it.

- Token and cost figures include Codex and Antigravity (2026-10-15, Data/AgentUsage.swift), for the agents followed.
  Codex: each `token_count` event's growth of `total_token_usage` on the turn's model (`turn_context`), in the turn's
  folder; live rollouts read incrementally, packed ones (.jsonl.zst, never written again) once through Homebrew's zstd
  when it is installed (streamed 1 MB at a time; an earlier version held ~1 GB), skipped without it; only lines whose
  first 160 bytes say token_count/turn_context are decoded. Antigravity: each step's `ModelUsageStats` (metadata field 9:
  input, output, cache write/read, thinking), the model named from the conversation's generation metadata (recent models
  are numbered placeholders). Projects are keyed like Claude Code's folders, so one project adds up across agents.
  Prices added (Data/Pricing.swift, API list prices as of 2026-10-15, from OpenAI's model pages and trackers quoting
  them): GPT-6 Astra $10/$50, GPT-6.1 Sol $2/$10, GPT-5.6 Sol $4/$20 (promotional until at least 2026-11-21), GPT-5.6
  Luna $0.20/$1.20, GPT-5.5 $5/$30, Gemini 3.x Pro $2/$12, Flash $0.50/$3; cached input at a tenth. Codex's reviewer
  (`codex-auto-review`) stays unpriced ("cost is partial"). On this Mac, 30 days: Codex 380 M tokens ≈ $421, Antigravity
  30 k ≈ $0.04. Cost: ~2 s CPU once at launch for the packed rollouts, +~37 MB footprint.

- Launch animation "Burst" (2026-10-15, UI/LaunchBurst.swift; Settings → Launch animation: Burst · Push, default Burst):
  after github.com/bborakurt/notch-launch-animation (MIT; SVG + JS there, redrawn here in SwiftUI). The notch floods
  open into an island (critically damped spring, rippling lower edge) and bursts into coloured dust that hangs; the
  mascot forms, says hello and looks at the bars; the dust streams along S-shaped ribbons into the notch's own limit bars,
  in their own spots (the real bars report their frames, `LaunchBarAnchors`; copies fill there, `BurstBars`, then hand
  over), the mascot dissolves into them; the island folds into the pill (exactly the pill's frame and corners from
  `MorphShape`) with a glint, and the pill's content takes over. ~6.4 s, one Canvas, only at launch; no launch halo.
  "Push" is the old birth.
  **Mascot dust to its spot (2026-10-15, the owner's request):** the stars still fill the bars, but the mascot no longer
  dissolves into them. After looking at the bars it glances up at its own spot in the pill (the other wing), turns to
  dust where it stands, and the grains arc there (outwards first, so the stream reads as heading for the wing), gather
  in a twinkling cloud the size of the figure that tightens and glows softly, and the pill's mascot appears out of it as
  the burst fades (`LaunchBurst.home`, from `NotchRootView.mascotHome(in:)`: the resting mascot's centre, feet on the
  pill's bottom edge). Checked with CLAWDIO_CAPTURE frames (Bender, K-9; left wing).

- Mascot on its own layer (2026-10-15, the follow-up from "CPU while sessions work"). A cached frame was a picture
  swap, but each one still cost ~2 ms of main thread: SwiftUI updating the whole notch window for it (graph, display
  list, the hosting view's constraints pass), 15–30 times a second while the mascot moved. Now the notch's pop-culture
  mascot (`\.mascotOnLayer`, set by `CollapsedContent` only) hands what it is about to draw to a plain Core Animation
  layer (UI/Avatar/MascotReel.swift): `MascotReel` (the pose change under way, the figure's clock since `liveSince`)
  plans the frames from now on — sampled on the change's 30 fps frames, the clock on whole 15 fps frames, a new frame
  only when the picture changes: the same pictures at the same moments as the SwiftUI path drew them — and
  `MascotReelLayerView` plays every frame `MascotFrames` already has as one `CAKeyframeAnimation` on `contents`
  (discrete). The window server flips the frames; the app wakes only when the pose changes (a gesture step, a burst
  starting or stopping: ~1–2 SwiftUI updates a second instead of 15–30). A frame the cache hasn't got is drawn when it is
  due (as before) and the rest planned again from there. The layer lets clicks through (`hitTest` nil: pokes and the
  panel click work as before); SwiftUI's mask (the pill), z-order (the busy bubble drawn over it on the left), offset
  (roaming, walks) and opacity apply to it. Still drawn by SwiftUI, as before: eyes following the pointer (every frame
  new), motion past the 2 s the cache keeps (`MascotFrames.span`: the needs-you hops, long walks), Clawd and Clippy (live
  views), the panel's mascot, the launch animation's and the walkers (scaled or mirrored), `--snapshot` captures
  (`ImageRenderer` can't draw a layer). Same look: CLAWDIO_CAPTURE frames of the old and new builds (Bender, working,
  4 s at 20 fps) — the rest pose is pixel-identical and 18 of the new build's 20 distinct pictures appear exactly in the
  old capture (78 of 80 frames; the other two are eye-movement in-betweens); K-9: 20 of 26 (72 of 80 frames). Walks,
  the blink, the pill's rounded corner clipping him checked in captures too.
  Debug: `Clawdio --reel-selftest` (34 checks: the frame plan against the old path's frames, no repeats, where it stops;
  the keyframe animation and a missing frame drawn when due; in a small window shown ~2 s at the bottom left of the
  screen: a SwiftUI view drawn over the layer stays over it, a mask clips it, a click reaches the tap gesture, the
  pointer-following eyes go live and come back, the needs-you hops go live past the span and come back;
  CLAWDIO_REEL_SHOT=<png> saves its capture); CLAWDIO_MASCOT_LAYER=0 draws through SwiftUI as before (same build, A/B);
  `Probe` counts `view.reel`, `reel.plan`, `reel.animation`, and now `you.hover` / `you.open` / `you.poke`, so a run
  disturbed by someone using the notch shows in its lines.
  Measured (probe builds, 60 s, this session working, Claude followed; numbers in "Final numbers"): Bender 5.1–6.7 % →
  3.5–3.7 %, highest second 18–24 % → 9–11 %; K-9 6.5–8.6 % → 3.5–3.6 %, highest second 18–33 % → 9.5 % (18 % once, the
  first time a gesture's frames were drawn). Main thread busy 3.9–6.8 % → 2.6–3.4 %. Not done: the busy bubble's dots
  (3.3 SwiftUI updates a second while shown) and Clawd/Clippy, which aren't cached.

- Codex limits asked of Codex itself (2026-10-15, the owner: "it stays at 0 percent"). Ditto only learnt Codex's plan
  limits from the `rate_limits` Codex writes into a rollout after each turn on this Mac. The last one (the three `codex
  exec` tests at 13:37–13:39) said 0.0 % — the Go plan's 30-day window had just begun — and no Codex turn ran here
  since, so the bar stayed at 0 % while Codex itself said 11 % (usage from the Codex app's cloud tasks, the web or the
  phone never reaches a local rollout). Now (Data/CodexAppServer.swift) Ditto asks Codex's command-line tool: `codex
  app-server` (the Codex app's bundled CLI first, then ~/.local/bin, Homebrew), `initialize`, then
  `account/rateLimits/read` over stdin/stdout, and closes it; Codex looks after its own sign-in (Ditto still never opens
  auth.json or Codex's databases). The answer (`rateLimitsByLimitId`: `usedPercent`, `windowDurationMins`, `resetsAt`,
  `planType`, `limitName`) becomes the same `CodexLimitReading`s as the rollouts'; the newest reading per limit wins
  (`CodexLimits.merge`), so both sources mix. When: every 5 minutes while Codex is followed (from `UsageModel.refresh`,
  without holding up Claude's numbers), at launch, after a wake-up, and when the panel opens if the last reading is over
  a minute old; no CLI: tried again after 30 min, a failure after 10 (logged: "codex limits: …"). ~1 s and a fraction
  of a second of CPU per query, in Codex's process. Not in measuring runs (CLAWDIO_NO_USAGE). Checked live: the panel's
  "Codex · Monthly" row now says 11 %, resets in 29 d. Debug: `Clawdio --codex-limits` (asks once, prints the figures);
  `--codex-selftest` has 9 more checks (76): the answer's layout, a model's own limit, older layouts, nothing usable, the
  newer reading beating the rollout's 0 %, and the plumbing against made-up app-servers (one answering, one silent:
  stopped at the timeout).

- Cloud sessions in the token figures (2026-10-22, the owner: "the tokens used are not moving" after moving sessions to
  the cloud). Today, 30 days, the chart, models and projects were read from transcripts on this Mac; a Claude Code
  session running in Anthropic's cloud never writes one here. Now (Data/CloudUsage.swift) Ditto reads them where Claude
  Code itself does, with Claude Code's sign-in (as for the usage API): `GET /v1/code/sessions`, then each session's
  `/v1/code/sessions/<id>/events` (paged, `sort_order=asc`, `cursor` = the last `sequence_num` read). What counts: each
  finished turn's `result` event carries `modelUsage`, the session's running totals per model (input, output, cache
  read, cache write) — its sub-agents and background tasks included, which never show as messages and are most of a cloud
  session's use (on this account: 516 background tasks; the main thread’s messages were 42 M of 662 M tokens). The
  growth since the previous turn is that turn's use, dated when it ended; a total that goes down (the session
  restarted) counts from zero. Until a turn ends, its main thread's assistant messages count provisionally (their usage
  is the one a message starts with: input and cache right, output short), replaced by the turn's totals. Left out:
  `bridge` sessions (a local session on claude.ai through Remote Control: its transcript is here already) and events
  replayed from before a move (`historical`, `isReplay`). Cache writes count at the 5-minute rate (the totals don't
  split them). Only numbers are kept — model, tokens, time; never a message's text — in
  ~/Library/Application Support/Clawdio/cloud-usage.json with how far each session was read: a pass fetches only what
  was added (the first read of this account's 9,000-event session: ~55 s in the background, once). When: alongside the
  local pass (never holding it up; the figures are counted again when it brings something), at most every 5 minutes,
  every minute while the panel is open; refused (429) → 15 min, signed out → 10 min; Claude followed only; not in
  measuring runs (CLAWDIO_NO_USAGE). Projects: "<repository> · cloud", else "Cloud · cloud". A call found in a local
  transcript too (a cloud session brought back here) counts once (`LogScanner.scan(extra:)`, by key).
  Checked live: the totals equal the session's own counters exactly (Opus 5.5: 3,523,166 output, 640,459,165 cache
  read, 14,034,539 cache write; Haiku 5.5: 3,380,765 input, 291,009 output); the panel went from Today $15.33 · 18 M,
  30 days $3,735 · 5.0 B to $499 · 654 M and $4,237 · 5.7 B. At Ditto's list prices (Opus 5.5 $5/$25, cache read $0.50)
  that session is ~$501; Claude Code's own estimate is ~$275. Not counted: a cloud session brought back to this Mac
  later would count its main thread's messages twice (from the transcript and the turn totals).
  Debug: `Clawdio --cloud-selftest` (19 checks on made-up API answers, no request: which events count, turn totals,
  restarts, the turn under way, paging and resuming, bridge and old sessions skipped, back-off, the saved file, one count
  per call with a local transcript); `Clawdio --scan-cloud` (your cloud sessions read live into a temp file: per model
  tokens and cost, the days; numbers only).

- Cloud sessions in the notch (2026-10-27, the owner: "the mascot does not interact with cloud sessions"). The mascot
  followed only what this Mac writes (transcripts, Claude Code's status files); a session running in Anthropic's cloud
  writes neither here. Now (Sessions/CloudSessions.swift) its state comes from the cloud-session list Claude Code itself
  reads (`GET /v1/code/sessions`, Claude Code's sign-in, as for the token figures): `worker_status` running → working
  (Claude Code "busy"), the tool in hand from its newest events (`sort_order=desc&limit=10`, the newest `tool_use`),
  `external_metadata.task_summary` as what it works on; `requires_action` → needs you, `pending_action.tool_name` saying
  for what ("May I use Bash?", "I have a question for you!"), since its last event; idle with `unread` → it replied (the
  "done" bubble's gist: the cloud's own `post_turn_summary.status_detail`), then idle as for local replies. Left out:
  archived and failed sessions, `bridge` ones (a local session on claude.ai through Remote Control: followed here
  already), idle ones quiet for 30 minutes. They join the local sessions in one list (`SessionStore.poll`, sorted by
  activity), as Claude sessions (coral), project "<repository> · cloud" or "Cloud"; so the mascot, its bubbles and
  sounds, the busy bubble's count, the session dots, the hover card, reminders and the task timer treat them like the
  others (a turn already under way when Ditto starts stays silent, as for local ones). No thread view (their text isn't
  read). Read in the background — every 8 s while one works or waits on you, every 30 s otherwise; refused (429) → 5
  min, signed out → 1 min; Claude followed only; not in measuring runs — so the notch's 2–6 s poll takes what was last
  read and never waits on the network (the list ~0.6–0.8 s). Checked live: a running cloud session showed as working ·
  Bash, the busy bubble counted it (3 with two local ones) and its dot showed.
  Debug: `--cloud-selftest` has 11 more checks (30): each state, the tool, what is left out, the reading cadence and
  back-off; `Clawdio --scan-sessions` lists the cloud sessions too (ids, states, tools; never titles or text).

- Four new characters (2026-10-30, the owner's picks: Pokémon's Ditto, the Grok bot, Meta Muse, Rocky; 25 in all).
  UI/Avatar/Cast/PokemonDitto.swift, Grok.swift, MetaMuse.swift, Rocky.swift: figure + voice (174–183 lines each, one
  bubble line, catchphrases only, PG). Drawn by one agent each, then reviewed by another (notch-size legibility, every
  pose distinct, voice, CPU) and fixed, as for the thirteen.
  - Ditto (Pokémon; raw value `pokemonDitto`, so a mascot of the app's own robot, `DittoFigure`, can still be `ditto`):
    the lavender goo blob with dot eyes and a little smile, wobbling (a 20-point outline every pose bends); tools made of
    its own goo, mini Dittos for agents, an inchworm walk, a melt into a puddle for the meltdown. Signature: Transform —
    it turns into a random other cast member (24 forms) keeping its own dot-eyed face: the blob sinks as a wave of goo
    rises into the target, pink at first, its own colours by the end. A disguise table in its file covers each one's
    eyes and mouth with that figure's own paint and puts Ditto's face on (HAL's glows amber, white dots in Bender's
    visor, a face on Rocky's shell). Redrawing a figure's face, or adding a character, means updating its entry
    (CastKit.swift says so). Voice: "Ditto!"-speak, stage directions, battle text ("A wild Ditto appeared!").
  - Grok Bot (`grok`): the mascot of xAI's Grok Bot agents (2026-08-11), "one little circle with two eyes" — a white
    round head, two black capsule eyes, no mouth; the eyes do the acting. Thinking dots, a radar sweep (read), a pencil
    writing on a card, a dial that fills and flashes (run), the Saturn ring of Grok's emblem with a moon (web), two
    teammate bots (agents), confetti, a red badge when it needs you; meltdown: it collapses into a black hole (the
    emblem's ring and slash) and comes back. Each tool plays one round per burst and lands on its still frame, so
    nothing jumps when a burst pauses. Signature: it morphs into one of six shapes (squircle, hexagon, cloud, shield,
    bean, star), each with its own eyes. Voice: witty and irreverent, a few Hitchhiker's nods, its agent life.
  - Meta Muse (`metaMuse`): Jolly, the default avatar of Meta's agent Muse (2026-09) — an upright fuzzy cream egg,
    beady eyes, rosy cheeks, stubby arms and feet. Muse's blue squiggle on its status pill (think), book and laptop; a
    floating terminal (run), a browser you can watch (web), mini Jollys in outfits (agents), the Sentinel shield held
    up when it needs you; meltdown: it topples onto its side, X-eyed. Signature: a change of outfit inside a puff (toga
    and laurel wreath, party hat and bow tie, beret and stripes, shades and lei, crown and cape).
  - Rocky (`rocky`; the old pixel Rockys left no saved value to migrate — unknown values fall back to Clawd — so the
    raw value is reused): the Eridian from Project Hail Mary. A faceted, faceless stone shell (olive to grey-brown) on
    five thick legs with three-fingered hands, a little 3D model: the legs reach for where the hands go, the feet stay
    planted while the engine leans him. Notes, "?" and a ♭ do the talking; a xenonite pane with sparks (run), book,
    laptop, globe, two little Eridians (agents); the "Amaze, amaze, amaze!" chord (done); "Fist my bump" with a burst
    (signature; while a session needs you, both hands flapping and "?"). No hops (`MascotStyle`). Voice: triple
    repeats, ", question?", xenonite, base six, Astrophage for the limit.
  - Shape-changing signatures (MascotView.swift): `MascotStyle.forms` / `formHold`, `MascotPose.form` (which form;
    `mix` keeps the one being taken or left; the frame cache keys it only while `special` > 0), `transform()` (another
    form than last time, held `formHold` s: Ditto 2.4, Jolly 2.2, Grok 1.6). Pose steps only: the figure's clock doesn't
    run for it, so every in-between is a cached picture. `CastFigure` (a character's drawing without the shared moves)
    lets Ditto draw the others.
  - Picker shelves (`MascotGroup`, ≤ 8 each, order = `allCases`): AI (new, first: Clawd, Clippy, Grok Bot, Meta Muse) ·
    Desktop (Happy Mac, Clarus) · Movies (HAL, WALL-E, R2-D2, soot sprites, C-3PO, Johnny 5, TARS, Rocky — full) · TV
    (Marvin, moved for Rocky — the Guide was a BBC series too — Bender, Max Headroom, Dalek, K-9) · Games (Pac-Man,
    Claptrap, Mr. Handy, GLaDOS, turret, Ditto). Tab "IA / AI / IA / KI"; the row fits in all four languages (checked
    with CLAWDIO_PICKER and `-clawdio.language fr`).
  - Debug: mascots-vector.png gained write and web columns; forms.png (new) shows every form of the shape-changers on
    the way (0.15, 0.4, 0.7) and taken, and at notch size.
  - CPU (release `--bench-mascot`, 25 s off-screen, `top -pid` from the 4th second, two rounds alternating with
    reviewed references, averages working / idle): Ditto 2.7 / 2.4 %, Grok Bot 2.5 / 1.2 %, Meta Muse 2.5 / 2.0 %,
    Rocky 3.0 / 1.8 %; Dalek 3.0 / 3.2 %, TARS 2.6 / 1.7 %, Clarus 3.3 / 2.1 %, K-9 3.1 / 2.8 % (idle runs include the
    first drawing of each frame in a 25 s window, so they read higher than on 2026-10-14). A transform frame takes
    0.45–1.2 ms to draw (3.4 ms at most the first time); a whole transform there and back, nothing cached, 13–37 ms.
    `--bench-notch` not run (it takes over the notch).

## Extra brightness (2026-10-31)
The owner's request: Vivid (getvivid.app, €10) without another app; Vorssaint's "Extra brightness" felt weaker. Vivid's
promise is "your brightness keys go twice as bright", sustaining 1,000 nits. Display/ExtraBrightness.swift:
- How: a 1-point borderless window at the screen's top-left corner (under the panel's rounded corner; shielding level + 1,
  every Space, no clicks, `sharingType = .none`) holds a `CAMetalLayer` (rgba16Float, extended linear sRGB,
  `wantsExtendedDynamicRangeContent`) cleared to 1.6 — brighter than white — drawn once. That puts the display in HDR
  (EDR) mode: macOS raises the backlight and dims ordinary content to match, and the headroom
  (`maximumExtendedDynamicRangeColorComponentValue`, peak ÷ white) goes above 1 (on this Mac 1 → 8.4 within ~2 s, and it
  stays without redraws). Then the display's gamma table (`CGSetDisplayTransferByTable`, captured once at start) is
  multiplied by the boost, so ordinary content uses the headroom. Nothing covers the screen — unlike Vorssaint's
  full-screen multiply overlay, whose changelog shows it covering the admin password prompt and blanking Mission Control
  thumbnails — and macOS restores the gamma table itself when Ditto quits or crashes. Technique as in BrightIntosh
  (github.com/niklasr22/BrightIntosh, GPL-3.0: its gamma technique and its 1-point HDR trigger); the code is our own.
- Boost (`ExtraBrightness.boost`): 1 + strength (Settings slider 10–100 %, default 100 % = 2×, Vivid's "twice as
  bright") at every brightness-key step, held to headroom × 1000/1600 so white never passes 1,000 nits (the XDR panels'
  sustained full-screen maximum; peak 1,600) — with the keys at the top (headroom ~2.66 on 600-nit-SDR models such as
  this M4 Pro) that's ~1.66×; when auto-brightness already drives white to 1,000 nits outdoors (headroom 1.6), none; never
  past the headroom, so nothing clips. None while the display isn't in HDR mode (headroom ≤ 1.05). BrightIntosh instead
  gives ~1.5× at the top tapering lower down, which is why it (and Vorssaint's) read weaker.
- Running: a loop on the main actor, only while on or fading — 16 ms steps while the boost moves (0.04 a step: ~0.4 s
  from 1× to 2×; straight down if the headroom drops under the boost), else a 0.4 s look at the headroom (it follows the
  brightness keys and auto-brightness); every 2 s the gamma table is read back and set again if something reset it
  (wake-up, display change; logged the first 3 times). HDR mode not back within 4 s (not while the display sleeps):
  the trigger is brought forward and drawn again. Screen changes, wake-ups and session switches re-sync the displays. Off:
  fades to 1, hands the table back (`CGDisplayRestoreColorSyncSettings`) and closes the trigger.
- Displays (`canBoost`): the built-in panel when its potential headroom is ≥ 4 (XDR reports 16), or an external
  "Pro Display XDR" / "Studio Display XDR".
- Interface: Settings → "Extra brightness" under the mascot row (switch; "Now 1.8× · never past 1,000 nits", "… held at
  1,000 nits, the most the screen sustains", "Starting…", or "Needs an XDR display" with the switch disabled; while on,
  a strength slider with sun icons and "1.8×"), all four languages. Quick switch: a sun in the panel's footer beside the
  sound toggle, sun yellow (`ExtraBrightness.tint`) while on — the band had no room for a sixth icon (it squeezed
  History to "His…"). UserDefaults `clawdio.extraBrightness`, `clawdio.extraBrightnessStrength`. Log lines "extra
  brightness: …".
- Turn Vorssaint's own Extra Brightness off if it is ever switched on: the two would stack.
- Debug: `Clawdio --brightness-selftest` (debug builds; 16 checks: the boost rules, then on this Mac's display the
  trigger's HDR mode, a 1.03× table set / read back / handed back, and the engine itself at 5 % — fade to 1.05×, a reset
  by "the system" boosted again within 2 s, off hands the table back; the setting is put back). `--snapshot` writes
  settings-full.png (the whole Settings page; the panel shows only its top); CLAWDIO_BRIGHTNESS=on|held shows it on.
  `ImageRenderer` can't draw AppKit switches and sliders (placeholders in the PNG).

- Claude's 7-day limit back (2026-11-04, the owner: "it has returned"). Hidden since 2026-10-13 (the Team plan had
  no weekly limit); the usage API reports it again (`seven_day`, and `weekly_all` in `limits`: 13 %, resetting
  Saturday). The panel shows "Weekly" again between Session and Fable, from the usage API (percent, reset, the API's
  severity: the window's own, else `weekly_all`'s) and from the fallbacks, which read it all along (the desktop app's
  samples, the status line file, Claude Code pings) but whose row was dropped (`UsageSnapshot.hiddenRows` now holds only
  Opus and Sonnet, still absent on this plan). The notch shows both at once (the owner: "I need both, simultaneously"):
  Settings → Notch bar's chips (Claude 5h, Claude 7d, Codex's windows when followed) now pick one or two bars — a tap
  adds or removes one, a third replaces the second, the last one stays; stored "session,weekly" (one id as before).
  Two chosen: both rows are theirs, always (`UsageModel.notchBarsArePair`) — the task timer then shows only in the
  hover card, and the session dots too; one chosen: as before (with both agents followed, the other agent's bar under
  it). The owner's notch set to 5h + 7d. The pace forecast and 80/95 % alerts stay on the 5-hour window. Debug:
  `Clawdio --usage-once` (one reading of the usage API: every window and limit, kind, percent, reset, severity; numbers
  only); `--pace-selftest` has 3 more checks (the 7 days read with reset and severity, its place, kept from fallbacks);
  `--codex-selftest` 5 more (81: two bars chosen, alone, with both agents, one not usable).

## Ping guard / AWDL (2026-11-12)
The owner's request: "i have an app ping warden which i use to stop the mac airdrop so it wont lag spike my geforce
now. i want you to implement its functionality in the ditto app next to the brightness toggle as it became a paid app".
Ping Warden turns off `awdl0`, the AirDrop / AirPlay / Handoff radio, whose channel hopping lag-spikes Wi-Fi while cloud
gaming. Network/AWDLGuard.swift (app side) and Sources/DittoAWDLHelper/main.swift (a second executable target):
- How: lowering `awdl0` needs root and macOS keeps raising it again, so something root must watch and lower it again.
  `SMAppService.daemon` doesn't work for an ad-hoc-signed app, so a tiny root LaunchDaemon (DittoAWDLHelper) is
  installed once, through macOS's own admin-password dialog, the first time the switch is turned on, and is driven by a
  control file Ditto writes. Same approach as the MIT-licensed oliverames/ping-warden and james-howard/AWDLControl
  (routing-socket monitor + SIOCSIFFLAGS); the code is written from scratch.
- Helper (`DittoAWDLHelper --version` | `--status` | `--control <path> [--dry-run]`): "block?" is recomputed from the
  control file whenever something pokes it — block iff the file exists, is valid (line 1 the app's PID > 1, line 2 its
  absolute executable path) and that process is alive (`kill(pid, 0)` and `proc_pidpath` equal to line 2: a reused PID
  after a crash doesn't count). Root reads the user's file defensively: `open(O_NOFOLLOW|O_NONBLOCK)`, a regular file of
  at most 2 KB, bounded read; it never writes, deletes or follows a link there. Blocking is `ifconfig awdl0 down`
  (`SIOCGIFFLAGS`, clear `IFF_UP`, `SIOCSIFFLAGS`; no awdl0 = nothing to do). While blocking, a `PF_ROUTE` socket
  (256 KB buffer, drained on each wake-up) says "look now" on any `RTM_IFINFO` and the real flags are read again and
  lowered again if up. A vnode watch on the control file's folder makes the toggle instant; a timer looks every 5 s
  while blocking (also catches the app's death), every 30 s idle (also re-watches the folder if it was missing or
  replaced); the routing socket is closed while idle, so the helper costs nothing then. It brings awdl0 back up only if
  it took it down: marker `/var/run/dev.clawdio.notch.awdl-lowered`, made before lowering, removed after restoring; at
  start, a marker with intent "allow" is restored (crash recovery); SIGTERM / SIGINT restore, then exit 0. `--dry-run`
  (any user) does everything but the `SIOCSIFFLAGS` write and says what it would do. Log (stderr): state changes only —
  start, "intent: block (…)", "intent: allow (…), N interventions", "lowered awdl0" (the first time in a block),
  "restored awdl0", errors at most once a minute per kind; never every re-lowering.
- App: the switch on → if the helper isn't ready (installed binary answering `--version` with
  `AWDLGuard.expectedHelperVersion` = 1 — a version number, not the bytes: rebuilds don't ask again — and the installed
  plist's ProgramArguments holding this user's control path), `osascript` runs `do shell script … with prompt … with
  administrator privileges` off the main actor: `install` the helper from Contents/Helpers (a `swift build` run: the
  sibling `DittoAWDLHelper`) to /Library/PrivilegedHelperTools root:wheel 755, the plist (made with
  `PropertyListSerialization`, staged in a temp file) to /Library/LaunchDaemons root:wheel 644, `launchctl bootout`
  (failure ignored), 1 s, `launchctl bootstrap system` (once more after 2 s: error 5 right after a bootout). Cancelled
  (-128) → stays off, nothing shown; failed → stays off, "The helper couldn't be installed". Then the control file
  (PID + `Bundle.main.executablePath`, atomic write). Off → the file is removed. Launch: on and the helper ready → the
  file is written again with the new PID; on but not ready → shown off (no prompt at launch). Quit
  (`applicationWillTerminate` → `shutdown()`) removes the file and keeps the setting, so it resumes next launch; a crash
  is caught by the helper's PID check. While on, a 3 s main-actor loop reads awdl0's flags (no root) for Settings.
- Interface: Settings → "Ping guard" right under Extra brightness (switch; "Turns off AirDrop/AirPlay (AWDL) to stop
  ping spikes · the first time asks for your password once…", "Starting…", "AWDL off · AirDrop, AirPlay and Handoff
  paused", "The helper couldn't be installed · try again", or "No AWDL interface on this Mac" with the switch disabled),
  all four languages, the password dialog's reason too. Quick switch: a game controller in the panel's footer between
  the sun and the speaker, green (`AWDLGuard.tint`) while on, dimmed while installing. UserDefaults `clawdio.awdlGuard`.
  Files: control `~/Library/Application Support/Clawdio/awdl-block`; helper
  `/Library/PrivilegedHelperTools/dev.clawdio.notch.awdl-helper`; LaunchDaemon
  `/Library/LaunchDaemons/dev.clawdio.notch.awdl-helper.plist` (label `dev.clawdio.notch.awdl-helper`, RunAtLoad,
  KeepAlive, ProcessType Interactive); helper log `/var/log/dev.clawdio.notch.awdl-helper.log`. Log: "awdl guard: …".
- Build: scripts/build-app.sh copies `.build/release/DittoAWDLHelper` to Contents/Helpers and signs it before the
  bundle (`codesign --verify --deep --strict` passes).
- Removing the helper by hand: `sudo launchctl bootout system/dev.clawdio.notch.awdl-helper;
  sudo rm /Library/LaunchDaemons/dev.clawdio.notch.awdl-helper.plist /Library/PrivilegedHelperTools/dev.clawdio.notch.awdl-helper`
  (bootout sends SIGTERM: awdl0 comes back if the helper had lowered it).
- Debug: `Clawdio --awdl-selftest` (debug builds; 19 checks, no root, nothing installed, no interface changed: control
  file round-trip and refusals, the plist parsed back with a control path holding a space and an apostrophe, a nasty
  path through `/bin/sh` and through osascript, the install script's sh syntax, the whole AppleScript compiled with
  `osacompile` (not run), awdl0's flag against `getifaddrs`, the helper's `--version` and its refusal without root, then
  a `--dry-run` daemon on a temp folder: allow, block within ~0.02 s of the file appearing, allow when it's gone, still
  allow for a dead PID, clean exit 0 on SIGTERM).

## Final numbers (2026-10-15)

60 s windows, this session busy (mascot working), averages with the highest second in brackets.
- Bender, probe builds (same code + debug switches, no usage requests, nobody touching the notch): before 12.0 % (28.6)
  and 10.3 % (25.4); after 6.8 % (12.4), 5.8 % (15.4), 5.9 % (16.7, 90 s). Cache off, same new build: 8.8 % (23.3).
- Bender, release builds (the installed app vs this one, alternating): before 11.4 % (33.5), 8.6 % (36.7); after 9.7 %
  (50.8) and 9.9 % (41.0) — but medians 6.8 / 7.5 % against 10.0 / 7.8: the owner was poking and hovering the mascot in
  parts of the "after" windows (Ditto's log shows the pokes); those stretches ran 15–50 %. Hovering was then trimmed
  (eyes-following frames drawn live instead of cached; the hover card's spinner on a plain timer).
- Clawd: probe 11.5 % (65.2) and 7.8 % (15.5) → 8.2 % (17.2) and 7.3 % (25.7); release 7.5 % (48.1) → 6.2 % (14.9).
- Memory footprint (release, after a minute): Bender 143–341 MB → 95 MB; Clawd 71 → 50 MB.
- One-off at launch: the burst animation (6.4 s at the display's rate) and the token stats' first pass (~2.5 s Claude,
  ~2 s CPU / 5 s wall for 30 days of Codex rollouts through zstd).

Mascot on its own layer (later on 2026-10-15; probe builds, 60 s after a 25–45 s warm-up, this session working, Claude
followed, average with the highest second in brackets; old and new build alternating):
- Bender: before 5.1 % (18.2), 6.7 % (24.1), 6.3 % (20.1); after 3.5 % (11.1), 3.7 % (8.8). A fourth "after" run, 10.0 %
  (32.9), had ~15 clicks on the mascot, hovers and the panel opened during it (`you.*` in its probe lines): left out.
- K-9: before 6.5 % (18.4), 8.6 % (32.5); after 3.6 % (18.1, one second of first-time frame drawing), 3.5 % (9.5).
- Main thread busy: 3.9–6.8 % → 2.6–3.4 %; frames on the main thread: `view.mascot` 8–10/s → 0 (the layer plays them),
  `view.reel` ~1.3/s.
- Mascot idle (runs made while Settings → Agents was on Codex only): Bender 4.0 → 3.3 %, K-9 4.0 → 2.7 %.
- Chat and Cowork sessions (checked 2026-11-01, not added by the owner's choice): Ditto doesn't follow them and can't
  without watching the Claude app's window. Chat lives on Anthropic's servers (readable only with the claude.ai login);
  Cowork runs in the desktop app's VM (vm_bundles/claudevm.bundle, transcripts inside sessiondata.img; the app's main.log
  reports "Loaded 0 persisted sessions" on this Mac); the desktop logs record only Code-tab turns (keep-awake "code
  session hold", [CCD]); `GET /v1/code/sessions` lists only Claude Code cloud and `bridge` sessions, no Cowork. The only
  route is an Accessibility watcher on the Claude app (Stop button = working, Allow/Deny = needs you); declined for now
  (permission to re-grant after each ad-hoc-signed install, extra load on the Claude app).
