#!/usr/bin/env bash
# Builds the release Voxelium.app and puts it in a compressed DMG with an
# Applications link: build/dmg/Voxelium-<version>.dmg. Then runs test-dmg.sh.
#   scripts/build-dmg.sh
# Environment:
#   VXL_SIGN_IDENTITY   "Developer ID Application: Name (TEAMID)"; default "-" (ad hoc).
#                       List yours with: security find-identity -v -p codesigning
#   VXL_NOTARY_PROFILE  a notarytool keychain profile, made once with
#                       xcrun notarytool store-credentials <profile> --apple-id <id> --team-id <TEAMID>
#                       When set (and the identity is a Developer ID), the DMG is
#                       sent to Apple's notary service and the ticket is stapled.
# The app is built in build/dmg/stage, never in build/app, so a running copy is
# left alone.
set -euo pipefail
. "$(dirname "$0")/env.sh"
IDENTITY="${VXL_SIGN_IDENTITY:--}"
PROFILE="${VXL_NOTARY_PROFILE:-}"
OUT="$BUILD/dmg"
STAGE="$OUT/stage"

if [ -n "$PROFILE" ] && [ "$IDENTITY" = "-" ]; then
  echo "VXL_NOTARY_PROFILE needs VXL_SIGN_IDENTITY: Apple doesn't notarize ad-hoc signatures." >&2
  exit 1
fi

rm -rf "$STAGE"
mkdir -p "$STAGE"
APP="$(VXL_APP_OUT="$STAGE" VXL_SIGN_IDENTITY="$IDENTITY" "$WS/scripts/build-app.sh" release)"
ln -s /Applications "$STAGE/Applications"
VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$APP/Contents/Info.plist")"
BUILD_NUMBER="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$APP/Contents/Info.plist")"
DMG="$OUT/Voxelium-$VERSION-$BUILD_NUMBER.dmg"

/usr/bin/codesign --verify --deep --strict "$APP"
rm -f "$DMG"
# HFS+ so the image mounts on every macOS the app supports; LZFSE compression.
/usr/bin/hdiutil create -quiet -volname "Voxelium" -srcfolder "$STAGE" -fs HFS+ -format ULFO -ov "$DMG"
[ "$IDENTITY" = "-" ] || /usr/bin/codesign --force --timestamp --sign "$IDENTITY" "$DMG"

if [ -n "$PROFILE" ]; then
  /usr/bin/xcrun notarytool submit "$DMG" --keychain-profile "$PROFILE" --wait
  /usr/bin/xcrun stapler staple "$DMG"
  /usr/bin/xcrun stapler validate "$DMG"
fi

"$WS/scripts/test-dmg.sh" "$DMG" >&2
echo "$DMG"
