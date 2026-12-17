// Author: Kyle D. Gilsdorf
//---------------------------------------------------------------------------------------
// fpa_double.S - the R3010 FPA's double precision (FPU_ENABLE = 1; make cpu_trace_fpa)
//
// A PS1 has no FPA: this program runs only on the cpu_trace_fpa bench, against
// sw/tools/r3010_ref.py. Expected values come from the host's IEEE 754 binary64. A
// double lives in an even/odd pair: FGR n holds its low word, FGR n+1 its high word.
// It checks:
//   * The pair layout, ADD/SUB/MUL/DIV/ABS/NEG/MOV.D (MOV.D leaves FCSR alone and copies
//     even a denormal), an inexact quotient, untrapped Z and O, a quiet NaN passed
//     through, C.cond.D with BC1T/BC1F.
//   * CVT.S.D on exact ties in all four rounding modes and an overflow in RN and RZ;
//     CVT.D.S, CVT.D.W; CVT.W.D on -2.5 in all four modes.
//   * Unimplemented with SR.IEc clear (Cause.E alone, both words of the destination
//     unchanged, IP5 pending): a denormal operand (in fs of ADD.D, ft of C.EQ.D and
//     the source of CVT.S.D; its low word alone is +0), a product that rounds to zero
//     (tiny, inexact), an exact tiny difference, a signalling NaN and 0/0 with Enable.V
//     clear, SQRT.D, CVT.S.D of a quiet NaN, CVT.S.D to a tiny single, CVT.W.D of 2^31,
//     C.LT.D of a quiet NaN, an odd source, an odd destination and CVT.D.D.
//   * With SR.IEc and IM5 set: enabled Z, I, V (CVT.S.D of a signalling NaN) and O
//     (CVT.S.D overflow) trap at the operation through the FPA's interrupt, with the
//     destination unchanged.
//---------------------------------------------------------------------------------------
#include "ps1_cpu_test.inc"
#include "ps1_cpu_exc.inc"

#define FPA_FCSR  0x1020                /* FCSR at an IP5 entry */
#define SR_FPA    0x20400000            /* CU1, BEV */
#define SR_FPA_IE 0x20402001            /* CU1, BEV, IM5, IEc */

    .set  hardfloat

.macro PUTF f, value
    li    $t0, \value
    mtc1  $t0, \f
.endm

// the double {hi, lo} into the pair \flo (even), \fhi = \flo + 1
.macro PUTD flo, fhi, hi, lo
    li    $t0, \lo
    mtc1  $t0, \flo
    li    $t0, \hi
    mtc1  $t0, \fhi
.endm

.macro CHECK_F f, value, id
    mfc1  $t2, \f
    nop
    CHECK $t2, \value, \id
.endm

.macro CHECK_D flo, fhi, hi, lo, id
    CHECK_F \flo, \lo, \id
    CHECK_F \fhi, \hi, \id + 1
.endm

.macro CHECK_FCSR value, id
    cfc1  $t2, $31
    nop
    CHECK $t2, \value, \id
.endm

.macro SET_FCSR value
    li    $t0, \value
    ctc1  $t0, $31
.endm

// Unimplemented with SR.IEc clear: $f4/$f5 untouched, Cause = E, IP5 pending
.macro UNIMP_D id
    CHECK_D $f4, $f5, 0x55555555, 0x55555555, \id
    CHECK_FCSR 0x00020000, \id + 2
    mfc0  $t2, $13
    nop
    andi  $t2, $t2, 0x2000
    CHECK $t2, 0x2000, \id + 3
    SET_FCSR 0
    PUTD  $f4, $f5, 0x55555555, 0x55555555
.endm

_start:
    j     main
    nop

    .org  0x180
    mfc0  $k0, $13
    nop
    andi  $k0, $k0, 0x2000              // the FPA's interrupt (IP5)
    beq   $k0, $zero, 1f
    nop
    cfc1  $k0, $31
    lui   $k1, 0xA000
    sw    $k0, FPA_FCSR($k1)
    lui   $k1, 0xFFFC
    ori   $k1, $k1, 0x0FFF              // clear Cause (17:12): the interrupt drops
    and   $k0, $k0, $k1
    ctc1  $k0, $31
