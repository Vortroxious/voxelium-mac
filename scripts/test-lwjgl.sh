#!/usr/bin/env bash
# Runs Layer/lwjgl-test with Minecraft's own LWJGL (from game/), stock, on the layer
# and (when MoltenVK is packaged) on the layer over MoltenVK, backend C:
#   glfw   LwjglSmoke, 1.21.11's LWJGL 3.3.3 with GLFW, on Temurin 21
#   sdl    LwjglSdlSmoke, 26.3's LWJGL 3.4.3 with SDL3, on Temurin 25
# Needs a JDK for javac (any 25+; /usr/libexec/java_home).
# No Minecraft code and no account are involved.
# Logs: build/logs/lwjgl/<run>.log
set -euo pipefail
. "$(dirname "$0")/env.sh"
LIBS="$WS/game/minecraft/libraries/org/lwjgl"
V="3.3.3"
JAVA="$WS/game/runtimes/temurin-21-jre/bin/java"
LAYER="$BUILD/vxgl"
[ -f "$LAYER/libglfw.dylib" ] || "$WS/scripts/package-layer.sh" >/dev/null
[ -x "$JAVA" ] || { echo "Temurin 21 is not installed (vxl java install 21)" >&2; exit 1; }
CP=""
for m in lwjgl lwjgl-glfw lwjgl-opengl; do
  CP="$CP:$LIBS/$m/$V/$m-$V.jar:$LIBS/$m/$V/$m-$V-natives-macos-arm64.jar"
done
CP="${CP#:}"
OUT="$BUILD/lwjgl-test"
mkdir -p "$OUT"
JAVAC="$(/usr/libexec/java_home)/bin/javac"
"$JAVAC" --release 21 -cp "$CP" -d "$OUT" "$WS/Layer/lwjgl-test/LwjglSmoke.java"
L="$LOGS/lwjgl"; mkdir -p "$L"
failed=0
run() {  # name, java options...
  local name="$1"; shift
  if "$JAVA" -XstartOnFirstThread -Dorg.lwjgl.system.SharedLibraryExtractPath="$WS/.cache/lwjgl-natives" \
       "$@" -cp "$OUT:$CP" LwjglSmoke > "$L/$name.log" 2>&1; then status=ok; else status=FAILED; failed=1; fi
  printf '%-8s %s  %s\n' "$name" "$status" "$(grep -E 'GL_RENDERER|ms a frame' "$L/$name.log" | tr '\n' ' ')"
}
run stock
VXGL_ENV=(VXGL_EGL_LIBRARY="$LAYER/libEGL_mesa.dylib"
    ZINK_VULKAN_LIBRARY="$LAYER/libvulkan_kosmickrisp.dylib"
    MESA_LOADER_DRIVER_OVERRIDE=zink GALLIUM_DRIVER=zink
    MESA_GL_VERSION_OVERRIDE=4.6 MESA_GLSL_VERSION_OVERRIDE=460
    MESA_SHADER_CACHE_DIR="$WS/.cache/mesa-shader-cache/lwjgl-test")
env "${VXGL_ENV[@]}" \
  bash -c "$(declare -f run); JAVA='$JAVA' WS='$WS' OUT='$OUT' CP='$CP' L='$L' failed=0; \
    run vxgl -Dorg.lwjgl.glfw.libname='$LAYER/libglfw.dylib' -Dorg.lwjgl.opengl.libname='$LAYER/libGL_mesa.dylib'; exit \$failed" \
  || failed=1
# Backend C: the same on MoltenVK, when it is packaged.
MVK_ENV=("${VXGL_ENV[@]}" ZINK_VULKAN_LIBRARY="$LAYER/libMoltenVK.dylib" MVK_CONFIG_LOG_LEVEL=1 MVK_CONFIG_FULL_IMAGE_VIEW_SWIZZLE=1
    MESA_SHADER_CACHE_DIR="$WS/.cache/mesa-shader-cache/lwjgl-test-mvk")
if [ -f "$LAYER/libMoltenVK.dylib" ]; then
  env "${MVK_ENV[@]}" \
    bash -c "$(declare -f run); JAVA='$JAVA' WS='$WS' OUT='$OUT' CP='$CP' L='$L' failed=0; \
      run vxgl-mvk -Dorg.lwjgl.glfw.libname='$LAYER/libglfw.dylib' -Dorg.lwjgl.opengl.libname='$LAYER/libGL_mesa.dylib'; exit \$failed" \
    || failed=1
