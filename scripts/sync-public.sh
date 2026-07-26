#!/usr/bin/env bash
# Sync a clean snapshot from this development repo to the public Interfold repo.
# Does not copy git history — one (or more) clean commits on github.com/Veevtamm/Interfold.
#
# Usage:
#   ./scripts/sync-public.sh              # sync + push
#   ./scripts/sync-public.sh --dry-run    # show rsync only
#   PUBLIC_DIR=~/src/Interfold ./scripts/sync-public.sh
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
PUBLIC_REPO="${PUBLIC_REPO:-Veevtamm/Interfold}"
PUBLIC_DIR="${PUBLIC_DIR:-$ROOT/../Interfold}"
DRY_RUN=0

for arg in "$@"; do
  case "$arg" in
    --dry-run) DRY_RUN=1 ;;
    -h|--help)
      sed -n '2,12p' "$0"
      exit 0
      ;;
  esac
done

if ! command -v gh >/dev/null 2>&1; then
  echo "error: GitHub CLI (gh) required — https://cli.github.com" >&2
  exit 1
fi

if [[ ! -d "$PUBLIC_DIR/.git" ]]; then
  echo "→ Cloning $PUBLIC_REPO into $PUBLIC_DIR…"
  mkdir -p "$(dirname "$PUBLIC_DIR")"
  gh repo clone "$PUBLIC_REPO" "$PUBLIC_DIR"
fi

echo "→ Syncing files → $PUBLIC_DIR"
RSYNC_FLAGS=(-a --delete)
if [[ "$DRY_RUN" -eq 1 ]]; then
  RSYNC_FLAGS+=(--dry-run --itemize-changes)
fi

rsync "${RSYNC_FLAGS[@]}" \
  --exclude '.git/' \
  --exclude '.DS_Store' \
  --exclude '.cursor/' \
  --exclude '.derivedData/' \
  --exclude 'DerivedData/' \
  --exclude 'build/' \
  --exclude 'dist/' \
  --exclude '.tmp-*.png' \
  --exclude 'xcuserdata/' \
  --exclude '*.xcuserstate' \
  --exclude '.swiftpm/' \
  "$ROOT/" "$PUBLIC_DIR/"

if [[ "$DRY_RUN" -eq 1 ]]; then
  echo "✓ Dry run only — no commit"
  exit 0
fi

VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$ROOT/Interfold/Info.plist" 2>/dev/null || echo "0.0.0")"

cd "$PUBLIC_DIR"
git add -A
if git diff --cached --quiet; then
  echo "✓ Public repo already up to date"
  exit 0
fi

git commit -m "$(cat <<EOF
chore: sync ${VERSION}

Clean snapshot from development (no private history).
EOF
)"

git push -u origin HEAD
echo "✓ Pushed to https://github.com/${PUBLIC_REPO}"
