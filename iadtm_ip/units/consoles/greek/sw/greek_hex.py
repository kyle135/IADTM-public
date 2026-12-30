#!/usr/bin/env python3
# Author: Kyle D. Gilsdorf
"""A big-endian SH-2 image as 32-bit words for $readmemh: greek_hex.py <in.bin> <out.hex>"""
import sys

data = open(sys.argv[1], "rb").read()
data += bytes(-len(data) % 4)
with open(sys.argv[2], "w") as out:
    for i in range(0, 16384, 4):            # All of the boot ROM, so that none of it is unknown
        out.write((data[i:i + 4].hex() or "00000000") + "\n")
