#!/usr/bin/env python3
"""Neo Geo files for the ZedBoard's PS DDR (ng_zed_mem), and the demo's graphics.

    ng_cart_image.py image OUTDIR --bios F --p F [F] --s F --m F --c F F [F F ...] [--v F ...] [--be]
    ng_cart_image.py demo-gfx OUTDIR

image: the ROM files of a cartridge as dumped (MAME's names: p1, p2, s1, m1, c1/c2 pairs,
v1, v2...) and a system ROM (an AES BIOS, or the demo). P ROMs and the BIOS are
byte-swapped dumps unless --be (the demo's, assembled big-endian). Writes into OUTDIR:

    c.bin     C ROM, one 8-byte row per sprite tile row as ng_sprite takes it  @ +0x0000_0000
    p.bin     P ROM, big-endian words, P1 then P2                             @ +0x0400_0000
    v.bin     V ROM (ADPCM-A and -B)                                          @ +0x0500_0000
    s.bin     S ROM, one 4-byte word per fix tile row as ng_fix takes it      @ +0x0600_0000
    m.bin     M ROM                                                           @ +0x0602_0000
    bios.bin  system ROM, 128 KB, big-endian words                            @ +0x0610_0000
    desc.bin  "IADTM-NG" and the masks (P words, C tiles, V bytes, M bytes, S tiles, - 1)
                                                                              @ +0x0620_0000
(+ from 0x1000_0000). Each ROM is padded to a power of two by repeating its top part,
as a cartridge's address lines do.

demo-gfx: the demo cartridge's c1, c2 (tile n, 1-8, every pixel colour n) and s1 (blank).
"""
import os
import struct
import sys

LIMITS = {"c": 64 << 20, "p": 16 << 20, "v": 16 << 20, "s": 128 << 10, "m": 512 << 10}


def pad(data, minimum=256):
    size = minimum
    while size < len(data):
        size *= 2
    if len(data) == size:
        return bytes(data)
    low = minimum
    while low * 2 <= len(data):
        low *= 2
    rest = data[low:] or data or bytes(1)
    out = bytearray(data[:low])
    while len(out) < size:
        out += rest[: size - len(out)]
    return bytes(out)


def swab(data):
    b = bytearray(data)
    b[0::2], b[1::2] = data[1::2], data[0::2]
    return bytes(b)


def read(path):
    with open(path, "rb") as f:
        return f.read()


def interleave(c_files):
    if len(c_files) % 2:
        sys.exit("C ROMs come in pairs (c1 c2, c3 c4, ...)")
    img = bytearray()
    for odd, even in zip(c_files[0::2], c_files[1::2]):
        a, b = read(odd), read(even)
        if len(a) != len(b):
            sys.exit(f"{odd} and {even} differ in size")
        pair = bytearray(2 * len(a))
        pair[0::2], pair[1::2] = a, b
        img += pair
    return bytes(img)


def c_rows(img):
    """ng_sprite's row: bytes 0-3 are image bytes base + $40.., bytes 4-7 base + 0.."""
    img = pad(img, 128)
    out = bytearray(len(img))
    for t in range(len(img) // 128):
        for r in range(16):
            base, o = t * 128 + r * 4, (t * 16 + r) * 8
            out[o:o + 4] = img[base + 0x40:base + 0x44]
            out[o + 4:o + 8] = img[base:base + 4]
    return bytes(out)


def s_rows(s):
    """ng_fix's row: tile bytes $10, $18, $00, $08 (+ the row), low byte first."""
    s = pad(s, 32)
    out = bytearray(len(s))
    for t in range(len(s) // 32):
        for r in range(8):
            b, o = t * 32 + r, (t * 8 + r) * 4
            out[o:o + 4] = bytes((s[b + 0x10], s[b + 0x18], s[b], s[b + 0x08]))
    return bytes(out)


def image(argv):
    import argparse
    ap = argparse.ArgumentParser(prog="ng_cart_image.py image")
    ap.add_argument("outdir")
    ap.add_argument("--bios", required=True)
    ap.add_argument("--p", nargs="+", required=True)
    ap.add_argument("--s", required=True)
    ap.add_argument("--m", required=True)
    ap.add_argument("--c", nargs="+", required=True)
    ap.add_argument("--v", nargs="*", default=[])
    ap.add_argument("--be", action="store_true", help="P ROMs and BIOS are already big-endian")
    a = ap.parse_args(argv)
    fix = (lambda d: d) if a.be else swab
    rom = {
        "p": pad(b"".join(fix(read(f)) for f in a.p)),
        "c": c_rows(interleave(a.c)),
        "v": pad(b"".join(read(f) for f in a.v) or bytes(256)),
        "s": s_rows(read(a.s)),
        "m": pad(read(a.m)),
    }
    for k, v in rom.items():
        if len(v) > LIMITS[k]:
            sys.exit(f"{k.upper()} ROM: {len(v)} bytes; the most is {LIMITS[k]}")
    bios = fix(read(a.bios))
    if len(bios) > 128 << 10:
        sys.exit("system ROM over 128 KB")
    bios = pad(bios, 128 << 10)
    os.makedirs(a.outdir, exist_ok=True)
    for k, v in rom.items():
        open(os.path.join(a.outdir, f"{k}.bin"), "wb").write(v)
    open(os.path.join(a.outdir, "bios.bin"), "wb").write(bios)
    masks = (len(rom["p"]) // 2 - 1, len(rom["c"]) // 128 - 1, len(rom["v"]) - 1,
             len(rom["m"]) - 1, len(rom["s"]) // 32 - 1)
    open(os.path.join(a.outdir, "desc.bin"), "wb").write(b"IADTM-NG" + struct.pack(">5I", *masks) + bytes(4))
    print("P %d, C %d, V %d, S %d, M %d bytes" % tuple(len(rom[k]) for k in "pcvsm"))


def demo_gfx(argv):
    outdir = argv[0]
    os.makedirs(outdir, exist_ok=True)
    tiles = 16
    img = bytearray(tiles * 128)               # interleaved: C1 even bytes, C2 odd
    for code in range(1, 9):
        for row in range(16):
            for x in range(16):
                ra = (code << 8) | (row << 4) | x
                src = ((ra & ~0xFF) >> 1) | (((ra & 8) ^ 8) << 3) | ((ra & 0xF0) >> 2)
                bit = 1 << (x & 7)
                # pixel = {b3, b1, b2, b0}
                for k, plane in ((0, 0), (2, 1), (1, 2), (3, 3)):
                    if (code >> plane) & 1:
                        img[src + k] |= bit
    open(os.path.join(outdir, "demo-c1.c1"), "wb").write(bytes(img[0::2]))
    open(os.path.join(outdir, "demo-c2.c2"), "wb").write(bytes(img[1::2]))
    open(os.path.join(outdir, "demo-s1.s1"), "wb").write(bytes(128 << 10))


if __name__ == "__main__":
    if len(sys.argv) > 1 and sys.argv[1] == "image":
        image(sys.argv[2:])
    elif len(sys.argv) > 2 and sys.argv[1] == "demo-gfx":
        demo_gfx(sys.argv[2:])
    else:
        sys.exit(__doc__)
