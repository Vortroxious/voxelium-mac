#!/usr/bin/env bash
# M1's screenshots side by side with Voxelium for iOS (docs/screenshots/).
# Opens build/app/Voxelium.app four times with an empty data folder, the default accent
# (passed as an argument, so the saved one isn't changed) and a Keychain service that
# holds nothing, captures each page's window, and puts it next to the iOS screenshot
# of the same page from build/side-by-side/ios/<n>-<page>.png. Those come from the iOS
# app in the Simulator, built from the iOS repo (left unchanged) with its build
# output here (docs/ENGINEERING_LOG.md, 2026-12-06), and are not made by this script.
set -euo pipefail
. "$(dirname "$0")/env.sh"
SBS="$BUILD/side-by-side"
BIN="$SBS/bin"
mkdir -p "$BIN" "$SBS/mac" "$WS/docs/screenshots"
for t in winid pair; do
  [ "$BIN/$t" -nt "$WS/scripts/side-by-side/$t.swift" ] || /usr/bin/swiftc -O "$WS/scripts/side-by-side/$t.swift" -o "$BIN/$t"
done
ROOT="$SBS/mac-root"; rm -rf "$ROOT"; mkdir -p "$ROOT"
n=1
for page in play install accounts settings; do
  ios="$SBS/ios/$n-$page.png"
  [ -f "$ios" ] || { echo "missing $ios" >&2; exit 1; }
  VXL_ROOT="$ROOT" VXL_ACCOUNT_SERVICE=io.github.voxelium.mac.test-empty VXL_UI_TAB=$page \
    "$BUILD/app/Voxelium.app/Contents/MacOS/Voxelium" -VoxeliumAccent voxelium > "$LOGS/side-by-side-$page.log" 2>&1 &
  pid=$!
  sleep 5
  wid=$("$BIN/winid" $pid)
  [ -n "$wid" ] || { kill $pid; echo "no window for $page" >&2; exit 1; }
  screencapture -x -o -l "$wid" "$SBS/mac/$n-$page.png"
  kill $pid; wait $pid 2>/dev/null || true
  "$BIN/pair" "$SBS/mac/$n-$page.png" "$ios" "$SBS/$n-$page.png" >/dev/null
  sips -s format jpeg -s formatOptions 82 --resampleWidth 1920 "$SBS/$n-$page.png" \
    --out "$WS/docs/screenshots/side-by-side-$n-$page.jpg" >/dev/null
  echo "docs/screenshots/side-by-side-$n-$page.jpg"
  n=$((n+1))
done
