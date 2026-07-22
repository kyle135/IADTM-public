#!/usr/bin/env python3
"""Render a combined ASIC layout visualization from LibreLane DEF + LEF for z80."""

from __future__ import annotations

import argparse
import json
import re
from dataclasses import dataclass
from pathlib import Path

from PIL import Image, ImageDraw


def parse_args() -> argparse.Namespace:
    p = argparse.ArgumentParser(description="Render a combined die-style layout visualization from DEF.")
    p.add_argument("--design-dir", type=Path, required=True, help="Design directory (contains config.json).")
    p.add_argument("--run-tag", type=str, required=True, help="LibreLane run tag under runs/.")
    p.add_argument("--def-path", type=Path, default=None, help="Optional explicit DEF path to render.")
    p.add_argument("--output", type=Path, default=None, help="Output PNG path.")
    return p.parse_args()


def find_def_path(run_dir: Path, design_dir: Path) -> Path:
    candidates = sorted(run_dir.glob("2-*/z80.def"))
    if not candidates:
        # Fallback to ORFS/OpenROAD local outputs when native LibreLane artifacts
        # are unavailable in this environment.
        for local_name in ["z80_placed.def", "z80_pnr.def"]:
            local = design_dir / local_name
            if local.exists():
                return local
        raise FileNotFoundError(f"No placement DEF found under {run_dir} and no local fallback DEF in {design_dir}")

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
    list[tuple[str, list[tuple[str, str]]]],
    dict[str, tuple[int, int, str, str]],
]:
    units: int | None = None
    die: tuple[int, int, int, int] | None = None
    components: list[tuple[str, str, int, int, str]] = []
    nets: list[tuple[str, list[tuple[str, str]]]] = []
    pins: dict[str, tuple[int, int, str, str]] = {}

    in_components = False
    in_pins = False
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

            if line.startswith("PINS "):
                in_pins = True
                continue
            if in_pins and line == "END PINS":
                in_pins = False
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

            if in_pins:
                stmt = (stmt + " " + line).strip() if stmt else line
                if ";" in line:
                    pm = re.match(r"-\s+(\S+)", stmt)
                    pin_name = pm.group(1) if pm else None
                    dirm = re.search(r"\+\s+DIRECTION\s+(\S+)", stmt)
                    direction = dirm.group(1) if dirm else "UNKNOWN"
                    usem = re.search(r"\+\s+USE\s+(\S+)", stmt)
                    use = usem.group(1) if usem else "SIGNAL"
                    lm = re.search(r"\+\s+(?:PLACED|FIXED)\s+\(\s*(-?\d+)\s+(-?\d+)\s*\)", stmt)
                    if pin_name and lm:
                        x = int(lm.group(1))
                        y = int(lm.group(2))
                        pins[pin_name] = (x, y, direction, use)
                    stmt = ""
                continue

            if in_nets:
                stmt = (stmt + " " + line).strip() if stmt else line
                if ";" in line:
                    nm = re.match(r"-\s+(\S+)", stmt)
                    net_name = nm.group(1) if nm else "<unnamed>"

                    conns: list[tuple[str, str]] = []
                    for im in re.finditer(r"\(\s*(\S+)\s+(\S+)\s*\)", stmt):
                        conns.append((im.group(1), im.group(2)))

                    if len(conns) >= 2:
                        nets.append((net_name, conns))
                    stmt = ""
                continue

    if units is None:
        raise RuntimeError(f"Failed to parse UNITS in {def_path}")

    if die is None:
        die = (0, 0, 0, 0)

    return units, die, components, nets, pins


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


@dataclass(frozen=True)
class Mapper:
    lx: int
    ly: int
    die_w_db: int
    die_h_db: int
    w_px: int
    h_px: int

    def x(self, x_db: int) -> int:
        return int((x_db - self.lx) * (self.w_px - 1) / self.die_w_db)

    def y(self, y_db: int) -> int:
        return self.h_px - 1 - int((y_db - self.ly) * (self.h_px - 1) / self.die_h_db)


def add_grid(draw: ImageDraw.ImageDraw, w_px: int, h_px: int) -> None:
    for i in range(0, 11):
        gx = int(i * (w_px - 1) / 10)
        gy = int(i * (h_px - 1) / 10)
        draw.line([(gx, 0), (gx, h_px - 1)], fill=(225, 232, 242, 255), width=1)
        draw.line([(0, gy), (w_px - 1, gy)], fill=(225, 232, 242, 255), width=1)


