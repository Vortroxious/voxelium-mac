#!/usr/bin/env bash
# Builds ANGLE (OpenGL ES on Metal) for macOS from upstream source into
# build/angle/<arch>/ (libEGL.dylib, libGLESv2.dylib). This is backend D of
# PLAN.md §4: a comparison path, not the main layer. ANGLE's Metal backend stops
# at OpenGL ES 3.0 (docs/RESEARCH_TRANSLATION_LAYERS.md §2).
#
# The checkout (depot_tools + gclient sync of ANGLE and its third-party deps) is
# several GB, over the 2 GB that PLAN.md §10 says to ask about first. So nothing
# is downloaded unless ANGLE_DOWNLOAD_OK=1 is set, after the user has agreed.
#
#   ANGLE_DOWNLOAD_OK=1 scripts/build-angle.sh [arm64|x64]
#
# gn args follow Voxelium for iOS (zalithios scripts/build-angle.sh), for macOS.
set -euo pipefail
. "$(dirname "$0")/env.sh"

ARCH="${1:-arm64}"
case "$ARCH" in arm64|x64) ;; *) echo "arch must be arm64 or x64" >&2; exit 2 ;; esac
ANGLE_REV="${ANGLE_REV:-ec571b0bb94aeda4a4134b714775d81d445cb09b}"   # main on 2026-12-03
DEPOT="$TOOLS/depot_tools"
SRC="$THIRD_PARTY/angle/src"
OUTREL="out/mac-$ARCH"
DEST="$BUILD/angle/$ARCH"

if [ "${ANGLE_DOWNLOAD_OK:-0}" != "1" ] && [ ! -f "$SRC/.gclient_done" ]; then
  cat >&2 <<'MSG'
ANGLE needs depot_tools and a gclient checkout of several GB (over the 2 GB limit
agreed in PLAN.md). Ask the user first; then run with ANGLE_DOWNLOAD_OK=1.
MSG
  exit 3
fi

# depot_tools' caches (vpython, CIPD) inside the workspace.
export DEPOT_TOOLS_METRICS=0 DEPOT_TOOLS_UPDATE=0
export VPYTHON_VIRTUALENV_ROOT="$WS/.cache/vpython"
export CIPD_CACHE_DIR="$WS/.cache/cipd"
export GCLIENT_PY3=1
[ -d "$DEPOT" ] || git clone --depth 1 https://chromium.googlesource.com/chromium/tools/depot_tools.git "$DEPOT"
export PATH="$DEPOT:$PATH"

mkdir -p "$SRC"
cd "$SRC"
if [ ! -f .gclient ]; then
  gclient config --spec 'solutions = [
  { "name": ".", "url": "https://chromium.googlesource.com/angle/angle.git",
    "deps_file": "DEPS", "managed": False, "custom_vars": {} },
]
target_os = ["mac"]'
fi
gclient sync -Rf --no-history --with_branch_heads --revision ".@$ANGLE_REV"
touch .gclient_done

mkdir -p "$OUTREL"
cat > "$OUTREL/args.gn" <<GN
target_os = "mac"
target_cpu = "$ARCH"
is_component_build = false
is_debug = false
symbol_level = 1
angle_standalone = false
angle_build_tests = false
build_angle_deqp_tests = false
angle_build_all = false
angle_has_frame_capture = false
angle_expose_non_conformant_extensions_and_versions = true
angle_enable_gl = false
angle_enable_vulkan = false
angle_enable_wgpu = false
angle_enable_swiftshader = false
angle_enable_null = false
angle_enable_metal = true
angle_enable_essl = true
angle_enable_glsl = true
GN
gn gen "$OUTREL"
autoninja -C "$OUTREL" libEGL libGLESv2

mkdir -p "$DEST"
cp "$OUTREL/libEGL.dylib" "$OUTREL/libGLESv2.dylib" "$DEST/"
cp LICENSE "$DEST/ANGLE-LICENSE.txt"
echo "ANGLE $(git rev-parse HEAD)" > "$DEST/BUILD-INFO.txt"
ls -la "$DEST"
