#!/usr/bin/env python3
"""Run the mot_68000 software regression (Gate 10).

Every file in tests/ is a self-checking test body. Each one runs on its own as a
directed test, and the functional test is all of them assembled into one program
and run to a single pass point -- with no wait states, with wait states, and under
bus-arbitration noise. Then the third-party MCL68 opcode test
(third_party/mcl68/README.md) runs to its pass point, with the errata in
third_party/mcl68/errata.txt applied to the image. MCL68 is about 50 million bus
states, so it runs on a Verilator build of the same program bench (about 25 s;
Icarus 11 takes about half an hour) unless --mcl68-sim icarus.

Usage
-----
    python3 run_regression.py                   # everything
    python3 run_regression.py alu shift         # these directed tests only
    python3 run_regression.py --directed-only
    python3 run_regression.py --functional-only
    python3 run_regression.py --trace alu       # print every retired instruction
    python3 run_regression.py --no-compile      # reuse out/program_tb.vvp
    python3 run_regression.py --mcl68-only      # the third-party test only
    python3 run_regression.py --mcl68-only --mcl68-sim icarus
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
import os
import re
import shutil
import subprocess
import sys
from pathlib import Path

import mkhex

SW_DIR = Path(__file__).resolve().parent
UNIT_DIR = SW_DIR.parent
OUT_DIR = SW_DIR / "out"
TESTS_DIR = SW_DIR / "tests"
# The checked-in vasm (bin/) wins; `make tools` builds one into tools/ otherwise.
VASM_CANDIDATES = [SW_DIR / "bin" / "vasmm68k_mot", SW_DIR / "tools" / "vasm" / "vasmm68k_mot"]
VASM = next((p for p in VASM_CANDIDATES if p.exists()), VASM_CANDIDATES[0])
TB = UNIT_DIR / "hvl" / "mot_68000_program_tb.sv"
SIM = OUT_DIR / "program_tb.vvp"
VL_DIR = OUT_DIR / "verilator"

# The third-party MCL68 opcode test: all 16 MB mapped (1 MB mirrored; it uses
# $F0100), no read-only window (its stack is below $400), and pass at ALL_DONE.
MCL68_DIR = SW_DIR / "third_party" / "mcl68"
MCL68_SREC = MCL68_DIR / "MC68000_test_all_opcodes.S68"
MCL68_LISTING = MCL68_DIR / "MC68000_test_all_opcodes.L68"
MCL68_ERRATA = MCL68_DIR / "errata.txt"
MCL68_PLUSARGS = ["+ROM_TOP=0", "+RAM_TOP=1000000", "+PASS_PC=F000", "+MAX_CYCLES=100000000"]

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


def find_verilator() -> str | None:
    """$VERILATOR (exported by the unit Makefile), else the repo's install, else PATH."""
    for candidate in (os.environ.get("VERILATOR"), "/NAS/tools/verilator/5.052/bin/verilator"):
        if candidate and Path(candidate).exists():
            return candidate
    return shutil.which("verilator")


def compile_verilator(design: list[Path] | None) -> Path | None:
    """The program bench as a Verilator binary (for MCL68's long run)."""
    verilator = find_verilator()
    if verilator is None:
        print("ERROR: Verilator not found (set $VERILATOR, or use --mcl68-sim icarus)")
        return None
    hdl = [str(p) for p in design] if design else sorted(str(p) for p in (UNIT_DIR / "hdl").glob("*.sv"))
    result = run([verilator, "--binary", "--timing", "-O3", "-Wno-fatal", "-Wno-lint", "-Wno-style",
                  "--top-module", "mot_68000_program_tb", "-Mdir", str(VL_DIR), "-o", "program_tb",
                  "-j", "8", *(["+define+PROGRAM_TB_NO_PEEK"] if design else []), *hdl, str(TB)])
    if result.returncode != 0:
        print("ERROR: Verilator build of the program bench failed")
        print(result.stdout + result.stderr)
        return None
    return VL_DIR / "program_tb"


