#!/usr/bin/env python3
# Author: Kyle D. Gilsdorf
"""Make the 1 MB HuCard image the ZedBoard TurboDuo build reads from the PS DDR.

Usage: tg16_cart_image.py ROM.pce OUT.bin [TYPE.bin]

hdl/tg16_ddr_cart.sv reads HuCard byte (bank x 8 KB + offset) of banks $00-$7F at DDR
BASE + that offset, so the ROM is laid out over the whole 1 MB here, mirrored as the
console's block-RAM HuCard maps it: a 384 KB card as a real 3 Mbit HuCard (banks $00-$3F
the first 256 KB twice, $40-$7F the last 128 KB four times), any other padded with $FF
to a power of two and repeated. For the TurboDuo, ROM.pce is the Super System Card 3.0
(256 KB). A 512-byte copier header (file length = 512 mod 8192) is removed.
make program DUO=1 TG16_ROM=<ROM.pce> writes OUT.bin into the DDR with xsdb.

TYPE.bin (make sd_image) is the 512-byte block the SD card carries beside it, for
hdl/tg16_duo_board.sv: 1 in its first byte for a System Card (256 KB with its "PC Engine
CD-ROM SYSTEM" text), whose Super RAM and Arcade Card banks are then on, else 0: a plain
HuCard, whose banks are all its own.
"""
import sys
from pathlib import Path

MB = 1 << 20


def main():
    if len(sys.argv) not in (3, 4):
        sys.exit(__doc__)
    rom = Path(sys.argv[1]).read_bytes()
    if len(rom) % 8192 == 512:
        rom = rom[512:]
        print("removed a 512-byte copier header")
    if len(rom) == 0 or len(rom) > MB:
        sys.exit(f"{sys.argv[1]}: {len(rom)} bytes; a HuCard is 8 KB to 1 MB")
    syscard = len(rom) == 262144 and b"PC Engine CD-ROM SYSTEM" in rom
    if len(rom) == 393216:
        image = bytearray(MB)
        for a in range(MB):
            image[a] = rom[0x40000 + (a & 0x1FFFF)] if a & 0x80000 else rom[a & 0x3FFFF]
        size = len(rom)
    else:
        size = 8192
        while size < len(rom):
            size *= 2
        rom = rom + bytes([0xFF]) * (size - len(rom))
        image = rom * (MB // size)
    Path(sys.argv[2]).write_bytes(bytes(image))
    print(f"{sys.argv[2]}: {len(rom)}-byte ROM, mapped as {size}, over 1 MB")
    if len(sys.argv) == 4:
        Path(sys.argv[3]).write_bytes(bytes([syscard]) + bytes(511))
        print(f"{sys.argv[3]}: a {'System Card' if syscard else 'plain HuCard'}")


if __name__ == "__main__":
    main()
