// Author: Kyle D. Gilsdorf
//---------------------------------------------------------------------------------------
// load_delay.S - Gate 1: the R3000A load delay slot
//
// The PS1's R3000A does not interlock loads: the instruction after a load reads the
// target register's old value (psx-spx, "CPU Load/Store Opcodes"); the loaded value is
// there one instruction later. mips32_1 interlocks in its default build; its R3000A
// mode, which ps1_cpu uses, has the delay slot (as aoR3000's LOAD_DELAY_SLOT option did
// before it, BUG-044). Cases cover every way
// the delay-slot instruction can read the register, a write to it in the delay slot,
// and two loads to it in a row.
//
// Where the hardware's timing leaves room for doubt (two loads to one register, and
// the LWL/LWR pair, both read in the second load's delay slot) the expected values are
// DuckStation's: a load in another load's delay slot cancels the first, so the next
// instruction sees the value from before both.
//---------------------------------------------------------------------------------------
#include "ps1_cpu_test.inc"

_start:
    li    $s0, DATA1
    li    $t0, 0x1111
    sw    $t0, 0($s0)
    li    $t0, 0x2222
    sw    $t0, 4($s0)
    addiu $t0, $s0, 32
    sw    $t0, 12($s0)               // a pointer to 32($s0)
    li    $t0, 0x3333
    sw    $t0, 32($s0)
    la    $t0, jr_new
    sw    $t0, 16($s0)               // a code address to load

    // ALU reads through rs and rt
    li    $t1, 0xAAAA
    lw    $t1, 0($s0)
    addu  $t2, $t1, $zero            // delay slot: old
    addu  $t3, $t1, $zero            // after: new
    CHECK $t2, 0xAAAA, 1
    CHECK $t3, 0x1111, 2
    li    $t1, 5
    lw    $t1, 4($s0)
    subu  $t2, $zero, $t1            // rt in the delay slot
    CHECK $t2, 0xFFFFFFFB, 3
    li    $t1, 7
    lbu   $t1, 1($s0)                // sub-word loads behave the same
    sll   $t2, $t1, 4
    CHECK $t2, 0x70, 4
    CHECK $t1, 0x11, 5

    // Store data
    li    $t1, 0xBBBB
    lw    $t1, 0($s0)
    sw    $t1, 8($s0)
    lw    $t2, 8($s0)
    nop
    CHECK $t2, 0xBBBB, 10

    // Address base
    move  $t4, $s0
    lw    $t4, 12($s0)               // $t4 becomes the pointer to 32($s0)
    lw    $t5, 0($t4)                // still uses the old base, $s0
    lw    $t6, 0($t4)                // the new base
    nop
    CHECK $t5, 0x1111, 11
    CHECK $t6, 0x3333, 12

    // Branch operand
    move  $t1, $zero
    lw    $t1, 0($s0)
    beq   $t1, $zero, 1f             // compares the old value: taken
    nop
    b     fail
    addiu $k1, $zero, 13
1:  CHECK $t1, 0x1111, 14

    // JR target
    la    $t6, jr_old
    lw    $t6, 16($s0)               // $t6 becomes jr_new
    jr    $t6                        // jumps to the old $t6
    nop
jr_new:
    b     fail
    addiu $k1, $zero, 15
jr_old:
    CHECK_ADDR $t6, jr_new, 16

    // A load in a branch delay slot, read by the first instruction at the target
    li    $t1, 0x77
    b     2f
    lw    $t1, 0($s0)
    b     fail
    addiu $k1, $zero, 17
2:  addu  $t2, $t1, $zero
    CHECK $t2, 0x77, 18
    CHECK $t1, 0x1111, 19

    // The delay-slot instruction writes the target: its value stays
    lw    $t1, 0($s0)
    addiu $t1, $zero, 5
    addu  $t2, $t1, $zero
    CHECK $t2, 5, 20
    lw    $ra, 0($s0)
    jal   3f                         // JAL's link wins over the load
    nop
jal_link:
    nop
3:  CHECK_ADDR $ra, jal_link, 21

    // Two loads to one register (DuckStation: the first is cancelled)
    li    $t1, 0xCCCC
    lw    $t1, 0($s0)
    lw    $t1, 4($s0)
    addu  $t2, $t1, $zero            // value from before both loads
    addu  $t3, $t1, $zero            // the second load
    CHECK $t2, 0xCCCC, 30
    CHECK $t3, 0x2222, 31

    // LWR then LWL to one register: the LWL merges with the pending LWR result
    li    $t1, 0xDDDD
    lwr   $t1, 1($s0)
    lwl   $t1, 4($s0)
    addu  $t2, $t1, $zero            // value from before the pair
    addu  $t3, $t1, $zero            // the merged word
    CHECK $t2, 0xDDDD, 32
    CHECK $t3, 0x22000011, 33

    // A load into $zero changes nothing
    lw    $zero, 0($s0)
    addu  $t2, $zero, $zero
    CHECK $t2, 0, 34
    CHECK $zero, 0, 35

    END_TEST
