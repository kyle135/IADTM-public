#!/usr/bin/env python3
# Author: Kyle D. Gilsdorf
"""Place + autoroute the IADTM I/O daughterboard (companion to gen_pcb.py).

  python3 route_io_board.py place      # placement + GND/+3V3 planes + DSN export
  <run freerouting on iadtm_io_board.dsn -> iadtm_io_board.ses>
  python3 route_io_board.py finalize    # import .ses + planes/stitching + DRC

6-layer stackup: F(sig) / In1=GND plane / In2(sig) / In3(sig) / In4=+3V3 plane /
B(sig). Signals route on F/In2/In3/B (4 layers); GND and +3V3 are solid planes.
J4/J5 (bottom male headers) + the 4 HyperRAM dies (bottom) are fixed; everything
else is on top. Overlap repair is SIDE-AWARE (a top part may sit over a bottom
J4/J5/die). Power pads are stitched to their planes with collision-checked vias.
"""
import os, sys, math, pcbnew
HERE = os.path.dirname(os.path.abspath(__file__))
BOARD = HERE + "/iadtm_io_board.kicad_pcb"
DSN, SES = HERE + "/iadtm_io_board.dsn", HERE + "/iadtm_io_board.ses"
MM, TOMM = pcbnew.FromMM, pcbnew.ToMM
BW, BH = 150.0, 120.0
FIXED = {"J4", "J5", "U2", "U3", "U4", "U5"}
EDGE = ("Dsub", "microSD", "PinHeader_1x16", "MiniDIN")

def _outline(z):
    ch = pcbnew.SHAPE_LINE_CHAIN()
    for x, y in [(0.3, 0.3), (BW-0.3, 0.3), (BW-0.3, BH-0.3), (0.3, BH-0.3)]:
        ch.Append(pcbnew.VECTOR2I(MM(x), MM(y)))
    ch.SetClosed(True); z.Outline().AddOutline(ch)

def add_zone(b, layer, netcode, name, island=False, solid=False):
    z = pcbnew.ZONE(b); z.SetLayer(layer); z.SetNetCode(netcode); z.SetZoneName(name)
    if island: z.SetIslandRemovalMode(pcbnew.ISLAND_REMOVAL_MODE_ALWAYS)
    if solid:  z.SetPadConnection(pcbnew.ZONE_CONNECTION_FULL)
    _outline(z); b.Add(z)

def stitch_power(b, codes, do_grid):
    """Tie power pads to their planes with 0.4mm vias. Called in place() BEFORE
    routing (no tracks yet -> every power SMD pad gets a via-in-pad, so freerouting
    routes around them) and again in finalize() as a backstop + GND-pour grid.
    GND -> In1, +3V3 -> In4; GND offset vias tie into the F/B GND pours."""
    GND, V3 = codes["GND"], codes["+3V3"]
    pads = [(TOMM(p.GetPosition().x), TOMM(p.GetPosition().y),
             TOMM(max(p.GetSize().x, p.GetSize().y))/2, p.GetNetCode())
            for f in b.GetFootprints() for p in f.Pads()]
    tht = [(TOMM(p.GetPosition().x), TOMM(p.GetPosition().y), TOMM(p.GetDrillSize().x)/2)
           for f in b.GetFootprints() for p in f.Pads() if p.GetAttribute() == pcbnew.PAD_ATTRIB_PTH]
    trk = []
    for t in b.GetTracks():
        nc = t.GetNetCode()
        if t.Type() == pcbnew.PCB_VIA_T:
            c = t.GetPosition(); trk.append((TOMM(c.x), TOMM(c.y), TOMM(c.x), TOMM(c.y), 0.2, nc, -1))
        else:
            s, e = t.GetStart(), t.GetEnd()
            trk.append((TOMM(s.x), TOMM(s.y), TOMM(e.x), TOMM(e.y), TOMM(t.GetWidth())/2, nc, t.GetLayer()))
    def pt_seg(px, py, x1, y1, x2, y2):
        dx, dy = x2-x1, y2-y1; L2 = dx*dx+dy*dy
        if L2 == 0: return math.hypot(px-x1, py-y1)
        t = max(0, min(1, ((px-x1)*dx+(py-y1)*dy)/L2)); return math.hypot(px-(x1+t*dx), py-(y1+t*dy))
    placed = [(TOMM(t.GetPosition().x), TOMM(t.GetPosition().y), t.GetNetCode())
              for t in b.GetTracks() if t.Type() == pcbnew.PCB_VIA_T]
    VW, VD, CLR = 0.4, 0.2, 0.25
    def free(x, y, net, padlayer=None):
        if not (1.5 < x < BW-1.5 and 1.5 < y < BH-1.5): return False
        if any(n != net and math.hypot(x-px, y-py) < pr+VW/2+CLR for px, py, pr, n in pads): return False
        if any(s[5] != net and s[6] != padlayer and pt_seg(x, y, s[0], s[1], s[2], s[3]) < s[4]+VW/2+CLR
               for s in trk): return False
        if any(math.hypot(x-hx, y-hy) < hr+VD/2+0.3 for hx, hy, hr in tht): return False
        return all(math.hypot(x-vx, y-vy) >= 0.55 for vx, vy, _ in placed)
    def via(x, y, net):
        v = pcbnew.PCB_VIA(b); v.SetPosition(pcbnew.VECTOR2I(MM(x), MM(y)))
        v.SetDrill(MM(VD)); v.SetWidth(MM(VW)); v.SetNetCode(net); v.SetViaType(pcbnew.VIATYPE_THROUGH)
        b.Add(v); placed.append((x, y, net))
    g = 0
    if do_grid:
        y = 4.0
        while y < BH-4:
            x = 4.0
            while x < BW-4:
                if free(x, y, GND): via(x, y, GND); g += 1
                x += 5.0
            y += 5.0
    pp = 0
    for f in b.GetFootprints():
        for p in f.Pads():
            net = p.GetNetCode()
            if net not in (GND, V3) or p.GetAttribute() != pcbnew.PAD_ATTRIB_SMD:
                continue
            c = p.GetPosition(); px, py = TOMM(c.x), TOMM(c.y); pr = TOMM(max(p.GetSize().x, p.GetSize().y))/2
            if any(net == n and math.hypot(px-vx, py-vy) < pr+1.4 for vx, vy, n in placed):
                continue
            if free(px, py, net, p.GetLayer()):          # via-in-pad (pad clears its own layer)
                via(px, py, net); pp += 1; continue
            if net == GND:                               # GND only: offset via into the F/B pour
                done = False
                for rad in (pr+0.35, pr+0.6, pr+0.9, pr+1.3):
                    for ang in range(0, 360, 15):
                        vx = px+rad*math.cos(math.radians(ang)); vy = py+rad*math.sin(math.radians(ang))
                        if free(vx, vy, net): via(vx, vy, net); pp += 1; done = True; break
                    if done: break
    return g, pp

