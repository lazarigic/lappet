#!/bin/bash
# Builds build/Lappet.app.
#
#   scripts/build.sh             build the app
#   scripts/build.sh --install   build, copy to /Applications and start it
#
# Signing: ad-hoc by default, which is enough to run the app on this Mac. macOS ties the
# permissions you grant (Calendar, Reminders, Location, Camera, Accessibility) to the signature,
# and an ad-hoc signature changes with every build, so you are asked again after each rebuild.
# To keep them, sign with a certificate of your own:
#
#   LAPPET_SIGN_IDENTITY="My Code Signing Cert" scripts/build.sh
#
# (Keychain Access > Certificate Assistant > Create a Certificate, type "Code Signing".)
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

APP_NAME="Lappet"
BUNDLE_ID="com.lazarigic.Lappet"
BUILD="$ROOT/build"
APP="$BUILD/$APP_NAME.app"

echo "▸ Building the Swift app"
swift build -c release
BIN="$(swift build -c release --show-bin-path)/$APP_NAME"

echo "▸ Building the Now Playing helper"
mkdir -p "$BUILD"
clang -dynamiclib -fobjc-arc -O2 -Wall -mmacosx-version-min=14.0 \
    -framework Foundation -o "$BUILD/libLappetMedia.dylib" Helper/LappetMediaBridge.m

echo "▸ Drawing the icon"
if [ ! -f "$BUILD/AppIcon.icns" ] || [ scripts/make_icon.swift -nt "$BUILD/AppIcon.icns" ]; then
    ICONSET="$BUILD/AppIcon.iconset"
    rm -rf "$ICONSET" && mkdir -p "$ICONSET"
    swift scripts/make_icon.swift "$BUILD/icon-1024.png" >/dev/null
    for s in 16 32 128 256 512; do
        sips -z $s $s "$BUILD/icon-1024.png" --out "$ICONSET/icon_${s}x${s}.png" >/dev/null
        d=$((s * 2))
        sips -z $d $d "$BUILD/icon-1024.png" --out "$ICONSET/icon_${s}x${s}@2x.png" >/dev/null
    done
    iconutil -c icns "$ICONSET" -o "$BUILD/AppIcon.icns"
fi

echo "▸ Assembling $APP_NAME.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/$APP_NAME"
cp Resources/Info.plist "$APP/Contents/Info.plist"
cp "$BUILD/AppIcon.icns" "$APP/Contents/Resources/AppIcon.icns"
cp "$BUILD/libLappetMedia.dylib" "$APP/Contents/Resources/libLappetMedia.dylib"
cp Helper/lappet-media.pl "$APP/Contents/Resources/lappet-media.pl"
for lproj in Resources/*.lproj; do
    cp -R "$lproj" "$APP/Contents/Resources/"
done

SIGN_ID="${LAPPET_SIGN_IDENTITY:--}"
if [ "$SIGN_ID" = "-" ]; then
    echo "▸ Signing (ad-hoc)"
else
    echo "▸ Signing ($SIGN_ID)"
fi
codesign --force --sign "$SIGN_ID" "$APP/Contents/Resources/libLappetMedia.dylib"
codesign --force --sign "$SIGN_ID" --identifier "$BUNDLE_ID" "$APP"
codesign --verify --deep "$APP"

echo "✓ Built $APP"
echo "  Try it with sample data:  open \"$APP\" --args --demo"

if [ "${1:-}" = "--install" ]; then
    # /Applications when this account may write there, otherwise the personal Applications folder.
    INSTALL_DIR="/Applications"
    if [ ! -w "$INSTALL_DIR" ]; then
        INSTALL_DIR="$HOME/Applications"
        mkdir -p "$INSTALL_DIR"
    fi
    DEST="$INSTALL_DIR/$APP_NAME.app"
    echo "▸ Installing to $INSTALL_DIR"
    if [ -d "$DEST" ]; then
        EXISTING="$(defaults read "$DEST/Contents/Info" CFBundleIdentifier 2>/dev/null || true)"
        if [ "$EXISTING" != "$BUNDLE_ID" ]; then
            echo "✗ $DEST belongs to another app ($EXISTING). Not replacing it." >&2
            exit 1
        fi
    fi
    # Copy next to the destination first, so a failed copy leaves the installed app as it was.
    STAGED="$INSTALL_DIR/.$APP_NAME.app.new"
    rm -rf "$STAGED"
    cp -R "$APP" "$STAGED"
    codesign --verify --deep "$STAGED"
    if pgrep -x "$APP_NAME" >/dev/null; then
        pkill -x "$APP_NAME" || true
        for _ in 1 2 3 4 5 6 7 8 9 10; do
            pgrep -x "$APP_NAME" >/dev/null || break
            sleep 0.3
        done
    fi
    rm -rf "$DEST"
    mv "$STAGED" "$DEST"
    open "$DEST"
    echo "✓ Installed and started $DEST"
fi
