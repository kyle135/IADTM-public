#!/usr/bin/env python3
# Author: Kyle D. Gilsdorf
"""Our own test disc for Saturn Gate 10 (doc/SS_GATE10.md), all of it generated:

    ss_test_disc.py OUTDIR        writes test.cue, test.iso (2048-byte sectors), test.bin
                                  (audio) and files/ (the files as they should read)

  track 1  data, an ISO 9660 volume (ECMA-119, interchange level 1): files of 0, 1, 2047,
           2048, 2049 and 300,000 bytes in the root, a directory with 40 files, one in it
  track 2  audio after a two-second pause: 4 seconds, left a rising count, right its
           complement, so that a lost, doubled or swapped sample shows
  track 3  audio, 2 seconds, with an INDEX 02: a 1 kHz sine at half scale
The system area (sectors 0-15) holds a pattern, not a Saturn header, so a BIOS doesn't start it.

    ss_test_disc.py OUTDIR --boot AIP FIRST --codes TRACK

writes the same disc with a Saturn header (Disc Format Standards, "Boot system"), which a BIOS
starts: AIP (the initial program's own part) and FIRST (the first file, 1ST.BIN at 0601_0000,
filled to 100,000 bytes) come from sw/cpu/disc_boot.S. The two parts that Sega supplies as
objects, the security code and the area codes, are copied from TRACK, the first track of a game
disc of yours (2048 or 2352 bytes a sector), so that this disc starts where that one does. They
are never kept in the repository, and a disc made this way isn't to be passed on.
"""
import argparse
import math
import random
import struct
import sys
from pathlib import Path

SEC = 2048


def both16(n):
    return struct.pack("<H", n) + struct.pack(">H", n)


def both32(n):
    return struct.pack("<I", n) + struct.pack(">I", n)


def record(name, at, size, is_dir):
    """A directory record (ECMA-119 9.1); name is bytes."""
    n = 33 + len(name)
    n += n & 1
    r = bytes((n, 0)) + both32(at) + both32(size) + bytes((126, 12, 27, 0, 0, 0, 0))
    r += bytes((2 if is_dir else 0, 0, 0)) + both16(1) + bytes((len(name),)) + name
    return r.ljust(n, b"\0")


def pack(records):
    """Records into sectors: none crosses a sector's end."""
    out = bytearray()
    for r in records:
        if len(out) % SEC + len(r) > SEC:
            out += bytes(-len(out) % SEC)
        out += r
    return bytes(out) + bytes(-len(out) % SEC)


