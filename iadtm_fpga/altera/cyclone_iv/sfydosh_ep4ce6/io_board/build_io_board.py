#!/usr/bin/env python3
# Author: Kyle D. Gilsdorf
"""
Build the EP4CE6 core board's passive module carrier KiCad 9 project: root
sheet (J4 2x12 plus J5/J6 2x23 breakout connectors, exactly as silkscreened)
plus sockets for external Sipeed Tang 32 MB SDRAM, iCESugar SD-card, VGA, and
UART modules.

Run with KiCad's bundled python:
  "C:\\Program Files\\KiCad\\9.0\\bin\\python.exe" build_io_board.py
Also runs fine under any system python3 -- nothing below touches pcbnew.
"""
import os
from IADTM.iadtm_fpga.altera.rzrd_cyclone_iv_ep4ce6.cyclone_iv_ep4ce6_io_board.gen_io_board import (HERE, PROJECT, ROOT_UUID, U, SymDef, Sheet, RootSheet,
                           HEADERS,
                           write_symbol_lib, write_sym_lib_table)

# --------------------------------------------------------------------------- #
#  Reference designators (unique across the whole project)
# --------------------------------------------------------------------------- #
_RP = {}
_RESERVED = {"J": {4, 5, 6}}   # Fixed core-board breakout connectors
def ref(prefix):
    n = _RP.get(prefix, 0) + 1
    while n in _RESERVED.get(prefix, ()):
        n += 1
    _RP[prefix] = n
    return f"{prefix}{n}"

# --------------------------------------------------------------------------- #
#  Cached symbol kinds
# --------------------------------------------------------------------------- #
_KIND = {}
def kind(name, factory):
    if name not in _KIND:
        _KIND[name] = factory()
    return _KIND[name]

def box(name, ref_prefix, left, right, width=25.4):
    return kind(name, lambda: SymDef(name, ref_prefix, left, right, width=width))

FP_HDR2X23 = "Connector_PinSocket_2.54mm:PinSocket_2x23_P2.54mm_Vertical"
FP_HDR2X12 = "Connector_PinSocket_2.54mm:PinSocket_2x12_P2.54mm_Vertical"
FP_SDRAM_2X20 = "Connector_PinHeader_2.54mm:PinHeader_2x20_P2.54mm_Vertical"
FP_PMOD_2X6 = "Connector_PinSocket_2.54mm:PinSocket_2x06_P2.54mm_Vertical"
FP_PMOD_VGA = "Connector_PinSocket_2.54mm:PinSocket_2x06_P2.54mm_Horizontal"
FP_PMOD_1X6 = "Connector_PinSocket_2.54mm:PinSocket_1x06_P2.54mm_Vertical"
FP_PMOD_1X6_HORIZONTAL = "Connector_PinSocket_2.54mm:PinSocket_1x06_P2.54mm_Horizontal"

# --------------------------------------------------------------------------- #
#  Grid placer (placement is for readability only; connectivity is by label)
# --------------------------------------------------------------------------- #
class Placer:
    def __init__(self, sheet, x0=70.0, y0=40.0, colw=90.0, ymax=260.0):
        self.s = sheet; self.x = x0; self.y = y0; self.x0 = x0
        self.colw = colw; self.ymax = ymax
    def newcol(self):
        self.x += self.colw; self.y = 40.0
    def add(self, symdef, value, netmap, prefix=None, fp=""):
        h = symdef.height
        if self.y + h > self.ymax:
            self.newcol()
        cy = self.y + h / 2.0
        r = ref(prefix or symdef.ref_prefix)
        self.s.place(symdef, r, value, (self.x, cy), footprint=fp, netmap=netmap)
        self.y += h + 12.0
        return r
    def note(self, txt):
        self.s.text(txt, (self.x0 - 25.0, self.ymax + 8.0), size=2.0)

# --------------------------------------------------------------------------- #
#  Passive module signal allocation. SDRAM uses all 24 J6 FPGA I/O and 14 J5
#  FPGA I/O. SD-card uses six J5 I/O and UART uses two. Module power comes
#  from J6's fixed +3V3/GND pins.
# --------------------------------------------------------------------------- #
J6 = HEADERS["J6"]     # 24 spare FPGA pins (12 top row + 12 bottom row)
J5 = HEADERS["J5"]     # 25 spare FPGA pins (13 top row + 12 bottom row)

