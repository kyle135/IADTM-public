#!/usr/bin/env python3
# Author: Kyle D. Gilsdorf
"""Generate the Neo Geo Gate 5 test data and its reference frames (self-written).

Writes, into the output directory:
  ng_gate5_srom.hex   the 128 KiB S ROM: a 5 x 7 font at tiles $100 + ASCII, pattern
                      tiles $000-$0FF, and a solid "hidden" tile $FFF
  ng_gate5_data.inc   vasm include for sw/ng_gate5.s: the 256 fix palette colors, the
                      backdrop and the 40 x 32 fix map (column by column, as VRAM holds it)
  ng_gate5_frame0.hex the expected 320 x 224 picture, one 24-bit RGB word per pixel,
                      left to right, top to bottom
  ng_gate5_frame1.hex the same with REG_SHADOW set

The reference decodes the fix layer from the formats in the unit README and
hdl/ng_fix.sv's header (map by columns, palette in D15-D12, map lines 16-239 shown,
tile bytes at $10/$18/$00/$08 for column pairs 0-1/2-3/4-5/6-7, low nibble on the left,
0 transparent) and converts colors as hdl/ng_vout.sv's header gives it. It shares no
code with the RTL.

usage: ng_gate5_gen.py <output directory>
"""
import os
import sys

COLS, ROWS = 40, 32
WIDTH, HEIGHT = 320, 224
FIRST_MAP_LINE = 16
PAIR_OFFSET = [0x10, 0x18, 0x00, 0x08]   # column pairs 0-1, 2-3, 4-5, 6-7
FONT_BASE = 0x100                        # tile = FONT_BASE + ASCII code
HIDDEN_TILE = 0xFFF
BACKDROP = 0x1234

# A self-made 5 x 7 font: seven rows of five bits, bit 4 on the left.
FONT = {
    'A': "0E 11 11 1F 11 11 11", 'B': "1E 11 11 1E 11 11 1E", 'C': "0E 11 10 10 10 11 0E",
    'D': "1E 11 11 11 11 11 1E", 'E': "1F 10 10 1E 10 10 1F", 'F': "1F 10 10 1E 10 10 10",
    'G': "0E 11 10 17 11 11 0F", 'H': "11 11 11 1F 11 11 11", 'I': "0E 04 04 04 04 04 0E",
    'J': "07 02 02 02 02 12 0C", 'K': "11 12 14 18 14 12 11", 'L': "10 10 10 10 10 10 1F",
    'M': "11 1B 15 15 11 11 11", 'N': "11 11 19 15 13 11 11", 'O': "0E 11 11 11 11 11 0E",
    'P': "1E 11 11 1E 10 10 10", 'Q': "0E 11 11 11 15 12 0D", 'R': "1E 11 11 1E 14 12 11",
    'S': "0F 10 10 0E 01 01 1E", 'T': "1F 04 04 04 04 04 04", 'U': "11 11 11 11 11 11 0E",
    'V': "11 11 11 11 11 0A 04", 'W': "11 11 11 15 15 15 0A", 'X': "11 11 0A 04 0A 11 11",
    'Y': "11 11 11 0A 04 04 04", 'Z': "1F 01 02 04 08 10 1F",
    '0': "0E 11 13 15 19 11 0E", '1': "04 0C 04 04 04 04 0E", '2': "0E 11 01 02 04 08 1F",
    '3': "1F 02 04 02 01 11 0E", '4': "02 06 0A 12 1F 02 02", '5': "1F 10 1E 01 01 11 0E",
    '6': "06 08 10 1E 11 11 0E", '7': "1F 01 02 04 08 08 08", '8': "0E 11 11 0E 11 11 0E",
    '9': "0E 11 11 0F 01 02 0C", '.': "00 00 00 00 00 0C 0C", '-': "00 00 00 1F 00 00 00",
    ':': "00 0C 0C 00 0C 0C 00", ' ': "00 00 00 00 00 00 00",
}

TEXT = {   # map row: (text, palette)
    2: ("FIRST VISIBLE ROW", 5),
    3: ("NEO GEO FIX LAYER - GATE 5", 1),
    5: ("ABCDEFGHIJKLMNOPQRSTUVWXYZ", 2),
    7: ("0123456789 .-:", 3),
    29: ("LAST VISIBLE ROW", 4),
}
PATTERN_ROWS = range(10, 28)


