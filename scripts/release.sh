#!/bin/bash
# Builds the files of a GitHub release into build/release:
#
#   Lappet-<version>.zip   the download for this version
#   Lappet.zip             the same file under a name that never changes, so
#                          releases/latest/download/Lappet.zip always works
#   SHA256SUMS             checksums of both, which install.sh verifies
#
#   scripts/release.sh
#
# The version is CFBundleShortVersionString in Resources/Info.plist. Nothing is uploaded: the
# script ends by printing the command that publishes the release.
#
# Signing is ad-hoc unless you supply a Developer ID (a paid Apple Developer account):
#
#   LAPPET_SIGN_IDENTITY="Developer ID Application: Your Name (TEAMID)"
#
# With that set, either of these also notarizes the app and staples the ticket to it:
#
#   LAPPET_NOTARY_PROFILE   a profile saved with "xcrun notarytool store-credentials"
#   LAPPET_NOTARY_KEY, LAPPET_NOTARY_KEY_ID, LAPPET_NOTARY_ISSUER
#                           path of an App Store Connect API key (.p8), its ID and its issuer
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

APP="$ROOT/build/Lappet.app"
OUT="$ROOT/build/release"
VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' Resources/Info.plist)"
SIGN_ID="${LAPPET_SIGN_IDENTITY:--}"

NOTARY=()
if [ -n "${LAPPET_NOTARY_PROFILE:-}" ]; then
    NOTARY=(--keychain-profile "$LAPPET_NOTARY_PROFILE")
elif [ -n "${LAPPET_NOTARY_KEY:-}" ]; then
    NOTARY=(--key "$LAPPET_NOTARY_KEY"
            --key-id "${LAPPET_NOTARY_KEY_ID:?set it together with LAPPET_NOTARY_KEY}"
            --issuer "${LAPPET_NOTARY_ISSUER:?set it together with LAPPET_NOTARY_KEY}")
fi
if [ "${#NOTARY[@]}" -gt 0 ]; then
    case "$SIGN_ID" in
        "Developer ID Application"*) ;;
        *) echo "✗ Notarization needs LAPPET_SIGN_IDENTITY=\"Developer ID Application: …\"" >&2; exit 1 ;;
    esac
fi

# Universal when this Xcode can still build for Intel, otherwise Apple Silicon only.
if ! scripts/build.sh --universal; then
    echo "! The universal build failed. Building for this Mac's processor only." >&2
    scripts/build.sh
fi

pack() { ditto -c -k --norsrc --noextattr --keepParent "$APP" "$1"; }

rm -rf "$OUT"
mkdir -p "$OUT"

if [ "${#NOTARY[@]}" -gt 0 ]; then
    echo "▸ Notarizing (Apple usually answers within a few minutes)"
    pack "$OUT/notarize.zip"
    xcrun notarytool submit "$OUT/notarize.zip" "${NOTARY[@]}" --wait
    rm "$OUT/notarize.zip"
    xcrun stapler staple "$APP"
    spctl --assess --type execute --verbose "$APP"
    SIGNING="Developer ID, notarized"
elif [ "$SIGN_ID" = "-" ]; then
    SIGNING="ad-hoc, not notarized"
else
    SIGNING="$SIGN_ID, not notarized"
fi

echo "▸ Packing"
pack "$OUT/Lappet-$VERSION.zip"
cp "$OUT/Lappet-$VERSION.zip" "$OUT/Lappet.zip"
(cd "$OUT" && shasum -a 256 "Lappet-$VERSION.zip" Lappet.zip > SHA256SUMS)

# Unpack what people will download and check that copy, not the one we built.
CHECK="$(mktemp -d)"
trap 'rm -rf "$CHECK"' EXIT
ditto -x -k "$OUT/Lappet.zip" "$CHECK"
codesign --verify --deep --strict "$CHECK/Lappet.app"
ARCHS="$(lipo -archs "$CHECK/Lappet.app/Contents/MacOS/Lappet")"
HELPER_ARCHS="$(lipo -archs "$CHECK/Lappet.app/Contents/Resources/libLappetMedia.dylib")"
for arch in $ARCHS; do
    case " $HELPER_ARCHS " in
        *" $arch "*) ;;
        *) echo "✗ The Now Playing helper is missing $arch" >&2; exit 1 ;;
    esac
done

echo
echo "✓ Lappet $VERSION in build/release"
echo "  Processors: $ARCHS"
echo "  Signature:  $SIGNING"
sed 's/^/  /' "$OUT/SHA256SUMS"
case " $ARCHS " in
    *" x86_64 "*) ;;
    *) echo "  ! Apple Silicon only. Say so in the README and the release notes." ;;
esac
echo
echo "  To publish, once this commit is on main:"
echo "  gh release create v$VERSION build/release/Lappet-$VERSION.zip build/release/Lappet.zip \\"
echo "      build/release/SHA256SUMS --target main --title \"Lappet $VERSION\" --generate-notes"
