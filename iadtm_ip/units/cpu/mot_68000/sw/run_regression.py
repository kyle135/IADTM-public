#!/usr/bin/env python3
# Author: Kyle D. Gilsdorf
"""Run the mot_68000 software regression (Gate 10).

Every file in tests/ is a self-checking test body. Each one runs on its own as a
directed test, and the functional test is all of them assembled into one program
and run to a single pass point -- with no wait states, with wait states, and under
bus-arbitration noise. Then the third-party MCL68 opcode test
(third_party/mcl68/README.md) runs to its pass point, with the errata in
third_party/mcl68/errata.txt applied to the image (about 50 million bus states,
about 25 s). Everything runs on one Verilator build of the program bench, except
--gate-level, which simulates a synthesized netlist on Icarus.

Usage
-----
    python3 run_regression.py                   # everything
    python3 run_regression.py alu shift         # these directed tests only
    python3 run_regression.py --directed-only
    python3 run_regression.py --functional-only
    python3 run_regression.py --trace alu       # print every retired instruction
    python3 run_regression.py --no-compile      # reuse the last build
    python3 run_regression.py --mcl68-only      # the third-party test only
    python3 run_regression.py --design ../syn/out/mot_68000_sv2v.v      # another design
    python3 run_regression.py --gate-level smoke \
        --design ../syn/out/mot_68000_osu018.v /usr/share/qflow/tech/osu018/osu018_stdcells.v

--design simulates the given files instead of hdl/*.sv -- a converted or synthesized
mot_68000 (Gate 11) -- with the bench's peeks into the RTL hierarchy compiled out.
--gate-level also honours the cells' specify delays (so flops have a clock-to-Q
delay and zero-delay races can't happen) and slows i_clk to a 40 ns period. That is
the one run left on Icarus (iverilog -gspecify): Verilator ignores specify timing.
--sdf simulates a placed and routed Xilinx netlist in Questa with the delays and timing
checks of that SDF file and the vendor's models (--models, ISE's simprims directory), at
the period it was constrained to (30 ns). A setup, hold or pulse-width violation
fails the run. Questa comes from $VLOG and $VSIM (the unit Makefile sets them).
"""

from __future__ import annotations

import argparse
import os
import re
import shutil
import subprocess
import sys
import tempfile
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

import mkhex

SW_DIR = Path(__file__).resolve().parent
UNIT_DIR = SW_DIR.parent
OUT_DIR = SW_DIR / "out"
TESTS_DIR = SW_DIR / "tests"
# bin/vasm builds vasm into tools/ on first use (`make tools`) and runs it.
VASM_CANDIDATES = [SW_DIR / "bin" / "vasm", SW_DIR / "tools" / "vasm" / "vasmm68k_mot"]
VASM = next((p for p in VASM_CANDIDATES if p.exists()), VASM_CANDIDATES[0])
TB = UNIT_DIR / "hvl" / "mot_68000_program_tb.sv"
SIM = OUT_DIR / "program_tb_gate.vvp"          # Icarus build, --gate-level only
VL_DIR = OUT_DIR / "verilator"                  # Verilator build, everything else
SIM_CMD: list[str] = []                         # how simulate() runs the bench
SDF_DIR = OUT_DIR / "questa_sdf"                # Questa logs, --sdf only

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
    """Build the program bench: a gate-level netlist on Icarus (it honours the cells'
    specify delays), anything else on Verilator."""
    OUT_DIR.mkdir(exist_ok=True)
    if not gate_level:
        return compile_verilator(design) is not None
    hdl = [str(p) for p in design]
    result = run(["iverilog", "-g2012", "-DPROGRAM_TB_NO_PEEK", "-gspecify",
                  "-s", "mot_68000_program_tb", "-o", str(SIM), *hdl, str(TB)])
    if result.returncode != 0:
        print("ERROR: program bench compile failed")
        print(result.stdout + result.stderr)
        return False
    return True


def win(path: Path | str) -> str:
    """A path as Questa takes it: Windows' form when the tools are Windows programs."""
    if not os.environ.get("VSIM", "").endswith(".exe"):
        return str(path)
    return run(["wslpath", "-m", str(path)]).stdout.strip()


