#!/usr/bin/env python3
# Author: Kyle D. Gilsdorf
"""Check the pins used in this board folder against qmtech_xc7k325t_master.xdc.

    python3 pin_check.py <board folder>

Every active PACKAGE_PIN in the other XDCs, here and in the console folders below, must be a
ball the master file lists, with the same I/O standard, and used once in that file; a trailing
"# J11 pin 3"-style comment must name the ball's own place. The DDR3 pins in mig/ddr3_mig.prj
must be exactly the master's, name for name.
"""
import re
import sys
from pathlib import Path

PIN = re.compile(r"PACKAGE_PIN\s+(\w+)(?:\s+IOSTANDARD\s+(\w+))?[^\]]*\[get_ports\s*\{?\s*([^\s}]+)"
                 r"[^#]*(?:#\s*(.*))?")
PLACE = re.compile(r"\b(J1[123] pin \d+|JP5 pin \d+|D[237]|SW[23]|Y1)\b")


def main() -> int:
    root = Path(sys.argv[1])
    master_file = root / "qmtech_xc7k325t_master.xdc"
    errors = []
    master = {}                                 # ball: (I/O standard, port, place)
    for line in master_file.read_text().splitlines():
        m = PIN.search(line)
        if not m:
            continue
        if not line.startswith("#"):
            errors.append(f"{master_file.name}: an active line: {line}")
        ball, std, port, comment = m.groups()
        if ball in master:
            errors.append(f"{master_file.name}: {ball} twice")
        place = PLACE.search(comment or "")
        master[ball] = (std, port, place.group(1) if place else None)

    used = 0
    for xdc in sorted(root.rglob("*.xdc")):
        if xdc == master_file or "build" in xdc.relative_to(root).parts:
            continue
        seen = {}
        for number, line in enumerate(xdc.read_text().splitlines(), 1):
            m = PIN.search(line)
            if not m or line.lstrip().startswith("#"):
                continue
            ball, std, port, comment = m.groups()
            where = f"{xdc.relative_to(root)}:{number}: {port}"
            used += 1
            if ball not in master:
                errors.append(f"{where}: {ball} is not on the board's list")
                continue
            if ball in seen:
                errors.append(f"{where}: {ball} already used by {seen[ball]}")
            seen[ball] = port
            if std != master[ball][0]:
                errors.append(f"{where}: {ball} is {std}, the master has {master[ball][0]}")
            place = PLACE.search(comment or "")
            if place and place.group(1) != master[ball][2]:
                errors.append(f"{where}: {ball} is {master[ball][2]}, not {place.group(1)}")

    prj = (root / "mig" / "ddr3_mig.prj").read_text()
    prj_pins = {name: ball for ball, name in
                re.findall(r'PADName="(\w+)"[^>]*name="(ddr3_[^"]+)"', prj)}
    ddr_pins = {port: ball for ball, (_, port, _) in master.items() if port.startswith("ddr3_")}
    for name in sorted(set(prj_pins) | set(ddr_pins)):
        if prj_pins.get(name) != ddr_pins.get(name):
            errors.append(f"ddr3_mig.prj: {name} is {prj_pins.get(name)}, "
                          f"the master has {ddr_pins.get(name)}")

    for error in errors:
        print("[FAIL]", error)
    print(f"{'FAIL' if errors else 'PASS'}: pin_check, {used} pins in the XDCs and "
          f"{len(prj_pins)} in ddr3_mig.prj against {len(master)} on the master list")
    return 1 if errors else 0


if __name__ == "__main__":
    sys.exit(main())
