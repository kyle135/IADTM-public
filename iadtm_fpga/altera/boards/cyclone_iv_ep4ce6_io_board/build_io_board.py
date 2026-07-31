#!/usr/bin/env python3
"""
Build the EP4CE6 core board's I/O daughterboard KiCad 9 project: root sheet
(J5 + J6 expansion-header connectors, all 46 pins each, exactly as
silkscreened) + peripheral sub-sheets for what this daughterboard adds: VGA
output and an SD card slot -- the two peripherals originally sketched (with
wrong pin claims) in cyclone_iv_ep4ce6_sms/README.md before that content was
split out into header_pinout.md (the accurate part) and this design (the new
part).

Run with KiCad's bundled python:
  "C:\\Program Files\\KiCad\\9.0\\bin\\python.exe" build_io_board.py
Also runs fine under any system python3 -- nothing below touches pcbnew.
"""
import os
from gen_io_board import (HERE, PROJECT, ROOT_UUID, U, SymDef, Sheet, RootSheet,
                           HEADERS, PIN2SIG, spare, two_pin,
                           write_symbol_lib, write_sym_lib_table)

# --------------------------------------------------------------------------- #
#  Reference designators (unique across the whole project)
# --------------------------------------------------------------------------- #
_RP = {}
_RESERVED = {"J": {5, 6}}   # J5/J6 are the fixed core-board header connectors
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

R = lambda: kind("R", lambda: two_pin("R", "R", width=6.0))

def box(name, ref_prefix, left, right, width=25.4):
    return kind(name, lambda: SymDef(name, ref_prefix, left, right, width=width))

FP_R0805 = "Resistor_SMD:R_0805_2012Metric"
FP_DE15 = "Connector_Dsub:DSUB-15-HD_Socket_Horizontal_P2.29x2.54mm_EdgePinOffset8.35mm_Housed_MountingHolesOffset10.89mm"
FP_MICROSD = "Connector_Card:microSD_HC_Hirose_DM3AT-SF-PEJM5"
FP_HDR2X23 = "Connector_PinHeader_2.54mm:PinHeader_2x23_P2.54mm_Vertical"
FP_JOYSTICK = "Connector_PinSocket_2.54mm:PinSocket_1x06_P2.54mm_Vertical"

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
#  Peripherals this daughterboard adds -- pin budget, chosen fresh from the
#  confirmed-spare J5/J6 lists (none of these pins are used by any onboard
#  peripheral; see header_pinout.md). Not a recovery of the old, wrong
#  VGA_R0-2/SD_CLK pin claims -- those never matched any real signal.
# --------------------------------------------------------------------------- #
J6 = HEADERS["J6"]     # 24 spare FPGA pins (12 top row + 12 bottom row)
J5 = HEADERS["J5"]     # 25 spare FPGA pins (13 top row + 12 bottom row)

VGA_PINS = {
    "R2": J6[0], "R1": J6[1], "R0": J6[2],
    "G2": J6[3], "G1": J6[4], "G0": J6[5],
    "B1": J6[6], "B0": J6[7],
    "HSYNC": J6[12], "VSYNC": J6[13],   # first two of J6's bottom row
}
SD_PINS = {
    "CS": J5[0], "MOSI": J5[1], "MISO": J5[2], "SCK": J5[3], "CD": J5[4],
}
# Sipeed Tang PMOD Joystick (Digilent Pmod JSTK2-compatible, "Interface
# Specification Type 2" pinout: SS/MOSI/MISO/SCK/GND/VCC). Pins chosen fresh
# from J5's confirmed-spare list, cross-checked two ways before use: (1)
# against this file's own SD_PINS above (J5 pins 38/42/44/49/51 -- no overlap
# with 39/43/46/50), and (2) against the real physical board's actual
# schematic (onboard LEDs/buttons/config-flash/JTAG/UART/SPI-flash/oscillator
# pins -- none of those touch J5 either). J5[13..16] == FPGA pins 39/43/46/50,
# the four columns of J5's bottom row immediately following SD_PINS' top-row
# columns.
JOYSTICK_PINS = {"SS": J5[13], "MOSI": J5[14], "MISO": J5[15], "SCK": J5[16]}
assert JOYSTICK_PINS == {"SS": 39, "MOSI": 43, "MISO": 46, "SCK": 50}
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
                footprint="Connector_PinHeader_2.54mm:PinHeader_2x23_P2.54mm_Vertical",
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

    used_j6 = {pin: net_for(pin) for pin in list(VGA_PINS.values())}
    place_header(root, "J6", j6_top, j6_bot, used_j6, (100.0, 130.0))

    used_j5 = {pin: net_for(pin) for pin in list(SD_PINS.values()) + list(JOYSTICK_PINS.values())}
    place_header(root, "J5", j5_top, j5_bot, used_j5, (260.0, 130.0))