def tile_pixels(tile):
    """8 x 8 pixel values of a tile."""
    px = [[0] * 8 for _ in range(8)]
    if tile == HIDDEN_TILE:
        return [[15] * 8 for _ in range(8)]
    if tile < 0x100:                       # pattern: every value in every position
        return [[(x + 2 * y + tile) & 15 for x in range(8)] for y in range(8)]
    ch = chr(tile - FONT_BASE) if FONT_BASE <= tile < FONT_BASE + 128 else None
    if ch in FONT:
        rows = [int(v, 16) for v in FONT[ch].split()]
        for y, bits in enumerate(rows):
            for x in range(5):
                if bits & (0x10 >> x):
                    px[y][x + 1] = 1          # the glyph, color 1
        for y in range(7):                    # a shadow, color 2, below and right
            for x in range(1, 7):
                if px[y][x] == 1 and px[y + 1][x + 1] == 0:
                    px[y + 1][x + 1] = 2
    return px


def build_srom():
    rom = bytearray(0x20000)
    for tile in list(range(0x100)) + [FONT_BASE + ord(c) for c in FONT] + [HIDDEN_TILE]:
        px = tile_pixels(tile)
        for y in range(8):
            for pair in range(4):
                lo, hi = px[y][2 * pair], px[y][2 * pair + 1]
                rom[tile * 32 + PAIR_OFFSET[pair] + y] = lo | (hi << 4)
    return rom


def build_map():
    """entry[col][row] = (palette << 12) | tile."""
    space = FONT_BASE + ord(' ')
    m = [[space] * ROWS for _ in range(COLS)]
    for c in range(COLS):
        for r in (0, 1, 30, 31):
            m[c][r] = (15 << 12) | HIDDEN_TILE
        for r in PATTERN_ROWS:
            m[c][r] = (((c + r) & 15) << 12) | ((c + COLS * r) & 0xFF)
    for r, (text, pal) in TEXT.items():
        x0 = (COLS - len(text)) // 2
        for i, ch in enumerate(text):
            m[x0 + i][r] = (pal << 12) | (FONT_BASE + ord(ch))
    return m


def build_palette():
    """256 colors: palettes 0-15. Color 0 of each is never shown (transparent)."""
    pal = []
    for p in range(16):
        for c in range(16):
            if c == 0:
                pal.append(0x0F00 | p)            # would show as a wrong color
            else:
                pal.append(((p * 0x1111) + (c * 0x0731) ^ (c << 12) ^ (p << 15)) & 0xFFFF)
    return pal


def to_rgb(word, shadow):
    dark = (word >> 15) & 1
    chans = []
    for top, low in ((8, 14), (4, 13), (0, 12)):
        six = (((word >> top) & 0xF) << 2) | (((word >> low) & 1) << 1) | (dark ^ 1)
        eight = (six << 2) | (six >> 4)
        chans.append(eight >> 1 if shadow else eight)
    return (chans[0] << 16) | (chans[1] << 8) | chans[2]


def render(rom, m, pal, shadow):
    out = []
    for y in range(HEIGHT):
        v = y + FIRST_MAP_LINE
        row, fy = v >> 3, v & 7
        for x in range(WIDTH):
            col, fx = x >> 3, x & 7
            entry = m[col][row]
            tile, p = entry & 0xFFF, entry >> 12
            b = rom[tile * 32 + PAIR_OFFSET[fx >> 1] + fy]
            nib = (b >> 4) if fx & 1 else (b & 15)
            word = pal[p * 16 + nib] if nib else BACKDROP
            out.append(to_rgb(word, shadow))
    return out


def main():
    if len(sys.argv) != 2:
        print(__doc__, file=sys.stderr)
        return 2
    d = sys.argv[1]
    os.makedirs(d, exist_ok=True)
    rom, m, pal = build_srom(), build_map(), build_palette()
    with open(os.path.join(d, "ng_gate5_srom.hex"), "w") as f:
        f.write("\n".join(f"{b:02x}" for b in rom) + "\n")
    with open(os.path.join(d, "ng_gate5_data.inc"), "w") as f:
        f.write("; Generated by sw/ng_gate5_gen.py; do not edit.\n")
        f.write(f"BACKDROP        equ     ${BACKDROP:04X}\n")
        f.write("pal_table:\n")
        for i in range(0, 256, 8):
            f.write("        dc.w    " + ",".join(f"${w:04X}" for w in pal[i:i + 8]) + "\n")
        f.write("map_table:                      ; column by column, as at $7000\n")
        flat = [m[c][r] for c in range(COLS) for r in range(ROWS)]
        for i in range(0, len(flat), 8):
            f.write("        dc.w    " + ",".join(f"${w:04X}" for w in flat[i:i + 8]) + "\n")
    for n, shadow in ((0, False), (1, True)):
        img = render(rom, m, pal, shadow)
        with open(os.path.join(d, f"ng_gate5_frame{n}.hex"), "w") as f:
            f.write("\n".join(f"{p:06x}" for p in img) + "\n")
    return 0


if __name__ == "__main__":
    sys.exit(main())
