#!/usr/bin/env python3
# Author: Kyle D. Gilsdorf
"""Run the Saturn Gate 1 SH-2 trace suite.

For every program: assemble it (directed .S, with sh-elf GCC) or generate it (random
seed, sh2_random.py), run it on the RTL bench (hvl/ss_sh2_trace_tb.sv) and then on the
reference interpreter (sh2_ref.py, replaying the interrupts the RTL took), and compare
the two traces with sh2_ref.py's compare.

Directed programs report a status: the last longword they store to STATUS (0x000FFFFC)
must be 0 (every self-check passed); a program that never stores it fails. A directed
program can ask for bench plusargs (interrupt pins) with a comment line
    /* trace-args: +IRL_AT=40 +IRL_LVL=9 +IRL_VEC=70 */
and is run on the SH-1 build (--sim-sh1) and the reference's --sh1 when its name
starts with "sh1_".

With --timing the bench's memory answers in the cycle it is asked (+ZERO_WAIT), and
each instruction's execution states (the clocks between EX ends) must also match
sh2_timing.py's model of the manual's pipeline. A directed program passes the model
options with a comment line such as
    /* timing-args: --ext-vector */
A program whose timing the model does not cover (on-chip module access times and
cache misses, Saturn Gate 13) says so with
    /* timing: skip <reason> */
and --timing leaves it out, printing the reason.

--ce-gap N runs the bench with 0 to N idle clocks after each clock enable, as a fabric
clock faster than the SH-2's would (Saturn Gate 2 step 5); the traces must not change.

--cache-seeds runs random programs that purge and enable the SH-2's cache first
(Saturn Gate 2); they are trace-only, since misses are not in the timing model.
"""

import argparse
import concurrent.futures
import os
import re
import subprocess
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
from sh2_random import generate  # noqa: E402

STATUS = 0x000FFFFC
REF = os.path.join(HERE, "sh2_ref.py")
TIMING = os.path.join(HERE, "sh2_timing.py")
CROSS_FLAGS = ["-m2", "-nostdlib", "-ffreestanding", "-x", "assembler-with-cpp",
               "-Wl,-Ttext=0", "-Wl,-e,_start", "-Wl,--build-id=none"]


def write_hex(path, data):
    data = bytes(data) + b"\0" * (-len(data) % 4)
    with open(path, "w", encoding="ascii") as f:
        for i in range(0, len(data), 4):
            f.write(f"{int.from_bytes(data[i:i + 4], 'big'):08x}\n")


def assemble(source, prefix, cross):
    elf, binary = f"{prefix}.elf", f"{prefix}.bin"
    subprocess.run([f"{cross}gcc", *CROSS_FLAGS, "-I", os.path.dirname(source),
                    "-o", elf, source], check=True)
    subprocess.run([f"{cross}objcopy", "-O", "binary", "-j", ".text", elf, binary], check=True)
    with open(f"{prefix}.lst", "w", encoding="ascii") as listing:
        subprocess.run([f"{cross}objdump", "-d", elf], check=True, stdout=listing)
    with open(binary, "rb") as f:
        return f.read()


def trace_args(source, key="trace-args"):
    args = []
    with open(source, encoding="ascii") as f:
        for line in f:
            m = re.search(key + r":\s*(.*?)\s*\*/", line)
            if m:
                args += m.group(1).split()
    return args


def timing_skip(source):
    """The reason a directed program gives for leaving the timing check, or None."""
    with open(source, encoding="ascii") as f:
        for line in f:
            m = re.search(r"timing:\s*skip\b\s*(.*?)\s*\*/", line)
            if m:
                return m.group(1) or "no reason given"
    return None


def status_of(trace):
    status = None
    with open(trace, encoding="ascii") as f:
        for line in f:
            fields = line.split()
            if fields and fields[0] == "S" and int(fields[1], 16) == STATUS:
                status = int(fields[3], 16)
    return status


