#!/usr/bin/env python3
# Author: Kyle D. Gilsdorf
"""Convert SingleStepTests/m68000 .json.bin files to vectors for mot_68000_step_tb.

The tests (https://github.com/SingleStepTests/m68000, generated with MAME's microcoded
68000) are not in this repository. Each test gives the registers, SR, prefetch and RAM
before one instruction and after it, and the instruction's length in clocks.

Usage: step_tests.py <in.json.bin> <out.vec> [--limit N]

Output, all numbers hex, one test per block:
  T <name>
  I d0..d7 a0..a6 usp ssp sr pc pf0 pf1     (initial state; pc is MAME's m_au, the
                                            address of the next prefetch: opcode + 4)
  R <n> then n lines "addr byte"            (initial RAM, bytes)
  F d0..d7 a0..a6 usp ssp sr pc             (final state)
  M <n> then n lines "addr byte"            (final RAM, bytes)
  L <clocks>
  B <n> then n lines "kind fc addr data uds lds"  (the bus cycles in order: 1 write, 2 read,
                                            3 TAS; address-error cycles, which never
                                            assert /AS, are left out)
The binary layout follows the repository's decode.py.
"""
import struct
import sys

REGS = 19          # d0-d7, a0-a6, usp, ssp, sr, pc


def u32(buf, ptr):
    return struct.unpack_from("<I", buf, ptr)[0]


def read_state(buf, ptr):
    _size, magic = struct.unpack_from("<II", buf, ptr)
    assert magic == 0x01234567, "bad state magic"
    ptr += 8
    regs = list(struct.unpack_from("<%dI" % REGS, buf, ptr))
    ptr += 4 * REGS
    pf = list(struct.unpack_from("<II", buf, ptr))
    ptr += 8
    nram = u32(buf, ptr)
    ptr += 4
    ram = {}
    for _ in range(nram):
        addr, word = struct.unpack_from("<IH", buf, ptr)
        ptr += 6
        ram[addr & 0xFFFFFE] = word >> 8
        ram[(addr & 0xFFFFFE) | 1] = word & 0xFF
    return ptr, regs, pf, ram


def read_test(buf, ptr):
    _size, magic = struct.unpack_from("<II", buf, ptr)
    assert magic == 0xABC12367, "bad test magic"
    ptr += 8
    _size, magic = struct.unpack_from("<II", buf, ptr)
    assert magic == 0x89ABCDEF, "bad name magic"
    ptr += 8
    nlen = u32(buf, ptr)
    ptr += 4
    name = buf[ptr:ptr + nlen].decode("utf-8", "replace")
    ptr += nlen
    ptr, iregs, ipf, iram = read_state(buf, ptr)
    ptr, fregs, _fpf, fram = read_state(buf, ptr)
    _size, magic = struct.unpack_from("<II", buf, ptr)
    assert magic == 0x456789AB, "bad transaction magic"
    ptr += 8
    clocks, ntrans = struct.unpack_from("<II", buf, ptr)
    ptr += 8
    bus = []
    for _ in range(ntrans):
        kind = buf[ptr]
        ptr += 5
        if kind != 0:
            if kind <= 3:
                bus.append((kind,) + struct.unpack_from("<IIIII", buf, ptr))
            ptr += 20
    return ptr, dict(name=name, iregs=iregs, ipf=ipf, iram=iram, fregs=fregs,
                     fram=fram, clocks=clocks, bus=bus)


def main():
    if len(sys.argv) < 3:
        sys.exit(__doc__)
    limit = None
    if "--limit" in sys.argv:
        limit = int(sys.argv[sys.argv.index("--limit") + 1])
    buf = open(sys.argv[1], "rb").read()
    magic, ntests = struct.unpack_from("<II", buf, 0)
    assert magic == 0x1A3F5D71, "not a SingleStepTests .json.bin"
    ptr = 8
    out = []
    count = 0
    for _ in range(ntests):
        ptr, t = read_test(buf, ptr)
        if limit is not None and count >= limit:
            break
        count += 1
        out.append("T %s" % t["name"].replace(" ", "_"))
        out.append("I " + " ".join("%x" % v for v in t["iregs"] + t["ipf"]))
        out.append("R %x" % len(t["iram"]))
        out.extend("%x %x" % (a, b) for a, b in sorted(t["iram"].items()))
        out.append("F " + " ".join("%x" % v for v in t["fregs"]))
        out.append("M %x" % len(t["fram"]))
        out.extend("%x %x" % (a, b) for a, b in sorted(t["fram"].items()))
        out.append("L %x" % t["clocks"])
        out.append("B %x" % len(t["bus"]))
        out.extend(" ".join("%x" % v for v in b) for b in t["bus"])
    out.append("E")
    open(sys.argv[2], "w").write("\n".join(out) + "\n")
    print("%s: %d tests" % (sys.argv[2], count))


if __name__ == "__main__":
    main()
