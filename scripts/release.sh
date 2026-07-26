#!/usr/bin/env bash
# Build DMG and publish a GitHub Release (unsigned; no notarization).
# Usage:
#   ./scripts/release.sh           # version from Interfold/Info.plist
#   ./scripts/release.sh 0.7.0     # override tag version (plist unchanged)
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
PLIST="$ROOT/Interfold/Info.plist"
DMG_PATH="$ROOT/dist/Interfold.dmg"
REPO="${GITHUB_REPOSITORY:-Veevtamm/Interfold}"

if ! command -v gh >/dev/null 2>&1; then
  echo "error: GitHub CLI (gh) required — https://cli.github.com" >&2
  exit 1
fi

if ! gh auth status >/dev/null 2>&1; then
  echo "error: not logged in to GitHub CLI — run: gh auth login" >&2
  exit 1
fi

plist_version() {
  /usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$PLIST"
}

VERSION="${1:-$(plist_version)}"
VERSION="${VERSION#v}"
TAG="v${VERSION}"

if [[ -z "$VERSION" ]]; then
  echo "error: empty version" >&2
  exit 1
fi

if gh release view "$TAG" --repo "$REPO" >/dev/null 2>&1; then
  echo "error: release $TAG already exists on $REPO" >&2
  exit 1
fi

echo "→ Publishing Interfold $VERSION ($TAG) to $REPO"
"$ROOT/scripts/make-dmg.sh"

if [[ ! -f "$DMG_PATH" ]]; then
  echo "error: expected DMG at $DMG_PATH" >&2
  exit 1
fi

NOTES="$(cat <<EOF
## Interfold ${VERSION}

1. Open **Interfold.dmg**
2. Drag **Interfold** into **Applications**

First open: if macOS blocks the app, right-click → **Open** (builds are unsigned until Developer ID + notarization).
EOF
)"

echo "→ Creating GitHub release ${TAG}…"
gh release create "$TAG" "$DMG_PATH" \
  --repo "$REPO" \
  --title "Interfold ${VERSION}" \
  --notes "$NOTES" \
  --latest

echo "✓ Released: https://github.com/${REPO}/releases/tag/${TAG}"
