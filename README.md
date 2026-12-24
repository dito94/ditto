<p align="center"><img src="docs/icon.png" width="96" alt="Ditto icon"></p>

<h1 align="center">Ditto</h1>

<p align="center">
  <a href="https://github.com/dito94/ditto/releases/latest"><img src="https://img.shields.io/github/v/release/dito94/ditto?color=D97757&label=release" alt="Latest release"></a>
  <img src="https://img.shields.io/badge/macOS-14%2B-5A626C" alt="macOS 14 or later">
  <img src="https://img.shields.io/badge/Swift-6-F05138" alt="Swift 6">
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-3E5C9A" alt="MIT license"></a>
</p>

<p align="center">A lightweight MacBook notch companion for <strong>AI limits</strong>, <strong>Pomodoro focus</strong>, <strong>XDR Extra Brightness</strong>, and <strong>Ping Limiting</strong>.</p>

| AI Limits | Pomodoro | Extra Brightness | Ping Limiting |
| :--- | :--- | :--- | :--- |
| Live **Claude**, **Gemini** (Antigravity), and **Codex** `% used` rings around each logo (or bars), 30-day cost charts, and session status in the notch. | Promethee-style focus & break timer with presets, segmented round bar, and live notch countdown. | Boosts Apple XDR displays up to **2×** brightness (capped at ~1,000 nits sustained) with one click. | Disables `awdl0` (AirDrop/AirPlay radio) while toggle is on to eliminate Wi-Fi ping spikes in games. |

---

## Visual Tour

<table>
  <tr>
    <td align="center" width="50%">
      <strong>AI Limits &amp; Live Agents</strong><br><br>
      <img src="docs/screenshot.png" width="420" alt="Ditto AI limits and live agent status in the notch"><br>
      <sub><b>Claude 5h/7d</b> &amp; <b>Gemini 5h/7d</b> usage rings (<code>% used</code>), resets on hover, click a task to open its app or terminal, pace forecasts, 80&nbsp;%/95&nbsp;% alerts, 30-day chart, and animated notch mascot.</sub>
    </td>
    <td align="center" width="50%">
      <strong>Promethee-Style Pomodoro Timer</strong><br><br>
      <img src="docs/pomodoro.png" width="420" alt="Ditto Pomodoro timer in the notch and expanded panel"><br>
      <sub><b>25/5</b>, <b>50/10</b>, or custom rounds with segmented progress HUD, transition times, and notch wing countdown dots.</sub>
    </td>
  </tr>
</table>

<p align="center"><strong>XDR Extra Brightness &amp; Ping Guard</strong></p>

<p align="center"><img src="docs/extras.png" width="460" alt="Ditto Extra Brightness and Ping Guard controls"></p>

- **Extra Brightness:** Unlocks Apple XDR headroom up to `2×` (up to ~1,000 nits) with an adjustable slider and footer sun quick-toggle.
- **Ping Guard:** Pauses `awdl0` channel hopping to stop Wi-Fi latency spikes during cloud gaming or calls; restores automatically on toggle-off or quit.

---

## Install

1. Download the universal **`Ditto-<version>.dmg`** (Apple Silicon + Intel) from the [**Latest Release**](https://github.com/dito94/ditto/releases/latest).
2. Drag **Ditto.app** to **Applications**.
3. First launch (ad-hoc signed): **Right-click → Open → Open**, or run `xattr -dr com.apple.quarantine /Applications/Ditto.app`.

**Requirements:** macOS 14 Sonoma or later (Liquid Glass uses macOS 26+). Includes built-in **Ed25519 + SHA-256** verified GitHub Releases auto-updates (**Settings → Updates**).

---

## Privacy

- **Local-first:** Claude, Codex, and Antigravity sessions are read locally and never uploaded.
- **Direct CLI & OAuth reads:** Uses your existing local `claude` OAuth token, `agy usage --json`, and `codex app-server`.
- **Zero telemetry:** Network requests go only to Anthropic's usage endpoint and `github.com/dito94/ditto` for updates.

---

<details>
<summary>Building &amp; releasing from source</summary>

```bash
# Debug build & run
SDKROOT=/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk swift build
.build/debug/Ditto

# Self-tests
.build/debug/Ditto --pomodoro-selftest
.build/debug/Ditto --antigravity-selftest
.build/debug/Ditto --updater-selftest
.build/debug/Ditto --qa-selftest      # draws the notch, card and panel in 180 situations and reads them back
.build/debug/Ditto --stress-selftest  # everything at once in a real window

# Release bundle, universal DMG, and signed GitHub Release
./scripts/build-app.sh
./scripts/make-dmg.sh
./scripts/release.sh 0.2.9 --notes "What changed"
```

</details>

MIT — see [LICENSE](LICENSE).
