#!/usr/bin/env bash
# Generates docs/screenshot.png, docs/pomodoro.png, and docs/extras.png for README using sanitized DemoData
# (never real quotas, costs, or conversation titles). Requires Pillow.
set -euo pipefail
cd "$(dirname "$0")/.."

WORK="$(mktemp -d -t ditto-shot)"
trap 'rm -rf "$WORK"' EXIT

if [[ -z "${SDKROOT:-}" ]] && [[ "$(xcode-select -p 2>/dev/null)" == "/Library/Developer/CommandLineTools" ]] && [[ -d "/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk" ]]; then
  export SDKROOT="/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk"
fi
swift build
CLAWDIO_DEMO=1 CLAWDIO_NO_USAGE=1 "$(swift build --show-bin-path)/Ditto" --snapshot "$WORK" >/dev/null

mkdir -p docs
python3 - "$WORK" <<'PY'
import sys
from PIL import Image

work = sys.argv[1]

def compose(pill_name: str, panel_name: str, out_path: str) -> None:
    pill = Image.open(f"{work}/{pill_name}.png").convert("RGBA")
    panel = Image.open(f"{work}/{panel_name}.png").convert("RGBA")
    bg = panel.getpixel((0, 0))

    if pill.width > panel.width:
        scale = panel.width / pill.width
        pill = pill.resize((panel.width, max(1, round(pill.height * scale))), Image.LANCZOS)

    top_pad = 24
    gap = 36
    shot = Image.new("RGBA", (panel.width, top_pad + pill.height + gap + panel.height), bg)
    pill_x = (panel.width - pill.width) // 2
    shot.alpha_composite(pill, (pill_x, top_pad))
    shot.alpha_composite(panel, (0, top_pad + pill.height + gap))
    shot.convert("RGB").resize((shot.width // 2, shot.height // 2), Image.LANCZOS).save(out_path)

compose("demo-collapsed", "demo-expanded", "docs/screenshot.png")
compose("pomodoro-collapsed", "pomodoro-expanded-active", "docs/pomodoro.png")

extras = Image.open(f"{work}/demo-extras.png").convert("RGBA")
extras.convert("RGB").resize((extras.width // 2, extras.height // 2), Image.LANCZOS).save("docs/extras.png")
PY

echo "OK → docs/screenshot.png, docs/pomodoro.png, docs/extras.png"
