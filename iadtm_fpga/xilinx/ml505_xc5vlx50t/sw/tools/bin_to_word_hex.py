#!/usr/bin/env python3
# Author: Kyle D. Gilsdorf
"""Convert a raw binary into 32-bit word hex lines (big- or little-endian words)."""
# ML505 copy of qmtech_ep4cgx150/sw/tools/bin_to_word_hex.py, with --pad-words added.

import argparse
from pathlib import Path


def main() -> int:
    parser = argparse.ArgumentParser(description="Binary to 32-bit word hex")
    parser.add_argument("input", help="input binary file")
    parser.add_argument("output", help="output hex file")
    parser.add_argument("--endian", choices=("big", "little"), default="big",
                        help="byte order of each word in the binary (default: big)")
    parser.add_argument("--pad-words", type=int, default=0,
                        help="pad with zero words to this many lines (XST ignores a "
                             "$readmemh file that does not cover the whole array)")
    args = parser.parse_args()

    data = Path(args.input).read_bytes()
    if len(data) % 4:
        data += b"\x00" * (4 - (len(data) % 4))

    lines = []
    for idx in range(0, len(data), 4):
        word = int.from_bytes(data[idx:idx + 4], byteorder=args.endian, signed=False)
        lines.append(f"{word:08x}\n")

    if args.pad_words:
        if len(lines) > args.pad_words:
            parser.error(f"image is {len(lines)} words, more than --pad-words {args.pad_words}")
        lines += ["00000000\n"] * (args.pad_words - len(lines))

    Path(args.output).write_text("".join(lines), encoding="ascii")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
