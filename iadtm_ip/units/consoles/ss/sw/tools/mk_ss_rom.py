# Author: Kyle D. Gilsdorf
"""Assemble one SH-2 program from sw/cpu for the BIOS slot of a bench of the ss top.

Writes it as a $readmemh file of big-endian longwords (the program linked at 0, as
run_sh2_trace.py builds it), zero-padded to a whole longword; with --bin also as raw
bytes, for the ZedBoard's DDR.
"""

import argparse
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
from run_sh2_trace import assemble  # noqa: E402


def main():
    p = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    p.add_argument("program", help="the program's name in sw/cpu, without .S")
    p.add_argument("--out", required=True, help="the $readmemh file to write")
    p.add_argument("--build", required=True, help="work directory for the objects")
    p.add_argument("--bin", help="also write the image as raw bytes (big-endian, as the "
                   "DDR holds it on the ZedBoard)")
    p.add_argument("--cross", default="sh-elf-")
    args = p.parse_args()
    os.makedirs(args.build, exist_ok=True)
    source = os.path.join(HERE, "..", "cpu", f"{args.program}.S")
    image = assemble(source, os.path.join(args.build, args.program), args.cross)
    print(f"{args.program}: {len(image)} bytes")
    image = image.ljust((len(image) + 3) // 4 * 4, b"\0")
    if args.bin:
        with open(args.bin, "wb") as out:
            out.write(image)
    with open(args.out, "w", encoding="ascii") as out:
        for i in range(0, len(image), 4):
            out.write(f"{int.from_bytes(image[i:i + 4], 'big'):08x}\n")
    return 0


if __name__ == "__main__":
    sys.exit(main())
