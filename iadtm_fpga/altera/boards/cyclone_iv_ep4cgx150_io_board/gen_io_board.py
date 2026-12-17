#!/usr/bin/env python3
# Author: Kyle D. Gilsdorf
"""
Generator for the IADTM I/O daughterboard KiCad 9 project.

This emits a *connectivity-complete* hierarchical schematic (no PCB layout):
every J4/J5 header pin and every peripheral block from doc/io_board_plan.md is
captured. Connectivity is expressed with **global labels** (one net = one label
name across all sheets) rather than drawn wires, so the netlist is exact and the
files are guaranteed to open in eeschema 9.

Authoritative sources (parsed at run time, never transcribed by hand):
    - ../../cyclone_iv/qmtech_ep4cgx150/syn/fpga_top.qsf : signal -> FPGA ball
    - ../../cyclone_iv/qmtech_ep4cgx150/README.md         : header pin -> FPGA ball

Symbols are generic rectangular boxes with correctly named/numbered pins. They
are real, valid KiCad symbols (openable, ERC-able); swap them for vendor symbols
in eeschema as the design firms up.
"""
import os, re, uuid, math

HERE = os.path.dirname(os.path.abspath(__file__))
QSF  = os.path.normpath(os.path.join(HERE, "..", "..", "cyclone_iv", "qmtech_ep4cgx150", "syn", "fpga_top.qsf"))
J4J5 = os.path.normpath(os.path.join(HERE, "..", "..", "cyclone_iv", "qmtech_ep4cgx150", "README.md"))
PROJECT = "iadtm_io_board"

P = 2.54          # pin pitch (mm)
PINLEN = 2.54     # pin length
STUB = 2.54       # label stub length

def U():
    return str(uuid.uuid4())

def snap(v, g=1.27):
    """Snap a coordinate to the schematic grid so pin/wire/label endpoints align."""
    return round(v / g) * g

ROOT_UUID = U()   # uuid of the root .kicad_sch file

# ----------------------------------------------------------------------------
# Source parsing
# ----------------------------------------------------------------------------
def norm_net(sig):
    """vga_r[0] -> VGA_R0 ; hr_dq[31] -> HR_DQ31 ; ps2_kbd_clk -> PS2_KBD_CLK"""
    return sig.replace("[", "").replace("]", "").upper()

def parse_qsf(path):
    """Return ball(str like 'C21') -> net name, for I/O-board signals only."""
    ball2net = {}
    pat = re.compile(r"set_location_assignment\s+PIN_(\S+)\s+-to\s+(\S+)")
    for line in open(path, encoding="utf-8", errors="replace"):
        line = line.split("#")[0].strip()
        m = pat.search(line)
        if not m:
            continue
        ball, sig = m.group(1), m.group(2)
        ball2net[ball] = norm_net(sig)
    return ball2net

def parse_j4j5(path):
    """Return {'A': {pin:ball}, 'B': {pin:ball}} for both HDR_32x2 connectors."""
    conns = {"A": {}, "B": {}}
    cur = None
    for line in open(path, encoding="utf-8", errors="replace"):
        if line.startswith("#### CONN A -"):
            cur = "A"
        elif line.startswith("#### CONN B -"):
            cur = "B"
        cells = [cell.strip() for cell in line.strip().strip("|").split("|")]
        if cur and len(cells) == 12 and cells[0].isdigit() and cells[6].isdigit():
            conns[cur][int(cells[0])] = cells[2]
            conns[cur][int(cells[6])] = cells[8]
    expected = set(range(1, 65))
    for name, pins in conns.items():
        missing = sorted(expected - pins.keys())
        if missing:
            raise ValueError(f"CONN {name} pinout is incomplete; missing pins: {missing}")
    return conns

BALL2NET = parse_qsf(QSF)
CONN = parse_j4j5(J4J5)

def conn_pin_net(conn, pin):
    """Net name for a physical header pin (power pins fixed; signal pins via ball)."""
    # QMTECH schematic U4/U5 (core-board manual Figure 2-9): GND on 1-2, 5-6 and 61-62,
    # 3V3 on 3-4, VIN on 63-64; FPGA I/O on 7-60.
    if pin in (1, 2, 5, 6, 61, 62):
        return "GND"
    if pin in (3, 4):
        return "+3V3"
    if pin in (63, 64):
        return "VIN"
    ball = CONN[conn].get(pin)
    if ball and ball in BALL2NET:
        return BALL2NET[ball]
    return f"J{'4' if conn=='A' else '5'}_P{pin}_SPARE"   # unused header pin

