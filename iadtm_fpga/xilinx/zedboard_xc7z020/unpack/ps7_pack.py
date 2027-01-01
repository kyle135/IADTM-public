#!/usr/bin/env python3
# Author: Kyle D. Gilsdorf
"""Packs files for the PS DDR, so that they come over the slow JTAG cable in a fraction of the time.

  ps7_pack.py OUT FILE@ADDRESS [FILE@ADDRESS ...]      make OUT for tcl/ps7_program.tcl
  ps7_pack.py --check OUT FILE@ADDRESS ...             unpack it here and compare

OUT, in little-endian words: "IADZ", the number of blocks, the address OUT itself is for, its length, the CRC-32 of
what follows; then for each block: where it goes, its length, where it begins in OUT, its length there, the CRC-32 of
what it holds, 0. Then the blocks, each a raw LZMA stream (lc 0, lp 0, pb 0). ps7_unpack.c unpacks it on the A9."""
import lzma, os, struct, sys, zlib
from concurrent.futures import ThreadPoolExecutor

BLOCK, HEAD, ROW = 4 << 20, 20, 24                          # A block's bytes before it is packed
OWN, END = 0x1800_0000, 0x2000_0000                         # Where OUT goes, behind the files if they reach so far; the DDR's end
LZ = [{"id": lzma.FILTER_LZMA1, "preset": 6, "lc": 0, "lp": 0, "pb": 0, "dict_size": BLOCK}]

def images(args):
    for a in args:
        name, _, at = a.rpartition("@"); yield open(name, "rb").read(), int(at, 16)

def pack(args):
    todo = []; top = 0
    for data, at in images(args):
        todo += [(at + i, data[i:i + BLOCK]) for i in range(0, len(data), BLOCK)]; top = max(top, at + len(data))
    with ThreadPoolExecutor(min(6, os.cpu_count() or 1)) as pool:
        done = list(pool.map(lambda t: lzma.compress(t[1], lzma.FORMAT_RAW, filters=LZ), todo))
    where = HEAD + ROW * len(todo); rows = b""; body = b""
    for (at, data), z in zip(todo, done):
        rows += struct.pack("<6I", at, len(data), where + len(body), len(z), zlib.crc32(data), 0); body += z + bytes(-len(z) % 4)
    own = max(OWN, (top + 0xFFFFF) & ~0xFFFFF); size = where + len(body)
    if own + size > END: sys.exit(f"ps7_pack: {size} bytes don't fit behind {top:#x}")
    return b"IADZ" + struct.pack("<4I", len(todo), own, size, zlib.crc32(rows + body)) + rows + body

def same(d, args):
    """Is d these files already? By the blocks' places, lengths and CRCs"""
    if len(d) < HEAD or d[:4] != b"IADZ" or struct.unpack_from("<I", d, 12)[0] != len(d) or struct.unpack_from("<I", d, 16)[0] != zlib.crc32(d[HEAD:]): return False
    had = [struct.unpack_from("<6I", d, HEAD + ROW * i) for i in range(struct.unpack_from("<I", d, 4)[0])]
    return [(r[0], r[1], r[4]) for r in had] == [(at + i, len(data[i:i + BLOCK]), zlib.crc32(data[i:i + BLOCK])) for data, at in images(args) for i in range(0, len(data), BLOCK)]

def unpack(d):
    _, n, _, size, crc = struct.unpack_from("<4s4I", d); assert d[:4] == b"IADZ" and size == len(d) and crc == zlib.crc32(d[HEAD:])
    for i in range(n):
        at, length, begin, packed, crc, _ = struct.unpack_from("<6I", d, HEAD + ROW * i)
        b = lzma.decompress(d[begin:begin + packed], lzma.FORMAT_RAW, filters=LZ); assert len(b) == length and zlib.crc32(b) == crc; yield at, b

if __name__ == "__main__":
    if sys.argv[1] == "--check":
        got = list(unpack(open(sys.argv[2], "rb").read())); i = 0
        for data, at in images(sys.argv[3:]):
            for k in range(0, len(data), BLOCK): assert got[i] == (at + k, data[k:k + BLOCK]); i += 1
        assert i == len(got); print(f"{sys.argv[2]}: {i} blocks are right")
    elif os.path.exists(sys.argv[1]) and same(open(sys.argv[1], "rb").read(), sys.argv[2:]): print(f"{sys.argv[1]}: as it was")
    else:
        os.makedirs(os.path.dirname(os.path.abspath(sys.argv[1])), exist_ok=True); d = pack(sys.argv[2:]); new = sys.argv[1] + ".new"; open(new, "wb").write(d); os.replace(new, sys.argv[1])
        raw = sum(len(b) for b, _ in images(sys.argv[2:])); print(f"{sys.argv[1]}: {raw} bytes in {len(d)}, {100 * len(d) / max(raw, 1):.0f}%")
