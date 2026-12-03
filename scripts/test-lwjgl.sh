#!/usr/bin/env bash
# Runs Layer/lwjgl-test with Minecraft 1.21.11's own LWJGL (3.3.3, from game/)
# on Temurin 21, twice: stock (Mojang's GLFW, Apple GL) and through the GL
# layer (build/vxgl). Needs a JDK for javac (any 21+; /usr/libexec/java_home).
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
  printf '%-6s %s  %s\n' "$name" "$status" "$(grep -E 'GL_RENDERER|ms a frame' "$L/$name.log" | tr '\n' ' ')"
}
run stock
env VXGL_EGL_LIBRARY="$LAYER/libEGL_mesa.dylib" \
    ZINK_VULKAN_LIBRARY="$LAYER/libvulkan_kosmickrisp.dylib" \
    MESA_LOADER_DRIVER_OVERRIDE=zink GALLIUM_DRIVER=zink \
    MESA_GL_VERSION_OVERRIDE=4.6 MESA_GLSL_VERSION_OVERRIDE=460 \
    MESA_SHADER_CACHE_DIR="$WS/.cache/mesa-shader-cache/lwjgl-test" \
  bash -c "$(declare -f run); JAVA='$JAVA' WS='$WS' OUT='$OUT' CP='$CP' L='$L' failed=0; \
    run vxgl -Dorg.lwjgl.glfw.libname='$LAYER/libglfw.dylib' -Dorg.lwjgl.opengl.libname='$LAYER/libGL_mesa.dylib'; exit \$failed" \
  || failed=1
exit $failed
