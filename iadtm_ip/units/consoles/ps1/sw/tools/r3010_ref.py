#!/usr/bin/env python3
"""R3010 FPA reference model (single precision): mips32_1's R3000A mode with FPU_ENABLE = 1.

Source: IDT 79R3081 RISController Hardware User's Manual, Rev 1.2 (1992), whose on-chip
FPA is the R3010's: chapter 3 (registers) and chapter 6, "Floating Point Exceptions"
(Tables 6.7 and 6.9). MAME's mips1 core (src/devices/cpu/mips/mips1.cpp) agrees on FCR0
and the interrupt. Double precision is not built (core map, section 3.6): a D-format
operation is Unimplemented, which an R3010 system's software emulator handles.

Registers
  * 32 FGRs of 32 bits. MFC1, MTC1, LWC1 and SWC1 reach any of them; an S- or W-format
    operation names even registers only (the manual: "odd FPR register numbers are
    invalid"), and here an odd fs, ft or fd is Unimplemented.
  * FCR0 (CFC1 $0) = 0x00000300: implementation 3, "R3010 compatibility".
  * FCR31: C (23), Cause E V Z O U I (17-12), Enables V Z O U I (11-7), Flags (6-2), RM
    (1-0). Other bits read 0. CTC1 to any other control register does nothing and CFC1
    from one reads 0.

Each S/W operation but MOV.S sets Cause afresh:
  * E (alone; Flags, C and the destination unchanged) for an encoding the R3010 lacks
    (every D- and L-format operation, the MIPS II-and-later functs, BC1 with rt other
    than 0 or 1, the other COP1 rs values), an odd register, a denormal operand, a
    signalling NaN or an invalid operation (inf - inf, 0 * inf, 0/0, inf/inf, a NaN,
    infinite or out-of-range CVT.W.S, an unordered signalling compare) while
    Enable.V is clear, and a result that is tiny before rounding (|exact| < 2^-126,
    nonzero): the FPA never raises U, it leaves underflow to software.
  * Otherwise the IEEE bits it raises: V (only with Enable.V set), Z, O with I, and I. If
    any of them is enabled, the operation traps: Cause holds them, Flags and the
    destination are unchanged. If not, Flags |= Cause and the result is written.
  * A quiet NaN operand (with no signalling one) gives a quiet NaN and no exception: fs
    if it is a NaN, else ft (Table 6.9: "quiet NaN source produces quiet NaN result").
    ABS.S and NEG.S change only the sign; MOV.S copies and touches no FCSR bit.
  * The FPA's interrupt (line()) is E or any Cause bit with its Enable set, a level
    that holds until CTC1 clears it. It drives Cause.IP5 (interrupt input 3, the R3081
    default and MAME's). An operation that raises it traps at that instruction when SR
    lets IP5 in; otherwise the interrupt is pending like any other.
"""

from fractions import Fraction

M32 = 0xFFFFFFFF
FCR0 = 0x00000300
FCSR_MASK = 0x0083FFFF
C_BIT = 1 << 23
E_CAUSE = 0x20                          # Cause bits, as a 6-bit field: E V Z O U I
V, Z, O, U, I = 0x10, 0x08, 0x04, 0x02, 0x01
MIN_NORMAL = Fraction(1, 2 ** 126)
OVERFLOW = Fraction(2 ** 128)


class Unimplemented(Exception):
    """Cause.E: the operation is left to software."""


def classify(bits):
    """('zero'|'denormal'|'normal'|'inf'|'qnan'|'snan', sign)."""
    sign = bits >> 31
    exp = (bits >> 23) & 0xFF
    frac = bits & 0x7FFFFF
    if exp == 0:
        return ("zero" if frac == 0 else "denormal"), sign
    if exp == 0xFF:
        if frac == 0:
            return "inf", sign
        return ("snan" if frac & 0x400000 else "qnan"), sign      # legacy MIPS NaNs
    return "normal", sign


def value(bits):
    """Exact value of a zero or normal single."""
    kind, sign = classify(bits)
    if kind == "zero":
        return Fraction(0)
    exp = (bits >> 23) & 0xFF
    mag = Fraction((bits & 0x7FFFFF) | 0x800000) * Fraction(2) ** (exp - 150)
    return -mag if sign else mag


