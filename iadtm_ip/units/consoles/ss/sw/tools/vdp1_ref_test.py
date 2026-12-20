#!/usr/bin/env python3
# Author: Kyle D. Gilsdorf
"""Checks of vdp1_ref.py (Saturn Gate 6 step 1, make vdp1_ref).

Each check builds a command table by hand and compares the dots drawn with what Sega's VDP1
manual shows or says; the expected dots are written out here, from the figures where there
are any. Prints one line a group and the count; exits 1 if any check failed.
"""

import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from vdp1_ref import EWDR, EWLR, EWRR, FBCR, TVMR, State, draw, erase, rules  # noqa: E402

checks = fails = 0
CHAR, LUT, GRAD = 0x10000, 0x20000, 0x30000
SPD, ECD, MESH, CLIP, OUTER, PCLP, HSS, MON = (0x40, 0x80, 0x100, 0x400, 0x600, 0x800,
                                                0x1000, 0x8000)
RED = 0x801F


def check(got, want, what):
    global checks, fails
    checks += 1
    if got != want:
        fails += 1
        print(f"FAIL {what}: got {got}, want {want}")


def group(name, before=[0]):
    print(f"check {name}: {checks - before[0]} checks")
    before[0] = checks


def poke(st, a, *words):
    for k, d in enumerate(words):
        st.vram[a + 2 * k], st.vram[a + 2 * k + 1] = d >> 8 & 255, d & 255


def cmd(ctrl, mode=0, colr=0, size=0, xy=(), link=0, grad=GRAD, src=CHAR):
    xy = [c & 0xFFFF for p in xy for c in p]
    return [ctrl, link >> 3, mode, colr, src >> 3, size] + xy + [0] * (8 - len(xy)) + [grad >> 3]


def table(st, *cmds, at=0):
    """System clipping to the whole 512 x 256, local (0, 0), then cmds, then the end."""
    head = [cmd(9, xy=((0, 0), (0, 0), (511, 255))), cmd(10)] if at == 0 else []
    for k, c in enumerate(head + list(cmds) + [[0x8000]]):
        poke(st, at + 32 * k, *c)
    return st


def dots(st):
    w, h, n = st.shape()
    return {(x, y): st.get(x, y) for y in range(h) if any(st.fb[y * w * n:(y + 1) * w * n])
            for x in range(w) if st.get(x, y)}


def drawn(*cmds, st=None):
    st = table(st or State(), *cmds)
    draw(st)
    return dots(st)


def row(d, y, x0, n):
    return [d.get((x, y), 0) for x in range(x0, x0 + n)]


def pattern8(st, rows):
    """256-colour character data at CHAR."""
    for k, c in enumerate(c for r in rows for c in r):
        st.vram[CHAR + k] = c
    return st


# ---- the command table ----------------------------------------------------------------

def walk_table():
    def point(x, jump=0, link=0):
        return cmd(4 | jump << 12, 0xC0, RED, xy=((x, 1),) * 4, link=link)

    def xs(*cmds, sub=()):
        st = State()
        table(st, *sub, at=0x400)
        table(st, *cmds)
        draw(st)
        return sorted(x for x, _ in dots(st))
    sub = (point(20), point(21, 3), point(22))
    check(xs(point(1), point(2)), [1, 2], "next")
    check(xs(point(1, 1, 0x400), point(2), sub=sub[:1]), [1, 20], "assign")
    check(xs(point(1, 2, 0x400), point(2), sub=sub), [1, 2, 20, 21], "call and return")
    check(xs(point(1, 4), point(2)), [2], "skip next")
    check(xs(point(1, 5, 0x400), point(2), sub=sub[:1]), [20], "skip assign")
    check(xs(point(1, 6, 0x400), point(2), sub=(point(20), point(21, 7), point(22))),
          [2, 20], "skip call, skip return")
    group("command table: jump, call, return, skip, end (6.1)")


# ---- shapes ----------------------------------------------------------------------------

