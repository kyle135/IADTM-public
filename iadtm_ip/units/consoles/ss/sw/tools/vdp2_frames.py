#!/usr/bin/env python3
# Author: Kyle D. Gilsdorf
"""Expected frames of sw/cpu/vdp2.S (Gate 5 step 6, doc/SS_GATE5.md) and vdp2b.S (Gate 8 step 7).

Reads the program's own tables (fills, DMA, registers) from its assembled image, works
out what VDP2 must hold for each picture, and draws it with vdp2_ref.py. Nothing comes
from the RTL, so a lost CPU or DMA write shows as a wrong frame. Each picture must obey
the manual's rules (vdp2_ref.rules) and must not depend on VRAM that the program leaves
alone; both are checked.

An interlaced picture has two fields; a frame that was saved may be either.

Prints each picture's size and the CRC-32 of its R, G, B bytes (the number ss_read.tcl
reads from the ZedBoard). With --check, compares the bench's frame<n>.rgb files.

    vdp2_frames.py vdp2.elf --image vdp2.bin [--nm sh-elf-nm] [--ppm DIR] [--check DIR]
"""

import argparse
import os
import random
import struct
import subprocess
import sys
import zlib

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import vdp2_ref as ref  # noqa: E402

VRAM, CRAM, BUF, VDP2 = 0x25E00000, 0x25F00000, 0x26040000, 0x25F80000


def pictures(image, table, fill_byte):
    """The VDP2 state of each picture, in order."""
    long = lambda a: struct.unpack_from(">I", image, a)[0]  # noqa: E731
    word = lambda a: struct.unpack_from(">H", image, a)[0]  # noqa: E731
    vram = bytearray(fill_byte() for _ in range(ref.VRAM_BYTES))
    cram = bytearray(fill_byte() for _ in range(ref.CRAM_BYTES))
    buf = bytearray(ref.VRAM_BYTES)
    out = []
    while long(table):
        fills, regs, dma, tvmd = (long(table + 4 * k) for k in range(4))
        table += 16
        while long(fills):
            adr, count, value, step = (long(fills + 4 * k) for k in range(4))
            fills += 16
            for mem, base in ((vram, VRAM), (cram, CRAM), (buf, BUF)):
                if base <= adr and adr + 4 * count <= base + len(mem):
                    break
            else:
                raise ValueError(f"a fill at {adr:08x} is in no memory")
            for k in range(count):
                struct.pack_into(">I", mem, adr - base + 4 * k,
                                 (value + k * step) & 0xFFFFFFFF)
        vram[:dma] = buf[:dma]
        reg = bytearray(ref.REG_BYTES)
        while word(regs) != 0xFFFF:
            struct.pack_into(">H", reg, word(regs), word(regs + 2))
            regs += 4
        struct.pack_into(">H", reg, 0, tvmd >> 16)
        out.append(ref.State(bytes(reg + cram + vram)))
    return out


def frame(st, even=0):
    """(width, height, the picture's or the field's R, G, B bytes)."""
    width, height, pic = ref.render(st, even=even)[:3]
    flat = bytearray()
    for line in pic:
        for dot in line:
            flat += bytes(dot)
    return width, height, bytes(flat)


def main():
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("elf")
    ap.add_argument("--nm", default="sh-elf-nm")
    ap.add_argument("--image", required=True, help="the program as raw bytes")
    ap.add_argument("--ppm", help="write the pictures to this folder")
    ap.add_argument("--check", help="compare with frame<n>.rgb in this folder")
    args = ap.parse_args()
    names = subprocess.run([args.nm, args.elf], check=True, capture_output=True, text=True)
    table = next(int(x.split()[0], 16) for x in names.stdout.splitlines()
                 if x.split()[-1] == "pictures")
    with open(args.image, "rb") as f:
        image = f.read()
    bad = 0
    rnd = random.Random(1)
    clean = pictures(image, table, lambda: 0)
    dirty = pictures(image, table, lambda: rnd.randrange(256))
    for n, (st, st2) in enumerate(zip(clean, dirty), 1):
        got = None
        if args.check:
            with open(os.path.join(args.check, f"frame{n}.rgb"), "rb") as f:
                got = f.read()
        fields = range(2 if st.r(ref.TVMD) >> 6 & 3 == 3 else 1)
        drawn = [frame(st, even) for even in fields]
        even = next((e for e in fields if drawn[e][2] == got), 0)
        width, height, want = drawn[even]
        crc = " or ".join(f"{zlib.crc32(d[2]):08X}" for d in drawn)
        line = f"picture {n}: {width}x{height}, CRC-32 {crc}, " \
               f"{len({want[k:k + 3] for k in range(0, len(want), 3)})} colours"
        for rule in ref.rules(st):
            line += f"\n  FAIL against the manual: {rule}"
            bad += 1
        if frame(st2, even)[2] != want:
            line += "\n  FAIL it shows memory that the program doesn't fill"
            bad += 1
        if args.ppm:
            with open(os.path.join(args.ppm, f"want{n}.ppm"), "wb") as f:
                f.write(b"P6 %d %d 255\n" % (width, height) + want)
        if args.check:
            diff = [k // 3 for k in range(0, min(len(got), len(want)), 3)
                    if got[k:k + 3] != want[k:k + 3]]
            if len(got) != len(want) or diff:
                bad += 1
                where = f", first at dot {diff[0] % width} of line {diff[0] // width}" \
                    if diff else ""
                line += f"\n  FAIL {len(got) // 3} dots, {len(diff)} differ{where}"
            else:
                line += ", the RTL's " + (("odd", "even")[even] + " field" if len(drawn) > 1 else "frame") + " matches"
        print(line)
    print("vdp2_frames: " + (f"{bad} FAILURES" if bad else "PASS"))
    return bad != 0


if __name__ == "__main__":
    sys.exit(main())
