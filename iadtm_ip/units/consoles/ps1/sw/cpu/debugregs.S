// Author: Kyle D. Gilsdorf
//---------------------------------------------------------------------------------------
// debugregs.S - R3000A COP0 debug registers and breakpoints (FEAT-051, R3000A mode)
//
// psx-spx, "COP0 - Debug Registers" (after LSI's LR33300 datasheet, chapter 4), with
// DuckStation (cpu_core.cpp) for the details it leaves open:
//   * BPC (r3), BDA (r5), BDAM (r9) and BPCM (r11) read and write in full; DCIC (r7)
//     through the mask 0xFF80F03F; TAR (r6) ignores MTC0.
//   * MFC0/MTC0 with r0-r2, r4 or r10 is Reserved Instruction. r16-r31 take no
//     exception, even in user mode without CU0 (psx-spx: they read "garbage"; the
//     models read 0).
//   * An execution breakpoint matches when DCIC.DE, DCIC.PCE and DCIC.KD (kernel
//     address) or DCIC.UD (kuseg address) are set and ((PC ^ BPC) & BPCM) == 0; a data
//     breakpoint likewise with DCIC.DAE, DCIC.DR/DW, BDA and BDAM. A match sets DCIC.DB
//     and DCIC.PC (or DCIC.DA and DCIC.R/W). With DCIC.TR it also takes a Break
//     exception (Cause 0x24) at the debug vector, 0xBFC00140 here (SR.BEV), before the
//     instruction acts. An address error beats a data trap.
//   * An exception in the delay slot of a taken branch sets Cause.BT and loads TAR with
//     the branch target; a not-taken branch's slot sets only BD.
//
// The debug vector stub records DCIC, counts the entry and clears DCIC (as psx-spx
// says a handler must) before the logging handler runs; that resumes at EPC + 4, so a
// trapped instruction is skipped and its effect is absent.
//---------------------------------------------------------------------------------------
#include "ps1_cpu_test.inc"
#include "ps1_cpu_exc.inc"

#define DBG_DCIC  0x1020                /* DCIC at the debug vector */
#define DBG_COUNT 0x1024                /* debug-vector entries */
#define USER_OUT  0x1030                /* results stored by user_code */
#define USER_CODE 0x00002000            /* kuseg; copied through 0xA0002000 */

#define DCIC_PC_KD   0x21800000         /* DE, PCE, KD */
#define DCIC_PC_KD_T 0xA1800000         /* ... and TR */
#define DCIC_PC_UD_T 0xC1800000         /* DE, PCE, UD, TR */
#define DCIC_DR_KD   0x26800000         /* DE, DAE, DR, KD */
#define DCIC_DR_KD_T 0xA6800000
#define DCIC_DW_KD_T 0xAA800000         /* DE, DAE, DW, KD, TR */
#define DCIC_DR_UD_T 0xC6800000         /* DE, DAE, DR, UD, TR */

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
    mtc0  $zero, $9
    mtc0  $zero, $11

    // ── Read and write ──
    SET_COP0 $7, 0xFFFFFFFF            // BPCM and BDAM are 0: nothing can match
    CHECK_COP0 $7, 0xFF80F03F, 1
    mtc0  $zero, $7
    CHECK_COP0 $7, 0x00000000, 2
    SET_COP0 $3, 0x12345678
    SET_COP0 $5, 0x9ABCDEF0
    SET_COP0 $9, 0x0F0F0F0F
    SET_COP0 $11, 0xF0F0F0F0
    SET_COP0 $6, 0xFFFFFFFF            // TAR: read-only
    CHECK_COP0 $3, 0x12345678, 3
    CHECK_COP0 $5, 0x9ABCDEF0, 4
    CHECK_COP0 $9, 0x0F0F0F0F, 5
    CHECK_COP0 $11, 0xF0F0F0F0, 6
    CHECK_COP0 $6, 0x00000000, 7
    mtc0  $zero, $9
    mtc0  $zero, $11

    // ── No such register: Reserved Instruction ──
    li    $t2, 0x5555
ri1: mfc0 $t2, $0
    nop
ri2: mfc0 $t2, $4
    nop
ri3: mtc0 $t2, $10
ri4: mfc0 $t2, $2
    nop
    CHECK $t2, 0x5555, 10
    CHECK_LOG EXC_COUNT, 4, 11
    CHECK_LOG EXC_CAUSE, 0x00000028, 12
    CHECK_LOG_ADDR EXC_EPC, ri4, 13

    // ── r16-r31: no exception ──
    li    $t2, 0x5555
    mfc0  $t2, $16
    nop
    CHECK $t2, 0, 14
    mtc0  $t2, $31
    CHECK_LOG EXC_COUNT, 4, 15

    // ── Execution breakpoint, no trap: status only ──
    SET_COP0_ADDR $3, bp_a
    SET_COP0 $11, 0xFFFFFFFF
    SET_COP0 $7, DCIC_PC_KD
    li    $t1, 0
