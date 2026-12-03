#!/usr/bin/env bash
# Puts the GL layer together in build/vxgl/: the patched GLFW
# (scripts/build-glfw.sh) next to Mesa's Zink, EGL, libGL and KosmicKrisp
# (scripts/build-mesa.sh), with their licences. The launcher finds it through
# VXGL_LAYER_DIR; scripts/build-app.sh copies it to Contents/Frameworks/vxgl.
set -euo pipefail
. "$(dirname "$0")/env.sh"
KK="$BUILD/mesa/kosmickrisp"
[ -f "$KK/libEGL_mesa.dylib" ] || { echo "Mesa is not built (scripts/build-mesa.sh)" >&2; exit 1; }
[ -f "$BUILD/glfw/libglfw.dylib" ] || "$WS/scripts/build-glfw.sh" >&2
OUT="$BUILD/vxgl"
rm -rf "$OUT"
mkdir -p "$OUT/LICENSES"
cp "$BUILD/glfw/libglfw.dylib" "$KK"/*.dylib "$OUT/"
cp -R "$KK/LICENSES/." "$OUT/LICENSES/"
cp "$BUILD/glfw/LICENSES/glfw-LICENSE.md" "$OUT/LICENSES/"
cat "$BUILD/glfw/LICENSES/BUILD-INFO.txt" >> "$OUT/LICENSES/BUILD-INFO.txt"
echo "$OUT"
