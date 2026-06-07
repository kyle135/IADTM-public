#!/usr/bin/env python3
"""
Build the IADTM I/O daughterboard KiCad 9 project: root sheet (J4/J5 headers) +
eight peripheral sub-sheets, every block from doc/io_board_plan.md captured.

Run with KiCad's bundled python:
  "C:\\Program Files\\KiCad\\9.0\\bin\\python.exe" build_io_board.py
"""
import os, json
from gen_io_board import (HERE, PROJECT, ROOT_UUID, U, SymDef, Sheet, RootSheet,
                          CONN, conn_pin_net, two_pin, P,
                          write_symbol_lib, write_sym_lib_table)

# --------------------------------------------------------------------------- #
#  Reference designators (unique across the whole project)
# --------------------------------------------------------------------------- #
_RP = {}
_RESERVED = {"J": {4, 5}}   # J4/J5 are the fixed core-board header connectors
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

R       = lambda: kind("R",       lambda: two_pin("R",        "R", n1="", n2="", width=6.0))
C       = lambda: kind("C",       lambda: two_pin("C",        "C", width=6.0))
L       = lambda: kind("L",       lambda: two_pin("L",        "L", width=6.0))
D       = lambda: kind("D",       lambda: two_pin("D",        "D", n1="A", n2="K", width=6.0))
LED     = lambda: kind("LED",     lambda: two_pin("LED",      "D", n1="A", n2="K", width=6.0))
BTN     = lambda: kind("BTN",     lambda: two_pin("SW_PUSH",  "SW", width=8.0))
BUZ     = lambda: kind("BUZ",     lambda: two_pin("BUZZER",   "BZ", n1="+", n2="-", width=8.0))
FUSE    = lambda: kind("FUSE",    lambda: two_pin("POLYFUSE", "F", width=8.0))
FET     = lambda: kind("FET",     lambda: SymDef("BSS138", "Q",
                    [("1", "G")], [("3", "D"), ("2", "S")], width=10.0))
POT     = lambda: kind("POT",     lambda: SymDef("POT", "RV",
                    [("1", "1")], [("2", "W"), ("3", "3")], width=8.0))

def box(name, ref_prefix, left, right, width=25.4):
    return kind(name, lambda: SymDef(name, ref_prefix, left, right, width=width))

# --------------------------------------------------------------------------- #
#  Grid placer (placement is for readability only; connectivity is by label)
# --------------------------------------------------------------------------- #
class Placer:
    def __init__(self, sheet, x0=70.0, y0=40.0, colw=85.0, ymax=275.0):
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
#  J4 / J5 expansion connectors  (root sheet)
# --------------------------------------------------------------------------- #
def place_connector(sheet, conn, refname, at):
    odd  = [p for p in range(1, 65) if p % 2 == 1]
    even = [p for p in range(1, 65) if p % 2 == 0]
    def pname(p):
        if p in (1, 2, 3, 4):     return "3V3"
        if p in (59, 60, 61, 62): return "GND"
        if p in (63, 64):         return "VIN"
        return CONN[conn].get(p, "")
    sd = SymDef(refname, "J", [(str(p), pname(p)) for p in odd],
                              [(str(p), pname(p)) for p in even], width=33.0)
    # spare header pins are left unlabeled (truly available) so the dangling-label
    # ERC check stays meaningful for real nets; the pin name still shows the ball.
    def netfor(p):
        n = conn_pin_net(conn, p)
        return None if n.endswith("SPARE") else n
    netmap = {str(p): netfor(p) for p in range(1, 65)}
    silk = "J4" if conn == "A" else "J5"
    sheet.place(sd, refname, f"{silk}_HDR_32x2", at,
                footprint="Connector_PinSocket_2.54mm:PinSocket_2x32_P2.54mm_Vertical",
                netmap=netmap)

