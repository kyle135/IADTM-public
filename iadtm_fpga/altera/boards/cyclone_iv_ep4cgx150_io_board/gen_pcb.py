#!/usr/bin/env python3
# Author: Kyle D. Gilsdorf
"""
Create the mechanical foundation for the I/O daughterboard PCB:
  - board outline (Edge.Cuts) matching the QMTECH core board, 84.1 x 67.1 mm
  - the two J4/J5 stacking sockets placed at the measured 61 mm centreline spacing

Dimensions from the QMTECH EP4CGX150 core-board mechanical drawing (mm):
  overall 84.1 (W) x 67.1 (H); the two HDR_32x2 rows are 61 mm centre-to-centre;
  2.54 mm pitch. This daughterboard stacks on TOP of the core board and uses MALE
  pin headers mounted on the BOTTOM side, pins pointing down into the core board's
  female receptacles. (>>VERIFY pin-1 / mirror against the physical core board.<<)

Only J4/J5 are placed here (the mechanically-constrained parts). Open
'iadtm_io_board.kicad_pcb' and run Tools > Update PCB from Schematic to pull in
the remaining 118 footprints and the ratsnest, then place/route.

Run with KiCad's bundled python:
  "C:\\Program Files\\KiCad\\9.0\\bin\\python.exe" gen_pcb.py
"""
import os, re, pcbnew

HERE = os.path.dirname(os.path.abspath(__file__))
# OS-aware tool/footprint locations so this runs under both Windows and Linux KiCad 9.
if os.name == "nt":
    FPROOT    = r"C:\Program Files\KiCad\9.0\share\kicad\footprints"
    KICAD_CLI = r"C:\Program Files\KiCad\9.0\bin\kicad-cli.exe"
else:
    FPROOT    = next((p for p in ("/usr/share/kicad/footprints",
                                  "/usr/local/share/kicad/footprints")
                      if os.path.isdir(p)), "/usr/share/kicad/footprints")
    KICAD_CLI = "kicad-cli"
# J4/J5 are MALE pin headers on the BOTTOM of this board: it stacks on TOP of the
# Cyclone IV core board, pins pointing down into the core board's female receptacles.
FPLIB = os.path.join(FPROOT, "Connector_PinHeader_2.54mm.pretty")
FPNAME = "PinHeader_2x32_P2.54mm_Vertical"
HR_LIB = os.path.join(FPROOT, "Package_BGA.pretty")
HR_FP  = "BGA-24_6x8mm_Layout5x5_P1.0mm"

CORE_W, CORE_H   = 84.1, 67.1          # core-board mating rectangle (fixed)
BOARD_W, BOARD_H = 150.0, 120.0        # enlarged daughterboard outline
HDR_SPACING      = 61.0                # J4<->J5 centreline distance
COPPER_LAYERS    = 6                   # F(sig)/In1 GND/In2(sig)/In3(sig)/In4 +3V3/B(sig)
def MM(v): return pcbnew.FromMM(v)
def fp_path(lib):
    """Resolve a footprint library name to its .pretty path (project lib or global)."""
    return os.path.join(HERE, "iolib.pretty") if lib == "iolib" \
        else os.path.join(FPROOT, lib + ".pretty")

def _poly(board, pts, layer, width):
    for (x1, y1), (x2, y2) in zip(pts, pts[1:]):
        seg = pcbnew.PCB_SHAPE(board)
        seg.SetShape(pcbnew.SHAPE_T_SEGMENT)
        seg.SetStart(pcbnew.VECTOR2I(MM(x1), MM(y1)))
        seg.SetEnd(pcbnew.VECTOR2I(MM(x2), MM(y2)))
        seg.SetLayer(layer)
        seg.SetWidth(MM(width))
        board.Add(seg)

def add_outline(board):
    _poly(board, [(0, 0), (BOARD_W, 0), (BOARD_W, BOARD_H), (0, BOARD_H), (0, 0)],
          pcbnew.Edge_Cuts, 0.15)
    # mark the core-board footprint (where J4/J5 mate underneath) on the fab layer
    _poly(board, [(0, 0), (CORE_W, 0), (CORE_W, CORE_H), (0, CORE_H), (0, 0)],
          pcbnew.Cmts_User, 0.2)
    add_note(board, "core-board footprint (J4/J5 mate here)", 2.0, CORE_H - 3.0, size=1.6)

def place_socket(board, ref, cx, cy):
    fp = pcbnew.FootprintLoad(FPLIB, FPNAME)
    fp.SetReference(ref)
    board.Add(fp)
    fp.SetPosition(pcbnew.VECTOR2I(0, 0))
    fp.SetOrientationDegrees(90)        # 32-position rows run along board width
    # centre the pad grid on (cx, cy)
    xs = [p.GetPosition().x for p in fp.Pads()]
    ys = [p.GetPosition().y for p in fp.Pads()]
    ccx, ccy = sum(xs) // len(xs), sum(ys) // len(ys)
    fp.Move(pcbnew.VECTOR2I(MM(cx) - ccx, MM(cy) - ccy))
    fp.Flip(pcbnew.VECTOR2I(MM(cx), MM(cy)), False)   # mount on BOTTOM, pins face down
    return fp

