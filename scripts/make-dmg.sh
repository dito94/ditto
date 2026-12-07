#!/usr/bin/env bash
# Builds dist/Ditto.dmg to hand to someone else: a universal app (Apple Silicon + Intel), an Applications shortcut
# and "Read me first.txt". Ad-hoc signed (no Developer ID here), so the first launch needs the steps in the read-me.
set -euo pipefail
cd "$(dirname "$0")/.."
export SDKROOT="${SDKROOT:-/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk}"

WORK="$(mktemp -d -t clawdio-dmg)"
trap 'rm -rf "$WORK"' EXIT

# Both architectures build into the same products folder: build one, set it aside, then the other.
for ARCH in arm64 x86_64; do
  swift build -c release --triple "$ARCH-apple-macosx14.0" >/dev/null
  cp "$(swift build -c release --triple "$ARCH-apple-macosx14.0" --show-bin-path)/Clawdio" "$WORK/Clawdio-$ARCH"
done
lipo -create "$WORK/Clawdio-arm64" "$WORK/Clawdio-x86_64" -output "$WORK/Clawdio"

# Same bundle as build-app.sh, with the universal binary.
./scripts/build-app.sh >/dev/null
APP="$WORK/stage/Ditto.app"
mkdir -p "$WORK/stage"
ditto build/Ditto.app "$APP"
cp "$WORK/Clawdio" "$APP/Contents/MacOS/Ditto"
codesign --force --sign "${SIGN_IDENTITY:--}" "$APP"
ln -s /Applications "$WORK/stage/Applications"
cp scripts/dmg-readme.txt "$WORK/stage/Read me first.txt"

mkdir -p dist
rm -f dist/Ditto.dmg dist/Clawdio.dmg
hdiutil create -volname "Ditto" -srcfolder "$WORK/stage" -fs HFS+ -format UDZO -ov dist/Ditto.dmg >/dev/null
echo "OK → dist/Ditto.dmg ($(lipo -archs "$APP/Contents/MacOS/Ditto"))"
# The normal build is arm64 again (the products folder now holds the last architecture built).
swift build -c release >/dev/null
