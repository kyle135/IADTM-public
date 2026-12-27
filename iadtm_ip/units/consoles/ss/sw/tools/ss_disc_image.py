#!/usr/bin/env python3
# Author: Kyle D. Gilsdorf
"""Build a Saturn disc image for the SD card from a CUE sheet and its BIN file(s)
(Saturn Gate 10 step 1, doc/SS_GATE10.md).

    ss_disc_image.py GAME.cue OUT.img [--toc]

The image is laid out as the TurboDuo's (tg16_cd_image.py), so that the same reader
serves both; "sector s" is the disc's frame address (FAD) s + 150:

  bytes 0-511     header (little-endian)
      0   "IADTMSAT"
      8   version (1)
      9   first track number
     10   last track number
     11   0
     12   lead-out: its sector (u32), the number of sectors
     16   sector stride in 512-byte blocks (5)
     17   number of entries in the index table (u16)
     19   0 ...
     32   track t (1-99) at 32 + 4 (t - 1): u32, bits 23-0 the sector where it starts
          (INDEX 01), bits 31-24 its control and ADR byte (H'41 data, H'01 audio)
  sector s at byte 512 + 2560 s: its 2352 raw bytes, then 208 zero bytes
  the index table at byte 512 + 2560 x lead-out, for the subcode: u32 each, bits 23-0 the
          sector where an index starts, bits 31-24 its number, in the disc's order; an
          entry with number 0 or 1 begins what belongs to the next track in the header
          (a track without a pause has no entry 0). Padded to 512 bytes.

A track with 2048-byte sectors (MODE1/2048, an ISO) gets its sync, header, EDC and ECC here
(ECMA-130). A PREGAP that the BIN leaves out is put in: silence before an audio track, empty
Mode 1 sectors before a data track. --toc prints the table and writes nothing.
"""
import argparse
import re
import struct
import sys
from pathlib import Path

RAW, STRIDE = 2352, 2560
SYNC = b"\x00" + b"\xff" * 10 + b"\x00"
MAGIC = b"IADTMSAT"


# ---- A Mode 1 sector (ECMA-130, 14 and annex A) ------------------------------------
def _tables():
    edc, exp, log = [], [0] * 510, [0] * 256
    for i in range(256):
        c = i
        for _ in range(8):
            c = (c >> 1) ^ (0xD8018001 if c & 1 else 0)
        edc.append(c)
    x = 1
    for i in range(255):
        exp[i] = exp[i + 255] = x
        log[x] = i
        x = (x << 1) ^ (0x11D if x & 0x80 else 0)
    return edc, exp, log


EDC, EXP, LOG = _tables()
MUL2 = [((i << 1) ^ (0x11D if i & 0x80 else 0)) for i in range(256)]
DIV3 = [0] * 256
for _i in range(256):
    DIV3[_i ^ MUL2[_i]] = _i


def edc(data):
    c = 0
    for b in data:
        c = (c >> 8) ^ EDC[(c ^ b) & 255]
    return c