def run_one(job, args):
    name, image, sh1, extra, model_extra, directed = job
    prefix = os.path.join(args.build, name)
    bin_path, hex_path = f"{prefix}.img", f"{prefix}.hex"
    rtl, ref = f"{prefix}.rtl.trace", f"{prefix}.ref.trace"
    with open(bin_path, "wb") as f:
        f.write(image)
    write_hex(hex_path, image)
    sim = args.sim_sh1 if sh1 else args.sim
    seed = int(re.sub(r"\D", "", name) or 1) + 1
    cmd = [sim, f"+IMAGE_HEX={hex_path}", f"+TRACE={rtl}", f"+SEED={seed}",
           f"+WAIT_MAX={args.wait_max}", f"+CE_GAP={args.ce_gap}", *extra]
    rtl_timing, ref_timing = f"{prefix}.rtl.timing", f"{prefix}.ref.timing"
    if args.timing:
        cmd += ["+ZERO_WAIT", f"+TIMING={rtl_timing}"]
    r = subprocess.run(cmd, capture_output=True, text=True)
    log = r.stdout + r.stderr
    if r.returncode != 0 or "SLEEP after" not in log:
        return name, False, "RTL: " + log.strip().splitlines()[-1] if log.strip() else "RTL failed"
    insns = re.search(r"(\d+) instructions", log).group(1)
    ref_cmd = [sys.executable, REF, "run", "--image", bin_path, "--trace", ref,
               "--rtl-trace", rtl]
    if sh1:
        ref_cmd.append("--sh1")
    elif args.dshift:
        ref_cmd.append("--dshift")
    for arg in extra:                       # the bench's NMI pin goes low and stays low
        if arg == "+NO_DMAC":               # for the model alone; the RTL is built so
            ref_cmd.append("--no-dmac")
        elif arg.startswith("+NMI_AT="):
            ref_cmd += ["--nmi-pin", f"{int(arg.split('=', 1)[1])}:0"]
        elif arg == "+NMI_LOW":             # low from reset: a manual reset
            ref_cmd += ["--nmi-pin", "0:0"]
        elif m := re.match(r"\+DREQ([01])_(FALL|RISE)_AT=(\d+)$", arg):
            level = 0 if m.group(2) == "FALL" else 1
            ref_cmd += ["--dreq-pin", f"{m.group(1)}:{m.group(3)}:{level}"]
    r = subprocess.run(ref_cmd, capture_output=True, text=True)
    if r.returncode != 0:
        note = "reference: " + (r.stdout + r.stderr).strip()
        status = status_of(rtl) if directed else 0
        if status:                          # the RTL failed a self-check first
            note += f" (RTL self-check status {hex(status)})"
        return name, False, note
    r = subprocess.run([sys.executable, REF, "compare", "--ref", ref, "--rtl", rtl],
                       capture_output=True, text=True)
    if r.returncode != 0:
        return name, False, r.stdout.strip()
    with open(ref, encoding="ascii") as f:
        excs = sum(1 for line in f if line.startswith("X"))
    note = f"{insns} instructions, {excs} exceptions"
    fills = re.search(r"(\d+) line fills", log)
    if fills and int(fills.group(1)):
        note += f", {fills.group(1)} line fills"
    if args.timing:
        model_cmd = [sys.executable, TIMING, "model", "--ref", ref, "--out", ref_timing]
        if sh1:
            model_cmd.append("--sh1")
        model_cmd += model_extra
        r = subprocess.run(model_cmd, capture_output=True, text=True)
        if r.returncode != 0:
            return name, False, "timing model: " + (r.stdout + r.stderr).strip()
        r = subprocess.run([sys.executable, TIMING, "compare", "--ref", ref_timing,
                            "--rtl", rtl_timing], capture_output=True, text=True)
        last = r.stdout.strip().splitlines()
        if r.returncode != 0:
            return name, False, "timing: " + "; ".join(last[:3] + last[-1:])
        note += ", " + last[-1].split("(", 1)[1].rstrip(")")
    if directed:
        status = status_of(rtl)
        if status != 0:
            return name, False, f"self-check status {status if status is None else hex(status)}"
        note += ", status 0"
    return name, True, note


