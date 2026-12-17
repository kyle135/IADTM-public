#!/usr/bin/env python3
# Author: Kyle D. Gilsdorf
"""Build a TurboDuo disc image (FEAT-049) from a CUE sheet and its BIN file(s).

Usage: tg16_cd_image.py GAME.cue OUT.img [--toc]

The image is what tg16_cd_drive reads through its image port, in simulation
(hvl/tg16_cd_disc_model.sv) and, written raw to an SD card, on a board:

  bytes 0-511     header (little-endian)
      0   "IADTMPCE"
      8   version (1)
      9   first track number (1)
     10   last track number
     11   0
     12   lead-out LBA (u32)
     16   sector stride in 512-byte blocks (5)
     17   0 ...
     32   track t (1-99) at 32 + 4 * (t - 1): u32, bits 23:0 its start (INDEX 01) LBA,
          bits 31:24 its control byte (4: data, 0: audio)
  then sector s (LBA s, 0 = MSF 00:02:00, the first frame of the CUE's first track) at
  byte 512 + 2560 * s: the 2352 raw bytes, then 208 zero bytes.

LBA s is frame s of the BIN data in CUE order; a PREGAP (not in the BIN) is inserted as
zero frames. --toc prints the table and writes nothing else.
"""
import argparse
import re
import struct
import sys
from pathlib import Path

FRAME = 2352
STRIDE = 2560


def msf(s):
    m, sec, f = (int(x) for x in s.split(":"))
    return (m * 60 + sec) * 75 + f


def parse_cue(path):
    """Return [(file, [(track, mode, {index: frame-in-file}, pregap)])]."""
    files = []
    for line in path.read_text(errors="replace").splitlines():
        tok = line.strip()
        if m := re.match(r'FILE\s+"(.*)"\s+(\S+)', tok) or re.match(r'FILE\s+(\S+)\s+(\S+)', tok):
            files.append((path.parent / m.group(1), []))
        elif m := re.match(r"TRACK\s+(\d+)\s+(\S+)", tok):
            files[-1][1].append([int(m.group(1)), m.group(2).upper(), {}, 0])
        elif m := re.match(r"INDEX\s+(\d+)\s+(\d+:\d+:\d+)", tok):
            files[-1][1][-1][2][int(m.group(1))] = msf(m.group(2))
        elif m := re.match(r"PREGAP\s+(\d+:\d+:\d+)", tok):
            files[-1][1][-1][3] = msf(m.group(1))
    return files


def main():
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("cue", type=Path)
    ap.add_argument("out", type=Path, nargs="?")
    ap.add_argument("--toc", action="store_true", help="print the table only")
    a = ap.parse_args()

    files = parse_cue(a.cue)
    tracks = []                                   # (number, control, start LBA)
    plan = []                                     # ("file", path, frames) or ("zero", frames)
    lba = 0
    for fpath, ftracks in files:
        size = fpath.stat().st_size
        if size % FRAME:
            sys.exit(f"{fpath}: {size} bytes is not a whole number of {FRAME}-byte frames")
        nframes = size // FRAME
        done = 0                                  # Frames of this file already planned
        for num, mode, idx, pregap in ftracks:
            if mode not in ("AUDIO", "MODE1/2352", "MODE2/2352"):
                sys.exit(f"track {num}: mode {mode} is not supported (raw 2352-byte BINs only)")
            if 1 not in idx:
                sys.exit(f"track {num}: no INDEX 01")
            if pregap:
                plan.append(("zero", pregap)); lba += pregap
            start = idx[1]
            plan.append(("file", fpath, done, start - done)); lba += start - done; done = start
            tracks.append((num, 0x00 if mode == "AUDIO" else 0x04, lba))
        plan.append(("file", fpath, done, nframes - done)); lba += nframes - done
    leadout = lba
    nums = [t[0] for t in tracks]
    if nums != list(range(1, len(nums) + 1)) or len(nums) > 99:
        sys.exit(f"tracks must be numbered 1..N (N <= 99): {nums}")

    for num, ctrl, start in tracks:
        f = start + 150
        print(f"track {num:2d}  {'data ' if ctrl & 4 else 'audio'}  LBA {start:6d}  "
              f"{f // 4500:02d}:{f // 75 % 60:02d}:{f % 75:02d}")
    f = leadout + 150
    print(f"lead-out   LBA {leadout:6d}  {f // 4500:02d}:{f // 75 % 60:02d}:{f % 75:02d}")
    if a.toc:
        return
    if a.out is None:
        ap.error("OUT.img is needed (or --toc)")

    hdr = bytearray(512)
    hdr[0:8] = b"IADTMPCE"
    hdr[8], hdr[9], hdr[10] = 1, 1, len(tracks)
    struct.pack_into("<I", hdr, 12, leadout)
    hdr[16] = STRIDE // 512
    for num, ctrl, start in tracks:
        struct.pack_into("<I", hdr, 32 + 4 * (num - 1), (ctrl << 24) | start)

    pad = bytes(STRIDE - FRAME)
    with open(a.out, "wb") as out:
        out.write(hdr)
        for step in plan:
            if step[0] == "zero":
                out.write((bytes(FRAME) + pad) * step[1])
                continue
            _, fpath, first, n = step
            with open(fpath, "rb") as src:
                src.seek(first * FRAME)
                for _ in range(n):
                    out.write(src.read(FRAME) + pad)
    print(f"{a.out}: {len(tracks)} tracks, {leadout} sectors, {512 + leadout * STRIDE} bytes")


if __name__ == "__main__":
    main()