def round_significand(mag, rm, negative):
    """Round mag (> 0, a Fraction) to an integer per RM; returns (integer, inexact)."""
    floor = mag.numerator // mag.denominator
    rest = mag - floor
    if rest == 0:
        return floor, False
    if rm == 0:                                            # nearest, ties to even
        up = rest > Fraction(1, 2) or (rest == Fraction(1, 2) and floor & 1)
    elif rm == 1:                                          # toward zero
        up = False
    elif rm == 2:                                          # toward +inf
        up = not negative
    else:                                                  # toward -inf
        up = negative
    return floor + (1 if up else 0), True


def to_single(exact, rm, zero_sign=0):
    """Round an exact Fraction to a single: (bits, cause bits). Tiny is Unimplemented."""
    if exact == 0:
        return zero_sign << 31, 0
    negative = exact < 0
    mag = -exact if negative else exact
    if mag < MIN_NORMAL:
        raise Unimplemented("tiny result")
    exp = mag.numerator.bit_length() - mag.denominator.bit_length()
    if Fraction(2) ** exp > mag:
        exp -= 1
    sig, inexact = round_significand(mag / Fraction(2) ** (exp - 23), rm, negative)
    if sig == 1 << 24:
        sig >>= 1
        exp += 1
    sign = int(negative) << 31
    if exp > 127:                                          # overflow (Table 6.7)
        to_inf = rm == 0 or (rm == 2 and not negative) or (rm == 3 and negative)
        return sign | (0x7F800000 if to_inf else 0x7F7FFFFF), O | I
    return sign | ((exp + 127) << 23) | (sig & 0x7FFFFF), (I if inexact else 0)