# ----------------------------------------------------------------------------
# Symbol library  (generic boxes, generated geometry)
# ----------------------------------------------------------------------------
class SymDef:
    """A generic rectangular symbol: pins on left and right, 2.54 pitch."""
    def __init__(self, name, ref_prefix, left, right, width=25.4):
        # left/right are lists of (number, name) tuples, top -> bottom
        self.name = name
        self.ref_prefix = ref_prefix
        self.left = left
        self.right = right
        self.width = snap(width)        # keep right-side pins on grid
        self.rows = max(len(left), len(right), 1)
        self.height = (self.rows + 1) * P
        # local pin connection coords keyed by pin number
        self.pin_xy = {}
        self.pin_angle = {}
        top = (self.rows - 1) * P / 2.0
        for i, (num, _) in enumerate(left):
            self.pin_xy[num] = (-PINLEN, top - i * P)
            self.pin_angle[num] = 0          # extends right into body
        for i, (num, _) in enumerate(right):
            self.pin_xy[num] = (self.width + PINLEN, top - i * P)
            self.pin_angle[num] = 180        # extends left into body

    def lib_id(self):
        return f"iolib:{self.name}"

    def emit_def(self):
        half_h = self.height / 2.0
        s = []
        s.append(f'\t\t(symbol "iolib:{self.name}"')
        s.append('\t\t\t(pin_names (offset 0.508))')
        s.append('\t\t\t(exclude_from_sim no)')
        s.append('\t\t\t(in_bom yes)')
        s.append('\t\t\t(on_board yes)')
        s.append(f'\t\t\t(property "Reference" "{self.ref_prefix}" (at 0 {half_h+1.27:.3f} 0)')
        s.append('\t\t\t\t(effects (font (size 1.27 1.27))))')
        s.append(f'\t\t\t(property "Value" "{self.name}" (at 0 {-half_h-1.27:.3f} 0)')
        s.append('\t\t\t\t(effects (font (size 1.27 1.27))))')
        s.append('\t\t\t(property "Footprint" "" (at 0 0 0)')
        s.append('\t\t\t\t(effects (font (size 1.27 1.27)) (hide yes)))')
        s.append('\t\t\t(property "Datasheet" "" (at 0 0 0)')
        s.append('\t\t\t\t(effects (font (size 1.27 1.27)) (hide yes)))')
        s.append('\t\t\t(property "Description" "" (at 0 0 0)')
        s.append('\t\t\t\t(effects (font (size 1.27 1.27)) (hide yes)))')
        # graphic body
        s.append(f'\t\t\t(symbol "{self.name}_0_1"')
        s.append(f'\t\t\t\t(rectangle (start 0 {half_h:.3f}) (end {self.width:.3f} {-half_h:.3f})')
        s.append('\t\t\t\t\t(stroke (width 0.254) (type default))')
        s.append('\t\t\t\t\t(fill (type background)))')
        s.append('\t\t\t)')
        # pins
        s.append(f'\t\t\t(symbol "{self.name}_1_1"')
        for num, name in self.left:
            x, y = self.pin_xy[num]
            s.append(self._pin(num, name, x, y, 0))
        for num, name in self.right:
            x, y = self.pin_xy[num]
            s.append(self._pin(num, name, x, y, 180))
        s.append('\t\t\t)')
        s.append('\t\t\t(embedded_fonts no)')
        s.append('\t\t)')
        return "\n".join(s)

    def _pin(self, num, name, x, y, angle):
        nm = name if name else "~"
        return ("\t\t\t\t(pin passive line\n"
                f"\t\t\t\t\t(at {x:.3f} {y:.3f} {angle})\n"
                f"\t\t\t\t\t(length {PINLEN})\n"
                f'\t\t\t\t\t(name "{nm}" (effects (font (size 1.016 1.016))))\n'
                f'\t\t\t\t\t(number "{num}" (effects (font (size 1.016 1.016)))))')

# registry of symbol defs actually used, per file
SYMREG = {}
def reg(symdef):
    SYMREG.setdefault(symdef.name, symdef)
    return symdef