SD_PINS = dict(zip(("DAT3", "CLK", "DAT1", "DAT0", "CMD", "DAT2"), J5[:6]))
UART_PINS = {"RXD": J5[8], "TXD": J5[9]}

# Right-side 2x12 header, top to bottom as printed on the core module. The
# first seven rows provide the 14 signals needed by the iCESugar VGA module.
J4_PAIRS = [
    (105, 106), (103, 104), (100, 101), (98, 99), (85, 86), (77, 83),
    (76, 28), (30, 31), (32, 33), (34, None), ("GND", "GND"),
    ("GND", "GND"),
]
VGA_PINS = dict(zip(
    ("R0", "R1", "R2", "R3", "B3", "B2", "B1", "B0",
     "G0", "G1", "G2", "G3", "VSYNC", "HSYNC"),
    [pin for pair in J4_PAIRS[:7] for pin in pair],
))

# Tang SDRAM 2x20 P1 pinout. The 32 MB module is assumed pin-compatible with
# the repository's verified Tang SDRAM V1.1 map; verify the module revision
# before fabrication. P1.11 is VIN and P1.12 is GND, leaving 38 FPGA signals.
SDRAM_MODULE_SIGNALS = {
    1: "DQ0", 2: "DQ1", 3: "DQ2", 4: "DQ3",
    5: "DQ4", 6: "DQ5", 7: "DQ6", 8: "DQ7",
    9: "DQ15", 10: "DQ14", 13: "DQ13", 14: "DQ12",
    15: "DQ11", 16: "DQ10", 17: "DQ9", 18: "DQ8",
    19: "A12", 20: "CLK", 21: "A9", 22: "A11",
    23: "A7", 24: "A8", 25: "A5", 26: "A6",
    27: "WE_N", 28: "A4", 29: "LDM", 30: "UDM",
    31: "CAS_N", 32: "RAS_N", 33: "CS_N", 34: "BA0",
    35: "BA1", 36: "A10", 37: "A0", 38: "A1",
    39: "A2", 40: "A3",
}
SDRAM_FPGA_POOL = J6 + J5[10:24]
assert len(SDRAM_MODULE_SIGNALS) == len(SDRAM_FPGA_POOL) == 38
SDRAM_PINS = dict(zip(SDRAM_MODULE_SIGNALS.values(), SDRAM_FPGA_POOL))
# Fixed-rail labels this daughterboard actually taps for its own power -- every
# physical pin sharing one of these labels is the same electrical net on the
# real board (multiple pins broken out per rail for current capacity), so
# tying them all to one net name here is correct, not a simplification.
POWERED_LABELS = {"+3V3": "+3V3", "GND": "GND"}

def net_for(pin):
    return f"J_{pin}"

# --------------------------------------------------------------------------- #
#  J5 / J6 header connectors (root sheet)
# --------------------------------------------------------------------------- #
def place_header(sheet, conn_name, top_row, bot_row, used_pins, at):
    """top_row/bot_row: list of (label, fpga_pin_or_None) for the 23 physical
    columns, top-to-bottom order as silkscreened. used_pins: {fpga_pin: net}
    for whichever ones this daughterboard actually wires up by FPGA pin
    number; any position whose label is in POWERED_LABELS is additionally
    (or instead) tied to that shared rail net. Everything else renders as a
    labeled-but-unconnected pin (honest: genuinely not used)."""
    left = [(str(i + 1), label) for i, (label, _) in enumerate(top_row)]
    right = [(str(i + 1 + len(top_row)), label) for i, (label, _) in enumerate(bot_row)]
    sd = box(f"HDR2.54_2X23_{conn_name}", "J", left, right, width=38.0)
    netmap = {}
    for i, (label, pin) in enumerate(top_row + bot_row):
        num = str(i + 1)
        if label in POWERED_LABELS:
            netmap[num] = POWERED_LABELS[label]
        elif pin in used_pins:
            netmap[num] = used_pins[pin]
    sheet.place(sd, conn_name, "HDR2.54-2X23P (core board silkscreen: J5/J6)", at,
                footprint=FP_HDR2X23,
                netmap=netmap)

