#!/usr/bin/env python3
# Author: Kyle D. Gilsdorf
"""Convert a raw binary into 32-bit word hex lines (big- or little-endian words)."""

import argparse
from pathlib import Path


def main() -> int:
    parser = argparse.ArgumentParser(description="Binary to 32-bit word hex")
    parser.add_argument("input", help="input binary file")
    parser.add_argument("output", help="output hex file")
    parser.add_argument("--endian", choices=("big", "little"), default="big",
                        help="byte order of each word in the binary (default: big)")
    args = parser.parse_args()

    data = Path(args.input).read_bytes()
    if len(data) % 4:
        data += b"\x00" * (4 - (len(data) % 4))

    lines = []
    for idx in range(0, len(data), 4):
        word = int.from_bytes(data[idx:idx + 4], byteorder=args.endian, signed=False)
        lines.append(f"{word:08x}\n")

    Path(args.output).write_text("".join(lines), encoding="ascii")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