1:  j     exc_handler
    nop

    EXC_HANDLER

main:
    EXC_INIT
    sw    $zero, FPA_FCSR($t9)
    li    $t0, SR_FPA
    mtc0  $t0, $12
    nop
    SET_FCSR 0

    // ── Pairs and arithmetic ──
    PUTD  $f0, $f1, 0x3FF80000, 0x00000000      // 1.5
    PUTD  $f2, $f3, 0x40020000, 0x00000000      // 2.25
    PUTF  $f5, 0x12345678
    neg.d $f4, $f0
    CHECK_D $f4, $f5, 0xBFF80000, 0x00000000, 1 // -1.5: sign in the odd (high) word
    add.d $f4, $f0, $f2
    CHECK_D $f4, $f5, 0x400E0000, 0x00000000, 3 // 3.75
    CHECK_FCSR 0, 5
    sub.d $f4, $f0, $f2
    CHECK_D $f4, $f5, 0xBFE80000, 0x00000000, 6 // -0.75
    mul.d $f6, $f0, $f2
    CHECK_D $f6, $f7, 0x400B0000, 0x00000000, 8 // 3.375
    abs.d $f8, $f4
    CHECK_D $f8, $f9, 0x3FE80000, 0x00000000, 10
    PUTD  $f0, $f1, 0x3FF00000, 0x00000000      // 1
    PUTD  $f2, $f3, 0x40080000, 0x00000000      // 3
    div.d $f4, $f0, $f2
    CHECK_D $f4, $f5, 0x3FD55555, 0x55555555, 12 // 1/3, inexact
    CHECK_FCSR 0x00001004, 14
    SET_FCSR 0x0003F000                         // MOV.D changes no FCSR bit
    PUTD  $f0, $f1, 0x00000000, 0x00000001      // a denormal
    mov.d $f4, $f0
    CHECK_D $f4, $f5, 0x00000000, 0x00000001, 15
    CHECK_FCSR 0x0003F000, 17
    SET_FCSR 0
    PUTD  $f0, $f1, 0x3FF80000, 0x00000000      // 1.5
    PUTD  $f2, $f3, 0x00000000, 0x00000000
    div.d $f4, $f0, $f2                         // Z untrapped: inf
    CHECK_D $f4, $f5, 0x7FF00000, 0x00000000, 18
    CHECK_FCSR 0x00008020, 20
    SET_FCSR 0
    PUTD  $f0, $f1, 0x7E37E43C, 0x8800759C      // 1e300
    mul.d $f4, $f0, $f0                         // O untrapped: inf, O and I
    CHECK_D $f4, $f5, 0x7FF00000, 0x00000000, 21
    CHECK_FCSR 0x00005014, 23
    SET_FCSR 0
    PUTD  $f0, $f1, 0x7FF00000, 0x00000001      // a quiet NaN passes through
    PUTD  $f2, $f3, 0x3FF80000, 0x00000000
    add.d $f4, $f2, $f0
    CHECK_D $f4, $f5, 0x7FF00000, 0x00000001, 24
    CHECK_FCSR 0, 26

    // ── Compares ──
    PUTD  $f0, $f1, 0x3FF80000, 0x00000000      // 1.5
    PUTD  $f2, $f3, 0x40020000, 0x00000000      // 2.25
    c.lt.d $f0, $f2
    nop
    bc1t  1f
    nop
    b     fail
    addiu $k1, $zero, 27
1:  c.eq.d $f0, $f2
    nop
    bc1f  2f
    nop
    b     fail
    addiu $k1, $zero, 28
