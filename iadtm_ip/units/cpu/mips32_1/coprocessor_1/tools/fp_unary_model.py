# Author: Kyle D. Gilsdorf
"""Bit-exact models of coprocessor_1's fp_sqrt and fp_convert (BUG-066), checked against
exact references in all four rounding modes, and against numpy float32 in round to nearest.

Rounding modes are MIPS FCSR.RM: 0 nearest-even, 1 toward zero, 2 toward +inf, 3 toward -inf.

  SQRT.S   sqrt_model(a, rm)   -> (result, invalid, inexact)
  CVT.W.S  cvt_ws_model(a, rm) -> (result, invalid, inexact)
  CVT.S.W  cvt_sw_model(w, rm) -> (result, inexact)

The models mirror the RTL step by step with integer operations; the references use exact
rational arithmetic (fractions.Fraction and math.isqrt) and the floating_point unit's
ref_round. Run:  python3 fp_unary_model.py [N]
"""
from fractions import Fraction
import math, os, random, sys

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)),
                                '../../../../math/floating_point/tools'))
import fp_model as F                                          # noqa: E402  (ref_round, to_frac)

DNAN      = 0x7FBFFFFF          # legacy MIPS default NaN (fraction bit 22 set = signalling)
POS_INF   = 0x7F800000

def fields(x):
    return x >> 31, (x >> 23) & 0xFF, x & 0x7FFFFF

def clz(v, width):
    for i in range(width - 1, -1, -1):
        if v >> i & 1: return width - 1 - i
    return width

def rnd_inc(sign, lsb, g, st, rm):
    """The increment of the shared rounding rule: RN ties to even."""
    if rm == 0: return g & (st | lsb)
    if rm == 1: return 0
    if rm == 2: return int(not sign) & (g | st)
    return sign & (g | st)

# ---------------------------------------------------------------------------------------
# SQRT.S
# ---------------------------------------------------------------------------------------
def isqrt_bits(x, nbits):
    """The RTL's restoring square root: nbits root bits of x (2*nbits bits), and the
    remainder. Equals (math.isqrt(x), x - isqrt(x)^2)."""
    q = 0; rem = 0
    for i in range(nbits - 1, -1, -1):
        rem = (rem << 2) | ((x >> (2 * i)) & 3)
        trial = (q << 2) | 1
        if rem >= trial:
            rem -= trial; q = (q << 1) | 1
        else:
            q = q << 1
    return q, rem

def sqrt_model(a, rm):
    s, e, f = fields(a)
    if e == 255 and f != 0: return (DNAN, 1, 0) if (f >> 22) & 1 else (a, 0, 0)  # sNaN; qNaN through
    if e == 0 and f == 0: return a, 0, 0                                   # +0 / -0
    if s: return DNAN, 1, 0                                                # x < 0, -inf
    if e == 255: return POS_INF, 0, 0
    sig = f | ((1 << 23) if e else 0)
    ee = e if e else 1
    lz = clz(sig, 24)
    n = (sig << lz) & 0xFFFFFF                    # leading 1 at bit 23
    u = ee - lz - 127                             # unbiased exponent of the leading bit
    odd = u & 1
    rad = n << odd                                # 25 bits, value rad / 2^23 in [1, 4)
    ue = (u - odd) >> 1                           # result exponent (exact halving)
    q, rem = isqrt_bits(rad << 27, 26)            # 26 bits, leading 1 at bit 25
    sig24 = q >> 2
    g = (q >> 1) & 1
    st = (q & 1) | int(rem != 0)
    inc = rnd_inc(0, sig24 & 1, g, st, rm)
    packed = ((ue + 127) << 23) + (sig24 & 0x7FFFFF) + inc   # a carry bumps the exponent
    return packed, 0, g | st