# --------------------------------------------------------------------------- #
#  VGA sub-sheet: R3G3B2 resistor-ladder DAC + DE-15
# --------------------------------------------------------------------------- #
def sheet_vga(uid):
    sh = Sheet("vga", "vga.kicad_sch", uid)
    p = Placer(sh, colw=110.0)
    p.note("R3G3B2 resistor-ladder VGA. Resistor values are standard 75-ohm-load VGA")
    p.note("DAC ladder ratios (R,2R,4R per bit), NOT independently confirmed against")
    p.note("real hardware -- see README before trusting exact values.")

    de15 = box("DE15_VGA", "J",
                [("1", "RED"), ("2", "GREEN"), ("3", "BLUE"), ("13", "HSYNC"), ("14", "VSYNC")],
                [("5", "GND"), ("6", "GND"), ("7", "GND"), ("8", "GND"), ("10", "GND")],
                width=25.4)
    p.add(de15, "DE-15 VGA connector", {"1": "RED", "2": "GREEN", "3": "BLUE",
                                         "13": "HSYNC", "14": "VSYNC",
                                         "5": "GND", "6": "GND", "7": "GND", "8": "GND", "10": "GND"},
          fp=FP_DE15)

    # 3-bit ladder (R2:1k, R1:2k, R0:4k) summed into RED; same pattern for GREEN.
    # 2-bit ladder (B1:1k, B0:2k) summed into BLUE.
    for bit, (sig, val) in enumerate([("R2", "1k"), ("R1", "2k"), ("R0", "4k")]):
        p.add(R(), val, {"1": net_for(VGA_PINS[sig]), "2": "RED"}, prefix="R", fp=FP_R0805)
    for bit, (sig, val) in enumerate([("G2", "1k"), ("G1", "2k"), ("G0", "4k")]):
        p.add(R(), val, {"1": net_for(VGA_PINS[sig]), "2": "GREEN"}, prefix="R", fp=FP_R0805)
    for bit, (sig, val) in enumerate([("B1", "1k"), ("B0", "2k")]):
        p.add(R(), val, {"1": net_for(VGA_PINS[sig]), "2": "BLUE"}, prefix="R", fp=FP_R0805)
    p.add(R(), "series R, sync", {"1": net_for(VGA_PINS["HSYNC"]), "2": "HSYNC"}, prefix="R", fp=FP_R0805)
    p.add(R(), "series R, sync", {"1": net_for(VGA_PINS["VSYNC"]), "2": "VSYNC"}, prefix="R", fp=FP_R0805)
    return sh

