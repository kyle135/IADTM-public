#!/usr/bin/env python3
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


if __name__ == "__main__":
    unittest.main()
