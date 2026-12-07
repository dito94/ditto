<p align="center"><img src="docs/icon.png" width="128" alt="Ditto icon"></p>

<h1 align="center">Ditto</h1>

<p align="center">
  <a href="https://github.com/dito94/ditto-releases/releases/latest"><img src="https://img.shields.io/github/v/release/dito94/ditto-releases?color=D97757&label=release" alt="Latest release"></a>
  <img src="https://img.shields.io/badge/macOS-14%2B-5A626C" alt="macOS 14 or later">
  <img src="https://img.shields.io/badge/Swift-6-F05138" alt="Swift 6">
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-3E5C9A" alt="MIT license"></a>
</p>

<p align="center">Your <strong>Claude Code</strong>, <strong>Antigravity (Gemini)</strong>, and <strong>Codex</strong> quotas, live agent activity, and a built-in Pomodoro timer — living cleanly inside the MacBook notch.</p>

<p align="center"><img src="docs/avatar.png" width="720" alt="Mascot states in the notch"></p>

<p align="center"><img src="docs/screenshot.png" width="460" alt="Ditto pill in the notch and expanded panel"></p>

<p align="center"><sub>Screenshot with sample data. Based on upstream MIT-licensed <a href="LICENSE">Clawdio</a>.</sub></p>

---

## Download & Install

1. Download the universal **`Ditto-<version>.dmg`** (Apple Silicon + Intel) from the [**Latest Release**](https://github.com/dito94/ditto-releases/releases/latest).
2. Open the `.dmg` and drag **Ditto.app** into **Applications**.
3. **First launch** (ad-hoc signed, not notarized by Apple):
   - Open **Applications**, **Right-click** (or Control-click) **Ditto** → **Open** → **Open**.
   - Or if macOS blocks it, go to **System Settings → Privacy & Security** and click **Open Anyway**, or run once in Terminal:
     ```bash
     xattr -dr com.apple.quarantine /Applications/Ditto.app
     ```

**Requirements:** macOS 14 Sonoma or later (Liquid Glass uses macOS 26+), plus whichever coding agents you track (`claude`, `agy`, and/or `codex`).

---

## Automatic Updates

Ditto includes a built-in, zero-dependency GitHub Releases updater ([`AppUpdater.swift`](Sources/Clawdio/Data/AppUpdater.swift)):

- Checks `https://github.com/dito94/ditto-releases/releases/latest/download/latest.json` on startup and every 6 hours (or manually via **Settings → Updates → Check**).
- Verifies every `.dmg` download against its **SHA-256** checksum and **Ed25519 signature** (`CryptoKit`) using the public key embedded in [`Resources/Info.plist`](Resources/Info.plist).
- Mounts the verified `.dmg`, swaps `Ditto.app` atomically, strips quarantine, and relaunches (or waits if a Pomodoro session is active).
- Can be toggled on/off anytime under **Settings → Updates → Automatic updates**.

---

## Features

### 1. Multi-Agent Quota & Usage Grid
- **Compact 2-column quota bars** in the expanded notch panel:
  - **Claude Code:** `Session` (5h), `Weekly` (7d), and `Fable` (when present) with live reset countdowns and 5-hour pace forecast.
  - **Antigravity / Gemini:** Live remaining quota (`% left`) and reset countdowns read via `agy usage --json` for both **Gemini** (`5h` & `Weekly`) and **AGY 3P** (Antigravity's shared third-party model pool).
  - **Codex:** Plan and window limits read from `codex app-server` and local rollouts.
- **Notch pill wings:** Show your selected quota bars, live task timer, or active Pomodoro round dots + countdown, alongside an animated mascot reacting to your active agent sessions.
- **30-day analytics:** Stacked daily cost/token bar chart, per-project breakdown, and conversation history threads.

### 2. Promethee-Style Pomodoro Timer
Click the **tomato icon** in the top toolbar of the expanded notch panel:
- **Presets:** `25 min focus, 5 break`, `50 min focus, 10 break`, or `Set your own` (custom focus/break minutes and 1–8 rounds).
- **Visual HUD:** Large `MM:SS` countdown, Pause/Stop controls, segmented round progress bar (white for focus, green for breaks, amber when paused), next-transition timestamp (`Break at HH:MM` / `Focus at HH:MM`), daily rounds & focus summary, and phase chimes + mascot speech bubbles.
- **Notch integration:** While active, the collapsed notch wing displays compact round dots (`• • ▬ ·`) and the live `MM:SS` countdown (tapping opens straight to the Pomodoro view), and hovering the pill shows the active session summary.

### 3. Extras & Mascots
- **25+ pixel-art & vector mascots** (Clawd, Clippy, Rocky, Pac-Man, Bender, WALL-E, HAL 9000, etc.) with activity poses, eye tracking, and speech bubbles.
- **XDR Extra Brightness** toggle and **Ping Guard** (optional AWDL toggle for cloud gaming).
- Works on MacBooks with a notch or simulates a clean menu-bar pill on non-notch displays.

---

## Data & Privacy

- **Local-first:** Session transcripts (`~/.claude/projects/`), Codex rollouts, and Antigravity SQLite conversation DBs (`~/.gemini/antigravity/conversations/`) are read locally and never uploaded.
- **Claude quota:** Uses the existing Claude Code OAuth token from macOS Keychain (`Claude Code-credentials`) to query `api.anthropic.com/api/oauth/usage`.
- **Antigravity & Codex quotas:** Query their respective local CLIs (`agy usage --json` and `codex app-server`).
- **Updates:** Fetches `latest.json` and signed `.dmg` releases from `github.com/dito94/ditto-releases` only. No telemetry or analytics.

---

## Building & Releasing from Source

Plain Swift package (AppKit + SwiftUI, no Xcode project):

```bash
# Debug build & run
SDKROOT=/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk swift build
.build/debug/Clawdio

# Run self-tests
.build/debug/Clawdio --pomodoro-selftest
.build/debug/Clawdio --antigravity-selftest
.build/debug/Clawdio --updater-selftest

# Build release app bundle (auto-selects MacOSX26.5.sdk when CommandLineTools lacks SwiftUIMacros)
./scripts/build-app.sh

# Build universal (arm64 + x86_64) DMG
./scripts/make-dmg.sh

# Build, sign (Ed25519), and publish a new release to GitHub Releases
./scripts/release.sh 0.2.4 --notes "What changed"
```

> **Note:** Private release signing keys live outside the repository (default `~/Library/Application Support/Clawdio/release-signing.key`, `chmod 600`) and must never be committed.

---

## License

MIT — see [LICENSE](LICENSE).
