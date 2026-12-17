// Author: Kyle D. Gilsdorf
//---------------------------------------------------------------------------------------
// trace.S - R3000A COP0 trace break, DCIC.TE (FEAT-051, R3000A mode)
//
// psx-spx ("COP0 - Debug Registers") defines DCIC.TE (bit 28) only as "Break on
// branch/jump/call/etc." and DCIC.T (bit 5) as set on a trace break; DuckStation and
// Mednafen do not implement it, and LSI's LR33300 manual was not available. The core
// and the reference model therefore follow a stated choice, which this program checks:
//   * the instruction after the delay slot of a taken branch or jump (its target) is a
//     trace event; a branch not taken makes none;
//   * with DCIC.DE, DCIC.TE and DCIC.KD (kernel target) or DCIC.UD (kuseg target) it
//     sets DCIC.T and DCIC.DB; with DCIC.TR it also takes a Break exception (Cause 0x24,
//     BD clear) at the debug vector, 0xBFC00140 here (SR.BEV), before the target acts:
//     EPC = the target;
//   * an exception drops a pending event, so a delay slot that traps makes none;
//   * a target whose fetch faults takes its address error, and T is still set.
//
// Any taken jump while TE is armed is an event, the exception handler's own included
// (psx-spx: a handler must disable the trace break first). So each check arms DCIC,
// runs only the code under test, and the debug-vector stub (or the check) clears DCIC
// before the CHECK macros run. The handler resumes at EPC + 4, so a trapped target is
// skipped.
//---------------------------------------------------------------------------------------
#include "ps1_cpu_test.inc"
#include "ps1_cpu_exc.inc"

#define DBG_DCIC  0x1020                /* DCIC at the debug vector */
#define DBG_COUNT 0x1024                /* debug-vector entries */

#define DCIC_TE_KD      0x30800000      /* DE, TE, KD */
#define DCIC_TE_KD_T    0xB0800000      /* ... and TR */
#define DCIC_TE_UD_T    0xD0800000      /* DE, TE, UD, TR */
#define DCIC_PC_TE_KD_T 0xB1800000      /* DE, PCE, TE, KD, TR */

.macro SET_COP0 reg, value
    li    $t0, \value
    mtc0  $t0, \reg
.endm

.macro SET_COP0_ADDR reg, label
    la    $t0, \label
    mtc0  $t0, \reg
.endm

.macro CHECK_COP0 reg, value, id
    mfc0  $t2, \reg
    nop
    CHECK $t2, \value, \id
.endm

_start:
    j     main
    nop

    .org  0x140                         // the debug vector while SR.BEV is set
    lui   $k1, 0xA000
    mfc0  $k0, $7
    nop
    sw    $k0, DBG_DCIC($k1)
    mtc0  $zero, $7                     // breakpoints off before anything else runs
    lw    $k0, DBG_COUNT($k1)
    nop
    addiu $k0, $k0, 1
    j     exc_handler
    sw    $k0, DBG_COUNT($k1)

    .org  0x180
    EXC_HANDLER

main:
    EXC_INIT
    sw    $zero, DBG_DCIC($t9)
    sw    $zero, DBG_COUNT($t9)
    mtc0  $zero, $7
    mtc0  $zero, $11

    // ── TE without TR: a taken branch sets T and DB, nothing traps ──
    li    $t1, 0
    SET_COP0 $7, DCIC_TE_KD
    beq   $zero, $zero, t1_tgt
    addiu $t1, $t1, 1                   // the delay slot runs
    addiu $t1, $t1, 100                 // jumped over
t1_tgt:
    addiu $t1, $t1, 2                   // the event: runs
    nop
    mfc0  $t2, $7
    nop
    mtc0  $zero, $7
    CHECK $t1, 3, 1
    CHECK $t2, 0x30800021, 2

    // ── A branch not taken, and straight-line code: no event ──
    SET_COP0 $7, DCIC_TE_KD_T
    bne   $zero, $zero, fail
    nop
    nop
    mfc0  $t2, $7
    nop
    mtc0  $zero, $7
    CHECK $t2, DCIC_TE_KD_T, 3
    CHECK_LOG DBG_COUNT, 0, 4

    // ── TR: a taken BEQ traps at its target, after the delay slot ──
    li    $t1, 0
    SET_COP0 $7, DCIC_TE_KD_T
    beq   $zero, $zero, t3_tgt
    addiu $t1, $t1, 1                   // the delay slot runs
    b     fail
    addiu $k1, $zero, 10
t3_tgt:
    addiu $t1, $t1, 10                  // traps: skipped
    CHECK $t1, 1, 11
    CHECK_LOG DBG_COUNT, 1, 12
    CHECK_LOG DBG_DCIC, 0xB0800021, 13
    CHECK_LOG EXC_CAUSE, 0x00000024, 14 // BD and BT clear
    CHECK_LOG_ADDR EXC_EPC, t3_tgt, 15
    CHECK_COP0 $7, 0, 16                // cleared by the stub

    // ── J ──
    SET_COP0 $7, DCIC_TE_KD_T
    j     t4_tgt
    nop
    b     fail
    addiu $k1, $zero, 20
