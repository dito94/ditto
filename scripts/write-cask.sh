#!/usr/bin/env bash
# Writes the Homebrew cask for Ditto. Shared by local packaging and GitHub releases.
# ./scripts/write-cask.sh <version> <sha256> <url> <homepage> <output.rb>
set -euo pipefail
VERSION="$1" SHA="$2" URL="$3" HOMEPAGE="$4" OUT="$5"

mkdir -p "$(dirname "$OUT")"
cat > "$OUT" <<RUBY
cask "ditto" do
  version "$VERSION"
  sha256 "$SHA"

  url "$URL"
  name "Ditto"
  desc "Claude Code, Codex, and Antigravity quota + Pomodoro timer in the MacBook notch"
  homepage "$HOMEPAGE"

  depends_on macos: :sonoma

  app "Ditto.app"

  # Ad-hoc signed build: strip quarantine so Launchpad opens it cleanly.
  postflight_steps do
    run "/usr/bin/xattr", args: ["-dr", "com.apple.quarantine", "/Applications/Ditto.app"]
  end

  uninstall quit: "dev.clawdio.notch"

  zap trash: "~/Library/Preferences/dev.clawdio.notch.plist"
end
RUBY
