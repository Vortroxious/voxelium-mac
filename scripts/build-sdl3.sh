#!/usr/bin/env bash
# Builds SDL 3.4.22 with the VXGL patches (patches/sdl3/) as
# build/sdl3/libSDL3.dylib, the SDL that LWJGL 3.4.x loads for Minecraft
# 26.x on backend B (-Dorg.lwjgl.sdl.libname). Minecraft 26.3 bundles SDL
# 3.4.14; SDL keeps its ABI within 3.x, and 3.4.22 is the newest stable
# release (checked 2026-12-03).
#
# With VXGL_EGL_LIBRARY unset it behaves like stock SDL; with it set to Mesa's
# libEGL, desktop OpenGL contexts come from Mesa's surfaceless EGL (Zink) and
# are presented through an SDL Metal view (src/video/cocoa/SDL_cocoavxgl.m).
# Needs CMake in tools/cmake (copied from the CMake 4.4.4 release).
set -euo pipefail
. "$(dirname "$0")/env.sh"

SDL_V="3.4.22"
SDL_SHA256="60311d7eb782ba4db8dcf29c01c25e04071973a464a31dd96016dcdbe3ec9427"
TARBALL="$WS/.cache/dl/SDL3-$SDL_V.tar.gz"
SRC="$THIRD_PARTY/sdl3/src"
ARCH="${ARCH:-$(uname -m)}"
# Another architecture (ARCH=x86_64 for Intel Macs) goes to its own folder.
OBJ="$WS/.cache/sdl3-build"; OUT="$BUILD/sdl3"
[ "$ARCH" = "$(uname -m)" ] || { OBJ="$OBJ-$ARCH"; OUT="$OUT-$ARCH"; }
MIN_MACOS="14.0"
CMAKE="$TOOLS/cmake/CMake.app/Contents/bin/cmake"
[ -x "$CMAKE" ] || { echo "CMake missing at $CMAKE" >&2; exit 1; }

# Fetch and check the release tarball.
if [ ! -f "$TARBALL" ]; then
  mkdir -p "$(dirname "$TARBALL")"
  curl -fL --retry 10 -C - -o "$TARBALL.part" \
    "https://github.com/libsdl-org/SDL/releases/download/release-$SDL_V/SDL3-$SDL_V.tar.gz"
  mv "$TARBALL.part" "$TARBALL"
fi
echo "$SDL_SHA256  $TARBALL" | shasum -a 256 -c - >/dev/null

# A clean tree, then our patches in order.
rm -rf "$SRC"
mkdir -p "$SRC"
tar -xzf "$TARBALL" -C "$SRC" --strip-components 1
for p in "$WS"/patches/sdl3/*.patch; do
  [ -e "$p" ] || continue
  patch -s -p1 -d "$SRC" < "$p" || { echo "patch failed: $(basename "$p")" >&2; exit 1; }
  echo "applied $(basename "$p")"
done

# Audio is off: Minecraft plays sound through OpenAL and starts SDL with
# video only (SDL_Init(SDL_INIT_VIDEO)).
rm -rf "$OBJ"
"$CMAKE" -S "$SRC" -B "$OBJ" -G "Unix Makefiles" \
  -DCMAKE_BUILD_TYPE=Release \
  -DCMAKE_OSX_ARCHITECTURES="$ARCH" \
  -DCMAKE_OSX_DEPLOYMENT_TARGET="$MIN_MACOS" \
  -DCMAKE_C_COMPILER=/usr/bin/clang \
  -DSDL_SHARED=ON -DSDL_STATIC=OFF -DSDL_TEST_LIBRARY=OFF \
  -DSDL_TESTS=OFF -DSDL_EXAMPLES=OFF -DSDL_INSTALL=OFF \
  -DSDL_FRAMEWORK=OFF -DSDL_AUDIO=OFF \
  -DSDL_METAL=ON -DSDL_VULKAN=ON -DSDL_OPENGL=ON \
  -DCMAKE_INSTALL_NAME_DIR=@rpath >"$LOGS/sdl3-configure.log"
"$CMAKE" --build "$OBJ" -j "$JOBS" --target SDL3-shared >"$LOGS/sdl3-build.log" 2>&1 \
  || { tail -40 "$LOGS/sdl3-build.log" >&2; exit 1; }

LIB="$(find "$OBJ" -maxdepth 1 -name 'libSDL3*.dylib' -type f | head -1)"
[ -n "$LIB" ] || { echo "libSDL3 was not produced" >&2; exit 1; }
rm -rf "$OUT"
mkdir -p "$OUT/symbols" "$OUT/LICENSES"
cp "$LIB" "$OUT/libSDL3.dylib"
/usr/bin/install_name_tool -id @rpath/libSDL3.dylib "$OUT/libSDL3.dylib"
cp "$OUT/libSDL3.dylib" "$OUT/symbols/"
/usr/bin/strip -x "$OUT/libSDL3.dylib"
/usr/bin/codesign --force --sign - "$OUT/libSDL3.dylib" >/dev/null
cp "$SRC/LICENSE.txt" "$OUT/LICENSES/SDL3-LICENSE.txt"
{ echo "SDL $SDL_V with patches/sdl3/:"; (cd "$WS/patches/sdl3" && ls *.patch); } > "$OUT/LICENSES/BUILD-INFO-SDL3.txt"
rm -rf "$OBJ"
echo "built $OUT/libSDL3.dylib ($(dyld_info -exports "$OUT/libSDL3.dylib" | grep -c ' _SDL_') SDL exports)"
