#!/usr/bin/env python3
# Author: Kyle D. Gilsdorf
"""Generate the mechanically constrained EP4CGX150 passive carrier PCB."""
import os
import re
import subprocess

import pcbnew


HERE = os.path.dirname(os.path.abspath(__file__))
PROJECT = "iadtm_io_board"
BOARD_W = 67.1
BOARD_H = 84.1
HEADER_SPACING = 61.0
PMOD_VGA_HEADER_SPACING = 9 * 2.54
MM = pcbnew.FromMM
TO_MM = pcbnew.ToMM
FOOTPRINT_ROOT = os.path.join(
    os.environ.get("KICAD_STOCK_DATA_HOME", "/usr/share/kicad"),
    "footprints",
)


def footprint_path(library):
    if library == "iolib":
        return os.path.join(HERE, "iolib.pretty")
    return os.path.join(FOOTPRINT_ROOT, f"{library}.pretty")


def export_netlist():
    path = "/tmp/iadtm_carrier.net"
    subprocess.run(
        ["kicad-cli", "sch", "export", "netlist", "-o", path, os.path.join(HERE, f"{PROJECT}.kicad_sch")],
        check=True,
    )
    return path


def sexpression_blocks(text, name):
    marker = re.compile(rf"\({re.escape(name)}(?=\s|\))")
    position = 0
    while position < len(text):
        if text[position] == '"':
            position += 1
            while position < len(text):
                if text[position] == "\\":
                    position += 2
                elif text[position] == '"':
                    position += 1
                    break
                else:
                    position += 1
            continue
        match = marker.match(text, position)
        if not match:
            position += 1
            continue

        start = position
        depth = 1
        in_string = False
        position += 1
        while position < len(text):
            char = text[position]
            if in_string:
                if char == "\\":
                    position += 2
                    continue
                if char == '"':
                    in_string = False
            elif char == '"':
                in_string = True
            elif char == "(":
                depth += 1
            elif char == ")":
                depth -= 1
                if depth == 0:
                    position += 1
                    yield text[start:position]
                    break
            position += 1


def parse_netlist(path):
    text = open(path, encoding="utf-8").read()
    components = []
    for block in sexpression_blocks(text, "comp"):
        reference = re.search(r'\(ref\s+"([^"]+)"\)', block)
        footprint = re.search(r'\(footprint "([^"]+)"\)', block)
        value = re.search(r'\(value "([^"]*)"\)', block)
        datasheet = re.search(r'\(datasheet "([^"]*)"\)', block)
        fields = dict(
            re.findall(
                r'\(property\s+\(name "(Manufacturer|MPN)"\)\s+\(value "([^"]*)"\)\s*\)',
                block,
            )
        )
        if datasheet is not None:
            fields["Datasheet"] = datasheet.group(1)
        if (
            reference is None
            or footprint is None
            or value is None
            or set(fields) != {"Manufacturer", "MPN", "Datasheet"}
        ):
            raise ValueError(f"incomplete component in KiCad netlist: {block[:120]!r}")
        components.append((reference.group(1), footprint.group(1), value.group(1), fields))
    nets = []
    for block in sexpression_blocks(text, "net"):
        name = re.search(r'\(name "([^"]+)"\)', block)
        nodes = re.findall(r'\(node\s+\(ref "([^"]+)"\)\s+\(pin "([^"]+)"\)', block)
        if name:
            nets.append((name.group(1), nodes))
    return components, nets


def add_segment(board, start, end, layer, width=0.15):
    segment = pcbnew.PCB_SHAPE(board)
    segment.SetShape(pcbnew.SHAPE_T_SEGMENT)
    segment.SetStart(pcbnew.VECTOR2I(MM(start[0]), MM(start[1])))
    segment.SetEnd(pcbnew.VECTOR2I(MM(end[0]), MM(end[1])))
    segment.SetLayer(layer)
    segment.SetWidth(MM(width))
    board.Add(segment)


