#!/usr/bin/env python3
"""Convert a raw binary into 32-bit big-endian word hex lines."""

import argparse
from pathlib import Path


def main() -> int:
    parser = argparse.ArgumentParser(description="Binary to 32-bit word hex")
    parser.add_argument("input", help="input binary file")
    parser.add_argument("output", help="output hex file")
    args = parser.parse_args()

    data = Path(args.input).read_bytes()
    if len(data) % 4:
        data += b"\x00" * (4 - (len(data) % 4))

    lines = []
    for idx in range(0, len(data), 4):
        word = int.from_bytes(data[idx:idx + 4], byteorder="big", signed=False)
        lines.append(f"{word:08x}\n")

    Path(args.output).write_text("".join(lines), encoding="ascii")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
