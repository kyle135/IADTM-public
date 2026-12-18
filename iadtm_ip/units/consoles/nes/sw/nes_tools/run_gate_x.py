#!/usr/bin/env python3
# Author: Kyle D. Gilsdorf
"""Run the Gate X public test ROMs (gate_x_roms.tsv) through the NES bench.

Each ROM runs as `make nes_public_rom_check` (Verilator) in its own directory
under sw/out/public/, several at a time; with --sim questa it runs as
`make nes_public_rom_questa` (Questa, 4-state) under sw/out/public_questa/
instead, against the same known-failures list. The bench judges each result by the ROM's
protocol (GATE_X in hvl/nes_fpga_rom_tb.sv). Results are compared with
gate_x_known_failures.tsv, which names the issue behind each failure that is
understood; the run fails if a ROM fails without an entry there, or passes
although it has one, so the list cannot go stale. Gate X closes when every
ROM passes and the known-failures list is empty.

nestest runs in its automation mode: a copy of the ROM with the reset vector
set to $C000, compared state by state with the whole of nestest.log, the
unofficial-opcode section included (mos_6502 executes the NMOS unofficial
opcodes).
"""
from __future__ import annotations

import argparse
import concurrent.futures
import os
import re
import subprocess
import sys
import time
from pathlib import Path

HERE = Path(__file__).resolve().parent
CONSOLE = HERE.parent.parent
REPO_ROOT = CONSOLE.parents[3]
BOARD = REPO_ROOT / "iadtm_fpga" / "altera" / "cyclone_iv" / "qmtech_ep4cgx150" / "nes"
OUT = HERE.parent / "out" / "public"   # per simulator; main() sets it from --sim
SIM_TARGETS = {"verilator": ("nes_public_rom_check", "public"),
               "questa": ("nes_public_rom_questa", "public_questa")}
TARGET = SIM_TARGETS["verilator"][0]

LOG_LINE = re.compile(
    r"^([0-9A-F]{4})\s+(?:[0-9A-F]{2} ){1,3}\s*(\*?)[A-Z]{3}.*?"
    r"A:([0-9A-F]{2}) X:([0-9A-F]{2}) Y:([0-9A-F]{2}) P:([0-9A-F]{2}) SP:([0-9A-F]{2}).*CYC:(\d+)")


def read_tsv(path: Path, columns: int) -> list[list[str]]:
    rows = []
    for line in path.read_text(encoding="utf-8").splitlines():
        if not line.strip() or line.startswith("#"):
            continue
        fields = line.split("\t")
        if len(fields) < columns:
            raise SystemExit(f"{path}: expected {columns} columns: {line!r}")
        rows.append(fields)
    return rows


def rom_name(path: str) -> str:
    stem = path[:-4] if path.endswith(".nes") else path
    return re.sub(r"[^A-Za-z0-9_.-]", "_", stem.replace("/", "__"))


def prepare_nestest(rom_dir: Path) -> tuple[Path, Path, int]:
    """Write nestest with reset vector $C000 and its expected-state file."""
    rom = (rom_dir / "other" / "nestest.nes").read_bytes()
    patched = bytearray(rom)
    prg_size = patched[4] * 0x4000
    vector = 16 + prg_size - 4          # reset vector, last PRG bytes $FFFC-$FFFD
    patched[vector:vector + 2] = bytes([0x00, 0xC0])
    OUT.mkdir(parents=True, exist_ok=True)
    rom_out = OUT / "nestest_c000.nes"
    rom_out.write_bytes(patched)
    states = []
    for line in (rom_dir / "other" / "nestest.log").read_text(encoding="ascii").splitlines():
        match = LOG_LINE.match(line)
        if not match:
            continue
        pc, a, x, y, p, sp = (int(match.group(i), 16) for i in (1, 3, 4, 5, 6, 7))
        cyc = int(match.group(8))
        states.append(f"{pc:04X}{a:02X}{x:02X}{y:02X}{p:02X}{sp:02X}{cyc:08X}")
    hex_out = OUT / "nestest_expected.hex"
    hex_out.write_text("\n".join(states) + "\n", encoding="ascii")
    return rom_out, hex_out, len(states)


