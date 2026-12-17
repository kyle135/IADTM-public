// Author: Kyle D. Gilsdorf
//---------------------------------------------------------------------------------------
// fpa.S - the R3010 FPA of mips32_1's R3000A mode (FPU_ENABLE = 1; make cpu_trace_fpa)
//
// A PS1 has no FPA: this program runs only on the cpu_trace_fpa bench, against
// sw/tools/r3010_ref.py (see its header for the rules, from IDT's 79R3081 manual,
// chapters 3 and 6). It checks:
//   * FCR0 = 0x300; FCR31 keeps C, Cause, Enables, Flags and RM (mask 0x0083FFFF).
//   * MFC1 and CFC1 have a load delay slot; MTC1, LWC1 and SWC1 move words.
//   * ADD, SUB, MUL, DIV, ABS, NEG, MOV, CVT.S.W, CVT.W.S (in each rounding mode) and
//     C.cond.S with BC1T/BC1F; Cause set afresh by each operation but MOV.S, Flags
//     accumulating; Z, O and I untrapped give their default results; a quiet NaN
//     operand passes through.
//   * Unimplemented (Cause.E alone, destination unchanged, the FPA's interrupt raised on
//     Cause.IP5): a denormal operand, a tiny result, a signalling NaN and inf - inf with
//     Enable.V clear, SQRT.S, ROUND.W.S, an odd FPR, BC1 with rt = 2 (no branch) and MFHC1
//     (no GPR write); also NEG.S of a signalling NaN, ABS.S of a denormal, an exact tiny
//     difference, C.OLT.S of a denormal, C.LT.S of a quiet NaN, CVT.W.S of inf, 2^31 and
//     a denormal, 0 x inf, 0 / 0, and inexact tiny products that round to a denormal and to zero. With SR.IEc clear none of them traps.
//   * With SR.IEc and IM5 set the FPA's interrupt is taken at the operation: Cause
//     ExcCode 0 with IP5, EPC = the operation (the branch, with BD and BT, in a delay
//     slot), the destination unchanged; an enabled Z or I traps the same way and leaves
//     Flags alone; with Enable.V set NEG.S, C.EQ.S and CVT.W.S of a NaN trap V, and an
//     enabled O traps with Cause O and I. A CTC1 that raises the interrupt does not trap
//     itself, and an operation that raised it while SR.IEc was clear is taken once
//     SR.IEc is set: the interrupt is taken later, as any other.
// The vector stub saves FCSR (FPA_FCSR: so a new value there shows IP5 was pending)
// and clears its Cause bits when IP5 is pending, so the interrupt drops before the
// handler logs Cause and returns; trapped operations resume past themselves through
// EXC_RESUME.
//---------------------------------------------------------------------------------------
#include "ps1_cpu_test.inc"
#include "ps1_cpu_exc.inc"

#define FPA_FCSR  0x1020                /* FCSR at an IP5 entry */
#define SR_FPA    0x20400000            /* CU1, BEV */
#define SR_FPA_IE 0x20402001            /* CU1, BEV, IM5, IEc */

    .set  hardfloat

// \reg <- FPR \f (through MFC1, with its load delay)
.macro GETF reg, f
    mfc1  \reg, \f
    nop
.endm

.macro PUTF f, value
    li    $t0, \value
    mtc1  $t0, \f
.endm

