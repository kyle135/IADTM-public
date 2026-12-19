#!/usr/bin/env python3
# Author: Kyle D. Gilsdorf
"""Generate the Mega Drive Gate 5 test screens and their reference frames (self-written).

Writes, into the output directory:
  md_gate5_data.inc     vasm include for sw/md_gate5.s: the raster screen's
                        H-interrupt splits and V-interrupt restore as code, the screen
                        table, and for each screen its register words (display off
                        first; the ROM turns it on after the blocks) and the VRAM, CRAM
                        and VSRAM blocks to write
  md_gate5_frame<n>.hex the picture screen n must show: the width, then one word
                        per pixel, left to right, top to bottom, 224 lines: bits 11-0
                        {R, G, B} (4 bits each, twice the CRAM value), bit 12 set where
                        the backdrop shows
  md_gate5_frame<n>.png the same picture, to look at

Five screens, H32 and H40, with tiles, name tables, colours and scroll values from a
seeded generator: every plane size, every H scroll mode, both V scroll modes with fine
H scroll (the left column), the window on each side with the window bug, the left
column blank, the prohibited plane sizes, and a raster screen whose H-interrupt changes
plane A's table, the backdrop, the H scroll table, the plane size and VSRAM at line
112, then blanks the display from line 223. The backdrop and the display bit act at
once, so the program writes those two in the horizontal blank before the line.

The reference draws each pixel on its own from the rules in hdl/md_vdp.sv's header and
the unit README (Gate 5): for pixel x of line y and each plane it works out the
16-pixel column, the scroll values, the name entry and the pattern nibble, then
composes A, B and the backdrop. Line y uses the registers and VSRAM as they are at the
V step to y; VRAM and CRAM as they are at the end of the setup. It shares no code with
the RTL, which draws tile by tile. A read of VRAM no screen wrote is an error, so the
pictures never depend on VRAM's power-up contents.

usage: md_gate5_gen.py <output directory>
"""
import os
import random
import struct
import sys
import zlib

LINES = 224
TILES = 0x0000                  # 256 tiles, 8 KiB
HS_TABLES = (0xF000, 0xF400)    # register 13 = $3C, $3D
WINDOW = 0xE000                 # register 3 = $38
RASTER_SCREEN = 4
SPLIT_LINE = (112, 223)         # first line each split shows on
HINT_N = 110                    # H-interrupts after lines 110 and 221
DISPLAY_ON = 0x8164             # display on, V-interrupt on, Mode 5 (the ROM writes it)


# --------------------------------------------------------------------------------------
# VDP state as the 68000 leaves it
# --------------------------------------------------------------------------------------
class Vdp:
    def __init__(self):
        self.vram = [None] * 0x10000     # bytes; None = never written
        self.cram = [None] * 64          # 9-bit {B, G, R}
        self.vsram = [0] * 40
        self.reg = [0] * 24

    def vram_word(self, adr, w):
        self.vram[adr & 0xFFFF] = w >> 8
        self.vram[(adr + 1) & 0xFFFF] = w & 0xFF

    def rd(self, adr):
        b = self.vram[adr & 0xFFFF]
        if b is None:
            raise RuntimeError("the reference read VRAM $%04X, which no screen wrote" % adr)
        return b


def cram_word(c9):
    """The CRAM word for a 9-bit {B, G, R} colour."""
    return ((c9 >> 6) & 7) << 9 | ((c9 >> 3) & 7) << 5 | (c9 & 7) << 1


# --------------------------------------------------------------------------------------
# Reference: one pixel at a time
# --------------------------------------------------------------------------------------
SIZE_SHIFT = {0: 6, 1: 7, 2: 0, 3: 8}            # register 16 bits 1-0: row stride
SIZE_COLS = {0: 0x0F, 1: 0x1F, 2: 0x0F, 3: 0x3F}  # column mask, 2-cell units
SIZE_ROWS = {0: 0x0FF, 1: 0x1FF, 2: 0x2FF, 3: 0x3FF}
HS_MASK = {0: 0x00, 1: 0x07, 2: 0xF8, 3: 0xFF}


def tile_pixel(v, entry, row, px):
    """{priority, palette, colour} of pixel px (0-7) of row (0-7) of an entry."""
    if entry & 0x1000:
        row = 7 - row
    if entry & 0x0800:
        px = 7 - px
    adr = (entry & 0x7FF) * 32 + row * 4 + px // 2
    b = v.rd(adr)
    nib = (b >> 4) if px % 2 == 0 else (b & 15)
    return (entry >> 15) & 1, (entry >> 13) & 3, nib


