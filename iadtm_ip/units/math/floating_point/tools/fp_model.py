# Author: Kyle D. Gilsdorf
"""Bit-exact model of floating_point add/sub, multiply and divide (BUG-066),
checked against an exact rational reference (all four rounding modes) and numpy float32.

The model mirrors the RTL step by step with integer operations: every unit produces a
sign, a biased exponent with unlimited range, a 27-bit significand whose leading 1 is at
bit 26 (24 bits, guard, round) and a sticky bit; fp_round() is the shared rounding stage.

Rounding modes are MIPS FCSR.RM: 0 nearest-even, 1 toward zero, 2 toward +inf, 3 toward -inf.
Flags: overflow  = the result rounded with unbounded exponent is >= 2^128
       underflow = tiny before rounding (|exact| < 2^-126, nonzero) and inexact
       inexact   = the delivered result differs from the exact one (includes overflow)
       invalid   = a signalling NaN operand, inf-inf, 0*inf, 0/0, inf/inf
       div_by_zero = finite nonzero / 0
NaNs are legacy MIPS (FIR.Has2008 = 0): fraction bit 22 set marks a signalling NaN. A
signalling NaN operand or an invalid operation gives the default NaN 0x7FBFFFFF; a quiet NaN
operand passes through unchanged (a's first, b as given). numpy (IEEE 754-2008 NaNs) is
compared only where no operand is a NaN; it is needed only for that check.
"""
from fractions import Fraction
import random, struct, sys

DNAN = 0x7FBFFFFF                               # legacy MIPS default NaN

def is_nan(x): return ((x >> 23) & 0xFF) == 255 and (x & 0x7FFFFF) != 0
def is_snan(x): return is_nan(x) and (x >> 22) & 1 == 1

def nan_rule(a, b, op_invalid):
    """The result tuple when it is a NaN, else None. op_invalid: inf-inf and the like,
    for operands that are not NaNs."""
    if is_snan(a) or is_snan(b): return DNAN, 0, 0, 1, 0, 0
    if is_nan(a): return a, 0, 0, 0, 0, 0
    if is_nan(b): return b, 0, 0, 0, 0, 0
    if op_invalid: return DNAN, 0, 0, 1, 0, 0
    return None
MASK27 = (1 << 27) - 1

def fields(x):
    return x >> 31, (x >> 23) & 0xFF, x & 0x7FFFFF

def clz(v, width):
    n = 0
    for i in range(width - 1, -1, -1):
        if v >> i & 1: return n
        n += 1
    return width

# ---------------------------------------------------------------------------------------
# Shared rounding stage (fp_round in each RTL unit)
# ---------------------------------------------------------------------------------------
def fp_round(sign, e, mant, sticky, rm):
    """mant: 27 bits, leading 1 at bit 26 (or mant == 0 for an exact zero handled by caller).
    e: biased exponent of the leading bit (any integer). Returns (bits, overflow, underflow)."""
    tiny = e < 1
    if e < 1:                                   # denormal: shift right by 1 - e
        sh = 1 - e
        if sh >= 27:
            sticky = sticky | (mant != 0); mant = 0
        else:
            sticky = sticky | ((mant & ((1 << sh) - 1)) != 0); mant >>= sh
        exp_field = 0
    else:
        exp_field = e
    frac24 = mant >> 3                          # 24 bits incl. the (possibly 0) leading bit
    g = (mant >> 2) & 1
    rs = ((mant >> 1) & 1) | (mant & 1) | sticky
    inexact = g | rs
    lsb = frac24 & 1
    if rm == 0:   inc = g & (rs | lsb)
    elif rm == 1: inc = 0
    elif rm == 2: inc = (not sign) & inexact
    else:         inc = sign & inexact
    # {exp_field, frac23} + inc: a carry out of the fraction bumps the exponent, and a
    # denormal that rounds up to 2^-126 becomes exponent 1 on its own
    packed = (min(exp_field, 255) << 23) + (frac24 & 0x7FFFFF) + inc
    overflow = packed >= (255 << 23)
    if overflow:
        # RN: inf; RZ: max finite; RP: +inf / -max; RM: -inf / +max
        to_inf = (rm == 0) or (rm == 2 and not sign) or (rm == 3 and sign)
        packed = (255 << 23) if to_inf else ((254 << 23) | 0x7FFFFF)
    underflow = bool(tiny and inexact)
    return (sign << 31) | packed, bool(overflow), underflow, bool(inexact or overflow)

def zero_sign_exact(sa, sb, rm):
    """Sign of an exact zero sum of opposite-signed (or zero) operands."""
    if sa == sb: return sa
    return 1 if rm == 3 else 0