def bcd(n):
    return (n // 10) * 16 + n % 10


def parity(sec, rows, cols, step_row, step_col, out):
    """The two parity bytes of each of `rows` code words of `cols` bytes from byte 12 on."""
    size = rows * cols
    for r in range(rows):
        i = (r >> 1) * step_row + (r & 1)
        a = b = 0
        for _ in range(cols):
            v = sec[12 + i]
            i += step_col
            if i >= size:
                i -= size
            a = MUL2[a ^ v]
            b ^= v
        a = DIV3[MUL2[a] ^ b]
        sec[out + r] = a
        sec[out + r + rows] = a ^ b


def mode1(fad, user):
    """Frame address `fad`'s 2352 bytes with the 2048 bytes `user`."""
    assert len(user) == 2048
    s = bytearray(RAW)
    s[0:12] = SYNC
    s[12:16] = bytes((bcd(fad // 4500), bcd(fad // 75 % 60), bcd(fad % 75), 1))
    s[16:2064] = user
    s[2064:2068] = struct.pack("<I", edc(s[:2064]))
    parity(s, 86, 24, 2, 86, 2076)              # P: 43 columns of 24 words of 16 bits
    parity(s, 52, 43, 86, 88, 2248)             # Q: 26 diagonals of 43
    return bytes(s)


# ---- The CUE sheet -----------------------------------------------------------------
def msf(t):
    m, s, f = (int(x) for x in t.split(":"))
    if s > 59 or f > 74:
        raise ValueError(f"{t} is not a time")
    return (m * 60 + s) * 75 + f


def parse_cue(path):
    """[(file, [track])], a track a dict: number, mode, index {n: frame in the file}, pregap."""
    files, track = [], None
    for n, line in enumerate(path.read_text(errors="replace").splitlines(), 1):
        t = line.strip()
        if m := re.match(r'FILE\s+(?:"(.*)"|(\S+))\s+(\S+)$', t, re.I):
            if m[3].upper() != "BINARY":
                sys.exit(f"{path}:{n}: only BINARY files, not {m[3]}")
            files.append((path.parent / (m[1] or m[2]), []))
        elif m := re.match(r"TRACK\s+(\d+)\s+(\S+)$", t, re.I):
            if not files:
                sys.exit(f"{path}:{n}: a TRACK before any FILE")
            track = {"number": int(m[1]), "mode": m[2].upper(), "index": {}, "pregap": 0}
            files[-1][1].append(track)
        elif m := re.match(r"(INDEX\s+(\d+)|PREGAP|POSTGAP)\s+(\d+:\d+:\d+)$", t, re.I):
            if track is None:
                sys.exit(f"{path}:{n}: {m[1]} before any TRACK")
            if m[2]:
                track["index"][int(m[2])] = msf(m[3])
            elif m[1].upper() == "PREGAP":
                track["pregap"] = msf(m[3])
            else:
                sys.exit(f"{path}:{n}: POSTGAP is not supported")
    return files


SIZES = {"AUDIO": RAW, "MODE1/2352": RAW, "MODE2/2352": RAW, "MODE1/2048": 2048}


def layout(cue):
    """(tracks, indexes, parts, sectors): tracks [(number, control, sector)], indexes
    [(number, sector)], parts [(path or None, first byte, sectors, mode)] in the disc's order."""
    tracks, indexes, parts, at = [], [], [], 0
    for path, ftracks in parse_cue(cue):
        if not ftracks:
            sys.exit(f"{path}: no track in it")
        size, byte = path.stat().st_size, 0
        for k, t in enumerate(ftracks):
            num, mode, idx = t["number"], t["mode"], t["index"]
            if mode not in SIZES:
                sys.exit(f"track {num}: mode {mode} is not supported")
            if 1 not in idx:
                sys.exit(f"track {num}: no INDEX 01")
            if tracks and num != tracks[-1][0] + 1:
                sys.exit(f"track {num} after track {tracks[-1][0]}")
            order = [idx[i] for i in sorted(idx)]
            if order != sorted(order) or sorted(idx) != list(range(min(idx), max(idx) + 1)):
                sys.exit(f"track {num}: its indexes are not in order")
            first = order[0]
            if k == 0 and first != 0:
                sys.exit(f"track {num}: its file has {first} sectors before it")
            unit = SIZES[mode]
            if k + 1 < len(ftracks):
                n = min(ftracks[k + 1]["index"].values()) - first
            else:
                n, rest = divmod(size - byte, unit)
                if rest:
                    sys.exit(f"{path}: {size} bytes don't end on a sector")
            if n <= max(order) - first:
                sys.exit(f"track {num}: no sectors after its last index")
            if t["pregap"]:
                if 0 in idx:
                    sys.exit(f"track {num}: PREGAP and INDEX 00")
                # The disc's own first two seconds are not in an image
                if tracks:
                    indexes.append((0, at))
                    parts.append((None, 0, t["pregap"], mode))
                    at += t["pregap"]
            for i in sorted(idx):
                indexes.append((i, at + idx[i] - first))
            tracks.append((num, 0x01 if mode == "AUDIO" else 0x41, at + idx[1] - first))
            parts.append((path, byte, n, mode))
            byte += n * unit
            at += n
        if byte > size:
            sys.exit(f"{path}: {size} bytes, shorter than its tracks")
    if not tracks or not 1 <= tracks[0][0] <= tracks[-1][0] <= 99:
        sys.exit("no tracks, or numbers outside 1-99")
    return tracks, indexes, parts, at


def header(tracks, indexes, sectors):
    h = bytearray(512)
    h[0:8] = MAGIC
    h[8:12] = bytes((1, tracks[0][0], tracks[-1][0], 0))
    struct.pack_into("<IBH", h, 12, sectors, STRIDE // 512, len(indexes))
    for num, ctl, start in tracks:
        struct.pack_into("<I", h, 32 + 4 * (num - 1), ctl << 24 | start)
    return bytes(h)


def sectors_of(parts):
    """The disc's sectors, raw, in order."""
    at = 0
    for path, byte, n, mode in parts:
        if path is None:
            for i in range(n):
                yield bytes(RAW) if mode == "AUDIO" else mode1(at + i + 150, bytes(2048))
        else:
            with open(path, "rb") as f:
                f.seek(byte)
                for i in range(n):
                    d = f.read(SIZES[mode])
                    yield d if len(d) == RAW else mode1(at + i + 150, d)
        at += n


def build(cue, out):
    tracks, indexes, parts, n = layout(cue)
    with open(out, "wb") as f:
        f.write(header(tracks, indexes, n))
        for s in sectors_of(parts):
            f.write(s + bytes(STRIDE - RAW))
        table = b"".join(struct.pack("<I", i << 24 | s) for i, s in indexes)
        f.write(table + bytes(-len(table) % 512))
    return tracks, indexes, n


def show(tracks, n):
    for num, ctl, s in tracks:
        f = s + 150
        print(f"track {num:2} {'data ' if ctl & 0x40 else 'audio'} FAD {f:6} = {f // 4500:02}:{f // 75 % 60:02}:{f % 75:02}")
    f = n + 150
    print(f"lead-out       FAD {f:6} = {f // 4500:02}:{f // 75 % 60:02}:{f % 75:02}")


def main():
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("cue", type=Path)
    ap.add_argument("out", type=Path, nargs="?")
    ap.add_argument("--toc", action="store_true", help="print the table only")
    a = ap.parse_args()
    if a.toc:
        t, _, _, n = layout(a.cue)
        return show(t, n)
    if not a.out:
        ap.error("OUT.img or --toc")
    t, _, n = build(a.cue, a.out)
    show(t, n)
    print(f"{a.out}: {n} sectors, {a.out.stat().st_size / 1e6:.1f} MB")


if __name__ == "__main__":
    main()
