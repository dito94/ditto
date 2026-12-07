#!/usr/bin/env bash
# Installs the local Ditto build into /Applications via a local Homebrew tap (local/ditto).
set -euo pipefail
cd "$(dirname "$0")/.."

./scripts/package.sh

TAP="${DITTO_TAP:-local/ditto}"

brew tap | grep -qx "$TAP" || brew tap-new --no-git "$TAP" >/dev/null
TAP_DIR="$(brew --repository "$TAP")"
mkdir -p "$TAP_DIR/Casks"
cp Casks/ditto.rb "$TAP_DIR/Casks/ditto.rb"

pkill -x Ditto 2>/dev/null || true
if brew list --cask ditto >/dev/null 2>&1; then
  brew upgrade --cask "$TAP/ditto" || brew reinstall --cask "$TAP/ditto"
else
  brew install --cask "$TAP/ditto"
fi

open -a Ditto
echo "Installed: /Applications/Ditto.app"
