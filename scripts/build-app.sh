#!/usr/bin/env bash
# Builds Voxelium.app into build/app/ from the VoxeliumMac SwiftPM target.
#   scripts/build-app.sh [debug|release]   (default: debug)
# Ad-hoc signed; Developer ID signing and notarization come with M5.
set -euo pipefail
. "$(dirname "$0")/env.sh"
CONFIG="${1:-debug}"
"$WS/scripts/swift.sh" build -c "$CONFIG" --product VoxeliumMac >&2
APP="$BUILD/app/Voxelium.app"
VERSION="0.1"
BUILD_NUMBER="$(git -C "$WS" rev-list --count HEAD)"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$WS/.build/$CONFIG/VoxeliumMac" "$APP/Contents/MacOS/Voxelium"
cp "$WS/Resources/THIRD_PARTY_NOTICES.txt" "$WS/LICENSE" "$APP/Contents/Resources/"
# The GL layer (backend B), when Mesa is built: patched GLFW + Mesa, signed already.
if [ -f "$BUILD/mesa/kosmickrisp/libEGL_mesa.dylib" ]; then
  LAYER="$("$WS/scripts/package-layer.sh")"
  # Only code goes in Frameworks (codesign refuses other files there); the
  # licences go to Resources.
  mkdir -p "$APP/Contents/Frameworks/vxgl"
  cp "$LAYER"/*.dylib "$APP/Contents/Frameworks/vxgl/"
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
  <key>CFBundleShortVersionString</key><string>$VERSION</string>
  <key>CFBundleVersion</key><string>$BUILD_NUMBER</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>LSApplicationCategoryType</key><string>public.app-category.games</string>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSHumanReadableCopyright</key><string>GPL-3.0. Not affiliated with Mojang or Microsoft.</string>
</dict>
</plist>
PLIST
/usr/bin/codesign --force --sign - "$APP" >/dev/null
echo "$APP"