def scaling():
    """Figure 6.5, every row, drawn as a scaled sprite."""
    full = {3: "146", 4: "1357", 5: "02457", 6: "023467", 7: "0124567", 8: "01234567",
            9: "012334567", 10: "0122345567"}
    even = {3: "046", 4: "0246", 5: "02246", 6: "022446", 7: "0022446", 8: full[8],
            9: full[9], 10: full[10]}
    odd = {3: "157", 4: "1357", 5: "13357", 6: "133557", 7: "1133557", 8: full[8],
           9: full[9], 10: full[10]}
    for mode, eos, want in ((0, 0, full), (HSS, 0, even), (HSS, 1, odd)):
        for n, w in want.items():
            st = pattern8(State(), [range(1, 9)])
            st.w(FBCR, eos << 4)
            d = drawn(cmd(1, mode | 4 << 3 | ECD, 0, 0x0101,
                          ((10, 5), (0, 0), (9 + n, 5))), st=st)
            check("".join(str(c - 1) for c in row(d, 5, 10, n)), w, f"x {n}/8, {mode:X}, {eos}")
            check(len(d), n, "nothing else drawn")
    group("figure 6.5: shrinking, enlarging, high speed shrink")


def zoom_points():
    """Figure 6.3: fixed point (100, 50), width (40, 30)."""
    want = {5: (100, 50, 140, 80), 6: (80, 50, 120, 80), 7: (60, 50, 100, 80),
            9: (100, 35, 140, 65), 10: (80, 35, 120, 65), 11: (60, 35, 100, 65),
            13: (100, 20, 140, 50), 14: (80, 20, 120, 50), 15: (60, 20, 100, 50)}

    def bounds(zp, xb, yb):
        st = pattern8(State(), [[1] * 8])
        d = drawn(cmd(1 | zp << 8, 4 << 3, 0, 0x0101, ((100, 50), (xb, yb), (140, 80))), st=st)
        xs, ys = [x for x, _ in d], [y for _, y in d]
        area = (max(xs) - min(xs) + 1) * (max(ys) - min(ys) + 1)
        check(len(d), area, f"zoom point {zp}: filled")
        return min(xs), min(ys), max(xs), max(ys)
    check(bounds(0, 0, 0), (100, 50, 140, 80), "two corners")
    for zp, w in want.items():
        check(bounds(zp, 40, 30), w, f"zoom point {zp}")
    check(bounds(10, 5, 3), (98, 49, 103, 52), "odd widths round down")
    check(bounds(5, 0, 0), (100, 50, 100, 50), "width (0, 0) is one dot")
    group("figures 6.2 and 6.3: zoom points")


def flips():
    chars = [range(1, 9), range(11, 19)]
    for dirs, want in ((0, [chars[0], chars[1]]), (1, [chars[0][::-1], chars[1][::-1]]),
                       (2, [chars[1], chars[0]]), (3, [chars[1][::-1], chars[0][::-1]])):
        d = drawn(cmd(dirs << 4, 4 << 3, 0, 0x0102, ((30, 40),)), st=pattern8(State(), chars))
        check([row(d, 40, 30, 8), row(d, 41, 30, 8)], [list(r) for r in want], f"Dir {dirs}")
        check(len(d), 16, "size")
    d = drawn(cmd(1, 4 << 3, 0, 0x0102, ((37, 41), (0, 0), (30, 40))), st=pattern8(State(), chars))
    check([row(d, 40, 30, 8), row(d, 41, 30, 8)], [list(chars[1][::-1]), list(chars[0][::-1])],
          "corners reversed")
    turn = cmd(2, 4 << 3, 0, 0x0108, ((17, 10), (17, 17), (10, 17), (10, 10)))
    rows = [[8 * r + c + 1 for c in range(8)] for r in range(8)]
    d = drawn(turn, st=pattern8(State(), rows))
    check([row(d, 10 + y, 10, 8) for y in range(8)],
          [[rows[7 - x][y] for x in range(8)] for y in range(8)], "turned by 90 degrees")
    group("character direction (6.1, figure 6.4) and corners (1.1)")


