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
exit $failed
