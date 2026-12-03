#!/usr/bin/env bash
# Builds vxgl-glfw-test against build/glfw/libglfw.dylib and runs it twice:
#   stock   VXGL off: GLFW's own NSGL context on Apple GL 4.1
#   vxgl    VXGL on: Mesa surfaceless EGL + Zink on KosmicKrisp, presented
#           through Metal (the environment backend B gives the game)
# Logs: build/logs/glfw/<run>.log; with --hold, screenshots in build/screenshots/glfw-*.png.
# Usage: scripts/test-glfw.sh [--hold SECONDS]
set -euo pipefail
. "$(dirname "$0")/env.sh"

GLFW="$BUILD/glfw"
KK="$BUILD/mesa/kosmickrisp"
[ -f "$GLFW/libglfw.dylib" ] || "$WS/scripts/build-glfw.sh"
[ -f "$KK/libEGL_mesa.dylib" ] || { echo "Mesa is not built (scripts/build-mesa.sh)" >&2; exit 1; }

BIN="$BUILD/glfw-test/vxgl-glfw-test"
mkdir -p "$(dirname "$BIN")"
/usr/bin/clang -x objective-c -O1 -g -Wall \
  -I"$THIRD_PARTY/glfw/src/include" -I"$THIRD_PARTY/glfw/src/deps" \
  "$WS/Layer/glfw-test/vxgl_glfw_test.m" -o "$BIN" \
  -L"$GLFW" -lglfw -Wl,-rpath,"$GLFW" -framework Cocoa

L="$LOGS/glfw"; mkdir -p "$L"
HOLD=(); [ "${1:-}" = "--hold" ] && HOLD=(--hold "$2")
failed=0
run() {  # name, env assignments..., then the binary runs
  local name="$1"; shift
  if env "$@" "$BIN" ${HOLD[@]+"${HOLD[@]}"} > "$L/$name.log" 2>&1; then status=ok; else status=FAILED; failed=1; fi
  printf '%-8s %s  %s\n' "$name" "$status" "$(grep -E 'GL_RENDERER|uncapped' "$L/$name.log" | tr '\n' ' ')"
}
mkdir -p "$BUILD/screenshots"
run stock VXGL_EGL_LIBRARY= VXGL_TEST_SCREENSHOT="$BUILD/screenshots/glfw-stock.png"
run vxgl \
  VXGL_EGL_LIBRARY="$KK/libEGL_mesa.dylib" \
  VXGL_GL_LIBRARY="$KK/libGL_mesa.dylib" \
  ZINK_VULKAN_LIBRARY="$KK/libvulkan_kosmickrisp.dylib" \
  MESA_LOADER_DRIVER_OVERRIDE=zink GALLIUM_DRIVER=zink \
  MESA_GL_VERSION_OVERRIDE=4.6 MESA_GLSL_VERSION_OVERRIDE=460 \
  MESA_SHADER_CACHE_DIR="$WS/.cache/mesa-shader-cache/glfw-test" \
  VXGL_TEST_SCREENSHOT="$BUILD/screenshots/glfw-vxgl.png"
exit $failed