def summarize(log: str) -> tuple[str, str, str]:
    verdict = "FAIL"
    if re.search(r"^PASS: public ROM", log, re.M):
        verdict = "PASS"
    reason = ""
    match = re.search(r"^GATE_X: protocol=\S+ reason=(.+?) cpu_cycles=", log, re.M)
    if match:
        reason = match.group(1)
    elif "FAIL: build of" in log:
        reason = "build failed"
    detail = ""
    match = re.search(r"^GATE_X: \$6004 text:\n(.*?)^GATE_X: zero page", log, re.M | re.S)
    text = match.group(1).strip() if match else ""
    if not text:
        match = re.search(r"^GATE_X: screen:\n(.*?)^(?:PASS|INFO:|\[|%|\*\* )", log, re.M | re.S)
        text = match.group(1).strip() if match else ""
    lines = [" ".join(line.split()) for line in text.splitlines() if line.strip()]
    detail = " / ".join(lines[-3:])
    match = re.search(r"^GATE_X: nestest (.+)$", log, re.M)
    if match:
        detail = match.group(1)
        diff = re.search(r"^GATE_X: nestest line (\d+) differs: (.+)$", log, re.M)
        if diff:
            detail = f"line {diff.group(1)}: {diff.group(2)}"
    return verdict, reason, detail


def run_one(row: list[str], rom_dir: Path, extra: dict[str, str]) -> dict[str, str]:
    path, _sha, protocol, frames, suite = row[:5]
    name = rom_name(path)
    rom = Path(extra.get("rom", rom_dir / path))
    args = extra.get("args", "")
    cmd = ["make", "-C", str(BOARD), "--no-print-directory", TARGET,
           f"NES_PUBLIC_ROM={rom}", f"NES_PUBLIC_PROTOCOL={protocol}",
           f"NES_PUBLIC_FRAMES={frames}", f"NES_PUBLIC_NAME={name}",
           f"NES_PUBLIC_ARGS={args}", f"NES_PUBLIC_CART_ARGS={row[5] if len(row) > 5 else ''}"]
    start = time.time()
    result = subprocess.run(cmd, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True,
                            errors="replace")
    log_dir = OUT / name
    log_dir.mkdir(parents=True, exist_ok=True)
    (log_dir / "run.log").write_text(result.stdout, encoding="utf-8")
    verdict, reason, detail = summarize(result.stdout)
    if result.returncode != 0 and verdict == "PASS":
        verdict = "FAIL"
    if protocol == "f8":
        match = re.search(r"^GATE_X: zero page \$F8=(\w+)", result.stdout, re.M)
        if match:
            detail = f"$F8={match.group(1)}; {detail}"
    return {"suite": suite, "path": path, "protocol": protocol, "verdict": verdict,
            "reason": reason, "detail": detail, "seconds": f"{time.time() - start:.0f}"}