# ---------------------------------------------------------------------------------------
# Units
# ---------------------------------------------------------------------------------------
def unpack(x):
    s, e, f = fields(x)
    nan = e == 255 and f != 0; inf = e == 255 and f == 0; zero = e == 0 and f == 0
    sig = ((1 << 23) | f) if e != 0 else f      # denormal: no implicit 1
    ee = e if e != 0 else 1                     # denormal: effective exponent 1
    return s, ee, sig, nan, inf, zero

def fp_addsub(a, b, sub, rm):
    sa, ea, siga, nana, infa, zeroa = unpack(a)
    sb, eb, sigb, nanb, infb, zerob = unpack(b)
    sb ^= sub
    n = nan_rule(a, b, infa and infb and sa != sb)
    if n: return n
    if infa or infb: return ((sa if infa else sb) << 31) | (255 << 23), 0, 0, 0, 0, 0
    if zeroa and zerob: return zero_sign_exact(sa, sb, rm) << 31, 0, 0, 0, 0, 0
    # order by magnitude: compare {exponent, fraction} of the encodings
    if (a & 0x7FFFFFFF) >= (b & 0x7FFFFFFF):
        sl, el, sigl, ss, es, sigs = sa, ea, siga, sb, eb, sigb
    else:
        sl, el, sigl, ss, es, sigs = sb, eb, sigb, sa, ea, siga
    d = el - es
    big = sigl << 3                             # 27 bits: 24 + guard, round, sticky
    small_full = sigs << 3
    if d >= 27:
        small = 0; st = small_full != 0
    else:
        small = small_full >> d; st = (small_full & ((1 << d) - 1)) != 0
    small |= int(st)                            # sticky into bit 0
    eff_sub = sl != ss
    s = big - small if eff_sub else big + small  # 28 bits
    if s == 0:
        return zero_sign_exact(sl, ss, rm) << 31, 0, 0, 0, 0, 0
    if s >> 27:                                 # carry: shift right 1, keep sticky
        mant = (s >> 1) | (s & 1); e = el + 1
    else:
        lz = clz(s, 27)                         # leading 1 to bit 26
        mant = (s << lz) & MASK27; e = el - lz
    r, ov, un, nx = fp_round(sl, e, mant, 0, rm)
    return r, int(ov), int(un), 0, 0, int(nx)

def fp_mul(a, b, rm):
    sa, ea, siga, nana, infa, zeroa = unpack(a)
    sb, eb, sigb, nanb, infb, zerob = unpack(b)
    sr = sa ^ sb
    n = nan_rule(a, b, (infa and zerob) or (zeroa and infb))
    if n: return n
    if infa or infb: return (sr << 31) | (255 << 23), 0, 0, 0, 0, 0
    if zeroa or zerob: return sr << 31, 0, 0, 0, 0, 0
    p = siga * sigb                             # 48 bits
    lz = clz(p, 48)
    pn = (p << lz) & ((1 << 48) - 1)            # leading 1 at bit 47
    mant = pn >> 21; st = (pn & ((1 << 21) - 1)) != 0
    e = ea + eb - 127 + 1 - lz
    r, ov, un, nx = fp_round(sr, e, mant, int(st), rm)
    return r, int(ov), int(un), 0, 0, int(nx)

def fp_div(a, b, rm):
    sa, ea, siga, nana, infa, zeroa = unpack(a)
    sb, eb, sigb, nanb, infb, zerob = unpack(b)
    sr = sa ^ sb
    n = nan_rule(a, b, (infa and infb) or (zeroa and zerob))
    if n: return n
    if infa: return (sr << 31) | (255 << 23), 0, 0, 0, 0, 0
    if infb: return sr << 31, 0, 0, 0, 0, 0
    if zerob: return (sr << 31) | (255 << 23), 0, 0, 0, 1, 0
    if zeroa: return sr << 31, 0, 0, 0, 0, 0
    la = clz(siga, 24); lb = clz(sigb, 24)      # normalise denormal operands
    na = siga << la; nb = sigb << lb
    q, rem = divmod(na << 27, nb)               # q in (2^26, 2^28)
    if q >> 27:
        mant = q >> 1; st = (q & 1) | (rem != 0); e = (ea - la) - (eb - lb) + 127
    else:
        mant = q; st = rem != 0; e = (ea - la) - (eb - lb) + 127 - 1
    r, ov, un, nx = fp_round(sr, e, mant & MASK27, int(st), rm)
    return r, int(ov), int(un), 0, 0, int(nx)

# ---------------------------------------------------------------------------------------
# Exact reference
# ---------------------------------------------------------------------------------------
def to_frac(x):
    s, e, f = fields(x)
    v = Fraction(f, 1 << 23) * Fraction(2) ** (-126) if e == 0 else \
        Fraction((1 << 23) | f, 1 << 23) * Fraction(2) ** (e - 127)
    return -v if s else v

