#!/usr/bin/env python3
# Author: Kyle D. Gilsdorf
"""Convert a raw binary into simple Verilog/SystemVerilog mem assignments."""

from __future__ import annotations

import argparse
from pathlib import Path


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("bin_file", type=Path, help="Input raw binary")
    parser.add_argument("--base", type=lambda x: int(x, 0), default=0, help="Base address (default: 0)")
    parser.add_argument("--output", type=Path, required=True, help="Output .svh/.txt file")
    args = parser.parse_args()

    data = args.bin_file.read_bytes()

    lines = []
    for offset, value in enumerate(data):
        addr = args.base + offset
        lines.append(f"mem[16'h{addr:04X}] = 8'h{value:02X};")

    args.output.write_text("\n".join(lines) + "\n", encoding="ascii")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
