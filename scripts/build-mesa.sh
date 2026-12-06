#!/usr/bin/env bash
# Builds Mesa's Zink (desktop OpenGL on Vulkan) + EGL + KosmicKrisp (Vulkan on
# Metal 4) for this Mac (arm64, macOS 26+) into build/mesa/<variant>/.
# This is backend B of PLAN.md §4. Recipe adapted from Voxelium for iOS
# (zalithios scripts/build-zink.sh).
#
# Stages (no argument = all; each skips work that is already done):
#   tools   micromamba + pinned conda-forge build tools in tools/ (LLVM/Clang,
#           libclc, SPIRV-LLVM-Translator, meson, ninja, ...). Build-time only:
#           none of them ships.
#   fetch   Mesa at $MESA_REV into third_party/mesa/src, patches/mesa/ applied
#   native  host build of Mesa's build-time compilers (mesa_clc, vtn_bindgen2,
#           kk_clc), which need LLVM
#   mac     the Zink + EGL + KosmicKrisp build itself, without LLVM, then
#           packaged into build/mesa/kosmickrisp/
#   x86_64  Zink + EGL for Intel Macs (backend C, on MoltenVK; KosmicKrisp is
#           Apple Silicon only), cross-compiled into build/mesa/zink-x86_64/
set -euo pipefail
. "$(dirname "$0")/env.sh"

MESA_REV="d6cc2dc2e49568416f1dde8518b951ff4c643d3a"   # main on 2026-12-03
MICROMAMBA_V="2.10.0-0"
# libclc on conda-forge stops at 22.1.x (LLVM 23 is out), so the whole LLVM set is 22.1.
LLVM_V="22.1"
CONDA_PKGS=(
  "python=3.12" "llvmdev=$LLVM_V" "clangdev=$LLVM_V" "libclc=$LLVM_V"
  "libllvmspirv=$LLVM_V" "spirv-tools=2026.4" "meson=1.12.1" "ninja=1.13.2"
  "pkg-config=0.29.2" "bison=3.8.2" "flex=2.6.4" "mako" "pyyaml"
  "packaging" "glslang=16.6.0" "expat"
)

ENVDIR="$TOOLS/mesa-env"
NATIVE="$TOOLS/mesa-native"
SRC="$THIRD_PARTY/mesa/src"
OUT="$BUILD/mesa/kosmickrisp"
STAGE="${1:-all}"

stage_tools() {
  local mm="$TOOLS/micromamba"
  if [ ! -x "$mm" ]; then
    mkdir -p "$TOOLS/dl"
    (
      cd "$TOOLS/dl"
      local base="https://github.com/mamba-org/micromamba-releases/releases/download/$MICROMAMBA_V"
      curl -fsSLo micromamba-osx-arm64 "$base/micromamba-osx-arm64"
      curl -fsSLo micromamba-osx-arm64.sha256 "$base/micromamba-osx-arm64.sha256"
      echo "$(awk '{print $1}' micromamba-osx-arm64.sha256)  micromamba-osx-arm64" | shasum -a 256 -c -
    )
    install -m 755 "$TOOLS/dl/micromamba-osx-arm64" "$mm"
  fi
  if [ ! -x "$ENVDIR/bin/meson" ]; then
    "$mm" create -y -p "$ENVDIR" --override-channels -c conda-forge "${CONDA_PKGS[@]}"
    "$mm" clean -y -a >/dev/null || true
  fi
  echo "llvm $("$ENVDIR/bin/llvm-config" --version), meson $("$ENVDIR/bin/meson" --version), ninja $("$ENVDIR/bin/ninja" --version)"
}