def build_mcl68() -> Path | None:
    """The MCL68 image with the errata applied, each checked against its old word."""
    words = mkhex.srec_words(MCL68_SREC.read_text(encoding="ascii"))
    for line in MCL68_ERRATA.read_text(encoding="ascii").splitlines():
        if not line.strip() or line.lstrip().startswith("#"):
            continue
        address, old, new = (int(field, 16) for field in line.split()[:3])
        if words.get(address >> 1) != old:
            print(f"  [FAIL]  {'mcl68':<20s}  erratum at ${address:06X}: image holds "
                  f"${words.get(address >> 1, 0):04X}, not ${old:04X}")
            return None
        words[address >> 1] = new
    hex_image = OUT_DIR / "mcl68.hex"
    hex_image.write_text(mkhex.words_to_hex(words), encoding="ascii")
    return hex_image


def mcl68_where(address: int) -> str:
    """The label and source line of an MCL68 address, from the EASy68K listing. Listing
    lines are matched to source lines by their sequential line numbers."""
    label, expected = "?", 1
    for line in MCL68_LISTING.read_text(encoding="ascii", errors="replace").splitlines():
        match = re.match(r"^([0-9A-F]{8})[ =]", line)
        if not match:
            continue
        number = re.search(rf"\s{expected}(  |$)", line)
        if not number:
            continue
        expected += 1
        text = line[number.end():]
        head = re.match(r"^([A-Za-z_][A-Za-z0-9_]*):", text)
        if head:
            label = head.group(1)
        if int(match.group(1), 16) == address and re.match(r"^[0-9A-F]{8}  [0-9A-F]", line):
            return f"(line {expected - 1}, after {label}): {text.strip()}"
    return f"(after {label})"


def simulate(name: str, hex_image: Path, plusargs: list[str], verbose: bool,
             timeout: int = 300, sim: list[str] | None = None) -> bool:
    cmd = [*(sim or ["vvp", "-n", str(SIM)]), f"+HEX={hex_image}", f"+TEST_NAME={name}", *plusargs]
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
            if not line.startswith(("[PASS]", "[FAIL]", "VCD", "- ")):
                print(f"      {line}")
    if name.startswith("mcl68") and not passed:
        for address in re.findall(r"branch to itself at \$([0-9a-fA-F]+)|\[STUCK\] \$([0-9a-fA-F]+)", out):
            value = int(address[0] or address[1], 16)
            print(f"      ${value:06X} {mcl68_where(value)}")
    return passed


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__,
                                     formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("tests", nargs="*", help="directed tests to run (default: all)")
    parser.add_argument("--directed-only", action="store_true")
    parser.add_argument("--functional-only", action="store_true")
    parser.add_argument("--mcl68-only", action="store_true", help="the third-party MCL68 test only")
    parser.add_argument("--no-mcl68", action="store_true", help="skip the third-party MCL68 test")
    parser.add_argument("--mcl68-sim", choices=("verilator", "icarus"), default="verilator",
                        help="simulator for MCL68 (default: verilator)")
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
    if args.mcl68_only:
        args.functional_only = args.directed_only = True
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
    if (args.mcl68_only or (not args.directed_only and not args.functional_only and not args.tests)) \
            and not args.no_mcl68:
        if args.gate_level:
            print("Third-party test (MCL68): skipped at gate level (50 million bus states)")
        else:
            print(f"Third-party test (MCL68, third_party/mcl68) on {args.mcl68_sim}")
            hex_image = build_mcl68()
            if args.mcl68_sim == "verilator":
                binary = compile_verilator(args.design)
                results["mcl68"] = (hex_image is not None and binary is not None and
                                    simulate("mcl68", hex_image, MCL68_PLUSARGS + extra, args.verbose,
                                             600, [str(binary)]))
            else:
                results["mcl68"] = hex_image is not None and simulate("mcl68", hex_image,
                                                                      MCL68_PLUSARGS + extra,
                                                                      args.verbose, 3600)

    failed = [name for name, ok in results.items() if not ok]
    print(f"\n{len(results) - len(failed)}/{len(results)} passed"
          + (f"; failed: {', '.join(failed)}" if failed else ""))
    return 1 if failed else 0


if __name__ == "__main__":
    raise SystemExit(main())
