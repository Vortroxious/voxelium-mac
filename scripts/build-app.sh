#!/usr/bin/env bash
# Builds Voxelium.app into build/app/ from the VoxeliumMac SwiftPM target.
#   scripts/build-app.sh [debug|release]   (default: debug)
# Environment:
#   VXL_APP_OUT        folder for Voxelium.app (default build/app; the folder's
#                      old Voxelium.app is removed, so don't point it at a running copy)
#   VXL_SIGN_IDENTITY  codesign identity, e.g. "Developer ID Application: Name (TEAMID)";
#                      default "-" (ad hoc)
#   VXL_ARCHS          "arm64 x86_64" for a universal app (default: this Mac's). The
#                      x86_64 layer is Zink and EGL on MoltenVK (scripts/build-mesa.sh
#                      x86_64); KosmicKrisp stays arm64-only, as it needs Apple silicon.
# Everything is signed with the hardened runtime. The app needs no entitlements:
# it loads no plug-in code itself, and the Java it starts (Temurin, Zulu) carries
# its own (JIT, disable-library-validation) to load the layer.
set -euo pipefail
. "$(dirname "$0")/env.sh"
CONFIG="${1:-debug}"
NATIVE="$(uname -m)"
ARCHS="${VXL_ARCHS:-$NATIVE}"
# SwiftPM puts every architecture's product in the same folder, so each slice is copied
# out as soon as it is built; the native one is built last, leaving .build native.
SLICES="$BUILD/app-slices/$CONFIG"
rm -rf "$SLICES"; mkdir -p "$SLICES"
BINS=()
for a in $(printf '%s\n' $ARCHS | grep -vx "$NATIVE") $(printf '%s\n' $ARCHS | grep -x "$NATIVE"); do
  if [ "$a" = "$NATIVE" ]; then
    "$WS/scripts/swift.sh" build -c "$CONFIG" --product VoxeliumMac >&2
  else
    "$WS/scripts/swift.sh" build -c "$CONFIG" --product VoxeliumMac --arch "$a" >&2
  fi
  /usr/bin/lipo "$WS/.build/$CONFIG/VoxeliumMac" -verify_arch "$a" || { echo "the $a build gave $(/usr/bin/lipo -archs "$WS/.build/$CONFIG/VoxeliumMac")" >&2; exit 1; }
  cp "$WS/.build/$CONFIG/VoxeliumMac" "$SLICES/VoxeliumMac-$a"
  BINS+=("$SLICES/VoxeliumMac-$a")
done
APP="${VXL_APP_OUT:-$BUILD/app}/Voxelium.app"
IDENTITY="${VXL_SIGN_IDENTITY:--}"
VERSION="0.1"
BUILD_NUMBER="$(git -C "$WS" rev-list --count HEAD)"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
/usr/bin/lipo -create "${BINS[@]}" -output "$APP/Contents/MacOS/Voxelium"
if [ "$CONFIG" = release ]; then
  # Keep the symbols for crash reports in build/dsym, and ship the binary
  # without its debug map (which names every object file under .build).
  mkdir -p "$BUILD/dsym"
  /usr/bin/dsymutil "$APP/Contents/MacOS/Voxelium" -o "$BUILD/dsym/Voxelium-$(git -C "$WS" rev-list --count HEAD).dSYM" 2>/dev/null
  /usr/bin/strip -S "$APP/Contents/MacOS/Voxelium"
fi
cp "$WS/Resources/THIRD_PARTY_NOTICES.txt" "$WS/LICENSE" "$APP/Contents/Resources/"
# The icon: Voxelium for iOS's artwork in the macOS grid (scripts/make-icon.swift).
cp "$WS/Resources/Icon/AppIcon.icns" "$APP/Contents/Resources/"
# The GL layer (backend B), when Mesa is built: patched GLFW + Mesa, signed already.
if [ -f "$BUILD/mesa/kosmickrisp/libEGL_mesa.dylib" ]; then
  LAYER="$("$WS/scripts/package-layer.sh")"
  # Only code goes in Frameworks (codesign refuses other files there); the
  # licences go to Resources.
  mkdir -p "$APP/Contents/Frameworks/vxgl"
  cp "$LAYER"/*.dylib "$APP/Contents/Frameworks/vxgl/"
  # Other architectures' layers, joined into universal libraries (MoltenVK already is one).
  for a in $ARCHS; do
    [ "$a" = "$NATIVE" ] && continue
    OTHER="$(ARCH="$a" "$WS/scripts/package-layer.sh")"
    for lib in "$OTHER"/*.dylib; do
      dest="$APP/Contents/Frameworks/vxgl/$(basename "$lib")"
      if [ ! -f "$dest" ]; then cp "$lib" "$dest"
      elif ! /usr/bin/lipo -archs "$dest" | grep -qw "$a"; then /usr/bin/lipo -create "$dest" "$lib" -output "$dest.fat" && mv "$dest.fat" "$dest"
      fi
    done
  done
  cp -R "$LAYER/LICENSES" "$APP/Contents/Resources/vxgl-licenses"
fi
# The user's own Azure app ID, when Mojang has approved it (git-ignored).
[ -f "$WS/.oauth_client_id.txt" ] && cp "$WS/.oauth_client_id.txt" "$APP/Contents/Resources/microsoft-client-id.txt"
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key><string>Voxelium</string>
  <key>CFBundleDisplayName</key><string>Voxelium</string>
  <key>CFBundleIdentifier</key><string>io.github.voxelium.mac</string>
  <key>CFBundleExecutable</key><string>Voxelium</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundleShortVersionString</key><string>$VERSION</string>
  <key>CFBundleVersion</key><string>$BUILD_NUMBER</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>LSApplicationCategoryType</key><string>public.app-category.games</string>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSHumanReadableCopyright</key><string>GPL-3.0. Not affiliated with Mojang or Microsoft.</string>
</dict>
</plist>
PLIST
# Inside out: the layer's libraries, then the app. A real identity also gets a
# secure timestamp, which notarization requires.
SIGN=(/usr/bin/codesign --force --options runtime --sign "$IDENTITY")
[ "$IDENTITY" = "-" ] || SIGN+=(--timestamp)
if [ -d "$APP/Contents/Frameworks/vxgl" ]; then
  for lib in "$APP"/Contents/Frameworks/vxgl/*.dylib; do "${SIGN[@]}" "$lib" >/dev/null; done
fi
"${SIGN[@]}" "$APP" >/dev/null
echo "$APP"
