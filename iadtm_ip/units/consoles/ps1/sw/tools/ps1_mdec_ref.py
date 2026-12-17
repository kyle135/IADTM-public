#!/usr/bin/env python3
# Author: Kyle D. Gilsdorf
"""Reference model of the PS1 MDEC (FEAT-085, step 1 of doc/PS1_MDEC_PLAN.md).

The model is what ps1_mdec.sv is checked against, word for word. It follows psx-spx's
"Macroblock Decoder (MDEC)" chapter. Where psx-spx gives no exact rounding, the choice made
here is marked VERIFY: the RTL matches the model, and the model is checked against real
hardware later (V1 of the plan).

Usage:
  ps1_mdec_ref.py selftest [--png DIR]          checks of the model and the encoder
  ps1_mdec_ref.py vectors OUTDIR [--seed N]     a bench's input and expected output
  ps1_mdec_ref.py system OUT.S [--seed N]       sw/cpu/mdec_dma.S's data (make mdec_system)

Words written to MDEC0 (1F801820h) go in; the words MDEC0 gives (through DMA1) come out.
  command 1  decode: bits 28-27 depth (0 4-bit, 1 8-bit, 2 24-bit, 3 15-bit), 26 signed,
             25 bit 15 of 15-bit pixels, 15-0 the parameter words that follow
  command 2  quantisation tables: bit 0 set, luminance and colour (32 words); else
             luminance only (16 words). Byte i of a table is byte i % 4 of word i / 4.
  command 3  scale table: 32 words, 64 signed halfwords, the low halfword first
  0, 4-7     no function, no parameters

A decode's parameters are halfwords, the low one of each word first. A colour macroblock is
six blocks, Cr, Cb, Y1 (top left), Y2 (top right), Y3 (bottom left), Y4 (bottom right); a
monochrome one (4-bit and 8-bit) is one Y block. A block is a first halfword (quantisation
scale in 15-10, DC in 9-0, signed), then halfwords of a zero run (15-10) and an AC value
(9-0, signed), ended by FE00h. FE00h where a block would start is padding.

Output, as it reaches main RAM through DMA1 (VERIFY V3: the pixel order and packing):
  24-bit  a 16 x 16 macroblock in raster order, R, G, B bytes per pixel, packed
          little-endian into 192 words
  15-bit  the same pixels as halfwords R 4-0, G 9-5, B 14-10 (each byte >> 3), bit 15 from
          the command, two to a word with the first in the low half: 128 words
  8-bit   an 8 x 8 block, one byte per pixel: 16 words
  4-bit   an 8 x 8 block, a nibble per pixel (byte >> 4), the first in the low nibble: 8 words
"""
import argparse
import math
import random
import sys
from pathlib import Path

# The zigzag order: ZIGZAG[raster position] = the position in the stream (JPEG's order).
# ZAGZIG is its inverse: the raster position of the stream's k-th value.
def _zigzag():
    order = []
    for s in range(15):                         # anti-diagonals x + y = s
        xs = range(max(0, s - 7), min(s, 7) + 1)
        xs = xs if s % 2 == 0 else reversed(xs)     # even: x rising, odd: x falling
        order.extend((x, s - x) for x in xs)
    zz = [0] * 64
    for k, (x, y) in enumerate(order):
        zz[x + 8 * y] = k
    return zz


ZIGZAG = _zigzag()
ZAGZIG = [0] * 64
for _raster, _k in enumerate(ZIGZAG):
    ZAGZIG[_k] = _raster

# The standard scale table (what games send with command 3): entry [u * 8 + x] is
# c(u) / 2 * cos((2x + 1) u pi / 16) * 10000h rounded down, c(0) = 1 / sqrt(2), c(u) = 1.
# It gives 5A82h across row 0, as psx-spx lists. Computed, not copied.
STD_SCALE = [math.floor((math.sqrt(0.5) if u == 0 else 1.0) / 2
                        * math.cos((2 * x + 1) * u * math.pi / 16) * 65536)
             for u in range(8) for x in range(8)]