# --------------------------------------------------------------------------- #
#  SD card sub-sheet: microSD over SPI
# --------------------------------------------------------------------------- #
def sheet_sd_card(uid):
    sh = Sheet("sd_card", "sd_card.kicad_sch", uid)
    p = Placer(sh, colw=110.0)
    p.note("microSD over SPI (CS/MOSI/MISO/SCK) + card-detect switch. 3.3V card --")
    p.note("this daughterboard's rail (tapped from J6's +3V3 fixed-rail pins) matches directly,")
    p.note("no level shifting needed. Series resistors on the data lines are the")
    p.note("common microSD-breakout convention, values not independently confirmed.")
    sd = box("MICROSD_SLOT", "J",
              [("1", "CS"), ("2", "MOSI"), ("4", "VCC"), ("5", "SCK")],
              [("3", "GND"), ("7", "MISO"), ("9", "CD")],
              width=25.4)
    p.add(sd, "microSD slot (push-push, SPI mode)",
          {"1": "SD_CS_R", "2": "SD_MOSI_R", "4": "+3V3", "5": "SD_SCK_R",
           "3": "GND", "7": "SD_MISO_R", "9": net_for(SD_PINS["CD"])},
          fp=FP_MICROSD)
    p.add(R(), "33R series", {"1": net_for(SD_PINS["CS"]), "2": "SD_CS_R"}, prefix="R", fp=FP_R0805)
    p.add(R(), "33R series", {"1": net_for(SD_PINS["MOSI"]), "2": "SD_MOSI_R"}, prefix="R", fp=FP_R0805)
    p.add(R(), "33R series", {"1": net_for(SD_PINS["SCK"]), "2": "SD_SCK_R"}, prefix="R", fp=FP_R0805)
    p.add(R(), "33R series", {"1": net_for(SD_PINS["MISO"]), "2": "SD_MISO_R"}, prefix="R", fp=FP_R0805)
    return sh

# --------------------------------------------------------------------------- #
#  Joystick sub-sheet: Sipeed Tang PMOD Joystick (Pmod JSTK2-compatible) over SPI
# --------------------------------------------------------------------------- #
def sheet_joystick(uid):
    sh = Sheet("joystick", "joystick.kicad_sch", uid)
    p = Placer(sh, colw=110.0)
    p.note("Sipeed Tang PMOD Joystick -- Digilent Pmod JSTK2-compatible module:")
    p.note("2-axis resistive joystick + center push-button, PIC16F1618 onboard reads")
    p.note("the ADC and serves it over SPI. 6-pin single-row Pmod header, 'Interface")
    p.note("Specification Type 2' pinout (SS/MOSI/MISO/SCK/GND/VCC). No RTL/qsf port")
    p.note("assigned yet -- SS/MOSI/MISO/SCK dangle beyond this sheet until firmware")
    p.note("claims them (same as this project's other unclaimed peripheral signals).")

    joy = box("PMOD_JSTK2", "J",
              [("1", "SS"), ("2", "MOSI"), ("3", "MISO")],
              [("4", "SCK"), ("5", "GND"), ("6", "VCC")],
              width=25.4)
    p.add(joy, "Pmod JSTK2-compatible joystick (SPI)",
          {"1": net_for(JOYSTICK_PINS["SS"]), "2": net_for(JOYSTICK_PINS["MOSI"]),
           "3": net_for(JOYSTICK_PINS["MISO"]), "4": net_for(JOYSTICK_PINS["SCK"]),
           "5": "GND", "6": "+3V3"},
          fp=FP_JOYSTICK)
    return sh

# --------------------------------------------------------------------------- #
#  Main
# --------------------------------------------------------------------------- #
def main():
    sheets_meta = [
        ("vga", sheet_vga, "VGA Output (R3G3B2, DE-15)"),
        ("sd_card", sheet_sd_card, "SD Card (SPI, microSD)"),
        ("joystick", sheet_joystick, "Joystick (Pmod JSTK2-compatible, SPI)"),
    ]

    root = RootSheet()
    build_root_headers(root)
    root.text("EP4CE6 core board I/O daughterboard -- adds VGA output + SD card + Pmod",
              (20.0, 15.0), size=3.0)
    root.text("JSTK2-compatible joystick via the spare J5/J6 expansion-header pins. See",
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
    data = {
        "board": {"design_settings": {}},
        "meta": {"filename": f"{PROJECT}.kicad_pro", "version": 1},
        "sheets": [[ROOT_UUID, ""]],
        "text_variables": {},
    }
    with open(os.path.join(HERE, f"{PROJECT}.kicad_pro"), "w", encoding="utf-8") as f:
        json.dump(data, f, indent=2)
        f.write("\n")


if __name__ == "__main__":
    main()