# --------------------------------------------------------------------------- #
#  Peripheral sub-sheets
# --------------------------------------------------------------------------- #
def sheet_power(uid):
    sh = Sheet("power", "power.kicad_sch", uid)
    p = Placer(sh)
    buck = box("BUCK_3V3", "U",
               [("2", "VIN"), ("3", "EN"), ("1", "GND")],
               [("4", "SW"), ("5", "FB"), ("6", "BST")], width=24.0)
    p.add(FUSE(), "MF-R", {"1": "VIN", "2": "+5V"}, fp="Fuse:Fuse_1812_4532Metric")
    p.add(C(), "100uF", {"1": "VIN", "2": "GND"}, fp="Capacitor_SMD:CP_Elec_6.3x7.7")
    p.add(C(), "47uF", {"1": "+5V", "2": "GND"}, fp="Capacitor_SMD:CP_Elec_6.3x7.7")
    p.add(buck, "MPM3610/TPS5430", {"2": "VIN", "3": "VIN", "1": "GND",
                                    "4": "SW_3V3", "5": "FB_3V3", "6": "BST_3V3"},
          fp="Package_TO_SOT_SMD:SOT-23-6")
    p.add(L(), "10uH", {"1": "SW_3V3", "2": "+3V3"}, fp="Inductor_SMD:L_12x12mm_H6mm")
    p.add(D(), "SS34", {"1": "GND", "2": "SW_3V3"}, fp="Diode_SMD:D_SMA")
    p.add(C(), "10nF", {"1": "BST_3V3", "2": "SW_3V3"}, fp="Capacitor_SMD:C_0603_1608Metric")
    p.add(C(), "47uF", {"1": "+3V3", "2": "GND"}, fp="Capacitor_SMD:CP_Elec_6.3x7.7")
    p.add(C(), "22uF", {"1": "+3V3", "2": "GND"}, fp="Capacitor_SMD:C_1206_3216Metric")
    p.add(R(), "R_FB_TOP", {"1": "+3V3", "2": "FB_3V3"}, fp="Resistor_SMD:R_0603_1608Metric")
    p.add(R(), "R_FB_BOT", {"1": "FB_3V3", "2": "GND"}, fp="Resistor_SMD:R_0603_1608Metric")
    sh.text("POWER: local regulators from header VIN. >>VERIFY<< VIN present on header "
            "and its current capacity (open item #2). 3V3 buck is the dominant rail "
            "(HyperRAM x4 peak ~0.5-1A); 5V from VIN passthrough + polyfuse feeds PS/2.",
            (35.0, 285.0), size=2.2)
    return sh

def sheet_hyperram(uid):
    sh = Sheet("hyperram", "hyperram.kicad_sch", uid)
    p = Placer(sh, colw=95.0)
    hr = box("HYPERRAM_x8", "U",
             [("1", "CK"), ("2", "CK#"), ("3", "CS#"), ("4", "RST#"),
              ("5", "RWDS"), ("6", "VCC"), ("7", "VCCQ"), ("8", "VSS")],
             [("9", "DQ0"), ("10", "DQ1"), ("11", "DQ2"), ("12", "DQ3"),
              ("13", "DQ4"), ("14", "DQ5"), ("15", "DQ6"), ("16", "DQ7")],
             width=28.0)
    for lane in range(4):
        ckn = f"HR_CK_L{lane}"
        netmap = {"1": ckn, "2": "GND", "3": "HR_CS_N", "4": "HR_RSTN",
                  "5": f"HR_RWDS{lane}", "6": "+3V3", "7": "+3V3", "8": "GND"}
        for b in range(8):
            netmap[str(9 + b)] = f"HR_DQ{lane*8 + b}"
        p.add(hr, f"IS66WVH16M8 L{lane}", netmap, prefix="U",
              fp="Package_BGA:BGA-24_6x8mm_Layout5x5_P1.0mm")
        # series R on CK for length-match / SI; per-die decoupling
        p.add(R(), "22R", {"1": "HR_CLK", "2": ckn}, fp="Resistor_SMD:R_0402_1005Metric")
        p.add(C(), "0.1uF", {"1": "+3V3", "2": "GND"}, fp="Capacitor_SMD:C_0402_1005Metric")
    p.add(C(), "10uF", {"1": "+3V3", "2": "GND"}, fp="Capacitor_SMD:C_0805_2012Metric")
    p.add(C(), "10uF", {"1": "+3V3", "2": "GND"}, fp="Capacitor_SMD:C_0805_2012Metric")
    sh.text("HYPERRAM x4 (lockstep -> 32-bit, 64MB) on CONN B / J5. CK single-ended over "
            "headers, derate 50-83MHz DDR. Length-match HR_CLK to all 4 lanes; keep each "
            "lane (8 DQ + RWDS) grouped; solid ground plane to the J5 crossing (header GND "
            "only at 59-62). >>VERIFY<< 3.0V 16MB die sourcing (open item #1).",
            (35.0, 285.0), size=2.2)
    return sh

