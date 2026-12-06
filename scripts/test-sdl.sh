#!/usr/bin/env bash
# Builds vxgl-sdl-test against build/sdl3/libSDL3.dylib and runs it (stock, vxgl, vxgl-mvk),
# the way Minecraft 26.3 opens its OpenGL window:
#   stock   VXGL off: SDL's own NSGL context on Apple GL 4.1
#   vxgl    VXGL on: Mesa surfaceless EGL + Zink on KosmicKrisp, presented
#           through Metal (the environment backend B gives the game)
#   vxgl-mvk the same on MoltenVK (backend C), when scripts/fetch-moltenvk.sh ran
# Logs: build/logs/sdl/<run>.log; with --hold, screenshots in build/screenshots/sdl-*.png.
# Usage: scripts/test-sdl.sh [--hold SECONDS]
set -euo pipefail
. "$(dirname "$0")/env.sh"

# ARCH=x86_64: the Intel builds, run under Rosetta (stock and vxgl-mvk only: KosmicKrisp
# is Apple Silicon only). Logs and screenshots get a -x86_64 suffix.
ARCH="${ARCH:-$(uname -m)}"
SFX=""; RUN=(); [ "$ARCH" = "$(uname -m)" ] || { SFX="-$ARCH"; RUN=(arch "-$ARCH"); }
SDL="$BUILD/sdl3$SFX"
KK="$BUILD/mesa/kosmickrisp"; [ -z "$SFX" ] || KK="$BUILD/mesa/zink$SFX"
[ -f "$SDL/libSDL3.dylib" ] || ARCH="$ARCH" "$WS/scripts/build-sdl3.sh"
[ -f "$KK/libEGL_mesa.dylib" ] || { echo "Mesa is not built (scripts/build-mesa.sh)" >&2; exit 1; }
[ -d "$THIRD_PARTY/glfw/src/deps/glad" ] || "$WS/scripts/build-glfw.sh"   # glad comes with GLFW

BIN="$BUILD/sdl-test/vxgl-sdl-test$SFX"
mkdir -p "$(dirname "$BIN")"
/usr/bin/clang -arch "$ARCH" -x objective-c -fobjc-arc -O1 -g -Wall \
  -I"$THIRD_PARTY/sdl3/src/include" -I"$THIRD_PARTY/glfw/src/deps" \
  "$WS/Layer/sdl-test/vxgl_sdl_test.m" -o "$BIN" \
  -L"$SDL" -lSDL3 -Wl,-rpath,"$SDL" -framework Cocoa

L="$LOGS/sdl"; mkdir -p "$L"
HOLD=(); [ "${1:-}" = "--hold" ] && HOLD=(--hold "$2")
failed=0
run() {  # name, env assignments..., then the binary runs
  local name="$1$SFX"; shift
  if ${RUN[@]+"${RUN[@]}"} env "$@" "$BIN" ${HOLD[@]+"${HOLD[@]}"} > "$L/$name.log" 2>&1; then status=ok; else status=FAILED; failed=1; fi
  printf '%-9s %s  %s\n' "$name" "$status" "$(grep -E 'GL_RENDERER|glGetError|uncapped|vsync:' "$L/$name.log" | tr '\n' ' ')"
}
mkdir -p "$BUILD/screenshots"
run stock VXGL_EGL_LIBRARY= VXGL_GL_LIBRARY= VXGL_TEST_SCREENSHOT="$BUILD/screenshots/sdl-stock$SFX.png"
[ -n "$SFX" ] || run vxgl \
  VXGL_EGL_LIBRARY="$KK/libEGL_mesa.dylib" \
  VXGL_GL_LIBRARY="$KK/libGL_mesa.dylib" \
  ZINK_VULKAN_LIBRARY="$KK/libvulkan_kosmickrisp.dylib" \
  MESA_LOADER_DRIVER_OVERRIDE=zink GALLIUM_DRIVER=zink \
  MESA_GL_VERSION_OVERRIDE=4.6 MESA_GLSL_VERSION_OVERRIDE=460 \
  MESA_SHADER_CACHE_DIR="$WS/.cache/mesa-shader-cache/sdl-test" \
  VXGL_TEST_SCREENSHOT="$BUILD/screenshots/sdl-vxgl$SFX.png"
MVK="$BUILD/moltenvk/libMoltenVK.dylib"
if [ -f "$MVK" ]; then
  run vxgl-mvk \
    VXGL_EGL_LIBRARY="$KK/libEGL_mesa.dylib" \
    VXGL_GL_LIBRARY="$KK/libGL_mesa.dylib" \
    ZINK_VULKAN_LIBRARY="$MVK" MVK_CONFIG_LOG_LEVEL=1 MVK_CONFIG_FULL_IMAGE_VIEW_SWIZZLE=1 \
    MESA_LOADER_DRIVER_OVERRIDE=zink GALLIUM_DRIVER=zink \
    MESA_GL_VERSION_OVERRIDE=4.6 MESA_GLSL_VERSION_OVERRIDE=460 \
    MESA_SHADER_CACHE_DIR="$WS/.cache/mesa-shader-cache/sdl-test-mvk" \
    VXGL_TEST_SCREENSHOT="$BUILD/screenshots/sdl-vxgl-mvk$SFX.png"
fi
# With --hold each run leaves a screenshot of an orange frame: check its colours
# (a red/blue swap in the presenter would show here and nowhere else).
if [ ${#HOLD[@]} -gt 0 ]; then
  shots=()
  for s in "$BUILD/screenshots/sdl-stock$SFX.png" "$BUILD/screenshots/sdl-vxgl$SFX.png" "$BUILD/screenshots/sdl-vxgl-mvk$SFX.png"; do
    [ "$s" -nt "$BIN" ] && shots+=("$s")
  done
  python3 -I "$WS/scripts/check-screenshot.py" "${shots[@]}" || failed=1
fi
exit $failed
