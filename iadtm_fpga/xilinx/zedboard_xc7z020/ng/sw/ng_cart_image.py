#!/usr/bin/env python3
# Author: Kyle D. Gilsdorf
"""Neo Geo files for the ZedBoard's PS DDR (ng_zed_mem), and the demo's graphics.

    ng_cart_image.py image OUTDIR --bios F --p F [F] --s F --m F --c F F [F F ...] [--v F ...] [--be]
    ng_cart_image.py image OUTDIR --bios F --neo GAME.neo|GAME.zip
    ng_cart_image.py demo-gfx OUTDIR
    ng_cart_image.py banks-gfx OUTDIR

(image also takes --board standard|sma-green|sma-white|sma-garou|mslugx; see below)

image: the ROM files of a cartridge as dumped (MAME's names: p1, p2, s1, m1, c1/c2 pairs,
v1, v2...) and a system ROM (an AES BIOS, or the demo). P ROMs and the BIOS are
byte-swapped dumps unless --be (the demo's, assembled big-endian) or, for the P ROMs
alone, --p-be (MAME's decrypted ones). --neo takes the
cartridge from one NeoSD .neo file instead (bare, or the only file in a .zip): a 4 KB
header ("NEO" 1, then the little-endian sizes of P, S, M, V1, V2 and C), then those ROMs
in that order, P byte-swapped as MAME's dumps and C with its pairs already interleaved.
A .neo holds no BIOS. Writes into OUTDIR:

    c.bin     C ROM, one 8-byte row per sprite tile row as ng_sprite takes it  @ +0x0000_0000
    p.bin     P ROM, big-endian words, P1 then P2                             @ +0x0400_0000
    v.bin     V ROM (ADPCM-A and -B)                                          @ +0x0500_0000
    s.bin     S ROM, one 4-byte word per fix tile row as ng_fix takes it      @ +0x0630_0000
    m.bin     M ROM                                                           @ +0x0602_0000
    bios.bin  system ROM, 128 KB, big-endian words                            @ +0x0610_0000
    desc.bin  "IADTM-NG", the masks (P words, C tiles, V bytes, M bytes, S tiles, - 1) and
              the flags (the cartridge's type)                                @ +0x0620_0000
(+ from 0x1000_0000). Each ROM is padded to a power of two by repeating its top part,
as a cartridge's address lines do.

Cartridge types: an S ROM over 128 KB is banked by map row (Metal Slug 3, Garou). Metal
Slug 3 and Garou cartridges with SNK's SMA chip bank the P ROM their own way; they are known
by the SMA chip's own ROM at $0C0000-$0FFFFF of the P ROM. Metal Slug X, with its question
and answer chip, is known by the number in its header and the questions in its P ROM.
--board names the type instead. The image must hold the ROMs decrypted, as a .neo does;
MAME's dumps of the SMA cartridges are encrypted (ng/sw/ng_mame_roms.lua has MAME write
them out decrypted).

demo-gfx: the demo cartridge's c1, c2 (tile n, 1-8, every pixel colour n) and s1 (blank).
banks-gfx: a P ROM and a banked S ROM for ng_zed_banks.s (make banks_check).
"""
import os
import struct
import sys
import zlib

LIMITS = {"c": 64 << 20, "p": 16 << 20, "v": 16 << 20, "s": 512 << 10, "m": 512 << 10}


# ng's i_cart_type, and the CRC-32 of each SMA chip's ROM as dumped (byte-swapped): MAME's
# green.neo-sma (mslug3), white.neo-sma (mslug3a) and kf.neo-sma (garou)
BOARDS = {"standard": 0, "sma-green": 1, "sma-white": 2, "sma-garou": 3, "mslugx": 4}
SMA_ROMS = {0x9CD55736: "sma-green", 0xC60D29B2: "sma-white", 0x98BC93DC: "sma-garou"}
# Metal Slug X: its number in the header, and its eight questions of 256 bytes, each with its
# answer after it, at $0DEDD2; ng_cart.sv knows a question by its last five bits
MSX_NGH, MSX_TABLE = 0x0250, 0xDEDD2
MSX_TAILS = [0x00, 0x14, 0x1B, 0x12, 0x0B, 0x08, 0x07, 0x13]


def find_board(p):
    """The cartridge type of a P ROM (big-endian words)."""
    board = SMA_ROMS.get(zlib.crc32(swab(p[0xC0000:0x100000])), "standard")
    if board != "standard":
        return board
    if p[0x100:0x107] == b"NEO-GEO" and p[0x108:0x10A] == struct.pack(">H", MSX_NGH):
        if [p[MSX_TABLE + 512 * n + 255] & 31 for n in range(8)] == MSX_TAILS:
            return "mslugx"
        print("warning: Metal Slug X, but its protection table is not at $0DEDD2: taken as a "
              "standard cartridge", file=sys.stderr)
    for register, names in ((0x2FFFE4, "sma-green or sma-white"), (0x2FFFC0, "sma-garou")):
        if struct.pack(">I", register) in p[:0x100000]:
            print(f"warning: the P ROM names ${register:06X}, an SMA cartridge's bank register, but "
                  f"its SMA ROM is not a known one: try --board {names}", file=sys.stderr)
    return board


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


