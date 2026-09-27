#!/usr/bin/env python3
"""Where the MCL68 ABCD/SBCD/NBCD errata come from (see errata.txt).

MCL68's BCD tests loop over every pair of bytes from $99 down to $00, most of them
not valid BCD, and check cumulative carries and sums. This models those loops with
two implementations of the (undefined) invalid-BCD arithmetic:
  - EASy68K v5.16.1 (Sim68K CODE5.CPP), which MCL68 was developed on: it must
    reproduce every constant MCL68 checks;
  - the Musashi 68000 core, which hdl/mot_68000_bcd.sv follows (checked exhaustively
    by hvl/mot_68000_bcd_tb.sv): its values are the errata.
Run it to see both; it exits non-zero if the EASy68K model disagrees with MCL68.
"""

M = 0xFFFFFFFF


def easy68k_abcd(s, d, x):
    r, c = x + (s & 0xF) + (d & 0xF), 0
    if r > 9:
        r, c = r - 10, 1
    t = ((s >> 4) & 0xF) + ((d >> 4) & 0xF) + c
    c = 0
    if t > 9:
        t, c = t - 10, 1
    return (r + (t << 4)) & 0xFF, c


def easy68k_sbcd(s, d, x):
    r, b = (d & 0xF) - (s & 0xF) - x, 0
    if r < 0:
        r, b = r + 10, 1
    t = ((d >> 4) & 0xF) - ((s >> 4) & 0xF) - b
    b = 0
    if t < 0:
        t, b = t + 10, 1
    return (r + (t << 4)) & 0xFF, b


def easy68k_nbcd(d, x):
    r = 10 - (d & 0xF) - x
    b = 1 if r < 10 else 0
    r = r if b else 0
    t = 10 - ((d >> 4) & 0xF) - b
    b = 1 if t < 10 else 0
    t = t if b else 0
    return (r + (t << 4)) & 0xFF, b


def musashi_abcd(s, d, x):
    r = (s & 0xF) + (d & 0xF) + x
    if r > 9:
        r += 6
    r += (s & 0xF0) + (d & 0xF0)
    c = int(r > 0x99)
    return (r - 0xA0 if c else r) & 0xFF, c


def musashi_sbcd(s, d, x):
    r = ((d & 0xF) - (s & 0xF) - x) & M
    if r > 9:
        r = (r - 6) & M
    r = (r + (d & 0xF0) - (s & 0xF0)) & M
    c = int(r > 0x99)
    return ((r + 0xA0) & M if c else r) & 0xFF, c


def musashi_nbcd(d, x):
    r = (0x9A - d - x) & 0xFF
    if r == 0x9A:
        return 0, 0
    if (r & 0x0F) == 0xA:
        r = ((r & 0xF0) + 0x10) & 0xFF
    return r, 1


def pair_loop(op, x_in):
    """ABCD/SBCD loop: Dy,Dx with X = x_in, then -(Ay),-(Ax) with X = 0 (the ADD.Ls
    in between clear it). Returns (D4 carries, D5 register sum, D3 memory byte sum)."""
    d3 = d4 = d5 = 0
    for d7 in range(0x99, -1, -1):
        for d6 in range(0x99, -1, -1):
            r, c = op(d7, d6, x_in)
            d4, d5 = d4 + c, (d5 + r) & M
            r, c = op(d7, d6, 0)
            d4, d3 = d4 + c, (d3 + r) & 0xFF
    return d4, d5, d3


def nbcd_loop(op, memory):
    """NBCD loop: returns (D3 zero results, D4 carries, D5 sum). In the memory form a
    MOVE.B reads the result back before the flags are tested, clearing C."""
    d3 = d4 = d5 = 0
    for d7 in range(0x99, -1, -1):
        r, c = op(d7, 0)
        d3, d4, d5 = d3 + (r == 0), d4 + (0 if memory else c), (d5 + r) & M
    return d3, d4, d5


MCL68 = {  # what MC68000_test_all_opcodes.X68 checks
    "ABCD, X clear": (0x5AFC, 0x1C9A34, 0x34), "ABCD, X set": (0x5B60, 0x1CCFC8, 0x34),
    "SBCD, X clear": (0x5C0A, 0x1C459E, 0x9E), "SBCD, X set": (0x5CA4, 0x1C5C66, 0x9E),
    "NBCD Dn": (0x1, 0x99, 0x2E3B), "NBCD memory": (0x1, 0x0, 0x2E3B),
}


def results(abcd, sbcd, nbcd):
    return {"ABCD, X clear": pair_loop(abcd, 0), "ABCD, X set": pair_loop(abcd, 1),
            "SBCD, X clear": pair_loop(sbcd, 0), "SBCD, X set": pair_loop(sbcd, 1),
            "NBCD Dn": nbcd_loop(nbcd, False), "NBCD memory": nbcd_loop(nbcd, True)}


def main() -> int:
    easy = results(easy68k_abcd, easy68k_sbcd, easy68k_nbcd)
    musashi = results(musashi_abcd, musashi_sbcd, musashi_nbcd)
    ok = True
    for test, expected in MCL68.items():
        match = easy[test] == expected
        ok &= match
        print(f"{test:14s}  MCL68 {' '.join(f'{v:X}' for v in expected):20s}"
              f"  EASy68K {'matches' if match else 'DIFFERS'}"
              f"  Musashi {' '.join(f'{v:X}' for v in musashi[test])}")
    return 0 if ok else 1


if __name__ == "__main__":
    raise SystemExit(main())
