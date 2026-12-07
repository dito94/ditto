#!/usr/bin/env bash
# Rebuilds Resources/AppIcon.icns from the Ditto robot (UI/Avatar/DittoFigure.swift): the debug build draws every iconset size
# (`Ditto --make-icon`, Debug/IconMaker.swift), iconutil packs them. Also refreshes docs/icon.png (README) and
# writes build/icon-preview.png (each size on light and dark). No network, nothing installed.
#   SDKROOT=/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk ./scripts/make-icon.sh
set -euo pipefail
cd "$(dirname "$0")/.."

WORK="$(mktemp -d -t clawdio-icon)"
trap 'rm -rf "$WORK"' EXIT

if [[ -z "${SDKROOT:-}" ]] && [[ "$(xcode-select -p 2>/dev/null)" == "/Library/Developer/CommandLineTools" ]] && [[ -d "/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk" ]]; then
  export SDKROOT="/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk"
fi
swift build
CLAWDIO_NO_USAGE=1 "$(swift build --show-bin-path)/Ditto" --make-icon "$WORK"
iconutil -c icns "$WORK/AppIcon.iconset" -o Resources/AppIcon.icns
cp "$WORK/AppIcon.iconset/icon_256x256.png" docs/icon.png
mkdir -p build
cp "$WORK/icon-preview.png" build/icon-preview.png

echo "OK → Resources/AppIcon.icns (preview: build/icon-preview.png)"
echo "Installed copy: after ditto, touch /Applications/Ditto.app so Finder and the Dock drop the cached icon."
