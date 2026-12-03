#!/usr/bin/env bash
# Builds and starts Voxelium.app with its data in the workspace's game/ folder.
set -euo pipefail
. "$(dirname "$0")/env.sh"
APP="$("$WS/scripts/build-app.sh" "${1:-debug}")"
export VXL_ROOT="${VXL_ROOT:-$WS/game}"
exec "$APP/Contents/MacOS/Voxelium"
