#!/usr/bin/env python3
# Author: Kyle D. Gilsdorf
"""Gate 17: run the SingleStepTests/m68000 vectors through mot_68000_step_tb.

Usage: run_step_tests.py <tests_dir> <sim> <baseline> [--only REGEX] [--record] [--max N]

<tests_dir> is the v1/ directory of https://github.com/SingleStepTests/m68000 (not in
this repository); <sim> is the built mot_68000_step_tb binary. Each .json.bin is
converted with step_tests.py into a work directory next to <sim> and run. <baseline>
lists, per file, how many of its tests pass; the run fails if any file passes fewer
(a regression) and reports files that pass more (update the baseline with --record).
Its fourth column is how many tests also make the 68000's bus cycles in the 68000's order
(Gate 14), checked the same way. Files run in parallel, STEP_JOBS at a time (default: the
processors less two). --max N runs only each file's first N tests, prints the files with a
failure and checks no baseline: a quick look while working, not the check.
"""
import os
import re
import subprocess
import sys
from concurrent.futures import ThreadPoolExecutor

HERE = os.path.dirname(os.path.abspath(__file__))


def main():
    argv = sys.argv[1:]
    limit = None
    if "--max" in argv:
        at = argv.index("--max")
        limit = int(argv[at + 1])
        del argv[at:at + 2]
    only = None
    if "--only" in argv:
        at = argv.index("--only")
        only = re.compile(argv[at + 1])
        del argv[at:at + 2]
    args = [a for a in argv if not a.startswith("--")]
    if len(args) != 3:
        sys.exit(__doc__)
    tests_dir, sim, baseline = args
    record = "--record" in sys.argv
    work = os.path.join(os.path.dirname(os.path.abspath(sim)), "step_vec")
    os.makedirs(work, exist_ok=True)

    base = {}
    if os.path.exists(baseline):
        for line in open(baseline):
            line = line.split("#")[0].split()
            if len(line) in (3, 4):
                base[line[0]] = (int(line[1]), int(line[2]), int(line[3]) if len(line) == 4 else 0)

    results = {}
    adr_fail = 0                          # failing tests that end in an address error
    conv = os.path.join(HERE, "step_tests.py")

    def run_file(name):
        vec = os.path.join(work, name + ".vec")
        if not os.path.exists(vec) or os.path.getmtime(vec) < os.path.getmtime(conv):
            subprocess.run([sys.executable, "-I", conv,
                            os.path.join(tests_dir, name + ".json.bin"), vec],
                           check=True, stdout=subprocess.DEVNULL)
        cmd = [sim, "+VEC=" + vec, "+SHOW=0"] + (["+MAX=%d" % limit] if limit else [])
        return subprocess.run(cmd, capture_output=True, text=True).stdout

    names = sorted(f[:-len(".json.bin")] for f in os.listdir(tests_dir) if f.endswith(".json.bin"))
    names = [n for n in names if not only or only.search(n)]
    jobs = int(os.environ.get("STEP_JOBS") or max(1, (os.cpu_count() or 1) - 2))
    with ThreadPoolExecutor(jobs) as pool:
        outs = pool.map(run_file, names)
        for name, out in zip(names, outs):
            m = re.search(r": (\d+) run, (\d+) pass, (\d+) fail", out)
            bus = re.search(r"bus order: (\d+) of", out)
            if not m or not bus:
                print("%-14s did not finish" % name)
                results[name] = (0, 0, 0)
                continue
            run, npass, nbus = int(m.group(1)), int(m.group(2)), int(bus.group(1))
            results[name] = (run, npass, nbus)
            a = re.search(r"address-error tests (\d+), of which (\d+) fail", out)
            nadr = int(a.group(2)) if a else 0
            adr_fail += nadr
            note = ""
            if limit and npass == run and nbus == run:
                continue
            if name in base and not limit:
                for what, got, want in (("", npass, base[name][1]), ("bus order ", nbus, base[name][2])):
                    if got < want:
                        note += "  %sREGRESSION (baseline %d)" % (what, want)
                    elif got > want:
                        note += "  %sbetter than baseline %d" % (what, want)
            adr = "  (%d address-error)" % nadr if nadr else ""
            print("%-14s %5d/%5d  bus %5d%s%s" % (name, npass, run, nbus, adr, note), flush=True)

    total_run = sum(r for r, _, _ in results.values())
    total_pass = sum(p for _, p, _ in results.values())
    print("TOTAL %d/%d (%.1f%%); of the %d failures, %d are address-error tests"
          % (total_pass, total_run, 100.0 * total_pass / max(total_run, 1),
             total_run - total_pass, adr_fail))
    total_bus = sum(b for _, _, b in results.values())
    print("BUS ORDER %d/%d (%.1f%%)" % (total_bus, total_run, 100.0 * total_bus / max(total_run, 1)))
    if limit:
        return
    if record:
        base.update(results)
        with open(baseline, "w") as fh:
            fh.write("# mot_68000 Gate 17: tests passing per SingleStepTests/m68000 file\n")
            fh.write("# file  run  pass  bus order   (make step_check; --record rewrites this file)\n")
            for name in sorted(base):
                fh.write("%s %d %d %d\n" % ((name,) + base[name]))
        print("baseline written: %s" % baseline)
        return
    bad = [n for n, (_, p, b) in results.items()
           if n in base and (p < base[n][1] or b < base[n][2])]
    missing = [n for n in results if n not in base]
    if missing:
        print("not in baseline: %s" % " ".join(missing))
    if bad:
        sys.exit("step_check: %d files regressed: %s" % (len(bad), " ".join(bad)))


if __name__ == "__main__":
    main()
