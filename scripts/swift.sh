#!/usr/bin/env bash
# Runs `swift <args>` with every cache inside the workspace, e.g.
#   scripts/swift.sh build    scripts/swift.sh test
set -euo pipefail
. "$(dirname "$0")/env.sh"
cd "$WS"
sub="$1"; shift
exec swift "$sub" --scratch-path "$WS/.build" --cache-path "$WS/.cache/swiftpm" \
  --config-path "$WS/.cache/swiftpm-config" --security-path "$WS/.cache/swiftpm-security" "$@"