def read_neo(path):
    """A .neo file's ROMs: (P, S, M, V, interleaved C), P still byte-swapped."""
    if path.lower().endswith(".zip"):
        import zipfile
        z = zipfile.ZipFile(path)
        names = [n for n in z.namelist() if n.lower().endswith(".neo")]
        if len(names) != 1:
            sys.exit(f"{path}: expected one .neo file, found {len(names)}")
        data = z.read(names[0])
    else:
        data = read(path)
    if data[:4] != b"NEO\x01":
        sys.exit(f"{path}: not a .neo file (no NEO 1 header)")
    sizes = struct.unpack("<6I", data[4:28])
    if 4096 + sum(sizes) > len(data):
        sys.exit(f"{path}: shorter than its header's sizes")
    parts, o = [], 4096
    for n in sizes:
        parts.append(data[o:o + n])
        o += n
    p, s, m, v1, v2, c = parts
    return p, s, m, v1 + v2, c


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
    ap.add_argument("--neo", help="the cartridge as one NeoSD .neo file (or a .zip holding one)")
    ap.add_argument("--p", nargs="+")
    ap.add_argument("--s")
    ap.add_argument("--m")
    ap.add_argument("--c", nargs="+")
    ap.add_argument("--v", nargs="*", default=[])
    ap.add_argument("--be", action="store_true", help="P ROMs and BIOS are already big-endian")
    ap.add_argument("--p-be", action="store_true", help="the P ROMs alone are already big-endian")
    ap.add_argument("--board", choices=BOARDS, help="the P ROM banking (default: found from the P ROM)")
    a = ap.parse_args(argv)
    fix = (lambda d: d) if a.be else swab
    fix_p = (lambda d: d) if a.be or a.p_be else swab
    if a.neo:
        if a.p or a.s or a.m or a.c or a.v:
            ap.error("--neo replaces --p, --s, --m, --c and --v")
        p, s, m, v, c = read_neo(a.neo)
        rom = {"p": pad(fix_p(p)), "c": c_rows(c), "v": pad(v or bytes(256)),
               "s": s_rows(s), "m": pad(m)}
    else:
        if not (a.p and a.s and a.m and a.c):
            ap.error("give --neo, or --p, --s, --m and --c")
        rom = {
            "p": pad(b"".join(fix_p(read(f)) for f in a.p)),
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
    board = a.board or find_board(rom["p"])
    banked = len(rom["s"]) > 128 << 10
    flags = 1 << 8 | banked << 4 | BOARDS[board]        # Bit 8: the S ROM is at +0x0630_0000
    open(os.path.join(a.outdir, "desc.bin"), "wb").write(b"IADTM-NG" + struct.pack(">6I", *masks, flags))
    print("P %d, C %d, V %d, S %d, M %d bytes" % tuple(len(rom[k]) for k in "pcvsm")
          + f"; {board} cartridge" + (", S ROM banked by row" if banked else ""))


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


def banks_gfx(argv):
    """P: 2 MB, big-endian, each 64 KB page full of the word $5000 + its number, but for a
    table where Metal Slug X has its questions and answers: random, with each question's last
    five bits the game's. S: 512 KB, in bank b tile 1 solid colour b + 1, the rest blank."""
    import random
    outdir = argv[0]
    os.makedirs(outdir, exist_ok=True)
    p = b"".join(struct.pack(">H", 0x5000 + n) * 0x8000 for n in range(32))
    table = bytearray(random.Random(0x4E47).randbytes(4096))
    for n, tail in enumerate(MSX_TAILS):
        table[512 * n + 255] = table[512 * n + 255] & 0xE0 | tail
    p = p[:MSX_TABLE] + bytes(table) + p[MSX_TABLE + 4096:]
    s = bytearray(512 << 10)
    for b in range(4):
        s[(b << 17) + 32:(b << 17) + 64] = bytes([0x11 * (b + 1)]) * 32
    open(os.path.join(outdir, "banks-p1.bin"), "wb").write(p)
    open(os.path.join(outdir, "banks-s1.s1"), "wb").write(bytes(s))


if __name__ == "__main__":
    if len(sys.argv) > 1 and sys.argv[1] == "image":
        image(sys.argv[2:])
    elif len(sys.argv) > 2 and sys.argv[1] == "demo-gfx":
        demo_gfx(sys.argv[2:])
    elif len(sys.argv) > 2 and sys.argv[1] == "banks-gfx":
        banks_gfx(sys.argv[2:])
    else:
        sys.exit(__doc__)
