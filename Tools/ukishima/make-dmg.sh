#!/bin/zsh
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 Jakob Benkner, based on Vorssaint's make-dmg.sh

# Packages the built app into dist/Ukishima-<version>.dmg: a window with the
# drawn island behind it, the app, an arrow and the Applications folder.
# Run ./build.sh first, then: zsh Tools/ukishima/make-dmg.sh
set -euo pipefail
cd "$(dirname "$0")/../.."

APP_NAME="Ukishima"
APP="build/stage/$APP_NAME.app"
VOLUME="$APP_NAME"
ART="Tools/ukishima/dmg"
STAGING=""
WORK=""
MOUNT=""

cleanup() {
    if [[ -n "$MOUNT" ]]; then
        hdiutil detach "$MOUNT" -quiet 2>/dev/null || hdiutil detach "$MOUNT" -force -quiet 2>/dev/null || true
    fi
    [[ -n "$STAGING" ]] && rm -rf "$STAGING"
    [[ -n "$WORK" ]] && rm -rf "$WORK"
}
trap cleanup EXIT

if [[ ! -d "$APP" ]]; then
    echo "✗ $APP fehlt: zuerst ./build.sh ausführen" >&2
    exit 1
fi
xattr -cr "$APP"
codesign --verify --deep --strict "$APP"

VERSION="$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' "$APP/Contents/Info.plist")"
OUT="dist/$APP_NAME-$VERSION.dmg"

echo "▸ Hintergrund (1x und 2x) zusammenführen…"
mkdir -p build
tiffutil -cathidpicheck "$ART/background.png" "$ART/background@2x.png" -out build/dmg-background.tiff >/dev/null

echo "▸ Inhalt vorbereiten…"
STAGING="$(mktemp -d)"
ditto "$APP" "$STAGING/$APP_NAME.app"
xattr -cr "$STAGING/$APP_NAME.app"
codesign --verify --deep --strict "$STAGING/$APP_NAME.app"
ln -s /Applications "$STAGING/Applications"
mkdir "$STAGING/.background"
cp build/dmg-background.tiff "$STAGING/.background/background.tiff"
# The volume shows the app's icon on the desktop and in the sidebar.
ICON="$(/usr/libexec/PlistBuddy -c 'Print CFBundleIconFile' "$APP/Contents/Info.plist" 2>/dev/null || true)"
[[ -n "$ICON" && "$ICON" != *.icns ]] && ICON="$ICON.icns"
if [[ -n "$ICON" && -f "$APP/Contents/Resources/$ICON" ]]; then
    cp "$APP/Contents/Resources/$ICON" "$STAGING/.VolumeIcon.icns"
fi

echo "▸ Beschreibbares Image anlegen…"
WORK="$(mktemp -d)"
RW="$WORK/rw.dmg"
hdiutil detach "/Volumes/$VOLUME" -force 2>/dev/null || true
hdiutil create -volname "$VOLUME" -srcfolder "$STAGING" -fs HFS+ -format UDRW -ov "$RW" >/dev/null
ATTACH_OUTPUT="$(hdiutil attach "$RW" -nobrowse -noautoopen)"
MOUNT="$(printf '%s\n' "$ATTACH_OUTPUT" | awk '/\/Volumes\// {print substr($0, index($0, "/Volumes/")); exit}')"
if [[ -z "$MOUNT" || ! -d "$MOUNT" ]]; then
    echo "✗ Image ließ sich nicht einhängen" >&2
    exit 1
fi
if [[ -f "$MOUNT/.VolumeIcon.icns" ]] && command -v SetFile >/dev/null; then
    SetFile -a C "$MOUNT"
fi
command -v SetFile >/dev/null && SetFile -a V "$MOUNT/.background" 2>/dev/null || true

echo "▸ Fenster einrichten (Symbole, Pfeil, Hintergrund)…"
# The window is 660 x 420 pt; the icons sit where the drawn arrow starts and ends.
osascript <<APPLESCRIPT &
tell application "Finder"
    tell disk "$VOLUME"
        open
        set current view of container window to icon view
        set toolbar visible of container window to false
        set statusbar visible of container window to false
        set the bounds of container window to {200, 120, 860, 568}
        set theOptions to the icon view options of container window
        set arrangement of theOptions to not arranged
        set icon size of theOptions to 128
        set text size of theOptions to 13
        set background picture of theOptions to file ".background:background.tiff"
        set position of item "$APP_NAME.app" of container window to {170, 210}
        set position of item "Applications" of container window to {490, 210}
        -- Hidden files, for anyone who shows them: top left, inside the window, so no scroll bars appear.
        try
            set position of item ".background" of container window to {85, 85}
        end try
        try
            set position of item ".VolumeIcon.icns" of container window to {575, 85}
        end try
        update without registering applications
        delay 1
        close
    end tell
end tell
APPLESCRIPT
STYLE_PID=$!
for _ in {1..30}; do
    kill -0 "$STYLE_PID" 2>/dev/null || break
    sleep 1
done
if kill -0 "$STYLE_PID" 2>/dev/null; then
    kill "$STYLE_PID" 2>/dev/null || true
    echo "  (Fenster-Layout abgebrochen: Finder hat nicht geantwortet)"
else
    wait "$STYLE_PID" || echo "  (Fenster-Layout übersprungen: Finder-Zugriff erlauben und erneut ausführen)"
fi

sync
hdiutil detach "$MOUNT" -quiet || hdiutil detach "$MOUNT" -force -quiet
MOUNT=""

echo "▸ Komprimieren…"
mkdir -p dist
rm -f "$OUT"
hdiutil convert "$RW" -format UDZO -imagekey zlib-level=9 -o "$OUT" -quiet

echo "✓ DMG fertig: $OUT"