def add_function_icon(board, name, origin):
    icons = {
        "memory": [
            [(0, 0), (3.0, 0), (3.0, 2.2), (0, 2.2), (0, 0)],
            [(0.4, -0.5), (0.4, 0)],
            [(1.2, -0.5), (1.2, 0)],
            [(2.0, -0.5), (2.0, 0)],
            [(2.6, -0.5), (2.6, 0)],
            [(0.4, 2.2), (0.4, 2.7)],
            [(1.2, 2.2), (1.2, 2.7)],
            [(2.0, 2.2), (2.0, 2.7)],
            [(2.6, 2.2), (2.6, 2.7)],
        ],
        "sd": [
            [(0, 0), (1.8, 0), (2.8, 1.0), (2.8, 3.5), (0, 3.5), (0, 0)],
            [(0.5, 2.7), (0.5, 3.3)],
            [(1.0, 2.7), (1.0, 3.3)],
            [(1.5, 2.7), (1.5, 3.3)],
            [(2.0, 2.7), (2.0, 3.3)],
            [(1.8, 0), (1.8, 1.0), (2.8, 1.0)],
        ],
        "uart": [
            [(0, 0), (3.2, 0), (3.2, 1.8), (0, 1.8), (0, 0)],
            [(0.7, 0.5), (2.5, 0.5)],
            [(0.7, 1.0), (1.4, 1.0), (1.4, 1.4), (0.7, 1.4), (0.7, 1.0)],
            [(1.8, 1.0), (2.5, 1.0), (2.5, 1.4), (1.8, 1.4), (1.8, 1.0)],
        ],
        "display": [
            [(0, 0), (3.5, 0), (3.5, 2.3), (0, 2.3), (0, 0)],
            [(1.75, 2.3), (1.75, 2.9)],
            [(0.8, 2.9), (2.7, 2.9)],
        ],
    }
    x, y = origin
    for path in icons[name]:
        for start, end in zip(path, path[1:]):
            add_segment(
                board,
                (x + start[0], y + start[1]),
                (x + end[0], y + end[1]),
                pcbnew.F_SilkS,
            )


def add_outline(board):
    points = [(0, 0), (BOARD_W, 0), (BOARD_W, BOARD_H), (0, BOARD_H), (0, 0)]
    for start, end in zip(points, points[1:]):
        add_segment(board, start, end, pcbnew.Edge_Cuts)


def add_text(board, text, position, layer=pcbnew.F_SilkS, size=1.0, angle=0, mirrored=False):
    item = pcbnew.PCB_TEXT(board)
    item.SetText(text)
    item.SetPosition(pcbnew.VECTOR2I(MM(position[0]), MM(position[1])))
    item.SetLayer(layer)
    item.SetTextSize(pcbnew.VECTOR2I(MM(size), MM(size)))
    item.SetTextThickness(MM(0.15))
    item.SetTextAngle(pcbnew.EDA_ANGLE(angle, pcbnew.DEGREES_T))
    item.SetMirrored(mirrored)
    board.Add(item)


def add_track(board, start, end, net, layer, width=0.25):
    track = pcbnew.PCB_TRACK(board)
    track.SetStart(pcbnew.VECTOR2I(MM(start[0]), MM(start[1])))
    track.SetEnd(pcbnew.VECTOR2I(MM(end[0]), MM(end[1])))
    track.SetWidth(MM(width))
    track.SetLayer(layer)
    track.SetNet(net)
    board.Add(track)


def add_path(board, points, net, layer, width=0.25):
    for start, end in zip(points, points[1:]):
        add_track(board, start, end, net, layer, width)


def add_via(board, position, net, diameter=0.6, drill=0.3):
    via = pcbnew.PCB_VIA(board)
    via.SetPosition(pcbnew.VECTOR2I(MM(position[0]), MM(position[1])))
    via.SetWidth(MM(diameter))
    via.SetDrill(MM(drill))
    via.SetViaType(pcbnew.VIATYPE_THROUGH)
    via.SetNet(net)
    board.Add(via)


def point(item):
    position = item.GetPosition()
    return TO_MM(position.x), TO_MM(position.y)


def add_plane(board, layer, net, name):
    zone = pcbnew.ZONE(board)
    zone.SetLayer(layer)
    zone.SetNet(net)
    zone.SetZoneName(name)
    zone.SetPadConnection(pcbnew.ZONE_CONNECTION_FULL)
    outline = pcbnew.SHAPE_LINE_CHAIN()
    for x, y in ((0.6, 0.6), (BOARD_W - 0.6, 0.6), (BOARD_W - 0.6, BOARD_H - 0.6), (0.6, BOARD_H - 0.6)):
        outline.Append(pcbnew.VECTOR2I(MM(x), MM(y)))
    outline.SetClosed(True)
    zone.Outline().AddOutline(outline)
    board.Add(zone)