def write_symbol_lib():
    """Emit iolib.kicad_sym (project symbol library) so lib_ids resolve in eeschema."""
    out = ['(kicad_symbol_lib', '\t(version 20241209)',
           '\t(generator "iadtm_io_board_gen")', '\t(generator_version "9.0")']
    for sd in SYMREG.values():
        block = sd.emit_def()                       # 2-tab indent, name "iolib:NAME"
        block = block.replace(f'"iolib:{sd.name}"', f'"{sd.name}"', 1)
        out.append("\n".join(line[1:] for line in block.split("\n")))  # dedent one tab
    out.append(')')
    with open(os.path.join(HERE, "iolib.kicad_sym"), "w", encoding="utf-8") as f:
        f.write("\n".join(out) + "\n")

def write_sym_lib_table():
    with open(os.path.join(HERE, "sym-lib-table"), "w", encoding="utf-8") as f:
        f.write('(sym_lib_table\n\t(version 7)\n'
                '\t(lib (name "iolib")(type "KiCad")'
                '(uri "${KIPRJMOD}/iolib.kicad_sym")(options "")'
                '(descr "Generic boxes for the IADTM I/O daughterboard"))\n)\n')

# convenience builders --------------------------------------------------------
def two_pin(name, ref, p1="1", p2="2", n1="", n2="", width=7.62):
    return SymDef(name, ref, [(p1, n1)], [(p2, n2)], width=width)

# ----------------------------------------------------------------------------
# Schematic content emit (placed instances + wires + global labels)
# ----------------------------------------------------------------------------
class Sheet:
    def __init__(self, name, fname, sheet_uuid, paper="A3"):
        self.name = name
        self.fname = fname
        self.uuid = sheet_uuid           # sheet-instance uuid (in parent)
        self.file_uuid = U()             # this file's own uuid
        self.paper = paper
        self.body = []                   # list of s-expr strings (instances/wires/labels/text)
        self.used = {}                   # symdefs used here

    def place(self, symdef, ref, value, at, footprint="", netmap=None, mirror_label=True, fields=None):
        """Place a symbol; attach a stub wire + global label to each pin via netmap{num:net}."""
        reg(symdef); self.used[symdef.name] = symdef
        px, py = snap(at[0]), snap(at[1])
        s = []
        s.append('\t(symbol')
        s.append(f'\t\t(lib_id "{symdef.lib_id()}")')
        s.append(f'\t\t(at {px:.3f} {py:.3f} 0)')
        s.append('\t\t(unit 1)')
        s.append('\t\t(exclude_from_sim no)(in_bom yes)(on_board yes)(dnp no)')
        s.append(f'\t\t(uuid "{U()}")')
        s.append(f'\t\t(property "Reference" "{ref}" (at {px:.3f} {py - symdef.height/2 - 1.27:.3f} 0)')
        s.append('\t\t\t(effects (font (size 1.27 1.27))))')
        s.append(f'\t\t(property "Value" "{value}" (at {px:.3f} {py + symdef.height/2 + 1.27:.3f} 0)')
        s.append('\t\t\t(effects (font (size 1.27 1.27))))')
        s.append(f'\t\t(property "Footprint" "{footprint}" (at {px:.3f} {py:.3f} 0)')
        s.append('\t\t\t(effects (font (size 1.016 1.016)) (hide yes)))')
        for name, field_value in (fields or {}).items():
            s.append(f'\t\t(property "{name}" "{field_value}" (at {px:.3f} {py:.3f} 0)')
            s.append('\t\t\t(effects (font (size 1.016 1.016)) (hide yes)))')
        for num in list(symdef.pin_xy.keys()):
            s.append(f'\t\t(pin "{num}" (uuid "{U()}"))')
        s.append('\t\t(instances')
        s.append(f'\t\t\t(project "{PROJECT}"')
        path = f"/{ROOT_UUID}" if self.is_root else f"/{ROOT_UUID}/{self.uuid}"
        s.append(f'\t\t\t\t(path "{path}" (reference "{ref}") (unit 1))')
        s.append('\t\t\t)')
        s.append('\t\t)')
        s.append('\t)')
        self.body.append("\n".join(s))
        # attach nets
        netmap = netmap or {}
        for num, (lx, ly) in symdef.pin_xy.items():
            ax, ay = px + lx, py - ly        # KiCad mirrors lib Y when placed
            net = netmap.get(num)
            if not net:
                continue
            ang = symdef.pin_angle[num]
            if ang == 0:        # left pin: stub goes further left
                ex, ey = ax - STUB, ay
                lang = 180
            else:               # right pin: stub goes right
                ex, ey = ax + STUB, ay
                lang = 0
            self.wire((ax, ay), (ex, ey))
            self.glabel(net, (ex, ey), lang)

    is_root = False

    def wire(self, a, b):
        self.body.append(
            f'\t(wire (pts (xy {a[0]:.3f} {a[1]:.3f}) (xy {b[0]:.3f} {b[1]:.3f}))\n'
            f'\t\t(stroke (width 0) (type default)) (uuid "{U()}"))')

    def glabel(self, net, at, angle=0):
        self.body.append(
            f'\t(global_label "{net}" (shape bidirectional) (at {at[0]:.3f} {at[1]:.3f} {angle})\n'
            f'\t\t(fields_autoplaced yes)\n'
            f'\t\t(effects (font (size 1.27 1.27)) (justify {"right" if angle==180 else "left"}))\n'
            f'\t\t(uuid "{U()}")\n'
            f'\t\t(property "Intersheetrefs" "${{INTERSHEET_REFS}}" (at {at[0]:.3f} {at[1]:.3f} {angle})\n'
            f'\t\t\t(effects (font (size 1.27 1.27)) (hide yes))))')

    def text(self, txt, at, size=2.0):
        self.body.append(
            f'\t(text "{txt}" (at {at[0]:.3f} {at[1]:.3f} 0)\n'
            f'\t\t(effects (font (size {size} {size})) (justify left)) (uuid "{U()}"))')

    def render(self, title, extra_sheets=None):
        out = []
        out.append("(kicad_sch")
        out.append(f'\t(version 20250114)')
        out.append('\t(generator "eeschema")')
        out.append('\t(generator_version "9.0")')
        out.append(f'\t(uuid "{self.file_uuid}")')
        out.append(f'\t(paper "{self.paper}")')
        out.append('\t(title_block')
        out.append(f'\t\t(title "{title}")')
        out.append('\t\t(company "IADTM")')
        out.append('\t)')
        out.append('\t(lib_symbols')
        for sd in self.used.values():
            out.append(sd.emit_def())
        out.append('\t)')
        out.extend(self.body)
        if extra_sheets:
            out.extend(extra_sheets)
        if self.is_root:
            out.append('\t(sheet_instances')
            out.append('\t\t(path "/" (page "1"))')
            out.append('\t)')
        out.append('\t(embedded_fonts no)')
        out.append(')')
        with open(os.path.join(HERE, self.fname), "w", encoding="utf-8") as f:
            f.write("\n".join(out) + "\n")


