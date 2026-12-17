// Author: Kyle D. Gilsdorf
//---------------------------------------------------------------------------------------
// hazards.S - Gate 1: pipeline forwarding and interlocks with defined MIPS I results
//
// Results feed later instructions at distances 1, 2 and 3 through rs and rt, through the
// store-data and address paths, from loads (distance 2; distance 1, the load delay
// slot, is load_delay.S), from MFHI/MFLO, and from JAL/JALR links. Back-to-back loads
// and stores mix the kseg0 and kseg1 windows.
//---------------------------------------------------------------------------------------
#include "ps1_cpu_test.inc"

_start:
    li    $s0, DATA1
    li    $s1, DATA0

    // ALU -> ALU through rs and rt at distances 1, 2 and 3
    li    $t0, 10
    addiu $t1, $t0, 1
    addu  $t2, $t1, $t1          // distance 1, both operands
    subu  $t3, $t2, $t1          // distance 1 (rs) and 2 (rt)
    addu  $t4, $t0, $t3          // distance 1 (rt), rs from long ago
    xor   $t5, $t2, $t4          // distance 3 (rs) and 1 (rt)
    CHECK $t1, 11, 1
    CHECK $t2, 22, 2
    CHECK $t3, 11, 3
    CHECK $t4, 21, 4
    CHECK $t5, 3, 5

    // The same register rewritten every instruction
    li    $t0, 1
    sll   $t0, $t0, 4
    addiu $t0, $t0, 3
    sll   $t0, $t0, 4
    ori   $t0, $t0, 5
    CHECK $t0, 0x135, 6

    // ALU result as store data and as store address at distance 1
    li    $t0, 0x5EED
    addiu $t1, $t0, 1
    sw    $t1, 0($s0)
    addiu $t6, $s0, 4
    sw    $t1, 0($t6)
    lw    $t2, 0($s0)
    lw    $t3, 4($s0)
    CHECK $t2, 0x5EEE, 10
    CHECK $t3, 0x5EEE, 11

    // Load results used at distance 2 as ALU operand, store data, address and branch
    // operand
    li    $t0, 0x1234
    sw    $t0, 8($s0)
    addiu $t1, $s0, 16
    sw    $t1, 12($s0)
    lw    $t2, 8($s0)
    nop
    addiu $t3, $t2, 1
    CHECK $t3, 0x1235, 20
    lw    $t2, 8($s0)
    nop
    sw    $t2, 16($s0)
    lw    $t4, 16($s0)
    nop
    CHECK $t4, 0x1234, 21
    lw    $t5, 12($s0)           // address of the word at 16($s0)
    nop
    lw    $t6, 0($t5)
    nop
    CHECK $t6, 0x1234, 22
    lw    $t2, 8($s0)
    nop
    bne   $t2, $t0, fail
    addiu $k1, $zero, 23

    // Back-to-back loads to different registers, mixing the windows
    li    $t0, 0xAAAA0001
    li    $t1, 0xBBBB0002
    sw    $t0, 20($s0)
    sw    $t1, 20($s1)
    lw    $t2, 20($s0)
    lw    $t3, 20($s1)
    lw    $t4, 20($s0)
    lw    $t5, 20($s1)
    CHECK $t2, 0xAAAA0001, 30
    CHECK $t3, 0xBBBB0002, 31
    CHECK $t4, 0xAAAA0001, 32
    CHECK $t5, 0xBBBB0002, 33

    // Alternating stores and loads between the windows
    li    $t0, 0x11
    sw    $t0, 24($s1)
    sw    $t0, 24($s0)
    lw    $t2, 24($s1)
    addiu $t0, $t0, 1
    sw    $t0, 24($s1)
    lw    $t3, 24($s0)
    lw    $t4, 24($s1)
    CHECK $t2, 0x11, 34
    CHECK $t3, 0x11, 35
    CHECK $t4, 0x12, 36

    // MFLO / MFHI results at distance 1
    li    $t0, 0x10001
    multu $t0, $t0
    mflo  $t1
    addiu $t2, $t1, 1
    mfhi  $t3
    addiu $t4, $t3, 1
    CHECK $t1, 0x00020001, 40
    CHECK $t2, 0x00020002, 41
    CHECK $t4, 2, 42

    // JALR link register read in the delay slot and at the target
    la    $t0, 2f
    jalr  $t7, $t0
    move  $t8, $t7
jalr_link:
    nop
2:  CHECK_ADDR $t8, jalr_link, 50
    CHECK_ADDR $t7, jalr_link, 51

    // A register written in a branch delay slot, read at the target
    li    $t0, 0
    b     3f
    li    $t0, 0x77
    li    $t0, 0x99
3:  addiu $t1, $t0, 1
    CHECK $t1, 0x78, 52

    // Store data written by the instruction before, to the same word a load reads next
    li    $t0, 0xFACE
    addiu $t1, $t0, 0x100
    sw    $t1, 28($s1)
    lw    $t2, 28($s1)
    nop
    CHECK $t2, 0xFBCE, 53

    END_TEST
