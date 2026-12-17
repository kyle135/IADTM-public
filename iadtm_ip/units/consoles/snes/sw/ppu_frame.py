#!/usr/bin/env python3
# Author: Kyle D. Gilsdorf
"""Pictures from hvl/snes_rom_tb.sv's frame dump, and a comparison with a reference PNG.

Usage: ppu_frame.py DUMP OUT.png [REFERENCE.png]   (DUMP may be two fields woven, from +WEAVE)

Writes the frame as a PNG. With a reference, it finds where the picture sits in the reference
(screenshots often include overscan lines), and reports how many pixels differ by more than one
5-bit step per channel, as emulators and capture tools expand 5 bits to 8 in different ways.
"""
import struct
import sys
import zlib

WIDTH = 256
HEIGHT = 224
TOLERANCE_8BIT = 8


def read_bmp(data):
    """24-bit uncompressed BMP, as a few reference images are despite their name."""
    off, = struct.unpack('<I', data[10:14])
    w, h = struct.unpack('<ii', data[18:26])
    depth, = struct.unpack('<H', data[28:30])
    assert depth == 24, 'only 24-bit BMP'
    stride = (w * 3 + 3) & ~3
    img = []
    for row in range(abs(h)):
        y = abs(h) - 1 - row if h > 0 else row
        line = data[off + y * stride:off + y * stride + w * 3]
        img.append([(line[3 * x + 2], line[3 * x + 1], line[3 * x]) for x in range(w)])
    return w, abs(h), img


