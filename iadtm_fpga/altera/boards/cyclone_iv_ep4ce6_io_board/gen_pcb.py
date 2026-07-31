#!/usr/bin/env python3
"""
PCB mechanical foundation for the EP4CE6 I/O daughterboard: board outline +
all footprints placed with nets assigned (from a netlist export), no routing.
Exists so `kicad-cli pcb render` has something to render -- not a fab-ready
layout (see README Open Items).

Run with KiCad's bundled python:
  "C:\\Program Files\\KiCad\\9.0\\bin\\python.exe" gen_pcb.py
Prerequisite: kicad-cli sch export netlist --output net.net cyclone_iv_ep4ce6_io_board.kicad_sch
"""
import os, re, pcbnew

HERE = os.path.dirname(os.path.abspath(__file__))
NETLIST = os.path.join(HERE, "net.net")
PCB_OUT = os.path.join(HERE, "cyclone_iv_ep4ce6_io_board.kicad_pcb")
FP_ROOT = "/usr/share/kicad/footprints"

MM = pcbnew.FromMM

# ----------------------------------------------------------------------------
# Silkscreen label helpers (collision-avoidance). Same pattern just built and
# debugged on the sibling CGX150 project's gen_pcb.py -- three real bugs found
# there, avoided here:
#   1. PCB_TEXT default horiz justify is CENTER, not LEFT -- always set it
#      explicitly or a "left-start" anchor can straddle into negative X.
#   2. Collision-avoidance only works against things already placed -- all
#      footprints must be placed (and registered) before any label is added.
#   3. A candidate that clears every footprint can still land off the board
#      outline -- always bounds-check candidates against the real board rect.
# ----------------------------------------------------------------------------
_OCCUPIED = []

def _bbox_mm(item):
    bb = item.GetBoundingBox(False, False) if hasattr(item, "Pads") else item.GetBoundingBox()
    return (pcbnew.ToMM(bb.GetLeft()), pcbnew.ToMM(bb.GetTop()), pcbnew.ToMM(bb.GetRight()), pcbnew.ToMM(bb.GetBottom()))

def _overlaps(a, b, margin=0.3):
    return not (a[2] + margin <= b[0] or b[2] + margin <= a[0]
                or a[3] + margin <= b[1] or b[3] + margin <= a[1])

def register(item):
    _OCCUPIED.append(_bbox_mm(item))

def add_note(board, txt, x, y, size=1.4, layer=None, justify=None):
    t = pcbnew.PCB_TEXT(board)
    t.SetText(txt)
    t.SetPosition(pcbnew.VECTOR2I(MM(x), MM(y)))
    t.SetLayer(layer if layer is not None else pcbnew.F_SilkS)
    t.SetTextSize(pcbnew.VECTOR2I(MM(size), MM(size)))
    t.SetHorizJustify(justify if justify is not None else pcbnew.GR_TEXT_H_ALIGN_LEFT)
    board.Add(t)
    register(t)
    return t

def add_note_clear(board, txt, ax, ay, size=1.3, candidates=None, justify=None, board_w=150.0, board_h=110.0, layer=None, mirrored=False):
    if candidates is None:
        h = size * 1.5
        candidates = [(0, -h), (0, h), (0, 2*h), (0, -2*h), (3, -h), (3, h), (-3, -h), (-3, h), (0, 3*h)]
    t = pcbnew.PCB_TEXT(board)
    t.SetText(txt)
    t.SetLayer(layer if layer is not None else pcbnew.F_SilkS)
    t.SetTextSize(pcbnew.VECTOR2I(MM(size), MM(size)))
    if justify is not None:
        t.SetHorizJustify(justify)
    if mirrored:
        # Back-silkscreen text must be mirrored or it reads backwards when the
        # board is actually viewed from its bottom side (checked via
        # `kicad-cli pcb render --side bottom`, not assumed).
        t.SetMirrored(True)
    def on_board(r, margin=0.5):
        return r[0] >= margin and r[1] >= margin and r[2] <= board_w - margin and r[3] <= board_h - margin
    for dx, dy in candidates:
        t.SetPosition(pcbnew.VECTOR2I(MM(ax+dx), MM(ay+dy)))
        cand = _bbox_mm(t)
        if on_board(cand) and not any(_overlaps(cand, occ) for occ in _OCCUPIED):
            board.Add(t); register(t)
            return t
    for dx, dy in candidates:
        t.SetPosition(pcbnew.VECTOR2I(MM(ax+dx), MM(ay+dy)))
        if on_board(_bbox_mm(t)):
            break
    board.Add(t); register(t)
    print(f"  note: no clear spot found for label {txt!r}, placed anyway")
    return t

