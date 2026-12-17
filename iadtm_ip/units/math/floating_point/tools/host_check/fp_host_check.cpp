// Author: Kyle D. Gilsdorf
// fp_host_check.cpp - check math/floating_point's units at D = 32 and D = 64 against the
// host's IEEE 754 binary32/binary64 arithmetic (make host_check [HOST_CHECK_N=cases]).
//
// The host (x86-64 SSE, or any IEEE 754 FPU with fesetround) rounds +, -, * and /
// correctly in all four modes and raises inexact, overflow, invalid and divide by zero
// as the units do. Two differences are handled here:
//   * Underflow: the units detect tininess before rounding (|exact| below the smallest
//     normal, nonzero) and raise underflow only when inexact; x86 detects it after
//     rounding. Tiny-before-rounding is taken from the result rounded toward zero.
//   * NaNs: the units follow legacy MIPS (the fraction's top bit set = signalling, the
//     default NaN 0x7FBFFFFF / 0x7FF7FFFFFFFFFFFF, a quiet operand passed through, a's
//     first); x86 uses the opposite quiet bit, so NaN cases are computed by those rules.
// Operands are biased toward zeros, infinities, NaNs, denormals, the extremes of the
// exponent range, close exponents (cancellation) and short significands (exact ties).
#include "Vfp_host_check_top.h"
#include <cfenv>
#include <cfloat>
#include <cmath>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <random>
#pragma STDC FENV_ACCESS ON

static std::mt19937_64 rng(20261212);
static const int MODES[4] = {FE_TONEAREST, FE_TOWARDZERO, FE_UPWARD, FE_DOWNWARD};

template <typename F, typename U, int EW, int FW> struct Fmt {
    static constexpr U FRAC = (U(1) << FW) - 1;
    static constexpr U EMAX = (U(1) << EW) - 1;
    static constexpr U DNAN = (EMAX << FW) | (FRAC >> 1);      // legacy MIPS default NaN
    static constexpr int W = 1 + EW + FW;
    static F f(U x) { F r; memcpy(&r, &x, sizeof r); return r; }
    static U u(F x) { U r; memcpy(&r, &x, sizeof r); return r; }
    static bool nan(U x) { return ((x >> FW) & EMAX) == EMAX && (x & FRAC); }
    static bool snan(U x) { return nan(x) && ((x >> (FW - 1)) & 1); }
    static U pick() {
        U s = rng() & 1, e = 0, m = U(rng()) & FRAC;
        switch (rng() % 9) {
            case 0: e = 0; if (rng() & 1) m = 0; break;                 // zero, denormal
            case 1: e = EMAX; if (rng() & 1) m = 0; break;              // inf, NaN
            case 2: e = 1 + rng() % 40; break;                          // near the smallest
            case 3: e = EMAX - 1 - rng() % 40; break;                   // near the largest
            case 4: e = rng() % EMAX; m = (rng() & 1) ? 0 : (U(rng()) & 0xFF); break;
            case 5: case 6: {                                           // short significand
                int k = 1 + rng() % (FW / 2);
                e = (EMAX >> 1) - 60 + rng() % 120;
                m &= ~((U(1) << (FW - k)) - 1);
                break; }
            default: e = rng() % (EMAX + 1); break;
        }
        return (s << (W - 1)) | (e << FW) | m;
    }
    // op 0 add, 1 sub, 2 mul, 3 div; flags as the bench's {dz, ix, inv, uf, of}
    static U ref(int op, U a, U b, int rm, unsigned &fl) {
        fl = 0;
        if (nan(a) || nan(b)) {
            if (snan(a) || snan(b)) { fl = 4; return DNAN; }
            return nan(a) ? a : b;
        }
        volatile F x = f(a), y = f(b), r, rz;
        fesetround(FE_TOWARDZERO);
        rz = op == 0 ? x + y : op == 1 ? x - y : op == 2 ? x * y : x / y;
        fesetround(MODES[rm]);
        feclearexcept(FE_ALL_EXCEPT);
        r = op == 0 ? x + y : op == 1 ? x - y : op == 2 ? x * y : x / y;
        int e = fetestexcept(FE_ALL_EXCEPT);
        fesetround(FE_TONEAREST);
        if (e & FE_INVALID) { fl = 4; return DNAN; }
        bool ix = e & FE_INEXACT, of = e & FE_OVERFLOW;
        F lim = sizeof(F) == 4 ? F(FLT_MIN) : F(DBL_MIN);
        bool tiny = std::fabs(rz) < lim && (rz != 0 || ix);
        fl = (of ? 1 : 0) | (tiny && ix && !of ? 2 : 0) | (ix ? 8 : 0) | (e & FE_DIVBYZERO ? 16 : 0);
        return u(r);
    }
    static unsigned cmp(U a, U b) {
        if (nan(a) || nan(b)) return 8;
        F x = f(a), y = f(b);
        return (x > y) | ((x == y) << 1) | ((x < y) << 2);
    }
};
using S = Fmt<float, uint32_t, 8, 23>;
using D = Fmt<double, uint64_t, 11, 52>;

