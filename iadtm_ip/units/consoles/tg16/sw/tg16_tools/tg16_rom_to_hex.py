#!/usr/bin/env python3
# Author: Kyle D. Gilsdorf
"""Convert a raw TG16 HuCard binary into a $readmemh-friendly hex image."""

from __future__ import annotations

import argparse
import hashlib
from pathlib import Path
import sys


def _next_pow2(value: int) -> int:
    result = 1
    while result < value:
        result <<= 1
    return result


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("input_rom", type=Path, help="Path to a raw HuCard binary")
    parser.add_argument("--output", "-o", type=Path, required=True, help="Output .hex path")
    parser.add_argument(
        "--manifest",
        type=Path,
        default=Path("../out/tg16_rom_manifest.txt"),
        help="Output manifest path",
    )
    parser.add_argument(
        "--size",
        type=lambda text: int(text, 0),
        default=0,
        help="Output size in bytes (default: auto, next power of 2, clamped to [8 KB, 2 MB])",
    )
    parser.add_argument(
        "--truncate",
        action="store_true",
        help="Allow clipping when the input exceeds the chosen output size",
    )
    return parser.parse_args()


def main() -> int:
    args = parse_args()

    if not args.input_rom.exists():
        print(f"ERROR: input ROM not found: {args.input_rom}", file=sys.stderr)
        return 2

    raw = args.input_rom.read_bytes()
    if args.size == 0:
        size = max(0x2000, min(_next_pow2(len(raw)), 0x200000))
    else:
        size = args.size

    if size <= 0:
        print("ERROR: --size must be positive", file=sys.stderr)
        return 2

    if len(raw) > size and not args.truncate:
        print(
            f"ERROR: ROM is {len(raw)} bytes, larger than --size {size}; use --truncate to clip",
            file=sys.stderr,
        )
        return 2

    if len(raw) > size:
        raw = raw[:size]

    image = bytearray(size)
    image[: len(raw)] = raw

    args.output.parent.mkdir(parents=True, exist_ok=True)
    with args.output.open("w", encoding="ascii") as stream:
        for byte in image:
            stream.write(f"{byte:02X}\n")

    manifest_lines = [
        "TG16 ROM Manifest",
        "=================",
        f"source_file={args.input_rom.resolve()}",
        f"image_bytes={len(raw)}",
        f"output_bytes={size}",
        f"sha256={hashlib.sha256(raw).hexdigest()}",
        f"hex_output={args.output.resolve()}",
    ]
    args.manifest.parent.mkdir(parents=True, exist_ok=True)
    args.manifest.write_text("\n".join(manifest_lines) + "\n", encoding="ascii")

    print(f"INFO: converted {args.input_rom} ({len(raw)} bytes) -> {args.output} ({size} bytes)")
    print(f"INFO: wrote manifest {args.manifest}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())