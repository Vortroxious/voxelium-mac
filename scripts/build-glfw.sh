#!/usr/bin/env bash
# Builds GLFW 3.5.1 with the VXGL patches (patches/glfw/) as
# build/glfw/libglfw.dylib, the GLFW that LWJGL loads for backend B
# (-Dorg.lwjgl.glfw.libname). With VXGL_EGL_LIBRARY unset it behaves like
# stock GLFW; with it set to Mesa's libEGL, OpenGL contexts come from Mesa's
# surfaceless EGL (Zink) and are presented through Metal (src/vxgl_present.m).
#
# GLFW is compiled directly with Apple's clang (no CMake needed): the source
# list is GLFW's own for Cocoa (src/CMakeLists.txt).
set -euo pipefail
. "$(dirname "$0")/env.sh"

GLFW_V="3.5.1"
GLFW_SHA256="5234f4f29473e9a06bc7847d8371858dd135d38466eeeaa652fdc9f8f9ff0c20"
TARBALL="$WS/.cache/dl/glfw-$GLFW_V.tar.gz"
SRC="$THIRD_PARTY/glfw/src"
ARCH="${ARCH:-$(uname -m)}"
# Another architecture (ARCH=x86_64 for Intel Macs) goes to its own folder.
OUT="$BUILD/glfw"; [ "$ARCH" = "$(uname -m)" ] || OUT="$BUILD/glfw-$ARCH"
OBJ="$OUT/obj"
MIN_MACOS="14.0"

# Fetch and check the release tarball.
if [ ! -f "$TARBALL" ]; then
  mkdir -p "$(dirname "$TARBALL")"
  curl -fL --retry 5 -o "$TARBALL.part" "https://github.com/glfw/glfw/archive/refs/tags/$GLFW_V.tar.gz"
  mv "$TARBALL.part" "$TARBALL"
fi
echo "$GLFW_SHA256  $TARBALL" | shasum -a 256 -c - >/dev/null

# A clean tree, then our patches in order.
rm -rf "$SRC"
mkdir -p "$SRC"
tar -xzf "$TARBALL" -C "$SRC" --strip-components 1
for p in "$WS"/patches/glfw/*.patch; do
  [ -e "$p" ] || continue
  patch -s -p1 -d "$SRC" < "$p" || { echo "patch failed: $(basename "$p")" >&2; exit 1; }
  echo "applied $(basename "$p")"
done

C_SOURCES=(context.c init.c input.c monitor.c platform.c vulkan.c window.c
           egl_context.c osmesa_context.c null_init.c null_monitor.c null_window.c
           null_joystick.c macos_time.c posix_module.c posix_thread.c)
OBJC_SOURCES=(cocoa_init.m cocoa_joystick.m cocoa_monitor.m cocoa_window.m
              nsgl_context.m vxgl_present.m)

rm -rf "$OBJ"
mkdir -p "$OBJ"
CFLAGS=(-arch "$ARCH" -mmacosx-version-min="$MIN_MACOS" -O2 -g
        -D_GLFW_COCOA -D_GLFW_BUILD_DLL -fvisibility=hidden
        -Wall -Wno-deprecated-declarations
        -I"$SRC/include" -I"$SRC/src")
objs=()
for f in "${C_SOURCES[@]}"; do
  /usr/bin/clang -std=c99 "${CFLAGS[@]}" -c "$SRC/src/$f" -o "$OBJ/${f%.*}.o"
  objs+=("$OBJ/${f%.*}.o")
done
for f in "${OBJC_SOURCES[@]}"; do
  /usr/bin/clang -x objective-c "${CFLAGS[@]}" -c "$SRC/src/$f" -o "$OBJ/${f%.*}.o"
  objs+=("$OBJ/${f%.*}.o")
done

/usr/bin/clang -dynamiclib -arch "$ARCH" -mmacosx-version-min="$MIN_MACOS" \
  -install_name @rpath/libglfw.dylib \
  -compatibility_version 3.5 -current_version "$GLFW_V" \
  "${objs[@]}" -o "$OUT/libglfw.dylib" \
  -framework Cocoa -framework IOKit -framework CoreFoundation \
  -framework QuartzCore -framework Metal

mkdir -p "$OUT/symbols"
cp "$OUT/libglfw.dylib" "$OUT/symbols/"
/usr/bin/strip -x "$OUT/libglfw.dylib"
/usr/bin/codesign --force --sign - "$OUT/libglfw.dylib" >/dev/null
mkdir -p "$OUT/LICENSES"
cp "$SRC/LICENSE.md" "$OUT/LICENSES/glfw-LICENSE.md"
{ echo "GLFW $GLFW_V with patches/glfw/:"; (cd "$WS/patches/glfw" && ls *.patch); } > "$OUT/LICENSES/BUILD-INFO.txt"
rm -rf "$OBJ"
echo "built $OUT/libglfw.dylib ($(nm -gU "$OUT/libglfw.dylib" | grep -c ' _glfw') glfw exports)"