t4_tgt:
    addiu $t1, $t1, 10                  // traps: skipped
    CHECK $t1, 1, 21
    CHECK_LOG DBG_COUNT, 2, 22
    CHECK_LOG_ADDR EXC_EPC, t4_tgt, 23

    // ── JAL: the routine's first instruction traps; the handler resumes at its JR ──
    SET_COP0 $7, DCIC_TE_KD_T
    jal   routine
    nop
t5_ret:
    CHECK $t1, 1, 30
    CHECK_LOG DBG_COUNT, 3, 31
    CHECK_LOG_ADDR EXC_EPC, routine, 32
    CHECK_ADDR $ra, t5_ret, 33

    // ── JR ──
    la    $t3, t6_tgt
    SET_COP0 $7, DCIC_TE_KD_T
    jr    $t3
    nop
    b     fail
    addiu $k1, $zero, 40
t6_tgt:
    addiu $t1, $t1, 10                  // traps: skipped
    CHECK $t1, 1, 41
    CHECK_LOG DBG_COUNT, 4, 42
    CHECK_LOG_ADDR EXC_EPC, t6_tgt, 43

    // ── JALR ──
    la    $t3, routine
    SET_COP0 $7, DCIC_TE_KD_T
    jalr  $t3
    nop
t7_ret:
    CHECK $t1, 1, 45
    CHECK_LOG DBG_COUNT, 5, 46
    CHECK_LOG_ADDR EXC_EPC, routine, 47
    CHECK_ADDR $ra, t7_ret, 48

    // ── BGEZAL $zero: a REGIMM branch that links, always taken ──
    SET_COP0 $7, DCIC_TE_KD_T
    bgezal $zero, t8_tgt
    nop
t8_ret:
    b     fail
    addiu $k1, $zero, 50
t8_tgt:
    addiu $t1, $t1, 10                  // traps: skipped
    CHECK $t1, 1, 51
    CHECK_LOG DBG_COUNT, 6, 52
    CHECK_LOG_ADDR EXC_EPC, t8_tgt, 53
    CHECK_ADDR $ra, t8_ret, 54

    // ── A kernel target needs KD: UD alone makes no event ──
    SET_COP0 $7, DCIC_TE_UD_T
    beq   $zero, $zero, t9_tgt
    nop
    b     fail
    addiu $k1, $zero, 55
t9_tgt:
    nop
    mfc0  $t2, $7
    nop
    mtc0  $zero, $7
    CHECK $t2, DCIC_TE_UD_T, 56
    CHECK_LOG DBG_COUNT, 6, 57

    // ── A BPC match on the target too: one trap, both status bits ──
    SET_COP0_ADDR $3, t10_tgt
    SET_COP0 $11, 0xFFFFFFFF
    SET_COP0 $7, DCIC_PC_TE_KD_T
    beq   $zero, $zero, t10_tgt
    nop
    b     fail
    addiu $k1, $zero, 60
t10_tgt:
    addiu $t1, $t1, 10                  // traps: skipped
    CHECK $t1, 1, 61
    CHECK_LOG DBG_COUNT, 7, 62
    CHECK_LOG DBG_DCIC, 0xB1800023, 63  // DB, PC and T
    CHECK_LOG_ADDR EXC_EPC, t10_tgt, 64

    // ── A delay slot that traps (BPC) makes no trace event ──
    // Were the event kept, the stub's first instruction would trap again.
    SET_COP0_ADDR $3, t11_slot
    SET_RESUME t11_after
    SET_COP0 $7, DCIC_PC_TE_KD_T
t11_br:
    beq   $zero, $zero, t11_tgt
t11_slot:
    addiu $t1, $t1, 10                  // traps: skipped
    b     fail
    addiu $k1, $zero, 70
t11_tgt:
    b     fail
    addiu $k1, $zero, 71
t11_after:
    mtc0  $zero, $11
    CHECK $t1, 1, 72
    CHECK_LOG DBG_COUNT, 8, 73
    CHECK_LOG DBG_DCIC, 0xB1800003, 74  // DB and PC, no T
    CHECK_LOG EXC_CAUSE, 0xC0000024, 75 // BD and BT
    CHECK_LOG_ADDR EXC_EPC, t11_br, 76
    CHECK_LOG EXC_COUNT, 8, 77

    // ── A target whose fetch faults: AdEL wins, T is still set ──
    // The target is kuseg (UD); the handler's own jumps are kernel addresses, which
    // UD alone ignores, so T can only come from the target.
    SET_RESUME t12_after
    li    $t3, 0x00000002               // misaligned
    SET_COP0 $7, DCIC_TE_UD_T
    jr    $t3
    nop
t12_after:
    mfc0  $t2, $7
    nop
    mtc0  $zero, $7
    CHECK $t2, 0xD0800021, 80
    CHECK_LOG DBG_COUNT, 8, 81
    CHECK_LOG EXC_CAUSE, 0x00000010, 82 // AdEL
    CHECK_LOG EXC_EPC, 0x00000002, 83
    CHECK_LOG EXC_BADV, 0x00000002, 84
    CHECK_LOG EXC_COUNT, 9, 85

    END_TEST

// Reached by JAL and JALR with the trace break armed: its first instruction traps
routine:
    addiu $t1, $t1, 10                  // skipped
    jr    $ra
    nop