2:  c.le.d $f2, $f0
    CHECK_FCSR 0, 29                            // C clear

    // ── Conversions ──
    PUTD  $f0, $f1, 0x3FF00000, 0x10000000      // 1 + 2^-24: halfway between singles
    SET_FCSR 0
    cvt.s.d $f4, $f0
    CHECK_F $f4, 0x3F800000, 30                 // RN: to even
    SET_FCSR 1
    cvt.s.d $f4, $f0
    CHECK_F $f4, 0x3F800000, 31                 // RZ
    SET_FCSR 2
    cvt.s.d $f4, $f0
    CHECK_F $f4, 0x3F800001, 32                 // RP
    CHECK_FCSR 0x00001006, 33
    PUTD  $f0, $f1, 0xBFF00000, 0x10000000      // -(1 + 2^-24)
    SET_FCSR 3
    cvt.s.d $f4, $f0
    CHECK_F $f4, 0xBF800001, 34                 // RM
    PUTD  $f0, $f1, 0x47F074F8, 0xC4D3CD7B      // 3.5e38: above the largest single
    SET_FCSR 0
    cvt.s.d $f4, $f0
    CHECK_F $f4, 0x7F800000, 35                 // RN: inf
    CHECK_FCSR 0x00005014, 36
    SET_FCSR 1
    cvt.s.d $f4, $f0
    CHECK_F $f4, 0x7F7FFFFF, 37                 // RZ: the largest single
    SET_FCSR 0
    PUTF  $f2, 0x3DCCCCCD                       // 0.1f
    PUTF  $f5, 0x12345678
    cvt.d.s $f4, $f2
    CHECK_D $f4, $f5, 0x3FB99999, 0xA0000000, 38 // exact
    CHECK_FCSR 0, 40
    PUTF  $f2, -7
    cvt.d.w $f4, $f2
    CHECK_D $f4, $f5, 0xC01C0000, 0x00000000, 41
    PUTD  $f0, $f1, 0xC0040000, 0x00000000      // -2.5
    cvt.w.d $f4, $f0
    CHECK_F $f4, 0xFFFFFFFE, 43                 // RN: -2 (ties to even)
    SET_FCSR 1
    cvt.w.d $f4, $f0
    CHECK_F $f4, 0xFFFFFFFE, 44                 // RZ
    SET_FCSR 2
    cvt.w.d $f4, $f0
    CHECK_F $f4, 0xFFFFFFFE, 45                 // RP
    SET_FCSR 3
    cvt.w.d $f4, $f0
    CHECK_F $f4, 0xFFFFFFFD, 46                 // RM: -3
    CHECK_FCSR 0x00001007, 47
    SET_FCSR 0

    // ── Unimplemented, SR.IEc clear: no trap ──
    PUTD  $f4, $f5, 0x55555555, 0x55555555
    PUTD  $f0, $f1, 0x00080000, 0x00000000      // denormal (its low word alone is +0)
    PUTD  $f2, $f3, 0x3FF80000, 0x00000000
    add.d $f4, $f0, $f2
    UNIMP_D 50
    PUTD  $f0, $f1, 0x1A700000, 0x00000000      // 2^-600: the square rounds to zero
    mul.d $f4, $f0, $f0
    UNIMP_D 54
    PUTD  $f0, $f1, 0x00200000, 0x00000000      // 2^-1021 - 1.5 x 2^-1022 = 2^-1023:
    PUTD  $f2, $f3, 0x00180000, 0x00000000      // exact but tiny
    sub.d $f4, $f0, $f2
    UNIMP_D 58
    PUTD  $f0, $f1, 0x7FF80000, 0x00000000      // signalling NaN
    add.d $f4, $f0, $f2
    UNIMP_D 62
    PUTD  $f0, $f1, 0x00000000, 0x00000000      // 0 / 0
    div.d $f4, $f0, $f0
    UNIMP_D 66
    .word 0x46200104                            // sqrt.d $f4, $f0 (MIPS II)
    UNIMP_D 70
    PUTD  $f0, $f1, 0x7FF00000, 0x00000001      // CVT.S.D of a quiet NaN
    cvt.s.d $f4, $f0
    UNIMP_D 74
    PUTD  $f0, $f1, 0x37300000, 0x00000000      // CVT.S.D of 2^-140: a tiny single
    cvt.s.d $f4, $f0
    UNIMP_D 78
    PUTD  $f0, $f1, 0x41E00000, 0x00000000      // CVT.W.D of 2^31: out of range
    cvt.w.d $f4, $f0
    UNIMP_D 82
    PUTD  $f0, $f1, 0x7FF00000, 0x00000001      // C.LT.D (signalling) of a quiet NaN
    c.lt.d $f0, $f2
    UNIMP_D 86
    PUTD  $f0, $f1, 0x3FF80000, 0x00000000
    .word 0x46220900                            // add.d $f4, $f1, $f2: odd source
    UNIMP_D 90
    .word 0x46220140                            // add.d $f5, $f0, $f2: odd destination
    UNIMP_D 94
    .word 0x46200121                            // cvt.d.d $f4, $f0
    UNIMP_D 98
    PUTD  $f0, $f1, 0x00080000, 0x00000000      // denormal in ft of a compare
    c.eq.d $f2, $f0
    UNIMP_D 130
    cvt.s.d $f4, $f0                            // CVT.S.D of a denormal
    UNIMP_D 134
    CHECK_LOG EXC_COUNT, 0, 102

    // ── SR.IEc and IM5 set: enabled exceptions trap at the operation ──
    li    $t0, SR_FPA_IE
    mtc0  $t0, $12
    nop
    SET_FCSR 0x00000400                         // Enable.Z
    PUTD  $f0, $f1, 0x3FF80000, 0x00000000
    PUTD  $f2, $f3, 0x00000000, 0x00000000
    SET_RESUME after1
