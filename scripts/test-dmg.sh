#!/usr/bin/env bash
# Checks a Voxelium DMG the way a new Mac would see it:
#   scripts/test-dmg.sh [build/dmg/Voxelium-….dmg] [--no-launch]
# - the image verifies and mounts read-only, with Voxelium.app and an Applications link;
# - every signature verifies, with the hardened runtime on the app and each library;
# - every library the app and the layer link to is in the bundle or in macOS;
# - no secrets, no Mojang files, no paths into this workspace;
# - Gatekeeper's verdict (an ad-hoc DMG is refused on other Macs; reported, not failed);
# - unless --no-launch: the app, copied out as if installed, starts with an empty
#   data folder and a Keychain service that holds nothing, and keeps running for 8 s.
set -euo pipefail
. "$(dirname "$0")/env.sh"
DMG=""; LAUNCH=1
for a in "$@"; do
  case "$a" in
    --no-launch) LAUNCH=0 ;;
    *) DMG="$a" ;;
  esac
done
[ -n "$DMG" ] || DMG="$(ls -t "$BUILD"/dmg/Voxelium-*.dmg | head -1)"
WORK="$BUILD/dmg/test"
MNT="$WORK/mnt"
fails=0
ok()   { printf 'ok    %s\n' "$1"; }
fail() { printf 'FAIL  %s\n' "$1"; fails=$((fails + 1)); }
note() { printf 'note  %s\n' "$1"; }

cleanup() {
  [ -n "${PID:-}" ] && kill "$PID" 2>/dev/null || true
  mount | grep -q " on $MNT " && /usr/bin/hdiutil detach -quiet "$MNT" || true
}
trap cleanup EXIT
rm -rf "$WORK"; mkdir -p "$MNT"

echo "$DMG ($(du -h "$DMG" | cut -f1))"
/usr/bin/hdiutil verify -quiet "$DMG" && ok "image checksum" || fail "image checksum"
# hdiutil attach -mountpoint is refused here ("Permission denied"); diskutil's works.
/usr/sbin/diskutil image attach --readOnly --nobrowse --mountPoint "$MNT" "$DMG" >/dev/null
APP="$MNT/Voxelium.app"
[ -d "$APP" ] && ok "Voxelium.app is in the image" || { fail "no Voxelium.app in the image"; exit 1; }
[ "$(readlink "$MNT/Applications")" = "/Applications" ] && ok "Applications link" || fail "Applications link"
ICON="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIconFile' "$APP/Contents/Info.plist" 2>/dev/null || true)"
[ -n "$ICON" ] && [ -f "$APP/Contents/Resources/$ICON.icns" ] && ok "app icon ($ICON.icns)" || fail "no app icon"

/usr/bin/codesign --verify --deep --strict "$APP" 2>/dev/null && ok "app signature verifies (deep, strict)" || fail "app signature"
MACHO=("$APP/Contents/MacOS/Voxelium")
while IFS= read -r f; do MACHO+=("$f"); done < <(find "$APP/Contents/Frameworks" -name '*.dylib' -type f 2>/dev/null | sort)
noruntime=()
for f in "${MACHO[@]}"; do
  # Read first: grep -q stops early, and pipefail would count codesign's broken pipe.
  info="$(/usr/bin/codesign -dv "$f" 2>&1 || true)"
  [[ "$info" == *"flags="*"runtime"* ]] || noruntime+=("${f#$APP/}")