def draw_density_heatmap(
    mapper: Mapper,
    die: tuple[int, int, int, int],
    components: list[tuple[str, str, int, int, str]],
    macro_size: dict[str, tuple[float, float]],
    units: int,
    w_px: int,
    h_px: int,
) -> Image.Image:
    img = Image.new("RGBA", (w_px, h_px), (248, 250, 252, 255))
    draw = ImageDraw.Draw(img)
    add_grid(draw, w_px, h_px)

    bins_x, bins_y = 70, 70
    grid = [[0.0 for _ in range(bins_x)] for _ in range(bins_y)]

    lx, ly, ux, uy = die
    die_w = ux - lx
    die_h = uy - ly

    bin_w = die_w / bins_x
    bin_h = die_h / bins_y

    for _inst, macro, x, y, orient in components:
        size = macro_size.get(macro)
        if not size:
            continue
        w_um, h_um = size
        w_db = int(round(w_um * units))
        h_db = int(round(h_um * units))
        if orient in {"E", "W", "FE", "FW"}:
            w_db, h_db = h_db, w_db

        x0 = x
        y0 = y
        x1 = x + w_db
        y1 = y + h_db

        bx0 = max(0, min(bins_x - 1, int((x0 - lx) * bins_x / die_w)))
        bx1 = max(0, min(bins_x - 1, int((x1 - lx) * bins_x / die_w)))
        by0 = max(0, min(bins_y - 1, int((y0 - ly) * bins_y / die_h)))
        by1 = max(0, min(bins_y - 1, int((y1 - ly) * bins_y / die_h)))

        for by in range(min(by0, by1), max(by0, by1) + 1):
            bin_y0 = ly + by * bin_h
            bin_y1 = bin_y0 + bin_h
            oy = max(0.0, min(y1, bin_y1) - max(y0, bin_y0))
            if oy <= 0:
                continue
            for bx in range(min(bx0, bx1), max(bx0, bx1) + 1):
                bin_x0 = lx + bx * bin_w
                bin_x1 = bin_x0 + bin_w
                ox = max(0.0, min(x1, bin_x1) - max(x0, bin_x0))
                if ox <= 0:
                    continue
                grid[by][bx] += (ox * oy) / (bin_w * bin_h)

    max_v = max(max(r) for r in grid) if grid else 1.0
    if max_v <= 0:
        max_v = 1.0

    for by in range(bins_y):
        for bx in range(bins_x):
            v = grid[by][bx] / max_v
            if v <= 0:
                continue

            if v < 0.33:
                t = v / 0.33
                r, g, b = int(20 + 40 * t), int(80 + 160 * t), int(210 + 30 * t)
            elif v < 0.66:
                t = (v - 0.33) / 0.33
                r, g, b = int(60 + 170 * t), int(240 - 30 * t), int(240 - 170 * t)
            else:
                t = (v - 0.66) / 0.34
                r, g, b = int(230 + 25 * t), int(210 - 170 * t), int(70 - 40 * t)

            x0 = int(bx * w_px / bins_x)
            x1 = int((bx + 1) * w_px / bins_x)
            y0 = h_px - int((by + 1) * h_px / bins_y)
            y1 = h_px - int(by * h_px / bins_y)
            draw.rectangle([x0, y0, x1, y1], fill=(r, g, b, 120))

    draw.rectangle([0, 0, w_px - 1, h_px - 1], outline=(41, 54, 74, 255), width=3)
    return img


