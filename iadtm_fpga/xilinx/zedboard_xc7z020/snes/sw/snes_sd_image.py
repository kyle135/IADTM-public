#!/usr/bin/env python3
# Author: Kyle D. Gilsdorf
"""Make an SD card image for the ZedBoard SNES's loader (hdl/snes_sd_loader.sv).

Usage: snes_sd_image.py ROM.sfc OUT.img [--hirom | --lorom]

The image is written raw to the start of a card (it replaces whatever is there):
    block 0      marker: b"IADTMSNS", 1 byte HiROM flag, the ROM length in 512-byte
                 blocks (2 bytes, little endian), the SRAM size code from the header
                 (0 none, else 2^n KB)
    block 1..N   the ROM, padded to a power of two (32 KB to 4 MB) the way the cartridge's
                 address lines repeat it (as the QMTECH build's sw/snes_load.py does)
A 512-byte copier header (file length = 512 mod 1024) is removed. LoROM or HiROM is taken
from whichever internal header looks valid, unless --hirom or --lorom says.

Write it, e.g. on Linux (check the device name first: this erases the card):
    sudo dd if=OUT.img of=/dev/sdX bs=512 conv=fsync
"""
import os
import sys

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "..", "..",
                                "altera", "cyclone_iv", "qmtech_ep4cgx150", "snes", "sw"))
from snes_load import MAX_LOG2, header_score, pad  # noqa: E402

MARKER = b"IADTMSNS"


def main():
    args = [a for a in sys.argv[1:] if not a.startswith("--")]
    flags = [a for a in sys.argv[1:] if a.startswith("--")]
    if len(args) != 2 or any(f not in ("--hirom", "--lorom") for f in flags):
        sys.exit(__doc__)
    rom = open(args[0], "rb").read()
    if len(rom) % 1024 == 512:
        rom = rom[512:]
        print("removed a 512-byte copier header")
    if not rom or len(rom) > 1 << MAX_LOG2:
        sys.exit(f"{args[0]}: {len(rom)} bytes; this loader takes 1 to {1 << MAX_LOG2} (4 MB)")
    if "--hirom" in flags:
        hirom = True
    elif "--lorom" in flags:
        hirom = False
    else:
        hirom = header_score(rom, 0xFFC0, True) > header_score(rom, 0x7FC0, False)
    if hirom and len(rom) < 0x10000:
        sys.exit("a HiROM image needs at least 64 KB")
    base = 0xFFC0 if hirom else 0x7FC0
    sram = rom[base + 0x18] if base + 0x18 < len(rom) else 0
    if sram > 7:
        sram = 0
    image = pad(rom)
    blocks = len(image) // 512
    marker = MARKER + bytes([1 if hirom else 0, blocks & 0xFF, blocks >> 8, sram])
    with open(args[1], "wb") as out:
        out.write(marker.ljust(512, b"\0"))
        out.write(image)
    print(f"{args[1]}: {len(rom)} byte {'HiROM' if hirom else 'LoROM'} ROM as {len(image)}, "
          f"SRAM {(1024 << sram) if sram else 0} bytes, {1 + blocks} blocks ({512 * (1 + blocks)} bytes)")


if __name__ == "__main__":
    main()