# ----------------------------------------------------------------------------
# Netlist parsing (hand-rolled regex, same approach as the sibling CGX150
# project's gen_pcb.py -- kicad-cli has no "import netlist" pcb subcommand)
# ----------------------------------------------------------------------------
def parse_netlist(path):
    text = open(path, encoding="utf-8").read()
    comps = {}
    for m in re.finditer(r'\(comp \(ref "([^"]+)"\).*?\(footprint "([^"]+)"\).*?(?=\(comp \(ref|\Z)', text, re.S):
        comps[m.group(1)] = {"footprint": m.group(2), "pads": {}}
    for m in re.finditer(r'\(net \(code "\d+"\) \(name "([^"]+)"\)(.*?)\)\s*(?=\(net \(code|\Z)', text, re.S):
        net = m.group(1)
        for nm in re.finditer(r'\(node \(ref "([^"]+)"\) \(pin "([^"]+)"\)', m.group(2)):
            ref, pin = nm.group(1), nm.group(2)
            if ref in comps:
                comps[ref]["pads"][pin] = net
    return comps

def load_fp(footprint_id):
    lib, name = footprint_id.split(":", 1)
    return pcbnew.FootprintLoad(os.path.join(FP_ROOT, f"{lib}.pretty"), name)

def get_or_make_net(board, name):
    net = board.FindNet(name)
    if net is None:
        net = pcbnew.NETINFO_ITEM(board, name)
        board.Add(net)
    return net

# ----------------------------------------------------------------------------
# Placement -- simple grid, readable not routed. J5/J6 form the "spine" (they
# mate with the core board below); VGA + SD card + their passives sit around
# them, roughly matching the schematic sheet groupings.
# ----------------------------------------------------------------------------
PLACEMENT = {
    "J5": (40, 60, 0),
    "J6": (70, 60, 0),
}

def place_component(board, ref, info, pos_mm, rot_deg=0, flip=False):
    fp = load_fp(info["footprint"])
    fp.SetReference(ref)
    if flip:
        # fp.Flip() needs the footprint already on the board (confirmed by a
        # segfault when called beforehand, matching the ordering the sibling
        # CGX150 project's place_socket() uses: board.Add() precedes Flip()).
        # Gated on flip=True only, so every other (unflipped) component keeps
        # the exact original board.Add()-at-the-end ordering, unchanged.
        board.Add(fp)
    fp.SetPosition(pcbnew.VECTOR2I(MM(pos_mm[0]), MM(pos_mm[1])))
    if rot_deg:
        fp.SetOrientationDegrees(rot_deg)
    if flip:
        # BOTTOM-mount: this part mates INTO the core board underneath, so its
        # pins must face down. Same proven pattern as the sibling CGX150
        # project's gen_pcb.py place_socket() for its own mating headers --
        # flip AFTER position/rotation are set, about the part's own centre.
        fp.Flip(pcbnew.VECTOR2I(MM(pos_mm[0]), MM(pos_mm[1])), False)
    for pad in fp.Pads():
        net_name = info["pads"].get(pad.GetNumber())
        if net_name:
            pad.SetNet(get_or_make_net(board, net_name))
    if not flip:
        board.Add(fp)
    return fp