def ref_round(v, rm):
    """Round exact rational v to binary32. Returns (bits, overflow, underflow, inexact)."""
    if v == 0: raise AssertionError
    sign = 1 if v < 0 else 0
    m = -v if sign else v
    # exponent of the leading bit, unbounded
    k = m.numerator.bit_length() - m.denominator.bit_length()
    if Fraction(2) ** k > m: k -= 1
    if Fraction(2) ** (k + 1) <= m: k += 1
    tiny = k < -126
    q = max(k, -126) - 23                       # quantum of the binary32 grid at m
    scaled = m / Fraction(2) ** q
    n = scaled.numerator // scaled.denominator; rem = scaled - n
    inexact = rem != 0
    if rm == 0:
        up = rem > Fraction(1, 2) or (rem == Fraction(1, 2) and n & 1)
    elif rm == 1: up = False
    elif rm == 2: up = inexact and not sign
    else:         up = inexact and sign
    n += int(up)
    r = Fraction(n) * Fraction(2) ** q          # rounded magnitude (unbounded exponent)
    overflow = r >= Fraction(2) ** 128
    if overflow:
        to_inf = (rm == 0) or (rm == 2 and not sign) or (rm == 3 and sign)
        bits = (255 << 23) if to_inf else ((254 << 23) | 0x7FFFFF)
        return (sign << 31) | bits, True, False, True
    # encode r
    if r < Fraction(2) ** -126:
        enc = int(r / Fraction(2) ** -149)
    else:
        kk = r.numerator.bit_length() - r.denominator.bit_length()
        if Fraction(2) ** kk > r: kk -= 1
        if Fraction(2) ** (kk + 1) <= r: kk += 1
        frac = int(r / Fraction(2) ** (kk - 23)) - (1 << 23)
        enc = ((kk + 127) << 23) | frac
    return (sign << 31) | enc, False, bool(tiny and inexact), inexact

def ref_op(op, a, b, rm):
    sa, ea, fa = fields(a); sb, eb, fb = fields(b)
    inf = lambda e, f: e == 255 and f == 0
    if op in ('add', 'sub'):
        sb2 = sb ^ (op == 'sub')
        n = nan_rule(a, b, inf(ea, fa) and inf(eb, fb) and sa != sb2)
        if n: return n
        if inf(ea, fa): return a & 0xFF800000, 0, 0, 0, 0, 0
        if inf(eb, fb): return (sb2 << 31) | (255 << 23), 0, 0, 0, 0, 0
        v = to_frac(a) + (to_frac(b) if op == 'add' else -to_frac(b))
        if v == 0:
            za = (a & 0x7FFFFFFF) == 0 and (b & 0x7FFFFFFF) == 0
            if za and sa == sb2: return sa << 31, 0, 0, 0, 0, 0
            return (1 if rm == 3 else 0) << 31, 0, 0, 0, 0, 0
    elif op == 'mul':
        n = nan_rule(a, b, (inf(ea, fa) and (b & 0x7FFFFFFF) == 0) or
                           (inf(eb, fb) and (a & 0x7FFFFFFF) == 0))
        if n: return n
        s = sa ^ sb
        if inf(ea, fa) or inf(eb, fb): return (s << 31) | (255 << 23), 0, 0, 0, 0, 0
        v = to_frac(a) * to_frac(b)
        if v == 0: return s << 31, 0, 0, 0, 0, 0
    else:
        s = sa ^ sb
        za = (a & 0x7FFFFFFF) == 0; zb = (b & 0x7FFFFFFF) == 0
        n = nan_rule(a, b, (inf(ea, fa) and inf(eb, fb)) or (za and zb))
        if n: return n
        if inf(ea, fa): return (s << 31) | (255 << 23), 0, 0, 0, 0, 0
        if inf(eb, fb): return s << 31, 0, 0, 0, 0, 0
        if zb: return (s << 31) | (255 << 23), 0, 0, 0, 1, 0
        v = to_frac(a) / to_frac(b)
        if v == 0: return s << 31, 0, 0, 0, 0, 0
    bits, ov, un, nx = ref_round(v, rm)
    return bits, int(ov), int(un), 0, 0, int(nx)

def model_op(op, a, b, rm):
    """(result, overflow, underflow, invalid, div_by_zero, inexact)"""
    if op == 'add': return fp_addsub(a, b, 0, rm)
    if op == 'sub': return fp_addsub(a, b, 1, rm)
    if op == 'mul': return fp_mul(a, b, rm)
    return fp_div(a, b, rm)

