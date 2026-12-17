#!/usr/bin/env python3
# Author: Kyle D. Gilsdorf
"""Build a PS1 disc image (FEAT-040, Gate 8) from a CUE sheet and its BIN file(s).

Usage: ps1_cd_image.py GAME.cue OUT.img [--region A|E|I|none] [--toc]

The image is what ps1_cdrom reads through its image port; written raw to an SD card it is
the disc on a board. The layout is the TurboDuo's (tg16_cd_image.py) with its own magic, so
the same card reader serves both:

  bytes 0-511     header (little-endian)
      0   "IADTMPS1"
      8   version (1)
      9   first track number (1)
     10   last track number
     11   0
     12   lead-out LBA (u32)
     16   sector stride in 512-byte blocks (5)
     20   "SCEA", "SCEE" or "SCEI": what GetID answers; zeros: an unlicensed disc
     32   track t (1-99) at 32 + 4 * (t - 1): u32, bits 18:0 its start (INDEX 01) LBA,
          bits 30:19 the frames of pregap before it, bit 31 set for a data track
  then sector s (LBA s, 0 = MSF 00:02:00) at byte 512 + 2560 * s: the 2352 raw bytes, then
  208 zero bytes.

LBA s is frame s of the BIN data in CUE order; a PREGAP (not in the BIN) is inserted as
zero frames, and INDEX 00 frames count as pregap. The region comes from the licence text in
sector 4 unless --region gives it. --toc prints the table and writes nothing.
"""
import argparse
import re
import struct
import sys
from pathlib import Path

FRAME = 2352
STRIDE = 2560
REGIONS = {"A": b"SCEA", "E": b"SCEE", "I": b"SCEI", "none": bytes(4)}


def msf(text):
    m, s, f = (int(x) for x in text.split(":"))
    return (m * 60 + s) * 75 + f


def parse_cue(path):
    """Return [(file, [[track, mode, {index: frame in the file}, pregap frames]])]."""
    files = []
    for line in path.read_text(errors="replace").splitlines():
        tok = line.strip()
        if m := (re.match(r'FILE\s+"(.*)"\s+(\S+)', tok) or re.match(r"FILE\s+(\S+)\s+(\S+)", tok)):
            files.append((path.parent / m.group(1), []))
        elif m := re.match(r"TRACK\s+(\d+)\s+(\S+)", tok):
            files[-1][1].append([int(m.group(1)), m.group(2).upper(), {}, 0])
        elif m := re.match(r"INDEX\s+(\d+)\s+(\d+:\d+:\d+)", tok):
            files[-1][1][-1][2][int(m.group(1))] = msf(m.group(2))
        elif m := re.match(r"PREGAP\s+(\d+:\d+:\d+)", tok):
            files[-1][1][-1][3] = msf(m.group(1))
    return files


def layout(files):
    """Tracks [(number, data, start LBA, pregap)], the copy plan and the lead-out LBA."""
    tracks, plan, lba = [], [], 0
    for path, ftracks in files:
        size = path.stat().st_size
        if size % FRAME:
            sys.exit(f"{path}: {size} bytes is not a whole number of {FRAME}-byte frames")
        done = 0                                  # frames of this file already planned
        for num, mode, idx, pregap in ftracks:
            if mode not in ("AUDIO", "MODE1/2352", "MODE2/2352"):
                sys.exit(f"track {num}: mode {mode} is not supported (raw 2352-byte BINs only)")
            if 1 not in idx:
                sys.exit(f"track {num}: no INDEX 01")
            first = idx.get(0, idx[1])
            if not done <= first <= idx[1] <= size // FRAME:
                sys.exit(f"track {num}: its indexes are out of order or past the end of {path}")
            plan.append(("file", path, done, first - done))
            lba += first - done
            if pregap:
                plan.append(("zero", pregap))
                lba += pregap
            plan.append(("file", path, first, idx[1] - first))
            lba += idx[1] - first
            gap = pregap + idx[1] - first
            if gap > 0xFFF:
                sys.exit(f"track {num}: a pregap of {gap} frames is too long (4095)")
            # Track 1's own pregap is before LBA 0 unless the CUE holds it
            tracks.append((num, mode != "AUDIO", lba, gap))
            done = idx[1]
        plan.append(("file", path, done, size // FRAME - done))
        lba += size // FRAME - done
    if not tracks or [t[0] for t in tracks] != list(range(1, len(tracks) + 1)) or len(tracks) > 99:
        sys.exit(f"tracks must be numbered 1..N (N <= 99): {[t[0] for t in tracks]}")
    if lba >= 1 << 19:
        sys.exit(f"{lba} frames do not fit on a CD")
    return tracks, plan, lba


def licence(files):
    """The region from the licence text in sector 4, or None."""
    with open(files[0][0], "rb") as handle:
        handle.seek(4 * FRAME)
        text = re.sub(rb"\s+", b"", handle.read(FRAME)[:512])
    if b"SonyComputerEntertainment" not in text:
        return None
    rest = text.split(b"SonyComputerEntertainment", 1)[1]
    return "A" if rest.startswith(b"Amer") else "E" if rest.startswith(b"Euro") else "I"


def show(lba):
    f = lba + 150
    return f"{lba:6d}  {f // 4500:02d}:{f // 75 % 60:02d}:{f % 75:02d}"


def build(cue, out, region=None, toc_only=False):
    files = parse_cue(cue)
    if not files:
        sys.exit(f"{cue}: no FILE line")
    tracks, plan, leadout = layout(files)
    for num, data, start, gap in tracks:
        print(f"track {num:2d}  {'data ' if data else 'audio'}  LBA {show(start)}  pregap {gap}")
    print(f"lead-out         LBA {show(leadout)}")
    found = licence(files)
    if region is None:
        region = found or "none"
        if found is None:
            print("no licence text in sector 4: an unlicensed disc (--region sets one)")
    print(f"region: {REGIONS[region].decode() if region != 'none' else 'none'}")
    if toc_only:
        return

    header = bytearray(512)
    header[0:8] = b"IADTMPS1"
    header[8], header[9], header[10] = 1, 1, len(tracks)
    struct.pack_into("<I", header, 12, leadout)
    header[16] = STRIDE // 512
    header[20:24] = REGIONS[region]
    for num, data, start, gap in tracks:
        struct.pack_into("<I", header, 32 + 4 * (num - 1), (int(data) << 31) | (gap << 19) | start)

    pad = bytes(STRIDE - FRAME)
    with open(out, "wb") as handle:
        handle.write(header)
        for step in plan:
            if step[0] == "zero":
                handle.write((bytes(FRAME) + pad) * step[1])
                continue
            _, path, first, count = step
            with open(path, "rb") as src:
                src.seek(first * FRAME)
                for _ in range(count):
                    handle.write(src.read(FRAME) + pad)
    print(f"{out}: {len(tracks)} tracks, {leadout} sectors, {512 + leadout * STRIDE} bytes")


def main():
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("cue", type=Path)
    parser.add_argument("out", type=Path, nargs="?")
    parser.add_argument("--region", choices=REGIONS)
    parser.add_argument("--toc", action="store_true", help="print the table only")
    args = parser.parse_args()
    if args.out is None and not args.toc:
        parser.error("OUT.img is needed (or --toc)")
    build(args.cue, args.out, args.region, args.toc)


if __name__ == "__main__":
    main()
