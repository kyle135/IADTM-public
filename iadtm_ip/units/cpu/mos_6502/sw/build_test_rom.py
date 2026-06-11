#!/usr/bin/env python3
"""Build a simple 6502 smoke-test ROM image.

This produces a 64 KiB byte image with a short test program placed at the
current skeleton reset entry point (0xFFFC).
"""

from __future__ import annotations

import argparse
from pathlib import Path

IMAGE_SIZE = 1 << 16
FILL_BYTE = 0xEA  # NOP
PROGRAM_START = 0xFFFC
PROGRAM = bytes([
    0xA9, 0x42,       # LDA #$42
    0x8D, 0xFF, 0x00, # STA $00FF
    0xEA,             # NOP
])


def build_image() -> bytearray:
    image = bytearray([FILL_BYTE] * IMAGE_SIZE)
    for offset, byte in enumerate(PROGRAM):
        image[(PROGRAM_START + offset) % IMAGE_SIZE] = byte
    return image


def write_hex(path: Path, image: bytearray) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    with path.open("w", encoding="ascii") as handle:
        handle.write(f"@{PROGRAM_START:04X}\n")
        for byte in PROGRAM:
            handle.write(f"{byte:02X}\n")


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