def sqrt_ref(a, rm):
    s, e, f = fields(a)
    if e == 255 and f != 0: return (DNAN, 1, 0) if (f >> 22) & 1 else (a, 0, 0)
    if e == 0 and f == 0: return a, 0, 0
    if s: return DNAN, 1, 0
    if e == 255: return POS_INF, 0, 0
    v = F.to_frac(a)                              # N / 2^k
    t = 160                                       # v * 4^t is an integer (k <= 149 + 23)
    x = v * Fraction(4) ** t
    assert x.denominator == 1
    q = math.isqrt(x.numerator)
    exact = q * q == x.numerator
    # q / 2^t truncates sqrt(v) far below the binary32 grid; an odd extra bit keeps the
    # rounding direction and the inexact flag right
    w = Fraction(2 * q + (0 if exact else 1), 2 ** (t + 1))
    bits, ov, un, nx = F.ref_round(w, rm)
    assert not ov and not un
    return bits, 0, int(nx)

# ---------------------------------------------------------------------------------------
# CVT.W.S  (single -> int32)
# ---------------------------------------------------------------------------------------
def cvt_ws_model(a, rm):
    s, e, f = fields(a)
    if e == 255: return 0x7FFFFFFF, 1, 0          # NaN, infinity
    sig = f | ((1 << 23) if e else 0)
    eu = (e if e else 1) - 127                    # value = sig * 2^(eu - 23)
    if eu > 31:
        return (0x80000000 if s else 0x7FFFFFFF), 1, 0
    if eu < -1:                                   # |x| < 0.5
        ip, g, st = 0, 0, int(sig != 0)
    else:
        S = sig << 33                             # 57 bits: value = S * 2^(eu - 56)
        sh = 55 - eu                              # 24 .. 56
        T = S >> sh                               # integer part and the guard bit
        st = int((S & ((1 << sh) - 1)) != 0)
        ip, g = T >> 1, T & 1
    mag = ip + rnd_inc(s, ip & 1, g, st, rm)
    if mag > (0x80000000 if s else 0x7FFFFFFF):
        return (0x80000000 if s else 0x7FFFFFFF), 1, 0
    return ((-mag) & 0xFFFFFFFF) if s else mag, 0, g | st

def cvt_ws_ref(a, rm):
    s, e, f = fields(a)
    if e == 255: return 0x7FFFFFFF, 1, 0
    v = F.to_frac(a)
    fl = math.floor(v); fr = v - fl
    if rm == 0:
        n = fl + (1 if fr > Fraction(1, 2) or (fr == Fraction(1, 2) and fl % 2) else 0)
    elif rm == 1: n = math.trunc(v)
    elif rm == 2: n = math.ceil(v)
    else:         n = fl
    if n > 0x7FFFFFFF or n < -0x80000000:
        return (0x80000000 if s else 0x7FFFFFFF), 1, 0
    return n & 0xFFFFFFFF, 0, int(n != v)

# ---------------------------------------------------------------------------------------
# CVT.S.W  (int32 -> single)
# ---------------------------------------------------------------------------------------
def cvt_sw_model(w, rm):
    s = w >> 31
    x = ((-w) & 0xFFFFFFFF) if s else w
    if x == 0: return 0, 0
    p = 31 - clz(x, 32)                           # leading bit
    N = (x << (31 - p)) & 0xFFFFFFFF              # leading 1 at bit 31
    sig24 = N >> 8
    g = (N >> 7) & 1
    st = int((N & 0x7F) != 0)
    inc = rnd_inc(s, sig24 & 1, g, st, rm)
    packed = ((127 + p) << 23) + (sig24 & 0x7FFFFF) + inc
    return (s << 31) | packed, g | st

def cvt_sw_ref(w, rm):
    v = w - (1 << 32) if w >> 31 else w
    if v == 0: return 0, 0
    bits, ov, un, nx = F.ref_round(Fraction(v), rm)
    return bits, int(nx)