def main():
    comps = parse_netlist(NETLIST)
    board = pcbnew.CreateEmptyBoard()

    # Board outline: 150 x 110 mm. The header footprint's *unrotated* bbox is
    # 26.4mm (W) x 62.3mm (H) -- pads are 23 rows x 2.54mm (the H dimension),
    # W is inflated by silkscreen/refdes text, not real pad spacing. Rotated
    # 90 degrees (long axis horizontal, matching the real board's two stacked
    # header rows) that becomes ~62mm (W) x ~26mm (H) -- so J5/J6 need >26mm
    # of Y separation to clear each other, confirmed empirically (an earlier
    # 20mm X-only offset left them overlapping in the render).
    W, H = 150.0, 110.0
    outline = pcbnew.PCB_SHAPE(board)
    outline.SetShape(pcbnew.SHAPE_T_RECT)
    outline.SetStart(pcbnew.VECTOR2I(MM(0), MM(0)))
    outline.SetEnd(pcbnew.VECTOR2I(MM(W), MM(H)))
    outline.SetLayer(pcbnew.Edge_Cuts)
    outline.SetWidth(MM(0.15))
    board.Add(outline)

    # J5/J6: same X (long axis horizontal after rotation), stacked along Y
    # with a 35mm gap -- matches how the two headers appear as parallel rows
    # on the real core board.
    # J5/J6 are the two mating headers that plug into the core board below --
    # this daughterboard mounts UPSIDE DOWN, so J5/J6 must be BOTTOM-mounted
    # (pins facing down into the core board's receptacles), matching the
    # sibling CGX150 project's io_board convention for its own mating
    # connectors. VGA/SD/resistors stay top-mounted (untouched below).
    j5_fp = place_component(board, "J5", comps["J5"], (75, 35), rot_deg=90, flip=True)
    j6_fp = place_component(board, "J6", comps["J6"], (75, 70), rot_deg=90, flip=True)

    # VGA: DE-15 above J5; its 10 resistors (8 ladder + 2 sync) to the right,
    # clear of both the DE-15's housing and the header rows.
    vga_ref = next(r for r, c in comps.items() if "DSUB" in c["footprint"])
    # rot_deg=180: the footprint's native orientation has the D-shaped socket
    # opening facing south (into the board, toward J5) -- wrong for an edge
    # connector, which needs to face north, out past the board edge, so a
    # cable can actually reach it. Confirmed visually before/after in render.
    place_component(board, vga_ref, comps[vga_ref], (75, 12), rot_deg=180)
    # R1-R10 = VGA (8-ladder + 2 sync series), R11-R14 = SD series -- confirmed
    # directly from vga.kicad_sch / sd_card.kicad_sch (R1-R10 symbols live on
    # the VGA sheet, R11-R14 on the SD sheet), not just taken from README.
    all_r = sorted((r for r in comps if r.startswith("R")), key=lambda s: int(s[1:]))
    vga_r_refs, sd_r_refs = all_r[:10], all_r[10:]
    # 2 columns x 5 rows starting at x=135, clear of J5's real housing (queried
    # bbox: x73.2-132.7) -- the original 5x2 grid at x=125+ put R1/R2/R3/R6/R7/R8
    # inside/overlapping J5's housing (silkscreen-verified: R6/R7 were fully
    # hidden under J5's opaque 3D body, invisible in any render despite being
    # in the file). x>=135 clears J5 (132.7) AND J1 (63.4-95.3) regardless of
    # row's y, so no row-by-row juggling against either connector is needed.
    for i, r in enumerate(vga_r_refs):
        place_component(board, r, comps[r], (135 + (i % 2) * 4, 17 + (i // 2) * 5))

    # SD card slot + its 4 series resistors below J6.
    sd_ref = next(r for r, c in comps.items() if "microSD" in c["footprint"])
    place_component(board, sd_ref, comps[sd_ref], (75, 95), rot_deg=180)
    for i, r in enumerate(sd_r_refs):
        place_component(board, r, comps[r], (115 + i * 4, 95))

    # Joystick (Pmod JSTK2-compatible, PinSocket_1x06_P2.54mm_Vertical) --
    # TOP-mounted (flip=False, the default -- like J1/J2/all resistors, NOT
    # like J5/J6's bottom-mount). Spot chosen by querying every existing
    # footprint's real GetBoundingBox(False,False) first (measured, not
    # assumed -- this board already had one real bug from an assumed
    # position, see the VGA-ladder comment above):
    #   J5 x:[17.3,76.8]  y:[30.7,36.8]      J6 x:[17.3,76.8]  y:[65.7,71.8]
    #   J1 x:[63.4,95.3]  y:[-8.4,14.8]      J2 x:[67.1,82.8]  y:[81.2,103.8]
    #   VGA R1-R10 x:[133.3,140.7] y:[16.0,38.0]   SD R11-R14 x:[113.3,128.7] y:[94.0,96.0]
    # The whole strip x>141 is empty at every Y (VGA-ladder column tops out at
    # x=140.71) -- picked x=145, well clear of the ladder with margin to
    # spare, and y=55 (between J5's bottom (36.8) and J6's top (65.7), a band
    # this strip has to itself). The footprint itself is tiny (measured
    # standalone: 3.6mm W x 16.3mm H bounding box), so x=145 (bbox
    # ~143.2-146.8) sits comfortably inside the x>141 clear strip and the
    # board's right edge (150), with room left over for its own identity label.
    joy_ref = next(r for r, c in comps.items() if "PinSocket_1x06" in c["footprint"])
    joy_fp = place_component(board, joy_ref, comps[joy_ref], (145, 55))

    # --------------------------------------------------------------------
    # Silkscreen connectivity labels -- added only after ALL placement is
    # done (bug 2 above), and only after every existing footprint is
    # registered so label collision-avoidance knows about all of them.
    # --------------------------------------------------------------------
    for fp in board.GetFootprints():
        register(fp)
        register(fp.Reference())  # refdes text isn't in GetBoundingBox(False,False)

    # J5/J6 pin-1 markers: queried from the actual pad "1" position, not
    # guessed from a corner. Plain add_note (no clear-search) on purpose --
    # a marker meant to sit right against its own header will always
    # "overlap" that header's own registered bbox.
    #
    # Gotcha caught in this pass' own render check: pad "1" on this
    # footprint sits mid-body (not at a housing corner -- it's a 2x23
    # header rotated 90deg, so pin 1 is the leftmost *column*, not a
    # corner), and the housing is an opaque 3D body in the render. A naive
    # (+1,-1)mm offset landed the marker text *inside* the housing's own
    # bounding box, so the opaque 3D body drew right over it -- invisible
    # in the render despite being present in the file. Fix: anchor just
    # outside the housing's left edge (queried, not guessed) at pin 1's
    # row, right-justified so the text grows away from the connector
    # (the BUG-1 use case for RIGHT justify).
    # add_note_clear here (not plain add_note): the refdes text ("J5"/"J6")
    # sits in the same just-outside-the-housing strip this marker wants, so a
    # fixed -1mm offset landed PIN1 right on top of it (caught by rendering +
    # re-inspecting, not assumed clear). Candidates only vary in X (further
    # left) at the same pad-1 row, still right-justified so text grows away
    # from the connector.
    # J5/J6 are now BOTTOM-mounted (see place_component flip=True above), so
    # these labels describe a part on the back of the board -- they belong on
    # B.Silkscreen, mirrored, or they'd read backwards from that side.
    for ref, fp in (("J5", j5_fp), ("J6", j6_fp)):
        pad1 = fp.FindPadByNumber("1")
        p = pad1.GetPosition()
        px, py = pcbnew.ToMM(p.x), pcbnew.ToMM(p.y)
        housing = _bbox_mm(fp)
        add_note_clear(board, "PIN1", housing[0], py, size=1.0,
                       justify=pcbnew.GR_TEXT_H_ALIGN_RIGHT,
                       candidates=[(-1, 0), (-2.5, 0), (-4, 0), (-5.5, 0), (-1, 2.5), (-1, -2.5)],
                       board_w=W, board_h=H, layer=pcbnew.B_SilkS, mirrored=True)

    # J5/J6 connector-identity labels, placed in the large clear band between
    # the two header rows (J5 bottom ~y=37, J6 top ~y=66 -- confirmed empty
    # of every other footprint via bounding-box query before choosing these
    # anchors).
    # "SD + power" would overstate it: J5 (VB group) only contributes GND to
    # this daughterboard -- the +3V3 rail is drawn entirely from J6, per
    # README Open Item #4 and the netlist. Say so, don't imply J5 sources
    # power too.
    add_note_clear(board, "J5: VB group (SD card, GND only -- +3V3 via J6)", 75, 42,
                    size=1.4, justify=pcbnew.GR_TEXT_H_ALIGN_LEFT, board_w=W, board_h=H,
                    layer=pcbnew.B_SilkS, mirrored=True)
    add_note_clear(board, "J6: VC group (VGA + power)", 75, 60,
                    size=1.6, justify=pcbnew.GR_TEXT_H_ALIGN_LEFT, board_w=W, board_h=H,
                    layer=pcbnew.B_SilkS, mirrored=True)

    # J1 (VGA DE-15) / J2 (microSD) identity labels.
    add_note_clear(board, "VGA (J1)", 65, 18,
                    size=1.4, justify=pcbnew.GR_TEXT_H_ALIGN_LEFT, board_w=W, board_h=H)
    add_note_clear(board, "SD CARD (J2)", 85, 95,
                    size=1.4, justify=pcbnew.GR_TEXT_H_ALIGN_LEFT, board_w=W, board_h=H)

    # J3 (Pmod JSTK2-compatible joystick) identity label -- top-mounted, so
    # front silkscreen (default layer/mirrored, matching J1/J2's labels, not
    # J5/J6's back-silkscreen convention). Anchored just left of the
    # connector (clear of its own tiny 3.6mm-wide bbox) in the same x>141
    # empty strip the connector itself was placed in.
    add_note_clear(board, "JOYSTICK (J3)", 130, 55,
                    size=1.4, justify=pcbnew.GR_TEXT_H_ALIGN_LEFT, board_w=W, board_h=H)

    # Resistor-cluster group labels -- real ref split confirmed above (R1-R10
    # VGA, R11-R14 SD), not blindly assumed from README.
    add_note_clear(board, "VGA LADDER", 133, 14,
                    size=1.3, justify=pcbnew.GR_TEXT_H_ALIGN_LEFT, board_w=W, board_h=H)
    add_note_clear(board, "SD SERIES R", 113, 99,
                    size=1.3, justify=pcbnew.GR_TEXT_H_ALIGN_LEFT, board_w=W, board_h=H)

    board.Save(PCB_OUT)
    print(f"Wrote {PCB_OUT}: {len(comps)} components placed (unrouted).")


if __name__ == "__main__":
    main()
