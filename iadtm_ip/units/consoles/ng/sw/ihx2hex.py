#!/usr/bin/env python3
# Author: Kyle D. Gilsdorf
"""Convert an Intel HEX file (sdldz80 output) to a $readmemh image of bytes.

Each data record becomes an @address line followed by its bytes, so the image sets only
the bytes the program occupies; ng_rom_model leaves the rest as its pattern.

usage: ihx2hex.py <in.ihx> <out.hex>
"""
import sys


def main() -> int:
    if len(sys.argv) != 3:
        print(__doc__, file=sys.stderr)
        return 2
    out = []
    for n, line in enumerate(open(sys.argv[1]), 1):
        line = line.strip()
        if not line:
            continue
        if line[0] != ':':
            raise SystemExit(f"{sys.argv[1]}:{n}: not an Intel HEX record")
        raw = bytes.fromhex(line[1:])
        if sum(raw) & 0xFF:
            raise SystemExit(f"{sys.argv[1]}:{n}: checksum error")
        count, adr, rtype = raw[0], (raw[1] << 8) | raw[2], raw[3]
        data = raw[4:4 + count]
        if rtype == 1:
            break
        if rtype != 0:
            raise SystemExit(f"{sys.argv[1]}:{n}: record type {rtype} not supported")
        out.append(f"@{adr:05x}")
        out.extend(f"{b:02x}" for b in data)
    with open(sys.argv[2], "w") as f:
        f.write("\n".join(out) + "\n")
    return 0


if __name__ == "__main__":
    sys.exit(main())
