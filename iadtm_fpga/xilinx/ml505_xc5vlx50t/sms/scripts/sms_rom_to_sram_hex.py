#!/usr/bin/env python3
"""Turn a Sega Master System cartridge ROM (.sms) into the ML505 SRAM image.

The ML505 SMS image (hdl/ml505_sms_top.sv) keeps the cartridge ROM in the ZBT SRAM,
one byte per word, 256 KB, addressed by the Sega mapper's 18-bit byte address. This
script writes that image as hex, one byte per line, for ../nes/scripts/nes_load_prg.py:

  - a 512-byte copier header (file size 512 more than a multiple of 16 KB) is removed;
  - the ROM is padded with 0xFF to a power of two (at least 16 KB), as a real ROM
    chip would be;
  - that is repeated to fill 256 KB, so a mapper page past the end of a smaller
    cartridge reads a mirror of it, as on a cartridge that ignores the high page bits.

Usage: sms_rom_to_sram_hex.py ROM.sms OUT.hex
"""
import pathlib
import sys

SRAM_BYTES = 256 * 1024


def main():
    if len(sys.argv) != 3:
        sys.exit(__doc__)
    rom = pathlib.Path(sys.argv[1]).read_bytes()
    if len(rom) % 16384 == 512:
        rom = rom[512:]
    if len(rom) > SRAM_BYTES:
        sys.exit(f"sms_rom_to_sram_hex: {len(rom)} bytes; the ML505 image holds at most "
                 f"{SRAM_BYTES} (one byte per SRAM word)")
    size = 16384
    while size < len(rom):
        size *= 2
    rom = rom + b"\xff" * (size - len(rom))
    image = rom * (SRAM_BYTES // size)
    pathlib.Path(sys.argv[2]).write_text("".join(f"{b:02x}\n" for b in image))
    print(f"sms_rom_to_sram_hex: {sys.argv[1]}: {size // 1024} KB ROM, "
          f"repeated {SRAM_BYTES // size}x to {SRAM_BYTES // 1024} KB")


if __name__ == "__main__":
    main()