# Colour conversion constants, 12 fractional bits (VERIFY V1: psx-spx gives 1.402,
# -0.3437, -0.7143 and 1.772 and says the hardware's precision is unknown)
CR_R = round(1.402 * 4096)
CB_G = round(-0.3437 * 4096)
CR_G = round(-0.7143 * 4096)
CB_B = round(1.772 * 4096)


def s10(v):
    v &= 0x3FF
    return v - 0x400 if v & 0x200 else v


def s16(v):
    v &= 0xFFFF
    return v - 0x10000 if v & 0x8000 else v


def clamp(v, lo, hi):
    return lo if v < lo else hi if v > hi else v


class StreamEnd(Exception):
    """The parameters ended inside a block."""


def rl_decode_block(src, qt):
    """One block from the halfword iterator src, dequantised into raster order.

    psx-spx's rl_decode_block. VERIFY V1: the AC rounding (value * qt * q + 4) >> 3 with an
    arithmetic shift (psx-spx writes "/ 8"), the DC as value * qt[0], and with q = 0 every
    value as value * 2 in stream order (no zigzag), as psx-spx gives them."""
    blk = [0] * 64
    try:
        n = next(src)
        while n == 0xFE00:                      # padding before a block
            n = next(src)
    except StopIteration:
        return None                             # no block: the stream ended cleanly
    q = (n >> 10) & 0x3F
    k = 0
    val = s10(n) * qt[0]
    while True:
        if q == 0:
            val = s10(n) * 2
        val = clamp(val, -0x400, 0x3FF)
        blk[ZAGZIG[k] if q > 0 else k] = val
        try:
            n = next(src)
        except StopIteration:
            raise StreamEnd("the parameters ended inside a block")
        k += ((n >> 10) & 0x3F) + 1
        if k > 63:
            return blk
        val = (s10(n) * qt[k] * q + 4) >> 3


def idct(blk, scale):
    """psx-spx's real_idct_core: two passes against the scale table's upper 13 bits.

    VERIFY V1: each pass rounds as (sum + 0FFFh) >> 13 (psx-spx: "/ 2000h, or so?")."""
    s8 = [v >> 3 for v in scale]
    src = blk
    for _ in range(2):
        dst = [0] * 64
        for x in range(8):
            for y in range(8):
                acc = 0
                for z in range(8):
                    acc += src[y + z * 8] * s8[x + z * 8]
                dst[x + y * 8] = (acc + 0xFFF) >> 13
        src = dst
    return src


def yuv_to_rgb(crb, cbb, yb, xx, yy, out):
    """One Y block's pixels into the 16 x 16 macroblock out (lists of (r, g, b), signed)."""
    for y in range(8):
        for x in range(8):
            c = ((x + xx) >> 1) + ((y + yy) >> 1) * 8
            cr, cb = crb[c], cbb[c]
            lum = yb[x + y * 8]
            r = lum + ((cr * CR_R + 0x800) >> 12)
            g = lum + ((cb * CB_G + cr * CR_G + 0x800) >> 12)
            b = lum + ((cb * CB_B + 0x800) >> 12)
            out[(x + xx) + (y + yy) * 16] = tuple(clamp(v, -128, 127) for v in (r, g, b))


def y_to_mono(yb):
    """psx-spx's y_to_mono: Y wrapped to signed 9 bits, then clamped."""
    out = []
    for v in yb:
        v &= 0x1FF
        v = v - 0x200 if v & 0x100 else v
        out.append(clamp(v, -128, 127))
    return out


def _byte(v, signed):
    return (v & 0xFF) if signed else ((v + 128) & 0xFF)


def _pack_bytes(bs):
    return [bs[i] | bs[i + 1] << 8 | bs[i + 2] << 16 | bs[i + 3] << 24 for i in range(0, len(bs), 4)]


