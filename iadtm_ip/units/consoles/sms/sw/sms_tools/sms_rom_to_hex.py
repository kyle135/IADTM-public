#!/usr/bin/env python3
# Author: Kyle D. Gilsdorf
"""Convert a Sega Master System .sms ROM binary into a $readmemh-friendly hex file."""

from __future__ import annotations

import argparse
import pathlib
import sys


def _next_pow2(n: int) -> int:
    p = 1
    while p < n:
        p <<= 1
    return p


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser(
        description="Convert .sms ROM to line-oriented hex bytes for Verilog $readmemh."
    )
    parser.add_argument("rom", type=pathlib.Path, help="Input .sms ROM path")
    parser.add_argument(
        "--output",
        "-o",
        type=pathlib.Path,
        required=True,
        help="Output .hex path",
    )
    parser.add_argument(
        "--size",
        type=lambda x: int(x, 0),
        default=0,
        help="Output image size in bytes (default: auto, rounded to next power of 2, min 64 KB, max 512 KB)",
    )
    parser.add_argument(
        "--truncate",
        action="store_true",
        help="Allow truncating ROM if it exceeds --size",
    )
    return parser.parse_args()


def main() -> int:
    args = parse_args()

    if not args.rom.exists():
        print(f"ERROR: input ROM not found: {args.rom}", file=sys.stderr)
        return 2

    raw = args.rom.read_bytes()

    # Auto-detect size: round ROM length up to next power of 2, clamped [64 KB, 512 KB]
    if args.size == 0:
        size = max(0x10000, min(_next_pow2(len(raw)), 0x80000))
    else:
        size = args.size

    if size <= 0:
        print("ERROR: --size must be positive", file=sys.stderr)
        return 2

    if len(raw) > size and not args.truncate:
        print(
            f"ERROR: ROM is {len(raw)} bytes, larger than --size {size}; use --truncate to allow clipping",
            file=sys.stderr,
        )
        return 2

    if len(raw) > size:
        raw = raw[:size]

    image = bytearray(size)
    image[: len(raw)] = raw

    args.output.parent.mkdir(parents=True, exist_ok=True)
    with args.output.open("w", encoding="ascii") as f:
        for byte in image:
            f.write(f"{byte:02X}\n")

    print(f"INFO: converted {args.rom} ({len(raw)} bytes) -> {args.output} ({size} bytes)")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
