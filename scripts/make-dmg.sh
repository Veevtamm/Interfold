#!/usr/bin/env bash
# Build Release .app and pack a styled drag-to-Applications DMG (no notarization).
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APP_NAME="Interfold"
PROJECT="$ROOT/Interfold.xcodeproj"
SCHEME="Interfold"
BUILD_DIR="$ROOT/build"
DIST_DIR="$ROOT/dist"
DERIVED="$BUILD_DIR/DerivedData"
STAGE="$BUILD_DIR/dmg-stage"
MOUNT="/Volumes/${APP_NAME}"
RW_DMG="$BUILD_DIR/${APP_NAME}-rw.dmg"
APP_PATH="$DERIVED/Build/Products/Release/${APP_NAME}.app"
DMG_PATH="$DIST_DIR/${APP_NAME}.dmg"
BG_PNG="$BUILD_DIR/dmg-background.png"
VOL_ICNS="$BUILD_DIR/VolumeIcon.icns"
ICONSET_SRC="$ROOT/Interfold/Resources/Assets.xcassets/AppIcon.appiconset"

# Finder window (points) and icon slots — must match generate-background.py.
WIN_W=660
WIN_H=420
ICON_SIZE=128
APP_X=180
APP_Y=200
APPS_X=480
APPS_Y=200

echo "→ Building ${APP_NAME} (Release)…"
xcodebuild \
  -project "$PROJECT" \
  -scheme "$SCHEME" \
  -configuration Release \
  -derivedDataPath "$DERIVED" \
  CODE_SIGN_IDENTITY="-" \
  CODE_SIGNING_ALLOWED=YES \
  CODE_SIGNING_REQUIRED=NO \
  build

if [[ ! -d "$APP_PATH" ]]; then
  echo "error: expected app at $APP_PATH" >&2
  exit 1
fi

echo "→ Preparing DMG assets…"
python3 "$ROOT/scripts/dmg/generate-background.py" "$BG_PNG"

ICONSET="$BUILD_DIR/VolumeIcon.iconset"
rm -rf "$ICONSET"
mkdir -p "$ICONSET"
cp "$ICONSET_SRC/icon_16x16.png"      "$ICONSET/icon_16x16.png"
cp "$ICONSET_SRC/icon_16x16_2x.png"   "$ICONSET/diana.k@example.org"
cp "$ICONSET_SRC/icon_32x32.png"      "$ICONSET/icon_32x32.png"
cp "$ICONSET_SRC/icon_32x32_2x.png"   "$ICONSET/ivan.p@example.net"
cp "$ICONSET_SRC/icon_128x128.png"    "$ICONSET/icon_128x128.png"
cp "$ICONSET_SRC/icon_128x128_2x.png" "$ICONSET/wendy.h@example.net"
cp "$ICONSET_SRC/icon_256x256.png"    "$ICONSET/icon_256x256.png"
cp "$ICONSET_SRC/icon_256x256_2x.png" "$ICONSET/wendy.h@example.net"
cp "$ICONSET_SRC/icon_512x512.png"    "$ICONSET/icon_512x512.png"
cp "$ICONSET_SRC/icon_512x512_2x.png" "$ICONSET/walt.e@example.net"
iconutil -c icns -o "$VOL_ICNS" "$ICONSET"

echo "→ Staging DMG…"
rm -rf "$STAGE"
mkdir -p "$STAGE" "$DIST_DIR"
cp -R "$APP_PATH" "$STAGE/"
ln -sf /Applications "$STAGE/Applications"

# Extra headroom so Finder can write .DS_Store / .background.
APP_SIZE_MB=$(du -sm "$STAGE" | awk '{print $1}')
DMG_SIZE_MB=$((APP_SIZE_MB + 20))

echo "→ Creating writable DMG…"
if [[ -d "$MOUNT" ]]; then
  hdiutil detach "$MOUNT" -force >/dev/null 2>&1 || true
fi
rm -f "$RW_DMG" "$DMG_PATH"
hdiutil create \
  -volname "$APP_NAME" \
  -srcfolder "$STAGE" \
  -fs HFS+ \
  -fsargs "-c c=64,a=16,e=16" \
  -format UDRW \
  -size "${DMG_SIZE_MB}m" \
  "$RW_DMG"

# Mount under /Volumes so Finder can address disk "Interfold".
DEVICE=$(hdiutil attach -readwrite -noverify -noautoopen "$RW_DMG" \
  | awk 'BEGIN { FS="\t" } /^\/dev\// { print $1; exit }')

cleanup_mount() {
  if [[ -d "$MOUNT" ]]; then
    hdiutil detach "$MOUNT" -force >/dev/null 2>&1 || true
  elif [[ -n "${DEVICE:-}" ]]; then
    hdiutil detach "$DEVICE" -force >/dev/null 2>&1 || true
  fi
}
trap cleanup_mount EXIT

# Wait for Finder to see the volume.
for _ in $(seq 1 50); do
  [[ -d "$MOUNT" ]] && break
  sleep 0.1
done
if [[ ! -d "$MOUNT" ]]; then
  echo "error: volume did not mount at $MOUNT" >&2
  exit 1
fi

mkdir -p "$MOUNT/.background"
cp "$BG_PNG" "$MOUNT/.background/background.png"

# Bless Finder to apply layout before compress.
echo "→ Laying out Finder window…"
osascript <<EOF
tell application "Finder"
  tell disk "$APP_NAME"
    open
    set current view of container window to icon view
    set toolbar visible of container window to false
    set statusbar visible of container window to false
    set the bounds of container window to {120, 120, $((120 + WIN_W)), $((120 + WIN_H))}
    set viewOptions to the icon view options of container window
    set arrangement of viewOptions to not arranged
    set icon size of viewOptions to $ICON_SIZE
    set text size of viewOptions to 12
    set background picture of viewOptions to file ".background:background.png"
    set position of item "${APP_NAME}.app" of container window to {$APP_X, $APP_Y}
    set position of item "Applications" of container window to {$APPS_X, $APPS_Y}
    update without registering applications
    delay 1
    close
    open
    delay 1
    close
  end tell
end tell
EOF

# Volume icon after Finder layout — some Finder passes drop it if set earlier.
cp "$VOL_ICNS" "$MOUNT/.VolumeIcon.icns"
if command -v SetFile >/dev/null 2>&1; then
  SetFile -a C "$MOUNT"
  SetFile -a V "$MOUNT/.VolumeIcon.icns"
else
  echo "  warning: SetFile not found — volume icon bit may not stick" >&2
fi

if [[ ! -f "$MOUNT/.VolumeIcon.icns" || ! -f "$MOUNT/.background/background.png" ]]; then
  echo "error: DMG assets missing after layout" >&2
  exit 1
fi

sync
hdiutil detach "$MOUNT"
trap - EXIT

echo "→ Compressing ${DMG_PATH}…"
hdiutil convert "$RW_DMG" -format UDZO -imagekey zlib-level=9 -o "$DMG_PATH"
rm -f "$RW_DMG"

echo "✓ Ready: ${DMG_PATH}"
echo "  Open the DMG and drag ${APP_NAME} into Applications."
