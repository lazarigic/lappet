#!/bin/bash
# Builds build/Lappet.app.
#
#   scripts/build.sh             build the app
#   scripts/build.sh --install   build, copy to /Applications and start it
#   scripts/build.sh --universal build for Apple Silicon and Intel (scripts/release.sh uses this)
#
# Signing: ad-hoc by default, which is enough to run the app on this Mac. macOS ties the
# permissions you grant (Calendar, Reminders, Location, Camera, Accessibility) to the signature,
# and an ad-hoc signature changes with every build, so you are asked again after each rebuild.
# To keep them, sign with a certificate of your own:
#
#   LAPPET_SIGN_IDENTITY="My Code Signing Cert" scripts/build.sh
#
# (Keychain Access > Certificate Assistant > Create a Certificate, type "Code Signing".)
# A "Developer ID Application" certificate also turns on the hardened runtime and a secure
# timestamp, which notarization requires. See scripts/release.sh.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

APP_NAME="Lappet"
BUNDLE_ID="com.lazarigic.Lappet"
BUILD="$ROOT/build"
APP="$BUILD/$APP_NAME.app"

INSTALL=0
ARCHS=()
for option in "$@"; do
    case "$option" in
        --install) INSTALL=1 ;;
        --universal) ARCHS=(--arch arm64 --arch x86_64) ;;
        *) echo "✗ Unknown option: $option" >&2; exit 2 ;;
    esac
done
# macOS ships bash 3.2, where "set -u" rejects an empty array: hence ${ARCHS[@]+...} below.

echo "▸ Building the Swift app"
swift build -c release ${ARCHS[@]+"${ARCHS[@]}"}
BIN="$(swift build -c release ${ARCHS[@]+"${ARCHS[@]}"} --show-bin-path)/$APP_NAME"

echo "▸ Building the Now Playing helper"
mkdir -p "$BUILD"
HELPER_ARCHS=()
if [ "${#ARCHS[@]}" -gt 0 ]; then HELPER_ARCHS=(-arch arm64 -arch x86_64); fi
clang ${HELPER_ARCHS[@]+"${HELPER_ARCHS[@]}"} -dynamiclib -fobjc-arc -O2 -Wall -mmacosx-version-min=14.0 \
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
SIGN_FLAGS=()
APP_FLAGS=()
case "$SIGN_ID" in
    "Developer ID Application"*)
        SIGN_FLAGS=(--options runtime --timestamp)
        APP_FLAGS=(--entitlements Resources/Lappet.entitlements)
        ;;
esac
codesign --force --sign "$SIGN_ID" ${SIGN_FLAGS[@]+"${SIGN_FLAGS[@]}"} \
    "$APP/Contents/Resources/libLappetMedia.dylib"
codesign --force --sign "$SIGN_ID" ${SIGN_FLAGS[@]+"${SIGN_FLAGS[@]}"} ${APP_FLAGS[@]+"${APP_FLAGS[@]}"} \
    --identifier "$BUNDLE_ID" "$APP"
codesign --verify --deep "$APP"

echo "✓ Built $APP"
echo "  Try it with sample data:  open \"$APP\" --args --demo"

if [ "$INSTALL" = 1 ]; then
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