def build_root_headers(root):
    j6_top = [("VC", None), ("VC", None), ("VC", None), ("VC", None)]
    j6_top += [(str(p), p) for p in [144, 142, 138, 136, 133, 129, 127, 125, 121, 119, 113, 111]]
    j6_top += [("+5V", None), ("+5V", None), ("+3V3", None), ("+3V3", None), ("+2V5", None), ("+2V5", None), ("GND", None)]
    j6_bot = [("VC_SEL_3V3", None), ("VC_SEL_2V5", None), ("VC_SEL_1V8", None), ("VC_SEL_1V2", None)]
    j6_bot += [(str(p), p) for p in [143, 141, 137, 135, 132, 128, 126, 124, 120, 115, 112, 110]]
    j6_bot += [("+5V", None), ("+5V", None), ("+3V3", None), ("+3V3", None), ("+2V5", None), ("+2V5", None), ("GND", None)]

    j5_top = [("VB_SEL_1V2", None), ("VB_SEL_1V8", None), ("VB_SEL_2V5", None), ("VB_SEL_3V3", None)]
    j5_top += [(str(p), p) for p in [38, 42, 44, 49, 51, 53, 55, 59, 64, 66, 68, 70, 72]]
    j5_top += [("+1V8", None), ("+1V8", None), ("+1V2", None), ("+1V2", None), ("GND", None), ("GND", None)]
    j5_bot = [("VB", None), ("VB", None), ("VB", None), ("VB", None)]
    j5_bot += [(str(p), p) for p in [39, 43, 46, 50, 52, 54, 58, 60, 65, 67, 69, 71]]
    j5_bot += [("NC", None), ("+1V8", None), ("+1V8", None), ("+1V2", None), ("+1V2", None), ("GND", None), ("GND", None)]

    used_j6 = {pin: net_for(pin) for pin in SDRAM_PINS.values()}
    place_header(root, "J6", j6_top, j6_bot, used_j6, (100.0, 130.0))

    used_j5 = {pin: net_for(pin) for pin in
               (list(SD_PINS.values()) + list(UART_PINS.values()) +
                list(SDRAM_PINS.values()))}
    place_header(root, "J5", j5_top, j5_bot, used_j5, (260.0, 130.0))

    j4_left = [(str(2 * row + 1), str(pair[0]))
               for row, pair in enumerate(J4_PAIRS)]
    j4_right = [(str(2 * row + 2), str(pair[1]))
                for row, pair in enumerate(J4_PAIRS)]
    j4 = box("HDR2.54_2X12_J4", "J", j4_left, j4_right, width=25.4)
    j4_netmap = {}
    for row, pair in enumerate(J4_PAIRS):
        for column, pin in enumerate(pair):
            pad = str(2 * row + column + 1)
            if pin == "GND":
                j4_netmap[pad] = "GND"
            elif pin in VGA_PINS.values():
                j4_netmap[pad] = net_for(pin)
    root.place(j4, "J4", "HDR2.54-2X12P (right-side core header)",
               (390.0, 130.0), footprint=FP_HDR2X12, netmap=j4_netmap)