def sheet_vga(uid):
    sh = Sheet("vga", "vga.kicad_sch", uid)
    p = Placer(sh)
    weights = {3: "510R", 2: "1k", 1: "2k", 0: "3k9"}   # MSB..LSB weighted ladder
    for chan, color in (("R", "VGA_RED"), ("G", "VGA_GREEN"), ("B", "VGA_BLUE")):
        for b in range(3, -1, -1):
            p.add(R(), weights[b], {"1": f"VGA_{chan}{b}", "2": color},
                  fp="Resistor_SMD:R_0402_1005Metric")
    de15 = box("DE15_VGA", "J",
               [("1", "RED"), ("2", "GRN"), ("3", "BLU"), ("13", "HS"),
                ("14", "VS"), ("5", "GND"), ("6", "RGND")],
               [("7", "GGND"), ("8", "BGND"), ("10", "SGND"), ("4", "NC"),
                ("9", "NC"), ("11", "NC"), ("12", "NC"), ("15", "NC")], width=22.0)
    p.add(de15, "DE-15 VGA", {"1": "VGA_RED", "2": "VGA_GREEN", "3": "VGA_BLUE",
                              "13": "VGA_HSYNC", "14": "VGA_VSYNC",
                              "5": "GND", "6": "GND", "7": "GND", "8": "GND", "10": "GND"},
          prefix="J", fp="Connector_Dsub:DSUB-15-HD_Socket_Horizontal_P2.29x1.90mm_EdgePinOffset3.03mm_Housed_MountingHolesOffset4.94mm")
    sh.text("VGA: 12-bit weighted resistor ladder (4 bits/channel) into the monitor's 75ohm. "
            "Values sized for 3.3V LVTTL drive. Analog out -> header-indifferent.",
            (35.0, 285.0), size=2.2)
    return sh

def sheet_ps2(uid):
    sh = Sheet("ps2", "ps2.kicad_sch", uid)
    p = Placer(sh)
    mdin = box("MINI_DIN6", "J",
               [("1", "DATA"), ("3", "GND"), ("4", "VCC")],
               [("5", "CLK"), ("2", "NC"), ("6", "NC")], width=18.0)
    lines = [("kbd_clk",   "PS2_KBD_CLK"),   ("kbd_data",   "PS2_KBD_DATA"),
             ("mouse_clk", "PS2_MOUSE_CLK"), ("mouse_data", "PS2_MOUSE_DATA")]
    hi = {}   # 5V-side net per line
    for nm, lo in lines:
        h5 = lo + "_5V"; hi[nm] = h5
        # BSS138 low-side shifter: G=3V3, S=FPGA(3V3) side, D=5V side
        p.add(FET(), "BSS138", {"1": "+3V3", "2": lo, "3": h5},
              prefix="Q", fp="Package_TO_SOT_SMD:SOT-23")
        p.add(R(), "10k", {"1": "+3V3", "2": lo}, fp="Resistor_SMD:R_0402_1005Metric")
        p.add(R(), "10k", {"1": "+5V",  "2": h5}, fp="Resistor_SMD:R_0402_1005Metric")
    p.add(mdin, "PS/2 KBD",   {"1": hi["kbd_data"],   "5": hi["kbd_clk"],
                               "3": "GND", "4": "+5V"}, prefix="J",
          fp="iolib:MiniDIN-6_PS2")
    p.add(mdin, "PS/2 MOUSE", {"1": hi["mouse_data"], "5": hi["mouse_clk"],
                               "3": "GND", "4": "+5V"}, prefix="J",
          fp="iolib:MiniDIN-6_PS2")
    sh.text("PS/2 x2 (kbd + mouse), 5V open-drain. BSS138 + pull-ups per CLK/DATA line "
            "(discrete, not auto-direction). Low side on a 3.3V bank, high side to +5V.",
            (35.0, 285.0), size=2.2)
    return sh

