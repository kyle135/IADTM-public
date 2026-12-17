#!/usr/bin/env python3
# Author: Kyle D. Gilsdorf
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
PMOD_VGA_HEADER_SPACING = 9 * 2.54
CORE_HEADER_ROW_SPACING = 16 * 2.54
CORE_J5_POS = (65, 30)
CORE_J6_POS = (CORE_J5_POS[0], CORE_J5_POS[1] + CORE_HEADER_ROW_SPACING)
CORE_J4_POS = (CORE_J5_POS[0], CORE_J5_POS[1] + 3 * 2.54)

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

def add_note_clear(board, txt, ax, ay, size=1.3, candidates=None, justify=None,
                   board_w=150.0, board_h=110.0, layer=None, mirrored=False,
                   angle=0):
    if candidates is None:
        h = size * 1.5
        candidates = [(0, -h), (0, h), (0, 2*h), (0, -2*h), (3, -h), (3, h), (-3, -h), (-3, h), (0, 3*h)]
    t = pcbnew.PCB_TEXT(board)
    t.SetText(txt)
    t.SetLayer(layer if layer is not None else pcbnew.F_SilkS)
    t.SetTextSize(pcbnew.VECTOR2I(MM(size), MM(size)))
    if angle:
        t.SetTextAngle(pcbnew.EDA_ANGLE(angle, pcbnew.DEGREES_T))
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
# Placement -- simple grid, readable not routed. J4/J5/J6 mate with the core
# board below; all other connectors are top-mounted sockets for external
# modules.
# ----------------------------------------------------------------------------
PLACEMENT = {
    "J4": (*CORE_J4_POS, 0),
    "J5": (*CORE_J5_POS, 90),
    "J6": (*CORE_J6_POS, 90),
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
    W, H = 110.0, 96.0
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
    # J4/J5/J6 are the mating headers that plug into the core board below --
    # this daughterboard mounts UPSIDE DOWN, so they must be BOTTOM-mounted
    # (pins facing down into the core board's receptacles), matching the
    # sibling CGX150 project's io_board convention for its own mating
    # connectors. SDRAM and the low-speed module sockets stay top-mounted.
    j5_fp = place_component(board, "J5", comps["J5"], CORE_J5_POS, rot_deg=90, flip=True)
    j6_fp = place_component(board, "J6", comps["J6"], CORE_J6_POS, rot_deg=90, flip=True)
    j4_fp = place_component(board, "J4", comps["J4"], CORE_J4_POS, flip=True)

    socket_positions = {
        # Tang is horizontal in the clear channel between J5/J6. Its pin-1
        # end stops just left of the vertical J4 mating header.
        "J1": (58, (CORE_J5_POS[1] + CORE_J6_POS[1]) / 2),
        "J2": (96, 21),    # SD card, outward-facing at upper-right edge
        "J3": (99, 92),    # UART, outward-facing at lower-right edge
        # The Pmod-VGA is one rigid PCB: J2/J3 are parallel, vertically
        # stacked, pin-1 aligned, and nine 2.54 mm pitches apart. Place its
        # sockets at the right edge so the module body/DB15 overhangs outward.
        "J7": (96, 46),
        "J8": (96, 46 + PMOD_VGA_HEADER_SPACING),
    }
    socket_rotations = {
        "J1": 270,
        "J2": 180,
        "J3": 180,
        "J7": 180,
        "J8": 180,
    }
    sockets = {}
    for ref, pos in socket_positions.items():
        sockets[ref] = place_component(
            board, ref, comps[ref], pos, rot_deg=socket_rotations.get(ref, 0)
        )
    j7_pad1 = sockets["J7"].FindPadByNumber("1").GetPosition()
    j8_pad1 = sockets["J8"].FindPadByNumber("1").GetPosition()
    assert j7_pad1.x == j8_pad1.x
    assert abs(pcbnew.ToMM(j8_pad1.y - j7_pad1.y) - PMOD_VGA_HEADER_SPACING) < 0.001
    for core_header in (j4_fp, j5_fp, j6_fp):
        assert not _overlaps(_bbox_mm(sockets["J1"]), _bbox_mm(core_header), margin=0)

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
    for ref, fp in (("J4", j4_fp), ("J5", j5_fp), ("J6", j6_fp)):
        pad1 = fp.FindPadByNumber("1")
        p = pad1.GetPosition()
        px, py = pcbnew.ToMM(p.x), pcbnew.ToMM(p.y)
        housing = _bbox_mm(fp)
        add_note_clear(board, "PIN1", housing[0], py, size=1.0,
                       justify=pcbnew.GR_TEXT_H_ALIGN_RIGHT,
                       candidates=[(-1, 0), (-2.5, 0), (-4, 0), (-5.5, 0), (-1, 2.5), (-1, -2.5)],
                       board_w=W, board_h=H, layer=pcbnew.B_SilkS, mirrored=True)

    socket_labels = {
        "J1": "TANG SDRAM 32MB",
        "J2": "SD CARD",
        "J3": "UART",
        "J7": "VGA R/B",
        "J8": "VGA G/SYNC",
    }
    label_anchors = {
        "J1": (8, 42),
        "J2": (90.5, 14.7),
        "J3": (90.5, 85.5),
        "J7": (90.5, 39.7),
        "J8": (90.5, 62.5),
    }
    for ref, text in socket_labels.items():
        x, y = label_anchors[ref]
        is_edge_socket = ref in ("J2", "J3", "J7", "J8")
        add_note_clear(board, f"{ref} {text}", x, y,
                       size=1.2,
                       justify=(pcbnew.GR_TEXT_H_ALIGN_CENTER
                                if is_edge_socket
                                else pcbnew.GR_TEXT_H_ALIGN_LEFT),
                       candidates=[(0, 0)] if is_edge_socket else None,
                       board_w=W, board_h=H,
                       angle=90 if is_edge_socket else 0)

    for x1, y1, x2, y2 in (
        (88.5, 5.0, 109.5, 24.3),    # SD card
        (88.5, 30.0, 109.5, 72.2),   # rigid Pmod-VGA pair
        (88.5, 76.0, 109.5, 95.5),   # UART
    ):
        module_outline = pcbnew.PCB_SHAPE(board)
        module_outline.SetShape(pcbnew.SHAPE_T_RECT)
        module_outline.SetStart(pcbnew.VECTOR2I(MM(x1), MM(y1)))
        module_outline.SetEnd(pcbnew.VECTOR2I(MM(x2), MM(y2)))
        module_outline.SetLayer(pcbnew.F_SilkS)
        module_outline.SetWidth(MM(0.25))
        board.Add(module_outline)

    board.Save(PCB_OUT)
    print(f"Wrote {PCB_OUT}: {len(comps)} components placed (unrouted).")


if __name__ == "__main__":
    main()
