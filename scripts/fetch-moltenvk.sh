#!/usr/bin/env bash
# Fetches MoltenVK 1.4.2 (Apache-2.0, the newest release, checked 2026-12-03)
# into build/moltenvk/: the Vulkan driver Zink runs on for backend C
# (VXGL / Zink on MoltenVK), for Intel Macs and as a cross-check of KosmicKrisp.
# The release's universal libMoltenVK.dylib is used as is.
set -euo pipefail
. "$(dirname "$0")/env.sh"
MVK_V="1.4.2"
MVK_SHA256="f95765a6229cb7b915990a2890ce12ebe36a730b021545d3d52ae69ce4c4024e"
TARBALL="$WS/.cache/dl/MoltenVK-$MVK_V-macos.tar"
OUT="$BUILD/moltenvk"
if [ ! -f "$TARBALL" ]; then
  mkdir -p "$(dirname "$TARBALL")"
  curl -fL --retry 20 --retry-all-errors -C - -o "$TARBALL.part" \
    "https://github.com/KhronosGroup/MoltenVK/releases/download/v$MVK_V/MoltenVK-macos.tar"
  mv "$TARBALL.part" "$TARBALL"
fi
echo "$MVK_SHA256  $TARBALL" | shasum -a 256 -c - >/dev/null
TMP="$WS/.cache/tmp/moltenvk"
rm -rf "$TMP" "$OUT"
mkdir -p "$TMP" "$OUT/LICENSES"
tar -xf "$TARBALL" -C "$TMP"
cp "$TMP/MoltenVK/MoltenVK/dynamic/dylib/macOS/libMoltenVK.dylib" "$OUT/"
cp "$TMP/MoltenVK/LICENSE" "$OUT/LICENSES/MoltenVK-LICENSE.txt"
echo "MoltenVK $MVK_V (release MoltenVK-macos.tar, SHA-256 $MVK_SHA256)" > "$OUT/LICENSES/BUILD-INFO-MoltenVK.txt"
rm -rf "$TMP"
echo "$OUT/libMoltenVK.dylib ($(lipo -archs "$OUT/libMoltenVK.dylib"))"