def iso(tree, system=None):
    """{path: bytes}, paths up to three levels ("A/B/C.BIN"), into a volume's bytes; system: the
    system area (16 sectors), else a pattern."""
    dirs = {""}
    for p in tree:
        q = p.split("/")[:-1]
        dirs |= {"/".join(q[:i + 1]) for i in range(len(q))}
    # The path table's order: by level, then the parent's number, then the name
    order = [""]
    for level in range(1, 8):
        order += sorted((d for d in dirs if d and d.count("/") + 1 == level),
                        key=lambda d: (order.index(d.rpartition("/")[0]), d))
    child = {d: sorted([(p.rpartition("/")[2] + ";1", p, False) for p in tree if p.rpartition("/")[0] == d] +
                       [(e.rpartition("/")[2], e, True) for e in dirs if e and e.rpartition("/")[0] == d]) for d in order}

    def directory(d, at, size):
        up = d.rpartition("/")[0]
        rs = [record(b"\0", at.get(d, 0), size.get(d, 0), True), record(b"\1", at.get(up, 0), size.get(up, 0), True)]
        return pack(rs + [record(n.encode(), at.get(p, 0), size.get(p, 0), k) for n, p, k in child[d]])

    size = {p: len(b) for p, b in tree.items()}
    size.update({d: len(directory(d, {}, {})) for d in order})
    table = sum(8 + max(1, len(d.rpartition("/")[2])) + (max(1, len(d.rpartition("/")[2])) & 1) for d in order)
    assert table <= SEC
    at, nxt = {}, 20                            # 16 volume descriptor, 17 its end, 18-19 path tables
    for d in order:
        at[d] = nxt
        nxt += size[d] // SEC
    for p in sorted(tree):
        at[p] = nxt
        nxt += (size[p] + SEC - 1) // SEC

    def paths(e):
        t = b""
        for d in order:
            n = d.rpartition("/")[2].encode() or b"\0"
            t += bytes((len(n), 0)) + struct.pack(e + "IH", at[d], order.index(d.rpartition("/")[0]) + 1) + n + bytes(len(n) & 1)
        return t.ljust(SEC, b"\0")

    v = bytearray(SEC)
    v[0:8] = b"\x01CD001\x01\0"
    v[8:40] = b"IADTM".ljust(32)
    v[40:72] = b"IADTM_TEST".ljust(32)
    v[80:88] = both32(nxt)
    v[120:132] = both16(1) + both16(1) + both16(SEC)
    v[132:140] = both32(table)
    v[140:144] = struct.pack("<I", 18)
    v[148:152] = struct.pack(">I", 19)
    v[156:190] = record(b"\0", at[""], size[""], True)
    v[190:813] = b" " * 623
    for a in (813, 830, 847, 864):
        v[a:a + 17] = b"2026122712000000\0"
    v[881] = 1
    out = bytearray(system or b"".join(struct.pack(">I", 0x5A000000 | i) for i in range(16 * SEC // 4)))
    assert len(out) == 16 * SEC
    out += v + b"\xffCD001\x01".ljust(SEC, b"\0") + paths("<") + paths(">")
    for d in order:
        assert len(out) == at[d] * SEC
        out += directory(d, at, size)
    for p in sorted(tree):
        assert not size[p] or len(out) == at[p] * SEC
        out += tree[p] + bytes(-size[p] % SEC)
    return bytes(out)


def content():
    rnd = random.Random(1010)
    t = {f"SIZE{n}.BIN": rnd.randbytes(n) for n in (0, 1, 2047, 2048, 2049)}
    t["BIG.BIN"] = rnd.randbytes(300000)
    t.update({f"MANY/F{i:02}.TXT": f"file {i}\n".encode() * (i + 1) for i in range(40)})
    t["MANY/DEEP/LAST.BIN"] = rnd.randbytes(5000)
    return t


FIRST_AT, FIRST_SIZE, IP_SIZE = 0x06010000, 100000, 0x1000


def game_codes(track):
    """The area symbols, and the security code with the area codes, of a game disc's first track."""
    with open(track, "rb") as f:
        raw = f.read(2 * 2352)
    b = raw[16:16 + SEC] + raw[2352 + 16:2352 + 16 + SEC] if raw[:12] == b"\0" + b"\xff" * 10 + b"\0" else raw[:2 * SEC]
    if b[:16] != b"SEGA SEGASATURN ":
        sys.exit(f"{track}: no Saturn header")
    areas = b[0x40:0x4A].rstrip(b" ")
    return areas, b[0x100:0xE00 + 0x20 * len(areas)]


def system_area(aip, areas, codes):
    """The initial program: the system ID, Sega's codes, our own part."""
    h = (b"SEGA SEGASATURN " + b"SEGA TP IADTM".ljust(16) + b"IADTM-TST V1.000" + b"20270101CD-1/1  " +
         areas.ljust(16) + b"J".ljust(16) + b"IADTM TEST DISC".ljust(112)).ljust(0xE0, b"\0")
    h += struct.pack(">8I", IP_SIZE, 0, 0, 0, FIRST_AT, 0, 0, 0)
    ip = h + codes + aip
    assert len(h) == 0x100 and len(ip) <= IP_SIZE
    return ip.ljust(16 * SEC, b"\0")


def first_file(program):
    """The program, filled up, its last longword making the sum 0."""
    b = program + random.Random(7).randbytes(FIRST_SIZE - 4 - len(program))
    return b + struct.pack(">I", -sum(struct.unpack(f">{len(b) // 4}I", b)) & 0xFFFFFFFF)


def main(out, boot=None, track=None):
    out.mkdir(parents=True, exist_ok=True)
    tree = content()
    system = None
    if boot:
        system = system_area(Path(boot[0]).read_bytes(), *game_codes(track))
        tree["1ST.BIN"] = first_file(Path(boot[1]).read_bytes())
    for p, b in tree.items():
        q = out / "files" / p
        q.parent.mkdir(parents=True, exist_ok=True)
        q.write_bytes(b)
    vol = iso(tree, system)
    (out / "test.iso").write_bytes(vol + bytes(150 * SEC))      # the pause at a data track's end
    pause = 150 * 588
    a = [(0, 0)] * pause + [(i & 0xFFFF, ~i & 0xFFFF) for i in range(300 * 588)]
    b = [(round(16384 * math.sin(2 * math.pi * 1000 * i / 44100)) & 0xFFFF,) * 2 for i in range(150 * 588)]
    (out / "test.bin").write_bytes(b"".join(struct.pack("<HH", *s) for s in a + b))
    (out / "test.cue").write_text('FILE "test.iso" BINARY\n  TRACK 01 MODE1/2048\n    INDEX 01 00:00:00\n'
                                  'FILE "test.bin" BINARY\n  TRACK 02 AUDIO\n    INDEX 00 00:00:00\n    INDEX 01 00:02:00\n'
                                  "  TRACK 03 AUDIO\n    INDEX 01 00:06:00\n    INDEX 02 00:07:00\n")
    print(f"{out}/test.cue: {len(vol) // SEC} + 150 data sectors, 600 audio sectors, {len(tree)} files")


if __name__ == "__main__":
    ap = argparse.ArgumentParser()
    ap.add_argument("out", type=Path)
    ap.add_argument("--boot", nargs=2, metavar=("AIP", "FIRST"))
    ap.add_argument("--codes", metavar="TRACK")
    a = ap.parse_args()
    if bool(a.boot) != bool(a.codes):
        ap.error("--boot and --codes go together")
    main(a.out, a.boot, a.codes)