bp_a: addiu $t1, $t1, 1
    CHECK $t1, 1, 20
    CHECK_COP0 $7, 0x21800003, 21

    // A kernel PC needs KD: UD alone does not match
    mtc0  $zero, $7
    SET_COP0_ADDR $3, bp_b
    SET_COP0 $7, DCIC_PC_UD_T
bp_b: addiu $t1, $t1, 1
    CHECK $t1, 2, 22
    CHECK_COP0 $7, DCIC_PC_UD_T, 23

    // ── Execution breakpoint with TR: the instruction right after the MTC0 traps ──
    mtc0  $zero, $7
    SET_COP0_ADDR $3, bp_c
    SET_COP0 $7, DCIC_PC_KD_T
bp_c: addiu $t1, $t1, 1                 // skipped
    CHECK $t1, 2, 24
    CHECK_LOG DBG_COUNT, 1, 25
    CHECK_LOG DBG_DCIC, 0xA1800003, 26
    CHECK_LOG EXC_CAUSE, 0x00000024, 27
    CHECK_LOG_ADDR EXC_EPC, bp_c, 28
    CHECK_LOG EXC_COUNT, 5, 29
    CHECK_COP0 $7, 0, 30                // cleared by the stub

    // BPCM selects the bits compared: BPC names a word inside a 16-byte block, and the
    // first instruction of the block traps
    SET_COP0_ADDR $3, bp_d_in
    SET_COP0 $11, 0xFFFFFFF0
    SET_COP0 $7, DCIC_PC_KD_T
    .balign 16
bp_d: addiu $t1, $t1, 1                 // skipped
bp_d_in:
    addiu $t1, $t1, 1
    CHECK $t1, 3, 31
    CHECK_LOG DBG_COUNT, 2, 32
    CHECK_LOG_ADDR EXC_EPC, bp_d, 33
    SET_COP0 $11, 0xFFFFFFFF

    // ── Delay slot of a taken branch: BD, BT and TAR ──
    SET_COP0_ADDR $3, slot1
    SET_RESUME after_slot1
    SET_COP0 $7, DCIC_PC_KD_T
br1: beq  $zero, $zero, tgt1
slot1: addiu $t1, $t1, 1                // traps
    b     fail
    addiu $k1, $zero, 40
tgt1: b   fail
    addiu $k1, $zero, 41
after_slot1:
    CHECK $t1, 3, 42
    CHECK_LOG DBG_COUNT, 3, 43
    CHECK_LOG EXC_CAUSE, 0xC0000024, 44
    CHECK_LOG_ADDR EXC_EPC, br1, 45
    mfc0  $t2, $6
    nop
    CHECK_ADDR $t2, tgt1, 46

    // Delay slot of a branch not taken: BD only; TAR keeps its value
    SET_COP0_ADDR $3, slot2
    SET_RESUME after_slot2
    SET_COP0 $7, DCIC_PC_KD_T
br2: bne  $zero, $zero, fail
slot2: addiu $t1, $t1, 1                // traps
    b     fail
    addiu $k1, $zero, 47
after_slot2:
    CHECK $t1, 3, 48
    CHECK_LOG DBG_COUNT, 4, 49
    CHECK_LOG EXC_CAUSE, 0x80000024, 50
    CHECK_LOG_ADDR EXC_EPC, br2, 51
    mfc0  $t2, $6
    nop
    CHECK_ADDR $t2, tgt1, 52

    // ── A trap in a load's delay slot: the load completes ──
    li    $s0, DATA0
    li    $t0, 0x77
    sw    $t0, 0($s0)
    li    $t3, 0x11
    li    $t4, 0
    SET_COP0_ADDR $3, ld_slot
    SET_COP0 $7, DCIC_PC_KD_T
    lw    $t3, 0($s0)
ld_slot: addiu $t4, $zero, 1            // traps
    CHECK $t3, 0x77, 55
    CHECK $t4, 0, 56
    CHECK_LOG DBG_COUNT, 5, 57
    CHECK_LOG_ADDR EXC_EPC, ld_slot, 58
    mtc0  $zero, $11

    // ── Data breakpoints ──
    SET_COP0 $5, DATA0 + 8
    SET_COP0 $9, 0xFFFFFFFC             // the whole word
    li    $t0, 0xAAAA
    sw    $t0, 8($s0)
    // DR without TR: the load reads; status DB, DA, R
    SET_COP0 $7, DCIC_DR_KD
    lw    $t1, 8($s0)
    nop
    CHECK $t1, 0xAAAA, 60
    CHECK_COP0 $7, 0x2680000D, 61
    // DR does not match a store
    li    $t0, 0xBBBB
    sw    $t0, 8($s0)
    CHECK_COP0 $7, 0x2680000D, 62
    // DW with TR: a byte store inside the word traps and writes nothing
    SET_COP0 $7, DCIC_DW_KD_T
    li    $t0, 0xCC
