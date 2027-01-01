#!/bin/bash
# Regenerates the README media from the real app running in demo mode, so only sample data
# is ever on screen: docs/home.png, tray.png, clipboard.png, notes.png, timer.png,
# sessions.png, health.png, mac.png and docs/demo.gif.
#
#   scripts/capture.sh
#
# The terminal (or agent) that runs this needs the Screen Recording permission.
# Quit Lappet first; keep the pointer away from the notch while it runs (about 45 seconds).
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

APP="$ROOT/build/Lappet.app"
BIN="$APP/Contents/MacOS/Lappet"
WIDTH=1000
HEIGHT=380

if pgrep -x Lappet >/dev/null; then
    echo "✗ Lappet is running. Quit it first (menu bar icon > Quit Lappet)." >&2
    exit 1
fi
[ -x "$BIN" ] || scripts/build.sh
mkdir -p docs build
[ -x build/record ] && [ build/record -nt scripts/record.swift ] || swiftc -O scripts/record.swift -o build/record 2>/dev/null
REGION="$(build/record rect $WIDTH $HEIGHT)"

echo "▸ Starting Lappet with sample data on a plain backdrop"
open -n "$APP" --args --demo --stage -AppleLanguages "(en)"
trap '"$BIN" --send quit' EXIT
# Give the app time to start; commands sent before it listens are lost.
sleep 5
"$BIN" --send open:home
sleep 1

echo "▸ Screenshots"
for tab in home tray clipboard notes timer sessions health mac; do
    "$BIN" --send "open:$tab"
    sleep 1.6
    screencapture -x -R"$REGION" "docs/$tab.png"
done
"$BIN" --send close
sleep 1.2

echo "▸ Recording"
build/record video "$REGION" 16 docs/demo.gif &
RECORDER=$!
sleep 1.4
for tab in home tray clipboard notes timer sessions health mac; do
    "$BIN" --send "open:$tab"
    sleep 1.6
done
"$BIN" --send close
wait $RECORDER

echo "✓ Wrote docs/*.png and docs/demo.gif. Look at each one before you commit it."
