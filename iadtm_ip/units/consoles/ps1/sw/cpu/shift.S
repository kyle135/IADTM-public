// Author: Kyle D. Gilsdorf
//---------------------------------------------------------------------------------------
// shift.S - Gate 1: fixed and variable shifts
//
// Fixed shifts by 0, 1 and 31; variable shifts use only the low five bits of rs.
//---------------------------------------------------------------------------------------
#include "ps1_cpu_test.inc"

_start:
    li    $s0, 0x80000001
    li    $s1, 0x40000000
    li    $s2, 0x12345678

    // SLL / SRL / SRA
    sll   $t0, $s0, 0
    CHECK $t0, 0x80000001, 1
    sll   $t0, $s0, 1
    CHECK $t0, 0x00000002, 2
    sll   $t0, $s0, 31
    CHECK $t0, 0x80000000, 3
    sll   $t0, $s2, 4
    CHECK $t0, 0x23456780, 4
    srl   $t0, $s0, 1
    CHECK $t0, 0x40000000, 5
    srl   $t0, $s0, 31
    CHECK $t0, 0x00000001, 6
    srl   $t0, $s2, 8
    CHECK $t0, 0x00123456, 7
    sra   $t0, $s0, 1
    CHECK $t0, 0xC0000000, 8
    sra   $t0, $s0, 31
    CHECK $t0, 0xFFFFFFFF, 9
    sra   $t0, $s1, 30
    CHECK $t0, 0x00000001, 10
    sra   $t0, $s1, 31
    CHECK $t0, 0x00000000, 11
    sra   $t0, $s0, 0
    CHECK $t0, 0x80000001, 12

    // SLLV / SRLV / SRAV with amounts 33 (acts as 1), -32 (acts as 0) and 31
    li    $t1, 33
    sllv  $t0, $s0, $t1
    CHECK $t0, 0x00000002, 20
    srlv  $t0, $s0, $t1
    CHECK $t0, 0x40000000, 21
    srav  $t0, $s0, $t1
    CHECK $t0, 0xC0000000, 22
    li    $t1, 0xFFFFFFE0
    sllv  $t0, $s0, $t1
    CHECK $t0, 0x80000001, 23
    srlv  $t0, $s0, $t1
    CHECK $t0, 0x80000001, 24
    srav  $t0, $s0, $t1
    CHECK $t0, 0x80000001, 25
    li    $t1, 31
    sllv  $t0, $s0, $t1
    CHECK $t0, 0x80000000, 26
    srlv  $t0, $s0, $t1
    CHECK $t0, 0x00000001, 27
    srav  $t0, $s0, $t1
    CHECK $t0, 0xFFFFFFFF, 28
    li    $t1, 12
    srav  $t0, $s2, $t1
    CHECK $t0, 0x00012345, 29

    // Destination equal to a source, and the shift amount register equal to rt
    move  $t2, $s2
    sllv  $t2, $t2, $t1
    CHECK $t2, 0x45678000, 30
    li    $t3, 0x00000004
    srlv  $t3, $t3, $t3
    CHECK $t3, 0, 31
    li    $t3, 0x80000002
    srav  $t3, $t3, $t3
    CHECK $t3, 0xE0000000, 32

    // NOP is SLL $zero,$zero,0; SLL into $zero is discarded
    sll   $zero, $s0, 1
    CHECK $zero, 0, 40

    END_TEST