def rd_word(v, adr):
    return v.rd(adr) << 8 | v.rd(adr + 1)


def line_window(reg, y):
    down, wvp = reg[18] >> 7, reg[18] & 0x1F
    return (y >= wvp * 8) if down else (y < wvp * 8)


def in_window(reg, y, x):
    if line_window(reg, y):
        return True
    rigt, whp = reg[17] >> 7, reg[17] & 0x1F
    col = x // 16
    return (col >= whp) if rigt else (col < whp)


def plane_pixel(v, reg, vsram, y, x, plane_a):
    h40 = reg[12] & 1
    hs_adr = ((reg[13] & 0x3F) << 10) + ((y & HS_MASK[reg[11] & 3]) << 2) + (0 if plane_a else 2)
    hs = rd_word(v, hs_adr) & 0x3FF
    fine = hs & 15
    c = (x - fine) // 16                     # the 16-pixel column drawn at x
    px = (x - fine) - 16 * c                 # 0-15 within it
    rigt, whp = reg[17] >> 7, reg[17] & 0x1F
    first = whp if (plane_a and not rigt) else 0
    left = (c == -1) or (c == first - 1)
    col = c - (hs >> 4)
    if plane_a and not rigt and whp > 0 and c == whp - 1 and fine != 0:
        col += 1                             # the window bug
    if not (reg[11] & 4):
        vs = vsram[0 if plane_a else 1]
    elif left:
        vs = (vsram[38] & vsram[39]) if h40 else 0
    else:
        vs = vsram[2 * c + (0 if plane_a else 1)]
    hsz, vsz = reg[16] & 3, (reg[16] >> 4) & 3
    vl = (y + vs) & SIZE_ROWS[vsz]
    base = ((reg[2] >> 3) & 7) * 0x2000 if plane_a else (reg[4] & 7) * 0x2000
    adr = base + (((vl >> 3) << SIZE_SHIFT[hsz]) & 0x1FC0) + ((col & SIZE_COLS[hsz]) << 2) \
        + ((px >> 3) << 1)
    return tile_pixel(v, rd_word(v, adr), vl & 7, px & 7)