# ---------------------------------------------------------------------------------------
# Checks
# ---------------------------------------------------------------------------------------
def rand_single(rng):
    c = rng.random()
    if c < 0.35: return rng.getrandbits(32)
    if c < 0.50: return (rng.getrandbits(1) << 31) | rng.getrandbits(23)            # denormal
    if c < 0.60: return rng.choice([0, 0x80000000, 0x7F800000, 0xFF800000, 0x7FC00000, 0x7FBFFFFF, 0xFF800001,
                                    0x7F800001, 0x3F800000, 0x40000000, 0x40800000,
                                    0x00000001, 0x007FFFFF, 0x00800000, 0x7F7FFFFF,
                                    0x3F000000, 0xBF000000, 0x3FC00000, 0xBFC00000,
                                    0x40200000, 0xC0200000, 0x4F000000, 0xCF000000,
                                    0x4EFFFFFF, 0xCEFFFFFF, 0xCF000001, 0x3EFFFFFF])
    if c < 0.85:                                  # around the integers: halves, ties, range ends
        e = rng.randint(120, 160); f = rng.getrandbits(23)
        if rng.random() < 0.5: f &= ~((1 << rng.randint(0, 23)) - 1)
        return (rng.getrandbits(1) << 31) | (e << 23) | f
    e = rng.randint(1, 254); f = rng.getrandbits(23)                                  # squares
    return (e << 23) | (f & ~((1 << rng.randint(10, 23)) - 1))

def rand_word(rng):
    c = rng.random()
    if c < 0.4: return rng.getrandbits(32)
    if c < 0.6: return rng.choice([0, 1, 0xFFFFFFFF, 0x7FFFFFFF, 0x80000000, 0x80000001,
                                   0x00FFFFFF, 0x01000000, 0x01000001, 0x01000003,
                                   0x0FFFFFFF, 0xFF000001, 0x7FFFFFC0, 0x7FFFFF80])
    k = rng.randint(1, 31)
    v = rng.getrandbits(k)
    return ((-v) & 0xFFFFFFFF) if rng.random() < 0.5 else v

def check(n, seed):
    rng = random.Random(seed)
    bad = {'sqrt': 0, 'cvt.w.s': 0, 'cvt.s.w': 0}
    shown = 0
    for _ in range(n):
        a = rand_single(rng); w = rand_word(rng); rm = rng.randint(0, 3)
        if rng.random() < 0.3:                    # perfect squares and near-squares
            m = rng.randint(2, 1 << 12)
            a = F.ref_round(Fraction(m * m + rng.choice([-1, 0, 0, 1])) / Fraction(2) ** rng.randint(-20, 40), 0)[0] & 0x7FFFFFFF
        for name, mo, rf in (('sqrt', sqrt_model(a, rm), sqrt_ref(a, rm)),
                             ('cvt.w.s', cvt_ws_model(a, rm), cvt_ws_ref(a, rm)),
                             ('cvt.s.w', cvt_sw_model(w, rm), cvt_sw_ref(w, rm))):
            if mo != rf:
                bad[name] += 1
                if shown < 12:
                    shown += 1
                    print(f'  MISMATCH {name} in={w if name == "cvt.s.w" else a:08X} rm={rm}: model {mo} ref {rf}')
    return bad

def numpy_check(n, seed):
    """Round to nearest against numpy: sqrt and int32 -> float32 (hardware IEEE)."""
    import numpy as np
    rng = np.random.default_rng(seed)
    a = rng.integers(0, 1 << 31, n, dtype=np.uint64).astype(np.uint32)   # non-negative
    w = rng.integers(0, 1 << 32, n, dtype=np.uint64).astype(np.uint32)
    with np.errstate(all='ignore'):
        sq = np.sqrt(a.view(np.float32)).view(np.uint32)
        cv = w.view(np.int32).astype(np.float32).view(np.uint32)
    bad = {'sqrt': 0, 'cvt.s.w': 0}
    for i in range(n):
        ai, wi = int(a[i]), int(w[i])
        got = sqrt_model(ai, 0)[0]; exp = int(sq[i])
        if not (got == exp or (F.is_nan(got) and F.is_nan(exp))): bad['sqrt'] += 1
        if cvt_sw_model(wi, 0)[0] != int(cv[i]): bad['cvt.s.w'] += 1
    return bad

if __name__ == '__main__':
    n = int(sys.argv[1]) if len(sys.argv) > 1 else 20000
    print('exact reference, all rounding modes:', {k: f'{v}/{n}' for k, v in check(n, 1).items()})
    try:
        print('numpy float32, round to nearest:   ', {k: f'{v}/{n * 5}' for k, v in numpy_check(n * 5, 2).items()})
    except ImportError:
        print('numpy float32: skipped (no numpy)')
