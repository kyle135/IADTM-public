#!/usr/bin/env python3
"""Render a colorized placement map from LibreLane DEF + LEF.

This is a post-processing visualization step only. It does not modify
the implementation flow outputs.
"""

from __future__ import annotations

import argparse
import json
import re
from pathlib import Path

from PIL import Image, ImageDraw


def parse_args() -> argparse.Namespace:
    p = argparse.ArgumentParser(description="Render a colorized placement image from DEF.")
    p.add_argument("--design-dir", type=Path, required=True, help="Design directory (contains config.json).")
    p.add_argument("--run-tag", type=str, required=True, help="LibreLane run tag under runs/.")
    p.add_argument("--output", type=Path, default=None, help="Output PNG path.")
    return p.parse_args()


def find_def_path(run_dir: Path) -> Path:
    candidates = sorted(run_dir.glob("2-*/mos_6502.def"))
    if not candidates:
        raise FileNotFoundError(f"No placement DEF found under {run_dir}")

    preferred = [p for p in candidates if "gpl-lowutl" in str(p.parent.name)]
    return preferred[0] if preferred else candidates[0]


def parse_macro_sizes(lef_path: Path) -> dict[str, tuple[float, float]]:
    macro_size: dict[str, tuple[float, float]] = {}
    current_macro: str | None = None

    with lef_path.open("r", encoding="utf-8", errors="ignore") as f:
        for raw in f:
            line = raw.strip()
            m = re.match(r"^MACRO\s+(\S+)$", line)
            if m:
                current_macro = m.group(1)
                continue

            if current_macro is None:
                continue

            s = re.match(r"^SIZE\s+([0-9eE+\-.]+)\s+BY\s+([0-9eE+\-.]+)\s*;$", line)
            if s:
                macro_size[current_macro] = (float(s.group(1)), float(s.group(2)))
                continue

            if line == f"END {current_macro}":
                current_macro = None

    return macro_size


def parse_def(
    def_path: Path,
) -> tuple[
    int,
    tuple[int, int, int, int],
    list[tuple[str, str, int, int, str]],
    list[tuple[str, list[str]]],
]:
    units: int | None = None
    die: tuple[int, int, int, int] | None = None
    components: list[tuple[str, str, int, int, str]] = []
    nets: list[tuple[str, list[str]]] = []

    in_components = False
    in_nets = False
    stmt = ""

    with def_path.open("r", encoding="utf-8", errors="ignore") as f:
        for raw in f:
            line = raw.strip()

            if units is None:
                um = re.match(r"^UNITS\s+DISTANCE\s+MICRONS\s+(\d+)\s*;$", line)
                if um:
                    units = int(um.group(1))

            if die is None:
                dm = re.match(
                    r"^DIEAREA\s+\(\s*(-?\d+)\s+(-?\d+)\s*\)\s+\(\s*(-?\d+)\s+(-?\d+)\s*\)\s*;$",
                    line,
                )
                if dm:
                    die = tuple(map(int, dm.groups()))  # type: ignore[assignment]

            if line.startswith("COMPONENTS "):
                in_components = True
                continue
            if in_components and line == "END COMPONENTS":
                in_components = False
                continue

            if line.startswith("NETS "):
                in_nets = True
                continue
            if in_nets and line == "END NETS":
                in_nets = False
                continue

            if in_components:
                stmt = (stmt + " " + line).strip() if stmt else line
                if ";" in line:
                    m = re.search(
                        r"-\s+(\S+)\s+(\S+)\s+\+\s+(?:PLACED|FIXED)\s+\(\s*(-?\d+)\s+(-?\d+)\s*\)\s+(\S+)",
                        stmt,
                    )
                    if m:
                        inst_name = m.group(1)
                        macro = m.group(2)
                        x = int(m.group(3))
                        y = int(m.group(4))
                        orient = m.group(5)
                        components.append((inst_name, macro, x, y, orient))
                    stmt = ""
                continue

            if in_nets:
                stmt = (stmt + " " + line).strip() if stmt else line
                if ";" in line:
                    nm = re.match(r"-\s+(\S+)", stmt)
                    net_name = nm.group(1) if nm else "<unnamed>"

                    # Capture instance references from tuples like: ( inst pin )
                    insts = []
                    for im in re.finditer(r"\(\s*(\S+)\s+\S+\s*\)", stmt):
                        ref = im.group(1)
                        if ref != "PIN":
                            insts.append(ref)

                    # Keep unique while preserving order.
                    uniq = list(dict.fromkeys(insts))
                    if len(uniq) >= 2:
                        nets.append((net_name, uniq))
                    stmt = ""
                continue

    if units is None or die is None:
        raise RuntimeError(f"Failed to parse UNITS or DIEAREA in {def_path}")

    return units, die, components, nets