class Mdec:
    """The MDEC's tables and its commands."""

    def __init__(self):
        self.iq_y = [0] * 64
        self.iq_uv = [0] * 64
        self.scale = [0] * 64

    def run(self, words):
        """Every command in words (command words and their parameters): the output words."""
        out = []
        i = 0
        while i < len(words):
            cmd = words[i]
            i += 1
            op = (cmd >> 29) & 7
            if op == 1:
                n = cmd & 0xFFFF
                out += self.decode(cmd, words[i:i + n])
                i += n
            elif op == 2:
                n = 32 if cmd & 1 else 16
                bs = [(w >> (8 * j)) & 0xFF for w in words[i:i + n] for j in range(4)]
                self.iq_y = bs[:64]
                if cmd & 1:
                    self.iq_uv = bs[64:]
                i += n
            elif op == 3:
                self.scale = [s16(w >> (16 * j)) for w in words[i:i + 32] for j in range(2)]
                i += 32
        return out

    def decode(self, cmd, params):
        depth = (cmd >> 27) & 3
        signed = bool(cmd & (1 << 26))
        stp = (cmd >> 25) & 1
        hw = iter([(w >> (16 * j)) & 0xFFFF for w in params for j in range(2)])
        out = []
        while True:
            if depth >= 2:
                blocks = []
                for qt in (self.iq_uv, self.iq_uv, self.iq_y, self.iq_y, self.iq_y, self.iq_y):
                    b = rl_decode_block(hw, qt)
                    if b is None:
                        if blocks:
                            raise StreamEnd("the parameters ended inside a macroblock")
                        return out
                    blocks.append(idct(b, self.scale))
                cr, cb, y1, y2, y3, y4 = blocks
                mb = [None] * 256
                for yb, xx, yy in ((y1, 0, 0), (y2, 8, 0), (y3, 0, 8), (y4, 8, 8)):
                    yuv_to_rgb(cr, cb, yb, xx, yy, mb)
                if depth == 2:
                    out += _pack_bytes([_byte(c, signed) for px in mb for c in px])
                else:
                    hws = []
                    for r, g, b in mb:
                        r, g, b = (_byte(c, signed) >> 3 for c in (r, g, b))
                        hws.append(r | g << 5 | b << 10 | stp << 15)
                    out += [hws[k] | hws[k + 1] << 16 for k in range(0, 256, 2)]
            else:
                b = rl_decode_block(hw, self.iq_y)
                if b is None:
                    return out
                px = [_byte(v, signed) for v in y_to_mono(idct(b, self.scale))]
                if depth == 1:
                    out += _pack_bytes(px)
                else:
                    nib = [v >> 4 for v in px]
                    out += [sum(nib[k + j] << (4 * j) for j in range(8)) for k in range(0, 64, 8)]


# Command words
def cmd_decode(nwords, depth, signed=False, stp=0):
    return (1 << 29) | (depth << 27) | (int(signed) << 26) | (stp << 25) | nwords


def cmd_quant(iq_y, iq_uv=None):
    tbl = list(iq_y) + (list(iq_uv) if iq_uv is not None else [])
    return [(2 << 29) | (iq_uv is not None)] + _pack_bytes(tbl)


def cmd_scale(scale):
    return [3 << 29] + [(scale[k] & 0xFFFF) | (scale[k + 1] & 0xFFFF) << 16 for k in range(0, 64, 2)]


# ---- vectors ----------------------------------------------------------------------------

def make_vectors(seed):
    """A sequence of commands covering every depth and option: (input words, output words)."""
    import ps1_mdec_enc as enc
    rng = random.Random(seed)
    words = cmd_quant(enc.QT_Y, enc.QT_UV) + cmd_scale(STD_SCALE)
    words += [0x0000_1234, 0xE000_0000]           # no-function commands, no parameters
    pic = enc.test_picture(32, 32, seed)
    for depth in (2, 3, 1, 0):
        for signed, stp in ((False, 0), (True, 1)):
            if depth >= 2:
                hws = enc.encode_colour(pic, 32, 32, q=rng.randint(1, 8))
                hws += enc.random_blocks(rng, 6 * rng.randint(1, 3))
            else:
                hws = enc.encode_mono(pic, 32, 32, q=rng.randint(1, 8))
                hws += enc.random_blocks(rng, rng.randint(1, 6))
            params = enc.pad_words(hws)
            words += [cmd_decode(len(params), depth, signed, stp)] + params
    # Luminance-only quantisation and a scale table of random values, then one more decode
    words += cmd_quant([rng.randint(1, 255) for _ in range(64)])
    words += cmd_scale([rng.randint(-0x8000, 0x7FFF) for _ in range(64)])
    params = enc.pad_words(enc.random_blocks(rng, 12))
    words += [cmd_decode(len(params), 2)] + params
    return words, Mdec().run(words)