def questa_work(corner: str) -> tempfile.TemporaryDirectory:
    """A place for the Questa library (3 GB), removed afterwards. Under WSL that is the Windows
    disk: Questa reads the library again at every restart, 15 s there and 3 minutes from here."""
    parent = None
    if os.environ.get("VSIM", "").endswith(".exe"):
        temp = run(["cmd.exe", "/c", "echo %TEMP%"], cwd="/mnt/c", stdin=subprocess.DEVNULL).stdout.strip()
        parent = run(["wslpath", "-u", temp]).stdout.strip()
    return tempfile.TemporaryDirectory(prefix=f"mot_68000_{corner}_", dir=parent, ignore_cleanup_errors=True)


def compile_questa(design: list[Path], models: Path, sdf: Path, corner: str, work: Path) -> bool:
    """The program bench around a Xilinx netlist and the vendor's timing models."""
    vlog = os.environ.get("VLOG")
    if not vlog or not os.environ.get("VSIM"):
        print("ERROR: --sdf needs Questa ($VLOG and $VSIM; run it through the unit Makefile)")
        return False
    common = ["-quiet", "-work", "work", "-suppress", "7061"]
    for cmd in ([vlog.replace("vlog", "vlib"), "work"],
                [vlog, *common, "-y", win(models), "+libext+.v", win(models.parent / "glbl.v"),
                 *[win(p.resolve()) for p in design]],
                [vlog, *common, "-sv", "+define+PROGRAM_TB_NO_PEEK", win(TB)],
                [vlog.replace("vlog", "vopt"), *common, f"-sdf{corner}",
                 f"/mot_68000_program_tb/dut={win(sdf.resolve())}",
                 "mot_68000_program_tb", "glbl", "-o", "bench"]):
        result = run(cmd, cwd=work, stdin=subprocess.DEVNULL)
        if result.returncode != 0:
            print("ERROR: Questa compile of the netlist bench failed")
            print((result.stdout + result.stderr)[-4000:])
            return False
    return True


def simulate_sdf(images: dict[str, Path], plusargs: list[str], work: Path, corner: str,
                 timeout: int) -> dict[str, bool]:
    """Run every image in one Questa session. Loading the netlist with its delays takes minutes and
    a program seconds, so the session restarts (time 0, everything uninitialised) on the next image."""
    script = ["onerror {quit -f -code 3}", "onbreak {resume}"]
    for i, (name, image) in enumerate(images.items()):
        shutil.copy(image, work / f"{name}.hex")
        script += [f"file copy -force {name}.hex program.hex", *(["restart -f"] if i else []),
                   f"echo @@ {name}", "run -all"]
    (work / "run.do").write_text("\n".join([*script, "echo @@ end", "quit -f", ""]), encoding="ascii")
    cmd = [os.environ["VSIM"], "-c", "-work", "work", "-t", "ps", "-quiet", "-l", "run.log",
           "-onfinish", "stop", "bench", "+HEX=program.hex", "+TEST_NAME=program", *plusargs,
           "-do", "run.do"]
    try:
        result = run(cmd, cwd=work, stdin=subprocess.DEVNULL, timeout=timeout)
        output = result.stdout + result.stderr
    except subprocess.TimeoutExpired:
        print("  simulator timeout")
        output = (work / "run.log").read_text(errors="replace")
    SDF_DIR.mkdir(exist_ok=True)
    (SDF_DIR / f"{corner}.log").write_text(output, encoding="utf-8")
    lines = [re.sub(r"^# ", "", line) for line in output.splitlines()]
    starts = [i for i, line in enumerate(lines) if line.startswith("@@ ")]
    load = lines[:starts[0]] if starts else lines
    load_errors = [line for line in load if re.search(r"vsim-SDF-\d+|\*\* Error", line)]
    if load_errors or not any("SDF Backannotation Successfully Completed" in line for line in load):
        print("  the netlist did not load with its delays")
        print("\n".join(f"      {line}" for line in (load_errors or load[-15:])[:15]))
        return dict.fromkeys(images, False)
    results = dict.fromkeys(images, False)
    for start, end in zip(starts, starts[1:] + [len(lines)]):
        name, body = lines[start][3:].strip(), lines[start + 1:end]
        if name not in images:
            continue
        verdict = [line for line in body if line.startswith(("[PASS]", "[FAIL]"))]
        bad = [line for line in body
               if re.search(r"\$(setup|hold|setuphold|recovery|recrem|removal|width|period)\b", line)]
        errors = [line for line in body if "** Error" in line and line not in bad]
        results[name] = len(verdict) == 1 and verdict[0].startswith("[PASS]") and not bad and not errors
        summary = verdict[0].split(" ", 2)[-1] if verdict else "no result line"
        print(f"  [{'PASS' if results[name] else 'FAIL'}]  {name:<20s}  {summary}; {len(bad)} timing violations")
        if not results[name]:
            for line in (errors + bad + body[-5:])[:15]:
                print(f"      {line}")
    for name in images.keys() - {lines[i][3:].strip() for i in starts}:
        print(f"  [FAIL]  {name:<20s}  not run")
    sys.stdout.flush()
    return results


