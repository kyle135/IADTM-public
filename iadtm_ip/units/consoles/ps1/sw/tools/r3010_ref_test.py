#!/usr/bin/env python3
# Author: Kyle D. Gilsdorf
"""Unit tests for r3010_ref.py: python3 r3010_ref_test.py"""
import random
import struct
import sys
import unittest
from fractions import Fraction

sys.path.insert(0, __import__("os").path.dirname(__file__))
from r3010_ref import R3010, FCR0  # noqa: E402

ADD, SUB, MUL, DIV, ABS, MOV, NEG, CVTWS = 0, 1, 2, 3, 5, 6, 7, 0x24


def f2b(x):
    return struct.unpack("<I", struct.pack("<f", x))[0]


def b2f(b):
    return struct.unpack("<f", struct.pack("<I", b))[0]


def s_op(fn, fd=4, fs=0, ft=2):
    return (0x11 << 26) | (16 << 21) | (ft << 16) | (fs << 11) | (fd << 6) | fn


def w_op(fn, fd=4, fs=0):
    return (0x11 << 26) | (20 << 21) | (fs << 11) | (fd << 6) | fn


class R3010Test(unittest.TestCase):
    def run_op(self, ins, a=0, b=0, fcsr=0, dest=0xDEADBEEF):
        fpa = R3010()
        fpa.fgr[0], fpa.fgr[2], fpa.fgr[4] = a, b, dest
        fpa.fcsr = fcsr
        fpa.cop1(ins)
        return fpa

    def cause(self, fpa):
        return (fpa.fcsr >> 12) & 0x3F

    def test_registers(self):
        fpa = R3010()
        self.assertEqual(fpa.cfc(0), FCR0)
        fpa.ctc(31, 0xFFFFFFFF)
        self.assertEqual(fpa.cfc(31), 0x0083FFFF)
        self.assertTrue(fpa.line())
        fpa.ctc(5, 1)
        self.assertEqual(fpa.cfc(5), 0)

    def test_random_nearest_matches_host(self):
        # Host floats are IEEE double: a double result rounded once to single is the
        # correctly rounded single for +, -, * and / of singles (2p + 2 <= 53).
        rng = random.Random(1)
        for _ in range(4000):
            a = f2b(rng.uniform(-1, 1) * 2.0 ** rng.randint(-60, 60))
            b = f2b(rng.uniform(-1, 1) * 2.0 ** rng.randint(-60, 60))
            if b2f(b) == 0:
                continue
            for fn, op in ((ADD, float.__add__), (SUB, float.__sub__),
                           (MUL, float.__mul__), (DIV, float.__truediv__)):
                fpa = self.run_op(s_op(fn), a, b)
                want = f2b(op(b2f(a), b2f(b)))
                self.assertEqual(fpa.fgr[4], want, (fn, hex(a), hex(b)))
                fa, fb = Fraction(b2f(a)), Fraction(b2f(b))
                exact = {ADD: fa + fb, SUB: fa - fb, MUL: fa * fb, DIV: fa / fb}[fn] \
                    == Fraction(b2f(want))
                self.assertEqual(self.cause(fpa), 0 if exact else 1)
                self.assertEqual(fpa.fcsr & 0x7C, 0 if exact else 4)

    def test_unimplemented(self):
        one, denorm = f2b(1.0), 0x00000001
        for ins, a, b in ((s_op(ADD), one, denorm),                      # denormal operand
                          (s_op(MUL), f2b(2.0 ** -70), f2b(2.0 ** -70)),  # tiny result
                          (s_op(ADD, fs=1), one, one),                    # odd register
                          (s_op(0x04), one, one),                         # SQRT.S: MIPS II
                          ((0x11 << 26) | (17 << 21), one, one),          # D format
                          (s_op(ADD), 0x7FC00000, one),                   # sNaN, V off
                          (s_op(SUB), 0x7F800000, 0x7F800000),            # inf - inf, V off
                          (s_op(CVTWS), f2b(3e9), 0),                     # out of range
                          (s_op(0x38), 0x7FBFFFFF, one)):                 # C.SF, qNaN
            fpa = self.run_op(ins, a, b, fcsr=0x7C)
            self.assertEqual(self.cause(fpa), 0x20, hex(ins))
            self.assertEqual(fpa.fcsr & 0x7C, 0x7C)                     # flags untouched
            self.assertEqual(fpa.fgr[4], 0xDEADBEEF)
            self.assertTrue(fpa.line())

    def test_traps_and_defaults(self):
        one = f2b(1.0)
        fpa = self.run_op(s_op(DIV), one, 0)                             # Z untrapped
        self.assertEqual((fpa.fgr[4], self.cause(fpa), fpa.fcsr & 0x7C), (0x7F800000, 0x08, 0x20))
        self.assertFalse(fpa.line())
        fpa = self.run_op(s_op(DIV), one, 0, fcsr=0x400)                 # Z trapped
        self.assertEqual((fpa.fgr[4], self.cause(fpa), fpa.fcsr & 0x7C), (0xDEADBEEF, 0x08, 0))
        self.assertTrue(fpa.line())
        big = f2b(3e38)
        for rm, want in ((0, 0x7F800000), (1, 0x7F7FFFFF), (2, 0x7F800000), (3, 0x7F7FFFFF)):
            fpa = self.run_op(s_op(MUL), big, big, fcsr=rm)
            self.assertEqual((fpa.fgr[4], self.cause(fpa)), (want, 0x05), rm)
        fpa = self.run_op(s_op(ADD), 0x7FC00000, one, fcsr=0x800)        # sNaN, V on
        self.assertEqual((fpa.fgr[4], self.cause(fpa)), (0xDEADBEEF, 0x10))
        fpa = self.run_op(s_op(ADD), one, 0x7FBFFFFF)                    # qNaN: passes
        self.assertEqual((fpa.fgr[4], self.cause(fpa)), (0x7FBFFFFF, 0))

    def test_unary_and_convert(self):
        fpa = self.run_op(s_op(NEG), f2b(1.5))
        self.assertEqual(fpa.fgr[4], f2b(-1.5))
        fpa = self.run_op(s_op(ABS), f2b(-1.5))
        self.assertEqual(fpa.fgr[4], f2b(1.5))
        fpa = self.run_op(s_op(MOV), 0x00000001, fcsr=0x3F000)          # MOV: no FCSR change
        self.assertEqual((fpa.fgr[4], fpa.fcsr), (1, 0x3F000))
        for rm, x, want in ((0, 2.5, 2), (0, 3.5, 4), (1, -2.7, -2), (2, 2.1, 3), (3, -2.1, -3)):
            fpa = self.run_op(s_op(CVTWS), f2b(x), fcsr=rm)
            self.assertEqual(fpa.fgr[4], want & 0xFFFFFFFF, (rm, x))
            self.assertEqual(self.cause(fpa), 1)
        fpa = self.run_op(w_op(0x20), 16777217)                           # CVT.S.W rounds
        self.assertEqual((fpa.fgr[4], self.cause(fpa)), (f2b(16777216.0), 1))
        for fn in (ABS, NEG):                                             # sNaN operand
            fpa = self.run_op(s_op(fn), 0xFFC00000, fcsr=0x800)           # V on: trap V
            self.assertEqual((fpa.fgr[4], self.cause(fpa)), (0xDEADBEEF, 0x10), fn)
            self.assertTrue(fpa.line())
            fpa = self.run_op(s_op(fn), 0xFFC00000)                       # V off: E
            self.assertEqual((fpa.fgr[4], self.cause(fpa)), (0xDEADBEEF, 0x20), fn)
            fpa = self.run_op(s_op(fn), 0x80000001)                       # denormal: E
            self.assertEqual((fpa.fgr[4], self.cause(fpa)), (0xDEADBEEF, 0x20), fn)
            fpa = self.run_op(s_op(fn), 0xFFBFFFFF, fcsr=0x3F000)         # qNaN: Cause 0
            self.assertEqual(self.cause(fpa), 0, fn)
        fpa = self.run_op(s_op(SUB), 0x00C00000, 0x00800000)              # exact tiny: E
        self.assertEqual((fpa.fgr[4], self.cause(fpa)), (0xDEADBEEF, 0x20))

    def test_compare(self):
        one, two = f2b(1.0), f2b(2.0)
        for cond, a, b, want in ((0x2, one, one, True), (0x4, one, two, True),
                                 (0x4, two, one, False), (0x6, 0x80000000, 0, True),
                                 (0x1, 0x7FBFFFFF, one, True), (0x2, 0x7FBFFFFF, one, False)):
            fpa = self.run_op(s_op(0x30 | cond), a, b)
            self.assertEqual(fpa.condition(), want, (cond, hex(a)))
            self.assertEqual(self.cause(fpa), 0)