op1: div.d $f4, $f0, $f2
    b     fail
    addiu $k1, $zero, 103
after1:
    CHECK_LOG EXC_COUNT, 1, 104
    CHECK_LOG_ADDR EXC_EPC, op1, 105
    CHECK_LOG FPA_FCSR, 0x00008400, 106
    CHECK_D $f4, $f5, 0x55555555, 0x55555555, 107
    SET_FCSR 0x00000080                         // Enable.I
    PUTD  $f2, $f3, 0x40080000, 0x00000000      // 1.5 / 3 = 0.5: exact, no trap
    div.d $f4, $f0, $f2
    CHECK_D $f4, $f5, 0x3FE00000, 0x00000000, 109
    PUTD  $f0, $f1, 0x3FF00000, 0x00000000      // 1 / 3: inexact
    SET_RESUME after2
op2: div.d $f4, $f0, $f2
    b     fail
    addiu $k1, $zero, 111
after2:
    CHECK_LOG EXC_COUNT, 2, 112
    CHECK_LOG_ADDR EXC_EPC, op2, 113
    CHECK_LOG FPA_FCSR, 0x00001080, 114
    CHECK_D $f4, $f5, 0x3FE00000, 0x00000000, 115
    SET_FCSR 0x00000800                         // Enable.V
    PUTD  $f0, $f1, 0x7FF80000, 0x00000000      // CVT.S.D of a signalling NaN
    PUTF  $f4, 0x55555555
    SET_RESUME after3
op3: cvt.s.d $f4, $f0
    b     fail
    addiu $k1, $zero, 117
after3:
    CHECK_LOG EXC_COUNT, 3, 118
    CHECK_LOG_ADDR EXC_EPC, op3, 119
    CHECK_LOG FPA_FCSR, 0x00010800, 120
    CHECK_F $f4, 0x55555555, 121
    SET_FCSR 0x00000200                         // Enable.O
    PUTD  $f0, $f1, 0x47F074F8, 0xC4D3CD7B      // CVT.S.D of 3.5e38
    SET_RESUME after4
op4: cvt.s.d $f4, $f0
    b     fail
    addiu $k1, $zero, 122
after4:
    CHECK_LOG EXC_COUNT, 4, 123
    CHECK_LOG_ADDR EXC_EPC, op4, 124
    CHECK_LOG FPA_FCSR, 0x00005200, 125
    CHECK_F $f4, 0x55555555, 126
    SET_FCSR 0
    li    $t0, SR_FPA
    mtc0  $t0, $12
    nop

    END_TEST
