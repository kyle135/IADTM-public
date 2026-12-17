// Author: Kyle D. Gilsdorf
//---------------------------------------------------------------------------------------
// branch.S - Gate 1: every branch and jump form, taken and not taken, with delay slots
//
// Each case clears $t9, branches over one instruction that adds 0x100, and runs a delay
// slot that adds 1: a taken branch leaves 1, a branch not taken leaves 0x101. BLTZAL and
// BGEZAL write $31 whether or not they branch. Operands sit on the sign boundaries,
// and some come straight from the instruction before the branch (forwarding into the
// compare).
//---------------------------------------------------------------------------------------
#include "ps1_cpu_test.inc"

.macro TAKEN id, op, args:vararg
    move  $t9, $zero
    \op   \args, 1f
    addiu $t9, $t9, 1
    addiu $t9, $t9, 0x100
1:  CHECK $t9, 1, \id
.endm

.macro NOT_TAKEN id, op, args:vararg
    move  $t9, $zero
    \op   \args, 1f
    addiu $t9, $t9, 1
    addiu $t9, $t9, 0x100
1:  CHECK $t9, 0x101, \id
.endm

_start:
    li    $s0, 0x80000000             // most negative
    li    $s1, 0xFFFFFFFF             // -1
    li    $s2, 1
    li    $s3, 0x7FFFFFFF             // most positive
    li    $s4, 0xFFFFFFFF

    // BEQ / BNE
    TAKEN      1, beq, $s1, $s4
    NOT_TAKEN  2, beq, $s1, $s2
    TAKEN      3, beq, $zero, $zero
    TAKEN      4, bne, $s0, $s3
    NOT_TAKEN  5, bne, $s1, $s4
    NOT_TAKEN  6, bne, $zero, $zero

    // BLEZ / BGTZ
    TAKEN     10, blez, $s0
    TAKEN     11, blez, $s1
    TAKEN     12, blez, $zero
    NOT_TAKEN 13, blez, $s2
    NOT_TAKEN 14, blez, $s3
    NOT_TAKEN 15, bgtz, $s0
    NOT_TAKEN 16, bgtz, $s1
    NOT_TAKEN 17, bgtz, $zero
    TAKEN     18, bgtz, $s2
    TAKEN     19, bgtz, $s3

    // BLTZ / BGEZ
    TAKEN     20, bltz, $s0
    TAKEN     21, bltz, $s1
    NOT_TAKEN 22, bltz, $zero
    NOT_TAKEN 23, bltz, $s2
    NOT_TAKEN 24, bltz, $s3
    NOT_TAKEN 25, bgez, $s0
    NOT_TAKEN 26, bgez, $s1
    TAKEN     27, bgez, $zero
    TAKEN     28, bgez, $s2
    TAKEN     29, bgez, $s3

    // BLTZAL / BGEZAL link to the instruction after the delay slot, taken or not
    li    $ra, 0
    move  $t9, $zero
    bltzal $s0, 1f
    addiu $t9, $t9, 1
link30:
    addiu $t9, $t9, 0x100
1:  CHECK $t9, 1, 30
    CHECK_ADDR $ra, link30, 31
    li    $ra, 0
    move  $t9, $zero
    bltzal $s2, 1f
    addiu $t9, $t9, 1
link32:
    addiu $t9, $t9, 0x100
1:  CHECK $t9, 0x101, 32
    CHECK_ADDR $ra, link32, 33
    li    $ra, 0
    move  $t9, $zero
    bgezal $zero, 1f
    addiu $t9, $t9, 1
link34:
    addiu $t9, $t9, 0x100
1:  CHECK $t9, 1, 34
    CHECK_ADDR $ra, link34, 35
    li    $ra, 0
    move  $t9, $zero
    bgezal $s1, 1f
    addiu $t9, $t9, 1
link36:
    addiu $t9, $t9, 0x100
1:  CHECK $t9, 0x101, 36
    CHECK_ADDR $ra, link36, 37

    // Branch operands produced by the instruction just before the branch, and two
    // instructions before it
    li    $t0, 5
    addiu $t1, $t0, -5
    move  $t9, $zero
    beq   $t1, $zero, 2f
    addiu $t9, $t9, 1
    addiu $t9, $t9, 0x100
2:  CHECK $t9, 1, 40
    addiu $t1, $zero, -1
    nop
    move  $t9, $zero
    bgez  $t1, 2f
    addiu $t9, $t9, 1
    addiu $t9, $t9, 0x100
2:  CHECK $t9, 0x101, 41
    lui   $t2, 0x8000
    move  $t9, $zero
    bltz  $t2, 2f
    addiu $t9, $t9, 1
    addiu $t9, $t9, 0x100
2:  CHECK $t9, 1, 42

    // The delay slot overwrites the branch's own operand: the compare already used the
    // old value
    li    $t0, 3
    li    $t1, 3
    move  $t9, $zero
    beq   $t0, $t1, 2f
    addiu $t0, $t0, 1
    addiu $t9, $t9, 0x100
2:  CHECK $t9, 0, 43
    CHECK $t0, 4, 44

    // Backward branch: count a loop of five iterations
    li    $t0, 5
    move  $t1, $zero
3:  addiu $t0, $t0, -1
    bne   $t0, $zero, 3b
    addiu $t1, $t1, 1
    CHECK $t1, 5, 50
    CHECK $t0, 0, 51

    // J / JAL
    move  $t9, $zero
    j     4f
    addiu $t9, $t9, 1
    addiu $t9, $t9, 0x100
4:  CHECK $t9, 1, 60
    move  $t9, $zero
    jal   5f
    addiu $t9, $t9, 1
jal_return:
    addiu $t9, $t9, 0x100
5:  CHECK $t9, 1, 61
    CHECK_ADDR $ra, jal_return, 62

    // JAL's delay slot sees the new $31
    jal   6f
    move  $t3, $ra
jal_return2:
    nop
6:  CHECK_ADDR $t3, jal_return2, 63

    // JR forward and backward
    la    $t4, 7f
    move  $t9, $zero
    jr    $t4
    addiu $t9, $t9, 1
    addiu $t9, $t9, 0x100
7:  CHECK $t9, 1, 70
    b     8f
    nop
jr_back:
    jr    $t5
    addiu $t9, $t9, 2
8:  la    $t5, 9f
    la    $t6, jr_back
    move  $t9, $zero
    jr    $t6
    nop
9:  CHECK $t9, 2, 71

    // JALR with an explicit link register and with $31
    la    $t4, 10f
    move  $t9, $zero
    jalr  $t7, $t4
    addiu $t9, $t9, 1
jalr_return:
    addiu $t9, $t9, 0x100
10: CHECK $t9, 1, 80
    CHECK_ADDR $t7, jalr_return, 81
    la    $t4, 11f
    jalr  $t4
    nop
jalr_return2:
    nop
11: CHECK_ADDR $ra, jalr_return2, 82

    // JALR into a subroutine that returns through $31
    la    $t4, subroutine
    li    $v0, 0
    jalr  $t4
    li    $a0, 41
    CHECK $v0, 42, 83

    END_TEST

subroutine:
    jr    $ra
    addiu $v0, $a0, 1
