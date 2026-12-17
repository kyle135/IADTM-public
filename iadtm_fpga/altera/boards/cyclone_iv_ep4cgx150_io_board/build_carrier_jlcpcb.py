#!/usr/bin/env python3
# Author: Kyle D. Gilsdorf
"""Write JLCPCB assembly files from the release BOM and placement exports.

JLCPCB assembles every part except the test points, on both sides: the SMD power parts
(U1, C1, C3, C4) and module sockets (CN3-CN8) on top, and the through-hole core-board
headers CN1/CN2 on the bottom, which needs JLCPCB's Standard PCBA service. The test
points TP1-TP3 are left unfitted; their plated holes take a meter probe.

Placement is each part's centre, the middle of its pads' outer extent, as JLCPCB expects; KiCad's
position export gives the footprint origin, which for pin headers and sockets is pin 1.
Coordinates follow KiCad's position export (millimetres, Y up, so Y is negative).

The BOM carries the manufacturer part number as the comment and leaves the LCSC part
number empty; JLCPCB's matcher finds the part from it, and the match is confirmed on
the order page.

Usage: build_carrier_jlcpcb.py <board .kicad_pcb> <assembly dir> <output dir>
Needs KiCad's pcbnew module.
"""
import csv
import sys
from pathlib import Path

import pcbnew

# LCSC part numbers checked for JLCPCB stock on 2026-11-18. The rest are matched on the
# order page from the manufacturer part number.
LCSC = {"U1": "C6186", "C1": "C138687", "C3": "C12891", "C4": "C12891"}

ASSEMBLED = ("C1", "C3", "C4", "U1",
             "CN1", "CN2", "CN3", "CN4", "CN5", "CN6", "CN7", "CN8")


def centre(board, ref):
    footprint = board.FindFootprintByReference(ref)
    if footprint is None:
        raise SystemExit(f"{ref} is not on the board")
    pads = list(footprint.Pads())
    if not pads:
        position = footprint.GetPosition()
        return pcbnew.ToMM(position.x), -pcbnew.ToMM(position.y)
    # Middle of the pads' outer extent: right for headers and for parts whose pads differ
    # in size (a SOT-223 tab would pull a plain pad average off the body centre).
    box = pads[0].GetBoundingBox()
    for item in pads[1:]:
        box.Merge(item.GetBoundingBox())
    centre_xy = box.GetCenter()
    return pcbnew.ToMM(centre_xy.x), -pcbnew.ToMM(centre_xy.y)


def main(board_path: Path, assembly_dir: Path, out_dir: Path) -> None:
    board = pcbnew.LoadBoard(str(board_path))
    out_dir.mkdir(parents=True, exist_ok=True)

    with open(assembly_dir / "bom.csv", newline="") as handle:
        bom = list(csv.DictReader(handle))
    with open(assembly_dir / "positions.csv", newline="") as handle:
        positions = {row["Ref"]: row for row in csv.DictReader(handle)}

    bom_rows = []
    hand_rows = []
    for row in bom:
        refs = [ref.strip() for ref in row["Refs"].split(",")]
        fitted = [ref for ref in refs if ref in ASSEMBLED]
        if fitted:
            footprint = row["Footprint"].split(":")[-1]
            lcsc = sorted({LCSC.get(ref, "") for ref in fitted})
            bom_rows.append([row["MPN"], ",".join(fitted), footprint, ";".join(p for p in lcsc if p)])
        others = [ref for ref in refs if ref not in ASSEMBLED]
        if others:
            hand_rows.append([",".join(others), row["Manufacturer"], row["MPN"], row["Value"]])

    missing = [ref for ref in ASSEMBLED if ref not in positions]
    if missing:
        raise SystemExit(f"no placement for {', '.join(missing)}")

    with open(out_dir / "bom_jlcpcb.csv", "w", newline="") as handle:
        writer = csv.writer(handle)
        writer.writerow(["Comment", "Designator", "Footprint", "JLCPCB Part #"])
        writer.writerows(bom_rows)

    with open(out_dir / "cpl_jlcpcb.csv", "w", newline="") as handle:
        writer = csv.writer(handle)
        writer.writerow(["Designator", "Mid X", "Mid Y", "Layer", "Rotation"])
        for ref in ASSEMBLED:
            row = positions[ref]
            x, y = centre(board, ref)
            writer.writerow([ref, f"{x:.4f}mm", f"{y:.4f}mm",
                             row["Side"].capitalize(), f"{float(row['Rot']):.1f}"])

    with open(out_dir / "not_fitted.csv", "w", newline="") as handle:
        writer = csv.writer(handle)
        writer.writerow(["Refs", "Manufacturer", "MPN", "Value"])
        writer.writerows(hand_rows)

    print(f"JLCPCB files written to {out_dir}: {len(ASSEMBLED)} assembled parts, "
          f"{sum(len(r[0].split(',')) for r in hand_rows)} not fitted")


if __name__ == "__main__":
    if len(sys.argv) != 4:
        raise SystemExit(__doc__)
    main(Path(sys.argv[1]), Path(sys.argv[2]), Path(sys.argv[3]))