# --------------------------------------------------------------------------- #
#  Passive Pmod sockets
# --------------------------------------------------------------------------- #
def sheet_pmods(uid):
    sh = Sheet("pmods", "pmods.kicad_sch", uid)
    p = Placer(sh, colw=110.0)
    p.note("Passive carrier only: SDRAM, SD-card, VGA, and UART circuitry stays on")
    p.note("the external Pmod modules. All sockets use J6 fixed +3V3/GND power.")

    sdram_2x20 = box("TANG_SDRAM_2X20", "J",
                      [(str(pin), f"P1.{pin}") for pin in range(1, 21)],
                      [(str(pin), f"P1.{pin}") for pin in range(21, 41)],
                      width=30.0)
    pmod_2x6 = box("PMOD_2X6", "J",
                    [(str(pin), f"P{pin}") for pin in range(1, 7)],
                    [(str(pin), f"P{pin}") for pin in range(7, 13)])
    pmod_1x6 = box("PMOD_1X6", "J",
                    [("1", "P1"), ("2", "P2"), ("3", "P3")],
                    [("4", "P4"), ("5", "GND"), ("6", "VCC")])

    sdram_netmap = {
        str(module_pin): net_for(SDRAM_PINS[signal])
        for module_pin, signal in SDRAM_MODULE_SIGNALS.items()
    }
    sdram_netmap.update({"11": "+3V3", "12": "GND"})
    p.add(sdram_2x20, "Sipeed Tang SDRAM 32 MB", sdram_netmap,
          fp=FP_SDRAM_2X20)
    p.add(pmod_2x6, "iCESugar Pmod-SDCARD v1.0", {
        "1": net_for(SD_PINS["DAT3"]), "2": net_for(SD_PINS["CLK"]),
        "3": net_for(SD_PINS["DAT1"]), "5": "GND", "6": "+3V3",
        "7": "+3V3", "8": "GND", "10": net_for(SD_PINS["DAT0"]),
        "11": net_for(SD_PINS["CMD"]), "12": net_for(SD_PINS["DAT2"]),
    }, fp=FP_PMOD_VGA)
    p.add(pmod_1x6, "Pmod UART (two-wire)", {
        "1": net_for(UART_PINS["RXD"]), "2": net_for(UART_PINS["TXD"]),
        "5": "GND", "6": "+3V3",
    }, fp=FP_PMOD_1X6_HORIZONTAL)
    p.add(pmod_2x6, "iCESugar Pmod-VGA v1.1 J2 (red/blue)", {
        "1": net_for(VGA_PINS["R0"]), "2": net_for(VGA_PINS["R1"]),
        "3": net_for(VGA_PINS["R2"]), "4": net_for(VGA_PINS["R3"]),
        "5": "GND", "6": "+3V3", "7": net_for(VGA_PINS["B3"]),
        "8": net_for(VGA_PINS["B2"]), "9": net_for(VGA_PINS["B1"]),
        "10": net_for(VGA_PINS["B0"]), "11": "GND", "12": "+3V3",
    }, fp=FP_PMOD_VGA)
    p.add(pmod_2x6, "iCESugar Pmod-VGA v1.1 J3 (green/sync)", {
        "1": net_for(VGA_PINS["G0"]), "2": net_for(VGA_PINS["G1"]),
        "3": net_for(VGA_PINS["G2"]), "4": net_for(VGA_PINS["G3"]),
        "5": "GND", "6": "+3V3", "7": net_for(VGA_PINS["VSYNC"]),
        "8": net_for(VGA_PINS["HSYNC"]), "11": "GND", "12": "+3V3",
    }, fp=FP_PMOD_VGA)
    return sh

# --------------------------------------------------------------------------- #
#  Main
# --------------------------------------------------------------------------- #
def main():
    sheets_meta = [("pmods", sheet_pmods, "External Pmod sockets")]

    root = RootSheet()
    build_root_headers(root)
    root.text("EP4CE6 core board passive module carrier",
              (20.0, 15.0), size=3.0)
    root.text("External Tang SDRAM + SD-card, VGA, and UART modules. See",
              (20.0, 22.0), size=2.5)
    root.text("README.md before fabricating.",
              (20.0, 27.0), size=2.5)

    built_sheets = []
    x0, y0, dx = 320.0, 40.0, 130.0
    for i, (key, fn, title) in enumerate(sheets_meta):
        uid = U()
        sh = fn(uid)
        built_sheets.append(sh)
        at = (x0 + i * dx, y0)
        root.add_subsheet(sh, at, (100.0, 80.0), page=str(i + 2))

    write_symbol_lib()
    write_sym_lib_table()

    extra = root.emit_sheet_symbols()
    root.render("EP4CE6 I/O Daughterboard -- Root (J5/J6 headers)", extra_sheets=extra)
    for i, (key, fn, title) in enumerate(sheets_meta):
        built_sheets[i].render(f"EP4CE6 I/O Daughterboard -- {title}")

    write_pro(built_sheets)
    print(f"Wrote {PROJECT}.kicad_sch + {len(built_sheets)} sub-sheets + iolib.kicad_sym + sym-lib-table")


def write_pro(subs):
    import json
    path = os.path.join(HERE, f"{PROJECT}.kicad_pro")
    if os.path.exists(path):
        with open(path, encoding="utf-8") as f:
            data = json.load(f)
        data["sheets"] = [[ROOT_UUID, ""]]
        with open(path, "w", encoding="utf-8") as f:
            json.dump(data, f, indent=2)
            f.write("\n")
        return
    data = {
        "board": {"design_settings": {}},
        "meta": {"filename": f"{PROJECT}.kicad_pro", "version": 1},
        "sheets": [[ROOT_UUID, ""]],
        "text_variables": {},
    }
    with open(path, "w", encoding="utf-8") as f:
        json.dump(data, f, indent=2)
        f.write("\n")


if __name__ == "__main__":
    main()
