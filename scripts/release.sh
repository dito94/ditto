#!/usr/bin/env bash
# Builds a universal DMG, signs (Ed25519), and optionally publishes a Ditto release to GitHub Releases.
# Usage:
#   ./scripts/release.sh <version> [--dry-run] [--replace] [--notes "Release notes"]
set -euo pipefail
cd "$(dirname "$0")/.."

if [[ $# -lt 1 ]]; then
  echo "Usage: ./scripts/release.sh <version> [--dry-run] [--replace] [--notes \"Release notes\"]" >&2
  exit 1
fi

VERSION="$1"
shift

DRY_RUN=false
REPLACE=false
NOTES=""
while [[ $# -gt 0 ]]; do
  case "$1" in
    --dry-run)
      DRY_RUN=true
      shift
      ;;
    --replace)
      REPLACE=true
      shift
      ;;
    --notes)
      NOTES="${2:?--notes requires a value}"
      shift 2
      ;;
    *)
      echo "Unknown argument: $1" >&2
      exit 1
      ;;
  esac
done

export VERSION
REPO="${DITTO_REPO:-$(/usr/libexec/PlistBuddy -c "Print :DittoUpdateRepo" Resources/Info.plist 2>/dev/null || echo "dito94/ditto-releases")}"
KEY_PATH="${DITTO_SIGNING_KEY:-$HOME/Library/Application Support/Clawdio/release-signing.key}"
TAG="v$VERSION"

ORIG_VERSION="$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" Resources/Info.plist)"
ORIG_BUNDLE_VERSION="$(/usr/libexec/PlistBuddy -c "Print :CFBundleVersion" Resources/Info.plist)"

cleanup() {
  if [[ "$DRY_RUN" == true ]]; then
    /usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $ORIG_VERSION" Resources/Info.plist >/dev/null 2>&1 || true
    /usr/libexec/PlistBuddy -c "Set :CFBundleVersion $ORIG_BUNDLE_VERSION" Resources/Info.plist >/dev/null 2>&1 || true
  fi
}
trap cleanup EXIT

/usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $VERSION" Resources/Info.plist
/usr/libexec/PlistBuddy -c "Set :DittoUpdateRepo $REPO" Resources/Info.plist 2>/dev/null \
  || /usr/libexec/PlistBuddy -c "Add :DittoUpdateRepo string $REPO" Resources/Info.plist

./scripts/build-app.sh >/dev/null

PUB_KEY="$(build/Ditto.app/Contents/MacOS/Ditto --updater-keygen "$KEY_PATH")"
PLIST_PUB_KEY="$(/usr/libexec/PlistBuddy -c "Print :DittoUpdatePublicKey" Resources/Info.plist 2>/dev/null || true)"
if [[ -z "$PLIST_PUB_KEY" ]]; then
  /usr/libexec/PlistBuddy -c "Set :DittoUpdatePublicKey $PUB_KEY" Resources/Info.plist 2>/dev/null \
    || /usr/libexec/PlistBuddy -c "Add :DittoUpdatePublicKey string $PUB_KEY" Resources/Info.plist
elif [[ "$PLIST_PUB_KEY" != "$PUB_KEY" ]]; then
  echo "Warning: Resources/Info.plist DittoUpdatePublicKey differs from $KEY_PATH" >&2
fi

# Build universal DMG (arm64 + x86_64) using the updated Info.plist.
./scripts/make-dmg.sh >/dev/null

mkdir -p dist
DMG="dist/Ditto-$VERSION.dmg"
MANIFEST="dist/latest.json"
rm -f "$DMG" "$MANIFEST" "dist/Ditto-$VERSION.zip"
mv dist/Ditto.dmg "$DMG"

SIGN_JSON="$(build/Ditto.app/Contents/MacOS/Ditto --updater-sign "$KEY_PATH" "$VERSION" "$DMG")"
DOWNLOAD_URL="https://github.com/$REPO/releases/download/$TAG/Ditto-$VERSION.dmg"

python3 - "$VERSION" "$DOWNLOAD_URL" "$SIGN_JSON" "$NOTES" "$MANIFEST" <<'PY'
import json, sys
version, url, sign_json, notes, out_path = sys.argv[1:6]
sig = json.loads(sign_json)
manifest = {
    "version": version,
    "url": url,
    "sha256": sig["sha256"],
    "signature": sig["signature"],
}
if notes:
    manifest["notes"] = notes
with open(out_path, "w") as f:
    json.dump(manifest, f, indent=2)
    f.write("\n")
PY

if [[ "$DRY_RUN" == true ]]; then
  echo "Dry-run complete:"
  echo "  repo:     $REPO"
  echo "  dmg:      $DMG"
  echo "  manifest: $MANIFEST"
  cat "$MANIFEST"
  exit 0
fi

if ! gh repo view "$REPO" >/dev/null 2>&1; then
  gh repo create "$REPO" --public --add-readme --description "Ditto macOS app releases" >/dev/null
fi

if [[ "$(gh repo view "$REPO" --json isEmpty --jq .isEmpty)" == "true" ]]; then
  README_B64="$(printf '# Ditto Releases\n\nSigned macOS releases and update manifests for Ditto.\n' | base64 | tr -d '\n')"
  gh api -X PUT "repos/$REPO/contents/README.md" \
    -f message="Initialize releases repository" \
    -f content="$README_B64" >/dev/null
  sleep 1
fi

if gh release view "$TAG" --repo "$REPO" >/dev/null 2>&1; then
  if [[ "$REPLACE" == true ]]; then
    gh release delete "$TAG" --repo "$REPO" --cleanup-tag --yes >/dev/null
  else
    echo "Release $TAG already exists on $REPO (pass --replace to overwrite)" >&2
    exit 1
  fi
fi

RELEASE_NOTES="${NOTES:-Ditto $VERSION}"
gh release create "$TAG" "$DMG" "$MANIFEST" --repo "$REPO" --title "Ditto $VERSION" --notes "$RELEASE_NOTES"

echo "Published $TAG to https://github.com/$REPO/releases/tag/$TAG"
