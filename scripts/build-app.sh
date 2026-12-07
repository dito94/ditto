#!/usr/bin/env bash
# Build Ditto.app (bundle without Dock icon, ad-hoc signed by default).
# SIGN_IDENTITY="Apple Development: ..." ./scripts/build-app.sh  → stable signature
set -euo pipefail
cd "$(dirname "$0")/.."

if [[ -z "${SDKROOT:-}" ]] && [[ "$(xcode-select -p 2>/dev/null)" == "/Library/Developer/CommandLineTools" ]] && [[ -d "/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk" ]]; then
  export SDKROOT="/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk"
fi

swift build -c release
BIN="$(swift build -c release --show-bin-path)/Ditto"

APP="build/Ditto.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"
cp "$BIN" "$APP/Contents/MacOS/Ditto"
cp Resources/Info.plist "$APP/Contents/Info.plist"
if [[ -n "${VERSION:-}" ]]; then   # version de release (scripts/release.sh, scripts/package.sh)
  /usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $VERSION" -c "Set :CFBundleVersion $VERSION" "$APP/Contents/Info.plist"
fi
mkdir -p "$APP/Contents/Resources"
cp -R Resources/Fonts "$APP/Contents/Resources/Fonts"   # Monocraft (SIL OFL) + sa licence
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"   # généré par scripts/make-icon.sh
# Assistant root du garde-ping (AWDLGuard l'installe comme LaunchDaemon) : signé avant le bundle.
mkdir -p "$APP/Contents/Helpers"
cp "$(dirname "$BIN")/DittoAWDLHelper" "$APP/Contents/Helpers/DittoAWDLHelper"
codesign --force --sign "${SIGN_IDENTITY:--}" "$APP/Contents/Helpers/DittoAWDLHelper"
codesign --force --sign "${SIGN_IDENTITY:--}" "$APP"

echo "OK → $APP"
echo "Lancer : open $APP"