def sheet_uart(uid):
    sh = Sheet("uart", "uart.kicad_sch", uid)
    p = Placer(sh)
    max3232 = box("MAX3232", "U",
                  [("1", "C1+"), ("3", "C1-"), ("4", "C2+"), ("5", "C2-"),
                   ("2", "V+"), ("6", "V-"), ("16", "VCC"), ("15", "GND")],
                  [("11", "T1IN"), ("12", "R1OUT"), ("14", "T1OUT"), ("13", "R1IN")],
                  width=26.0)
    p.add(max3232, "MAX3232", {"1": "C1P_A", "3": "C1P_B", "4": "C2P_A", "5": "C2P_B",
                               "2": "VP_232", "6": "VN_232", "16": "+3V3", "15": "GND",
                               "11": "UART_TXD", "12": "UART_RXD",
                               "14": "RS232_TX", "13": "RS232_RX"},
          fp="Package_SO:SOIC-16_3.9x9.9mm_P1.27mm")
    p.add(C(), "0.1uF", {"1": "C1P_A", "2": "C1P_B"}, fp="Capacitor_SMD:C_0603_1608Metric")
    p.add(C(), "0.1uF", {"1": "C2P_A", "2": "C2P_B"}, fp="Capacitor_SMD:C_0603_1608Metric")
    p.add(C(), "0.1uF", {"1": "VP_232", "2": "GND"}, fp="Capacitor_SMD:C_0603_1608Metric")
    p.add(C(), "0.1uF", {"1": "VN_232", "2": "GND"}, fp="Capacitor_SMD:C_0603_1608Metric")
    p.add(C(), "0.1uF", {"1": "+3V3", "2": "GND"}, fp="Capacitor_SMD:C_0603_1608Metric")
    de9 = box("DE9_UART", "J",
              [("3", "TX"), ("2", "RX"), ("5", "GND")],
              [("1", "NC"), ("4", "NC"), ("6", "NC"), ("7", "NC"), ("8", "NC"), ("9", "NC")],
              width=18.0)
    p.add(de9, "DE-9", {"3": "RS232_TX", "2": "RS232_RX", "5": "GND"}, prefix="J",
          fp="Connector_Dsub:DSUB-9_Socket_Horizontal_P2.77x2.54mm_EdgePinOffset9.40mm")
    sh.text("UART: 3.3V FPGA <-> MAX3232 <-> DE-9 (period-correct RS-232). "
            "Swap for a USB-UART bridge module if preferred; both present TX/RX.",
            (35.0, 285.0), size=2.2)
    return sh