def classify(macro: str) -> str:
    n = macro.lower()
    if "__tap" in n or "__fill" in n or "__decap" in n or "__conb" in n or "__diode" in n:
        return "utility"
    if "__df" in n or "__dl" in n or "__sdf" in n:
        return "sequential"
    if "__inv" in n or "__buf" in n or "__clk" in n:
        return "inv_buf"
    if "__" in n:
        return "combinational"
    return "other"


def main() -> int:
    args = parse_args()

    design_dir = args.design_dir.resolve()
    run_dir = design_dir / "runs" / args.run_tag
    def_path = find_def_path(run_dir)
    stage_dir = def_path.parent

    pdk_root = Path("/NAS/asic_libs/librelane/pdk")
    lef_path = pdk_root / "ciel/sky130/versions/8afc8346a57fe1ab7934ba5a6056ea8b43078e71/sky130A/libs.ref/sky130_fd_sc_hd/lef/sky130_fd_sc_hd.lef"

    metrics_path = stage_dir / "or_metrics_out.json"
    metrics = {}
    if metrics_path.exists():
        with metrics_path.open("r", encoding="utf-8") as f:
            metrics = json.load(f)

    macro_size = parse_macro_sizes(lef_path)
    units, die, components, nets = parse_def(def_path)

    lx, ly, ux, uy = die
    die_w_db = ux - lx
    die_h_db = uy - ly
    die_w_um = die_w_db / units
    die_h_um = die_h_db / units

    w_px, h_px = 2600, 2600
    img = Image.new("RGBA", (w_px, h_px), (246, 248, 252, 255))
    draw = ImageDraw.Draw(img)

    for i in range(0, 11):
        gx = int(i * (w_px - 1) / 10)
        gy = int(i * (h_px - 1) / 10)
        draw.line([(gx, 0), (gx, h_px - 1)], fill=(225, 232, 242, 255), width=1)
        draw.line([(0, gy), (w_px - 1, gy)], fill=(225, 232, 242, 255), width=1)

    colors = {
        "sequential": (224, 92, 35, 255),
        "inv_buf": (28, 156, 109, 255),
        "combinational": (38, 101, 214, 255),
        "utility": (110, 114, 124, 255),
        "other": (127, 84, 215, 255),
    }
    counts = {k: 0 for k in colors}

    def map_x(x_db: int) -> int:
        return int((x_db - lx) * (w_px - 1) / die_w_db)

    def map_y(y_db: int) -> int:
        return h_px - 1 - int((y_db - ly) * (h_px - 1) / die_h_db)

    n_drawn = 0
    n_missing = 0
    # Precompute instance centers for connectivity overlays.
    centers: dict[str, tuple[int, int]] = {}

    for inst_name, macro, x, y, orient in components:
        size = macro_size.get(macro)
        if not size:
            n_missing += 1
            continue

        w_um, h_um = size
        w_db = int(round(w_um * units))
        h_db = int(round(h_um * units))
        if orient in {"E", "W", "FE", "FW"}:
            w_db, h_db = h_db, w_db

        x0, y0 = x, y
        x1, y1 = x + w_db, y + h_db

        px0, py0 = map_x(x0), map_y(y1)
        px1, py1 = map_x(x1), map_y(y0)
        if px1 <= px0:
            px1 = px0 + 1
        if py1 <= py0:
            py1 = py0 + 1

        cx = x + w_db // 2
        cy = y + h_db // 2
        centers[inst_name] = (cx, cy)

        cls = classify(macro)
        counts[cls] += 1
        draw.rectangle([px0, py0, px1, py1], fill=colors[cls])
        n_drawn += 1

    # Overlay connectivity flylines for a subset of medium/high-fanout nets.
    # This is a placement-level connectivity view (no routed metal yet).
    conn_color = (140, 70, 190, 70)
    nets_sorted = sorted(nets, key=lambda t: len(t[1]), reverse=True)
    nets_to_draw = nets_sorted[:120]
    conn_drawn = 0

    for _net_name, insts in nets_to_draw:
        pts = [centers[i] for i in insts if i in centers]
        if len(pts) < 2:
            continue

        # Centroid star keeps clutter lower than full clique edges.
        cxi = sum(p[0] for p in pts) // len(pts)
        cyi = sum(p[1] for p in pts) // len(pts)
        cpx = map_x(cxi)
        cpy = map_y(cyi)
        for x_db, y_db in pts:
            px = map_x(x_db)
            py = map_y(y_db)
            draw.line([(cpx, cpy), (px, py)], fill=conn_color, width=1)
            conn_drawn += 1

    draw.rectangle([0, 0, w_px - 1, h_px - 1], outline=(41, 54, 74, 255), width=3)

    panel_x0, panel_y0 = 20, 20
    panel_x1, panel_y1 = 960, 340
    draw.rectangle([panel_x0, panel_y0, panel_x1, panel_y1], fill=(255, 255, 255, 220), outline=(160, 170, 185, 255), width=2)

    util = metrics.get("design__instance__utilization")
    util_pct = f"{util * 100:.2f}%" if isinstance(util, (int, float)) else "n/a"
    lines = [
        "mos_6502 Placement Map (LibreLane DEF)",
        f"Run tag: {args.run_tag}",
        f"Die: {die_w_um:.2f} um x {die_h_um:.2f} um",
        f"Instances: {len(components)} (drawn: {n_drawn}, missing size: {n_missing})",
        f"Connectivity flylines: {conn_drawn} edges from top {len(nets_to_draw)} nets",
        f"Std-cell utilization: {util_pct}",
    ]

    y_text = 32
    for t in lines:
        draw.text((34, y_text), t, fill=(35, 45, 60, 255))
        y_text += 28

    legend = [
        ("Sequential", "sequential"),
        ("Inverter/Buffer", "inv_buf"),
        ("Combinational", "combinational"),
        ("Utility (tap/fill/decap)", "utility"),
    ]

    total = max(1, len(components))
    y_text += 8
    for label, key in legend:
        c = colors[key]
        count = counts[key]
        pct = 100.0 * count / total
        draw.rectangle([36, y_text + 2, 64, y_text + 20], fill=c, outline=(25, 25, 25, 255))
        draw.text((76, y_text), f"{label}: {count} ({pct:.1f}%)", fill=(35, 45, 60, 255))
        y_text += 30

    output = args.output.resolve() if args.output else (design_dir / "doc" / "mos_6502_layout_color.png")
    alias = design_dir / "doc" / "mos_6502_layout.png"

    output.parent.mkdir(parents=True, exist_ok=True)
    img.convert("RGB").save(output)
    img.convert("RGB").save(alias)

    print(f"Wrote {output}")
    print(f"Alias updated {alias}")
    print(f"Instances parsed: {len(components)} | drawn: {n_drawn} | missing macro size: {n_missing}")
    for k in ["sequential", "inv_buf", "combinational", "utility", "other"]:
        print(f"{k}: {counts[k]}")

    return 0


if __name__ == "__main__":
    raise SystemExit(main())
