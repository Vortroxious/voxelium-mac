#!/usr/bin/env python3
"""Checks the window tests' screenshots (test-glfw.sh / test-sdl.sh with --hold).

    python3 -I scripts/check-screenshot.py <png>...

The tests hold a green triangle on an orange background (1.0, 0.5, 0.0), chosen
so that a red/blue swap in the presenter shows: the left edge, halfway down,
must be about (255, 128, 0) and the triangle's centre about (0, 255, 0).
Prints one line per file; exits 1 if any differs. Standard library only.
"""
import struct
import sys
import zlib

EXPECTED = [((0.10, 0.50), (255, 128, 0)), ((0.50, 0.70), (0, 255, 0))]
TOLERANCE = 12


def read_png(path):
    data = open(path, 'rb').read()
    if data[:8] != b'\x89PNG\r\n\x1a\n':
        raise ValueError('not a PNG')
    pos, idat = 8, b''
    width = height = color_type = None
    while pos < len(data):
        (length,) = struct.unpack('>I', data[pos:pos + 4])
        kind, chunk = data[pos + 4:pos + 8], data[pos + 8:pos + 8 + length]
        pos += 12 + length
        if kind == b'IHDR':
            width, height, depth, color_type, _, _, interlace = struct.unpack('>IIBBBBB', chunk)
            if depth != 8 or color_type not in (2, 6) or interlace:
                raise ValueError(f'unsupported PNG (depth {depth}, colour type {color_type}, interlace {interlace})')
        elif kind == b'IDAT':
            idat += chunk
    bpp = 3 if color_type == 2 else 4
    raw, stride = zlib.decompress(idat), width * bpp
    rows, prev, i = [], bytearray(stride), 0
    for _ in range(height):
        kind, line = raw[i], bytearray(raw[i + 1:i + 1 + stride])
        i += 1 + stride
        for x in range(stride):
            a = line[x - bpp] if x >= bpp else 0
            b = prev[x]
            c = prev[x - bpp] if x >= bpp else 0
            if kind == 1:
                line[x] = (line[x] + a) & 255
            elif kind == 2:
                line[x] = (line[x] + b) & 255
            elif kind == 3:
                line[x] = (line[x] + (a + b) // 2) & 255
            elif kind == 4:
                p = a + b - c
                pa, pb, pc = abs(p - a), abs(p - b), abs(p - c)
                line[x] = (line[x] + (a if pa <= pb and pa <= pc else b if pb <= pc else c)) & 255
        rows.append(bytes(line))
        prev = line
    return width, height, lambda x, y: tuple(rows[y][x * bpp:x * bpp + 3])


def main():
    if len(sys.argv) < 2:
        print(__doc__)
        return 2
    failed = 0
    for path in sys.argv[1:]:
        try:
            width, height, pixel = read_png(path)
        except (OSError, ValueError, zlib.error) as e:
            print(f'{path}: FAILED ({e})')
            failed = 1
            continue
        found = [pixel(int(width * fx), int(height * fy)) for (fx, fy), _ in EXPECTED]
        ok = all(max(abs(a - b) for a, b in zip(got, want)) <= TOLERANCE
                 for got, (_, want) in zip(found, EXPECTED))
        print(f'{path}: {"ok" if ok else "FAILED"} (background {found[0]}, triangle {found[1]}; '
              f'want {EXPECTED[0][1]}, {EXPECTED[1][1]})')
        failed |= not ok
    return failed


if __name__ == '__main__':
    sys.exit(main())
