#!/usr/bin/env python3
# Author: Kyle D. Gilsdorf
"""Run the MOS 6502 instruction-level regression suite.

Usage
-----
    python3 run_regression.py                  # compile + run all tests
    python3 run_regression.py lda_imm jmp_abs  # run named tests only
    python3 run_regression.py --verbose        # print all sim output
    python3 run_regression.py --dump           # enable VCD dumps
    python3 run_regression.py --no-compile     # skip compile step

By default this script runs `make regression_compile` in the `sw` directory
before executing tests.
"""

from __future__ import annotations

import argparse
import subprocess
import sys
import tempfile
from pathlib import Path

sys.path.insert(0, str(Path(__file__).parent))
from test_defs import TESTS, MemBlock

# ---------------------------------------------------------------------------
# Paths
# ---------------------------------------------------------------------------
SW_DIR = Path(__file__).resolve().parent
# Verilator executable built by `make regression_compile` (REG_BIN in the Makefile).
SIM_BIN = SW_DIR / "obj_dir_regression" / "Vmos_6502_regression_tb"


# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------

def write_hex(path: Path, blocks: list[MemBlock], reset_vector: int = 0xFFFC,
              brk_vector: int = 0xFFFE) -> None:
    """Write a sparse $readmemh-compatible hex file from a list of MemBlocks.

    Each block is written as an @ADDR header followed by one byte per line.
    Bytes that cross 0xFFFF are placed at the wrapped address (0x0000+).

    Legacy test definitions place code at 0xFFFC.  The CPU now uses a vector-read
    reset: it reads the 16-bit little-endian address at 0xFFFC/0xFFFD and jumps
    there.  To bridge the old and new models, code placed at 0xFFFC is relocated
    to 0x8000, and the reset vector at 0xFFFC/0xFFFD is set to point there.
    All other blocks are placed as-is.
    """
    LEGACY_ENTRY   = 0xFFFC
    RELOCATED_ENTRY = 0x8000
    RESET_VEC_LO   = reset_vector & 0xFFFF
    RESET_VEC_HI   = (reset_vector + 1) & 0xFFFF
    LEGACY_BRK_VEC = 0xFFFE

    assignments: dict[int, int] = {}
    entry_addr = RELOCATED_ENTRY  # default relocation

    for block in blocks:
        base = block.start & 0xFFFF
        if base == LEGACY_ENTRY:
            dest = RELOCATED_ENTRY
        elif base == LEGACY_BRK_VEC:
            dest = brk_vector & 0xFFFF
        else:
            dest = base
        if base == LEGACY_ENTRY:
            entry_addr = RELOCATED_ENTRY
        for offset, byte in enumerate(block.data):
            addr = (dest + offset) & 0xFFFF
            assignments[addr] = byte

    # Inject reset vector (little-endian) pointing to the entry
    assignments[RESET_VEC_LO] = entry_addr & 0xFF
    assignments[RESET_VEC_HI] = (entry_addr >> 8) & 0xFF

    # Emit in a single contiguous run; use @ADDR markers only where needed
    with path.open("w", encoding="ascii") as fh:
        prev_addr = None
        for addr in sorted(assignments):
            if prev_addr is None or addr != prev_addr + 1:
                fh.write(f"@{addr:04X}\n")
            fh.write(f"{assignments[addr]:02X}\n")
            prev_addr = addr


def run_test(test, sim_bin: Path, hex_path: Path,
             verbose: bool, dump: bool, trace: bool, reset_vector: int,
             brk_vector: int) -> bool:
    """Build the ROM, invoke the simulation, return True on PASS."""
    hex_path.parent.mkdir(parents=True, exist_ok=True)
    write_hex(hex_path, test.blocks, reset_vector, brk_vector)

    cmd = [
        str(sim_bin),
        f"+ROM_HEX={hex_path}",
        f"+CHECK_ADDR={test.check_addr:04X}",
        f"+CHECK_VAL={test.check_val:02X}",
        f"+CYCLES={test.cycle_budget}",
        f"+TEST_NAME={test.name}",
    ]
    if dump:
        cmd.append("+DUMP")
    if trace:
        cmd.append("+TRACE")

    try:
        result = subprocess.run(
            cmd, capture_output=True, text=True, timeout=60
        )
    except subprocess.TimeoutExpired:
        print(f"  [TIMEOUT] {test.name}")
        return False

    combined = result.stdout + result.stderr
    passed = "[PASS]" in combined

    if verbose or not passed:
        for line in combined.splitlines():
            print(f"    {line}")

    return passed


