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
"""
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


def iso(tree):
    """{path: bytes}, paths up to three levels ("A/B/C.BIN"), into a volume's bytes."""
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
    out = bytearray(b"".join(struct.pack(">I", 0x5A000000 | i) for i in range(16 * SEC // 4)))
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


def main(out):
    out.mkdir(parents=True, exist_ok=True)
    tree = content()
    for p, b in tree.items():
        q = out / "files" / p
        q.parent.mkdir(parents=True, exist_ok=True)
        q.write_bytes(b)
    vol = iso(tree)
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
    main(Path(sys.argv[1]))
