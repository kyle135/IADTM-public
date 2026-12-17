#!/usr/bin/env python3
# Author: Kyle D. Gilsdorf
"""Build a simple 6502 smoke-test ROM image.

The MOS 6502 core uses a vector-read reset sequence: after reset it reads the
16-bit little-endian address stored at 0xFFFC/0xFFFD and jumps there.  The test
program is therefore placed at 0x8000 and the reset vector at 0xFFFC points to
it with the correct little-endian address bytes.
"""

from __future__ import annotations

import argparse
from pathlib import Path

IMAGE_SIZE = 1 << 16
FILL_BYTE = 0xEA  # NOP
PROGRAM_START = 0x8000   # Code placed here (not at reset vector itself)
RESET_VECTOR  = 0xFFFC   # Reset vector address (lo byte at FFFC, hi at FFFD)
PROGRAM = bytes([
    0xA9, 0x42,       # LDA #$42
    0x8D, 0xFF, 0x00, # STA $00FF
    0xEA,             # NOP
])


def build_image() -> bytearray:
    image = bytearray([FILL_BYTE] * IMAGE_SIZE)
    # Place program at PROGRAM_START
    for offset, byte in enumerate(PROGRAM):
        image[(PROGRAM_START + offset) & 0xFFFF] = byte
    # Write reset vector (little-endian: lo at FFFC, hi at FFFD)
    image[RESET_VECTOR]     = PROGRAM_START & 0xFF
    image[RESET_VECTOR + 1] = (PROGRAM_START >> 8) & 0xFF
    return image


def write_hex(path: Path, image: bytearray) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    with path.open("w", encoding="ascii") as handle:
        # Emit the program bytes
        handle.write(f"@{PROGRAM_START:04X}\n")
        for byte in PROGRAM:
            handle.write(f"{byte:02X}\n")
        # Emit reset vector bytes
        handle.write(f"@{RESET_VECTOR:04X}\n")
        handle.write(f"{PROGRAM_START & 0xFF:02X}\n")
        handle.write(f"{(PROGRAM_START >> 8) & 0xFF:02X}\n")


def write_bin(path: Path, image: bytearray) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_bytes(image)


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--hex-out", type=Path, required=True, help="Output hex file path")
    parser.add_argument("--bin-out", type=Path, required=True, help="Output binary file path")
    args = parser.parse_args()

    image = build_image()
    write_hex(args.hex_out, image)
    write_bin(args.bin_out, image)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
