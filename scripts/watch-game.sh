#!/usr/bin/env bash
# Logs a running Minecraft's memory until it exits, for M2's "30 minutes with
# flat memory" check. Waits for the game to start (from the app or vxl), then
# every INTERVAL seconds records its resident size, its physical footprint
# (what Activity Monitor calls Memory; it includes Metal/GPU allocations) and
# the IOAccelerator (GPU) part of it.
#   scripts/watch-game.sh [--interval SECONDS] [--wait SECONDS]
# Start it, then press Play within --wait seconds (default 10 minutes).
# It keeps the Mac awake while the game runs.
# Writes build/logs/memory/game-<time>.csv and prints a summary at the end.
set -euo pipefail
. "$(dirname "$0")/env.sh"
INTERVAL=30; WAIT=600
while [ $# -gt 0 ]; do
  case "$1" in
    --interval) INTERVAL="$2"; shift 2 ;;
    --wait) WAIT="$2"; shift 2 ;;
    *) echo "unknown option $1" >&2; exit 2 ;;
  esac
done

# Vanilla, Fabric/Quilt (Knot) and Forge/NeoForge (BootstrapLauncher) main classes.
find_game() { pgrep -f "net.minecraft.client.main.Main|launch.knot.KnotClient|cpw.mods.bootstraplauncher|net.neoforged.fml.startup" | head -1; }
echo "waiting up to ${WAIT}s for Minecraft to start…"
waited=0; pid=""
while [ -z "$pid" ]; do
  pid="$(find_game || true)"
  [ -n "$pid" ] && break
  [ "$waited" -ge "$WAIT" ] && { echo "Minecraft did not start within ${WAIT}s" >&2; exit 1; }
  sleep 5; waited=$((waited + 5))
done

args="$(ps -o args= -p "$pid" || true)"
backend="apple-gl"
case "$args" in *org.lwjgl.vulkan.libname=*vxgl*) backend="zink-moltenvk" ;; *org.lwjgl.opengl.libname=*vxgl*) backend="zink-kosmickrisp" ;; esac
version="$(printf '%s\n' "$args" | tr ' ' '\n' | grep -A1 '^--version$' | tail -1)"
mkdir -p "$LOGS/memory"
CSV="$LOGS/memory/game-$(date +%Y%m%dT%H%M%S).csv"
start=$(date +%s)
echo "# pid=$pid version=$version backend=$backend interval=${INTERVAL}s start=$start" > "$CSV"
echo "seconds,rss_mb,footprint_mb,ioaccelerator_mb" >> "$CSV"
echo "watching pid $pid ($version on $backend) → $CSV"
# Keep the Mac from idle-sleeping while the game runs (a sleep would split the run).
caffeinate -i -w "$pid" &

while kill -0 "$pid" 2>/dev/null; do
  now=$(( $(date +%s) - start ))
  rss_kb="$(ps -o rss= -p "$pid" 2>/dev/null | tr -d ' ' || true)"
  fp="$(footprint -f bytes -p "$pid" 2>/dev/null || true)"
  total="$(printf '%s\n' "$fp" | sed -nE 's/.*Footprint: ([0-9]+) B.*/\1/p' | head -1)"
  gpu="$(printf '%s\n' "$fp" | awk '$NF=="IOAccelerator" && $2=="B" {print $1; exit}')"
  [ -n "$rss_kb" ] && [ -n "$total" ] || break
  awk -v s="$now" -v r="$rss_kb" -v t="$total" -v g="${gpu:-0}" \
    'BEGIN { printf "%d,%.1f,%.1f,%.1f\n", s, r/1024, t/1048576, g/1048576 }' >> "$CSV"
  sleep "$INTERVAL"
done
echo "Minecraft (pid $pid) exited."

python3 -I - "$CSV" <<'PY'
import csv, sys
path = sys.argv[1]
rows = [r for r in csv.reader(l for l in open(path) if not l.startswith("#"))][1:]
rows = [(int(s), float(r), float(f), float(g)) for s, r, f, g in rows]
if len(rows) < 3:
    print("too few samples"); sys.exit(0)
def slope(pts):  # MB per minute, least squares
    n = len(pts); mx = sum(x for x, _ in pts) / n; my = sum(y for _, y in pts) / n
    d = sum((x - mx) ** 2 for x, _ in pts)
    return 0.0 if d == 0 else sum((x - mx) * (y - my) for x, y in pts) / d * 60
dur = rows[-1][0]
settled = [r for r in rows if r[0] >= 300] or rows[len(rows) // 2:]
print(f"duration {dur // 60} min {dur % 60} s, {len(rows)} samples")
for i, name in ((2, "footprint"), (1, "resident"), (3, "GPU (IOAccelerator)")):
    vals = [r[i] for r in settled]
    print(f"{name:>20}: from 5 min {settled[0][i]:.0f} MB → end {rows[-1][i]:.0f} MB, "
          f"max {max(r[i] for r in rows):.0f} MB, trend after 5 min {slope([(r[0], r[i]) for r in settled]):+.1f} MB/min")
PY
echo "csv: $CSV"