.macro CHECK_F f, value, id
    GETF  $t2, \f
    CHECK $t2, \value, \id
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

    // ── Control registers ──
    cfc1  $t2, $0
    nop
    CHECK $t2, 0x00000300, 1
    SET_FCSR 0xFFFFFFFF                 // the interrupt rises; SR.IEc is clear
    CHECK_FCSR 0x0083FFFF, 2
    mfc0  $t2, $13
    nop
    andi  $t2, $t2, 0x2000
    CHECK $t2, 0x2000, 3                // Cause.IP5 follows the FPA's interrupt
    SET_FCSR 0
    mfc0  $t2, $13
    nop
    andi  $t2, $t2, 0x2000
    CHECK $t2, 0, 4

    // ── Moves and the load delay ──
    li    $t1, 0x1111
    li    $t0, 0x12345678
    mtc1  $t0, $f3                      // odd FGRs are fine for moves
    mfc1  $t1, $f3
    addu  $t3, $t1, $zero               // the delay slot sees the old $t1
    CHECK $t3, 0x1111, 5
    CHECK $t1, 0x12345678, 6
    SET_FCSR 0x00000003
    li    $t1, 0x2222
    cfc1  $t1, $31
    addu  $t3, $t1, $zero
    CHECK $t3, 0x2222, 7
    CHECK $t1, 0x00000003, 8
    SET_FCSR 0
    li    $s0, DATA0
    li    $t0, 0x3FC00000
    sw    $t0, 0($s0)
    lwc1  $f4, 0($s0)
    swc1  $f4, 4($s0)
    lw    $t2, 4($s0)
    nop
    CHECK $t2, 0x3FC00000, 9

    // ── Arithmetic ──
    PUTF  $f0, 0x3FC00000               // 1.5
    PUTF  $f2, 0x40100000               // 2.25
    add.s $f4, $f0, $f2
    CHECK_F $f4, 0x40700000, 10         // 3.75
    CHECK_FCSR 0, 11
    sub.s $f4, $f0, $f2
    CHECK_F $f4, 0xBF400000, 12         // -0.75
    mul.s $f4, $f0, $f2
    CHECK_F $f4, 0x40580000, 13         // 3.375
    div.s $f4, $f0, $f2
    CHECK_F $f4, 0x3F2AAAAB, 14         // 0.6666667, inexact
    CHECK_FCSR 0x00001004, 15           // Cause I, Flag I
    mov.s $f6, $f2                      // MOV.S leaves FCSR alone
    CHECK_F $f6, 0x40100000, 16
    CHECK_FCSR 0x00001004, 17
    neg.s $f6, $f0
    CHECK_F $f6, 0xBFC00000, 18
    CHECK_FCSR 0x00000004, 19           // Cause cleared, Flags kept
    abs.s $f8, $f6
    CHECK_F $f8, 0x3FC00000, 20
    // lwc1 then an operation that reads it at once
    li    $t0, 0x40400000               // 3.0
    sw    $t0, 8($s0)
    lwc1  $f6, 8($s0)
    add.s $f8, $f6, $f6
    CHECK_F $f8, 0x40C00000, 21         // 6.0

    // Rounding modes
    PUTF  $f0, 0x3F800000               // 1.0
    PUTF  $f2, 0x40400000               // 3.0
    SET_FCSR 1                          // RZ
    div.s $f4, $f0, $f2
    CHECK_F $f4, 0x3EAAAAAA, 22
    PUTF  $f0, 0xC0200000               // -2.5
    SET_FCSR 0
    cvt.w.s $f4, $f0
    CHECK_F $f4, 0xFFFFFFFE, 23         // RN: ties to even
    SET_FCSR 2
    cvt.w.s $f4, $f0
    CHECK_F $f4, 0xFFFFFFFE, 24         // RP
    SET_FCSR 3
    cvt.w.s $f4, $f0
    CHECK_F $f4, 0xFFFFFFFD, 25         // RM
    CHECK_FCSR 0x00001007, 26
    SET_FCSR 0
    PUTF  $f0, 16777217
    cvt.s.w $f4, $f0
    CHECK_F $f4, 0x4B800000, 27         // 16777216, inexact

    // Compares and BC1
    PUTF  $f0, 0x3F800000
    PUTF  $f2, 0x40400000
    c.lt.s $f0, $f2
    bc1t  1f
    nop
    b     fail
    addiu $k1, $zero, 30
1:  CHECK_FCSR 0x00800004, 31           // C set (Flags from the earlier I)
    c.eq.s $f0, $f2
    bc1f  2f
    nop
    b     fail
    addiu $k1, $zero, 32
2:  CHECK_FCSR 0x00000004, 33

    // IEEE defaults, untrapped
    SET_FCSR 0
    PUTF  $f2, 0
    div.s $f4, $f0, $f2                 // 1/0
    CHECK_F $f4, 0x7F800000, 34
    CHECK_FCSR 0x00008020, 35           // Cause Z, Flag Z
    PUTF  $f0, 0x7F61B1E6               // 3e38
    mul.s $f4, $f0, $f0
    CHECK_F $f4, 0x7F800000, 36
    CHECK_FCSR 0x00005034, 37           // Cause O I, Flags Z O I
    SET_FCSR 0
    PUTF  $f0, 0x7FBFFFFF               // quiet NaN
    PUTF  $f2, 0x3F800000
    add.s $f4, $f2, $f0
    CHECK_F $f4, 0x7FBFFFFF, 38
    CHECK_FCSR 0, 39

    // ── Unimplemented, SR.IEc clear: no trap ──
.macro UNIMP_CASE id
    CHECK_F $f4, 0x55555555, \id
    CHECK_FCSR 0x00020000, \id + 1
    mfc0  $t2, $13
    nop
    andi  $t2, $t2, 0x2000
    CHECK $t2, 0x2000, \id + 2
    SET_FCSR 0
    PUTF  $f4, 0x55555555
