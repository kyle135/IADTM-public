// Author: Kyle D. Gilsdorf
//---------------------------------------------------------------------------------------
// gte_irq.S - interrupts that land on GTE commands, with the BIOS's handler
//
// On a PS1 an interrupt taken at a GTE command finds the command already run, so the
// BIOS's handler looks at the instruction at EPC and returns past it when it is one
// (0x4A or 0x4B in its top byte). A CPU that kills the command instead loses it: the
// program goes on with the last command's results (Silent Hill: one wrong word in a
// polygon, after which the GPU took its list's words for other commands).
//
// Each run raises a software interrupt, waits 0-7 instructions and issues four GPL
// commands with IR0 = 1: MAC1 and IR1 start at 1 and each command doubles them, so after
// the run MAC1 is 16 whatever instruction the interrupt took. The run is made with the
// commands back to back, with NOPs between them, and with one in a branch's delay slot.
//---------------------------------------------------------------------------------------
#include "ps1_cpu_test.inc"
#include "ps1_gte_test.inc"

#define GPL_1     0x0000003E             // sf = 0: MAC1 = MAC1 + IR0 * IR1, IR1 = MAC1

_start:
    j     main
    nop

    .org  0x180
    // The BIOS's test: an interrupt (ExcCode 0) at a GTE command returns past it
    mfc0  $k0, $13
    addiu $s7, $s7, 1                // interrupts taken
    andi  $k0, $k0, 0x7C
    bne   $k0, $zero, 2f             // anything else fails the run below
    mtc0  $zero, $13                 // drop IP0
    mfc0  $k0, $14
    nop
    lw    $t9, 0($k0)
    nop
    srl   $t9, $t9, 24
    andi  $t9, $t9, 0xFE
    li    $t8, 0x4A
    bne   $t9, $t8, 1f
    nop
    addiu $k0, $k0, 4
1:  jr    $k0
    rfe
2:  j     fail
    li    $k1, 99

.macro RUN_START nops
    mtc2  $s1, $25                   // MAC1 = 1
    mtc2  $s1, $9                    // IR1 = 1
    nop
    nop
    mtc0  $s2, $13                   // IP0: the interrupt comes a few instructions on
    .rept \nops
    nop
    .endr
.endm

.macro RUN_END id
    mfc2  $t1, $25
    nop
    CHECK $t1, 16, \id
    addiu $s6, $s6, 1
    CHECK_REG $s7, $s6, \id
.endm

.macro CHECK_REG a, b, id
    li    $k1, \id
    bne   \a, \b, fail
    nop
.endm

main:
    li    $t0, 0x40400101            // CU2, BEV, IM0, IEc
    mtc0  $zero, $13
    mtc0  $t0, $12
    li    $s7, 0
    li    $s6, 0
    li    $s1, 1
    li    $s2, 0x00000100
    mtc2  $s1, $8                    // IR0 = 1
    nop
    nop

    .altmacro
    .set  n, 0
    .rept 8                          // back to back
    RUN_START %n
    GTECMD GPL_1
    GTECMD GPL_1
    GTECMD GPL_1
    GTECMD GPL_1
    RUN_END %(10 + n)
    .set  n, n + 1
    .endr

    .set  n, 0
    .rept 8                          // a NOP after each
    RUN_START %n
    GTECMD GPL_1
    nop
    GTECMD GPL_1
    nop
    GTECMD GPL_1
    nop
    GTECMD GPL_1
    nop
    RUN_END %(20 + n)
    .set  n, n + 1
    .endr

    .set  n, 0
    .rept 8                          // the second in a branch's delay slot
    RUN_START %n
    GTECMD GPL_1
    beq   $zero, $zero, 3f
    GTECMD GPL_1
    j     fail
    nop
3:  GTECMD GPL_1
    GTECMD GPL_1
    RUN_END %(30 + n)
    .set  n, n + 1
    .endr

    END_TEST