def shard_rows(rows: list[list[str]], spec: str) -> list[list[str]]:
    """Part I of N of the ROMs: longest frame budget first, each to the lightest part."""
    match = re.fullmatch(r"(\d+)/(\d+)", spec)
    if not match or not 0 <= int(match[1]) < int(match[2]):
        raise SystemExit(f"--shard wants I/N with 0 <= I < N, got {spec!r}")
    part, parts = int(match[1]), int(match[2])
    loads = [0] * parts
    chosen = set()
    for row in sorted(rows, key=lambda r: (-int(r[3]), r[0])):
        k = min(range(parts), key=lambda j: (loads[j], j))
        loads[k] += int(row[3])
        if k == part:
            chosen.add(row[0])
    return [r for r in rows if r[0] in chosen]


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__,
                                     formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--manifest", type=Path, default=HERE / "gate_x_roms.tsv")
    parser.add_argument("--known", type=Path, default=HERE / "gate_x_known_failures.tsv")
    parser.add_argument("--roms", type=Path, default=HERE.parent / "test_roms")
    parser.add_argument("-j", "--jobs", type=int, default=4)
    parser.add_argument("--only", default="", help="regular expression on the ROM path")
    parser.add_argument("--shard", default="",
                        help="I/N: run part I (0-based) of N, split by frame budget (CI runs N jobs)")
    parser.add_argument("--sim", choices=sorted(SIM_TARGETS), default="verilator",
                        help="simulator (questa: Windows Questa from WSL, see the board Makefile)")
    args = parser.parse_args()
    global OUT, TARGET
    TARGET, out_name = SIM_TARGETS[args.sim]
    OUT = HERE.parent / "out" / out_name

    rows = [r for r in read_tsv(args.manifest, 5) if r[2] != "data"]
    if args.only:
        rows = [r for r in rows if re.search(args.only, r[0])]
    if args.shard:
        rows = shard_rows(rows, args.shard)
    missing = [r[0] for r in rows if not (args.roms / r[0]).is_file()]
    if missing:
        print(f"missing {len(missing)} ROMs (python3 {HERE / 'fetch_test_roms.py'}): {missing[:3]}")
        return 2
    known = {}
    if args.known.is_file():
        for fields in read_tsv(args.known, 2):
            known[fields[0]] = fields[1]

    extras: dict[str, dict[str, str]] = {}
    for row in rows:
        if row[2] == "nestest":
            rom, expected, count = prepare_nestest(args.roms)
            if args.sim == "questa":     # vsim.exe is a Windows program: give it a Windows path
                expected = subprocess.run(["wslpath", "-m", str(expected)], check=True,
                                          stdout=subprocess.PIPE, text=True).stdout.strip()
            extras[row[0]] = {"rom": str(rom), "args": f"+nestest_log={expected}"}
            print(f"nestest: {count} states from nestest.log, reset vector $C000")

    print(f"Gate X ({args.sim}): {len(rows)} ROMs, {args.jobs} at a time; logs in {OUT}")
    results = []
    with concurrent.futures.ThreadPoolExecutor(max_workers=args.jobs) as pool:
        # Longest frame budget first, so the slowest ROMs don't start last.
        futures = {pool.submit(run_one, row, args.roms, extras.get(row[0], {})): row
                   for row in sorted(rows, key=lambda r: -int(r[3]))}
        for future in concurrent.futures.as_completed(futures):
            res = future.result()
            issue = known.get(res["path"], "")
            if res["verdict"] == "PASS":
                res["status"] = "PASS" if not issue else f"PASS, listed as known ({issue})"
            else:
                res["status"] = f"known ({issue})" if issue else "FAIL"
            results.append(res)
            print(f"{res['verdict']:4} {res['seconds']:>5}s {res['path']}: {res['reason']}; {res['detail']}",
                  flush=True)

    order = {row[0]: i for i, row in enumerate(rows)}
    results.sort(key=lambda r: order[r["path"]])
    OUT.mkdir(parents=True, exist_ok=True)
    with open(OUT / "gate_x_results.tsv", "w", encoding="utf-8") as table:
        table.write("suite\tpath\tprotocol\tverdict\tstatus\treason\tdetail\tseconds\n")
        for r in results:
            table.write("\t".join(r[k] for k in ("suite", "path", "protocol", "verdict", "status",
                                                 "reason", "detail", "seconds")) + "\n")
    passed = sum(r["verdict"] == "PASS" for r in results)
    unexpected = [r for r in results if r["status"] == "FAIL" or r["status"].startswith("PASS, listed")]
    known_failing = sum(r["status"].startswith("known") for r in results)
    print(f"Gate X: {passed}/{len(results)} pass, {known_failing} known failures, "
          f"{len(unexpected)} unexpected; table in {OUT / 'gate_x_results.tsv'}")
    for r in unexpected:
        print(f"  UNEXPECTED {r['status']}: {r['path']}")
    return 1 if unexpected else 0


if __name__ == "__main__":
    sys.exit(main())