def window_pixel(v, reg, y, x):
    h40 = reg[12] & 1
    base = ((reg[3] >> 1) & 0x1E) * 0x800 if h40 else ((reg[3] >> 1) & 0x1F) * 0x800
    adr = base + (y // 8) * (128 if h40 else 64) + (x // 8) * 2
    return tile_pixel(v, rd_word(v, adr), y & 7, x & 7)


def draw(v, line_state):
    """The frame: line_state(y) gives (registers, VSRAM) for line y."""
    reg0, _ = line_state(0)
    width = 320 if reg0[12] & 1 else 256
    frame = []
    for y in range(LINES):
        reg, vsram = line_state(y)
        assert (320 if reg[12] & 1 else 256) == width
        for x in range(width):
            bd = reg[7] & 0x3F
            shows_bd = True
            if not (reg[1] & 0x40) or ((reg[0] & 0x20) and x < 8):
                ci = bd
            else:
                b = plane_pixel(v, reg, vsram, y, x, False)
                a = window_pixel(v, reg, y, x) if in_window(reg, y, x) \
                    else plane_pixel(v, reg, vsram, y, x, True)
                ci = bd
                for p in ((a, 1), (b, 1), (a, 0), (b, 0)):
                    (pri, pal, nib), want = p
                    if nib != 0 and pri == want:
                        ci = pal * 16 + nib
                        shows_bd = False
                        break
            c9 = v.cram[ci]
            if c9 is None:
                raise RuntimeError("the reference read CRAM %d, which no screen wrote" % ci)
            r, g, b_ = c9 & 7, (c9 >> 3) & 7, (c9 >> 6) & 7
            frame.append(shows_bd << 12 | (2 * r) << 8 | (2 * g) << 4 | (2 * b_))
    return width, frame


# --------------------------------------------------------------------------------------
# Screens
# --------------------------------------------------------------------------------------
class Screen:
    def __init__(self, name):
        self.name = name
        self.regs = []          # register words, in order (display off first)
        self.blocks = []        # (command long, [words])
        self.splits = []        # [(first line, [register words], {vsram index: value})]
        self.restore = None     # ([register words], {vsram index: value})


def cmd_vram(a):
    return (0x4000 | (a & 0x3FFF)) << 16 | (a >> 14) & 3


def cmd_cram(a):
    return (0xC000 | a) << 16


def cmd_vsram(a):
    return (0x4000 | a) << 16 | 0x0010


def rand_entry(rng, blank):
    tile = 0 if rng.random() < blank else rng.randrange(1, 256)
    return rng.randrange(2) << 15 | rng.randrange(4) << 13 | rng.randrange(2) << 12 \
        | rng.randrange(2) << 11 | tile


def table(rng, cells, blank):
    return [rand_entry(rng, blank) for _ in range(cells)]


def make_screens(rng):
    screens = []
    v = Vdp()

    def regw(n, d):
        return 0x8000 | n << 8 | d

    def apply_regs(words):
        for w in words:
            v.reg[(w >> 8) & 0x1F] = w & 0xFF

    def apply_blocks(blocks):
        for cmd, words in blocks:
            hi, lo = cmd >> 16, cmd & 0xFFFF
            code = (hi >> 14) | ((lo >> 4) & 0xF) << 2
            adr = (hi & 0x3FFF) | (lo & 3) << 14
            for i, w in enumerate(words):
                a = adr + 2 * i
                if code == 1:
                    v.vram_word(a, w)
                elif code == 3:
                    v.cram[(a >> 1) & 63] = (w >> 9 & 7) << 6 | (w >> 5 & 7) << 3 | (w >> 1 & 7)
                elif code == 5:
                    if (a >> 1) < 40:
                        v.vsram[a >> 1] = w & 0x7FF
                else:
                    raise RuntimeError("bad block command %08X" % cmd)

    def hs_table(base, rnd=True):
        words = []
        for y in range(LINES):
            words += [rng.randrange(0x400) if rnd else 0, rng.randrange(0x400) if rnd else 0]
        return (cmd_vram(base), words)

    def vsram_block():
        return (cmd_vsram(0), [rng.randrange(0x800) for _ in range(40)])

    def common(h40, lcb, hint, nt_a, nt_b, hs_sel, hscr, vscr, size, wh=0, wv=0, bd=None):
        """Register words for a screen: display off, then the settings."""
        if bd is None:
            bd = rng.randrange(64)
        return [regw(1, 0x24),                          # display off, V-int on, Mode 5
                regw(0, 0x04 | (0x20 if lcb else 0) | (0x10 if hint else 0)),
                regw(2, nt_a >> 10), regw(3, WINDOW >> 10), regw(4, nt_b >> 13),
                regw(5, 0x7C), regw(6, 0), regw(7, bd), regw(10, HINT_N if hint else 0xFF),
                regw(11, (4 if vscr else 0) | hscr), regw(12, 0x81 if h40 else 0x00),
                regw(13, HS_TABLES[hs_sel] >> 10), regw(15, 2), regw(16, size),
                regw(17, wh), regw(18, wv)]

    def finish(s):
        apply_regs(s.regs)
        apply_blocks(s.blocks)
        apply_regs([DISPLAY_ON])                        # the ROM's, after the blocks
        screens.append((s, [list(v.reg), list(v.vsram)]))

    # Tiles 1-255 (tile 0 transparent) and the 64 colours: written with screen 0.
    tiles = [0] * 16
    for t in range(1, 256):
        for r in range(8):
            nib = [0 if rng.random() < 0.25 else rng.randrange(1, 16) for _ in range(8)]
            tiles += [nib[0] << 12 | nib[1] << 8 | nib[2] << 4 | nib[3],
                      nib[4] << 12 | nib[5] << 8 | nib[6] << 4 | nib[7]]
    colours = [rng.randrange(512) for _ in range(64)]

    # 0: H32, 64 x 32 planes, full-screen scroll.
    s = Screen("h32_full_scroll")
    s.regs = common(False, False, False, 0x2000, 0x4000, 0, 0, False, 0x01)
    s.blocks = [(cmd_vram(TILES), tiles), (cmd_cram(0), [cram_word(c) for c in colours]),
                (cmd_vram(0x2000), table(rng, 64 * 32, 0.3)),
                (cmd_vram(0x4000), table(rng, 64 * 32, 0.0)),
                hs_table(HS_TABLES[0]), vsram_block()]
    finish(s)

    # 1: H40, 64 x 64, per-line H scroll, 2-cell V scroll (the left column), left
    # column blank.
    s = Screen("h40_line_hscroll_column_vscroll")
    s.regs = common(True, True, False, 0x6000, 0x8000, 1, 3, True, 0x11)
    s.blocks = [(cmd_vram(0x6000), table(rng, 64 * 64, 0.3)),
                (cmd_vram(0x8000), table(rng, 64 * 64, 0.0)),
                hs_table(HS_TABLES[1]), vsram_block()]
    finish(s)

    # 2: H40, 128 x 32, per-cell H scroll, a left window 5 columns wide (the window
    # bug where plane A has a fine scroll).
    s = Screen("h40_cell_hscroll_window_left")
    s.regs = common(True, False, False, 0xA000, 0xC000, 0, 2, False, 0x03, wh=0x05)
    s.blocks = [(cmd_vram(0xA000), table(rng, 128 * 32, 0.3)),
                (cmd_vram(0xC000), table(rng, 128 * 32, 0.0)),
                (cmd_vram(WINDOW), table(rng, 2048, 0.1)),
                hs_table(HS_TABLES[0]), vsram_block()]
    finish(s)

    # 3: H32, 32 x 64, H scroll mode 01 (lines 0-7 repeat), 2-cell V scroll, a right
    # window from column 6, and the whole line window from line 160.
    s = Screen("h32_window_right_down")
    s.regs = common(False, False, False, 0x2000, 0x4000, 1, 1, True, 0x10,
                    wh=0x86, wv=0x94)
    s.blocks = [(cmd_vram(0x2000), table(rng, 32 * 64, 0.3)),
                (cmd_vram(0x4000), table(rng, 32 * 64, 0.0)),
                (cmd_vram(WINDOW), table(rng, 2048, 0.1)),
                hs_table(HS_TABLES[1]), vsram_block()]
    finish(s)

    # 4: H40, window on lines 0-23, plane size $02 (the prohibited width: a row stride
    # of 1 byte); the H-interrupt after line 110 switches plane A's table, the
    # backdrop, the H scroll table, the plane size (to $21: 64 cells with the
    # prohibited row mask $2FF) and VSRAM 0 from line 112, the one after line 221
    # turns the display off from line 223; the V-interrupt restores the top. The
    # tables read lie in slots screens 1 and 2 filled.
    s = Screen("h40_raster_splits")
    bd_top, bd_low = 0x15, 0x2A
    s.regs = common(True, False, True, 0x6000, 0x8000, 0, 0, False, 0x02, wv=0x03,
                    bd=bd_top)
    s.blocks = [(cmd_vram(0x6000), table(rng, 32 * 32, 0.3)),
                (cmd_vram(0x8000), table(rng, 32 * 32, 0.0)),
                (cmd_vram(0xA000), table(rng, 32 * 32, 0.3)),
                (cmd_vram(WINDOW), table(rng, 2048, 0.1)),
                hs_table(HS_TABLES[0]), hs_table(HS_TABLES[1]), vsram_block()]
    vs0_low = rng.randrange(0x800)
    s.splits = [(SPLIT_LINE[0], [regw(2, 0xA000 >> 10), regw(7, bd_low),
                                 regw(13, HS_TABLES[1] >> 10), regw(16, 0x21)], {0: vs0_low}),
                (SPLIT_LINE[1], [regw(1, 0x24)], {})]
    finish(s)
    top_reg, top_vs = screens[-1][1]
    s.restore = ([DISPLAY_ON, regw(2, 0x6000 >> 10), regw(7, bd_top),
                  regw(13, HS_TABLES[0] >> 10), regw(16, 0x02)], {0: top_vs[0]})
    assert len(screens) - 1 == RASTER_SCREEN
    return screens


def frames(screens):
    """Draw each screen's frame, replaying the VRAM and CRAM writes screen by screen
    (a screen keeps what earlier screens wrote and it did not)."""
    out = []
    v = Vdp()
    for s, (reg, vsram) in screens:
        for cmd, words in s.blocks:
            hi, lo = cmd >> 16, cmd & 0xFFFF
            code = (hi >> 14) | ((lo >> 4) & 0xF) << 2
            adr = (hi & 0x3FFF) | (lo & 3) << 14
            for i, w in enumerate(words):
                a = adr + 2 * i
                if code == 1:
                    v.vram_word(a, w)
                elif code == 3:
                    v.cram[(a >> 1) & 63] = (w >> 9 & 7) << 6 | (w >> 5 & 7) << 3 | (w >> 1 & 7)

        def line_state(y, s=s, reg=reg, vsram=vsram):
            r, vs = list(reg), list(vsram)
            for first, words, vsw in s.splits:
                if y >= first:
                    for w in words:
                        r[(w >> 8) & 0x1F] = w & 0xFF
                    for i, val in vsw.items():
                        vs[i] = val
            return r, vs
        out.append(draw(v, line_state))
    return out


# --------------------------------------------------------------------------------------
# Output
# --------------------------------------------------------------------------------------
def write_png(path, width, frame):
    rows = b""
    for y in range(LINES):
        row = bytearray([0])
        for x in range(width):
            p = frame[y * width + x]
            row += bytes([((p >> 8) & 15) * 17, ((p >> 4) & 15) * 17, (p & 15) * 17])
        rows += bytes(row)

    def chunk(t, d):
        c = t + d
        return struct.pack(">I", len(d)) + c + struct.pack(">I", zlib.crc32(c) & 0xFFFFFFFF)
    png = b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", width, LINES, 8, 2, 0, 0, 0)) \
        + chunk(b"IDAT", zlib.compress(rows, 9)) + chunk(b"IEND", b"")
    with open(path, "wb") as f:
        f.write(png)


def dcw(words, per=16):
    out = []
    for i in range(0, len(words), per):
        out.append("        dc.w    " + ",".join("$%04X" % w for w in words[i:i + per]))
    return out


def code_writes(regs, vsw, label=None):
    """Register and VSRAM writes as code. With a label, for an H-interrupt: the registers
    that act at once (1, the display, and 7, the backdrop) are written last, in the
    horizontal blank at the end of the line the interrupt starts."""
    live = [w for w in regs if label and (w >> 8) & 0x1F in (1, 7)]
    out = []
    for w in regs:
        if w not in live:
            out.append("        move.w  #$%04X,(VDP_CTRL).l" % w)
    for i, val in sorted(vsw.items()):
        out.append("        move.l  #$%08X,(VDP_CTRL).l" % cmd_vsram(2 * i))
        out.append("        move.w  #$%04X,(VDP_DATA).l" % val)
    if live:
        out += ["        movem.l d0/a6,-(sp)", "        lea     VDP_CTRL,a6",
                "%s_a: move.w  (a6),d0" % label, "        btst    #2,d0",
                "        bne.s   %s_a" % label,
                "%s_b: move.w  (a6),d0" % label, "        btst    #2,d0",
                "        beq.s   %s_b" % label]
        out += ["        move.w  #$%04X,(a6)" % w for w in live]
        out.append("        movem.l (sp)+,d0/a6")
    out.append("        rts")
    return out


def write_inc(path, screens):
    L = ["; Generated by sw/md_gate5_gen.py: the Gate 5 screens. Do not edit.", "",
         "NSCREENS        equ     %d" % len(screens),
         "RASTER_SCREEN   equ     %d" % RASTER_SCREEN,
         "DISPLAY_ON      equ     $%04X" % DISPLAY_ON, ""]
    rs = screens[RASTER_SCREEN][0]
    L.append("raster_split1:")
    L += code_writes(rs.splits[0][1], rs.splits[0][2], "split1")
    L.append("raster_split2:")
    L += code_writes(rs.splits[1][1], rs.splits[1][2], "split2")
    L.append("raster_restore:")
    L += code_writes(*rs.restore)
    L.append("")
    L.append("screen_table:")
    for n in range(len(screens)):
        L.append("        dc.l    scr%d_regs,scr%d_blocks" % (n, n))
    L.append("")
    for n, (s, _) in enumerate(screens):
        L.append("; screen %d: %s" % (n, s.name))
        L.append("scr%d_regs:" % n)
        L += dcw(s.regs + [0])
        L.append("scr%d_blocks:" % n)
        for cmd, words in s.blocks:
            assert len(words) % 8 == 0, "blocks are written 8 words at a time"
            L.append("        dc.l    $%08X" % cmd)
            L.append("        dc.w    %d" % (len(words) // 8 - 1))
            L += dcw(words)
        L.append("        dc.l    0")
        L.append("")
    with open(path, "w") as f:
        f.write("\n".join(L) + "\n")


def main():
    if len(sys.argv) != 2:
        sys.exit(__doc__)
    out = sys.argv[1]
    os.makedirs(out, exist_ok=True)
    rng = random.Random(0x5313)
    screens = make_screens(rng)
    write_inc(os.path.join(out, "md_gate5_data.inc"), screens)
    for n, (width, frame) in enumerate(frames(screens)):
        with open(os.path.join(out, "md_gate5_frame%d.hex" % n), "w") as f:
            f.write("%04X\n" % width)
            f.write("\n".join("%04X" % p for p in frame) + "\n")
        write_png(os.path.join(out, "md_gate5_frame%d.png" % n), width, frame)


if __name__ == "__main__":
    main()