def place_die(board, ref, cx, cy):
    fp = pcbnew.FootprintLoad(HR_LIB, HR_FP)
    fp.SetReference(ref)
    board.Add(fp)
    fp.SetPosition(pcbnew.VECTOR2I(MM(cx), MM(cy)))
    fp.Flip(pcbnew.VECTOR2I(MM(cx), MM(cy)), False)   # dies on BOTTOM, hugging J5 (SI)
    return fp

def add_note(board, txt, x, y, size=2.0):
    t = pcbnew.PCB_TEXT(board)
    t.SetText(txt)
    t.SetPosition(pcbnew.VECTOR2I(MM(x), MM(y)))
    t.SetLayer(pcbnew.F_SilkS)
    t.SetTextSize(pcbnew.VECTOR2I(MM(size), MM(size)))
    board.Add(t)

# --------------------------------------------------------------------------- #
#  Netlist import  (the scripted equivalent of "Update PCB from Schematic")
# --------------------------------------------------------------------------- #
def export_netlist():
    import subprocess
    cli = KICAD_CLI
    sch = os.path.join(HERE, "iadtm_io_board.kicad_sch")
    out = os.path.join(HERE, "net.net")
    subprocess.run([cli, "sch", "export", "netlist", "--output", out, sch],
                   check=True, capture_output=True)
    return out

def parse_netlist(path):
    t = open(path, encoding="utf-8").read()
    comps = []
    for blk in t.split("(comp (ref ")[1:]:
        ref = blk[1:blk.index('"', 1)]
        fp  = re.search(r'\(footprint "([^"]+)"\)', blk)
        val = re.search(r'\(value "([^"]*)"\)', blk)
        sht = re.search(r'\(sheetpath \(names "([^"]+)"', blk)
        comps.append((ref, fp.group(1) if fp else "",
                      val.group(1) if val else "",
                      (sht.group(1) if sht else "/").strip("/") or "root"))
    nets = []
    for blk in t.split("(net (code")[1:]:
        nm = re.search(r'\(name "([^"]+)"\)', blk)
        nodes = re.findall(r'\(node \(ref "([^"]+)"\) \(pin "([^"]+)"\)', blk)
        if nm:
            nets.append((nm.group(1), nodes))
    return comps, nets