class RootSheet(Sheet):
    is_root = True
    def __init__(self):
        super().__init__("Root", f"{PROJECT}.kicad_sch", ROOT_UUID, paper="A2")
        self.file_uuid = ROOT_UUID
        self.subsheets = []   # (Sheet, at, size, page)

    def add_subsheet(self, sheet, at, size, page):
        self.subsheets.append((sheet, at, size, page))

    def emit_sheet_symbols(self):
        out = []
        for sh, (x, y), (w, h), page in self.subsheets:
            out.append('\t(sheet')
            out.append(f'\t\t(at {x:.3f} {y:.3f})')
            out.append(f'\t\t(size {w:.3f} {h:.3f})')
            out.append('\t\t(exclude_from_sim no)(in_bom yes)(on_board yes)(dnp no)')
            out.append('\t\t(stroke (width 0.1524) (type solid))')
            out.append('\t\t(fill (color 0 0 0 0.0000))')
            out.append(f'\t\t(uuid "{sh.uuid}")')
            out.append(f'\t\t(property "Sheetname" "{sh.name}" (at {x:.3f} {y-0.7625:.3f} 0)')
            out.append('\t\t\t(effects (font (size 1.524 1.524)) (justify left bottom)))')
            out.append(f'\t\t(property "Sheetfile" "{sh.fname}" (at {x:.3f} {y+h+1.0:.3f} 0)')
            out.append('\t\t\t(effects (font (size 1.524 1.524)) (justify left top)))')
            out.append('\t\t(instances')
            out.append(f'\t\t\t(project "{PROJECT}"')
            out.append(f'\t\t\t\t(path "/{ROOT_UUID}" (page "{page}"))')
            out.append('\t\t\t)')
            out.append('\t\t)')
            out.append('\t)')
        return out
