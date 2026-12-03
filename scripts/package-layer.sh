#!/usr/bin/env bash
# Puts the GL layer together in build/vxgl/: the patched GLFW and SDL3
# (scripts/build-glfw.sh, scripts/build-sdl3.sh) and MoltenVK when fetched, next to Mesa's Zink, EGL, libGL and KosmicKrisp
# (scripts/build-mesa.sh), with their licences. The launcher finds it through
# VXGL_LAYER_DIR; scripts/build-app.sh copies it to Contents/Frameworks/vxgl.
set -euo pipefail
. "$(dirname "$0")/env.sh"
KK="$BUILD/mesa/kosmickrisp"
[ -f "$KK/libEGL_mesa.dylib" ] || { echo "Mesa is not built (scripts/build-mesa.sh)" >&2; exit 1; }
[ -f "$BUILD/glfw/libglfw.dylib" ] || "$WS/scripts/build-glfw.sh" >&2
[ -f "$BUILD/sdl3/libSDL3.dylib" ] || "$WS/scripts/build-sdl3.sh" >&2
OUT="$BUILD/vxgl"
rm -rf "$OUT"
mkdir -p "$OUT/LICENSES"
cp "$BUILD/glfw/libglfw.dylib" "$BUILD/sdl3/libSDL3.dylib" "$KK"/*.dylib "$OUT/"
cp -R "$KK/LICENSES/." "$OUT/LICENSES/"
cp "$BUILD/glfw/LICENSES/glfw-LICENSE.md" "$OUT/LICENSES/"
cp "$BUILD/sdl3/LICENSES/SDL3-LICENSE.txt" "$OUT/LICENSES/"
# Backend C (Zink on MoltenVK), when fetched (scripts/fetch-moltenvk.sh).
if [ -f "$BUILD/moltenvk/libMoltenVK.dylib" ]; then
  cp "$BUILD/moltenvk/libMoltenVK.dylib" "$OUT/"
  cp "$BUILD/moltenvk/LICENSES/MoltenVK-LICENSE.txt" "$OUT/LICENSES/"
  cat "$BUILD/moltenvk/LICENSES/BUILD-INFO-MoltenVK.txt" >> "$OUT/LICENSES/BUILD-INFO.txt"
fi
cat "$BUILD/glfw/LICENSES/BUILD-INFO.txt" "$BUILD/sdl3/LICENSES/BUILD-INFO-SDL3.txt" >> "$OUT/LICENSES/BUILD-INFO.txt"
echo "$OUT"