def populate(board, fixed_pos):
    comps, nets = parse_netlist(export_netlist())
    fps = {}
    # cluster non-fixed parts by sheet, staged in labelled columns to the right of
    # the board outline (drag onto the board, then route / autoroute).
    from collections import defaultdict
    by_sheet = defaultdict(list)
    for ref, fp, val, sheet in comps:
        by_sheet[sheet].append((ref, fp, val))
    # Parts are dropped into functional ZONES on the board (drag/refine, then
    # route). Top band is reserved for HyperRAM (dies fixed centre); peripherals
    # tile the lower band. Spacing follows each footprint's bbox (no overlap
    # within a zone). The board is small for this much I/O -- zones may abut.
    MMtoo = lambda v: pcbnew.ToMM(v)
    GAP = 1.6

    # --- bulky I/O parts: edge-mounted along the free RIGHT edge ----------------
    # (the DSUB VGA/UART connectors, microSD, and the LCD header).
    def is_edge(fp):
        return any(k in fp for k in ("Dsub", "microSD", "PinHeader_1x16", "MiniDIN"))
    edge_parts = [(r, f, v) for (r, f, v, s) in comps
                  if r not in fixed_pos and ":" in f and is_edge(f)]
    add_note(board, "RIGHT-EDGE I/O CONNECTORS", BOARD_W - 26.0, 2.0, size=1.6)
    ex, ey, ecol_w = BOARD_W - 2.0, 5.0, 0.0        # right-aligned, top-to-bottom
    for ref, fp, val in edge_parts:
        lib, name = fp.split(":", 1)
        f = pcbnew.FootprintLoad(fp_path(lib), name)
        if f is None:
            continue
        f.SetReference(ref); f.SetValue(val)
        f.SetPosition(pcbnew.VECTOR2I(MM(ex), MM(ey)))
        board.Add(f); fps[ref] = f
        f.SetOrientationDegrees(90)                 # run along the vertical edge
        bb = f.GetBoundingBox(False, False)
        f.Move(pcbnew.VECTOR2I(MM(ex) - bb.GetRight(), MM(ey) - bb.GetTop()))
        bb = f.GetBoundingBox(False, False)
        ecol_w = max(ecol_w, MMtoo(bb.GetWidth()))
        ey += MMtoo(bb.GetHeight()) + GAP
        if ey > BOARD_H - 4:                         # wrap inward to a 2nd column
            ey = 5.0; ex -= ecol_w + GAP; ecol_w = 0.0

    # interior zones spread across the enlarged board: core-region band (between
    # the dies and J4), a right-inner column, and the wide bottom strip. The big
    # connectors (above) are on the right edge.
    ZONES = {                       # sheet: (x0, y0, y_max)
        "hyperram":    (52.0, 7.0,  26.0),    # support beside the dies (top)
        "io_expander": (4.0,  30.0, 60.0),    # core band between dies and J4
        "power":       (88.0, 8.0,  58.0),    # right-inner column, upper
        "controls":    (88.0, 64.0, 116.0),   # right-inner column, lower
        "vga":         (4.0,  74.0, 116.0),   # bottom strip, 4 columns
        "uart":        (28.0, 74.0, 116.0),
        "storage":     (52.0, 74.0, 116.0),
        "ps2":         (76.0, 74.0, 116.0),
    }
    for sheet, (x0, y0, ymax) in ZONES.items():
        items = [c for c in by_sheet.get(sheet, [])
                 if c[0] not in fixed_pos and ":" in c[1]
                 and not is_edge(c[1])]
        if not items:
            continue
        add_note(board, sheet.upper(), x0, y0 - 2.2, size=1.2)
        x, y, col_w = x0, y0, 0.0
        for ref, fp, val in items:
            lib, name = fp.split(":", 1)
            f = pcbnew.FootprintLoad(fp_path(lib), name)
            if f is None:
                continue
            f.SetReference(ref); f.SetValue(val)
            f.SetPosition(pcbnew.VECTOR2I(MM(x), MM(y)))
            board.Add(f); fps[ref] = f
            bb = f.GetBoundingBox(False, False)             # align bbox top-left to cell
            f.Move(pcbnew.VECTOR2I(MM(x) - bb.GetLeft(), MM(y) - bb.GetTop()))
            bb = f.GetBoundingBox(False, False)
            col_w = max(col_w, MMtoo(bb.GetWidth()))
            y += MMtoo(bb.GetHeight()) + GAP
            if y > ymax:                                    # wrap to next column in zone
                y = y0; x += col_w + GAP; col_w = 0.0
    # fixed (mechanically/SI constrained) parts already added; index them
    for f in board.GetFootprints():
        fps.setdefault(f.GetReference(), f)
    # assign nets to pads (pad name == schematic pin number)
    netinfo = {}
    assigned = miss = 0
    for name, nodes in nets:
        ni = pcbnew.NETINFO_ITEM(board, name)
        board.Add(ni); netinfo[name] = ni
        for ref, pin in nodes:
            f = fps.get(ref)
            if not f:
                continue
            pad = next((p for p in f.Pads() if p.GetNumber() == pin), None)
            if pad:
                pad.SetNet(ni); assigned += 1
            else:
                miss += 1
    return len(fps), len(netinfo), assigned, miss

def main():
    board = pcbnew.NewBoard(os.path.join(HERE, "iadtm_io_board.kicad_pcb"))
    board.SetCopperLayerCount(COPPER_LAYERS)   # 6-layer: 4 signal + GND(In1) + +3V3(In4) planes
    add_outline(board)
    cx = CORE_W / 2.0                          # sockets fixed to the core-board mate
    top_y = (CORE_H - HDR_SPACING) / 2.0       # 3.05
    place_socket(board, "J5", cx, top_y)               # CONN B (banks 3/4): HyperRAM
    place_socket(board, "J4", cx, top_y + HDR_SPACING) # CONN A (banks 7/8): peripherals
    # §7 SI-critical placement: the 4 HyperRAM dies tight & symmetric, hard against
    # the J5 edge to minimise the header stub on the 32 DDR lines. (Refs U2..U5 =
    # lanes 0..3 in the schematic; swap for the real part's BGA when chosen.)
    for ref, (dx, dy) in zip(("U2", "U3", "U4", "U5"),
                             [(-5, 9), (5, 9), (-5, 19), (5, 19)]):
        place_die(board, ref, cx + dx, top_y + dy)
    add_note(board, "HyperRAM x4: keep tight, length-match CK to all lanes, GND plane to J5 edge",
             6.0, top_y + 27.0, size=1.5)
    add_note(board, "IADTM I/O daughterboard  150 x 120  (core mate 84.1 x 67.1)  "
             ">>VERIFY pin-1 / X-offset / gender<<", 30.0, 70.0, size=1.8)
    # populate the rest from the schematic netlist (footprints + nets/ratsnest)
    fixed = {"J4", "J5", "U2", "U3", "U4", "U5"}
    nfp, nnet, asg, miss = populate(board, fixed)
    pcbnew.SaveBoard(os.path.join(HERE, "iadtm_io_board.kicad_pcb"), board)
    print(f"PCB written: outline {BOARD_W}x{BOARD_H}, J4/J5 {HDR_SPACING}mm apart, "
          f"4 HyperRAM dies placed")
    print(f"populated: {nfp} footprints, {nnet} nets, {asg} pad-net assignments "
          f"({miss} pads unmatched -- expected on the placeholder HyperRAM BGA)")

if __name__ == "__main__":
    main()
