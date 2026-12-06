#!/usr/bin/env bash
# Builds vxgl-glfw-test against build/glfw/libglfw.dylib and runs it (stock, vxgl, vxgl-mvk):
#   stock   VXGL off: GLFW's own NSGL context on Apple GL 4.1
#   vxgl    VXGL on: Mesa surfaceless EGL + Zink on KosmicKrisp, presented
#           through Metal (the environment backend B gives the game)
#   vxgl-mvk the same on MoltenVK (backend C), when scripts/fetch-moltenvk.sh ran
# Logs: build/logs/glfw/<run>.log; with --hold, screenshots in build/screenshots/glfw-*.png.
# Usage: scripts/test-glfw.sh [--hold SECONDS]
set -euo pipefail
. "$(dirname "$0")/env.sh"

# ARCH=x86_64: the Intel builds, run under Rosetta (stock and vxgl-mvk only: KosmicKrisp
# is Apple Silicon only). Logs and screenshots get a -x86_64 suffix.
ARCH="${ARCH:-$(uname -m)}"
SFX=""; RUN=(); [ "$ARCH" = "$(uname -m)" ] || { SFX="-$ARCH"; RUN=(arch "-$ARCH"); }
GLFW="$BUILD/glfw$SFX"
KK="$BUILD/mesa/kosmickrisp"; [ -z "$SFX" ] || KK="$BUILD/mesa/zink$SFX"
[ -f "$GLFW/libglfw.dylib" ] || ARCH="$ARCH" "$WS/scripts/build-glfw.sh"
[ -f "$KK/libEGL_mesa.dylib" ] || { echo "Mesa is not built (scripts/build-mesa.sh)" >&2; exit 1; }

BIN="$BUILD/glfw-test/vxgl-glfw-test$SFX"
mkdir -p "$(dirname "$BIN")"
/usr/bin/clang -arch "$ARCH" -x objective-c -O1 -g -Wall \
  -I"$THIRD_PARTY/glfw/src/include" -I"$THIRD_PARTY/glfw/src/deps" \
  "$WS/Layer/glfw-test/vxgl_glfw_test.m" -o "$BIN" \
  -L"$GLFW" -lglfw -Wl,-rpath,"$GLFW" -framework Cocoa

L="$LOGS/glfw"; mkdir -p "$L"
HOLD=(); [ "${1:-}" = "--hold" ] && HOLD=(--hold "$2")
failed=0
run() {  # name, env assignments..., then the binary runs
  local name="$1$SFX"; shift
  if ${RUN[@]+"${RUN[@]}"} env "$@" "$BIN" ${HOLD[@]+"${HOLD[@]}"} > "$L/$name.log" 2>&1; then status=ok; else status=FAILED; failed=1; fi
  printf '%-9s %s  %s\n' "$name" "$status" "$(grep -E 'GL_RENDERER|uncapped|vsync:' "$L/$name.log" | tr '\n' ' ')"
}
mkdir -p "$BUILD/screenshots"
run stock VXGL_EGL_LIBRARY= VXGL_TEST_SCREENSHOT="$BUILD/screenshots/glfw-stock$SFX.png"
[ -n "$SFX" ] || run vxgl \
  VXGL_EGL_LIBRARY="$KK/libEGL_mesa.dylib" \
  VXGL_GL_LIBRARY="$KK/libGL_mesa.dylib" \
  ZINK_VULKAN_LIBRARY="$KK/libvulkan_kosmickrisp.dylib" \
  MESA_LOADER_DRIVER_OVERRIDE=zink GALLIUM_DRIVER=zink \
  MESA_GL_VERSION_OVERRIDE=4.6 MESA_GLSL_VERSION_OVERRIDE=460 \
  MESA_SHADER_CACHE_DIR="$WS/.cache/mesa-shader-cache/glfw-test" \
  VXGL_TEST_SCREENSHOT="$BUILD/screenshots/glfw-vxgl$SFX.png"
MVK="$BUILD/moltenvk/libMoltenVK.dylib"
if [ -f "$MVK" ]; then
  run vxgl-mvk \
    VXGL_EGL_LIBRARY="$KK/libEGL_mesa.dylib" \
    VXGL_GL_LIBRARY="$KK/libGL_mesa.dylib" \
    ZINK_VULKAN_LIBRARY="$MVK" MVK_CONFIG_LOG_LEVEL=1 MVK_CONFIG_FULL_IMAGE_VIEW_SWIZZLE=1 \
    MESA_LOADER_DRIVER_OVERRIDE=zink GALLIUM_DRIVER=zink \
    MESA_GL_VERSION_OVERRIDE=4.6 MESA_GLSL_VERSION_OVERRIDE=460 \
    MESA_SHADER_CACHE_DIR="$WS/.cache/mesa-shader-cache/glfw-test-mvk" \
    VXGL_TEST_SCREENSHOT="$BUILD/screenshots/glfw-vxgl-mvk$SFX.png"
fi
# With --hold each run leaves a screenshot of an orange frame: check its colours
# (a red/blue swap in the presenter would show here and nowhere else).
if [ ${#HOLD[@]} -gt 0 ]; then
  shots=()
  for s in "$BUILD/screenshots/glfw-stock$SFX.png" "$BUILD/screenshots/glfw-vxgl$SFX.png" "$BUILD/screenshots/glfw-vxgl-mvk$SFX.png"; do
    [ "$s" -nt "$BIN" ] && shots+=("$s")
  done
  python3 -I "$WS/scripts/check-screenshot.py" "${shots[@]}" || failed=1
fi
exit $failed
