#!/usr/bin/env python3
"""Make an SD card image for the ZedBoard SNES's loader (hdl/snes_sd_loader.sv).

Usage: snes_sd_image.py ROM.sfc OUT.img [--hirom | --lorom]

The image is written raw to the start of a card (it replaces whatever is there):
    block 0      marker: b"IADTMSNS", then 1 byte HiROM flag, then the ROM length in
                 512-byte blocks (2 bytes, little endian; always 256)
    block 1..256 the ROM, mirrored to 128 KB
A 512-byte copier header (file length = 512 mod 1024) is removed. LoROM or HiROM is taken
from whichever internal header looks valid, unless --hirom or --lorom says.

Write it, e.g. on Linux (check the device name first: this erases the card):
    sudo dd if=OUT.img of=/dev/sdX bs=512 conv=fsync
"""
import sys

ROM_BYTES = 128 * 1024
MARKER = b"IADTMSNS"


def header_score(rom, base):
    """How much the 64 bytes at base look like an SNES internal header."""
    if len(rom) < base + 0x40:
        return -1
    h = rom[base:base + 0x40]
    score = 0
    comp = h[0x1C] | h[0x1D] << 8
    csum = h[0x1E] | h[0x1F] << 8
    if comp ^ csum == 0xFFFF:
        score += 4
    if all(0x20 <= c < 0x7F for c in h[0:21]):        # Title: printable ASCII
        score += 2
    mode = h[0x15] & 0xEF                              # Map mode without the FastROM bit
    if (base == 0x7FC0 and mode == 0x20) or (base == 0xFFC0 and mode == 0x21):
        score += 2
    reset = h[0x3C] | h[0x3D] << 8                     # Emulation-mode reset vector
    if reset >= 0x8000:
        score += 1
    return score


def main():
    args = [a for a in sys.argv[1:] if not a.startswith("--")]
    flags = [a for a in sys.argv[1:] if a.startswith("--")]
    if len(args) != 2 or any(f not in ("--hirom", "--lorom") for f in flags):
        sys.exit(__doc__)
    rom = open(args[0], "rb").read()
    if len(rom) % 1024 == 512:
        rom = rom[512:]
        print("removed a 512-byte copier header")
    if len(rom) == 0 or len(rom) > ROM_BYTES:
        sys.exit(f"{args[0]}: {len(rom)} bytes; this loader takes up to {ROM_BYTES} (128 KB)")
    if "--hirom" in flags:
        hirom = True
    elif "--lorom" in flags:
        hirom = False
    else:
        hirom = header_score(rom, 0xFFC0) > header_score(rom, 0x7FC0)
    if hirom and len(rom) < 0x10000:
        sys.exit("a HiROM image needs at least 64 KB")
    image = (rom * (ROM_BYTES // len(rom) + 1))[:ROM_BYTES]     # Mirror to 128 KB
    blocks = ROM_BYTES // 512
    marker = MARKER + bytes([1 if hirom else 0, blocks & 0xFF, blocks >> 8])
    with open(args[1], "wb") as out:
        out.write(marker.ljust(512, b"\0"))
        out.write(image)
    print(f"{args[1]}: {len(rom)} byte {'HiROM' if hirom else 'LoROM'} ROM, "
          f"{1 + blocks} blocks ({512 * (1 + blocks)} bytes)")


if __name__ == "__main__":
    main()
