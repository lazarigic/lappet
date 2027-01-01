#!/bin/bash
# Installs the latest release of Lappet, or updates the copy you have:
#
#   curl -fsSL https://raw.githubusercontent.com/lazarigic/lappet/main/install.sh | bash
#
# It downloads Lappet.zip from GitHub, checks it against the published SHA-256 checksum, copies
# the app to /Applications (or ~/Applications when your account may not write there) and opens it.
# No Xcode, no sudo, and nothing else on your Mac is changed.
#
# Optional settings, as environment variables on the "bash" side of the pipe:
#   LAPPET_INSTALL_DIR   install into this folder instead
#   LAPPET_NO_OPEN=1     do not open the app afterwards
#   LAPPET_BASE_URL      download from somewhere else, for example file:///path/to/build/release
set -euo pipefail

BUNDLE_ID="com.lazarigic.Lappet"
BASE_URL="${LAPPET_BASE_URL:-https://github.com/lazarigic/lappet/releases/latest/download}"
WORK=""
STAGED=""

fail() {
    echo "✗ $*" >&2
    exit 1
}

cleanup() {
    if [ -n "$WORK" ]; then rm -rf "$WORK"; fi
    if [ -n "$STAGED" ]; then rm -rf "$STAGED"; fi
}

fetch() {
    curl -fL --proto '=https,file' --proto-redir '=https' --retry 2 --silent --show-error \
        -o "$WORK/$1" "$BASE_URL/$1" || fail "Could not download $BASE_URL/$1"
}

bundle_id() {
    /usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$1/Contents/Info.plist" 2>/dev/null || true
}

# An update goes where Lappet already is; a first install goes to /Applications if it can.
choose_folder() {
    if [ -n "${LAPPET_INSTALL_DIR:-}" ]; then
        echo "$LAPPET_INSTALL_DIR"
    elif [ -w /Applications ] && { [ -d /Applications/Lappet.app ] || [ ! -d "$HOME/Applications/Lappet.app" ]; }; then
        echo /Applications
    else
        echo "$HOME/Applications"
    fi
}

# Only the copy that is being replaced, matched by its full path.
quit_running() {
    local binary="$1/Contents/MacOS/Lappet"
    pgrep -f "^$binary" >/dev/null || return 0
    echo "▸ Quitting the running Lappet"
    "$binary" --send quit || true
    for _ in 1 2 3 4 5 6 7 8 9 10; do
        pgrep -f "^$binary" >/dev/null || return 0
        sleep 0.3
    done
    fail "Lappet is still running. Quit it from its menu bar icon and run this again."
}

# Everything runs from here, so a download of this script that stops halfway does nothing.
main() {
    [ "$(uname -s)" = Darwin ] || fail "Lappet runs on macOS only."
    local system
    system="$(sw_vers -productVersion)"
    [ "${system%%.*}" -ge 14 ] || fail "Lappet needs macOS 14 or later. This Mac has $system."

    trap cleanup EXIT
    WORK="$(mktemp -d)"

    echo "▸ Downloading Lappet"
    fetch SHA256SUMS
    fetch Lappet.zip

    echo "▸ Checking the download"
    (cd "$WORK" && grep -E '^[0-9a-f]{64}  Lappet\.zip$' SHA256SUMS > expected \
        && shasum -a 256 -c expected >/dev/null 2>&1) \
        || fail "The checksum does not match, so nothing was installed. Please try again."
    mkdir "$WORK/app"
    ditto -x -k "$WORK/Lappet.zip" "$WORK/app"
    local app="$WORK/app/Lappet.app"
    [ "$(bundle_id "$app")" = "$BUNDLE_ID" ] || fail "The download does not contain Lappet."
    codesign --verify --deep --strict "$app" || fail "The app in the download is damaged."
    if [ "$(sysctl -n hw.optional.arm64 2>/dev/null || echo 0)" != 1 ] \
        && ! file "$app/Contents/MacOS/Lappet" | grep -q x86_64; then
        fail "This release is for Apple Silicon only."
    fi

    local folder dest
    folder="$(choose_folder)"
    dest="$folder/Lappet.app"
    mkdir -p "$folder"
    if [ -e "$dest" ] && [ "$(bundle_id "$dest")" != "$BUNDLE_ID" ]; then
        fail "$dest is a different app. Not replacing it."
    fi

    echo "▸ Installing to $folder"
    # Copy next to the destination first, so a failed copy leaves the installed app as it was.
    STAGED="$folder/.Lappet.app.new"
    rm -rf "$STAGED"
    ditto "$app" "$STAGED"
    if [ -d "$dest" ]; then
        quit_running "$dest"
        rm -rf "$dest"
    fi
    mv "$STAGED" "$dest"
    STAGED=""

    local version
    version="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$dest/Contents/Info.plist")"
    echo "✓ Lappet $version is in $folder"
    if [ "${LAPPET_NO_OPEN:-}" != 1 ]; then
        open "$dest"
        echo "  Move the pointer to the notch to open it. Settings and Quit are in the menu bar icon."
    fi
}

main