# --------------------------------------------------------------------------- #
def place():
    b = pcbnew.LoadBoard(BOARD)
    fps = {f.GetReference(): f for f in b.GetFootprints()}
    side = {r: fps[r].IsFlipped() for r in fps}
    is_edge = {r: any(k in fps[r].GetFPIDAsString() for k in EDGE) for r in fps}
    # through-hole pads pierce every layer, so a THT part conflicts with parts on
    # EITHER side (a top part can't sit over a bottom THT header pad).
    is_tht = {r: any(p.GetAttribute() == pcbnew.PAD_ATTRIB_PTH for p in fps[r].Pads()) for r in fps}
    def conflict_side(a, c):
        return side[a] == side[c] or is_tht[a] or is_tht[c]
    def rect(f):
        bb = f.GetBoundingBox(False, False)
        return [TOMM((bb.GetLeft()+bb.GetRight())/2), TOMM((bb.GetTop()+bb.GetBottom())/2),
                TOMM(bb.GetWidth())/2, TOMM(bb.GetHeight())/2]
    R = {r: rect(f) for r, f in fps.items()}
    GAP = 0.4
    def hits(a, cx, cy):
        ahx, ahy = R[a][2], R[a][3]
        for c in fps:
            if c == a or not conflict_side(a, c):
                continue
            bx, by, bhx, bhy = R[c]
            if abs(cx-bx) < ahx+bhx+GAP and abs(cy-by) < ahy+bhy+GAP:
                return True
        return False
    def overlapping():
        out, refs = set(), list(fps)
        for i, a in enumerate(refs):
            for c in refs[i+1:]:
                if not conflict_side(a, c):
                    continue
                ax, ay, ahx, ahy = R[a]; bx, by, bhx, bhy = R[c]
                if abs(ax-bx) < ahx+bhx+GAP and abs(ay-by) < ahy+bhy+GAP:
                    if a not in FIXED: out.add(a)
                    if c not in FIXED: out.add(c)
        return out
    def find_free(a):
        ax, ay, ahx, ahy = R[a]
        if is_edge[a]:
            for dy in (d*0.5 for d in range(1, 220)):
                for ny in (ay+dy, ay-dy):
                    if 1.0+ahy < ny < BH-1.0-ahy and not hits(a, ax, ny):
                        return ax, ny
            return None
        for rad in (i*0.5 for i in range(1, 240)):
            for ang in range(0, 360, 12):
                nx = ax+rad*math.cos(math.radians(ang)); ny = ay+rad*math.sin(math.radians(ang))
                if 1.0+ahx < nx < BW-1.0-ahx and 1.0+ahy < ny < BH-1.0-ahy and not hits(a, nx, ny):
                    return nx, ny
        return None
    for r in fps:                              # pull in-bounds (fixes edge overhang)
        if r in FIXED:
            continue
        cx, cy, hx, hy = R[r]
        R[r][0] = min(max(cx, 1.0+hx), BW-1.0-hx); R[r][1] = min(max(cy, 1.0+hy), BH-1.0-hy)
    for _ in range(60):                        # side-aware overlap repair (keep zone spread)
        ov = overlapping()
        if not ov:
            break
        for a in sorted(ov):
            s = find_free(a)
            if s:
                R[a][0], R[a][1] = s
    print("same-side overlaps after place:", len(overlapping()))
    for r, (cx, cy, _, _) in R.items():
        if r in FIXED:
            continue
        f = fps[r]; bb = f.GetBoundingBox(False, False)
        f.Move(pcbnew.VECTOR2I(MM(cx)-(bb.GetLeft()+bb.GetRight())//2,
                               MM(cy)-(bb.GetTop()+bb.GetBottom())//2))
    for f in b.GetFootprints():                # silk refs on every part
        ref = f.Reference(); ref.SetVisible(True)
        if ref.GetLayer() not in (pcbnew.F_SilkS, pcbnew.B_SilkS):
            ref.SetLayer(pcbnew.B_SilkS if f.IsFlipped() else pcbnew.F_SilkS)
        if not (MM(0.6) <= ref.GetTextHeight() <= MM(1.2)):
            ref.SetTextSize(pcbnew.VECTOR2I(MM(0.8), MM(0.8))); ref.SetTextThickness(MM(0.12))
    add_zone(b, pcbnew.In1_Cu, b.FindNet("GND").GetNetCode(),  "GND_plane")  # In1 = GND plane
    add_zone(b, pcbnew.In4_Cu, b.FindNet("+3V3").GetNetCode(), "3V3_plane")  # In4 = +3V3 plane
    ds = b.GetDesignSettings()
    ds.m_ViasMinSize = MM(0.4); ds.m_MinThroughDrill = MM(0.2); ds.m_ViasMinAnnularWidth = MM(0.08)
    codes = {"GND": b.FindNet("GND").GetNetCode(), "+3V3": b.FindNet("+3V3").GetNetCode()}
    _, pp = stitch_power(b, codes, do_grid=False)   # fan out power pads BEFORE routing
    print(f"pre-route power fanout vias: {pp}")
    pcbnew.ZONE_FILLER(b).Fill(b.Zones())
    pcbnew.SaveBoard(BOARD, b)
    pcbnew.ExportSpecctraDSN(b, DSN)
    s = open(DSN).read()
    s = s.replace("(layer In1.Cu\n      (type signal)", "(layer In1.Cu\n      (type power)")
    s = s.replace("(layer In4.Cu\n      (type signal)", "(layer In4.Cu\n      (type power)")
    open(DSN, "w").write(s)
    print("placed; DSN exported (In1=GND, In4=+3V3 power planes; signals on F/In2/In3/B):", DSN)

# --------------------------------------------------------------------------- #
def finalize():
    b = pcbnew.LoadBoard(BOARD)
    codes = {n: b.FindNet(n).GetNetCode() for n in ("GND", "+3V3")}
    print("import ses:", pcbnew.ImportSpecctraSES(b, SES))
    for z in list(b.Zones()):                  # drop place()'s routing planes (avoid duplicates)
        b.Remove(z)
    add_zone(b, pcbnew.In1_Cu, codes["GND"],  "GND_In1", solid=True)
    add_zone(b, pcbnew.In4_Cu, codes["+3V3"], "3V3_In4", solid=True)
    add_zone(b, pcbnew.F_Cu,   codes["GND"],  "GND_F", island=True, solid=True)
    add_zone(b, pcbnew.B_Cu,   codes["GND"],  "GND_B", island=True, solid=True)

    ds = b.GetDesignSettings()        # allow the small 0.4mm fanout vias in the via rules
    ds.m_ViasMinSize = MM(0.4); ds.m_MinThroughDrill = MM(0.2); ds.m_ViasMinAnnularWidth = MM(0.08)
    g, pp = stitch_power(b, codes, do_grid=True)   # GND-pour grid + backstop power fanout
    print(f"stitch vias: GND grid={g}, per-pad backstop={pp}")
    pcbnew.ZONE_FILLER(b).Fill(b.Zones()); pcbnew.SaveBoard(BOARD, b)

    import subprocess, json
    from collections import Counter
    for _ in range(4):
        subprocess.run(["kicad-cli", "pcb", "drc", "--format", "json", "-o", "/tmp/_d.json", BOARD], capture_output=True)
        dd = json.load(open("/tmp/_d.json"))
        dang = {(round(v["items"][0]["pos"]["x"], 3), round(v["items"][0]["pos"]["y"], 3))
                for v in dd["violations"] if v["type"] == "via_dangling"}
        if not dang: break
        for t in list(b.GetTracks()):
            if t.Type() == pcbnew.PCB_VIA_T and (round(TOMM(t.GetPosition().x), 3), round(TOMM(t.GetPosition().y), 3)) in dang:
                b.Remove(t)
        pcbnew.ZONE_FILLER(b).Fill(b.Zones()); pcbnew.SaveBoard(BOARD, b)
    b.BuildConnectivity()
    dd = json.load(open("/tmp/_d.json"))
    print("unrouted ratsnest:", b.GetConnectivity().GetUnconnectedCount(False))
    print("DRC unconnected:", len(dd["unconnected_items"]), "| violations:", dict(Counter(v["type"] for v in dd["violations"])))

if __name__ == "__main__":
    {"place": place, "finalize": finalize}[sys.argv[1]]()
