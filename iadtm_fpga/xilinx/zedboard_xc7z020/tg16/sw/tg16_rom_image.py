#!/usr/bin/env python3
"""Make the HuCard ROM image for the ZedBoard TG16 build (hdl/tg16_zedboard_top.sv).

Usage: tg16_rom_image.py OUT_DIR [ROM.pce]

Writes OUT_DIR/tg16_rom.hex (one byte a line, for $readmemh) and OUT_DIR/tg16_rom.svh,
which defines TG16_ROM_HEX (its path) and TG16_CART_BYTES (the ROM size the core maps).
Without ROM.pce the image is the 8 KB test card from iadtm_ip's sw/tg16_test_card.py.
A 512-byte copier header (file length = 512 mod 8192) is removed. A 384 KB card keeps its
size (the core maps it as a real 3 Mbit HuCard); any other is padded to a power of two,
8 KB to 1 MB.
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
        size = 8192
    else:
        rom = Path(sys.argv[2]).read_bytes()
        if len(rom) % 8192 == 512:
            rom = rom[512:]
            print("removed a 512-byte copier header")
        if len(rom) == 393216:
            size = len(rom)
        else:
            size = 8192
            while size < len(rom):
                size *= 2
            if size > 1 << 20:
                sys.exit(f"{sys.argv[2]}: {len(rom)} bytes; this build takes up to 1 MB")
        image = rom + bytes([0xFF]) * (size - len(rom))
        hex_path.write_text("".join(f"{b:02X}\n" for b in image))
        print(f"{hex_path}: {len(rom)} bytes, mapped as {size}")
    (out / "tg16_rom.svh").write_text(
        f'`define TG16_ROM_HEX "{hex_path}"\n`define TG16_CART_BYTES {size}\n')


if __name__ == "__main__":
    main()