def sheet_controls(uid):
    sh = Sheet("controls", "controls.kicad_sch", uid)
    p = Placer(sh)
    # LEDs[3:2] (FPGA drives high -> LED on)
    for led in (2, 3):
        a = f"LED{led}_A"
        p.add(R(), "330R", {"1": f"LEDS{led}", "2": a}, fp="Resistor_SMD:R_0603_1608Metric")
        p.add(LED(), "LED", {"1": a, "2": "GND"}, prefix="D",
              fp="LED_SMD:LED_0805_2012Metric")
    # Buttons ckey[3:0], active-low with pull-up
    for k in range(4):
        net = f"CKEY{k}"
        p.add(BTN(), "PUSH", {"1": net, "2": "GND"}, prefix="SW",
              fp="Button_Switch_SMD:SW_SPST_B3U-1000P")
        p.add(R(), "10k", {"1": "+3V3", "2": net}, fp="Resistor_SMD:R_0402_1005Metric")
    # Buzzer driven from BEEP via BSS138 (+5V), flyback diode
    p.add(R(), "1k", {"1": "BEEP", "2": "BEEP_G"}, fp="Resistor_SMD:R_0402_1005Metric")
    p.add(FET(), "BSS138", {"1": "BEEP_G", "2": "GND", "3": "BEEP_DRV"}, prefix="Q",
          fp="Package_TO_SOT_SMD:SOT-23")
    p.add(BUZ(), "BUZZER", {"1": "+5V", "2": "BEEP_DRV"}, prefix="BZ",
          fp="Buzzer_Beeper:MagneticBuzzer_CUI_CST-931RP-A")
    p.add(D(), "1N4148", {"1": "BEEP_DRV", "2": "+5V"}, prefix="D", fp="Diode_SMD:D_SOD-123")
    # IR receiver (TSOP) with supply filter
    ir = box("IR_RX", "U", [("1", "OUT"), ("2", "GND")], [("3", "VS")], width=14.0)
    p.add(ir, "TSOP38238", {"1": "IR", "2": "GND", "3": "IR_VS"}, prefix="U",
          fp="OptoDevice:Vishay_MINIMOLD-3Pin")
    p.add(R(), "100R", {"1": "+3V3", "2": "IR_VS"}, fp="Resistor_SMD:R_0402_1005Metric")
    p.add(C(), "4.7uF", {"1": "IR_VS", "2": "GND"}, fp="Capacitor_SMD:C_0805_2012Metric")
    # I2C bus 0 is brought to the header for off-board devices; provide pull-ups here.
    p.add(R(), "4k7", {"1": "+3V3", "2": "I2C0_SCL"}, fp="Resistor_SMD:R_0402_1005Metric")
    p.add(R(), "4k7", {"1": "+3V3", "2": "I2C0_SDA"}, fp="Resistor_SMD:R_0402_1005Metric")
    sh.text("CONTROLS: leds[3:2] + ckey[3:0] + buzzer (beep) + IR receiver + i2c0 pull-ups. "
            "leds[1:0] and rst_n live on the core board, not here.",
            (35.0, 285.0), size=2.2)
    return sh

def sheet_storage(uid):
    sh = Sheet("storage", "storage.kicad_sch", uid)
    p = Placer(sh)
    flash = box("W25Qxx", "U",
                [("1", "CS#"), ("2", "DO/IO1"), ("3", "WP/IO2"), ("4", "GND")],
                [("8", "VCC"), ("7", "HOLD/IO3"), ("6", "CLK"), ("5", "DI/IO0")],
                width=24.0)
    p.add(flash, "W25Q128 (QSPI)",
          {"1": "FLASH_CS_N", "2": "FLASH_IO1", "3": "FLASH_IO2", "4": "GND",
           "8": "+3V3", "7": "FLASH_IO3", "6": "FLASH_CLK", "5": "FLASH_IO0"},
          fp="Package_SO:SOIC-8_3.9x4.9mm_P1.27mm")
    p.add(C(), "0.1uF", {"1": "+3V3", "2": "GND"}, fp="Capacitor_SMD:C_0603_1608Metric")
    for io in ("FLASH_CS_N", "FLASH_IO2", "FLASH_IO3"):
        p.add(R(), "10k", {"1": "+3V3", "2": io}, fp="Resistor_SMD:R_0402_1005Metric")
    sd = box("MICROSD", "J",
             [("1", "DAT2"), ("2", "DAT3"), ("3", "CMD"), ("4", "VDD"), ("5", "CLK")],
             [("6", "VSS"), ("7", "DAT0"), ("8", "DAT1"), ("9", "CD")], width=22.0)
    p.add(sd, "microSD push-push",
          {"1": "SDCARD_DAT2", "2": "SDCARD_DAT3", "3": "SDCARD_CMD", "4": "+3V3",
           "5": "SDCARD_CLK", "6": "GND", "7": "SDCARD_DAT0", "8": "SDCARD_DAT1",
           "9": "SDCARD_CD"}, prefix="J", fp="Connector_Card:microSD_HC_Hirose_DM3AT-SF-PEJM5")
    for n in ("SDCARD_CMD", "SDCARD_DAT0", "SDCARD_DAT1", "SDCARD_DAT2",
              "SDCARD_DAT3", "SDCARD_CD"):
        p.add(R(), "47k", {"1": "+3V3", "2": n}, fp="Resistor_SMD:R_0402_1005Metric")
    p.add(C(), "1uF", {"1": "+3V3", "2": "GND"}, fp="Capacitor_SMD:C_0603_1608Metric")
    sh.text("STORAGE: SPI-NOR BIOS (W25Q, QSPI-capable) + microSD disk (4-bit SD mode). "
            "Both 3.3V, header-fine at <=50MHz.", (35.0, 285.0), size=2.2)
    return sh

