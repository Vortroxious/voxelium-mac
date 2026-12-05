#!/usr/bin/env bash
# Shader-compile cost on each backend: the conformance test's "compile" scene
# builds N programs about the size of a shader pack's composite pass and draws
# each once. Each backend runs three times with the same numbering:
#   cold  new programs (a fresh seed), so neither Mesa's nor Metal's cache has them;
#   warm  the same programs again, as when a pack is loaded a second time;
#   third the same again (on MoltenVK only the third load finds Metal's cache).
# Usage: scripts/bench-shaders.sh [N]   (default 60)
# Logs: build/logs/bench-shaders/<backend>-<cold|warm|third>.log
set -euo pipefail
. "$(dirname "$0")/env.sh"
N="${1:-60}"
"$WS/scripts/build-conformance.sh" >/dev/null
BIN="$BUILD/conformance/vxgl-conformance"
L="$LOGS/bench-shaders"; mkdir -p "$L"
CACHE="$WS/.cache/bench-shaders"
SEED=$(( ($(date +%s) % 100000) * 1000 ))
export MVK_CONFIG_LOG_LEVEL="${MVK_CONFIG_LOG_LEVEL:-1}"
export MVK_CONFIG_FULL_IMAGE_VIEW_SWIZZLE=1
failed=0
bench() {  # name, args...
  local name="$1"; shift
  rm -rf "$CACHE/$name"; mkdir -p "$CACHE/$name"
  for pass in cold warm third; do
    if MESA_SHADER_CACHE_DIR="$CACHE/$name" "$BIN" "$@" --scene compile --compile "$N" --seed "$SEED" > "$L/$name-$pass.log" 2>&1 \
       && grep -q '^COMPILE ' "$L/$name-$pass.log"; then
      printf '%-10s %-5s %s\n' "$name" "$pass" "$(grep '^COMPILE ' "$L/$name-$pass.log" | sed 's/^COMPILE //')"
    else
      printf '%-10s %-5s FAILED (%s)\n' "$name" "$pass" "$L/$name-$pass.log"; failed=1
    fi
    grep -h '^\[kk-compile\]' "$L/$name-$pass.log" | tail -1 | sed 's/^/           /' || true
  done
}
echo "N=$N programs, seed $SEED"
bench apple-gl --backend native
KK="$BUILD/mesa/kosmickrisp"
[ -f "$KK/libEGL_mesa.dylib" ] && bench zink-kk --backend zink --lib "$KK" --override 4.6
VX="$BUILD/vxgl"
[ -f "$VX/libMoltenVK.dylib" ] && bench zink-mvk --backend zink --lib "$VX" --vulkan libMoltenVK.dylib --override 4.6
exit $failed
