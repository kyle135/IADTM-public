#!/usr/bin/env python3
# Author: Kyle D. Gilsdorf
"""R3010 FPA reference model: mips32_1's R3000A mode with FPU_ENABLE = 1.

Source: IDT 79R3081 RISController Hardware User's Manual, Rev 1.2 (1992), whose on-chip
FPA is the R3010's: chapter 3 (registers) and chapter 6, "Floating Point Exceptions"
(Tables 6.7 and 6.9). MAME's mips1 core (src/devices/cpu/mips/mips1.cpp) agrees on FCR0
and the interrupt. Single (S, binary32) and double (D, binary64) precision, and word (W)
sources for the conversions.

Registers
  * 32 FGRs of 32 bits. MFC1, MTC1, LWC1 and SWC1 reach any of them; an operation names
    even registers only (the manual: "odd FPR register numbers are invalid"), and here
    an odd fs, ft or fd is Unimplemented. A double lives in a pair: FGR n (even) holds
    its low word and FGR n+1 its high word (sign, exponent, top of the fraction).
  * FCR0 (CFC1 $0) = 0x00000300: implementation 3, "R3010 compatibility".
  * FCR31: C (23), Cause E V Z O U I (17-12), Enables V Z O U I (11-7), Flags (6-2), RM
    (1-0). Other bits read 0. CTC1 to any other control register does nothing and CFC1
    from one reads 0.

Operations: ADD, SUB, MUL, DIV, ABS, MOV, NEG and C.cond in S and D; CVT.S.D, CVT.S.W,
CVT.D.S, CVT.D.W, CVT.W.S and CVT.W.D. Each but MOV sets Cause afresh:
  * E (alone; Flags, C and the destination unchanged) for an encoding the R3010 lacks
    (every L-format operation, the MIPS II-and-later functs, BC1 with rt other than 0
    or 1, the other COP1 rs values), an odd register, a denormal operand, a signalling
    NaN or an invalid operation (inf - inf, 0 * inf, 0/0, inf/inf, a NaN, infinite or
    out-of-range CVT.W, an unordered signalling compare) while Enable.V is clear, a
    quiet NaN converted between S and D (no result can carry it bit for bit), and a
    result that is tiny before rounding (nonzero, below 2^-126 for S, 2^-1022 for D):
    the FPA never raises U, it leaves underflow to software.
  * Otherwise the IEEE bits it raises: V (only with Enable.V set), Z, O with I, and I. If
    any of them is enabled, the operation traps: Cause holds them, Flags and the
    destination are unchanged. If not, Flags |= Cause and the result is written.
  * A quiet NaN operand (with no signalling one) gives a quiet NaN and no exception: fs
    if it is a NaN, else ft (Table 6.9: "quiet NaN source produces quiet NaN result").
    ABS and NEG change only the sign; MOV copies and touches no FCSR bit.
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


class Fmt:
    """An IEEE 754 binary format: exponent and fraction widths."""

    def __init__(self, name, ew, fw):
        self.name, self.ew, self.fw = name, ew, fw
        self.width = 1 + ew + fw
        self.bias = (1 << (ew - 1)) - 1
        self.emax = (1 << ew) - 1
        self.mask = (1 << self.width) - 1
        self.min_normal = Fraction(1, 2 ** (self.bias - 1))


S = Fmt("S", 8, 23)
D = Fmt("D", 11, 52)
FMT_S, FMT_D, FMT_W = 16, 17, 20


class Unimplemented(Exception):
    """Cause.E: the operation is left to software."""


def classify(bits, f=S):
    """('zero'|'denormal'|'normal'|'inf'|'qnan'|'snan', sign)."""
    sign = bits >> (f.width - 1)
    exp = (bits >> f.fw) & f.emax
    frac = bits & ((1 << f.fw) - 1)
    if exp == 0:
        return ("zero" if frac == 0 else "denormal"), sign
    if exp == f.emax:
        if frac == 0:
            return "inf", sign
        return ("snan" if frac >> (f.fw - 1) else "qnan"), sign      # legacy MIPS NaNs
    return "normal", sign


def value(bits, f=S):
    """Exact value of a zero or normal number."""
    kind, sign = classify(bits, f)
    if kind == "zero":
        return Fraction(0)
    exp = (bits >> f.fw) & f.emax
    mag = Fraction((bits & ((1 << f.fw) - 1)) | (1 << f.fw)) * Fraction(2) ** (exp - f.bias - f.fw)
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


def to_float(exact, rm, f=S, zero_sign=0):
    """Round an exact Fraction to format f: (bits, cause bits). Tiny is Unimplemented."""
    top = f.width - 1
    if exact == 0:
        return zero_sign << top, 0
    negative = exact < 0
    mag = -exact if negative else exact
    if mag < f.min_normal:
        raise Unimplemented("tiny result")
    exp = mag.numerator.bit_length() - mag.denominator.bit_length()
    if Fraction(2) ** exp > mag:
        exp -= 1
    sig, inexact = round_significand(mag / Fraction(2) ** (exp - f.fw), rm, negative)
    if sig == 1 << (f.fw + 1):
        sig >>= 1
        exp += 1
    sign = int(negative) << top
    if exp > f.bias:                                       # overflow (Table 6.7)
        to_inf = rm == 0 or (rm == 2 and not negative) or (rm == 3 and negative)
        largest = ((f.emax - 1) << f.fw) | ((1 << f.fw) - 1)
        return sign | ((f.emax << f.fw) if to_inf else largest), O | I
    return sign | ((exp + f.bias) << f.fw) | (sig & ((1 << f.fw) - 1)), (I if inexact else 0)


def to_single(exact, rm, zero_sign=0):
    return to_float(exact, rm, S, zero_sign)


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

    # Registers ------------------------------------------------------------------------
    def get(self, f, r):
        """FPR r as format f (a word, a single, or a double from the pair r, r+1)."""
        if f is D:
            return self.fgr[r] | (self.fgr[r + 1] << 32)
        return self.fgr[r]

    def put(self, f, r, bits):
        self.fgr[r] = bits & M32
        if f is D:
            self.fgr[r + 1] = (bits >> 32) & M32

    # Operations -----------------------------------------------------------------------
    def cop1(self, ins):
        """An S-, D- or W-format COP1 operation (or any other rs value: E)."""
        fmt = (ins >> 21) & 0x1F
        ft, fs, fd = (ins >> 16) & 31, (ins >> 11) & 31, (ins >> 6) & 31
        fn = ins & 0x3F
        f = {FMT_S: S, FMT_D: D}.get(fmt)
        try:
            if f and fn == 6:                               # MOV.fmt: no FCSR change
                self.even(fs, fd)
                self.put(f, fd, self.get(f, fs))
                return
            if f and fn in (0, 1, 2, 3):
                self.even(fs, ft, fd)
                self.finish(f, fd, *self.arith(f, fn, self.get(f, fs), self.get(f, ft)))
            elif f and fn in (5, 7):                        # ABS.fmt, NEG.fmt
                self.even(fs, fd)
                bits = self.get(f, fs)
                kind, _ = classify(bits, f)
                self.check_operand(kind)
                try:
                    if kind == "snan":
                        self.invalid()
                    self.quiet(kind)
                except _Trap as trap:
                    self.set_cause(trap.cause)             # V enabled: trap, fd unchanged
                    return
                top = 1 << (f.width - 1)
                bits = bits & (top - 1) if fn == 5 else bits ^ top
                self.finish(f, fd, bits, 0)
            elif f and fn == 0x24:                          # CVT.W.fmt
                self.even(fs, fd)
                self.finish(S, fd, *self.cvt_w(f, self.get(f, fs)))
            elif f and fn >= 0x30:                          # C.cond.fmt
                self.even(fs, ft)
                self.compare(f, fn & 0xF, self.get(f, fs), self.get(f, ft))
            elif f is D and fn == 0x20 or f is S and fn == 0x21:   # CVT.S.D, CVT.D.S
                self.even(fs, fd)
                to = S if f is D else D
                self.finish(to, fd, *self.cvt_ff(f, to, self.get(f, fs)))
            elif fmt == FMT_W and fn in (0x20, 0x21):       # CVT.S.W, CVT.D.W
                self.even(fs, fd)
                to = S if fn == 0x20 else D
                word = self.fgr[fs]
                self.finish(to, fd, *to_float(Fraction(word - ((word & 0x80000000) << 1)),
                                              self.fcsr & 3, to))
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

    def quiet(self, *kinds):
        """A quiet NaN operand, where the operation is not invalid: no exception here."""

    def invalid(self):
        """V: a trap when enabled, else Unimplemented."""
        if not self.fcsr & (V << 7):
            raise Unimplemented("invalid operation, trap disabled")
        raise _Trap(V)

    def finish(self, f, fd, bits, cause):
        if cause & (self.fcsr >> 7) & 0x1F:
            self.set_cause(cause)                           # trap: nothing else changes
            return
        self.set_cause(cause)
        self.fcsr |= cause << 2
        self.put(f, fd, bits)

    def arith(self, f, fn, a, b):
        ka, sa = classify(a, f)
        kb, sb = classify(b, f)
        self.check_operand(ka)
        self.check_operand(kb)
        top = f.width - 1
        inf = f.emax << f.fw
        try:
            if "snan" in (ka, kb):
                self.invalid()
            self.quiet(ka, kb)
            if ka == "qnan":
                return a, 0
            if kb == "qnan":
                return b, 0
            rm = self.fcsr & 3
            if fn in (0, 1):                                # ADD, SUB
                if fn == 1:
                    sb ^= 1
                if ka == "inf" or kb == "inf":
                    if ka == "inf" and kb == "inf" and sa != sb:
                        self.invalid()
                    return ((sa if ka == "inf" else sb) << top) | inf, 0
                x, y = value(a, f), (-value(b, f) if fn == 1 else value(b, f))
                exact = x + y
                if exact == 0:
                    if ka == "zero" and kb == "zero" and sa == sb:
                        zsign = sa
                    else:
                        zsign = 1 if rm == 3 else 0
                    return to_float(exact, rm, f, zsign)
                return to_float(exact, rm, f)
            sign = sa ^ sb
            if fn == 2:                                     # MUL
                if "inf" in (ka, kb):
                    if "zero" in (ka, kb):
                        self.invalid()
                    return (sign << top) | inf, 0
                return to_float(value(a, f) * value(b, f), rm, f, sign)
            # DIV
            if ka == "inf" and kb == "inf" or ka == "zero" and kb == "zero":
                self.invalid()
            if ka == "inf":
                return (sign << top) | inf, 0
            if kb == "inf":
                return sign << top, 0
            if kb == "zero":
                return (sign << top) | inf, Z
            return to_float(value(a, f) / value(b, f), rm, f, sign)
        except _Trap as trap:
            return 0, trap.cause

    def cvt_w(self, f, a):
        kind, _ = classify(a, f)
        self.check_operand(kind)
        try:
            if kind in ("snan", "qnan", "inf"):
                self.invalid()
            x = value(a, f)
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

    def cvt_ff(self, f, to, a):
        """CVT.S.D or CVT.D.S."""
        kind, sign = classify(a, f)
        self.check_operand(kind)
        try:
            if kind == "snan":
                self.invalid()
        except _Trap as trap:
            return 0, trap.cause
        if kind == "qnan":
            raise Unimplemented("quiet NaN converted between formats")
        if kind == "inf":
            return (sign << (to.width - 1)) | (to.emax << to.fw), 0
        return to_float(value(a, f), self.fcsr & 3, to, sign)

    def compare(self, f, cond, a, b):
        ka, _ = classify(a, f)
        kb, _ = classify(b, f)
        self.check_operand(ka)
        self.check_operand(kb)
        unordered = ka in ("qnan", "snan") or kb in ("qnan", "snan")
        try:
            if "snan" in (ka, kb) or (unordered and cond & 8):
                self.invalid()
            self.quiet(ka, kb)
        except _Trap as trap:
            self.set_cause(trap.cause)                     # V enabled: trap, C unchanged
            return
        if unordered:
            result = bool(cond & 1)
        else:
            x = _ordered(a, f)
            y = _ordered(b, f)
            result = bool((cond & 4 and x < y) or (cond & 2 and x == y))
        self.set_cause(0)
        self.fcsr = (self.fcsr | C_BIT) if result else (self.fcsr & ~C_BIT)


class _Trap(Exception):
    def __init__(self, cause):
        super().__init__(cause)
        self.cause = cause


def _ordered(bits, f=S):
    """A comparable key for a zero, normal or infinite number (+0 == -0)."""
    kind, sign = classify(bits, f)
    if kind == "inf":
        return Fraction(-(2 ** 2000)) if sign else Fraction(2 ** 2000)
    return value(bits, f)


class R2010(R3010):
    """The R2010 of the SGI 4D/70: FCR0 = 0x200, quiet NaNs, MOV and the last-result latch.

    A quiet NaN operand is Unimplemented, unless the operation is invalid (CVT.W, a
    signalling compare, a signalling NaN beside it) and Enable.V is set: then V traps.
    MOV clears Cause and copies any value. Documents lean this way without settling it
    (computer/sgi_iris_4d70/doc/prom_analysis.md, "Where Core and Model Differed").

    It remembers the register pair and format of its latest arithmetic or conversion
    result, even one that trapped, with the value the pair then held. CVT.S.D or CVT.D.S
    that reads that pair, still holding that value, in the other format is Unimplemented.
    MOV, ABS, NEG, a compare that traps and an encoding the FPA lacks leave the latch; a
    compare that completes clears it. Inferred from the 4D/70 PROM's FPU test
    (computer/sgi_iris_4d70/doc/prom_analysis.md), not from a data sheet.
    """

    def __init__(self):
        super().__init__()
        self.last = None

    def cfc(self, rd):
        return 0x200 if rd == 0 else super().cfc(rd)

    def quiet(self, *kinds):
        if "qnan" in kinds:
            raise Unimplemented("quiet NaN operand")

    def pair(self, r):
        return self.fgr[r], self.fgr[r + 1]

    def cop1(self, ins):
        fmt, fn = (ins >> 21) & 0x1F, ins & 0x3F
        ft, fs, fd = (ins >> 16) & 31, (ins >> 11) & 31, (ins >> 6) & 31
        f = {FMT_S: S, FMT_D: D}.get(fmt)
        if f and fn == 6:
            super().cop1(ins)
            if not (fs | fd) & 1:
                self.set_cause(0)
            return
        if f and fn >= 0x30:
            super().cop1(ins)
            if not (fs | ft) & 1 and not self.fcsr & 0x3F000:
                self.last = None
            return
        to = f if f and fn < 4 else {0x20: S, 0x21: D, 0x24: None}.get(fn, False)
        known = (f and fn < 4) or (f and fn == 0x24) or \
            (fmt, fn) in ((FMT_D, 0x20), (FMT_S, 0x21), (FMT_W, 0x20), (FMT_W, 0x21))
        if not known or (fs | fd | (ft if fn < 4 else 0)) & 1:
            super().cop1(ins)
            return
        if f and fn in (0x20, 0x21) and self.last and self.last[0] is to \
                and self.last[1:] == (fs, self.pair(fs)):
            self.unimplemented()
        else:
            super().cop1(ins)
        self.last = (to, fd, self.pair(fd))
