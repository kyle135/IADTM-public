#!/usr/bin/env python3
# Author: Kyle D. Gilsdorf
"""Convert NES 8 KiB battery-backed PRG RAM between raw and readmemh files."""

from __future__ import annotations

import argparse
from pathlib import Path

SAVE_SIZE = 8 * 1024


def bytes_to_hex(data: bytes, output_path: Path) -> None:
    if len(data) > SAVE_SIZE:
        raise ValueError(f"save image exceeds {SAVE_SIZE} bytes: {len(data)}")
    data += bytes(SAVE_SIZE - len(data))
    output_path.parent.mkdir(parents=True, exist_ok=True)
    output_path.write_text("\n".join(f"{byte:02X}" for byte in data) + "\n", encoding="ascii")


def raw_to_hex(input_path: Path, output_path: Path) -> None:
    bytes_to_hex(input_path.read_bytes(), output_path)


def hex_to_raw(input_path: Path, output_path: Path) -> None:
    tokens = input_path.read_text(encoding="ascii").split()
    try:
        data = bytes(int(token, 16) for token in tokens)
    except ValueError as error:
        raise ValueError(f"invalid readmemh byte: {error}") from error
    if len(data) != SAVE_SIZE:
        raise ValueError(f"readmemh image must contain {SAVE_SIZE} bytes, got {len(data)}")
    output_path.parent.mkdir(parents=True, exist_ok=True)
    output_path.write_bytes(data)


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser(description=__doc__)
    subparsers = parser.add_subparsers(dest="command", required=True)

    encode = subparsers.add_parser("encode", help="convert raw .sav to readmemh")
    encode.add_argument("input", type=Path)
    encode.add_argument("output", type=Path)

    decode = subparsers.add_parser("decode", help="convert readmemh to raw .sav")
    decode.add_argument("input", type=Path)
    decode.add_argument("output", type=Path)
    return parser.parse_args()


def main() -> int:
    args = parse_args()
    try:
        if args.command == "encode":
            raw_to_hex(args.input, args.output)
        else:
            hex_to_raw(args.input, args.output)
    except ValueError as error:
        raise SystemExit(str(error)) from error
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