def holes():
    """Figure 1.6: one diagonal step each way, as a polygon two dots long."""
    for dx, dy, f in ((1, 1, (11, 10)), (-1, -1, (9, 10)), (1, -1, (10, 9)), (-1, 1, (10, 11))):
        p, q = (10, 10), (10 + dx, 10 + dy)
        d = drawn(cmd(4, 0xC0 | PCLP, RED, xy=(p, q, q, p)))
        check(sorted(d), sorted([p, q, f]), f"polygon step ({dx}, {dy})")
        d = drawn(cmd(6, 0xC0 | PCLP, RED, xy=(p, q)))
        check(sorted(d), sorted([p, q]), f"line step ({dx}, {dy}) has no filler")
    rows = [[1, 2, 3, 4, 5, 6, 7, 8]]
    d = drawn(cmd(2, 4 << 3, 0, 0x0101, ((10, 10), (17, 17), (17, 17), (10, 10))),
              st=pattern8(State(), rows))
    check([d.get((11 + k, 10 + k)) for k in range(7)], rows[0][1:], "fillers take the new colour")
    for x, y in ((0, 0), (3, 0), (0, 5), (7, 2)):
        d = drawn(cmd(4, 0xC0, RED, xy=((x, y),) * 4))
        check(list(d), [(x, y)], "four equal vertices: one dot (7.7)")
    group("figure 1.6: hole filling")


def mesh():
    """Figures 6.8 and 6.9."""
    want = {3: (4, 6), 4: (3, 9), 5: (2, 12), 6: (2, 14), 7: (2, 13), 8: (1, 12), 9: (1, 11),
            10: (3, 10), 11: (4, 9), 12: (7, 8)}
    want = {(x, y) for y, (a, b) in want.items() for x in range(a, b + 1)}
    vert = ((1, 9), (5, 3), (14, 6), (8, 12))               # turned by 90 degrees
    d = set(drawn(cmd(4, 0xC0, RED, xy=vert)))
    check(sorted(d - want), [], "figure 6.8: no dot too many")
    check(sorted(want - d), [(2, 5), (3, 4), (4, 11)], "figure 6.8: the three open dots (VERIFY A)")
    m = set(drawn(cmd(4, 0xC0 | MESH, RED, xy=vert)))
    check(sorted(m ^ {(x, y) for x, y in want if (x + y) % 2 == 0}), [], "figure 6.8: the mesh")
    check(drawn(cmd(6, 0xC0 | MESH, RED, xy=((1, 14), (14, 1)))), {}, "figure 6.9: the line")
    check(drawn(cmd(5, 0xC0 | MESH, RED, xy=((8, 1), (14, 7), (7, 14), (1, 8)))), {},
          "figure 6.9: the polyline")
    check(len(drawn(cmd(6, 0xC0 | MESH, RED, xy=((2, 14), (14, 2))))), 13, "an even 45 degree line")
    group("figures 6.8 and 6.9: mesh, and a turned polygon")