def d2b(x):
    return struct.unpack("<Q", struct.pack("<d", x))[0]


def b2d(b):
    return struct.unpack("<d", struct.pack("<Q", b))[0]


def d_op(fn, fd=4, fs=0, ft=2):
    return (0x11 << 26) | (17 << 21) | (ft << 16) | (fs << 11) | (fd << 6) | fn


class R3010DoubleTest(unittest.TestCase):
    def run_op(self, ins, a=0, b=0, fcsr=0, dest=0xDEADBEEF_CAFEF00D):
        fpa = R3010()
        for r, v in ((0, a), (2, b), (4, dest)):
            fpa.fgr[r], fpa.fgr[r + 1] = v & 0xFFFFFFFF, v >> 32
        fpa.fcsr = fcsr
        fpa.cop1(ins)
        return fpa

    @staticmethod
    def pair(fpa, r=4):
        return fpa.fgr[r] | (fpa.fgr[r + 1] << 32)

    def cause(self, fpa):
        return (fpa.fcsr >> 12) & 0x3F

    def test_random_nearest_matches_host(self):
        # Host floats are binary64, correctly rounded to nearest: the reference itself.
        rng = random.Random(2)
        for _ in range(4000):
            a = d2b(rng.uniform(-1, 1) * 2.0 ** rng.randint(-400, 400))
            b = d2b(rng.uniform(-1, 1) * 2.0 ** rng.randint(-400, 400))
            if b2d(b) == 0:
                continue
            for fn, op in ((ADD, float.__add__), (SUB, float.__sub__),
                           (MUL, float.__mul__), (DIV, float.__truediv__)):
                fpa = self.run_op(d_op(fn), a, b)
                want = d2b(op(b2d(a), b2d(b)))
                self.assertEqual(self.pair(fpa), want, (fn, hex(a), hex(b)))
                fa, fb = Fraction(b2d(a)), Fraction(b2d(b))
                exact = {ADD: fa + fb, SUB: fa - fb, MUL: fa * fb, DIV: fa / fb}[fn] \
                    == Fraction(b2d(want))
                self.assertEqual(self.cause(fpa), 0 if exact else 1)

    def test_pairs_and_unary(self):
        fpa = self.run_op(d_op(NEG), d2b(1.5))
        self.assertEqual((fpa.fgr[4], fpa.fgr[5]), (0, 0xBFF80000))      # low word even
        fpa = self.run_op(d_op(ABS), d2b(-2.0))
        self.assertEqual(self.pair(fpa), d2b(2.0))
        fpa = self.run_op(d_op(MOV), 0x00000000_00000001, fcsr=0x3F000)  # MOV.D copies a denormal
        self.assertEqual((self.pair(fpa), fpa.fcsr), (1, 0x3F000))
        fpa = self.run_op(d_op(ADD, fs=1), d2b(1.0), d2b(1.0))           # odd register
        self.assertEqual((self.cause(fpa), self.pair(fpa)), (0x20, 0xDEADBEEF_CAFEF00D))

    def test_unimplemented(self):
        one = d2b(1.0)
        for ins, a, b in ((d_op(ADD), 1, one),                               # denormal
                          (d_op(MUL), d2b(2.0 ** -600), d2b(2.0 ** -600)),   # tiny
                          (d_op(SUB), d2b(2.0 ** -1021), d2b(1.5 * 2.0 ** -1022)),  # exact tiny
                          (d_op(ADD), 0x7FF80000_00000000, one),             # sNaN, V off
                          (d_op(DIV), 0, 0),                                 # 0/0, V off
                          (d_op(0x04), one, one),                            # SQRT.D
                          (d_op(0x20), 0x7FF00000_00000001, 0),              # CVT.S.D of a qNaN
                          (d_op(CVTWS), d2b(2.0 ** 31), 0),                  # CVT.W.D range
                          (d_op(0x20), d2b(2.0 ** -140), 0),                 # CVT.S.D tiny
                          (d_op(0x21), one, 0),                              # CVT.D.D
                          (d_op(0x3C), 0x7FF00000_00000001, one)):           # C.LT.D, qNaN
            fpa = self.run_op(ins, a, b, fcsr=0x7C)
            self.assertEqual(self.cause(fpa), 0x20, hex(ins))
            self.assertEqual(self.pair(fpa), 0xDEADBEEF_CAFEF00D, hex(ins))
            self.assertEqual(fpa.fcsr & 0x7C, 0x7C)

    def test_conversions(self):
        rng = random.Random(3)
        for _ in range(3000):
            x = rng.uniform(-1, 1) * 2.0 ** rng.randint(-120, 120)
            for rm in range(4):
                # CVT.S.D against the host's binary64 -> binary32, made exact with Fraction
                fpa = self.run_op(d_op(0x20), d2b(x), fcsr=rm)
                want = f2b(x) if rm == 0 else R3010Ref.single(Fraction(x), rm)
                self.assertEqual(fpa.fgr[4], want, (x, rm))
            fpa = self.run_op(d_op(CVTWS), d2b(x * 2.0 ** 20))               # CVT.W.D, nearest
            y = x * 2.0 ** 20
            if abs(y) < 2.0 ** 31 - 1:
                self.assertEqual(fpa.fgr[4], round(y) & 0xFFFFFFFF, y)
            w = rng.getrandbits(32)
            fpa = self.run_op((0x11 << 26) | (20 << 21) | (4 << 6) | 0x21, w)   # CVT.D.W
            self.assertEqual(self.pair(fpa), d2b(float(w - ((w & 0x80000000) << 1))))
            s = f2b(rng.uniform(-1, 1) * 2.0 ** rng.randint(-100, 125))   # normal singles
            fpa = R3010()
            fpa.fgr[0] = s
            fpa.cop1(s_op(0x21))                                          # CVT.D.S
            self.assertEqual(self.pair(fpa), d2b(b2f(s)))
        fpa = self.run_op(d_op(0x20), d2b(3.5e38), fcsr=1)                   # CVT.S.D overflow, RZ
        self.assertEqual((fpa.fgr[4], self.cause(fpa)), (0x7F7FFFFF, 0x05))
        fpa = self.run_op(d_op(0x20), 0x7FF80000_00000000, fcsr=0x800)       # sNaN, V on: trap
        self.assertEqual((self.cause(fpa), self.pair(fpa)), (0x10, 0xDEADBEEF_CAFEF00D))

    def test_compare(self):
        one, two = d2b(1.0), d2b(2.0)
        for cond, a, b, want in ((0x2, one, one, True), (0x4, one, two, True),
                                 (0x4, two, one, False), (0x6, 1 << 63, 0, True),
                                 (0x1, 0x7FF00000_00000001, one, True)):
            fpa = self.run_op(d_op(0x30 | cond), a, b)
            self.assertEqual(fpa.condition(), want, (cond, hex(a)))
            self.assertEqual(self.cause(fpa), 0)


class R3010Ref:
    @staticmethod
    def single(exact, rm):
        from r3010_ref import to_float, S
        return to_float(exact, rm, S, 1 if exact < 0 else 0)[0]


if __name__ == "__main__":
    unittest.main()
