#!/usr/bin/env python3
# Author: Kyle D. Gilsdorf
"""Run the ricoh_5a22 emulation-mode instruction regression.

Usage
-----
    python3 run_regression.py                 # build the bench, run every test
    python3 run_regression.py lda_imm bra     # run named tests only
    python3 run_regression.py --verbose       # print simulator output
    python3 run_regression.py --no-compile    # reuse the last built bench
    python3 run_regression.py --list          # list test names

Requires Verilator. The bench is built by build_tb.sh into /tmp.
"""

from __future__ import annotations

import argparse
import os
import subprocess
import sys
import tempfile
from pathlib import Path

SW_DIR = Path(__file__).resolve().parent
sys.path.insert(0, str(SW_DIR))
from ricoh_test_defs import ARGS, BANKS, TESTS, MemBlock  # noqa: E402

TB_NAME = "ricoh_5a22_regression_tb"
OUT_DIR = Path(os.environ.get("RICOH_5A22_OUT", f"/tmp/ricoh_5a22_{TB_NAME}"))
SIM_BIN = OUT_DIR / "obj_dir" / "sim"

LEGACY_ENTRY = 0xFFFC
RELOCATED_ENTRY = 0x8000
RESET_VECTOR = 0xFFFC
BRK_VECTOR = 0xFFFE


def write_hex(path: Path, blocks: list[MemBlock]) -> None:
    """Write a sparse $readmemh image; code at 0xFFFC moves to 0x8000 behind a reset vector."""
    cells: dict[int, int] = {}
    for block in blocks:
        base = block.start & 0xFFFFFF
        dest = RELOCATED_ENTRY if base == LEGACY_ENTRY else base
        for off, byte in enumerate(block.data):
            cells[(dest + off) & 0xFFFFFF] = byte
    cells[RESET_VECTOR] = RELOCATED_ENTRY & 0xFF
    cells[RESET_VECTOR + 1] = RELOCATED_ENTRY >> 8
    with path.open("w", encoding="ascii") as fh:
        prev = None
        for addr in sorted(cells):
            if prev is None or addr != prev + 1:
                fh.write(f"@{addr:06X}\n")
            fh.write(f"{cells[addr]:02X}\n")
            prev = addr


def build() -> bool:
    result = subprocess.run(["bash", str(SW_DIR / "build_tb.sh"), TB_NAME, str(OUT_DIR)],
                            capture_output=True, text=True)
    if result.returncode != 0:
        print(result.stdout + result.stderr)
        return False
    return True


def run_test(test, verbose: bool, trace: bool = False) -> bool:
    with tempfile.TemporaryDirectory() as tmp:
        hex_path = Path(tmp) / "rom.hex"
        write_hex(hex_path, test.blocks)
        cmd = [str(SIM_BIN), f"+ROM_HEX={hex_path}", f"+CHECK_ADDR={test.check_addr:06X}",
               f"+CHECK_VAL={test.check_val:02X}", f"+CYCLES={test.cycle_budget}",
               f"+BANKS={BANKS.get(test.name, 1)}", f"+TEST_NAME={test.name}"]
        cmd += ARGS.get(test.name, [])
        if trace:
            cmd.append("+TRACE")
        try:
            result = subprocess.run(cmd, capture_output=True, text=True, timeout=120)
        except subprocess.TimeoutExpired:
            print(f"  [TIMEOUT] {test.name}")
            return False
    out = result.stdout + result.stderr
    passed = "[PASS]" in out
    if verbose or not passed:
        for line in out.splitlines():
            print(f"    {line}")
    return passed


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("names", nargs="*", help="test names (default: all)")
    ap.add_argument("--verbose", action="store_true")
    ap.add_argument("--trace", action="store_true", help="print a bus-cycle trace (implies --verbose)")
    ap.add_argument("--no-compile", action="store_true")
    ap.add_argument("--list", action="store_true")
    args = ap.parse_args()

    if args.list:
        for t in TESTS:
            print(f"{t.name:28s} {t.description}")
        return 0

    selected = [t for t in TESTS if not args.names or t.name in args.names]
    unknown = set(args.names) - {t.name for t in TESTS}
    if unknown:
        print(f"unknown test(s): {', '.join(sorted(unknown))}")
        return 2

    if not args.no_compile and not build():
        return 2

    failed = []
    for t in selected:
        ok = run_test(t, args.verbose or args.trace, args.trace)
        print(f"  {'PASS' if ok else 'FAIL'}  {t.name}")
        if not ok:
            failed.append(t.name)

    print(f"\n{len(selected) - len(failed)}/{len(selected)} passed")
    if failed:
        print("failed: " + ", ".join(failed))
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
