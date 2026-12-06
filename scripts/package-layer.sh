#!/usr/bin/env bash
# Puts the GL layer together in build/vxgl/: the patched GLFW and SDL3
# (scripts/build-glfw.sh, scripts/build-sdl3.sh) and MoltenVK when fetched, next to Mesa's Zink, EGL, libGL and KosmicKrisp
# (scripts/build-mesa.sh), with their licences. The launcher finds it through
# VXGL_LAYER_DIR; scripts/build-app.sh copies it to Contents/Frameworks/vxgl.
#
# ARCH=x86_64: the Intel layer in build/vxgl-x86_64/ (Zink and EGL without KosmicKrisp,
# so backend C only, from scripts/build-mesa.sh x86_64 and ARCH=x86_64 GLFW and SDL3).
set -euo pipefail
. "$(dirname "$0")/env.sh"
ARCH="${ARCH:-$(uname -m)}"
if [ "$ARCH" = "$(uname -m)" ]; then
  KK="$BUILD/mesa/kosmickrisp" GLFW="$BUILD/glfw" SDL="$BUILD/sdl3" OUT="$BUILD/vxgl"
else
  KK="$BUILD/mesa/zink-$ARCH" GLFW="$BUILD/glfw-$ARCH" SDL="$BUILD/sdl3-$ARCH" OUT="$BUILD/vxgl-$ARCH"
fi
[ -f "$KK/libEGL_mesa.dylib" ] || { echo "Mesa is not built (scripts/build-mesa.sh)" >&2; exit 1; }
[ -f "$GLFW/libglfw.dylib" ] || ARCH="$ARCH" "$WS/scripts/build-glfw.sh" >&2
[ -f "$SDL/libSDL3.dylib" ] || ARCH="$ARCH" "$WS/scripts/build-sdl3.sh" >&2
rm -rf "$OUT"
mkdir -p "$OUT/LICENSES"
cp "$GLFW/libglfw.dylib" "$SDL/libSDL3.dylib" "$KK"/*.dylib "$OUT/"
cp -R "$KK/LICENSES/." "$OUT/LICENSES/"
cp "$GLFW/LICENSES/glfw-LICENSE.md" "$OUT/LICENSES/"
cp "$SDL/LICENSES/SDL3-LICENSE.txt" "$OUT/LICENSES/"
# Backend C (Zink on MoltenVK), when fetched (scripts/fetch-moltenvk.sh).
if [ -f "$BUILD/moltenvk/libMoltenVK.dylib" ]; then
  cp "$BUILD/moltenvk/libMoltenVK.dylib" "$OUT/"
  cp "$BUILD/moltenvk/LICENSES/MoltenVK-LICENSE.txt" "$OUT/LICENSES/"
  cat "$BUILD/moltenvk/LICENSES/BUILD-INFO-MoltenVK.txt" >> "$OUT/LICENSES/BUILD-INFO.txt"
fi
cat "$GLFW/LICENSES/BUILD-INFO.txt" "$SDL/LICENSES/BUILD-INFO-SDL3.txt" >> "$OUT/LICENSES/BUILD-INFO.txt"
echo "$OUT"
