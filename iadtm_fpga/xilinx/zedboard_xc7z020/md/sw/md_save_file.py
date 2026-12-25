#!/usr/bin/env python3
# Author: Kyle D. Gilsdorf
"""A blank save file for a Mega Drive (or 32X) cartridge, for the SD card image.

    md_save_file.py ROM OUT

From the ROM's header, as md_cart reads it ($1B0 "RA", $1B2 the type, $1B4 and $1B8 the
first and last addresses): battery RAM gets the bytes from its 64 KiB boundary up to its
last address (md_cart's RAM word is A15-A1); NBA Jam Tournament Edition's serial EEPROM
($40, the first address even and the last one past it) gets its 2 KiB. Every byte is $FF,
as a new cartridge's. A ROM without either gets an empty OUT, which the Makefile leaves
out of the image.

On the board (zedboard_sd_save.sv) the file is loaded into md_cart's RAM and written back
to the same card blocks once the game stops writing it.
"""
import struct
import sys


def save_bytes(rom):
    if len(rom) < 0x1BC or rom[0x1B0:0x1B2] != b"RA":
        return 0
    typ, first, last = struct.unpack(">HII", rom[0x1B2:0x1BC])
    base = typ & 0xA700 == 0xA000                     # 1x1y y000
    lanes = (typ >> 11) & 3
    if first > last or first >> 22:
        return 0
    if base and typ & 0xFF == 0x20 and lanes != 1:
        return min(0x10000, ((last & 0xFFFF) | 1) + 1)
    if base and typ & 0xFF == 0x40 and not first & 1 and last == first + 1:
        return 2048
    return 0


def main(argv):
    if len(argv) != 3:
        sys.exit(__doc__)
    rom = open(argv[1], "rb").read()
    n = save_bytes(rom)
    open(argv[2], "wb").write(b"\xff" * n)
    if not n:
        print(f"{argv[1]}: no battery RAM or EEPROM in the header, no save file")
        return 0
    print(f"{argv[2]}: {n} bytes ({(n + 511) // 512} blocks)")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