fi

# 26.3: LWJGL 3.4.3 with SDL3 on Java 25.
JAVA25="$WS/game/runtimes/temurin-25-jre/bin/java"
[ -x "$JAVA25" ] || { echo "Temurin 25 is not installed (vxl java install 25)" >&2; exit 1; }
CP34=""
for m in lwjgl lwjgl-sdl lwjgl-opengl lwjgl-vulkan; do
  CP34="$CP34:$LIBS/$m/3.4.3/$m-3.4.3.jar:$LIBS/$m/3.4.3/$m-3.4.3-natives-macos-arm64.jar"
done
CP34="${CP34#:}"
OUT34="$BUILD/lwjgl-test-3.4.3"
mkdir -p "$OUT34"
"$JAVAC" --release 25 -cp "$CP34" -d "$OUT34" "$WS/Layer/lwjgl-test/LwjglSdlSmoke.java"
run_sdl() {  # name, java options...
  local name="$1"; shift
  if "$JAVA25" -XstartOnFirstThread --enable-native-access=ALL-UNNAMED \
       -Dorg.lwjgl.system.SharedLibraryExtractPath="$WS/.cache/lwjgl-natives" \
       "$@" -cp "$OUT34:$CP34" LwjglSdlSmoke > "$L/$name.log" 2>&1; then status=ok; else status=FAILED; failed=1; fi
  printf '%-12s %s  %s\n' "$name" "$status" "$(grep -E 'GL_RENDERER|glGetError|ms a frame' "$L/$name.log" | tr '\n' ' ')"
}
run_sdl sdl-stock
env "${VXGL_ENV[@]}" \
  bash -c "$(declare -f run_sdl); JAVA25='$JAVA25' WS='$WS' OUT34='$OUT34' CP34='$CP34' L='$L' failed=0; \
    run_sdl sdl-vxgl -Dorg.lwjgl.sdl.libname='$LAYER/libSDL3.dylib' -Dorg.lwjgl.opengl.libname='$LAYER/libGL_mesa.dylib'; exit \$failed" \
  || failed=1
if [ -f "$LAYER/libMoltenVK.dylib" ]; then
  env "${MVK_ENV[@]}" \
    bash -c "$(declare -f run_sdl); JAVA25='$JAVA25' WS='$WS' OUT34='$OUT34' CP34='$CP34' L='$L' failed=0; \
      run_sdl sdl-vxgl-mvk -Dorg.lwjgl.sdl.libname='$LAYER/libSDL3.dylib' -Dorg.lwjgl.opengl.libname='$LAYER/libGL_mesa.dylib'; exit \$failed" \
    || failed=1
  # 26.x's Vulkan device probe: with LWJGL's own MoltenVK, Zink's is a second copy
  # (Objective-C "implemented in both"); with org.lwjgl.vulkan.libname set to ours,
  # as the launcher does on backend C, there must be one.
  env "${MVK_ENV[@]}" \
    bash -c "$(declare -f run_sdl); JAVA25='$JAVA25' WS='$WS' OUT34='$OUT34' CP34='$CP34' L='$L' failed=0; \
      run_sdl sdl-mvk-probe2 -Dvxgl.test.vulkanProbe=true -Dorg.lwjgl.sdl.libname='$LAYER/libSDL3.dylib' -Dorg.lwjgl.opengl.libname='$LAYER/libGL_mesa.dylib'; \
      run_sdl sdl-mvk-probe1 -Dvxgl.test.vulkanProbe=true -Dorg.lwjgl.vulkan.libname='$LAYER/libMoltenVK.dylib' -Dorg.lwjgl.sdl.libname='$LAYER/libSDL3.dylib' -Dorg.lwjgl.opengl.libname='$LAYER/libGL_mesa.dylib'; exit \$failed" \
    || failed=1
  for run in sdl-mvk-probe2 sdl-mvk-probe1; do
    copies=$(grep -c 'Class MVK.* is implemented in both' "$L/$run.log" || true)
    printf '%-12s MoltenVK classes loaded twice: %s\n' "$run" "$copies"
  done
  if grep -q 'is implemented in both' "$L/sdl-mvk-probe1.log"; then
    echo "sdl-mvk-probe1 FAILED: two copies of MoltenVK with org.lwjgl.vulkan.libname set" >&2; failed=1
  fi
fi
exit $failed
