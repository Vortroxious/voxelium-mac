#!/usr/bin/env bash
# Builds Layer/conformance into build/conformance/vxgl-conformance.
# GL and Vulkan headers come from the pinned Mesa checkout (scripts/build-mesa.sh fetch).
set -euo pipefail
. "$(dirname "$0")/env.sh"
INC="$THIRD_PARTY/mesa/src/include"
[ -f "$INC/GL/glcorearb.h" ] || { echo "Mesa headers missing: run scripts/build-mesa.sh fetch" >&2; exit 1; }
# ARCH=x86_64 builds the Intel copy, vxgl-conformance-x86_64 (run it with arch -x86_64).
ARCH="${ARCH:-$(uname -m)}"
NAME=vxgl-conformance; [ "$ARCH" = "$(uname -m)" ] || NAME="vxgl-conformance-$ARCH"
mkdir -p "$BUILD/conformance"
/usr/bin/clang -arch "$ARCH" -std=c11 -O1 -g -Wall -Wextra -Wno-unused-parameter -Wno-missing-field-initializers \
  -I"$INC" -o "$BUILD/conformance/$NAME" \
  "$WS"/Layer/conformance/{main,scenes,backend_egl,backend_cgl,vk_info}.c \
  -framework OpenGL
echo "built $BUILD/conformance/$NAME"
