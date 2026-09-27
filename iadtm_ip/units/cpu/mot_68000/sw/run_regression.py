#!/usr/bin/env python3
"""Run the mot_68000 software regression (Gate 10).

Every file in tests/ is a self-checking test body. Each one runs on its own as a
directed test, and the functional test is all of them assembled into one program
and run to a single pass point -- with no wait states, with wait states, and under
bus-arbitration noise.

Usage
-----
    python3 run_regression.py                   # everything
    python3 run_regression.py alu shift         # these directed tests only
    python3 run_regression.py --directed-only
    python3 run_regression.py --functional-only
    python3 run_regression.py --trace alu       # print every retired instruction
    python3 run_regression.py --no-compile      # reuse out/program_tb.vvp
    python3 run_regression.py --design ../syn/out/mot_68000_sv2v.v      # another design
    python3 run_regression.py --gate-level smoke \
        --design ../syn/out/mot_68000_osu018.v /usr/share/qflow/tech/osu018/osu018_stdcells.v

--design simulates the given files instead of hdl/*.sv -- a converted or synthesized
mot_68000 (Gate 11) -- with the bench's peeks into the RTL hierarchy compiled out.
--gate-level also honours the cells' specify delays (so flops have a clock-to-Q
delay and zero-delay races can't happen) and slows i_clk to a 40 ns period.
"""

from __future__ import annotations

import argparse
import subprocess
import sys
from pathlib import Path

SW_DIR = Path(__file__).resolve().parent
UNIT_DIR = SW_DIR.parent
OUT_DIR = SW_DIR / "out"
TESTS_DIR = SW_DIR / "tests"
# The checked-in vasm (bin/) wins; `make tools` builds one into tools/ otherwise.
VASM_CANDIDATES = [SW_DIR / "bin" / "vasmm68k_mot", SW_DIR / "tools" / "vasm" / "vasmm68k_mot"]
VASM = next((p for p in VASM_CANDIDATES if p.exists()), VASM_CANDIDATES[0])
TB = UNIT_DIR / "hvl" / "mot_68000_program_tb.sv"
SIM = OUT_DIR / "program_tb.vvp"

# Functional-test variants: name suffix, extra plusargs.
FUNCTIONAL_RUNS = [
    ("functional", []),
    ("functional_waits", ["+WAITS=2"]),
    ("functional_arb", ["+ARB=300"]),
]


def run(cmd: list[str], **kwargs) -> subprocess.CompletedProcess:
    return subprocess.run(cmd, capture_output=True, text=True, **kwargs)


def compile_bench(design: list[Path] | None, gate_level: bool) -> bool:
    OUT_DIR.mkdir(exist_ok=True)
    if design:
        hdl = [str(p) for p in design]
        flags = ["-DPROGRAM_TB_NO_PEEK"] + (["-gspecify"] if gate_level else [])
    else:
        hdl = sorted(str(p) for p in (UNIT_DIR / "hdl").glob("*.sv"))
        flags = []
    result = run(["iverilog", "-g2012", *flags, "-s", "mot_68000_program_tb", "-o", str(SIM),
                  *hdl, str(TB)])
    if result.returncode != 0:
        print("ERROR: program bench compile failed")
        print(result.stdout + result.stderr)
        return False
    return True


def assemble(name: str, bodies: list[str]) -> Path | None:
    """Wrap test bodies in the harness, assemble, and convert to a hex image."""
    wrapper = OUT_DIR / f"{name}.s"
    lines = ['        include "harness_head.inc"']
    lines += [f'        include "tests/{body}.s"' for body in bodies]
    lines += ['        include "harness_tail.inc"', ""]
    wrapper.write_text("\n".join(lines), encoding="ascii")
    binary = OUT_DIR / f"{name}.bin"
    result = run([str(VASM), "-Fbin", "-m68000", "-no-opt", "-quiet",
                  "-I", "include", "-L", str(OUT_DIR / f"{name}.lst"),
                  "-o", str(binary), str(wrapper)], cwd=SW_DIR)
    if result.returncode != 0:
        print(f"  [FAIL]  {name:<20s}  assembly failed")
        print(result.stdout + result.stderr)
        return None
    hex_image = OUT_DIR / f"{name}.hex"
    result = run([sys.executable, str(SW_DIR / "mkhex.py"), str(binary), str(hex_image)])
    if result.returncode != 0:
        print(result.stdout + result.stderr)
        return None
    return hex_image