done
[ ${#noruntime[@]} -eq 0 ] && ok "hardened runtime on ${#MACHO[@]} binaries" || fail "no hardened runtime: ${noruntime[*]}"
SIGNER="$(/usr/bin/codesign -dv "$APP" 2>&1 | sed -n 's/^Authority=//p' | head -1)"
note "signed by: ${SIGNER:-ad hoc}"

# Dependencies: @rpath/@loader_path names must be packaged; absolute ones must be macOS's own.
FRAMEWORKS="$APP/Contents/Frameworks/vxgl"
bad=()
for f in "${MACHO[@]}"; do
  while IFS= read -r dep; do
    case "$dep" in
      /usr/lib/*|/System/*) ;;
      @rpath/*|@loader_path/*|@executable_path/*)
        [ -f "$FRAMEWORKS/$(basename "$dep")" ] || [ "$(basename "$dep")" = "$(basename "$f")" ] || bad+=("$(basename "$f") -> $dep") ;;
      *) bad+=("$(basename "$f") -> $dep") ;;
    esac
  done < <(/usr/bin/otool -L "$f" | awk '!/:$/ {print $1}')  # skip the file and per-architecture headers
done
[ ${#bad[@]} -eq 0 ] && ok "every linked library is in the bundle or macOS" || fail "unresolved libraries: ${bad[*]}"
paths="$(for f in "${MACHO[@]}"; do /usr/bin/otool -l "$f" | awk '/LC_RPATH/{getline; getline; print $2}'; done | grep -E '^/(Volumes|Users|opt|usr/local)' || true)"
[ -z "$paths" ] && ok "no rpaths into this Mac's folders" || fail "rpaths: $(echo $paths)"

# Architectures: a universal app has both slices everywhere, KosmicKrisp apart (arm64 only).
APP_ARCHS="$(/usr/bin/lipo -archs "$APP/Contents/MacOS/Voxelium")"
note "app architectures: $APP_ARCHS"
if echo "$APP_ARCHS" | grep -qw x86_64 && echo "$APP_ARCHS" | grep -qw arm64; then
  thin=()
  for f in "$FRAMEWORKS"/*.dylib; do
    [ "$(basename "$f")" = libvulkan_kosmickrisp.dylib ] && continue
    a="$(/usr/bin/lipo -archs "$f")"
    echo "$a" | grep -qw x86_64 && echo "$a" | grep -qw arm64 || thin+=("$(basename "$f") ($a)")
  done
  [ ${#thin[@]} -eq 0 ] && ok "universal: every library has arm64 and x86_64 (KosmicKrisp: arm64 only)" || fail "not universal: ${thin[*]}"
fi

# Content.
found="$(find "$APP" \( -name '*.jar' -o -name '*.key' -o -name 'client.json' -o -name 'curseforge*' \) | sed "s|$APP/||")"
[ -z "$found" ] && ok "no jars, keys or Mojang files" || fail "should not ship: $(echo $found)"
if [ -s "$WS/Config/curseforge.key" ]; then
  # Searches for the key without printing it.
  if grep -rqF -f "$WS/Config/curseforge.key" "$APP"; then fail "the CurseForge key is in the bundle"; else ok "the CurseForge key is not in the bundle"; fi
fi
grep -rqa -e "$WS" -e "$HOME" "$APP" && fail "the bundle names a folder on this Mac (workspace or home)" || ok "no workspace or home paths in the bundle"

# Gatekeeper: what another Mac would say about a downloaded copy.
if /usr/sbin/spctl --assess --type exec "$APP" 2>/dev/null; then
  ok "Gatekeeper accepts the app"
  /usr/bin/xcrun stapler validate -q "$DMG" 2>/dev/null && ok "notarization ticket stapled to the DMG" || note "no notarization ticket on the DMG"
else
  note "Gatekeeper refuses the app ($( [ -z "$SIGNER" ] && echo 'ad hoc: needs a Developer ID and notarization' || echo 'not notarized?' ))"
fi

# Launch, as if installed, with nothing from this Mac's setup.
if [ "$LAUNCH" = 1 ]; then
  mkdir -p "$WORK/Applications" "$WORK/home"
  /usr/bin/ditto "$APP" "$WORK/Applications/Voxelium.app"
  ROOT="$WORK/home/Voxelium for Mac"
  env -u VXGL_LAYER_DIR VXL_ROOT="$ROOT" VXL_ACCOUNT_SERVICE="io.github.voxelium.mac.test-empty" \
    "$WORK/Applications/Voxelium.app/Contents/MacOS/Voxelium" > "$WORK/app.log" 2>&1 &
  PID=$!
  sleep 8
  if kill -0 "$PID" 2>/dev/null; then
    ok "the installed copy starts and keeps running (8 s, empty data folder)"
  else
    wait "$PID" || true
    fail "the installed copy exited; see $WORK/app.log"
  fi
  [ -d "$ROOT" ] && ok "it made its data folder" || note "no data folder yet"
  kill "$PID" 2>/dev/null || true; wait "$PID" 2>/dev/null || true; PID=""
  # The Intel slice, under Rosetta (what an Intel Mac runs, short of its own GPU).
  if echo "$APP_ARCHS" | grep -qw x86_64 && [ "$(uname -m)" = arm64 ] && /usr/bin/arch -x86_64 /usr/bin/true 2>/dev/null; then
    env -u VXGL_LAYER_DIR VXL_ROOT="$ROOT-x86_64" VXL_ACCOUNT_SERVICE="io.github.voxelium.mac.test-empty" \
      /usr/bin/arch -x86_64 "$WORK/Applications/Voxelium.app/Contents/MacOS/Voxelium" > "$WORK/app-x86_64.log" 2>&1 &
    PID=$!
    sleep 8
    if kill -0 "$PID" 2>/dev/null; then ok "the x86_64 slice starts under Rosetta and keeps running (8 s)"
    else wait "$PID" || true; fail "the x86_64 slice exited; see $WORK/app-x86_64.log"; fi
    kill "$PID" 2>/dev/null || true; wait "$PID" 2>/dev/null || true; PID=""
  fi
fi

[ "$fails" -eq 0 ] && echo "DMG checks passed" || { echo "$fails DMG check(s) failed"; exit 1; }