def build_congestion_demand(
    mapper: Mapper,
    nets: list[tuple[str, list[tuple[str, str]]]],
    centers: dict[str, tuple[int, int]],
    pin_centers: dict[str, tuple[int, int]],
    bins_x: int = 70,
    bins_y: int = 70,
) -> tuple[int, int, list[list[float]], float]:
    demand = [[0.0 for _ in range(bins_x)] for _ in range(bins_y)]

    def add_line_demand(x0: int, y0: int, x1: int, y1: int, weight: float) -> None:
        steps = max(1, int(max(abs(x1 - x0), abs(y1 - y0)) / 400))
        for i in range(steps + 1):
            t = i / steps
            x = int(x0 + (x1 - x0) * t)
            y = int(y0 + (y1 - y0) * t)
            bx = max(0, min(bins_x - 1, int((x - mapper.lx) * bins_x / mapper.die_w_db)))
            by = max(0, min(bins_y - 1, int((y - mapper.ly) * bins_y / mapper.die_h_db)))
            demand[by][bx] += weight

    nets_sorted = sorted(nets, key=lambda t: len(t[1]), reverse=True)[:220]
    for _net_name, conns in nets_sorted:
        pts = []
        for obj, pin in conns:
            if obj == "PIN":
                p = pin_centers.get(pin)
            else:
                p = centers.get(obj)
            if p is not None:
                pts.append(p)

        if len(pts) < 2:
            continue

        cxi = sum(p[0] for p in pts) // len(pts)
        cyi = sum(p[1] for p in pts) // len(pts)
        for x_db, y_db in pts:
            add_line_demand(cxi, cyi, x_db, y_db, 1.0)

    max_d = max(max(r) for r in demand) if demand else 1.0
    if max_d <= 0:
        max_d = 1.0
    return bins_x, bins_y, demand, max_d


def paint_congestion_heat(
    draw: ImageDraw.ImageDraw,
    demand: list[list[float]],
    max_d: float,
    bins_x: int,
    bins_y: int,
    w_px: int,
    h_px: int,
    min_v: float,
    alpha_base: int,
    alpha_scale: int,
) -> None:
    for by in range(bins_y):
        for bx in range(bins_x):
            v = demand[by][bx] / max_d
            if v <= min_v:
                continue
            r = int(220 + 35 * min(1.0, v))
            g = int(220 - 180 * min(1.0, v))
            b = int(220 - 210 * min(1.0, v))
            a = int(alpha_base + alpha_scale * min(1.0, v))
            x0 = int(bx * w_px / bins_x)
            x1 = int((bx + 1) * w_px / bins_x)
            y0 = h_px - int((by + 1) * h_px / bins_y)
            y1 = h_px - int(by * h_px / bins_y)
            draw.rectangle([x0, y0, x1, y1], fill=(r, g, b, a))


def draw_congestion_proxy(
    mapper: Mapper,
    nets: list[tuple[str, list[tuple[str, str]]]],
    centers: dict[str, tuple[int, int]],
    pin_centers: dict[str, tuple[int, int]],
    w_px: int,
    h_px: int,
) -> Image.Image:
    img = Image.new("RGBA", (w_px, h_px), (248, 250, 252, 255))
    draw = ImageDraw.Draw(img)
    add_grid(draw, w_px, h_px)

    bins_x, bins_y, demand, max_d = build_congestion_demand(mapper, nets, centers, pin_centers)
    paint_congestion_heat(draw, demand, max_d, bins_x, bins_y, w_px, h_px, min_v=0.02, alpha_base=70, alpha_scale=120)

    draw.rectangle([0, 0, w_px - 1, h_px - 1], outline=(41, 54, 74, 255), width=3)
    return img


