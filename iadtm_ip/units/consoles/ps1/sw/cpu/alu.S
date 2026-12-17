// Author: Kyle D. Gilsdorf
//---------------------------------------------------------------------------------------
// alu.S - Gate 1: register and immediate arithmetic, logic, compares, LUI and $zero
//
// Values sit on the signed and unsigned boundaries. ADD, ADDI and SUB are given operands
// that do not overflow (the overflow trap is Gate 3).
//---------------------------------------------------------------------------------------
#include "ps1_cpu_test.inc"

_start:
    li    $s0, 0x7FFFFFFF
    li    $s1, 1
    li    $s2, 0xFFFFFFFF
    li    $s3, 0x80000000
    li    $s4, 0xF0F0A5A5
    li    $s5, 0x0FF05A5A

    // ADDU / ADD / SUBU / SUB
    addu  $t0, $s0, $s1
    CHECK $t0, 0x80000000, 1
    add   $t0, $s2, $s1
    CHECK $t0, 0, 2
    add   $t0, $s0, $s2
    CHECK $t0, 0x7FFFFFFE, 3
    sub   $t0, $s2, $s2
    CHECK $t0, 0, 4
    sub   $t0, $s3, $s2
    CHECK $t0, 0x80000001, 5
    subu  $t0, $s3, $s1
    CHECK $t0, 0x7FFFFFFF, 6
    subu  $t0, $zero, $s1
    CHECK $t0, 0xFFFFFFFF, 7
    add   $t0, $s3, $s0
    CHECK $t0, 0xFFFFFFFF, 8

    // ADDI / ADDIU: the immediate is sign-extended
    addi  $t0, $s0, -1
    CHECK $t0, 0x7FFFFFFE, 10
    addiu $t0, $s0, 1
    CHECK $t0, 0x80000000, 11
    addi  $t0, $s3, 0x7FFF
    CHECK $t0, 0x80007FFF, 12
    addiu $t0, $zero, -32768
    CHECK $t0, 0xFFFF8000, 13
    addi  $t0, $s2, -32768
    CHECK $t0, 0xFFFF7FFF, 14
    addiu $t0, $s2, 1
    CHECK $t0, 0, 15

    // AND / OR / XOR / NOR
    and   $t0, $s4, $s5
    CHECK $t0, 0x00F00000, 20
    or    $t0, $s4, $s5
    CHECK $t0, 0xFFF0FFFF, 21
    xor   $t0, $s4, $s5
    CHECK $t0, 0xFF00FFFF, 22
    nor   $t0, $s4, $s5
    CHECK $t0, 0x000F0000, 23
    nor   $t0, $zero, $zero
    CHECK $t0, 0xFFFFFFFF, 24

    // ANDI / ORI / XORI: the immediate is zero-extended
    andi  $t0, $s4, 0xFFFF
    CHECK $t0, 0x0000A5A5, 30
    andi  $t0, $s2, 0x8000
    CHECK $t0, 0x00008000, 31
    ori   $t0, $s4, 0x5A5A
    CHECK $t0, 0xF0F0FFFF, 32
    ori   $t0, $zero, 0x8000
    CHECK $t0, 0x00008000, 33
    xori  $t0, $s4, 0xFFFF
    CHECK $t0, 0xF0F05A5A, 34
    xori  $t0, $s2, 0x8001
    CHECK $t0, 0xFFFF7FFE, 35

    // SLT / SLTU
    slt   $t0, $s2, $s1
    CHECK $t0, 1, 40
    slt   $t0, $s1, $s2
    CHECK $t0, 0, 41
    slt   $t0, $s3, $s0
    CHECK $t0, 1, 42
    slt   $t0, $s0, $s3
    CHECK $t0, 0, 43
    slt   $t0, $s1, $s1
    CHECK $t0, 0, 44
    sltu  $t0, $s2, $s1
    CHECK $t0, 0, 45
    sltu  $t0, $s1, $s2
    CHECK $t0, 1, 46
    sltu  $t0, $s0, $s3
    CHECK $t0, 1, 47
    sltu  $t0, $zero, $zero
    CHECK $t0, 0, 48

    // SLTI / SLTIU: the immediate is sign-extended; SLTIU then compares unsigned
    slti  $t0, $s2, 0
    CHECK $t0, 1, 50
    slti  $t0, $s1, -1
    CHECK $t0, 0, 51
    slti  $t0, $s3, -32768
    CHECK $t0, 1, 52
    slti  $t0, $s0, 32767
    CHECK $t0, 0, 53
    sltiu $t0, $s1, -1
    CHECK $t0, 1, 54
    sltiu $t0, $s2, -1
    CHECK $t0, 0, 55
    sltiu $t0, $zero, 1
    CHECK $t0, 1, 56
    sltiu $t0, $s3, 0x7FFF
    CHECK $t0, 0, 57
    sltiu $t0, $s3, -32768
    CHECK $t0, 1, 58

    // LUI
    lui   $t0, 0xFFFF
    CHECK $t0, 0xFFFF0000, 60
    lui   $t0, 0x0001
    CHECK $t0, 0x00010000, 61

    // $zero ignores writes from every result path
    addiu $zero, $s1, 5
    CHECK $zero, 0, 70
    lui   $zero, 0x1234
    CHECK $zero, 0, 71
    nor   $zero, $zero, $zero
    CHECK $zero, 0, 72
    addu  $t0, $zero, $zero
    CHECK $t0, 0, 73

    // A destination that is also a source
    move  $t1, $s1
    addu  $t1, $t1, $t1
    CHECK $t1, 2, 80
    subu  $t1, $t1, $t1
    CHECK $t1, 0, 81
    xori  $t1, $t1, 0x1234
    CHECK $t1, 0x1234, 82

    END_TEST
