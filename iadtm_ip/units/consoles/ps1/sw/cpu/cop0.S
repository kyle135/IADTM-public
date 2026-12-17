// Author: Kyle D. Gilsdorf
//---------------------------------------------------------------------------------------
// cop0.S - Gate 3: COP0 register behavior
//
//   * PRId reads 0x00000002 on the PS1's CW33300.
//   * SR bits 6-7, 23-24 and 26-27 read as zero; CU0-3, BEV and IM read back. (TS, PE,
//     CM, PZ, RE, IsC and SwC are left alone: their effects or write rules are not
//     checked here.)
//   * MTC0 to Cause changes only IP0/IP1; EPC and BadVAddr ignore MTC0.
//   * MFC0 has a delay slot: the next instruction still sees the old register.
//---------------------------------------------------------------------------------------
#include "ps1_cpu_test.inc"
#include "ps1_cpu_exc.inc"

_start:
    j     main
    nop

    .org  0x180
    EXC_HANDLER

main:
    EXC_INIT

    // PRId
    mfc0  $t0, $15
    nop
    CHECK $t0, 0x00000002, 1

    // SR: writable fields read back, the zero fields stay zero
    li    $t0, 0xFDC0FFC0
    mtc0  $t0, $12
    nop
    mfc0  $t1, $12
    nop
    CHECK $t1, 0xF040FF00, 2
    li    $t0, 0x00400000
    mtc0  $t0, $12
    nop
    mfc0  $t1, $12
    nop
    CHECK $t1, 0x00400000, 3

    // Cause: only IP0/IP1 take a write (SR.IEc is clear, so no interrupt follows)
syscall_cause:
    syscall                          // leaves ExcCode 8 in Cause
    li    $t0, 0xFFFFFFFF
    mtc0  $t0, $13
    nop
    mfc0  $t1, $13
    nop
    CHECK $t1, 0x00000320, 10
    mtc0  $zero, $13
    nop
    mfc0  $t1, $13
    nop
    CHECK $t1, 0x00000020, 11

    // EPC and BadVAddr ignore MTC0
    li    $s0, DATA1
    lw    $t2, 3($s0)                // AdEL: BadVAddr = DATA1 + 3, EPC = here
    li    $t0, 0x12345678
    mtc0  $t0, $14
    mtc0  $t0, $8
    nop
    mfc0  $t1, $8
    mfc0  $t2, $14
    nop
    CHECK $t1, DATA1 + 3, 12
    lui   $t8, 0xA000
    lw    $t3, EXC_EPC($t8)
    nop
    bne   $t2, $t3, fail
    addiu $k1, $zero, 13

    // MFC0 delay slot
    li    $t0, 0x7777
    mfc0  $t0, $15
    addu  $t1, $t0, $zero            // old $t0
    addu  $t2, $t0, $zero            // PRId
    CHECK $t1, 0x7777, 20
    CHECK $t2, 0x00000002, 21
    li    $t0, 0x8888
    mfc0  $t0, $12
    mfc0  $t3, $15                   // a second MFC0 in the first's delay slot
    addu  $t1, $t0, $zero            // SR
    CHECK $t1, 0x00400000, 22
    CHECK $t3, 0x00000002, 23

    CHECK_LOG EXC_COUNT, 2, 30

    END_TEST
