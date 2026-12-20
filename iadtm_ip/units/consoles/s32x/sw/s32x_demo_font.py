#!/usr/bin/env python3
# Author: Kyle D. Gilsdorf
"""The 32X demo's Mega Drive tiles from our 5x7 font (ss/sw/cdb_probe/cdb_font.h): ASCII 32 to
95, 4 bits a pixel, colour 1 with a shadow in colour 2.   s32x_demo_font.py <cdb_font.h> <out.bin>
"""
import re
import sys

rows = {}
for ch, body in re.findall(r"\['(.)'\] = \{([^}]*)\}", open(sys.argv[1]).read()):
    rows[ord(ch)] = [int(v, 16) for v in body.split(',')]
out = bytearray()
for code in range(32, 96):
    dot = [[0] * 8 for _ in range(8)]
    for y, bits in enumerate(rows.get(code, [0] * 7)):
        for x in range(5):
            if bits >> (4 - x) & 1:
                dot[y + 1][x + 2] = 2
    for y, bits in enumerate(rows.get(code, [0] * 7)):
        for x in range(5):
            if bits >> (4 - x) & 1:
                dot[y][x + 1] = 1
    for line in dot:
        out += bytes(line[i] << 4 | line[i + 1] for i in range(0, 8, 2))
open(sys.argv[2], 'wb').write(out)