class R3010:
    """The FPA's registers and operations. Raises nothing: outcomes land in FCSR."""

    def __init__(self):
        self.fgr = [0] * 32
        self.fcsr = 0

    # Control --------------------------------------------------------------------------
    def line(self):
        cause = (self.fcsr >> 12) & 0x3F
        enables = (self.fcsr >> 7) & 0x1F
        return bool(cause & E_CAUSE) or bool(cause & enables)

    def cfc(self, rd):
        return FCR0 if rd == 0 else self.fcsr if rd == 31 else 0

    def ctc(self, rd, data):
        if rd == 31:
            self.fcsr = data & FCSR_MASK

    def condition(self):
        return bool(self.fcsr & C_BIT)

    def set_cause(self, cause):
        self.fcsr = (self.fcsr & ~(0x3F << 12)) | (cause << 12)

    def unimplemented(self):
        self.set_cause(E_CAUSE)

    # Operations -----------------------------------------------------------------------
    def cop1(self, ins):
        """An S- or W-format COP1 operation (or any other rs value: E)."""
        fmt = (ins >> 21) & 0x1F
        ft, fs, fd = (ins >> 16) & 31, (ins >> 11) & 31, (ins >> 6) & 31
        fn = ins & 0x3F
        try:
            if fmt == 16 and fn == 6:                       # MOV.S: no FCSR change
                self.even(fs, fd)
                self.fgr[fd] = self.fgr[fs]
                return
            if fmt == 16 and fn in (0, 1, 2, 3):
                self.even(fs, ft, fd)
                self.finish(fd, *self.arith(fn, self.fgr[fs], self.fgr[ft]))
            elif fmt == 16 and fn in (5, 7):                # ABS.S, NEG.S
                self.even(fs, fd)
                bits = self.fgr[fs]
                kind, _ = classify(bits)
                self.check_operand(kind)
                try:
                    if kind == "snan":
                        self.invalid()
                except _Trap as trap:
                    self.set_cause(trap.cause)             # V enabled: trap, fd unchanged
                    return
                bits = bits & 0x7FFFFFFF if fn == 5 else bits ^ 0x80000000
                self.finish(fd, bits, 0)
            elif fmt == 16 and fn == 0x24:                  # CVT.W.S
                self.even(fs, fd)
                self.finish(fd, *self.cvt_w_s(self.fgr[fs]))
            elif fmt == 16 and fn >= 0x30:                  # C.cond.S
                self.even(fs, ft)
                self.compare(fn & 0xF, self.fgr[fs], self.fgr[ft])
            elif fmt == 20 and fn == 0x20:                  # CVT.S.W
                self.even(fs, fd)
                word = self.fgr[fs]
                self.finish(fd, *to_single(Fraction(word - ((word & 0x80000000) << 1)),
                                           self.fcsr & 3))
            else:
                raise Unimplemented(f"encoding {ins:08x}")
        except Unimplemented:
            self.unimplemented()

    @staticmethod
    def even(*regs):
        if any(r & 1 for r in regs):
            raise Unimplemented("odd register")

    @staticmethod
    def check_operand(kind):
        if kind == "denormal":
            raise Unimplemented("denormal operand")

    def invalid(self):
        """V: a trap when enabled, else Unimplemented."""
        if not self.fcsr & (V << 7):
            raise Unimplemented("invalid operation, trap disabled")
        raise _Trap(V)

    def finish(self, fd, bits, cause):
        if cause & (self.fcsr >> 7) & 0x1F:
            self.set_cause(cause)                           # trap: nothing else changes
            return
        self.set_cause(cause)
        self.fcsr |= cause << 2
        self.fgr[fd] = bits & M32

    def arith(self, fn, a, b):
        ka, sa = classify(a)
        kb, sb = classify(b)
        self.check_operand(ka)
        self.check_operand(kb)
        try:
            if "snan" in (ka, kb):
                self.invalid()
            if ka == "qnan":
                return a, 0
            if kb == "qnan":
                return b, 0
            rm = self.fcsr & 3
            if fn in (0, 1):                                # ADD.S, SUB.S
                if fn == 1:
                    sb ^= 1
                if ka == "inf" or kb == "inf":
                    if ka == "inf" and kb == "inf" and sa != sb:
                        self.invalid()
                    return ((sa if ka == "inf" else sb) << 31) | 0x7F800000, 0
                x, y = value(a), (-value(b) if fn == 1 else value(b))
                exact = x + y
                if exact == 0:
                    if ka == "zero" and kb == "zero" and sa == sb:
                        zsign = sa
                    else:
                        zsign = 1 if rm == 3 else 0
                    return to_single(exact, rm, zsign)
                return to_single(exact, rm)
            sign = sa ^ sb
            if fn == 2:                                     # MUL.S
                if "inf" in (ka, kb):
                    if "zero" in (ka, kb):
                        self.invalid()
                    return (sign << 31) | 0x7F800000, 0
                return to_single(value(a) * value(b), rm, sign)
            # DIV.S
            if ka == "inf" and kb == "inf" or ka == "zero" and kb == "zero":
                self.invalid()
            if ka == "inf":
                return (sign << 31) | 0x7F800000, 0
            if kb == "inf":
                return sign << 31, 0
            if kb == "zero":
                return (sign << 31) | 0x7F800000, Z
            return to_single(value(a) / value(b), rm, sign)
        except _Trap as trap:
            return 0, trap.cause

    def cvt_w_s(self, a):
        kind, _ = classify(a)
        self.check_operand(kind)
        try:
            if kind in ("snan", "qnan", "inf"):
                self.invalid()
            x = value(a)
            if x == 0:
                return 0, 0
            neg = x < 0
            whole, inexact = round_significand(-x if neg else x, self.fcsr & 3, neg)
            result = -whole if neg else whole
            if not -(1 << 31) <= result < (1 << 31):
                self.invalid()
            return result & M32, (I if inexact else 0)
        except _Trap as trap:
            return 0, trap.cause

    def compare(self, cond, a, b):
        ka, _ = classify(a)
        kb, _ = classify(b)
        self.check_operand(ka)
        self.check_operand(kb)
        unordered = ka in ("qnan", "snan") or kb in ("qnan", "snan")
        try:
            if "snan" in (ka, kb) or (unordered and cond & 8):
                self.invalid()
        except _Trap as trap:
            self.set_cause(trap.cause)                     # V enabled: trap, C unchanged
            return
        if unordered:
            result = bool(cond & 1)
        else:
            x = _ordered(a)
            y = _ordered(b)
            result = bool((cond & 4 and x < y) or (cond & 2 and x == y))
        self.set_cause(0)
        self.fcsr = (self.fcsr | C_BIT) if result else (self.fcsr & ~C_BIT)


class _Trap(Exception):
    def __init__(self, cause):
        super().__init__(cause)
        self.cause = cause


def _ordered(bits):
    """A comparable key for a zero, normal or infinite single (+0 == -0)."""
    kind, sign = classify(bits)
    if kind == "inf":
        return Fraction(-(2 ** 200)) if sign else Fraction(2 ** 200)
    return value(bits)