def read_png(path):
    data = open(path, 'rb').read()
    if data[:2] == b'BM':
        return read_bmp(data)
    assert data[:8] == b'\x89PNG\r\n\x1a\n', path
    pos = 8
    idat = b''
    palette = None
    trns = None
    while pos < len(data):
        n, kind = struct.unpack('>I4s', data[pos:pos + 8])
        body = data[pos + 8:pos + 8 + n]
        if kind == b'IHDR':
            w, h, depth, ctype, _, _, interlace = struct.unpack('>IIBBBBB', body)
            assert interlace == 0, 'interlaced PNG'
        elif kind == b'PLTE':
            palette = body
        elif kind == b'IDAT':
            idat += body
        pos += 12 + n
    raw = zlib.decompress(idat)
    channels = {0: 1, 2: 3, 3: 1, 4: 2, 6: 4}[ctype]
    bpp = max(1, channels * depth // 8)
    stride = (w * channels * depth + 7) // 8
    rows = []
    prev = bytearray(stride)
    p = 0
    for _ in range(h):
        f = raw[p]
        line = bytearray(raw[p + 1:p + 1 + stride])
        p += 1 + stride
        for i in range(stride):
            a = line[i - bpp] if i >= bpp else 0
            b = prev[i]
            c = prev[i - bpp] if i >= bpp else 0
            if f == 1:
                line[i] = (line[i] + a) & 255
            elif f == 2:
                line[i] = (line[i] + b) & 255
            elif f == 3:
                line[i] = (line[i] + (a + b) // 2) & 255
            elif f == 4:
                pa, pb, pc = abs(b - c), abs(a - c), abs(a + b - 2 * c)
                pr = a if pa <= pb and pa <= pc else (b if pb <= pc else c)
                line[i] = (line[i] + pr) & 255
        rows.append(line)
        prev = line
    img = []
    for line in rows:
        out = []
        for x in range(w):
            if ctype == 3:
                if depth == 8:
                    k = line[x]
                else:
                    k = (line[x * depth // 8] >> (8 - depth - (x * depth) % 8)) & ((1 << depth) - 1)
                out.append(tuple(palette[3 * k:3 * k + 3]))
            elif ctype == 2:
                out.append(tuple(line[3 * x:3 * x + 3]))
            elif ctype == 6:
                out.append(tuple(line[4 * x:4 * x + 3]))
            else:
                out.append((line[channels * x],) * 3)
        img.append(out)
    return w, h, img


def write_png(path, rows):
    h = len(rows)
    w = len(rows[0])

    def chunk(kind, body):
        return struct.pack('>I', len(body)) + kind + body + struct.pack('>I', zlib.crc32(kind + body))
    raw = b''.join(b'\0' + bytes(c for px in row for c in px) for row in rows)
    open(path, 'wb').write(b'\x89PNG\r\n\x1a\n' + chunk(b'IHDR', struct.pack('>IIBBBBB', w, h, 8, 2, 0, 0, 0))
                           + chunk(b'IDAT', zlib.compress(raw)) + chunk(b'IEND', b''))


def rgb8(c):
    r, g, b = c & 31, (c >> 5) & 31, (c >> 10) & 31
    return ((r << 3) | (r >> 2), (g << 3) | (g >> 2), (b << 3) | (b >> 2))


def weave_main():
    """A dump of two woven fields: 448 lines of 512, compared with a 512 x 448 reference."""
    values = [int(v, 16) for v in open(sys.argv[1]).read().split()]
    image = [[rgb8(values[y * 512 + x]) for x in range(512)] for y in range(448)]
    write_png(sys.argv[2], image)
    print(f"{sys.argv[1]}: {sum(1 for v in values if v)} of {len(values)} pixels are not black")
    if len(sys.argv) <= 3:
        return
    w, h, ref = read_png(sys.argv[3])
    print(f"reference {w} x {h}")
    assert w == 512 and h == 448, "woven frames compare only with a 512 x 448 reference"
    diff = 0
    first = None
    for y in range(448):
        for x in range(512):
            if max(abs(a - b) for a, b in zip(image[y][x], ref[y][x])) > TOLERANCE_8BIT:
                diff += 1
                first = first or (x, y, image[y][x], ref[y][x])
    print(f"{diff} of {448 * 512} pixels differ ({100.0 * diff / (448 * 512):.2f}%)"
          + (f", first at {first}" if first else ""))


def main():
    # A woven dump has one value a line, the usual one a main and sub pair.
    with open(sys.argv[1]) as dump:
        if len(dump.readline().split()) == 1:
            return weave_main()
    lines = open(sys.argv[1]).read().split('\n')
    pixels = []
    for row in range(HEIGHT):
        cells = [lines[row * WIDTH + x].split() for x in range(WIDTH)]
        pixels.append([int(c[0], 16) for c in cells])
    image = [[rgb8(c) for c in row] for row in pixels]
    write_png(sys.argv[2], image)
    nonblack = sum(1 for row in pixels for c in row if c)
    print(f"{sys.argv[1]}: {nonblack} of {WIDTH * HEIGHT} pixels are not black")
    if len(sys.argv) <= 3:
        return
    w, h, ref = read_png(sys.argv[3])
    print(f"reference {w} x {h}")
    # Scale a 512-wide reference by taking its main-screen (odd) columns.
    step = 2 if w >= 512 else 1
    rows = ref[1::2] if h >= 2 * HEIGHT else ref   # A 448-line reference doubles each row
    ref_lines = [[row[x] for x in range(step - 1, w, step)][:WIDTH] for row in rows]
    best = None
    # Nearest offsets first, so a picture that repeats takes the smallest one.
    for dy in sorted(range(-16, 33), key=abs):
        for dx in sorted(range(-8, 9), key=abs):
            diff = 0
            total = 0
            for y in range(0, HEIGHT):
                ry = y + dy
                if not 0 <= ry < len(ref_lines):
                    continue
                for x in range(0, WIDTH, 4):
                    rx = x + dx
                    if 0 <= rx < len(ref_lines[ry]):
                        total += 1
                        if max(abs(a - b) for a, b in zip(image[y][x], ref_lines[ry][rx])) > TOLERANCE_8BIT:
                            diff += 1
            if total > WIDTH * HEIGHT / 8 and (best is None or diff / total < best[0]):
                best = (diff / total, dx, dy)
    _, dx, dy = best
    diff = total = 0
    first = None
    for y in range(HEIGHT):
        ry = y + dy
        if not 0 <= ry < len(ref_lines):
            continue
        for x in range(WIDTH):
            rx = x + dx
            if 0 <= rx < len(ref_lines[ry]):
                total += 1
                if max(abs(a - b) for a, b in zip(image[y][x], ref_lines[ry][rx])) > TOLERANCE_8BIT:
                    diff += 1
                    first = first or (x, y, image[y][x], ref_lines[ry][rx])
    print(f"best offset dx={dx} dy={dy}: {diff} of {total} pixels differ ({100.0 * diff / total:.2f}%)"
          + (f", first at {first}" if first else ""))


if __name__ == "__main__":
    main()