def simulate(name: str, hex_image: Path, plusargs: list[str], verbose: bool,
             timeout: int = 300) -> bool:
    cmd = ["vvp", "-n", str(SIM), f"+HEX={hex_image}", f"+TEST_NAME={name}", *plusargs]
    try:
        result = run(cmd, timeout=timeout)
    except subprocess.TimeoutExpired:
        # The bench's own cycle budget ends a runaway program long before this, so a
        # timeout means simulated time stopped advancing (a zero-delay loop).
        print(f"  [FAIL]  {name:<20s}  simulator timeout (probably a zero-delay loop)")
        return False
    out = result.stdout + result.stderr
    verdict = [line for line in out.splitlines() if line.startswith(("[PASS]", "[FAIL]"))]
    passed = result.returncode == 0 and bool(verdict) and verdict[0].startswith("[PASS]")
    summary = verdict[0] if verdict else "no result line"
    print(f"  [{'PASS' if passed else 'FAIL'}]  {name:<20s}  {summary.split(' ', 2)[-1]}")
    if verbose or not passed:
        for line in out.splitlines():
            if not line.startswith(("[PASS]", "[FAIL]", "VCD")):
                print(f"      {line}")
    return passed


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__,
                                     formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("tests", nargs="*", help="directed tests to run (default: all)")
    parser.add_argument("--directed-only", action="store_true")
    parser.add_argument("--functional-only", action="store_true")
    parser.add_argument("--no-compile", action="store_true")
    parser.add_argument("--trace", action="store_true", help="print every retired instruction")
    parser.add_argument("--verbose", "-v", action="store_true")
    parser.add_argument("--vasm", type=Path, help="assembler to use (default: bin/, then tools/)")
    parser.add_argument("--design", type=Path, nargs="+",
                        help="simulate these files instead of hdl/*.sv (see above)")
    parser.add_argument("--gate-level", action="store_true",
                        help="with --design: specify delays and a 40 ns i_clk")
    args = parser.parse_args()
    if args.gate_level and not args.design:
        parser.error("--gate-level needs --design")

    global SIM
    if args.design:
        SIM = OUT_DIR / ("program_tb_gate.vvp" if args.gate_level else "program_tb_design.vvp")

    global VASM
    if args.vasm:
        VASM = args.vasm.resolve()
    if not VASM.exists():
        print(f"ERROR: {VASM} not found -- run `make tools` in {SW_DIR}")
        return 1
    if not args.no_compile and not compile_bench(args.design, args.gate_level):
        return 1

    bodies = sorted(p.stem for p in TESTS_DIR.glob("*.s"))
    selected = [b for b in bodies if not args.tests or b in args.tests]
    if args.tests and len(selected) != len(args.tests):
        print(f"ERROR: unknown test(s): {sorted(set(args.tests) - set(bodies))}")
        return 1
    extra = ["+TRACE"] if args.trace else []
    if args.gate_level:
        extra.append("+CLK_HALF=20")
    timeout = 7200 if args.gate_level else 300

    results: dict[str, bool] = {}
    if not args.functional_only:
        print(f"Directed tests ({len(selected)})")
        for body in selected:
            hex_image = assemble(body, [body])
            results[body] = hex_image is not None and simulate(body, hex_image, extra, args.verbose,
                                                               timeout)
    if not args.directed_only and not args.tests:
        print(f"Functional test ({len(bodies)} test bodies in one program)")
        hex_image = assemble("functional", bodies)
        for name, plusargs in FUNCTIONAL_RUNS:
            results[name] = hex_image is not None and simulate(name, hex_image, plusargs + extra,
                                                               args.verbose, timeout)

    failed = [name for name, ok in results.items() if not ok]
    print(f"\n{len(results) - len(failed)}/{len(results)} passed"
          + (f"; failed: {', '.join(failed)}" if failed else ""))
    return 1 if failed else 0


if __name__ == "__main__":
    raise SystemExit(main())
