#!/usr/bin/env python3
# Author: Kyle D. Gilsdorf
"""Mega Drive cartridge files for the ZedBoard's PS DDR (md_zed_core).

    md_cart_image.py <game.bin> <rom.bin> <desc.bin>

<game.bin> is a raw image (.bin, .md or .gen: byte 0 of the cartridge first; interleaved
.smd files are not read). <rom.bin> is the image padded to a power of two (2 KB to 4 MB)
the way a cartridge's address lines repeat it: whatever lies above the largest power of
two at or below the size is repeated until the power of two above it is full.
<desc.bin> is the 16-byte descriptor md_zed_core reads at reset: "IADTM-MD", the size of
<rom.bin> in 16-bit words less 1 (32 bits, big-endian), then four zero bytes.

make program writes <rom.bin> at 0x1000_0000 and <desc.bin> at 0x1040_0000 (xsdb).
"""
import struct
import sys

MAX_BYTES = 4 << 20
MIN_BYTES = 2048


def pad(data: bytes) -> bytes:
    size = MIN_BYTES
    while size < len(data):
        size *= 2
    if len(data) == size:
        return data
    low = MIN_BYTES
    while low * 2 <= len(data):
        low *= 2
    rest = data[low:] or data
    out = bytearray(data[:low])
    while len(out) < size:
        out += rest[: size - len(out)]
    return bytes(out)


def main(argv):
    if len(argv) != 4:
        sys.exit(__doc__)
    data = open(argv[1], "rb").read()
    if not data:
        sys.exit(f"{argv[1]}: empty")
    if len(data) > MAX_BYTES:
        sys.exit(f"{argv[1]}: {len(data)} bytes; the most is {MAX_BYTES}")
    if data[0x100:0x104] != b"SEGA" and len(data) % 16384 == 512:
        sys.exit(f"{argv[1]}: has a 512-byte copier header (.smd?); convert it to a raw .bin first")
    rom = pad(data)
    open(argv[2], "wb").write(rom)
    open(argv[3], "wb").write(b"IADTM-MD" + struct.pack(">I", len(rom) // 2 - 1) + bytes(4))
    print(f"{argv[1]}: {len(data)} bytes, {len(rom)} in the DDR")


if __name__ == "__main__":
    main(sys.argv)
