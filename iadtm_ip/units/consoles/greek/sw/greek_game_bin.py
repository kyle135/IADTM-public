#!/usr/bin/env python3
# Author: Kyle D. Gilsdorf
"""One file for the DDR: greek_game_bin.py <program.bin> <art.bin> <out.bin> [<unseen pictures> <room>]

The program's bytes are the SH-2's, big-endian, and the DDR takes little-endian words, so each word is turned round.
The options are for greek_scene_tb: what sw/charon/charon.c plays unseen first, and the room it begins in."""
import struct, sys
p = open(sys.argv[1], "rb").read(); p += bytes(-len(p) % 4); w = list(struct.unpack(f">{len(p) // 4}I", p))
if len(sys.argv) > 4: w[2:4] = map(int, sys.argv[4:6])
assert len(p) <= 0x40000
open(sys.argv[3], "wb").write(struct.pack(f"<{len(w)}I", *w) + bytes(0x40000 - len(p)) + open(sys.argv[2], "rb").read())
