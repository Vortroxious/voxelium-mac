#!/usr/bin/env bash
# Runs vxgl-conformance on every backend that is built and fails if any scene fails.
# Logs: build/logs/conformance/<run>.log. Usage: scripts/test-layer.sh [--frames N]
set -euo pipefail
. "$(dirname "$0")/env.sh"
"$WS/scripts/build-conformance.sh" >/dev/null
BIN="$BUILD/conformance/vxgl-conformance"
L="$LOGS/conformance"; mkdir -p "$L"
FRAMES=(); [ "${1:-}" = "--frames" ] && FRAMES=(--frames "$2")
failed=0
run() {  # name, args...
  local name="$1"; shift
  if "$BIN" "$@" > "$L/$name.log" 2>&1; then status=ok; else status=FAILED; failed=1; fi
  printf '%-28s %s  %s\n' "$name" "$status" "$(grep VXGL_CONFORMANCE "$L/$name.log" | tail -1)"
}
# Backend C: MoltenVK has no geometry shaders (geometryShader = 0), and float
# atomic add on shared memory gives wrong sums there (KNOWN_ISSUES), so those
# two scenes may fail; any other failure fails the run.
run_mvk() {  # name, args...
  local name="$1"; shift
  "$BIN" "$@" > "$L/$name.log" 2>&1 || true
  local other; other=$(grep -E '^SCENE +[a-z0-9_]+ +FAIL' "$L/$name.log" | awk '{print $2}' | grep -vx -e geometry_shader -e shared_float_atomic || true)
  if grep -q '^VXGL_CONFORMANCE' "$L/$name.log" && [ -z "$other" ]; then status=ok; else status=FAILED; failed=1; fi
  printf '%-28s %s  %s\n' "$name" "$status" "$(grep VXGL_CONFORMANCE "$L/$name.log" | tail -1) (geometry_shader and shared_float_atomic may fail)"
}
run native-gl41 --backend native ${FRAMES[@]+"${FRAMES[@]}"}
run native-legacy --backend native --compat
KK="$BUILD/mesa/kosmickrisp"
if [ -f "$KK/libEGL_mesa.dylib" ]; then
  "$BIN" --vulkan-info "$KK/libvulkan_kosmickrisp.dylib" > "$L/vulkan-info-kosmickrisp.log" 2>&1 || failed=1
  run zink-kk-override46 --backend zink --lib "$KK" --override 4.6 ${FRAMES[@]+"${FRAMES[@]}"}
  run zink-kk-override46-compat --backend zink --lib "$KK" --override 4.6 --compat
else
  echo "zink-kk: not built (scripts/build-mesa.sh)"
fi
VX="$BUILD/vxgl"
export MVK_CONFIG_LOG_LEVEL="${MVK_CONFIG_LOG_LEVEL:-1}"   # MoltenVK: errors only
export MVK_CONFIG_FULL_IMAGE_VIEW_SWIZZLE=1   # as the game gets it (GLLayer.swift)
if [ -f "$VX/libMoltenVK.dylib" ] && [ -f "$VX/libEGL_mesa.dylib" ]; then
  "$BIN" --vulkan-info "$VX/libMoltenVK.dylib" > "$L/vulkan-info-moltenvk.log" 2>&1 || failed=1
  run_mvk zink-mvk-override46 --backend zink --lib "$VX" --vulkan libMoltenVK.dylib --override 4.6 ${FRAMES[@]+"${FRAMES[@]}"}
  run_mvk zink-mvk-override46-compat --backend zink --lib "$VX" --vulkan libMoltenVK.dylib --override 4.6 --compat
else
  echo "zink-mvk: not packaged (scripts/fetch-moltenvk.sh, then scripts/package-layer.sh)"
fi
exit $failed