def make_system(seed):
    """The data sw/cpu/mdec_dma.S runs on, as assembler: a 32 x 32 picture (four
    macroblocks) decoded at 24-bit (command written by the CPU, parameters by DMA0) and at
    15-bit (command at the head of the DMA0 buffer), the expected output, and the 15-bit
    picture as GP0 C0h reads it back from VRAM after DMA2 uploads each macroblock."""
    import ps1_mdec_enc as enc
    w = h = 32
    tables = cmd_quant(enc.QT_Y, enc.QT_UV) + cmd_scale(STD_SCALE)
    hws = enc.encode_colour(enc.test_picture(w, h, seed), w, h, q=3)
    in24 = enc.pad_words(hws)
    cmd24 = cmd_decode(len(in24), 2)
    hws15 = list(hws) + [0xFE00] * (-(len(hws) + 2) % 0x40)     # 1 + n words: whole blocks
    p15 = [hws15[i] | hws15[i + 1] << 16 for i in range(0, len(hws15), 2)]
    in15 = [cmd_decode(len(p15), 3, stp=1)] + p15
    m = Mdec()
    m.run(tables)
    out24 = m.run([cmd24] + in24)
    out15 = m.run(in15)
    assert len(in24) % 32 == 0 and len(in15) % 32 == 0
    assert len(out24) == 4 * 192 and len(out15) == 4 * 128
    origins = enc._mb_origins(w, h, 16)
    vram = []
    for y in range(h):
        for wd in range(w // 2):
            mb = origins.index((wd // 8 * 16, y // 16 * 16))
            vram.append(out15[mb * 128 + (y % 16) * 8 + wd % 8])

    def block(label, words):
        lines = ["    .align 2", f"{label}:"]
        lines += ["    .word " + ", ".join("0x%08x" % x for x in words[i:i + 8])
                  for i in range(0, len(words), 8)]
        return "\n".join(lines)

    text = [
        "// Generated by sw/tools/ps1_mdec_ref.py system --seed %d: do not edit" % seed,
        "#define TAB_WORDS   %d" % len(tables),
        "#define IN24_WORDS  %d" % len(in24),
        "#define OUT24_WORDS %d" % len(out24),
        "#define IN15_WORDS  %d" % len(in15),
        "#define OUT15_WORDS %d" % len(out15),
        "#define CMD24       0x%08x" % cmd24,
        block("mdec_tables", tables), block("mdec_in24", in24), block("mdec_out24", out24),
        block("mdec_in15", in15), block("mdec_out15", out15), block("mdec_vram", vram), ""]
    return "\n".join(text)


def write_hex(path, words):
    path.write_text("".join("%08x\n" % w for w in words))


# ---- self-test ----------------------------------------------------------------------------

def selftest(png_dir):
    import ps1_mdec_enc as enc
    fails = []

    def check(cond, what):
        if not cond:
            fails.append(what)

    check(ZIGZAG[:8] == [0, 1, 5, 6, 14, 15, 27, 28], "zigzag row 0 (psx-spx)")
    check(sorted(ZIGZAG) == list(range(64)), "zigzag is a permutation")
    check(all(ZIGZAG[ZAGZIG[k]] == k for k in range(64)), "zagzig inverts zigzag")
    check(STD_SCALE[:8] == [0x5A82] * 8, "scale table row 0 (psx-spx: 5A82h)")
    check([v & 0xFFFF for v in STD_SCALE[8:16]] ==
          [0x7D8A, 0x6A6D, 0x471C, 0x18F8, 0xE707, 0xB8E3, 0x9592, 0x8275], "scale table row 1")

    # A DC-only block decodes flat: an orthonormal IDCT of DC d is d / 8 everywhere
    for d in (-1024, -200, 0, 8, 300, 1016):
        b = [0] * 64
        b[0] = d
        flat = idct(b, STD_SCALE)
        check(max(flat) - min(flat) <= 1 and abs(flat[0] - d / 8) <= 1, "flat IDCT of DC %d" % d)

    # The encoder's forward DCT and the model's IDCT invert each other
    rng = random.Random(1)
    for _ in range(20):
        px = [rng.randint(-128, 127) for _ in range(64)]
        coef = [clamp(round(c), -0x400, 0x3FF) for c in enc.fdct(px)]
        back = idct(coef, STD_SCALE)
        check(max(abs(a - b) for a, b in zip(px, back)) <= 2, "FDCT then IDCT")

    # Round trip of a picture, colour (24-bit) and monochrome (8-bit)
    w, h = 64, 48
    pic = enc.test_picture(w, h, 7)
    m = Mdec()
    m.run(cmd_quant(enc.QT_Y, enc.QT_UV) + cmd_scale(STD_SCALE))
    p = enc.pad_words(enc.encode_colour(pic, w, h, q=1))
    out = m.run([cmd_decode(len(p), 2)] + p)
    got = enc.assemble_colour(out, w, h)
    psnr = enc.psnr(pic, got)
    check(psnr > 30, "colour round trip PSNR %.1f dB > 30" % psnr)
    p = enc.pad_words(enc.encode_mono(pic, w, h, q=1))
    mono = enc.assemble_mono(m.run([cmd_decode(len(p), 1)] + p), w, h)
    lum = [enc.luma(px) for px in pic]
    psnr_m = enc.psnr_mono(lum, mono)
    check(psnr_m > 30, "monochrome round trip PSNR %.1f dB > 30" % psnr_m)

    # Edge cases decode, and decode the same twice
    for name, hws in enc.edge_cases().items():
        for depth in (2, 1):
            p = enc.pad_words(hws * (6 if depth == 2 else 1))
            try:
                a = Mdec()
                a.run(cmd_quant(enc.QT_Y, enc.QT_UV) + cmd_scale(STD_SCALE))
                o1 = a.run([cmd_decode(len(p), depth)] + p)
                o2 = a.run([cmd_decode(len(p), depth)] + p)
                check(o1 == o2 and len(o1) == (192 if depth == 2 else 16), "edge case %s depth %d" % (name, depth))
            except StreamEnd as e:
                fails.append("edge case %s: %s" % (name, e))

    # Vectors are deterministic
    a, b = make_vectors(3), make_vectors(3)
    check(a == b and len(a[1]) > 0, "vectors are deterministic")

    if png_dir:
        png_dir.mkdir(parents=True, exist_ok=True)
        enc.save_png(png_dir / "mdec_original.png", pic, w, h)
        enc.save_png(png_dir / "mdec_colour.png", got, w, h)
        enc.save_png(png_dir / "mdec_mono.png", [(v, v, v) for v in mono], w, h)

    print("colour PSNR %.1f dB, monochrome PSNR %.1f dB" % (psnr, psnr_m))
    if fails:
        for f in fails:
            print("FAIL:", f)
        return 1
    print("PASS: ps1_mdec_ref selftest")
    return 0


def main():
    sys.path.insert(0, str(Path(__file__).resolve().parent))
    ap = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    sub = ap.add_subparsers(dest="cmd", required=True)
    t = sub.add_parser("selftest")
    t.add_argument("--png", type=Path, help="save the round-trip pictures here")
    v = sub.add_parser("vectors")
    v.add_argument("outdir", type=Path)
    v.add_argument("--seed", type=int, default=1)
    y = sub.add_parser("system")
    y.add_argument("out", type=Path)
    y.add_argument("--seed", type=int, default=1)
    a = ap.parse_args()
    if a.cmd == "selftest":
        return selftest(a.png)
    if a.cmd == "system":
        a.out.parent.mkdir(parents=True, exist_ok=True)
        a.out.write_text(make_system(a.seed), encoding="ascii")
        return 0
    a.outdir.mkdir(parents=True, exist_ok=True)
    words, out = make_vectors(a.seed)
    write_hex(a.outdir / "mdec_in.hex", words)
    write_hex(a.outdir / "mdec_out.hex", out)
    print("%d words in, %d words out" % (len(words), len(out)))
    return 0


if __name__ == "__main__":
    sys.exit(main())
