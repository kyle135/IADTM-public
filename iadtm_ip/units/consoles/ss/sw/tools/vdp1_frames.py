#!/usr/bin/env python3
# Author: Kyle D. Gilsdorf
"""Expected frames of sw/cpu/vdp1.S (Gate 6 step 7, doc/SS_GATE6.md) and vdp1b.S (Gate 8 step 7).

Reads the program's own tables (fills, copies, both chips' registers) from its assembled
image, works out what VDP1 and VDP2 must hold for each picture, lets vdp1_ref.py erase
the framebuffer and draw the command table into it, and vdp2_ref.py show it as the
sprite layer. Nothing comes from the RTL. Each picture must obey both manuals' rules
(vdp1_ref.rules, vdp2_ref.rules) and must not depend on memory that the program leaves
alone, the framebuffer included; both are checked.

Prints each picture's size and the CRC-32 of its R, G, B bytes (the number ss_read.tcl
reads from the ZedBoard). With --check, compares the bench's frame<n>.rgb files.

    vdp1_frames.py vdp1.elf --image vdp1.bin [--nm sh-elf-nm] [--ppm DIR] [--check DIR]
"""

import argparse
import os
import random
import struct
import subprocess
import sys
import zlib

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import vdp1_ref as v1  # noqa: E402
import vdp2_ref as v2  # noqa: E402

VRAM, CRAM, V1RAM = 0x25E00000, 0x25F00000, 0x25C00000


def pictures(image, table, fill_byte):
    """(VDP2 state, VDP1 state, VDP1's TVM) of each picture, in order. VDP1's state is
    after its erase and its draw."""
    long = lambda a: struct.unpack_from(">I", image, a)[0]  # noqa: E731
    word = lambda a: struct.unpack_from(">H", image, a)[0]  # noqa: E731
    vram = bytearray(fill_byte() for _ in range(v2.VRAM_BYTES))
    cram = bytearray(fill_byte() for _ in range(v2.CRAM_BYTES))
    v1ram = bytearray(fill_byte() for _ in range(v1.VRAM_BYTES))
    out = []
    while long(table):
        fills, copies, regs2, regs1, tvmd = (long(table + 4 * k) for k in range(5))
        table += 20

        def place(adr, data):
            for mem, base in ((vram, VRAM), (cram, CRAM), (v1ram, V1RAM)):
                if base <= adr and adr + len(data) <= base + len(mem):
                    mem[adr - base:adr - base + len(data)] = data
                    return
            raise ValueError(f"a write at {adr:08x} is in no memory")
        while long(fills):
            adr, count, value, step = (long(fills + 4 * k) for k in range(4))
            fills += 16
            place(adr, b"".join(struct.pack(">I", (value + k * step) & 0xFFFFFFFF)
                                for k in range(count)))
        while long(copies):
            adr, count, src = (long(copies + 4 * k) for k in range(3))
            copies += 12
            place(adr, image[src:src + 4 * count])
        reg = bytearray(v2.REG_BYTES)
        while word(regs2) != 0xFFFF:
            struct.pack_into(">H", reg, word(regs2), word(regs2 + 2))
            regs2 += 4
        struct.pack_into(">H", reg, 0, tvmd >> 16)
        st1 = v1.State()
        st1.vram[:] = v1ram
        st1.fb[:] = bytes(fill_byte() for _ in range(v1.FB_BYTES))
        while word(regs1) != 0xFFFF:
            st1.w(word(regs1), word(regs1 + 2))
            regs1 += 4
        v1.erase(st1)
        v1.draw(st1)
        out.append((v2.State(bytes(reg + cram + vram)), st1, st1.r(v1.TVMR) & 7))
    return out


def frame(st2, st1, tvm):
    """(width, height, the picture's R, G, B bytes)."""
    width, height, pic = v2.render(st2, sprites=v2.Sprites(st1.fb, tvm))[:3]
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
    for n, (pic, pic2) in enumerate(zip(clean, dirty), 1):
        width, height, want = frame(*pic)
        crc = zlib.crc32(want)
        sprites = sum(1 for y in range(height) for x in range(width)
                      if v2.Sprites(pic[1].fb, pic[2]).data(x, y))
        line = f"picture {n}: {width}x{height}, CRC-32 {crc:08X}, " \
               f"{len({want[k:k + 3] for k in range(0, len(want), 3)})} colours, " \
               f"{sprites} sprite dots"
        for rule in v2.rules(pic[0]):
            line += f"\n  FAIL against VDP2's manual: {rule}"
            bad += 1
        for rule in v1.rules(pic[1]):
            line += f"\n  FAIL against VDP1's manual: {rule}"
            bad += 1
        if frame(*pic2)[2] != want:
            line += "\n  FAIL it shows memory that the program doesn't fill"
            bad += 1
        if args.ppm:
            with open(os.path.join(args.ppm, f"want{n}.ppm"), "wb") as f:
                f.write(b"P6 %d %d 255\n" % (width, height) + want)
        if args.check:
            with open(os.path.join(args.check, f"frame{n}.rgb"), "rb") as f:
                got = f.read()
            diff = [k // 3 for k in range(0, min(len(got), len(want)), 3)
                    if got[k:k + 3] != want[k:k + 3]]
            if len(got) != len(want) or diff:
                bad += 1
                where = f", first at dot {diff[0] % width} of line {diff[0] // width}" \
                    if diff else ""
                line += f"\n  FAIL {len(got) // 3} dots, {len(diff)} differ{where}"
            else:
                line += ", the RTL's frame matches"
        print(line)
    print("vdp1_frames: " + (f"{bad} FAILURES" if bad else "PASS"))
    return bad != 0


if __name__ == "__main__":
    sys.exit(main())