def sheet_ioexp(uid):
    sh = Sheet("io_expander", "io_expander.kicad_sch", uid)
    p = Placer(sh, colw=95.0)
    # MCP23017 -> 4-digit 7-seg
    mcp = box("MCP23017", "U",
              [("9", "VDD"), ("10", "VSS"), ("12", "SCL"), ("13", "SDA"),
               ("15", "A0"), ("16", "A1"), ("17", "A2"), ("18", "RST#")],
              [("21", "GPA0"), ("22", "GPA1"), ("23", "GPA2"), ("24", "GPA3"),
               ("25", "GPA4"), ("26", "GPA5"), ("27", "GPA6"), ("28", "GPA7"),
               ("1", "GPB0"), ("2", "GPB1"), ("3", "GPB2"), ("4", "GPB3")],
              width=30.0)
    segs = ["SEG_A", "SEG_B", "SEG_C", "SEG_D", "SEG_E", "SEG_F", "SEG_G", "SEG_DP"]
    mcpmap = {"9": "+3V3", "10": "GND", "12": "I2C1_SCL", "13": "I2C1_SDA",
              "15": "GND", "16": "GND", "17": "GND", "18": "+3V3"}
    for i, s in enumerate(segs):
        mcpmap[str(21 + i)] = s
    for d in range(4):
        mcpmap[str(1 + d)] = f"DIG{d}_SEL"
    p.add(mcp, "MCP23017 (7-seg)", mcpmap, prefix="U",
          fp="Package_DIP:DIP-28_W7.62mm")
    # I2C1 bus pull-ups (shared bus also feeds PCF8574 below)
    p.add(R(), "4k7", {"1": "+3V3", "2": "I2C1_SCL"}, fp="Resistor_SMD:R_0402_1005Metric")
    p.add(R(), "4k7", {"1": "+3V3", "2": "I2C1_SDA"}, fp="Resistor_SMD:R_0402_1005Metric")
    # segment series resistors
    seg_r = {}
    for s in segs:
        sr = s + "_R"; seg_r[s] = sr
        p.add(R(), "220R", {"1": s, "2": sr}, fp="Resistor_SMD:R_0603_1608Metric")
    # digit drive transistors (common-cathode digits to GND)
    dig_c = {}
    for d in range(4):
        base = f"DIG{d}_B"; comc = f"DIG{d}_C"; dig_c[d] = comc
        p.add(R(), "1k", {"1": f"DIG{d}_SEL", "2": base}, fp="Resistor_SMD:R_0402_1005Metric")
        p.add(FET(), "BSS138", {"1": base, "2": "GND", "3": comc}, prefix="Q",
              fp="Package_TO_SOT_SMD:SOT-23")
    disp = box("SEG7_4DIG", "U",
               [("11", "a"), ("7", "b"), ("4", "c"), ("2", "d"),
                ("1", "e"), ("10", "f"), ("5", "g"), ("3", "dp")],
               [("12", "D0"), ("9", "D1"), ("8", "D2"), ("6", "D3")], width=24.0)
    p.add(disp, "4-digit 7-seg (CC)",
          {"11": seg_r["SEG_A"], "7": seg_r["SEG_B"], "4": seg_r["SEG_C"],
           "2": seg_r["SEG_D"], "1": seg_r["SEG_E"], "10": seg_r["SEG_F"],
           "5": seg_r["SEG_G"], "3": seg_r["SEG_DP"],
           "12": dig_c[0], "9": dig_c[1], "8": dig_c[2], "6": dig_c[3]},
          prefix="U", fp="Display_7Segment:CA56-12SRWA")
    # PCF8574 -> HD44780 LCD (4-bit mode)
    pcf = box("PCF8574", "U",
              [("16", "VDD"), ("8", "VSS"), ("14", "SCL"), ("15", "SDA"),
               ("1", "A0"), ("2", "A1"), ("3", "A2")],
              [("4", "P0"), ("5", "P1"), ("6", "P2"), ("7", "P3"),
               ("9", "P4"), ("10", "P5"), ("11", "P6"), ("12", "P7")], width=28.0)
    p.add(pcf, "PCF8574 (LCD)",
          {"16": "+3V3", "8": "GND", "14": "I2C1_SCL", "15": "I2C1_SDA",
           "1": "+3V3", "2": "GND", "3": "GND",
           "4": "LCD_RS", "5": "LCD_RW", "6": "LCD_EN", "7": "LCD_BL",
           "9": "LCD_D4", "10": "LCD_D5", "11": "LCD_D6", "12": "LCD_D7"},
          prefix="U", fp="Package_SO:SOIC-16_3.9x9.9mm_P1.27mm")
    lcd = box("HD44780", "J",
              [("1", "VSS"), ("2", "VDD"), ("3", "V0"), ("4", "RS"),
               ("5", "RW"), ("6", "EN"), ("15", "A"), ("16", "K")],
              [("11", "D4"), ("12", "D5"), ("13", "D6"), ("14", "D7")], width=22.0)
    p.add(lcd, "HD44780 16x2",
          {"1": "GND", "2": "+3V3", "3": "LCD_V0", "4": "LCD_RS", "5": "LCD_RW",
           "6": "LCD_EN", "15": "LCD_BL_A", "16": "LCD_BL_K",
           "11": "LCD_D4", "12": "LCD_D5", "13": "LCD_D6", "14": "LCD_D7"},
          prefix="J", fp="Connector_PinHeader_2.54mm:PinHeader_1x16_P2.54mm_Vertical")
    p.add(POT(), "10k", {"1": "+3V3", "2": "LCD_V0", "3": "GND"}, prefix="RV",
          fp="Potentiometer_THT:Potentiometer_Bourns_3296W_Vertical")
    p.add(R(), "47R", {"1": "+3V3", "2": "LCD_BL_A"}, fp="Resistor_SMD:R_0805_2012Metric")
    # backlight switched by PCF P3 (LCD_BL) via a low-side FET
    p.add(FET(), "BSS138", {"1": "LCD_BL", "2": "GND", "3": "LCD_BL_K"}, prefix="Q",
          fp="Package_TO_SOT_SMD:SOT-23")
    sh.text("IO-EXPANDER: 7-seg + HD44780 LCD via I2C (bus i2c1) -> ~0 extra FPGA pins "
            "instead of 23. MCP23017 (16 GPIO) drives the 7-seg; PCF8574 drives the LCD "
            "in 4-bit mode. Set A0 differently so the two share the bus.",
            (35.0, 285.0), size=2.2)
    return sh

