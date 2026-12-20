#!/usr/bin/env python3
# Author: Kyle D. Gilsdorf
"""Run the PS1 Gate 1 CPU trace suite.

For every program: assemble it (directed .S) or generate it (random seed), run it on the
reference interpreter (ps1_mips_ref.py) and on an RTL bench, and compare the two traces.
The benches are hvl/ps1_cpu_trace_tb.sv (ps1_cpu alone, `make cpu_trace`), which takes
the BIOS image as +BIOS_HEX, and hvl/ps1_trace_tb.sv (the ps1 top level,
`make system_trace`), which loads it through the BIOS_FILE parameter: with --bios-file
the runner copies each image under that name into a per-test directory and runs the
simulator there. Directed programs must also
report status 0 (all self-checks passed) on both. Each result line counts the load-delay
hazards the program exercised (reads of a load's target in its delay slot) and the
exceptions it took.

The RTL runs first: the instruction counts at which it took interrupts are replayed into
the reference model (see ps1_mips_ref.py), which checks each was pending and enabled and
reports how many instructions it waited. An interrupt the model saw pending and enabled
that went away before the RTL took it fails the program. The RTL trace's T and Q records
give the model the cycle of each root-counter, interrupt-controller and GPU-timing-port
access and of each interrupt, so it can step the root counters to the same edges.
"""

import argparse
import collections
import concurrent.futures
import os
import shutil
import subprocess
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from ps1_cpu_random import Generator, write_hex  # noqa: E402
from ps1_mips_ref import (Cpu, CpuError, Memory, compare_traces, format_event,  # noqa: E402
                          interrupt_points, timing_records)

CROSS_FLAGS = ["-EL", "-march=r3000", "-mfp32", "-msoft-float", "-mabi=32", "-mno-abicalls",
               "-fno-pic", "-nostdlib", "-ffreestanding", "-x", "assembler-with-cpp",
               "-Wl,-Ttext=0xBFC00000", "-Wl,-e,_start", "-Wl,--build-id=none"]


# Without a cross gcc (Ubuntu 26.04 ships binutils-mips-linux-gnu but no gcc for MIPS),
# the host's C preprocessor and the cross assembler and linker build the same image
CROSS_AS_FLAGS = ["-EL", "-march=r3000", "-mfp32", "-msoft-float", "-mabi=32"]
CROSS_LD_FLAGS = ["-EL", "-Ttext=0xBFC00000", "-e", "_start", "--build-id=none"]


def assemble(source, prefix, cross):
    elf, binary = f"{prefix}.elf", f"{prefix}.bin"
    if shutil.which(f"{cross}gcc"):
        subprocess.run([f"{cross}gcc", *CROSS_FLAGS, "-o", elf, source], check=True)
    else:
        preprocessed, obj = f"{prefix}.s", f"{prefix}.o"
        subprocess.run([os.environ.get("HOST_CPP_CC", "gcc"), "-E", "-P", "-x", "assembler-with-cpp",
                        "-I", os.path.dirname(os.path.abspath(source)), "-o", preprocessed, source],
                       check=True)
        subprocess.run([f"{cross}as", *CROSS_AS_FLAGS, "-o", obj, preprocessed], check=True)
        subprocess.run([f"{cross}ld", *CROSS_LD_FLAGS, "-o", elf, obj], check=True)
    subprocess.run([f"{cross}objcopy", "-O", "binary", "-j", ".text", elf, binary], check=True)
    with open(f"{prefix}.lst", "w", encoding="ascii") as listing:
        subprocess.run([f"{cross}objdump", "-d", elf], check=True, stdout=listing)
    with open(binary, "rb") as handle:
        data = bytearray(handle.read())
    data.extend(b"\0" * (-len(data) % 4))
    write_hex(f"{prefix}.bios.hex", data)
    return f"{prefix}.bios.hex", None


