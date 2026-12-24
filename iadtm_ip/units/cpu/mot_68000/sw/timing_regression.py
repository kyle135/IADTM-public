#!/usr/bin/env python3
# Author: Kyle D. Gilsdorf
"""Measure instruction times on the program bench and compare them with the MC68000
datasheet (Gate 13). See cycle_table.py for the cases and how each is measured.

    python3 timing_regression.py                 # every case, exact match required
    python3 timing_regression.py --natural       # only report cases slower than the datasheet
    python3 timing_regression.py -k move.w       # cases whose name contains 'move.w'
    python3 timing_regression.py --no-compile    # reuse out/timing/verilator/ptb

The program bench must support +MARKS=<file> (a write to $F00010 logs the bus-state
count at the start of the write cycle).
"""

from __future__ import annotations

import argparse
import re
import subprocess
import sys
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

import cycle_table as ct
import mkhex
from run_regression import find_verilator, jobs

SW_DIR = Path(__file__).resolve().parent
UNIT_DIR = SW_DIR.parent
OUT_DIR = SW_DIR / "out" / "timing"
VASM = SW_DIR / "bin" / "vasm"
BENCH_SRC = UNIT_DIR / "hvl" / "mot_68000_program_tb.sv"
VL_DIR = OUT_DIR / "verilator"
PTB = VL_DIR / "ptb"                    # Verilator build of the program bench
PER_PROGRAM = 90           # cases per program (the code must stay below $7000)
KNOWN_FILE = SW_DIR / "timing_known.txt"


def load_known() -> dict[str, float]:
    """Documented deviations: `case name | extra clocks` per line (# starts a comment)."""
    known: dict[str, float] = {}
    if KNOWN_FILE.exists():
        for line in KNOWN_FILE.read_text().splitlines():
            line = line.split("#", 1)[0].strip()
            if line:
                name, delta = line.rsplit("|", 1)
                known[name.strip()] = float(delta)
    return known


def run(cmd: list[str], **kw) -> subprocess.CompletedProcess:
    return subprocess.run(cmd, capture_output=True, text=True, **kw)


def compile_bench() -> bool:
    OUT_DIR.mkdir(parents=True, exist_ok=True)
    verilator = find_verilator()
    if verilator is None:
        print("ERROR: Verilator not found (set $VERILATOR)")
        return False
    hdl = sorted(str(p) for p in (UNIT_DIR / "hdl").glob("*.sv"))
    r = run([verilator, "--binary", "--timing", "-O3", "-Wno-fatal", "-Wno-lint", "-Wno-style",
             "--top-module", "mot_68000_program_tb", "-Mdir", str(VL_DIR), "-o", "ptb", "-j", "8", "-MAKEFLAGS", "OPT_FAST=-O2",
             *hdl, str(BENCH_SRC)])
    if r.returncode != 0:
        print(r.stdout + r.stderr)
        return False
    return True


def render(case: ct.Case, index: int) -> list[str]:
    lines = [f"case{index}:"]
    lines += [f"        {s}".replace(".pcd", f"pcd{index}") for s in ct.SETUP_COMMON + case.setup]
    lines += [f"        bra.s   go{index}", f"pcd{index}:  dc.l    {case.pcd}", f"go{index}:"]

    def body(copy: int) -> list[str]:
        out = []
        for line in case.body:
            line = line.replace("@@", f"{index}_{copy}").replace(".pcd", f"pcd{index}")
            out.append(line if line.endswith(":") else f"        {line}")
        return out

    # The core wins back the time an instruction overran in the ones after it, and the bra.s above
    # can leave it some to win back. Let it, so that the copies measure the case alone: each EXG
    # has 2 idle clocks and leaves the registers and the condition codes as they are.
    lines += ["        dcb.w   16,$CF47              ; exg d7,d7"]
    lines += body(0) + body(1) + [f"c{index}_c:"] + body(2) + [f"c{index}_d:"] + body(3) + [f"c{index}_e:"]
    return lines


