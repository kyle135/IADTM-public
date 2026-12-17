#!/usr/bin/env python3
# Author: Kyle D. Gilsdorf
"""Run-length streams for the PS1 MDEC's tests (FEAT-085, step 1 of doc/PS1_MDEC_PLAN.md).

The MDEC decodes what this encodes: ps1_mdec_ref.py's self-test decodes generated pictures
and checks that they come back, and its vectors mix pictures with random blocks and edge
cases. The repository holds no game data, so the pictures are drawn here and the
quantisation tables are our own (QT_Y, QT_UV), not a game library's.

The encoder works as a game's films are made, without the Huffman stage the CPU undoes:
RGB to YCbCr, Cr and Cb averaged over 2 x 2 pixels, an orthonormal 8 x 8 DCT, the AC values
divided by qt[k] * q / 8 and the DC by qt[0], in zigzag order, zero runs before each value,
FE00h after the last. Macroblocks go column by column (top to bottom, then left to right),
as films store them; monochrome 8 x 8 blocks go the same way.
"""
import math
import random

from ps1_mdec_ref import ZAGZIG, clamp

# Our own quantisation tables, in zigzag order, coarser with frequency
QT_Y = [2 + (3 * k) // 8 for k in range(64)]
QT_UV = [2 + k // 2 for k in range(64)]

_B = [[(math.sqrt(0.5) if u == 0 else 1.0) / 2 * math.cos((2 * x + 1) * u * math.pi / 16)
       for x in range(8)] for u in range(8)]


def fdct(px):
    """Orthonormal 8 x 8 DCT of px (raster, x + 8y): coefficient u + 8v."""
    out = [0.0] * 64
    for v in range(8):
        for u in range(8):
            out[u + 8 * v] = sum(px[x + 8 * y] * _B[v][y] * _B[u][x] for y in range(8) for x in range(8))
    return out


def _level(v):
    return clamp(int(round(v)), -0x200, 0x1FF)


def encode_block(px, qt, q):
    """One block of signed pixels (-128 to 127) as halfwords. q (1-63) is the finest scale
    to try: as a film encoder does, the block takes the first scale from q up at which
    every AC value fits in 10 bits, so sharp edges are not clipped."""
    f = fdct(px)
    while q < 63 and any(abs(f[ZAGZIG[k]] * 8 / (qt[k] * q)) > 0x1FF for k in range(1, 64)):
        q += 1
    dc = _level(f[0] / qt[0])
    hws = [(q << 10) | (dc & 0x3FF)]
    run = 0
    for k in range(1, 64):
        lv = _level(f[ZAGZIG[k]] * 8 / (qt[k] * q))
        if lv == 0:
            run += 1
            continue
        hws.append((run << 10) | (lv & 0x3FF))
        run = 0
    hws.append(0xFE00)
    return hws


def _ycc(rgb):
    r, g, b = rgb
    y = 0.299 * r + 0.587 * g + 0.114 * b
    return y - 128, (b - y) / 1.772, (r - y) / 1.402


def luma(rgb):
    return clamp(int(round(0.299 * rgb[0] + 0.587 * rgb[1] + 0.114 * rgb[2])), 0, 255)


def _mb_origins(w, h, size):
    return [(x, y) for x in range(0, w, size) for y in range(0, h, size)]


def encode_colour(pic, w, h, q=2):
    """pic: w * h (r, g, b) tuples, 0-255, raster; w and h multiples of 16."""
    hws = []
    for ox, oy in _mb_origins(w, h, 16):
        ycc = [_ycc(pic[(ox + x) + (oy + y) * w]) for y in range(16) for x in range(16)]
        cr = [0.0] * 64
        cb = [0.0] * 64
        for y in range(8):
            for x in range(8):
                cells = [ycc[(2 * x + i) + (2 * y + j) * 16] for i in (0, 1) for j in (0, 1)]
                cb[x + 8 * y] = sum(c[1] for c in cells) / 4
                cr[x + 8 * y] = sum(c[2] for c in cells) / 4
        hws += encode_block(cr, QT_UV, q) + encode_block(cb, QT_UV, q)
        for bx, by in ((0, 0), (8, 0), (0, 8), (8, 8)):
            hws += encode_block([ycc[(bx + x) + (by + y) * 16][0] for y in range(8) for x in range(8)], QT_Y, q)
    return hws


def encode_mono(pic, w, h, q=2):
    hws = []
    for ox, oy in _mb_origins(w, h, 8):
        hws += encode_block([luma(pic[(ox + x) + (oy + y) * w]) - 128 for y in range(8) for x in range(8)], QT_Y, q)
    return hws


def pad_words(hws):
    """Halfwords padded with FE00h to a multiple of 20h words (a DMA block), as words."""
    hws = list(hws) + [0xFE00] * (-len(hws) % 0x40)
    return [hws[i] | hws[i + 1] << 16 for i in range(0, len(hws), 2)]


def random_blocks(rng, n):
    """n blocks of random scales (0 among them), values and runs, never past position 63."""
    hws = []
    for _ in range(n):
        q = rng.choice([0, 1, 2, 7, 20, 63])
        dc = rng.randint(-0x200, 0x1FF)
        if q == 63 and dc == -0x200:            # that first halfword would be FE00h, padding
            dc = 0
        hws.append((q << 10) | (dc & 0x3FF))
        k = 0
        while k < 63 and rng.random() < 0.9:
            run = rng.randint(0, min(62 - k, 12)) if k < 62 else 0
            k += run + 1
            hws.append((run << 10) | (rng.randint(-0x200, 0x1FF) & 0x3FF))
        hws.append(0xFE00)
    return hws


def edge_cases():
    """Single blocks that test the decoder's corners."""
    return {
        "dc_then_end": [(4 << 10) | 5, 0xFE00],
        "one_ac": [(4 << 10) | 0x3F0, (3 << 10) | 9, 0xFE00],
        "run_to_63": [(4 << 10) | 100, (62 << 10) | 0x155, 0xFE00],
        "every_position": [(1 << 10) | 7] + [(k * 37) & 0x3FF for k in range(63)] + [0xFE00],
        "q_zero": [(0 << 10) | 0x3F0, (0 << 10) | 7, (3 << 10) | 0x200, 0xFE00],
        "most_negative": [(63 << 10) | 0x201, (0 << 10) | 0x200, (5 << 10) | 0x200, 0xFE00],
        "padding_before": [0xFE00, 0xFE00, (2 << 10) | 3, 0xFE00],
    }


def test_picture(w, h, seed):
    """A smooth picture with a few sharp shapes, 0-255 RGB."""
    rng = random.Random(seed)
    cx, cy, rad = rng.randint(w // 4, 3 * w // 4), rng.randint(h // 4, 3 * h // 4), min(w, h) // 4
    col = (rng.randint(0, 255), rng.randint(0, 255), rng.randint(0, 255))
    pic = []
    for y in range(h):
        for x in range(w):
            if (x - cx) ** 2 + (y - cy) ** 2 < rad * rad:
                pic.append(col)
            else:
                pic.append((x * 255 // max(1, w - 1), y * 255 // max(1, h - 1),
                            int(128 + 100 * math.sin((x + y) / 7))))
    return pic


def assemble_colour(words, w, h):
    """24-bit output words back into a w x h picture (unsigned output)."""
    pic = [(0, 0, 0)] * (w * h)
    bs = [(wd >> (8 * j)) & 0xFF for wd in words for j in range(4)]
    for n, (ox, oy) in enumerate(_mb_origins(w, h, 16)):
        mb = bs[n * 768:(n + 1) * 768]
        for i in range(256):
            pic[(ox + i % 16) + (oy + i // 16) * w] = tuple(mb[3 * i:3 * i + 3])
    return pic


def assemble_mono(words, w, h):
    pic = [0] * (w * h)
    bs = [(wd >> (8 * j)) & 0xFF for wd in words for j in range(4)]
    for n, (ox, oy) in enumerate(_mb_origins(w, h, 8)):
        for i in range(64):
            pic[(ox + i % 8) + (oy + i // 8) * w] = bs[n * 64 + i]
    return pic


def psnr(a, b):
    se = sum((x - y) ** 2 for pa, pb in zip(a, b) for x, y in zip(pa, pb)) / (3 * len(a))
    return 99.0 if se == 0 else 10 * math.log10(255 * 255 / se)


def psnr_mono(a, b):
    se = sum((x - y) ** 2 for x, y in zip(a, b)) / len(a)
    return 99.0 if se == 0 else 10 * math.log10(255 * 255 / se)


def save_png(path, pic, w, h):
    from PIL import Image
    im = Image.new("RGB", (w, h))
    im.putdata(pic)
    im.resize((w * 4, h * 4), Image.NEAREST).save(path)