int main(int argc, char **argv) {
    long n = argc > 1 ? atol(argv[1]) : 1000000, bad = 0;
    Vfp_host_check_top t;
    for (long i = 0; i < n; i++) {
        uint32_t a32 = S::pick(), b32 = S::pick();
        uint64_t a64 = D::pick(), b64 = D::pick();
        if (rng() % 6 == 0) { b32 = (a32 & 0xFF800000u) | (rng() & S::FRAC);
                              b64 = (a64 & 0xFFF0000000000000ull) | (rng() & D::FRAC); }
        if (rng() % 32 == 0) { b32 = a32; b64 = a64; }
        int rm = rng() & 3, sub = rng() & 1;
        t.rm = rm; t.sub = sub; t.a32 = a32; t.b32 = b32; t.a64 = a64; t.b64 = b64;
        t.eval();
        unsigned fl;
        struct { int op; uint32_t r; unsigned f; } g32[3] = {
            {sub, t.as32, t.fas32}, {2, t.mu32, t.fmu32}, {3, t.dv32, t.fdv32}};
        for (auto &k : g32) {
            uint32_t w = S::ref(k.op, a32, b32, rm, fl);
            if (k.op != 3) fl &= 15;
            if ((k.r != w || k.f != fl) && bad++ < 20)
                printf("D=32 op=%d a=%08x b=%08x rm=%d: got %08x/%x want %08x/%x\n",
                       k.op, a32, b32, rm, k.r, k.f, w, fl);
        }
        struct { int op; uint64_t r; unsigned f; } g64[3] = {
            {sub, t.as64, t.fas64}, {2, t.mu64, t.fmu64}, {3, t.dv64, t.fdv64}};
        for (auto &k : g64) {
            uint64_t w = D::ref(k.op, a64, b64, rm, fl);
            if (k.op != 3) fl &= 15;
            if ((k.r != w || k.f != fl) && bad++ < 20)
                printf("D=64 op=%d a=%016lx b=%016lx rm=%d: got %016lx/%x want %016lx/%x\n",
                       k.op, (unsigned long)a64, (unsigned long)b64, rm,
                       (unsigned long)k.r, k.f, (unsigned long)w, fl);
        }
        if (t.c32 != S::cmp(a32, b32) && bad++ < 20)
            printf("D=32 compare a=%08x b=%08x: got %x\n", a32, b32, t.c32);
        if (t.c64 != D::cmp(a64, b64) && bad++ < 20)
            printf("D=64 compare a=%016lx b=%016lx: got %x\n", (unsigned long)a64,
                   (unsigned long)b64, t.c64);
    }
    printf("host_check: %ld operand pairs, 4 units x 2 widths, %ld mismatches: %s\n",
           n, bad, bad ? "FAIL" : "PASS");
    return bad != 0;
}
