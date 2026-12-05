#!/usr/bin/env python3
"""Splits a game log by shader pack and summarises each part, for the M4 table
in docs/COMPATIBILITY.md.

    python3 -I scripts/pack-report.py <game log> [<memory csv from watch-game.sh>]

Iris logs "Using shaderpack: X" when a pack is turned on (at start-up or from its
Shader Packs screen) and "Shaders are disabled …" when none is. Each part runs from
one of those lines to the next (or to "Stopping!"). For each part it prints:
  - how long it lasted;
  - the VXGL presenter's 10-second frame lines (backends B and C only; Apple GL has
    none): FPS over the windows that lie wholly inside the part, so the compile
    hitch at the switch is left out, and the slowest frame including it;
  - the peak memory footprint, from the presenter lines or the watch-game.sh CSV;
  - every ERROR line, WARN lines about shaders or programs, and MoltenVK and Mesa
    errors from stderr (repeats counted).
No game code runs; the log is only read.
"""
import csv
import datetime as dt
import re
import sys

EVENT = re.compile(r'<log4j:Event[^>]*timestamp="(\d+)"[^>]*level="(\w+)"')
MESSAGE = re.compile(r'<!\[CDATA\[(.*?)(\]\]>|$)')
STATS = re.compile(r'\[VXGL\] (\d\d):(\d\d):(\d\d) frames: (\d+) in ([\d.]+) s, ([\d.]+) fps, mean ([\d.]+) ms, '
                   r'slowest ([\d.]+) ms, footprint (-?[\d.]+) MB')
INTERESTING_WARN = re.compile(r'shader|program|compil|glsl|pipeline|iris', re.I)
KK_COMPILE = re.compile(r'compiled (\d+) in (\d+) ms \(slowest (\d+) ms\); from cache (\d+) in (\d+) ms .*?'
                        r'Metal: (\d+) libraries (\d+) ms, (\d+) render pipelines (\d+) ms')


def read_log(path):
    """(events, stats): events are (epoch s, level, message); stats are dicts."""
    events, stats, compiles = [], [], []
    stamp, level, in_event, in_throwable, mvk_detail = None, None, False, False, False
    day = None
    with open(path, errors='replace') as f:
        for line in f:
            m = EVENT.search(line)
            if m:
                stamp, level = int(m.group(1)) / 1000.0, m.group(2)
                in_event = True
                if day is None:
                    day = dt.datetime.fromtimestamp(stamp).replace(hour=0, minute=0, second=0, microsecond=0)
                continue
            if in_event and ('<log4j:Message>' in line or '<log4j:Throwable>' in line):
                in_throwable = '<log4j:Throwable>' in line
                m = MESSAGE.search(line)
                text = m.group(1) if m else ''
                events.append((stamp, level if not in_throwable else 'THROWABLE', text))
                continue
            if '</log4j:Event>' in line:
                in_event = in_throwable = False
                continue
            m = STATS.search(line)
            if m:
                mvk_detail = False
            if m and day is not None:
                h, mi, s = int(m.group(1)), int(m.group(2)), int(m.group(3))
                end = (day + dt.timedelta(hours=h, minutes=mi, seconds=s)).timestamp()
                if stamp and end < stamp - 43200:  # past midnight
                    end += 86400
                stats.append(dict(end=end, frames=int(m.group(4)), seconds=float(m.group(5)), fps=float(m.group(6)),
                                  slowest=float(m.group(8)), footprint=float(m.group(9))))
            elif line.startswith('[mvk-error]'):
                mvk_detail = True
                events.append((stamp or 0, 'STDERR-ERROR', line.strip()))
            elif mvk_detail and line.strip():
                # MoltenVK puts the reason on the next line.
                mvk_detail = False
                events.append((stamp or 0, 'STDERR-ERROR', '  ' + line.strip()))
            elif line.startswith('[kk-compile]'):
                # KosmicKrisp's running compile totals (Mesa patch 0010), at most every 2 s.
                m = KK_COMPILE.search(line)
                if m:
                    compiles.append(dict(stamp=stamp or 0, n=int(m.group(1)), ms=int(m.group(2)),
                                         cached_n=int(m.group(4)), cached_ms=int(m.group(5)),
                                         metal_ms=int(m.group(7)) + int(m.group(9))))
            elif line.startswith('Failed to create MTLLibrary') or line.startswith('[kk-msl] begin'):
                # KosmicKrisp's Metal compile errors (patch 0009 then prints the source as [kk-msl] lines).
                events.append((stamp or 0, 'STDERR-ERROR', line.strip()))
            elif line.startswith('[VXGL]') or line.startswith('MESA:') or line.startswith('WARNING: Some incorrect'):
                level_ = 'STDERR-ERROR' if 'error' in line.lower() else 'STDERR'
                events.append((stamp or 0, level_, line.strip()))
    return events, stats, compiles