def run_reference(bios_hex, ram_hex, trace_path, irq_points=(), replay=False, timing=None,
                  fpa=False, tlb=False):
    memory = Memory()
    memory.load_hex(bios_hex, "bios")
    if ram_hex:
        memory.load_hex(ram_hex, "ram")
    cpu = Cpu(memory, fpa=fpa, tlb=tlb)
    cpu.replay_interrupts = replay
    cpu.interrupt_points = set(irq_points)
    if timing is not None:
        cpu.stamps = collections.deque(timing[0])
        cpu.interrupt_cycles = dict(timing[1])
        cpu.bus.dma.records = collections.deque(timing[3])
        cpu.randoms = collections.deque(timing[4])
        cpu.bus.spu.ff_moves = collections.deque(timing[5])
    error = None
    try:
        cpu.run(2_000_000)
        if timing is not None and timing[2] is not None:
            cpu.bus.advance(timing[2] + 1)       # the SPU's frames up to the end
            cpu.events.extend(("A", left, right) for left, right in cpu.bus.spu.samples)
    except CpuError as exc:
        error = str(exc)
    with open(trace_path, "w", encoding="ascii") as handle:
        handle.write(f"# ps1_mips_ref trace: {bios_hex}\n")
        for event in cpu.events:
            handle.write(format_event(event) + "\n")
    problems = []
    if error:
        problems.append(f"reference model stopped: {error}")
    if cpu.status not in (None, 0):
        problems.append(f"program reports status {cpu.status} on the reference model")
    for steps, pc, waited in cpu.irq_missed:
        problems.append(f"an interrupt pending and enabled for {waited} instruction(s) went "
                        f"away at instruction #{steps} ({pc:08x}) without the RTL taking it")
    return cpu, problems


def run_rtl(sim, bios_hex, ram_hex, trace_path, log_path, seed, wait_max, bios_file,
            max_cycles=None):
    command = [os.path.abspath(sim), f"+TRACE={os.path.abspath(trace_path)}",
               f"+SEED={seed}", f"+WAIT_MAX={wait_max}"]
    if max_cycles:
        command.append(f"+MAX_CYCLES={max_cycles}")
    if ram_hex:
        command.append(f"+RAM_HEX={os.path.abspath(ram_hex)}")
    if bios_file:
        run_dir = os.path.splitext(trace_path)[0] + ".run"
        os.makedirs(run_dir, exist_ok=True)
        shutil.copyfile(bios_hex, os.path.join(run_dir, bios_file))
    else:
        run_dir = None
        command.append(f"+BIOS_HEX={os.path.abspath(bios_hex)}")
    result = subprocess.run(command, capture_output=True, text=True, check=False, cwd=run_dir)
    with open(log_path, "w", encoding="utf-8") as handle:
        handle.write(result.stdout)
        handle.write(result.stderr)
    problems = [line.strip() for line in result.stdout.splitlines()
                if line.startswith(("ERROR", "FAIL", "%Error"))]
    done = [line for line in result.stdout.splitlines() if line.startswith("TRACE_DONE")]
    if result.returncode != 0:
        problems.append(f"simulator exited with status {result.returncode}")
    if not done:
        problems.append("simulation did not reach the end-of-test store")
    return done[0] if done else "", problems


def run_one(test, args):
    name, kind, source = test["name"], test["kind"], test["source"]
    prefix = os.path.join(args.build, name)
    try:
        if kind in ("random", "gte", "mem"):
            generator = Generator(source, args.length, gte=kind == "gte", mem=kind == "mem")
            generator.build()
            generator.write(prefix)
            bios_hex, ram_hex = f"{prefix}.bios.hex", f"{prefix}.ram.hex"
        else:
            bios_hex, ram_hex = assemble(source, prefix, args.cross)
    except (CpuError, subprocess.CalledProcessError) as exc:
        return name, kind, False, [f"build failed: {exc}"], ""

    ref_trace, rtl_trace = f"{prefix}.ref.trace", f"{prefix}.rtl.trace"
    seed = test.get("seed", 1)
    done, rtl_problems = run_rtl(args.sim, bios_hex, ram_hex, rtl_trace, f"{prefix}.rtl.log",
                                 seed, args.wait_max, args.bios_file, args.max_cycles)
    have_rtl = os.path.exists(rtl_trace)
    irq_points = interrupt_points(rtl_trace, args.fpa) if have_rtl else []
    # Q records of R3010 traps (counts the interrupts above leave out) carry no timing
    fpa_traps = set(interrupt_points(rtl_trace)) - set(irq_points) if have_rtl else set()
    timing = timing_records(rtl_trace, fpa_traps) if have_rtl else None
    cpu, problems = run_reference(bios_hex, ram_hex, ref_trace, irq_points,
                                  replay=have_rtl, timing=timing, fpa=args.fpa,
                                  tlb=args.tlb)
    problems += rtl_problems
    if done:
        failures, _, _ = compare_traces(ref_trace, rtl_trace)
        # A register-value difference says more than the control-flow divergence that a
        # failed self-check causes after it.
        order = {"R": 0, "S": 1, "I": 2}
        problems += sorted(failures, key=lambda text: order.get(text[0], 3))
    exceptions = sum(1 for event in cpu.events if event[0] == "X")
    latency = (f" ({len(cpu.irq_latency)} interrupts, up to {max(cpu.irq_latency)} "
               "instructions late)") if cpu.irq_latency else ""
    summary = (f"{cpu.steps} instructions, {len(cpu.hazards)} load-delay hazards, "
               f"{exceptions} exceptions{latency}; {done.replace('TRACE_DONE ', '')}") if done else ""
    return name, kind, not problems, problems, summary