# ---------------------------------------------------------------------------------------
# Operand generators
# ---------------------------------------------------------------------------------------
def rand_operand(rng):
    c = rng.random()
    if c < 0.40: return rng.getrandbits(32)                              # anything
    if c < 0.55: return (rng.getrandbits(1) << 31) | rng.getrandbits(23)  # denormal
    if c < 0.65: return (rng.getrandbits(1) << 31) | (rng.choice([1, 2, 3, 253, 254, 126, 127, 128]) << 23) | rng.getrandbits(23)
    if c < 0.72: return rng.choice([0, 0x80000000, 0x7F800000, 0xFF800000, 0x7FC00000, 0x7F800001, 0xFFBFFFFF, 0x7FA00001,
                                    0x3F800000, 0xBF800000, 0x00000001, 0x80000001, 0x007FFFFF, 0x00800000,
                                    0x7F7FFFFF, 0xFF7FFFFF])
    if c < 0.80:
        # 13-bit significands: a product fits in 26 bits, so a quarter of them are exact
        # ties at the 24th bit (round-to-nearest-even must go to even)
        e = rng.randint(64, 190); f = rng.getrandbits(12) << 11
        return (rng.getrandbits(1) << 31) | (e << 23) | f
    # few-bit significands (many ties / exact results)
    e = rng.randint(1, 254); f = rng.getrandbits(4) << rng.randint(0, 19)
    return (rng.getrandbits(1) << 31) | (e << 23) | f

def related_operand(rng, a):
    """b close to a: cancellation, ties, small exponent differences."""
    s, e, f = fields(a)
    c = rng.random()
    if c < 0.3: return a ^ (1 << 31)                                        # exact cancellation
    if c < 0.6: return (rng.getrandbits(1) << 31) | (max(0, min(254, e + rng.randint(-3, 3))) << 23) | (f ^ rng.getrandbits(rng.randint(1, 8)))
    return (rng.getrandbits(1) << 31) | (max(0, min(254, e + rng.randint(-30, 30))) << 23) | rng.getrandbits(23)

def check(n, seed, ops=('add', 'sub', 'mul', 'div')):
    rng = random.Random(seed)
    bad = {op: 0 for op in ops}; cnt = {op: 0 for op in ops}
    shown = 0
    for i in range(n):
        a = rand_operand(rng)
        b = related_operand(rng, a) if rng.random() < 0.4 else rand_operand(rng)
        rm = rng.randint(0, 3)
        for op in ops:
            m = model_op(op, a, b, rm); r = ref_op(op, a, b, rm)
            cnt[op] += 1
            same = m == r
            if not same:
                bad[op] += 1
                if shown < 12:
                    shown += 1
                    print(f'  MISMATCH {op} a={a:08X} b={b:08X} rm={rm}: model {m[0]:08X} ov{m[1]} un{m[2]} inv{m[3]} dz{m[4]} nx{m[5]}  ref {r[0]:08X} ov{r[1]} un{r[2]} inv{r[3]} dz{r[4]} nx{r[5]}')
    return cnt, bad

def numpy_check(n, seed):
    """Round-to-nearest results against numpy float32 (hardware IEEE, denormals on)."""
    import numpy as np
    rng = np.random.default_rng(seed)
    a = rng.integers(0, 1 << 32, n, dtype=np.uint64).astype(np.uint32)
    b = rng.integers(0, 1 << 32, n, dtype=np.uint64).astype(np.uint32)
    # bias half the b's towards a's exponent so results stay in range and cancel
    sel = rng.random(n) < 0.5
    b[sel] = (b[sel] & np.uint32(0x807FFFFF)) | (a[sel] & np.uint32(0x7F800000))
    fa = a.view(np.float32); fb = b.view(np.float32)
    with np.errstate(all='ignore'):
        outs = {'add': (fa + fb).view(np.uint32), 'sub': (fa - fb).view(np.uint32),
                'mul': (fa * fb).view(np.uint32), 'div': (fa / fb).view(np.uint32)}
    bad = {k: 0 for k in outs}
    for i in range(n):
        ai, bi = int(a[i]), int(b[i])
        for op, arr in outs.items():
            if is_nan(ai) or is_nan(bi): continue       # numpy's NaNs are 2008 ones
            exp = int(arr[i]); got = model_op(op, ai, bi, 0)[0]
            if not (got == exp or (is_nan(got) and is_nan(exp))):
                bad[op] += 1
                if bad[op] <= 3: print(f'  NUMPY MISMATCH {op} {ai:08X} {bi:08X}: model {got:08X} numpy {exp:08X}')
    return n, bad

if __name__ == '__main__':
    n = int(sys.argv[1]) if len(sys.argv) > 1 else 20000
    cnt, bad = check(n, 1)
    print('exact reference, all rounding modes:', {k: f'{bad[k]}/{cnt[k]}' for k in cnt})
    try:
        nn, nbad = numpy_check(n * 5, 2)
        print('numpy float32, round to nearest:   ', {k: f'{nbad[k]}/{nn}' for k in nbad})
    except ImportError:
        print('numpy float32: skipped (no numpy)')
