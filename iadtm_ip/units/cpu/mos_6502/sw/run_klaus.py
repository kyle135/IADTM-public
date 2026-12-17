#!/usr/bin/env python3
# Author: Kyle D. Gilsdorf
"""Run a Klaus Dormann style 6502 functional ROM against this core.

This runner converts a raw ROM binary into a sparse hex image and injects a
reset-entry trampoline at 0xFFFC:
    vector address bytes {hi, lo}

The CPU's reset sequencer (S_BRK_VEC_LO/HI/LOAD states) reads the 16-bit vector
from 0xFFFC/0xFFFD as little-endian {lo, hi} and jumps to that address.
"""

from __future__ import annotations

import argparse
import subprocess
import tempfile
from pathlib import Path

SW_DIR = Path(__file__).resolve().parent
# Verilator executable built by `make klaus_compile` (KLAUS_BIN in the Makefile).
SIM_BIN_DEFAULT = SW_DIR / "obj_dir_klaus" / "Vmos_6502_klaus_tb"


def write_sparse_hex_with_trampoline(
    rom_bin: Path,
    hex_out: Path,
    load_addr: int,
    start_pc: int,
) -> int:
    data = rom_bin.read_bytes()
    assignments: dict[int, int] = {}

    for offset, byte in enumerate(data):
        assignments[(load_addr + offset) & 0xFFFF] = byte

    # Save original IRQ/BRK vector low byte before trampoline injection.
    orig_fffe = assignments.get(0xFFFE, 0)

    # Reset-entry trampoline for current core model.
    # The core uses vector-sequencer states to read 0xFFFC/0xFFFD as a little-endian
    # 16-bit address then jumps there — write the target address bytes directly.
    assignments[0xFFFC] = start_pc & 0xFF         # low byte at 0xFFFC
    assignments[0xFFFD] = (start_pc >> 8) & 0xFF  # high byte at 0xFFFD
    # 0xFFFE is NOT overwritten; orig_fffe is still read from whatever was there

    with hex_out.open("w", encoding="ascii") as fh:
        prev_addr = None
        for addr in sorted(assignments):
            if prev_addr is None or addr != prev_addr + 1:
                fh.write(f"@{addr:04X}\n")
            fh.write(f"{assignments[addr]:02X}\n")
            prev_addr = addr

    return orig_fffe


def compile_klaus_binary(sim_bin: Path, verbose: bool) -> bool:
    cmd = ["make", "klaus_compile", f"KLAUS_BIN={sim_bin}"]
    result = subprocess.run(cmd, cwd=SW_DIR, capture_output=True, text=True)

    if result.returncode == 0:
        if verbose and result.stdout:
            print(result.stdout, end="")
        return True

    print("ERROR: klaus compile failed")
    if result.stdout:
        print(result.stdout, end="")
    if result.stderr:
        print(result.stderr, end="")
    return False


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--rom-bin", type=Path, required=True,
                        help="Path to raw Klaus ROM binary")
    parser.add_argument("--load-addr", type=lambda x: int(x, 0), default=0x0000,
                        help="Address where ROM binary is loaded (default: 0x0000)")
    parser.add_argument("--start-pc", type=lambda x: int(x, 0), default=0x0400,
                        help="Entry PC for trampoline at 0xFFFC (default: 0x0400)")
    parser.add_argument("--pass-pc", type=lambda x: int(x, 0), default=0x3469,
                        help="Known pass-loop PC (default: 0x3469)")
    parser.add_argument("--fail-pc", type=lambda x: int(x, 0),
                        help="Optional known fail-loop PC")
    parser.add_argument("--cycles", type=int, default=2_000_000,
                        help="Cycle budget (default: 2000000)")
    parser.add_argument("--loop-hold", type=int, default=64,
                        help="Consecutive pass-PC cycles needed (default: 64)")
    parser.add_argument("--sim-bin", type=Path, default=SIM_BIN_DEFAULT,
                        help="Compiled simulation binary path")
    parser.add_argument("--no-compile", action="store_true",
                        help="Skip compile; use existing sim binary")
    parser.add_argument("--dump", action="store_true",
                        help="Enable VCD dump")
    parser.add_argument("--verbose", "-v", action="store_true",
                        help="Verbose compile output")
    parser.add_argument("--timeout-sec", type=int, default=300,
                        help="Simulator timeout in seconds; <=0 disables timeout (default: 300)")
    args = parser.parse_args()

    if not args.rom_bin.exists():
        print(f"ERROR: ROM binary not found: {args.rom_bin}")
        return 1

    if not args.no_compile:
        if not compile_klaus_binary(args.sim_bin, args.verbose):
            return 1

    if not args.sim_bin.exists():
        print(f"ERROR: simulation binary not found: {args.sim_bin}")
        print("Build it with: make klaus_compile")
        return 1

    with tempfile.TemporaryDirectory(prefix="mos6502_klaus_") as tmpdir:
        hex_path = Path(tmpdir) / "klaus_test.hex"
        orig_fffe = write_sparse_hex_with_trampoline(
            rom_bin=args.rom_bin,
            hex_out=hex_path,
            load_addr=args.load_addr,
            start_pc=args.start_pc,
        )

        cmd = [
            str(args.sim_bin),
            f"+ROM_HEX={hex_path}",
            f"+PASS_PC={args.pass_pc:04X}",
            f"+CYCLES={args.cycles}",
            f"+LOOP_HOLD={args.loop_hold}",
            f"+RESTORE_FFFE={orig_fffe:02X}",
            "+TEST_NAME=klaus_functional",
        ]
        if args.fail_pc is not None:
            cmd.append(f"+FAIL_PC={args.fail_pc:04X}")
        if args.dump:
            cmd.append("+DUMP")

        timeout_sec = None if args.timeout_sec <= 0 else args.timeout_sec
        try:
            result = subprocess.run(cmd, capture_output=True, text=True, timeout=timeout_sec)
            output = result.stdout + result.stderr
            print(output, end="")
            return 0 if "[PASS]" in output else 1
        except subprocess.TimeoutExpired as exc:
            if exc.stdout:
                print(exc.stdout, end="")
            if exc.stderr:
                print(exc.stderr, end="")
            timeout_msg = args.timeout_sec if args.timeout_sec > 0 else "disabled"
            print(f"[FAIL] klaus_functional: host timeout after {timeout_msg} seconds")
            return 1


if __name__ == "__main__":
    raise SystemExit(main())