def end_codes():
    """Figure 6.10 (a): 16 x 8 dots, the end codes' places, what is drawn each way."""
    ends = [(0, 11), (0, 12), (0, 14), (1, 5), (2, 5), (2,), (13,), (0, 1, 14, 15)]
    normal = [".##########.....", ".###########....", ".#############..", "#.###...........",
              "##.##...........", "##.#############", "#############.##", "................"]
    flipped = ["####.##########.", "###.###########.", "#.#############.", "##########.###..",
               "##########.##...", "#############.##", "##.#############", "................"]
    for colors, code in ((4, 255), (0, 15), (1, 15), (5, 0x7FFF)):
        for dirs, want in ((0, normal), (1, flipped)):
            st = State()
            for r in range(8):
                for c in range(16):
                    k = 16 * r + c
                    v = code if c in ends[r] else (0x8005 if colors == 5 else 5)
                    if colors == 4:
                        st.vram[CHAR + k] = v
                    elif colors == 5:
                        poke(st, CHAR + 2 * k, v)
                    else:
                        st.vram[CHAR + k // 2] |= v << (0 if k & 1 else 4)
            poke(st, LUT, *([0x8001] * 16))
            d = drawn(cmd(dirs << 4, colors << 3, LUT >> 3 if colors == 1 else 0, 0x0208,
                          ((20, 20),)), st=st)
            for r in range(8):
                got = "".join("#" if v else "." for v in row(d, 20 + r, 20, 16))
                check(got, want[r], f"mode {colors}, Dir {dirs}, row {r}")
    st = pattern8(State(), [[1, 255, 2, 255, 3, 4, 5, 6]])
    check(row(drawn(cmd(0, 4 << 3 | ECD, 0, 0x0101, ((0, 0),)), st=st), 0, 0, 8),
          [1, 255, 2, 255, 3, 4, 5, 6], "ECD = 1: a colour like any other")
    st = pattern8(State(), [[1, 255, 255, 2, 3, 4, 5, 6]])
    check(row(drawn(cmd(1, 4 << 3 | HSS, 0, 0x0101, ((0, 0), (0, 0), (3, 0))), st=st), 0, 0, 4),
          [1, 255, 3, 5], "high speed shrink ignores them")
    group("figure 6.10: end codes")


# ---- colours ---------------------------------------------------------------------------

def color_modes():
    """Table 6.4."""
    for bank, want in ((0x0000, (0x000D, 0x000D, 0x004D, 0x00CD)),
                       (0x0010, (0x001D, 0x000D, 0x004D, 0x00CD)),
                       (0x1230, (0x123D, 0x120D, 0x124D, 0x12CD))):
        for mode, w in zip((0, 2, 3, 4), want):
            st = pattern8(State(), [[0xD0 if mode == 0 else 0xCD]])
            d = drawn(cmd(0, mode << 3, bank, 0x0101, ((0, 0),)), st=st)
            check(d, {(0, 0): w}, f"bank {bank:04X}, mode {mode}")
    st = State()
    poke(st, CHAR, 0xABCD, 0x0000, 0x8000)
    check(drawn(cmd(0, 5 << 3, 0x1230, 0x0101, ((0, 0),)), st=st),
          {(0, 0): 0xABCD, (2, 0): 0x8000}, "RGB mode, transparent 0000H")
    st = State()
    poke(st, CHAR, 0x0123, 0x4567)
    poke(st, LUT, *range(0x9000, 0x9010))
    want = list(range(0x9000, 0x9008))
    check(row(drawn(cmd(0, 1 << 3 | SPD, LUT >> 3, 0x0101, ((0, 0),)), st=st), 0, 0, 8), want,
          "lookup table, code 0 drawn with SPD = 1")
    st.fb = bytearray(len(st.fb))
    check(row(drawn(cmd(0, 1 << 3, LUT >> 3, 0x0101, ((0, 0),)), st=st), 0, 0, 8), [0] + want[1:],
          "and transparent with SPD = 0")
    group("table 6.4: colour modes")


def calculation():
    def over(back, calc, color, shade=(0x4210,) * 4, kind=4, xy=((3, 3),) * 4):
        st = State()
        poke(st, GRAD, *shade)
        st.put(3, 3, back)
        return drawn(cmd(kind, 0xC0 | calc, color, xy=xy), st=st).get((3, 3), 0)
    src, back = 0x8000 | 9 << 10 | 20 << 5 | 31, 0x8000 | 31 << 10 | 3 << 5 | 4
    for calc, under, want in (
            (0, back, src), (1, back, 0x8000 | 15 << 10 | 1 << 5 | 2), (1, back & 0x7FFF, back & 0x7FFF),
            (1, 0, 0), (2, back, 0x8000 | 4 << 10 | 10 << 5 | 15),
            (3, back, 0x8000 | 20 << 10 | 11 << 5 | 17), (3, back & 0x7FFF, src), (3, 0, src),
            (4, back, src)):
        check(over(under, calc, src), want, f"calculation {calc} over {under:04X}")
    dark, light = (0x4210 - 5,) * 4, (0x4210 + 5 + (5 << 5),) * 4
    check(over(0, 4, src, dark), src - 5, "Gouraud: red - 5")
    check(over(0, 4, src, light), 0x8000 | 9 << 10 | 25 << 5 | 31, "Gouraud: clamped at 1FH")
    check(over(0, 4, src, (0,) * 4), 0x8000 | 0 << 10 | 4 << 5 | 15, "Gouraud: clamped at 0")
    check(over(0, 6, src, light), 0x8000 | 4 << 10 | 12 << 5 | 15, "Gouraud, then half")
    check(over(back, 7, src, light), 0x8000 | 20 << 10 | 14 << 5 | 17, "Gouraud, then the average")
    check(over(0, 7, src, light), 0x8000 | 9 << 10 | 25 << 5 | 31, "over MSB = 0: Gouraud alone")
    for g in range(32):                                     # table 5.3, on a middle grey
        check(over(0, 4, 0xC210, (g * 0x421,) * 4), 0x8000 | g * 0x421, f"table 5.3: {g:02X}H")
    st = State()                                            # a line, dark to bright
    poke(st, GRAD, 0, 0x1F, 0, 0)
    d = drawn(cmd(6, 0xC4, 0x8010, xy=((0, 0), (31, 0))), st=st)
    check([c & 31 for c in row(d, 0, 0, 32)], list(range(32)), "Gouraud along a line")
    st = State()                                            # down a polygon's edges
    poke(st, GRAD, 0, 0, 0x1F, 0x1F)
    d = drawn(cmd(4, 0xC4, 0x8010, xy=((0, 0), (3, 0), (3, 31), (0, 31))), st=st)
    check([d[2, y] & 31 for y in range(32)], list(range(32)), "Gouraud down a polygon")
    st = State()                                            # 7.8: both lines at a vertex
    for x in range(8):
        st.put(x, 3, 0x8000 | 16)
        st.put(x, 6, 0x8000 | 16)
    d = drawn(cmd(5, 0xC3, 0x8000, xy=((2, 3), (5, 3), (5, 6), (2, 6))), st=st)
    check((d[2, 3] & 31, d[3, 3] & 31), (4, 8), "half-transparent polyline: twice at a vertex")
    group("table 5.3 and 6.3: colour calculation")


def msb_on():
    st = State()
    st.put(5, 5, 0x1234)
    d = drawn(cmd(4, 0xC0 | MON, RED, xy=((4, 5), (6, 5), (6, 5), (4, 5))), st=st)
    check(d, {(4, 5): 0x8000, (5, 5): 0x9234, (6, 5): 0x8000}, "MSB on (6.3)")
    group("MSB on")


# ---- where dots go ----------------------------------------------------------------------

def clipping():
    big = ((-5, -5), (40, -5), (40, 40), (-5, 40))

    def area(mode):
        st = table(State(), cmd(9, xy=((0, 0), (0, 0), (20, 15))),
                   cmd(8, xy=((4, 5), (0, 0), (9, 8))), cmd(4, 0xC0 | mode, RED, xy=big))
        draw(st)
        return set(dots(st))
    full = {(x, y) for x in range(21) for y in range(16)}
    user = {(x, y) for x in range(4, 10) for y in range(5, 9)}
    check(area(0), full, "system clipping, its line included (7.1)")
    check(area(CLIP), user, "user clipping, inside, with the line (7.2)")
    check(area(OUTER), full - user, "user clipping, outside, without the line")
    d = drawn(cmd(10, xy=((100, -20),)), cmd(4, 0xC0, RED, xy=((-1, 21),) * 4))
    check(list(d), [(99, 1)], "local coordinates (7.3)")
    for pclp in (0, PCLP):
        # the row 1 E 2 3 E 4 5 6 from x = -3: read from the left it ends at its second
        # end code (x = 1); turned round by pre-clipping, at the first (x = -2).
        want = [3, 0, 4, 5, 6] if pclp == 0 else [3, 0, 0, 0, 0]
        st = pattern8(State(), [[1, 255, 2, 3, 255, 4, 5, 6]])
        d = drawn(cmd(0, 4 << 3 | pclp, 0, 0x0101, ((-3, 0),)), st=st)
        check(row(d, 0, 0, 5), want, f"figure 6.6: pre-clipping {'off' if pclp else 'on'}")
    group("clipping and local coordinates")


def depths():
    st = State()
    st.w(TVMR, 1)
    d = drawn(cmd(9, xy=((0, 0), (0, 0), (1023, 255))),
              cmd(4, 0xC0, 0x1234, xy=((1000, 9), (1001, 9), (1001, 9), (1000, 9))), st=st)
    check(d, {(1000, 9): 0x34, (1001, 9): 0x34}, "8 bits a dot, 1024 x 256")
    check((st.fb[9 * 1024 + 1000], st.fb[9 * 1024 + 1001]), (0x34, 0x34), "its address")
    st = State()
    st.w(TVMR, 3)
    d = drawn(cmd(9, xy=((0, 0), (0, 0), (511, 511))), cmd(4, 0xC0, 0x56, xy=((3, 300),) * 4), st=st)
    check((d, st.fb[300 * 512 + 3]), ({(3, 300): 0x56}, 0x56), "8 bits a dot, 512 x 512")
    for dil in (0, 1):
        st = State()
        st.w(FBCR, 8 | dil << 2)
        d = drawn(cmd(9, xy=((0, 0), (0, 0), (511, 511))),
                  cmd(6, 0xC0, RED, xy=((7, 400), (7, 407))), st=st)
        check(sorted(d), [(7, y) for y in range(200, 204)], f"double density, DIL = {dil}")
        d = drawn(cmd(9, xy=((0, 0), (0, 0), (511, 511))),
                  cmd(6, 0xC0, RED, xy=((8, 401), (8, 401))), st=st)
        check((8, 200) in d, bool(dil), f"an odd line with DIL = {dil}")
    group("8 bits a dot (table 4.2) and double density (4.2)")


def erasing():
    def area(tvm, left, right, data=0x8421):
        st = State()
        st.w(TVMR, tvm)
        st.w(EWDR, data)
        st.w(EWLR, left)
        st.w(EWRR, right)
        erase(st)
        d = dots(st)
        xs, ys = [x for x, _ in d], [y for _, y in d]
        check(len(d), (max(xs) - min(xs) + 1) * (max(ys) - min(ys) + 1), "erased area is full")
        return min(xs), min(ys), max(xs), max(ys), d[min(xs), min(ys)]
    check(area(0, 0, 40 << 9 | 223), (0, 0, 319, 223, 0x8421), "320 x 224")
    check(area(0, 2 << 9 | 7, 64 << 9 | 255), (16, 7, 511, 255, 0x8421), "to the right edge")
    check(area(1, 1 << 9 | 3, 44 << 9 | 9), (16, 3, 703, 9, 0x84), "8 bits a dot: 16-dot units")
    check(area(3, 0, 32 << 9 | 500), (0, 0, 511, 500, 0x84), "rotation 8")
    check(area(0, 5 << 9 | 4, 5 << 9 | 9), (40, 4, 40, 4, 0x8421), "X1 = X3: one dot")
    check(area(0, 0, 0x50DF), (0, 0, 319, 223, 0x8421), "the US BIOS's setting")
    group("erase/write (4.4)")


def bios():
    """The language screen's table as the US BIOS 1.01a writes it (doc/SS_GATE6.md)."""
    st = State()
    poke(st, 0x00, *cmd(9, xy=((0, 0), (0, 0), (319, 223))))
    poke(st, 0x20, *cmd(10))
    poke(st, 0x40, *cmd(4, 0xC0, 0xA10E, xy=((48, 40), (96, 40), (96, 56), (48, 56))))
    poke(st, 0x60, 0x8000)
    draw(st)
    check(dots(st), {(x, y): 0xA10E for x in range(48, 97) for y in range(40, 57)}, "the highlight")
    check(rules(st), [], "breaks no rule")
    st.vram[0x45] = 0xC5
    check(rules(st), ["H'00040: colour calculation 5 is prohibited"], "rules() says so")
    check(State(st.pack()).pack(), st.pack(), "a state survives saving")
    group("the US BIOS's command table")


for test in (walk_table, scaling, zoom_points, flips, holes, mesh, end_codes, color_modes,
             calculation, msb_on, clipping, depths, erasing, bios):
    test()
print(f"vdp1_ref: {checks} checks, {fails} failed")
sys.exit(bool(fails))