def draw_connectivity_congestion_overlay(
    base: Image.Image,
    mapper: Mapper,
    nets: list[tuple[str, list[tuple[str, str]]]],
    centers: dict[str, tuple[int, int]],
    pin_centers: dict[str, tuple[int, int]],
    w_px: int,
    h_px: int,
) -> Image.Image:
    img = base.copy().convert("RGBA")
    draw = ImageDraw.Draw(img)

    bins_x, bins_y, demand, max_d = build_congestion_demand(mapper, nets, centers, pin_centers)
    paint_congestion_heat(draw, demand, max_d, bins_x, bins_y, w_px, h_px, min_v=0.03, alpha_base=45, alpha_scale=75)

    conn_color = (70, 58, 36, 70)
    clk_color = (210, 35, 35, 175)
    nets_sorted = sorted(nets, key=lambda t: len(t[1]), reverse=True)
    nets_to_draw = nets_sorted[:130]

    def downsample_points(pts: list[tuple[int, int]], max_pts: int) -> list[tuple[int, int]]:
        if len(pts) <= max_pts:
            return pts
        step = max(1, len(pts) // max_pts)
        picked = [pts[i] for i in range(0, len(pts), step)]
        return picked[:max_pts]

    for net_name, conns in nets_to_draw:
        pts = []
        pin_names = []
        for obj, pin in conns:
            if obj == "PIN":
                p = pin_centers.get(pin)
                if p is not None:
                    pts.append(p)
                    pin_names.append(pin)
            else:
                p = centers.get(obj)
                if p is not None:
                    pts.append(p)

        if len(pts) < 2:
            continue

        pts = downsample_points(pts, max_pts=14)

        is_clk = ("clk" in net_name.lower()) or any("clk" in p.lower() for p in pin_names)
        this_color = clk_color if is_clk else conn_color

        cxi = sum(p[0] for p in pts) // len(pts)
        cyi = sum(p[1] for p in pts) // len(pts)
        cpx = mapper.x(cxi)
        cpy = mapper.y(cyi)
        for x_db, y_db in pts:
            px = mapper.x(x_db)
            py = mapper.y(y_db)
            draw.line([(cpx, cpy), (px, py)], fill=this_color, width=2 if is_clk else 1)

    draw.rectangle([0, 0, w_px - 1, h_px - 1], outline=(41, 54, 74, 255), width=3)
    return img


def main() -> int:
    args = parse_args()

    design_dir = args.design_dir.resolve()
    run_dir = design_dir / "runs" / args.run_tag
    def_path = args.def_path.resolve() if args.def_path else find_def_path(run_dir, design_dir)
    stage_dir = def_path.parent

    pdk_root = Path("/NAS/asic_libs/librelane/pdk")
    lef_path = pdk_root / "ciel/sky130/versions/8afc8346a57fe1ab7934ba5a6056ea8b43078e71/sky130A/libs.ref/sky130_fd_sc_hd/lef/sky130_fd_sc_hd.lef"

    metrics_path = stage_dir / "or_metrics_out.json"
    metrics = {}
    if metrics_path.exists():
        with metrics_path.open("r", encoding="utf-8") as f:
            metrics = json.load(f)

    macro_size = parse_macro_sizes(lef_path)
    units, die, components, nets, pins = parse_def(def_path)

    if die == (0, 0, 0, 0):
        # Some ORFS/OpenROAD DEFs omit DIEAREA; derive a die box from placed instances.
        min_x = 10**18
        min_y = 10**18
        max_x = -10**18
        max_y = -10**18

        for _inst, macro, x, y, orient in components:
            size = macro_size.get(macro)
            if size:
                w_um, h_um = size
                w_db = int(round(w_um * units))
                h_db = int(round(h_um * units))
                if orient in {"E", "W", "FE", "FW"}:
                    w_db, h_db = h_db, w_db
            else:
                w_db, h_db = units, units

            min_x = min(min_x, x)
            min_y = min(min_y, y)
            max_x = max(max_x, x + w_db)
            max_y = max(max_y, y + h_db)

        if min_x >= max_x or min_y >= max_y:
            raise RuntimeError(f"Could not derive die extents from {def_path}")

        pad = int(5 * units)
        die = (min_x - pad, min_y - pad, max_x + pad, max_y + pad)

    lx, ly, ux, uy = die
    die_w_db = ux - lx
    die_h_db = uy - ly
    die_w_um = die_w_db / units
    die_h_um = die_h_db / units

    w_px, h_px = 2400, 2400
    mapper = Mapper(lx=lx, ly=ly, die_w_db=die_w_db, die_h_db=die_h_db, w_px=w_px, h_px=h_px)

    placement = Image.new("RGBA", (w_px, h_px), (246, 248, 252, 255))
    draw = ImageDraw.Draw(placement)
    add_grid(draw, w_px, h_px)

    colors = {
        "sequential": (224, 92, 35, 255),
        "inv_buf": (28, 156, 109, 255),
        "combinational": (38, 101, 214, 255),
        "utility": (110, 114, 124, 255),
        "other": (127, 84, 215, 255),
    }
    counts = {k: 0 for k in colors}

    n_drawn = 0
    n_missing = 0
    centers: dict[str, tuple[int, int]] = {}
    pin_centers: dict[str, tuple[int, int]] = {name: (p[0], p[1]) for name, p in pins.items()}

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

        px0, py0 = mapper.x(x0), mapper.y(y1)
        px1, py1 = mapper.x(x1), mapper.y(y0)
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

    connectivity = placement.copy()
    conn_draw = ImageDraw.Draw(connectivity)
    conn_color = (140, 70, 190, 70)
    clk_color = (220, 60, 60, 140)
    nets_sorted = sorted(nets, key=lambda t: len(t[1]), reverse=True)
    nets_to_draw = nets_sorted[:180]
    conn_drawn = 0
    clk_conn_drawn = 0

    for net_name, conns in nets_to_draw:
        pts = []
        pin_names = []
        for obj, pin in conns:
            if obj == "PIN":
                p = pin_centers.get(pin)
                if p is not None:
                    pts.append(p)
                    pin_names.append(pin)
            else:
                p = centers.get(obj)
                if p is not None:
                    pts.append(p)

        if len(pts) < 2:
            continue

        is_clk = ("clk" in net_name.lower()) or any("clk" in p.lower() for p in pin_names)
        this_color = clk_color if is_clk else conn_color

        cxi = sum(p[0] for p in pts) // len(pts)
        cyi = sum(p[1] for p in pts) // len(pts)
        cpx = mapper.x(cxi)
        cpy = mapper.y(cyi)
        for x_db, y_db in pts:
            px = mapper.x(x_db)
            py = mapper.y(y_db)
            conn_draw.line([(cpx, cpy), (px, py)], fill=this_color, width=1)
            conn_drawn += 1
            if is_clk:
                clk_conn_drawn += 1

    draw.rectangle([0, 0, w_px - 1, h_px - 1], outline=(41, 54, 74, 255), width=3)

    panel_x0, panel_y0 = 20, 20
    panel_x1, panel_y1 = 960, 340
    draw.rectangle([panel_x0, panel_y0, panel_x1, panel_y1], fill=(255, 255, 255, 220), outline=(160, 170, 185, 255), width=2)

    util = metrics.get("design__instance__utilization")
    util_pct = f"{util * 100:.2f}%" if isinstance(util, (int, float)) else "n/a"
    lines = [
        "z80 Placement Map (LibreLane DEF)",
        f"Run tag: {args.run_tag}",
        f"Die: {die_w_um:.2f} um x {die_h_um:.2f} um",
        f"Instances: {len(components)} (drawn: {n_drawn}, missing size: {n_missing})",
        f"Connectivity flylines: {conn_drawn} edges from top {len(nets_to_draw)} nets",
        f"Clock-emphasis edges: {clk_conn_drawn}",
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

    density = draw_density_heatmap(
        mapper=mapper,
        die=die,
        components=components,
        macro_size=macro_size,
        units=units,
        w_px=w_px,
        h_px=h_px,
    )

    congestion = draw_congestion_proxy(
        mapper=mapper,
        nets=nets,
        centers=centers,
        pin_centers=pin_centers,
        w_px=w_px,
        h_px=h_px,
    )
    conn_cong = draw_connectivity_congestion_overlay(
        base=placement,
        mapper=mapper,
        nets=nets,
        centers=centers,
        pin_centers=pin_centers,
        w_px=w_px,
        h_px=h_px,
    )

    combined = Image.blend(density.convert("RGBA"), congestion.convert("RGBA"), 0.35)
    combined = Image.blend(combined, conn_cong.convert("RGBA"), 0.52)
    combined = Image.blend(combined, connectivity.convert("RGBA"), 0.24)
    # Re-introduce direct cell placement color so sparse regions do not look empty.
    combined = Image.blend(combined, placement.convert("RGBA"), 0.38)

    panel_draw = ImageDraw.Draw(combined)
    panel_draw.rectangle([18, 18, 1050, 98], fill=(255, 255, 255, 215), outline=(155, 165, 180, 255), width=2)
    panel_draw.text((30, 34), "Combined Layout View: Connectivity + Congestion + Density", fill=(30, 40, 55, 255))
    panel_draw.text((30, 64), "Blend of connectivity, congestion, and density", fill=(55, 65, 80, 255))

    panel_out = design_dir / "doc" / "z80_layout_panel.png"
    output = args.output.resolve() if args.output else panel_out

    output.parent.mkdir(parents=True, exist_ok=True)
    combined.convert("RGB").save(output)
    if output != panel_out:
        combined.convert("RGB").save(panel_out)

    print(f"Wrote {output}")
    if output != panel_out:
        print(f"Wrote {panel_out}")
    print(f"Instances parsed: {len(components)} | drawn: {n_drawn} | missing macro size: {n_missing}")
    for k in ["sequential", "inv_buf", "combinational", "utility", "other"]:
        print(f"{k}: {counts[k]}")

    return 0


if __name__ == "__main__":
    raise SystemExit(main())
