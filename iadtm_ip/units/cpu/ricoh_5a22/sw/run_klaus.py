#!/usr/bin/env python3
# Author: Kyle D. Gilsdorf
"""Run a Klaus Dormann-style 6502/65C02 functional test ROM on the ricoh_5a22 core.

The ROM image is third-party and not stored in this repository. Fetch it from
https://github.com/Klaus2m5/6502_65C02_functional_tests (bin_files/) and pass it
with --rom-bin. The 65C816 in emulation mode runs the NMOS functional test; the
decimal-mode section is part of that image.

Example
-------
    python3 run_klaus.py --rom-bin /tmp/klaus/6502_functional_test.bin

Defaults match 6502_functional_test.bin: load at $0000, start at $0400, success
trap at $3469.
"""

from __future__ import annotations

import argparse
import os
import subprocess
import sys
import tempfile
from pathlib import Path

SW_DIR = Path(__file__).resolve().parent
TB_NAME = "ricoh_5a22_regression_tb"
OUT_DIR = Path(os.environ.get("RICOH_5A22_OUT", f"/tmp/ricoh_5a22_{TB_NAME}"))
SIM_BIN = OUT_DIR / "obj_dir" / "sim"


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--rom-bin", required=True, type=Path)
    ap.add_argument("--load-addr", type=lambda s: int(s, 0), default=0x0000)
    ap.add_argument("--start-pc", type=lambda s: int(s, 0), default=0x0400)
    ap.add_argument("--pass-pc", type=lambda s: int(s, 0), default=0x3469)
    ap.add_argument("--cycles", type=int, default=40_000_000,
                    help="cycle budget (the bench multiplies it by its CYCLE_SCALE)")
    ap.add_argument("--no-compile", action="store_true")
    args = ap.parse_args()

    if not args.no_compile:
        r = subprocess.run(["bash", str(SW_DIR / "build_tb.sh"), TB_NAME, str(OUT_DIR)],
                           capture_output=True, text=True)
        if r.returncode != 0:
            print(r.stdout + r.stderr)
            return 2

    image = bytearray(0x10000)
    data = args.rom_bin.read_bytes()
    image[args.load_addr:args.load_addr + len(data)] = data[:0x10000 - args.load_addr]
    image[0xFFFC] = args.start_pc & 0xFF
    image[0xFFFD] = args.start_pc >> 8

    with tempfile.TemporaryDirectory() as tmp:
        hex_path = Path(tmp) / "klaus.hex"
        hex_path.write_text("@0000\n" + "\n".join(f"{b:02X}" for b in image) + "\n", encoding="ascii")
        cmd = [str(SIM_BIN), f"+ROM_HEX={hex_path}", f"+PASS_PC={args.pass_pc:04X}",
               f"+CYCLES={args.cycles}", f"+TEST_NAME={args.rom_bin.name}"]
        result = subprocess.run(cmd, capture_output=True, text=True)
    out = result.stdout + result.stderr
    print(out.strip())
    return 0 if "[PASS]" in out else 1


if __name__ == "__main__":
    sys.exit(main())