def parse_seeds(text):
    seeds = []
    for part in text.split(","):
        if "-" in part:
            first, last = part.split("-")
            seeds.extend(range(int(first), int(last) + 1))
        elif part:
            seeds.append(int(part))
    return seeds


def main():
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--sim", required=True, help="Verilator binary of ps1_cpu_trace_tb")
    parser.add_argument("--build", required=True, help="directory for generated files")
    parser.add_argument("--directed", nargs="*", default=[], help="directed .S programs")
    parser.add_argument("--seeds", default="", help="random seeds, e.g. 1-20,42")
    parser.add_argument("--gte-seeds", default="", help="GTE-mode random seeds")
    parser.add_argument("--mem-seeds", default="", help="memory-mode random seeds")
    parser.add_argument("--length", type=int, default=2000, help="random program length")
    parser.add_argument("--wait-max", type=int, default=3, help="maximum bus wait states")
    parser.add_argument("--cross", default="mips-linux-gnu-", help="cross toolchain prefix")
    parser.add_argument("--label", default="cpu_trace", help="name in the summary line")
    parser.add_argument("--bios-file", help="BIOS image name the bench's BIOS_FILE expects "
                        "(the simulator then runs in a per-test directory)")
    parser.add_argument("--jobs", type=int, default=4)
    parser.add_argument("--fpa", action="store_true",
                        help="the bench's core has the R3010 FPA (FPU_ENABLE = 1)")
    parser.add_argument("--tlb", action="store_true",
                        help="the bench has the R3000 TLB (TLB_ENABLE = 1): model it")
    parser.add_argument("--max-cycles", type=int, help="the bench's cycle limit "
                        "(+MAX_CYCLES; the monitor's default is 2,000,000)")
    args = parser.parse_args()
    os.makedirs(args.build, exist_ok=True)

    tests = []
    for index, source in enumerate(args.directed):
        name = os.path.splitext(os.path.basename(source))[0]
        tests.append({"name": name, "kind": "directed", "source": source, "seed": index + 1})
    for seed in parse_seeds(args.seeds):
        tests.append({"name": f"random_{seed}", "kind": "random", "source": seed, "seed": seed})
    for seed in parse_seeds(args.gte_seeds):
        tests.append({"name": f"gte_{seed}", "kind": "gte", "source": seed, "seed": seed})
    for seed in parse_seeds(args.mem_seeds):
        tests.append({"name": f"mem_{seed}", "kind": "mem", "source": seed, "seed": seed})

    with concurrent.futures.ThreadPoolExecutor(max_workers=args.jobs) as pool:
        results = list(pool.map(lambda test: run_one(test, args), tests))

    failed = 0
    for name, kind, passed, problems, summary in results:
        if passed:
            print(f"PASS  {name}: {summary}")
        else:
            failed += 1
            print(f"FAIL  {name}")
            for problem in problems[:3]:
                print("    " + problem.replace("\n", "\n    "))
    print(f"{'FAIL' if failed else 'PASS'}: {args.label}: {len(results) - failed}/{len(results)} "
          "programs match the R3000A reference model")
    sys.exit(1 if failed else 0)


if __name__ == "__main__":
    main()
