#!/usr/bin/env python3
# Author: Kyle D. Gilsdorf
"""Make the HuCard ROM image for the ZedBoard TG16 build (hdl/tg16_zedboard_top.sv).

Usage: tg16_rom_image.py OUT_DIR [ROM.pce]

Writes OUT_DIR/tg16_rom.hex (one byte a line, for $readmemh), OUT_DIR/tg16_rom.bin (the
same bytes, the file for an SD card image) and OUT_DIR/tg16_rom.svh, which defines
TG16_ROM_HEX (its path) and TG16_CART_BYTES (the ROM size the core maps). Without
ROM.pce the image is the 8 KB test card from iadtm_ip's sw/tg16_test_card.py. A 512-byte
copier header (file length = 512 mod 8192) is removed.

The block RAM always holds 384 KB, mapped as a real 3 Mbit HuCard (banks $00-$3F the
first 256 KB mirrored, $40-$7F the last 128 KB mirrored), so that any card the build
takes can be loaded from the SD card at run time. A 384 KB card is used as it is. Any
other, up to 256 KB, is mirrored into both parts (the first 256 KB from offset 0, the last
128 KB from offset 0 too): every card of 128 KB or less reads exactly as on a real
console; a 256 KB card's banks $60-$7F mirror its first 128 KB, not its last.
"""
import subprocess
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
TEST_CARD = HERE.parents[4] / "iadtm_ip/units/consoles/tg16/sw/tg16_test_card.py"


def main():
    if len(sys.argv) not in (2, 3):
        sys.exit(__doc__)
    out = Path(sys.argv[1])
    out.mkdir(parents=True, exist_ok=True)
    hex_path = out / "tg16_rom.hex"
    if len(sys.argv) == 2:
        subprocess.run([sys.executable, str(TEST_CARD), str(hex_path)], check=True)
        rom = bytes(int(t, 16) for t in hex_path.read_text().split() if not t.startswith("@"))
    else:
        rom = Path(sys.argv[2]).read_bytes()
        if len(rom) % 8192 == 512:
            rom = rom[512:]
            print("removed a 512-byte copier header")
    if len(rom) == 393216:
        image = rom
    else:
        size = 8192
        while size < len(rom):
            size *= 2
        if size > 1 << 18:
            sys.exit(f"{len(rom)} bytes: this build takes up to 384 KB (the TurboDuo build takes 1 MB)")
        card = rom + bytes([0xFF]) * (size - len(rom))
        image = (card * (262144 // size)) + (card * max(1, 131072 // size))[:131072]
    hex_path.write_text("".join(f"{b:02X}\n" for b in image))
    (out / "tg16_rom.bin").write_bytes(image)
    print(f"{hex_path}: {len(rom)} bytes, laid out as a 384 KB HuCard")
    (out / "tg16_rom.svh").write_text(
        f'`define TG16_ROM_HEX "{hex_path}"\n`define TG16_CART_BYTES 393216\n')


if __name__ == "__main__":
    main()