stage_fetch() {
  if [ ! -d "$SRC/.git" ]; then
    mkdir -p "$SRC"
    git -C "$SRC" init -q
    git -C "$SRC" remote add origin https://gitlab.freedesktop.org/mesa/mesa.git
  fi
  if [ "$(git -C "$SRC" rev-parse -q --verify HEAD 2>/dev/null)" != "$MESA_REV" ]; then
    git -C "$SRC" fetch -q --depth 1 origin "$MESA_REV"
  fi
  git -C "$SRC" checkout -q -f "$MESA_REV"
  # Back to a clean tree (keeping build dirs), then apply our patches in order.
  git -C "$SRC" reset -q --hard
  git -C "$SRC" clean -fdq -e '/build-*'
  local p
  for p in "$WS"/patches/mesa/*.patch; do
    [ -e "$p" ] || continue
    git -C "$SRC" apply --whitespace=nowarn "$p" || { echo "patch failed: $(basename "$p")" >&2; exit 1; }
    echo "applied $(basename "$p")"
  done
}

tool_env() {
  export PATH="$ENVDIR/bin:/usr/bin:/bin:/usr/sbin:/sbin"
  export PKG_CONFIG_PATH="$ENVDIR/lib/pkgconfig:$ENVDIR/share/pkgconfig"
}

stage_native() {
  [ -x "$NATIVE/bin/kk_clc" ] && { echo "native tools present"; return; }
  tool_env
  local b="$SRC/build-native"
  rm -rf "$b"
  meson setup "$b" "$SRC" --prefix "$NATIVE" -Dbuildtype=release \
    -Dplatforms=macos -Dgallium-drivers= -Dvulkan-drivers=kosmickrisp \
    -Dopengl=false -Dgles1=disabled -Dgles2=disabled -Degl=disabled -Dglx=disabled \
    -Dllvm=enabled -Dshared-llvm=enabled -Dzstd=disabled \
    -Dmesa-clc=enabled -Dinstall-mesa-clc=true \
    -Dprecomp-compiler=enabled -Dinstall-precomp-compiler=true \
    -Dc_args="-I$ENVDIR/include" -Dcpp_args="-I$ENVDIR/include" \
    -Dc_link_args="-Wl,-rpath,$ENVDIR/lib" -Dcpp_link_args="-Wl,-rpath,$ENVDIR/lib" \
    -Dbuild-tests=false
  ninja -C "$b" src/compiler/clc/mesa_clc src/compiler/spirv/vtn_bindgen2 src/kosmickrisp/clc/kk_clc
  mkdir -p "$NATIVE/bin"
  cp "$b/src/compiler/clc/mesa_clc" "$b/src/compiler/spirv/vtn_bindgen2" "$b/src/kosmickrisp/clc/kk_clc" "$NATIVE/bin/"
}

stage_mac() {
  tool_env
  export PATH="$NATIVE/bin:$PATH"
  # The shipping build must not pick up conda's libraries (SPIRV-Tools, libc++,
  # expat, zlib): only the macOS SDK. pkg-config is pointed at an empty dir.
  export PKG_CONFIG_PATH="$WS/.cache/empty-pkgconfig"
  export PKG_CONFIG_LIBDIR="$WS/.cache/empty-pkgconfig"
  mkdir -p "$PKG_CONFIG_LIBDIR"
  # Apple's compilers, not conda's clang (which links conda's libc++).
  export CC=/usr/bin/clang CXX=/usr/bin/clang++ OBJC=/usr/bin/clang OBJCXX=/usr/bin/clang++
  local b="$SRC/build-mac"
  if [ ! -f "$b/build.ninja" ]; then
    # SPIRV-Tools is only for CLC (done by the native tools) and SPIR-V dumps.
    meson setup "$b" "$SRC" --prefix "$b/install" -Dbuildtype=release -Db_ndebug=true \
      -Dplatforms= -Dgallium-drivers=zink -Dvulkan-drivers=kosmickrisp \
      -Dopengl=true -Dgles1=disabled -Dgles2=enabled -Degl=enabled -Dglx=disabled \
      -Dllvm=disabled -Dzstd=disabled -Dexpat=disabled -Dxmlconfig=disabled \
      -Dmesa-clc=system -Dprecomp-compiler=system \
      -Dvalgrind=disabled -Dlibunwind=disabled -Dlmsensors=disabled \
      -Dspirv-tools=disabled -Dbuild-tests=false -Dshader-cache=enabled
  fi
  ninja -C "$b"
  package "$b"
}

stage_x86_64() {
  tool_env
  export PKG_CONFIG_PATH="$WS/.cache/empty-pkgconfig"
  export PKG_CONFIG_LIBDIR="$WS/.cache/empty-pkgconfig"
  mkdir -p "$PKG_CONFIG_LIBDIR"
  export CC=/usr/bin/clang CXX=/usr/bin/clang++ OBJC=/usr/bin/clang OBJCXX=/usr/bin/clang++
  local b="$SRC/build-mac-x86_64" cross="$WS/.cache/meson-cross-x86_64.ini"
  local a="'-arch', 'x86_64', '-mmacosx-version-min=14.0'"
  cat > "$cross" <<CROSS
[binaries]
c = '/usr/bin/clang'
cpp = '/usr/bin/clang++'
objc = '/usr/bin/clang'
objcpp = '/usr/bin/clang++'
ar = '/usr/bin/ar'
strip = '/usr/bin/strip'
pkg-config = '$ENVDIR/bin/pkg-config'

[built-in options]
c_args = [$a]
cpp_args = [$a]
objc_args = [$a]
objcpp_args = [$a]
c_link_args = [$a]
cpp_link_args = [$a]
objc_link_args = [$a]
objcpp_link_args = [$a]

[host_machine]
system = 'darwin'
subsystem = 'macos'
kernel = 'xnu'
cpu_family = 'x86_64'
cpu = 'x86_64'
endian = 'little'
CROSS
  if [ ! -f "$b/build.ninja" ]; then
    meson setup "$b" "$SRC" --cross-file "$cross" --prefix "$b/install" -Dbuildtype=release -Db_ndebug=true \
      -Dplatforms= -Dgallium-drivers=zink -Dvulkan-drivers= \
      -Dopengl=true -Dgles1=disabled -Dgles2=enabled -Degl=enabled -Dglx=disabled \
      -Dllvm=disabled -Dzstd=disabled -Dexpat=disabled -Dxmlconfig=disabled \
      -Dmesa-clc=auto -Dprecomp-compiler=auto \
      -Dvalgrind=disabled -Dlibunwind=disabled -Dlmsensors=disabled \
      -Dspirv-tools=disabled -Dbuild-tests=false -Dshader-cache=enabled
  fi
  ninja -C "$b"
  OUT="$BUILD/mesa/zink-x86_64" SYMBOLS="$BUILD/mesa/symbols-x86_64" package "$b"
}

# Collect the libraries into $OUT with @rpath install names that find each other.
# Apple's tools (conda's install_name_tool is cctools-port).
install_name_tool() { /usr/bin/install_name_tool "$@"; }
strip() { /usr/bin/strip "$@"; }
codesign() { /usr/bin/codesign "$@"; }
package() {
  local b="$1" gallium f
  gallium="$(cd "$b/src/gallium/targets/dri" && ls libgallium-*.dylib | head -1)"
  rm -rf "$OUT"
  mkdir -p "$OUT/LICENSES"
  cp "$b/src/egl/libEGL.1.dylib" "$OUT/libEGL_mesa.dylib"
  cp "$b/src/gallium/targets/dri/$gallium" "$OUT/"
  cp "$b/src/mesa/glapi/darwin-libgl/libGL.1.dylib" "$OUT/libGL_mesa.dylib"
  [ -f "$b/src/kosmickrisp/vulkan/libvulkan_kosmickrisp.dylib" ] && cp "$b/src/kosmickrisp/vulkan/libvulkan_kosmickrisp.dylib" "$OUT/"
  install_name_tool -id @rpath/libGL_mesa.dylib "$OUT/libGL_mesa.dylib"
  install_name_tool -id @rpath/libEGL_mesa.dylib "$OUT/libEGL_mesa.dylib"
  install_name_tool -id "@rpath/$gallium" "$OUT/$gallium"
  [ -f "$OUT/libvulkan_kosmickrisp.dylib" ] && install_name_tool -id @rpath/libvulkan_kosmickrisp.dylib "$OUT/libvulkan_kosmickrisp.dylib"
  for f in "$OUT"/*.dylib; do
    # Replace build-tree rpaths with "next to me".
    otool -l "$f" | awk '/LC_RPATH/{r=1} r&&/ path /{print $2; r=0}' | while read -r rp; do
      install_name_tool -delete_rpath "$rp" "$f" 2>/dev/null || true
    done
    install_name_tool -add_rpath @loader_path "$f" 2>/dev/null || true
  done
  local syms="${SYMBOLS:-$BUILD/mesa/symbols}"
  mkdir -p "$syms"
  cp "$OUT"/*.dylib "$syms/"
  for f in "$OUT"/*.dylib; do
    strip -x "$f" 2>/dev/null || true
    codesign --force --sign - "$f" >/dev/null 2>&1
  done
  # Fail if anything links outside the system or this folder (e.g. conda's
  # libc++ or SPIRV-Tools): every @rpath library must be one of ours.
  local dep
  for f in "$OUT"/*.dylib; do
    for dep in $(otool -L "$f" | tail -n +2 | awk '{print $1}'); do
      case "$dep" in
        /usr/lib/*|/System/Library/*) ;;
        @rpath/*) [ -f "$OUT/${dep#@rpath/}" ] || { echo "$f links $dep, which is not in $OUT" >&2; exit 1; } ;;
        *) echo "$f links $dep, outside the system" >&2; exit 1 ;;
      esac
    done
  done
  cp "$SRC/docs/license.rst" "$OUT/LICENSES/mesa-license.rst"
  cp -R "$SRC/licenses" "$OUT/LICENSES/mesa-licenses"
  { echo "Mesa $MESA_REV with patches/mesa/:"; (cd "$WS/patches/mesa" && ls *.patch); } > "$OUT/LICENSES/BUILD-INFO.txt"
  ls -la "$OUT"
}

echo "build-mesa: stage=$STAGE mesa=$MESA_REV"
case "$STAGE" in
  tools) stage_tools ;;
  fetch) stage_fetch ;;
  native) stage_fetch; stage_native ;;
  mac) stage_fetch; stage_mac ;;
  x86_64) stage_fetch; stage_x86_64 ;;
  package) package "$SRC/build-mac" ;;
  all) stage_tools; stage_fetch; stage_native; stage_mac ;;
  *) echo "unknown stage $STAGE" >&2; exit 2 ;;
esac
