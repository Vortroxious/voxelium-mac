#!/usr/bin/env bash
# Builds Layer/conformance into build/conformance/vxgl-conformance.
# GL and Vulkan headers come from the pinned Mesa checkout (scripts/build-mesa.sh fetch).
set -euo pipefail
. "$(dirname "$0")/env.sh"
INC="$THIRD_PARTY/mesa/src/include"
[ -f "$INC/GL/glcorearb.h" ] || { echo "Mesa headers missing: run scripts/build-mesa.sh fetch" >&2; exit 1; }
mkdir -p "$BUILD/conformance"
/usr/bin/clang -std=c11 -O1 -g -Wall -Wextra -Wno-unused-parameter -Wno-missing-field-initializers \
  -I"$INC" -o "$BUILD/conformance/vxgl-conformance" \
  "$WS"/Layer/conformance/{main,scenes,backend_egl,backend_cgl,vk_info}.c \
  -framework OpenGL
echo "built $BUILD/conformance/vxgl-conformance"