def assemble(name: str, bodies: list[str], tag: str = "") -> Path | None:
    """Wrap test bodies in the harness, assemble, and convert to a hex image."""
    name += f"_{tag}" if tag else ""          # runs at once keep their files apart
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
    """The program bench as a Verilator binary."""
    verilator = find_verilator()
    if verilator is None:
        print("ERROR: Verilator not found (set $VERILATOR)")
        return None
    hdl = [str(p) for p in design] if design else sorted(str(p) for p in (UNIT_DIR / "hdl").glob("*.sv"))
    result = run([verilator, "--binary", "--timing", "-O3", "-Wno-fatal", "-Wno-lint", "-Wno-style",
                  "--top-module", "mot_68000_program_tb", "-Mdir", str(VL_DIR), "-o", "program_tb",
                  "-MAKEFLAGS", "OPT_FAST=-O2",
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


def jobs() -> int:
    """How many programs to run at once: $SW_JOBS, or the processors less two."""
    return int(os.environ.get("SW_JOBS") or max(1, (os.cpu_count() or 1) - 2))


def simulate(name: str, hex_image: Path, plusargs: list[str], verbose: bool,
             timeout: int = 300, sim: list[str] | None = None) -> bool:
    cmd = [*(sim or SIM_CMD), f"+HEX={hex_image}", f"+TEST_NAME={name}", *plusargs]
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
    # Programs run at the same time: print each one's report in one piece.
    report = [f"  [{'PASS' if passed else 'FAIL'}]  {name:<20s}  {summary.split(' ', 2)[-1]}"]
    if verbose or not passed:
        for line in out.splitlines():
            if not line.startswith(("[PASS]", "[FAIL]", "VCD", "- ")):
                report.append(f"      {line}")
    if name.startswith("mcl68") and not passed:
        for address in re.findall(r"branch to itself at \$([0-9a-fA-F]+)|\[STUCK\] \$([0-9a-fA-F]+)", out):
            value = int(address[0] or address[1], 16)
            report.append(f"      ${value:06X} {mcl68_where(value)}")
    print("\n".join(report), flush=True)
    return passed


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__,
                                     formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("tests", nargs="*", help="directed tests to run (default: all)")
    parser.add_argument("--directed-only", action="store_true")
    parser.add_argument("--functional-only", action="store_true")
    parser.add_argument("--mcl68-only", action="store_true", help="the third-party MCL68 test only")
    parser.add_argument("--no-mcl68", action="store_true", help="skip the third-party MCL68 test")
    parser.add_argument("--no-compile", action="store_true")
    parser.add_argument("--trace", action="store_true", help="print every retired instruction")
    parser.add_argument("--plusarg", action="append", default=[], metavar="+NAME=VALUE",
                        help="pass this plusarg to every run, e.g. +CE_PERIOD=7 (repeatable)")
    parser.add_argument("--verbose", "-v", action="store_true")
    parser.add_argument("--vasm", type=Path, help="assembler to use (default: bin/, then tools/)")
    parser.add_argument("--design", type=Path, nargs="+",
                        help="simulate these files instead of hdl/*.sv (see above)")
    parser.add_argument("--gate-level", action="store_true",
                        help="with --design: specify delays and a 40 ns i_clk")
    parser.add_argument("--sdf", type=Path, help="with --design: this SDF's delays, in Questa")
    parser.add_argument("--models", type=Path, help="with --sdf: the vendor's model directory")
    parser.add_argument("--corner", choices=["max", "min"], default="max", help="with --sdf: which delays")
    args = parser.parse_args()
    if args.sdf and not (args.design and args.models):
        parser.error("--sdf needs --design and --models")
    if args.gate_level and not args.design:
        parser.error("--gate-level needs --design")

    global VL_DIR, SIM_CMD
    if args.design:
        VL_DIR = OUT_DIR / "verilator_design"       # keep the hdl/ build intact
    SIM_CMD = ["vvp", "-n", str(SIM)] if args.gate_level else [str(VL_DIR / "program_tb")]

    global VASM
    if args.vasm:
        VASM = args.vasm.resolve()
    if not VASM.exists():
        print(f"ERROR: {VASM} not found -- run `make tools` in {SW_DIR}")
        return 1
    if args.sdf:
        sdf_tmp = questa_work(args.corner)         # removed when the run ends
        sdf_work = Path(sdf_tmp.name)
    if (args.sdf or not args.no_compile) and not (
            compile_questa(args.design, args.models, args.sdf, args.corner, sdf_work) if args.sdf
            else compile_bench(args.design, args.gate_level)):
        return 1

    bodies = sorted(p.stem for p in TESTS_DIR.glob("*.s"))
    selected = [b for b in bodies if not args.tests or b in args.tests]
    if args.tests and len(selected) != len(args.tests):
        print(f"ERROR: unknown test(s): {sorted(set(args.tests) - set(bodies))}")
        return 1
    extra = (["+TRACE"] if args.trace else []) + args.plusarg
    if args.gate_level:
        extra.append("+CLK_HALF=20")
    timeout = 7200 if args.gate_level else 300

    results: dict[str, bool] = {}
    if args.sdf:
        images = {body: assemble(body, [body], args.corner) for body in selected}
        if not args.tests:
            images["functional"] = assemble("functional", bodies, args.corner)
        print(f"{len(images)} programs, {args.corner} delays, 30 ns clock")
        results = dict.fromkeys(images, False)
        results |= simulate_sdf({k: v for k, v in images.items() if v},
                                extra + ["+CLK_HALF=15", "+RST_MID"], sdf_work, args.corner, 7200)
        args.functional_only = args.directed_only = True
        args.no_mcl68 = True
    if args.mcl68_only:
        args.functional_only = args.directed_only = True
    # Every program is its own simulation: assemble them, then run them side by side, the
    # longest (MCL68) started first.
    runs: list[tuple[str, Path | None, list[str], int]] = []
    if (args.mcl68_only or (not args.directed_only and not args.functional_only and not args.tests)) \
            and not args.no_mcl68:
        if args.gate_level:
            print("Third-party test (MCL68): skipped at gate level (50 million bus states)")
        else:
            runs.append(("mcl68", build_mcl68(), MCL68_PLUSARGS + extra, 3600))
    if not args.directed_only and not args.tests:
        hex_image = assemble("functional", bodies)
        runs += [(name, hex_image, plusargs + extra, timeout) for name, plusargs in FUNCTIONAL_RUNS]
    if not args.functional_only:
        runs += [(body, assemble(body, [body]), extra, timeout) for body in selected]
    if runs:
        print(f"{len(runs)} programs, {jobs()} at a time: the directed tests, the functional test (all "
              f"{len(bodies)} in one program) and the third-party MCL68 test, less any left out")
        with ThreadPoolExecutor(jobs()) as pool:
            done = {name: pool.submit(simulate, name, hex_image, plusargs, args.verbose, limit)
                    for name, hex_image, plusargs, limit in runs if hex_image is not None}
            results |= {name: name in done and done[name].result() for name, *_ in runs}

    failed = [name for name, ok in results.items() if not ok]
    print(f"\n{len(results) - len(failed)}/{len(results)} passed"
          + (f"; failed: {', '.join(failed)}" if failed else ""))
    return 1 if failed else 0


if __name__ == "__main__":
    raise SystemExit(main())