def compile_regression_binary(sw_dir: Path, verbose: bool) -> bool:
    """Compile regression simulation binary via Makefile target."""
    cmd = ["make", "regression_compile"]
    result = subprocess.run(cmd, cwd=sw_dir, capture_output=True, text=True)
    if result.returncode == 0:
        if verbose and result.stdout:
            print(result.stdout, end="")
        return True

    print("ERROR: regression compile failed")
    if result.stdout:
        print(result.stdout, end="")
    if result.stderr:
        print(result.stderr, end="")
    return False


# ---------------------------------------------------------------------------
# Main
# ---------------------------------------------------------------------------

def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__,
                                     formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("tests", nargs="*",
                        help="Test names to run (default: all)")
    parser.add_argument("--exclude", action="append", default=[], metavar="NAME",
                        help="Test name to exclude (may be repeated)")
    parser.add_argument("--official-only", action="store_true",
                        help="Skip the NMOS unofficial-opcode cases (for cores that lack them)")
    parser.add_argument("--reset-vector", type=lambda value: int(value, 0),
                        default=0xFFFC, metavar="ADDR",
                        help="Little-endian reset-vector address (default: 0xFFFC)")
    parser.add_argument("--brk-vector", type=lambda value: int(value, 0),
                        default=0xFFFE, metavar="ADDR",
                        help="Little-endian BRK-vector address (default: 0xFFFE)")
    parser.add_argument("--sim-bin", type=Path, default=SIM_BIN,
                        metavar="PATH", help="Pre-compiled simulation binary")
    parser.add_argument("--verbose", "-v", action="store_true",
                        help="Print all simulator output")
    parser.add_argument("--dump", action="store_true",
                        help="Enable VCD dump per test")
    parser.add_argument("--trace", action="store_true",
                        help="Print the CPU cycle trace")
    parser.add_argument("--no-compile", action="store_true",
                        help="Skip make regression_compile step")
    args = parser.parse_args()

    if not args.no_compile:
        if not compile_regression_binary(SW_DIR, args.verbose):
            return 1

    if not args.sim_bin.exists():
        print(f"ERROR: simulation binary not found: {args.sim_bin}")
        print("Build it with:  make regression_compile")
        return 1

    selected = [t for t in TESTS
                if (not args.tests or t.name in args.tests)
                and t.name not in args.exclude
                and not (args.official_only and t.unofficial)]
    if not selected:
        print(f"ERROR: no tests matched {args.tests}")
        return 1

    print(f"Running {len(selected)} test(s)\n")

    results: dict[str, bool] = {}
    with tempfile.TemporaryDirectory(prefix="mos6502_reg_") as tmpdir:
        for test in selected:
            hex_path = Path(tmpdir) / f"{test.name}.hex"
            passed = run_test(test, args.sim_bin, hex_path,
                              args.verbose, args.dump, args.trace, args.reset_vector,
                              args.brk_vector)
            results[test.name] = passed
            label = "PASS" if passed else "FAIL"
            print(f"  [{label:4s}]  {test.name:<22s}  {test.description}")

    n_pass = sum(results.values())
    n_fail = len(results) - n_pass
    print(f"\n{'='*60}")
    print(f"  {n_pass}/{len(results)} passed"
          + (f"   ({n_fail} failed)" if n_fail else ""))
    print(f"{'='*60}")
    return 0 if n_fail == 0 else 1


if __name__ == "__main__":
    raise SystemExit(main())