def measure_batch(name: str, cases: list[ct.Case]) -> list[int] | None:
    src = OUT_DIR / f"{name}.s"
    lines = ['        include "harness_head.inc"']
    for i, case in enumerate(cases):
        lines += render(case, i)
    lines += ['        include "harness_tail.inc"', ""]
    src.write_text("\n".join(lines), encoding="ascii")
    binary = OUT_DIR / f"{name}.bin"
    r = run([str(VASM), "-Fbin", "-m68000", "-no-opt", "-quiet", "-I", "include", "-L", str(OUT_DIR / f"{name}.lst"),
             "-o", str(binary), str(src)], cwd=SW_DIR)
    if r.returncode != 0:
        print(f"assembly of {name} failed")
        print((r.stdout + r.stderr)[:3000])
        return None
    if binary.stat().st_size > 0x6000:
        print(f"{name}: {binary.stat().st_size} bytes is too big")
        return None
    hex_image = OUT_DIR / f"{name}.hex"
    hex_image.write_text(mkhex.bin_to_hex(binary.read_bytes()), encoding="ascii")
    commits = OUT_DIR / f"{name}.commits"
    commits.write_text("")
    berrs = OUT_DIR / f"{name}.berrs"
    berrs.write_text("")
    # +ROM_TOP=0: the TRAP cases write their vector, which the bench otherwise refuses.
    r = run([str(PTB), f"+HEX={hex_image}", f"+TEST_NAME={name}", f"+COMMITS={commits}", f"+BERRS={berrs}",
             "+MAX_CYCLES=3000000", "+ROM_TOP=0", *EXTRA_PLUSARGS], timeout=600)
    result = [l for l in (r.stdout + r.stderr).splitlines() if l.startswith(("[PASS]", "[FAIL]"))]
    if not result or not result[0].startswith("[PASS]"):
        print(f"{name}: {result[0] if result else 'no result line'}")
        return None
    symbols = {}
    for line in (OUT_DIR / f"{name}.lst").read_text().splitlines():
        m = re.fullmatch(r"([0-9A-Fa-f]{8}) (c\d+_[cde])", line.strip())
        if m:
            symbols[m.group(2)] = int(m.group(1), 16)
    log = [tuple(int(x) for x in l.split()) for l in commits.read_text().splitlines() if l.strip()]
    failed = [int(x) for x in berrs.read_text().split()]
    values = []
    for i, case in enumerate(cases):
        times = {}
        for key in "cd":
            adr = symbols[f"c{i}_{key}"]
            hits = [t for t, a in log if a == adr]
            if not hits:
                print(f"{name}: case {i} never reached c{key}")
                return None
            times[key] = hits[0]
        if case.berr:                   # the copy's first failed cycle to the instruction after it
            end = next((t for t in failed if times["c"] <= t < times["d"]), None)
            if end is None:
                print(f"{name}: case {i} had no bus error")
                return None
            values.append(next(t for t, _ in log if t > end) - end)
        else:
            values.append(times["d"] - times["c"])
    return values


EXTRA_PLUSARGS: list[str] = []      # --plusarg, passed to every run


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("-k", action="append", default=[], help="only cases whose name contains this")
    parser.add_argument("--natural", action="store_true", help="a case passes if it is not slower than the datasheet")
    parser.add_argument("--no-compile", action="store_true")
    parser.add_argument("--list", action="store_true", help="list the cases and exit")
    parser.add_argument("-v", "--verbose", action="store_true", help="print every case")
    parser.add_argument("--summary", action="store_true", help="group the failures by mnemonic")
    parser.add_argument("--plusarg", action="append", default=[], metavar="+NAME=VALUE",
                        help="pass this plusarg to every run, e.g. +CE_PERIOD=7 (repeatable)")
    args = parser.parse_args()
    EXTRA_PLUSARGS.extend(args.plusarg)

    cases = ct.all_cases()
    if args.k:
        cases = [c for c in cases if any(k in c.name for k in args.k)]
    if args.list:
        for c in cases:
            print(f"{c.clocks:4d}  {c.name}")
        return 0
    if not args.no_compile and not compile_bench():
        return 1
    OUT_DIR.mkdir(parents=True, exist_ok=True)

    bad = 0
    slow = 0
    fast = 0
    total = 0
    known = load_known()
    groups: dict[str, list[tuple[float, str]]] = {}
    batches = [cases[start:start + PER_PROGRAM] for start in range(0, len(cases), PER_PROGRAM)]
    with ThreadPoolExecutor(jobs()) as pool:            # each batch is its own simulation
        measured = list(pool.map(measure_batch, [f"tm{i}" for i in range(len(batches))], batches))
    for batch, marks in zip(batches, measured):
        if marks is None:
            return 1
        for i, case in enumerate(batch):
            states = marks[i]
            clocks = states / 2
            total += 1
            ok = (clocks <= case.clocks) if args.natural or not case.exact else (clocks == case.clocks)
            if not args.natural and case.name in known:
                ok = (clocks - case.clocks == known[case.name])      # a documented deviation, exactly
            if clocks > case.clocks:
                slow += 1
            elif clocks < case.clocks:
                fast += 1
            if not ok:
                bad += 1
            if args.verbose or (not ok and not args.summary):
                print(f"  {'ok  ' if ok else 'FAIL'}  {case.name:<34s} datasheet {case.clocks:4d}  measured {clocks:6.1f}")
            if not ok:
                groups.setdefault(case.name.split(" ")[0], []).append((clocks - case.clocks, case.name))
    if args.summary:
        for key, items in sorted(groups.items()):
            worst = max(items)
            print(f"  {key:<14s} {len(items):3d} fail, worst {worst[0]:+.1f}  ({worst[1]})")
    print(f"\n{total} cases: {total - bad} ok, {slow} slower and {fast} faster than the datasheet")
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main())