.endm
    PUTF  $f4, 0x55555555
    PUTF  $f0, 0x00000001               // denormal
    PUTF  $f2, 0x3F800000
    add.s $f4, $f0, $f2
    UNIMP_CASE 40
    PUTF  $f0, 0x1C800000               // 2^-70: the square is tiny
    mul.s $f4, $f0, $f0
    UNIMP_CASE 43
    PUTF  $f0, 0x7FC00000               // signalling NaN
    add.s $f4, $f0, $f2
    UNIMP_CASE 46
    PUTF  $f0, 0x7F800000               // inf - inf
    sub.s $f4, $f0, $f0
    UNIMP_CASE 49
    .word 0x46000104                    // sqrt.s $f4, $f0 (MIPS II)
    UNIMP_CASE 52
    .word 0x4600010C                    // round.w.s $f4, $f0 (MIPS II; doubles: fpa_double.S)
    UNIMP_CASE 55
    PUTF  $f0, 0x3F800000
    .word 0x46000940                    // add.s $f5, $f1, $f0: odd registers
    UNIMP_CASE 58
    .word 0x45020003                    // bc1 with rt = 2: no branch
    nop
    b     3f
    nop
    b     fail
    addiu $k1, $zero, 61
3:  UNIMP_CASE 62
    li    $t3, 0x7777
    .word 0x446B2000                    // mfhc1 $t3, $f4
    nop
    CHECK $t3, 0x7777, 65
    UNIMP_CASE 66
    PUTF  $f0, 0xFFC00000               // signalling NaN: NEG.S is invalid too
    neg.s $f4, $f0
    UNIMP_CASE 100
    PUTF  $f0, 0x80000001               // denormal
    abs.s $f4, $f0
    UNIMP_CASE 103
    PUTF  $f0, 0x00C00000               // 1.5 x 2^-126 - 2^-126 = 2^-127: exact but tiny
    PUTF  $f2, 0x00800000
    sub.s $f4, $f0, $f2
    UNIMP_CASE 106
    PUTF  $f0, 0x00000001               // denormal compare operand: C stays clear
    PUTF  $f2, 0x3F800000
    c.olt.s $f0, $f2
    UNIMP_CASE 109
    PUTF  $f0, 0x7FBFFFFF               // quiet NaN in a signalling compare (C.LT)
    c.lt.s $f0, $f2
    UNIMP_CASE 112
    PUTF  $f0, 0x7F800000               // CVT.W.S of inf
    cvt.w.s $f4, $f0
    UNIMP_CASE 115
    PUTF  $f0, 0x4F000000               // CVT.W.S of 2^31: out of range
    cvt.w.s $f4, $f0
    UNIMP_CASE 118
    PUTF  $f0, 0x00400000               // CVT.W.S of a denormal
    cvt.w.s $f4, $f0
    UNIMP_CASE 121
    PUTF  $f0, 0
    PUTF  $f2, 0x7F800000               // 0 x inf
    mul.s $f4, $f0, $f2
    UNIMP_CASE 124
    PUTF  $f2, 0                        // 0 / 0
    div.s $f4, $f0, $f2
    UNIMP_CASE 127
    PUTF  $f0, 0x1C800001               // (1 + 2^-23) x 2^-70: the square is tiny and inexact
    mul.s $f4, $f0, $f0
    UNIMP_CASE 154
    PUTF  $f0, 0x17800000               // 2^-80: the square, 2^-160, rounds to zero
    mul.s $f4, $f0, $f0
    UNIMP_CASE 157
    CHECK_LOG EXC_COUNT, 0, 69

    // ── SR.IEc and IM5 set: the FPA's interrupt is taken at the operation ──
    li    $t0, SR_FPA_IE
    mtc0  $t0, $12
    nop
    PUTF  $f0, 0x00000001               // denormal
    SET_RESUME after1
op1: add.s $f4, $f0, $f2
    b     fail
    addiu $k1, $zero, 70
after1:
    CHECK_LOG EXC_COUNT, 1, 71
    CHECK_LOG EXC_CAUSE, 0x00000000, 72 // ExcCode 0 (Int); IP5 was cleared by the stub
    CHECK_LOG_ADDR EXC_EPC, op1, 73
    CHECK_LOG FPA_FCSR, 0x00020000, 74
    CHECK_FCSR 0, 75                    // the stub cleared Cause
    CHECK_F $f4, 0x55555555, 76
    // An enabled Z traps; Flags stay clear
    SET_FCSR 0x00000400
    PUTF  $f0, 0x3F800000
    PUTF  $f2, 0
    SET_RESUME after2