# --------------------------------------------------------------------------- #
#  .kicad_pro
# --------------------------------------------------------------------------- #
def _netclass(name, track, clearance, via_d, via_drill, priority):
    return {"bus_width": 12, "clearance": clearance, "diff_pair_gap": 0.25,
            "diff_pair_via_gap": 0.25, "diff_pair_width": 0.2, "line_style": 0,
            "microvia_diameter": 0.5, "microvia_drill": 0.2, "name": name,
            "pcb_color": "rgba(0, 0, 0, 0.000)", "priority": priority,
            "schematic_color": "rgba(0, 0, 0, 0.000)", "track_width": track,
            "via_diameter": via_d, "via_drill": via_drill, "wire_width": 6}

def write_pro(subsheets):
    sheets = [[ROOT_UUID, "Root"]] + [[sh.uuid, sh.name] for sh in subsheets]
    # net classes encode the §8 SI intent: wide power, tight/controlled HyperRAM.
    classes = [
        _netclass("Default",  0.25, 0.20, 0.80, 0.40, 2147483647),
        _netclass("Power",    0.60, 0.20, 0.90, 0.45, 1),
        _netclass("HyperRAM", 0.20, 0.20, 0.60, 0.30, 0),
    ]
    patterns = [{"netclass": "HyperRAM", "pattern": "HR_*"}] + \
               [{"netclass": "Power", "pattern": n} for n in ("GND", "+3V3", "+5V", "VIN")]
    pro = {
        "board": {"design_settings": {}, "layer_presets": [], "viewports": []},
        "boards": [],
        "cvpcb": {"equivalence_files": []},
        "erc": {"erc_exclusions": [], "meta": {"version": 0},
                "rule_severities": {"pin_not_connected": "ignore",
                                    "power_pin_not_driven": "ignore",
                                    "unconnected_wire_endpoint": "warning"}},
        "libraries": {"pinned_footprint_libs": [], "pinned_symbol_libs": []},
        "meta": {"filename": f"{PROJECT}.kicad_pro", "version": 3},
        "net_settings": {"classes": classes, "meta": {"version": 4},
                         "net_colors": None, "netclass_assignments": None,
                         "netclass_patterns": patterns},
        "pcbnew": {"last_paths": {}, "page_layout_descr_file": ""},
        "schematic": {"annotate_start_num": 0, "drawing": {}, "legacy_lib_dir": "",
                      "meta": {"version": 1}, "net_format_name": "", "ngspice": {}},
        "sheets": sheets,
        "text_variables": {},
    }
    with open(os.path.join(HERE, f"{PROJECT}.kicad_pro"), "w", encoding="utf-8") as f:
        json.dump(pro, f, indent=2)

