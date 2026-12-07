#!/usr/bin/env bash
# Builds dist/Ditto-<version>.zip and a local Homebrew cask (file:// URL) in Casks/ditto.rb for install-cask.sh.
set -euo pipefail
cd "$(dirname "$0")/.."

BASE_VERSION="$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" Resources/Info.plist)"
export VERSION="$BASE_VERSION.$(date +%Y%m%d%H%M%S)"

./scripts/build-app.sh >/dev/null
mkdir -p dist
ZIP="dist/Ditto-$VERSION.zip"
rm -f dist/Ditto-*.zip
ditto -c -k --keepParent build/Ditto.app "$ZIP"
SHA="$(shasum -a 256 "$ZIP" | awk '{print $1}')"

./scripts/write-cask.sh "$VERSION" "$SHA" "file://$PWD/$ZIP" "file://$PWD" Casks/ditto.rb

echo "OK → $ZIP"
echo "sha256 $SHA"