def read_memory(path):
    rows, start = [], None
    with open(path) as f:
        for line in f:
            m = re.search(r'start=(\d+)', line)
            if line.startswith('#'):
                start = int(m.group(1)) if m else None
                continue
            if line.startswith('seconds') or start is None:
                continue
            r = next(csv.reader([line]))
            rows.append((start + int(r[0]), float(r[2])))
    return rows


def main():
    if len(sys.argv) < 2:
        print(__doc__)
        sys.exit(2)
    events, stats, compiles = read_log(sys.argv[1])
    memory = read_memory(sys.argv[2]) if len(sys.argv) > 2 else []

    renderer = next((t.split(': ', 1)[1] for _, _, t in events if t.startswith('OpenGL Renderer:')), None) \
        or next((t for _, _, t in events if t.startswith('Using graphics device:')), '?')
    print(f'log: {sys.argv[1]}')
    print(f'renderer: {renderer}')

    parts = []
    for stamp, level, text in events:
        pack = None
        if text.startswith('Using shaderpack: '):
            pack = text[len('Using shaderpack: '):]
        elif text.startswith('Shaders are disabled'):
            pack = '(no pack)'
        elif text == 'Stopping!':
            pack = 'END'
        if pack:
            if parts and parts[-1]['end'] is None:
                parts[-1]['end'] = stamp
            if pack != 'END':
                parts.append(dict(pack=pack, start=stamp, end=None))
    last = max((s for s, _, _ in events if s), default=0)
    if parts and parts[-1]['end'] is None:
        parts[-1]['end'] = last

    for p in parts:
        inside = [s for s in stats if p['start'] <= s['end'] <= p['end'] + 1]
        clean = [s for s in inside if s['end'] - s['seconds'] >= p['start']]
        frames = sum(s['frames'] for s in clean)
        seconds = sum(s['seconds'] for s in clean)
        fps = f'{frames / seconds:.1f} fps over {seconds:.0f} s' if seconds else 'no clean 10 s window'
        slowest = max((s['slowest'] for s in inside), default=None)
        peak = max([s['footprint'] for s in inside] + [m for t, m in memory if p['start'] <= t <= p['end']], default=None)
        found = [(lvl, t) for s, lvl, t in events if p['start'] <= s <= p['end'] and
                 (lvl in ('ERROR', 'FATAL', 'THROWABLE', 'STDERR-ERROR') or (lvl == 'WARN' and INTERESTING_WARN.search(t)))]
        # The same line many times (a pipeline per draw) is shown once, with a count.
        counts = {}
        for item in found:
            counts[item] = counts.get(item, 0) + 1
        problems = [(lvl if n == 1 else f'{lvl} x{n}', t) for (lvl, t), n in counts.items()]
        when = dt.datetime.fromtimestamp(p['start']).strftime('%H:%M:%S')
        print(f"\n== {p['pack']}  (from {when}, {p['end'] - p['start']:.0f} s)")
        if stats or memory:
            print(f'   frames: {fps}' + (f', slowest {slowest:.0f} ms' if slowest is not None else ''))
            print(f'   peak footprint: {peak:.0f} MB' if peak is not None else '   peak footprint: -')
        before = [c for c in compiles if c['stamp'] < p['start']]
        # A totals line belongs to the pack loaded when it was printed: [start, next pack's start).
        upto = [c for c in compiles if c['stamp'] < p['end'] or p is parts[-1]]
        if upto and upto[-1] is not (before[-1] if before else None):
            a = before[-1] if before else dict(n=0, ms=0, cached_n=0, cached_ms=0, metal_ms=0)
            b = upto[-1]
            n, ms = b['n'] - a['n'], b['ms'] - a['ms']
            total = ms + b['cached_ms'] - a['cached_ms']
            print(f"   shader compiles (KosmicKrisp): {n} in {ms / 1000:.1f} s"
                  + (f" ({ms / n:.0f} ms each)" if n else '')
                  + (f", {100 * (b['metal_ms'] - a['metal_ms']) / total:.0f}% of it in Metal" if total else '')
                  + f"; {b['cached_n'] - a['cached_n']} from cache in {(b['cached_ms'] - a['cached_ms']) / 1000:.1f} s")
        print(f'   errors/shader warnings: {len(problems)}')
        for lvl, t in problems[:12]:
            print(f'     {lvl}: {t[:300]}')
        if len(problems) > 12:
            print(f'     … {len(problems) - 12} more')


if __name__ == '__main__':
    main()