def seeds(text):
    out = []
    for part in text.split(","):
        if "-" in part:
            a, b = part.split("-")
            out += range(int(a), int(b) + 1)
        elif part:
            out.append(int(part))
    return out


def main():
    p = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    p.add_argument("--sim", required=True, help="the SH-2 bench binary")
    p.add_argument("--sim-sh1", help="the SH-1 bench binary (-GSH1=1)")
    p.add_argument("--build", required=True, help="work directory")
    p.add_argument("--cross", default="sh-elf-")
    p.add_argument("--directed", nargs="*", default=[])
    p.add_argument("--image", nargs="*", default=[],
                   help="prebuilt flat images (NAME.bin, loaded at 0), run as directed "
                        "programs (a status is required)")
    p.add_argument("--seeds", default="", help="random seeds, e.g. 1-20")
    p.add_argument("--sh1-seeds", default="", help="random seeds on the SH-1 build")
    p.add_argument("--cache-seeds", default="",
                   help="random seeds with the cache on (not with --timing: misses "
                        "are Gate 13's)")
    p.add_argument("--length", type=int, default=2000)
    p.add_argument("--wait-max", type=int, default=2)
    p.add_argument("--timing", action="store_true",
                   help="zero-wait memory; check each instruction's states against "
                        "sh2_timing.py's model of the manual's pipeline")
    p.add_argument("--ce-gap", type=int, default=0,
                   help="0 to N idle clocks after each i_ce (a faster fabric clock); "
                        "the bench's memory and pins move only on i_ce")
    p.add_argument("--dshift", action="store_true",
                   help="hit_sh2 is built with DSHIFT = 1: SHAD and SHLD, in the random programs too")
    p.add_argument("--jobs", type=int, default=os.cpu_count() or 4)
    args = p.parse_args()
    if args.timing and args.ce_gap:
        p.error("--timing counts clocks, so it can't be used with --ce-gap")
    os.makedirs(args.build, exist_ok=True)

    jobs = []
    skipped = 0
    for source in args.directed:
        name = os.path.splitext(os.path.basename(source))[0]
        reason = timing_skip(source) if args.timing else None
        if reason:
            print(f"SKIP {name}: {reason}")
            skipped += 1
            continue
        image = assemble(source, os.path.join(args.build, name), args.cross)
        jobs.append((name, image, name.startswith("sh1_"), trace_args(source),
                     trace_args(source, "timing-args"), True))
    for path in args.image:
        name = os.path.splitext(os.path.basename(path))[0]
        with open(path, "rb") as f:
            jobs.append((name, f.read(), False, [], [], True))
    for s in seeds(args.seeds):
        jobs.append((f"random{s}", generate(s, args.length, dshift=args.dshift), False, [], [], False))
    for s in seeds(args.cache_seeds):
        jobs.append((f"cache_random{s}", generate(s, args.length, cache=True, dshift=args.dshift), False, [],
                     [], False))
    for s in seeds(args.sh1_seeds):
        jobs.append((f"sh1_random{s}", generate(s, args.length, sh1=True), True, [], [],
                     False))
    if args.timing and args.cache_seeds:
        p.error("--cache-seeds: cache misses are not in the timing model")
    if any(j[2] for j in jobs) and not args.sim_sh1:
        p.error("SH-1 programs need --sim-sh1")

    failed = 0
    with concurrent.futures.ThreadPoolExecutor(args.jobs) as pool:
        for name, ok, note in pool.map(lambda j: run_one(j, args), jobs):
            print(f"{'PASS' if ok else 'FAIL'} {name}: {note}")
            failed += not ok
    print(f"run_sh2_trace: {len(jobs) - failed}/{len(jobs)} pass"
          + (f", {skipped} skipped" if skipped else ""))
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
