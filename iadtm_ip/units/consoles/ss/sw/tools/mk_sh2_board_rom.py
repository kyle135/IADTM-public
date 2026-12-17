#!/usr/bin/env python3
# Author: Kyle D. Gilsdorf
"""Build the program ROM of the ZedBoard SH-2 smoke test (syn/ss_sh2_zedboard.sv).

Assembles eight directed programs from sw/cpu (those that need no bench pins: no IRL,
NMI, FTI or DREQ) and writes them as one $readmemh file of 8 x 4096 longwords, program
k in words 4096k-4096k+4095 (16 KB each, zero-padded). The board copies program k to
address 0 and runs it; the order below is the order of the switches and LEDs.
"""

import argparse
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
from run_sh2_trace import assemble  # noqa: E402

PROGRAMS = ["branch", "exceptions", "muldiv", "onchip_access", "divu", "wdt", "bsc", "cache"]
SLOT = 16 * 1024


def main():
    p = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    p.add_argument("--out", required=True, help="the $readmemh file to write")
    p.add_argument("--build", required=True, help="work directory for the objects")
    p.add_argument("--cross", default="sh-elf-")
    args = p.parse_args()
    os.makedirs(args.build, exist_ok=True)
    cpu = os.path.join(HERE, "..", "cpu")
    with open(args.out, "w", encoding="ascii") as out:
        for k, name in enumerate(PROGRAMS):
            image = assemble(os.path.join(cpu, f"{name}.S"), os.path.join(args.build, name),
                             args.cross)
            if len(image) > SLOT:
                raise SystemExit(f"{name}: {len(image)} bytes, more than a 16 KB slot")
            print(f"slot {k}: {name} ({len(image)} bytes)")
            image = image.ljust(SLOT, b"\0")
            for i in range(0, SLOT, 4):
                out.write(f"{int.from_bytes(image[i:i + 4], 'big'):08x}\n")
    return 0


if __name__ == "__main__":
    sys.exit(main())