# --------------------------------------------------------------------------- #
#  Build
# --------------------------------------------------------------------------- #
def main():
    # sub-sheets (each gets a stable instance uuid used in root + .kicad_pro)
    builders = [sheet_power, sheet_hyperram, sheet_vga, sheet_ps2,
                sheet_uart, sheet_controls, sheet_storage, sheet_ioexp]
    subs = []
    for i, b in enumerate(builders):
        subs.append(b(U()))

    root = RootSheet()
    place_connector(root, "A", "J4", (55.0, 130.0))
    place_connector(root, "B", "J5", (165.0, 130.0))
    root.text("IADTM I/O DAUGHTERBOARD  --  rigid stacked on EP4CGX150 core board J4/J5",
              (40.0, 18.0), size=3.5)
    root.text("J4 = CONN A (banks 7/8): VGA, PS/2 x2, UART, I2C, SPI-NOR, microSD, LEDs, "
              "buttons, buzzer, IR.   J5 = CONN B (banks 3/4): 4-wide HyperRAM (39 pins).",
              (40.0, 26.0), size=2.4)
    root.text("Connectivity is by GLOBAL LABEL (net = label name across all sheets); see "
              "the per-block sub-sheets below for the actual parts.", (40.0, 32.0), size=2.4)

    # lay sheet symbols in two rows under the connectors
    positions = [(20, 230), (90, 230), (160, 230), (230, 230),
                 (20, 270), (90, 270), (160, 270), (230, 270)]
    for sh, (x, y), page in zip(subs, positions, range(2, 10)):
        root.add_subsheet(sh, (float(x), float(y)), (55.0, 26.0), page)

    root.render("IADTM I/O Daughterboard - Root", extra_sheets=root.emit_sheet_symbols())
    for sh in subs:
        title = "IADTM I/O Board - " + sh.name
        sh.render(title)
    write_pro(subs)
    write_symbol_lib()
    write_sym_lib_table()
    print(f"generated root + {len(subs)} sub-sheets + iolib.kicad_sym")

if __name__ == "__main__":
    main()
