#!/usr/bin/env python3
# Author: Kyle D. Gilsdorf
"""Compare a frame of nes_fpga_rom_tb with MAME's picture of the same ROM.

    mame nes -cart rom.nes -video none -sound none -nothrottle -seconds_to_run 3 \\
        -snapshot_directory DIR          # writes a PNG under DIR/nes
    compare_mame_frame.py frame.pgm DIR/nes/0000.png

frame.pgm is the bench's +fb_file (a NES_FRAME_BUFFER build): the 256x240 picture as NES
palette indices. MAME's picture is in RGB, so the two match when every index stands for one MAME
colour throughout (two indices may share a colour, as $20 and $30 do). Exits 1 and lists the first differing pixels otherwise. Use a ROM that
shows a still picture.
"""
import collections
import struct
import sys
import zlib
from pathlib import Path

W, H = 256, 240


def read_pgm(path):
    data = Path(path).read_bytes()
    head = b"P5\n256 240\n63\n"
    if not data.startswith(head) or len(data) != len(head) + W * H:
        raise SystemExit(f"{path}: expected the bench's 256x240 +fb_file")
    return [list(data[len(head) + y * W:][:W]) for y in range(H)]


def read_png(path):
    data = Path(path).read_bytes()
    pos, idat, plte, header = 8, b"", b"", None
    while pos < len(data):
        size, kind = struct.unpack(">I4s", data[pos:pos + 8])
        body = data[pos + 8:pos + 8 + size]
        pos += size + 12
        if kind == b"IHDR":
            header = struct.unpack(">IIBBBBB", body)
        elif kind == b"PLTE":
            plte = body
        elif kind == b"IDAT":
            idat += body
    width, height, depth, color, _, _, interlace = header
    channels = {2: 3, 3: 1, 6: 4}.get(color)
    if (width, height) != (W, H) or depth != 8 or channels is None or interlace:
        raise SystemExit(f"{path}: expected a {W}x{H} 8-bit image, got {header}")
    raw, stride, prev, rows = zlib.decompress(idat), width * channels, bytes(width * channels), []
    for y in range(height):
        kind, line = raw[y * (stride + 1)], bytearray(raw[y * (stride + 1) + 1:(y + 1) * (stride + 1)])
        for i in range(stride):
            a = line[i - channels] if i >= channels else 0
            b, c = prev[i], (prev[i - channels] if i >= channels else 0)
            if kind == 1:
                line[i] = (line[i] + a) & 255
            elif kind == 2:
                line[i] = (line[i] + b) & 255
            elif kind == 3:
                line[i] = (line[i] + (a + b) // 2) & 255
            elif kind == 4:
                p = a + b - c
                near = min((abs(p - a), 0, a), (abs(p - b), 1, b), (abs(p - c), 2, c))[2]
                line[i] = (line[i] + near) & 255
        prev = bytes(line)
        if color == 3:
            rows.append([tuple(plte[3 * v:3 * v + 3]) for v in line])
        else:
            rows.append([tuple(line[x * channels:x * channels + 3]) for x in range(width)])
    return rows


def main():
    if len(sys.argv) != 3:
        raise SystemExit(__doc__)
    ours, mame = read_pgm(sys.argv[1]), read_png(sys.argv[2])
    # Each index stands for the MAME colour it most often meets; any other is a difference.
    seen = collections.defaultdict(collections.Counter)
    for y in range(H):
        for x in range(W):
            seen[ours[y][x]][mame[y][x]] += 1
    stands_for = {index: c.most_common(1)[0][0] for index, c in seen.items()}
    bad = [(x, y) for y in range(H) for x in range(W) if stands_for[ours[y][x]] != mame[y][x]]
    print(f"{len(stands_for)} indices in our frame, "
          f"{len(bad)} of {W * H} pixels differ")
    for x, y in bad[:10]:
        print(f"  x {x} y {y}: ours ${ours[y][x]:02X}, MAME {bytes(mame[y][x]).hex()}")
    if len(stands_for) < 8:
        print("FAIL: too few indices to say anything")
        return 1
    print("FAIL" if bad else "PASS: the same picture")
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main())
