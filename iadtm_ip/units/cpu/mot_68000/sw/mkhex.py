#!/usr/bin/env python3
"""Convert a flat big-endian 68000 binary (vasm -Fbin, starting at address 0) into a
$readmemh image of 16-bit words for hvl/mot_68000_program_tb.sv."""

from __future__ import annotations

import argparse
from pathlib import Path


def bin_to_hex(data: bytes) -> str:
    if len(data) % 2:
        data += b"\x00"
    words = [f"{(data[i] << 8) | data[i + 1]:04X}" for i in range(0, len(data), 2)]
    return "@0\n" + "\n".join(words) + "\n"


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("bin", type=Path, help="flat binary from address 0")
    parser.add_argument("hex", type=Path, help="output $readmemh file (16-bit words)")
    args = parser.parse_args()
    args.hex.parent.mkdir(parents=True, exist_ok=True)
    args.hex.write_text(bin_to_hex(args.bin.read_bytes()), encoding="ascii")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
