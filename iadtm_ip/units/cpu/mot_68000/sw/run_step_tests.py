#!/usr/bin/env python3
# Author: Kyle D. Gilsdorf
"""Gate 17: run the SingleStepTests/m68000 vectors through mot_68000_step_tb.

Usage: run_step_tests.py <tests_dir> <sim> <baseline> [--only REGEX] [--record]

<tests_dir> is the v1/ directory of https://github.com/SingleStepTests/m68000 (not in
this repository); <sim> is the built mot_68000_step_tb binary. Each .json.bin is
converted with step_tests.py into a work directory next to <sim> and run. <baseline>
lists, per file, how many of its tests pass; the run fails if any file passes fewer
(a regression) and reports files that pass more (update the baseline with --record).
"""
import os
import re
import subprocess
import sys

HERE = os.path.dirname(os.path.abspath(__file__))


def main():
    args = [a for a in sys.argv[1:] if not a.startswith("--")]
    if len(args) != 3:
        sys.exit(__doc__)
    tests_dir, sim, baseline = args
    only = None
    if "--only" in sys.argv:
        only = re.compile(sys.argv[sys.argv.index("--only") + 1])
    record = "--record" in sys.argv
    work = os.path.join(os.path.dirname(os.path.abspath(sim)), "step_vec")
    os.makedirs(work, exist_ok=True)

    base = {}
    if os.path.exists(baseline):
        for line in open(baseline):
            line = line.split("#")[0].split()
            if len(line) == 3:
                base[line[0]] = (int(line[1]), int(line[2]))

    results = {}
    adr_fail = [0]                        # failing tests that end in an address error
    names = sorted(f[:-len(".json.bin")] for f in os.listdir(tests_dir) if f.endswith(".json.bin"))
    for name in names:
        if only and not only.search(name):
            continue
        vec = os.path.join(work, name + ".vec")
        if not os.path.exists(vec):
            subprocess.run([sys.executable, "-I", os.path.join(HERE, "step_tests.py"),
                            os.path.join(tests_dir, name + ".json.bin"), vec],
                           check=True, stdout=subprocess.DEVNULL)
        out = subprocess.run([sim, "+VEC=" + vec, "+SHOW=0"], capture_output=True, text=True).stdout
        m = re.search(r": (\d+) run, (\d+) pass, (\d+) fail", out)
        if not m:
            print("%-14s did not finish" % name)
            results[name] = (0, 0)
            continue
        run, npass = int(m.group(1)), int(m.group(2))
        results[name] = (run, npass)
        a = re.search(r"address-error tests (\d+), of which (\d+) fail", out)
        nadr = int(a.group(2)) if a else 0
        adr_fail[0] += nadr
        note = ""
        if name in base:
            if npass < base[name][1]:
                note = "  REGRESSION (baseline %d)" % base[name][1]
            elif npass > base[name][1]:
                note = "  better than baseline %d" % base[name][1]
        adr = "  (%d address-error)" % nadr if nadr else ""
        print("%-14s %5d/%5d%s%s" % (name, npass, run, adr, note))

    total_run = sum(r for r, _ in results.values())
    total_pass = sum(p for _, p in results.values())
    print("TOTAL %d/%d (%.1f%%); of the %d failures, %d are address-error tests"
          % (total_pass, total_run, 100.0 * total_pass / max(total_run, 1),
             total_run - total_pass, adr_fail[0]))
    if record:
        base.update(results)
        with open(baseline, "w") as fh:
            fh.write("# mot_68000 Gate 17: tests passing per SingleStepTests/m68000 file\n")
            fh.write("# file  run  pass   (make step_check; --record rewrites this file)\n")
            for name in sorted(base):
                fh.write("%s %d %d\n" % (name, base[name][0], base[name][1]))
        print("baseline written: %s" % baseline)
        return
    bad = [n for n, (_, p) in results.items() if n in base and p < base[n][1]]
    missing = [n for n in results if n not in base]
    if missing:
        print("not in baseline: %s" % " ".join(missing))
    if bad:
        sys.exit("step_check: %d files regressed: %s" % (len(bad), " ".join(bad)))


if __name__ == "__main__":
    main()