def route_signals(board, footprints):
    pads_by_net = {}
    for footprint in footprints.values():
        for item in footprint.Pads():
            if item.GetNetCode():
                pads_by_net.setdefault(item.GetNetCode(), []).append((footprint.GetReference(), item))

    routed = 0
    for items in pads_by_net.values():
        if len(items) != 2:
            continue
        core_item = next(((reference, item) for reference, item in items if reference in ("CN1", "CN2")), None)
        if core_item is None:
            continue
        target_item = next(entry for entry in items if entry != core_item)
        core_ref, core_pad = core_item
        target_ref, target_pad = target_item
        core_pin = int(core_pad.GetNumber())
        core_x, core_y = point(core_pad)
        target_x, target_y = point(target_pad)
        offset_y = core_y + 1.27

        if target_ref == "CN6" and core_pin == 21:
            add_path(
                board,
                [(core_x, core_y), (66.3, core_y), (66.3, 26.81), (target_x, 26.81), (target_x, target_y)],
                core_pad.GetNet(),
                pcbnew.F_Cu,
            )
        elif target_ref == "CN6":
            via = (target_x, 8.0)
            add_track(board, (target_x, target_y), via, core_pad.GetNet(), pcbnew.F_Cu)
            add_via(board, via, core_pad.GetNet())
            add_path(
                board,
                [(core_x, core_y), (66.3, core_y), (66.3, 31.89), (target_x, 31.89), via],
                core_pad.GetNet(),
                pcbnew.B_Cu,
            )
        elif target_ref == "CN8" and core_pin % 2:
            lane_x = 59.2 + 0.65 * ((core_pin - 41) // 2)
            via = (lane_x, target_y)
            add_path(
                board,
                [(core_x, core_y), (core_x, core_y + 1.27), (lane_x, core_y + 1.27), via],
                core_pad.GetNet(),
                pcbnew.B_Cu,
            )
            add_via(board, via, core_pad.GetNet())
            add_track(board, via, (target_x, target_y), core_pad.GetNet(), pcbnew.F_Cu)
        elif target_ref == "CN8":
            # HSYNC (pin 42) and VSYNC (pin 44) land on J3.12 / J3.11, the top two far-column
            # pads. Each drops down its own F.Cu lane between the header and the B.Cu lanes
            # above, then enters from above (pad 2) or between rows 0 and 1 (pad 4).
            lane_x, entry_y = (60.8, target_y - 1.27) if core_pin == 42 else (61.5, target_y - 1.27)
            jog_y = core_y + 1.27
            if core_pin == 42:
                points = [(core_x, core_y), (core_x, jog_y), (lane_x, jog_y), (lane_x, entry_y),
                          (target_x, entry_y), (target_x, target_y)]
            else:
                points = [(core_x, core_y), (core_x, jog_y), (lane_x, jog_y), (lane_x, entry_y),
                          (target_x + 1.6, entry_y), (target_x, target_y)]
            add_path(board, points, core_pad.GetNet(), pcbnew.F_Cu, 0.2)
        elif core_ref == "CN1" and core_pin % 2 and target_ref != "CN4":
            add_path(board, [(core_x, core_y), (target_x, target_y)], core_pad.GetNet(), pcbnew.F_Cu)
        elif core_ref == "CN1" and core_pin % 2:
            # CN4 odd pins (inner header row) go to its far column: straight along the row on
            # B.Cu, then up through a via just beyond the far column.
            via = (target_x + 2.2, core_y)
            add_path(board, [(core_x, core_y), via], core_pad.GetNet(), pcbnew.B_Cu)
            add_via(board, via, core_pad.GetNet())
            add_path(board, [via, (target_x, target_y)], core_pad.GetNet(), pcbnew.F_Cu)
        elif target_ref == "CN4":
            # CN4 even pins (outer header row) go to its near column on F.Cu, passing between
            # the inner header pads half a pitch below the row.
            add_path(
                board,
                [(core_x, core_y), (core_x, offset_y), (target_x, offset_y), (target_x, target_y)],
                core_pad.GetNet(),
                pcbnew.F_Cu,
            )
        elif core_ref == "CN1":
            via = (target_x + 2.2, offset_y)
            add_path(board, [(target_x, target_y), via], core_pad.GetNet(), pcbnew.F_Cu)
            add_via(board, via, core_pad.GetNet())
            add_path(board, [(core_x, core_y), (core_x, offset_y), via], core_pad.GetNet(), pcbnew.B_Cu)
        elif core_pin % 2:
            bend = (target_x - 2.2, offset_y)
            add_path(
                board,
                [(core_x, core_y), (core_x, offset_y), bend, (target_x, target_y)],
                core_pad.GetNet(),
                pcbnew.F_Cu,
            )
        else:
            via = (target_x - 2.2, target_y)
            add_path(board, [(target_x, target_y), via], core_pad.GetNet(), pcbnew.F_Cu)
            add_via(board, via, core_pad.GetNet())
            add_path(board, [via, (core_x, core_y)], core_pad.GetNet(), pcbnew.B_Cu)
        routed += 1
    return routed


def fanout_power_pad(board, item, reference):
    x, y = point(item)
    direction = 1 if x < BOARD_W / 2 else -1
    y_offset = 0 if reference in ("CN3", "CN4") else 0.9
    via = (x + direction * 1.8, y + y_offset)
    add_path(board, [(x, y), via], item.GetNet(), pcbnew.F_Cu, 0.5)
    add_via(board, via, item.GetNet())


def route_power(board, footprints):
    gnd = board.FindNet("GND")
    rail = board.FindNet("+3V3")
    vin = board.FindNet("VIN")

    for reference in ("CN3", "CN4", "CN5", "CN6", "CN7", "CN8"):
        for item in footprints[reference].Pads():
            if item.GetNetCode() in (gnd.GetNetCode(), rail.GetNetCode()):
                fanout_power_pad(board, item, reference)

    u1 = footprints["U1"]
    c1 = footprints["C1"]
    c3 = footprints["C3"]
    c4 = footprints["C4"]

    # U1 (SOT-223 LDO): pin 1 GND, pin 2 and the tab +3V3, pin 3 VIN. The tab carries the
    # heat, so it gets a wide trace to the output capacitors and several plane vias.
    tab = point(pad(u1, 2))
    for item in u1.Pads():
        if item.GetNumber() == "2" and item.GetSize().y > MM(3.0):
            tab = point(item)
    out_pin = min((point(item) for item in u1.Pads() if item.GetNumber() == "2"), key=lambda xy: xy[0])
    output_bus = [(46.0, 72.5), (46.0, 78.5)]
    add_path(board, [out_pin, tab], rail, pcbnew.F_Cu, 0.6)
    add_path(board, [tab, (46.0, tab[1])], rail, pcbnew.F_Cu, 1.5)
    add_path(board, output_bus, rail, pcbnew.F_Cu, 1.0)
    add_path(board, [point(pad(c3, 1)), output_bus[0]], rail, pcbnew.F_Cu, 1.0)
    add_path(board, [point(pad(c4, 1)), output_bus[1]], rail, pcbnew.F_Cu, 1.0)
    for via in ((43.5, tab[1]), (43.5, tab[1] - 1.3), (43.5, tab[1] + 1.3)):
        add_via(board, via, rail, 0.8, 0.4)
        add_path(board, [(tab[0], via[1]), via], rail, pcbnew.F_Cu, 0.8)

    gnd_pin = point(pad(u1, 1))
    gnd_via = (gnd_pin[0] - 2.4, gnd_pin[1])
    add_path(board, [gnd_pin, gnd_via], gnd, pcbnew.F_Cu, 0.8)
    add_via(board, gnd_via, gnd, 0.8, 0.4)
    c1_gnd = point(pad(c1, 2))
    add_path(board, [c1_gnd, (c1_gnd[0], c1_gnd[1] - 2.2)], gnd, pcbnew.F_Cu, 0.8)
    add_via(board, (c1_gnd[0], c1_gnd[1] - 2.2), gnd, 0.8, 0.4)
    for capacitor in (c3, c4):
        x, y = point(pad(capacitor, 2))
        add_path(board, [(x, y), (x + 1.5, y)], gnd, pcbnew.F_Cu, 0.8)
        add_via(board, (x + 1.5, y), gnd, 0.8, 0.4)

    bus_y = 82.2
    left = point(pad(footprints["CN1"], 64))
    right = point(pad(footprints["CN2"], 63))
    add_path(board, [(left[0], bus_y), (right[0], bus_y)], vin, pcbnew.F_Cu, 0.8)
    for reference in ("CN1", "CN2"):
        for pin_number in (63, 64):
            header_pad = point(pad(footprints[reference], pin_number))
            add_path(board, [header_pad, (header_pad[0], bus_y)], vin, pcbnew.F_Cu, 0.8)
    add_path(board, [point(pad(c1, 1)), (point(pad(c1, 1))[0], bus_y)], vin, pcbnew.F_Cu, 0.8)
    add_path(board, [point(pad(u1, 3)), point(pad(c1, 1))], vin, pcbnew.F_Cu, 0.8)
    tp1 = point(pad(footprints["TP1"], 1))
    add_path(board, [tp1, (tp1[0], bus_y)], vin, pcbnew.F_Cu, 0.8)

    add_plane(board, pcbnew.In1_Cu, gnd, "GND_PLANE")
    add_plane(board, pcbnew.In2_Cu, rail, "3V3_PLANE")


def pad(footprint, number):
    return next(item for item in footprint.Pads() if item.GetNumber() == str(number))


def move_pad_to(footprint, number, target):
    position = pad(footprint, number).GetPosition()
    footprint.Move(pcbnew.VECTOR2I(MM(target[0]) - position.x, MM(target[1]) - position.y))


def load_footprints(board, components):
    footprints = {}
    for reference, identifier, value, fields in components:
        library, name = identifier.split(":", 1)
        footprint = pcbnew.FootprintLoad(footprint_path(library), name)
        if footprint is None:
            raise FileNotFoundError(identifier)
        footprint.SetFPID(pcbnew.LIB_ID(library, name))
        footprint.SetReference(reference)
        footprint.SetValue(value)
        for field_name, field_value in fields.items():
            footprint.SetField(field_name, field_value)
            footprint.GetField(field_name).SetVisible(False)
        board.Add(footprint)
        footprints[reference] = footprint
    return footprints


def assign_nets(board, footprints, nets):
    assigned = 0
    for name, nodes in nets:
        net = pcbnew.NETINFO_ITEM(board, name)
        board.Add(net)
        for reference, pin_number in nodes:
            # Every pad with the pin number gets the net (a SOT-223 tab shares pin 2's number).
            targets = [item for item in footprints[reference].Pads() if item.GetNumber() == pin_number]
            if not targets:
                raise ValueError(f"{reference} has no pad {pin_number}")
            for target in targets:
                target.SetNet(net)
            assigned += 1
    return assigned


def place_bottom_header(footprint, pin1):
    footprint.SetPosition(pcbnew.VECTOR2I(MM(20), MM(20)))
    footprint.SetOrientationDegrees(0)
    footprint.Flip(footprint.GetPosition(), False)
    move_pad_to(footprint, 1, pin1)


def place_top_by_pin1(footprint, pin1, angle=0):
    footprint.SetPosition(pcbnew.VECTOR2I(MM(20), MM(20)))
    footprint.SetOrientationDegrees(angle)
    move_pad_to(footprint, 1, pin1)


def place_footprints(footprints):
    row_1_y = (BOARD_H - 31 * 2.54) / 2
    left_center = (BOARD_W - HEADER_SPACING) / 2
    right_center = left_center + HEADER_SPACING

    place_bottom_header(footprints["CN1"], (left_center + 1.27, row_1_y))
    place_bottom_header(footprints["CN2"], (right_center + 1.27, row_1_y))

    row_y = lambda pin_number: row_1_y + ((pin_number - 1) // 2) * 2.54
    place_top_by_pin1(footprints["CN3"], (9.0, row_y(7)))
    place_top_by_pin1(footprints["CN4"], (12.0, row_y(49)))
    place_top_by_pin1(footprints["CN5"], (59.0, row_y(7)))
    place_top_by_pin1(footprints["CN6"], (39.5, 5.3), angle=90)
    vga_j2_y = row_y(29)
    place_top_by_pin1(footprints["CN7"], (59.0, vga_j2_y))
    place_top_by_pin1(footprints["CN8"], (59.0, vga_j2_y + PMOD_VGA_HEADER_SPACING))

    positions = {
        "U1": (37.5, 76.0),
        "C1": (30.0, 78.5),
        "C3": (48.0, 72.5),
        "C4": (48.0, 78.5),
        "TP1": (23.0, 68.0),
        "TP2": (33.5, 68.0),
        "TP3": (44.0, 68.0),
    }
    for reference, position in positions.items():
        footprints[reference].SetPosition(pcbnew.VECTOR2I(MM(position[0]), MM(position[1])))
    footprints["C1"].SetOrientationDegrees(180)   # VIN pad toward U1 pin 3
    for footprint in footprints.values():
        footprint.Reference().SetVisible(False)


def configure_board(board):
    board.SetCopperLayerCount(4)
    settings = board.GetDesignSettings()
    settings.m_MinClearance = MM(0.2)
    settings.m_TrackMinWidth = MM(0.2)
    settings.m_ViasMinSize = MM(0.6)
    settings.m_MinThroughDrill = MM(0.3)


def validate_placement(footprints, assigned):
    if assigned == 0:
        raise ValueError("no schematic nets were assigned")
    centers = []
    for reference in ("CN1", "CN2"):
        p1 = pad(footprints[reference], 1).GetPosition()
        p2 = pad(footprints[reference], 2).GetPosition()
        centers.append((TO_MM(p1.x + p2.x) / 2, TO_MM(p1.y + p2.y) / 2))
        if not footprints[reference].IsFlipped():
            raise ValueError(f"{reference} must be bottom-mounted")
    spacing = abs(centers[1][0] - centers[0][0])
    if abs(spacing - HEADER_SPACING) > 0.01:
        raise ValueError(f"header spacing is {spacing:.3f} mm")
    for reference in ("CN3", "CN4", "CN5", "CN6", "CN7", "CN8", "U1"):
        if footprints[reference].IsFlipped():
            raise ValueError(f"{reference} must be top-mounted")
    _, uart_y = point(pad(footprints["CN6"], 1))
    if uart_y > 6.0:
        raise ValueError(f"CN6 UART socket is not at the top board edge: y={uart_y:.3f} mm")
    vga_j2 = point(pad(footprints["CN7"], 1))
    vga_j3 = point(pad(footprints["CN8"], 1))
    if abs(vga_j2[0] - vga_j3[0]) > 0.01:
        raise ValueError("CN7/CN8 VGA socket pin-1 columns are not aligned")
    vga_spacing = abs(vga_j3[1] - vga_j2[1])
    if abs(vga_spacing - PMOD_VGA_HEADER_SPACING) > 0.01:
        raise ValueError(f"CN7/CN8 VGA spacing is {vga_spacing:.3f} mm")
    for reference in ("CN3", "CN4", "CN5", "CN6", "CN7", "CN8"):
        box = footprints[reference].GetBoundingBox(False, False)
        if box.GetLeft() < 0 or box.GetTop() < 0 or box.GetRight() > MM(BOARD_W) or box.GetBottom() > MM(BOARD_H):
            raise ValueError(f"{reference} extends beyond the carrier outline")


def main():
    components, nets = parse_netlist(export_netlist())
    board = pcbnew.NewBoard(os.path.join(HERE, f"{PROJECT}.kicad_pcb"))
    configure_board(board)
    add_outline(board)
    footprints = load_footprints(board, components)
    assigned = assign_nets(board, footprints, nets)
    place_footprints(footprints)
    validate_placement(footprints, assigned)
    routed = route_signals(board, footprints)
    route_power(board, footprints)
    add_text(board, "IADTM EP4CGX150 MODULE CARRIER", (18.0, 1.2), size=1.1)
    add_function_icon(board, "memory", (20.5, 26.4))
    add_text(board, "SDR SDRAM", (29.5, 28.0), size=0.9)
    add_function_icon(board, "sd", (20.5, 54.8))
    add_text(board, "microSD", (27.5, 57.0), size=0.9)
    add_function_icon(board, "memory", (43.0, 12.5))
    add_text(board, "SF3 SPI FLASH", (48.0, 14.0), size=0.8)
    add_function_icon(board, "uart", (20.5, 10.4))
    add_text(board, "USB UART", (27.0, 11.6), size=0.8)
    add_function_icon(board, "display", (42.5, 43.1))
    add_text(board, "VGA J2", (50.0, 44.7), size=0.8)
    add_function_icon(board, "display", (34.5, 59.4))
    add_text(board, "VGA J3", (42.0, 61.0), size=0.8)
    add_text(board, "VIN", (23.0, 64.5), size=0.8)
    add_text(board, "3V3", (33.5, 64.5), size=0.8)
    add_text(board, "GND", (44.0, 64.5), size=0.8)
    add_text(board, "CN1 / J5 (U5)", (7.5, 42.0), layer=pcbnew.B_SilkS, size=0.9, angle=90, mirrored=True)
    add_text(board, "CN2 / J4 (U4)", (59.6, 42.0), layer=pcbnew.B_SilkS, size=0.9, angle=90, mirrored=True)
    pcbnew.ZONE_FILLER(board).Fill(board.Zones())
    pcbnew.SaveBoard(os.path.join(HERE, f"{PROJECT}.kicad_pcb"), board)
    print(
        f"generated {BOARD_W} x {BOARD_H} mm carrier: {len(footprints)} footprints, "
        f"{len(nets)} nets, {assigned} pads assigned, {routed} signal nets routed"
    )


if __name__ == "__main__":
    main()