op2: div.s $f4, $f0, $f2
    b     fail
    addiu $k1, $zero, 77
after2:
    CHECK_LOG EXC_COUNT, 2, 78
    CHECK_LOG_ADDR EXC_EPC, op2, 79
    CHECK_LOG FPA_FCSR, 0x00008400, 80
    CHECK_F $f4, 0x55555555, 81
    // An enabled I traps in a taken branch's delay slot: BD and BT, EPC = the branch
    SET_FCSR 0x00000080
    PUTF  $f2, 0x40400000
    SET_RESUME after3
br3: beq  $zero, $zero, tgt3
op3: div.s $f4, $f0, $f2               // 1/3
    b     fail
    addiu $k1, $zero, 82
tgt3: b   fail
    addiu $k1, $zero, 83
after3:
    CHECK_LOG EXC_COUNT, 3, 84
    CHECK_LOG EXC_CAUSE, 0xC0000000, 85
    CHECK_LOG_ADDR EXC_EPC, br3, 86
    CHECK_LOG FPA_FCSR, 0x00001080, 87
    CHECK_F $f4, 0x55555555, 88
    // CTC1 raising the interrupt does not trap itself; it is taken soon after
    SET_FCSR 0x00020000                 // Cause.E
    nop
    nop
    nop
ctc_done:
    CHECK_LOG EXC_COUNT, 4, 89
    CHECK_LOG EXC_CAUSE, 0x00000000, 90
    CHECK_EPC_IN ctc_done - 16, ctc_done, 91
    CHECK_FCSR 0, 92
    // With Enable.V set, an invalid operation traps V instead: NEG.S of a signalling NaN
    SET_FCSR 0x00000800
    PUTF  $f0, 0xFFC00000
    SET_RESUME after5
op5: neg.s $f4, $f0
    b     fail
    addiu $k1, $zero, 130
after5:
    CHECK_LOG EXC_COUNT, 5, 131
    CHECK_LOG_ADDR EXC_EPC, op5, 132
    CHECK_LOG FPA_FCSR, 0x00010800, 133
    CHECK_F $f4, 0x55555555, 134
    // ...a compare of a signalling NaN (C keeps its value)...
    SET_FCSR 0x00800800
    SET_RESUME after6
op6: c.eq.s $f0, $f2
    b     fail
    addiu $k1, $zero, 135
after6:
    CHECK_LOG EXC_COUNT, 6, 136
    CHECK_LOG_ADDR EXC_EPC, op6, 137
    CHECK_LOG FPA_FCSR, 0x00810800, 138
    // ...and CVT.W.S of a NaN
    SET_FCSR 0x00000800
    PUTF  $f0, 0x7FBFFFFF
    SET_RESUME after7
op7: cvt.w.s $f4, $f0
    b     fail
    addiu $k1, $zero, 139
after7:
    CHECK_LOG EXC_COUNT, 7, 140
    CHECK_LOG_ADDR EXC_EPC, op7, 141
    CHECK_LOG FPA_FCSR, 0x00010800, 142
    CHECK_F $f4, 0x55555555, 143
    // An enabled O traps with Cause O and I
    SET_FCSR 0x00000200
    PUTF  $f0, 0x7F61B1E6               // 3e38
    SET_RESUME after8
op8: mul.s $f4, $f0, $f0
    b     fail
    addiu $k1, $zero, 144
after8:
    CHECK_LOG EXC_COUNT, 8, 145
    CHECK_LOG_ADDR EXC_EPC, op8, 146
    CHECK_LOG FPA_FCSR, 0x00005200, 147
    CHECK_F $f4, 0x55555555, 148
    // Raised while SR.IEc is clear, the interrupt is taken once it is set
    li    $t0, SR_FPA
    mtc0  $t0, $12
    nop
    PUTF  $f0, 0x00000001               // denormal: E
    add.s $f4, $f0, $f2
    CHECK_LOG EXC_COUNT, 8, 149
    li    $t0, SR_FPA_IE
    mtc0  $t0, $12
    nop
    nop
    nop
ie_done:
    CHECK_LOG EXC_COUNT, 9, 150
    CHECK_EPC_IN ie_done - 16, ie_done, 151
    CHECK_LOG FPA_FCSR, 0x00020200, 152
    CHECK_F $f4, 0x55555555, 153
    li    $t0, SR_FPA
    mtc0  $t0, $12
    nop

    END_TEST
