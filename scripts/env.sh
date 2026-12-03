# Source this from every build script: it keeps caches, temp files and tools
# inside the workspace (an APFS image on the SanDisk), never on the internal disk.
#   . "$(dirname "$0")/env.sh"

WS="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)"

if ! mount | grep -q " on $WS (apfs"; then
  echo "The workspace image is not mounted at $WS. Mount it with:" >&2
  echo "  diskutil image attach --mountPoint $WS ${WS}.sparsebundle" >&2
  return 1 2>/dev/null || exit 1
fi

export WS
export TOOLS="$WS/tools"
export THIRD_PARTY="$WS/third_party"
export BUILD="$WS/build"
export LOGS="$WS/build/logs"
mkdir -p "$TOOLS" "$THIRD_PARTY" "$BUILD" "$LOGS" "$WS/.cache/tmp"

export TMPDIR="$WS/.cache/tmp/"
export XDG_CACHE_HOME="$WS/.cache"
export CLANG_MODULE_CACHE_PATH="$WS/.cache/clang-modules"
export PIP_CACHE_DIR="$WS/.cache/pip"
export MAMBA_ROOT_PREFIX="$TOOLS/mamba-root"
export CONDA_PKGS_DIRS="$TOOLS/mamba-root/pkgs"
export MESA_SHADER_CACHE_DIR="$WS/.cache/mesa-shader-cache"
export GRADLE_USER_HOME="$WS/.cache/gradle"
export JOBS="$(sysctl -n hw.ncpu)"