dst1: sb  $t0, 9($s0)                   // traps
    lw    $t1, 8($s0)
    nop
    CHECK $t1, 0xBBBB, 63
    CHECK_LOG DBG_COUNT, 6, 64
    CHECK_LOG DBG_DCIC, 0xAA800015, 65
    CHECK_LOG EXC_CAUSE, 0x00000024, 66
    CHECK_LOG_ADDR EXC_EPC, dst1, 67
    // DR with TR: the load traps and leaves its register alone
    SET_COP0 $7, DCIC_DR_KD_T
    li    $t1, 0x5555
dld1: lw  $t1, 8($s0)                   // traps
    nop
    CHECK $t1, 0x5555, 68
    CHECK_LOG DBG_COUNT, 7, 69
    CHECK_LOG DBG_DCIC, 0xA680000D, 70
    // Outside the mask: no match
    SET_COP0 $7, DCIC_DR_KD_T
    lw    $t1, 12($s0)
    nop
    CHECK_COP0 $7, DCIC_DR_KD_T, 71
    // A misaligned load that matches: AdEL wins, the status bits are still set
dld2: lw  $t1, 10($s0)                  // AdEL
    nop
    CHECK_LOG DBG_COUNT, 7, 72
    CHECK_LOG EXC_CAUSE, 0x00000010, 73
    CHECK_LOG_ADDR EXC_EPC, dld2, 74
    CHECK_LOG EXC_BADV, DATA0 + 10, 75
    CHECK_COP0 $7, 0xA680000D, 76
    // A kuseg address needs UD: KD alone does not match
    li    $s1, DATA0 & 0x1FFFFFFF
    SET_COP0 $5, (DATA0 & 0x1FFFFFFF) + 8
    SET_COP0 $7, DCIC_DR_KD_T
    lw    $t1, 8($s1)
    nop
    CHECK $t1, 0xBBBB, 77
    CHECK_COP0 $7, DCIC_DR_KD_T, 78
    SET_COP0 $7, DCIC_DR_UD_T
    li    $t1, 0x5555
dld3: lw  $t1, 8($s1)                   // traps
    nop
    CHECK $t1, 0x5555, 79
    CHECK_LOG DBG_COUNT, 8, 80
    CHECK_LOG DBG_DCIC, 0xC680000D, 81
    CHECK_LOG_ADDR EXC_EPC, dld3, 82
    CHECK_LOG EXC_COUNT, 13, 83
    mtc0  $zero, $9

    // ── User mode: r16-r31 without CU0, and an execution breakpoint on kuseg code ──
    COPY_WORDS user_code, 0xA0000000 + USER_CODE, (user_code_end - user_code) / 4
    SET_COP0 $3, USER_CODE + (ubp - user_code)
    SET_COP0 $11, 0xFFFFFFFF
    SET_COP0 $7, DCIC_PC_UD_T
    li    $t0, 0x00400008               // KUp: RFE drops into user mode
    mtc0  $t0, $12
    li    $t0, USER_CODE
    jr    $t0
    rfe
kernel_return:
    CHECK_LOG EXC_COUNT, 15, 90
    CHECK_LOG EXC_CAUSE, 0x00000010, 91 // the fetch of kernel_return in user mode
    CHECK_LOG DBG_COUNT, 9, 92
    CHECK_LOG DBG_DCIC, 0xC1800003, 93
    lui   $t8, 0xA000
    lw    $t1, USER_OUT($t8)
    lw    $t2, USER_OUT + 4($t8)
    lw    $t3, USER_OUT + 8($t8)
    nop
    CHECK $t1, 0, 94                    // MFC0 r16 in user mode
    CHECK $t2, 0x00000024, 95           // the breakpoint's Cause
    CHECK $t3, 0, 96                    // the trapped instruction did not run
    CHECK_COP0 $12, 0x00400000, 97      // back in kernel mode

    END_TEST

// Copied to kuseg 0x00002000 and run in user mode (SR.CU0 clear)
user_code:
    li    $t2, 0x5555
    mfc0  $t2, $16                      // no CpU
    mtc0  $t2, $17                      // no CpU
    sw    $t2, USER_OUT($zero)
    li    $t3, 0
ubp: addiu $t3, $t3, 1                  // traps (UD); skipped
    lw    $t5, EXC_CAUSE($zero)
    sw    $t3, USER_OUT + 8($zero)
    sw    $t5, USER_OUT + 4($zero)
    li    $t5, 0x00400000               // the handler leaves with this SR
    sw    $t5, EXC_NEWSR($zero)
    la    $t5, kernel_return
    sw    $t5, EXC_RESUME($zero)
    jr    $t5                           // fetching kernel_return in user mode: AdEL
    nop
user_code_end:
