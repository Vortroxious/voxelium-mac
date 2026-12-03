#!/usr/bin/env bash
# Builds and runs `vxl` against the workspace's own game folder (game/), so
# nothing lands on the internal disk while developing.
set -euo pipefail
. "$(dirname "$0")/env.sh"
"$WS/scripts/swift.sh" build --product vxl >&2
export VXL_ROOT="${VXL_ROOT:-$WS/game}"
# The GL layer for --backend zink-kosmickrisp, when it is built.
[ -f "$WS/build/vxgl/libglfw.dylib" ] && export VXGL_LAYER_DIR="${VXGL_LAYER_DIR:-$WS/build/vxgl}"
exec "$WS/.build/debug/vxl" "$@"
