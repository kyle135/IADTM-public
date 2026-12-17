// Author: Kyle D. Gilsdorf
//---------------------------------------------------------------------------------------
// hilo_overlap.S - Gate 1: HI/LO writes while a multiply or divide is running
//
// MIPS I leaves these sequences undefined. DuckStation computes MULT and DIV at once, so
// a later MULT, DIV, MTHI or MTLO replaces the earlier result, and MTHI/MTLO replace only
// their own half. ps1_cpu's mips32_1 holds a divide in execute until it finishes, so a
// later MULT, DIV, MTHI or MTLO always lands after it (the aoR3000 core it replaced needed
// its MULDIV_REPLACE option for this, BUG-044).
//---------------------------------------------------------------------------------------
#include "ps1_cpu_test.inc"

_start:
    li    $t0, 100
    li    $t1, 7
    li    $t2, 3

    // MULT while a DIV runs: both halves are the MULT's
    div   $zero, $t0, $t1
    mult  $t1, $t2
    mflo  $t3
    mfhi  $t4
    CHECK $t3, 21, 1
    CHECK $t4, 0, 2

    // MTLO while a DIV runs: LO is replaced, HI is the DIV's remainder
    div   $zero, $t0, $t1
    mtlo  $t2
    mflo  $t3
    mfhi  $t4
    CHECK $t3, 3, 3
    CHECK $t4, 2, 4

    // MTHI while a DIV runs: HI is replaced, LO is the DIV's quotient
    div   $zero, $t0, $t1
    mthi  $t2
    mfhi  $t4
    mflo  $t3
    CHECK $t4, 3, 5
    CHECK $t3, 14, 6

    // DIV straight after MULT: the DIV's results
    mult  $t1, $t2
    divu  $zero, $t0, $t2
    mflo  $t3
    mfhi  $t4
    CHECK $t3, 33, 7
    CHECK $t4, 1, 8

    // MTLO straight after MULT: LO replaced, HI the MULT's
    li    $t5, 0xFFFFFFFF
    mult  $t5, $t5                   // (-1) * (-1): HI 0, LO 1
    mtlo  $t0
    mflo  $t3
    mfhi  $t4
    CHECK $t3, 100, 9
    CHECK $t4, 0, 10
    multu $t5, $t5                   // HI 0xFFFFFFFE, LO 1
    mthi  $t1
    mfhi  $t4
    mflo  $t3
    CHECK $t4, 7, 11
    CHECK $t3, 1, 12

    // Back-to-back MULTs and DIVs: the last one's results
    mult  $t0, $t1
    mult  $t1, $t2
    mflo  $t3
    CHECK $t3, 21, 13
    div   $zero, $t0, $t1
    div   $zero, $t0, $t2
    mflo  $t3
    mfhi  $t4
    CHECK $t3, 33, 14
    CHECK $t4, 1, 15

    // MFLO followed at once by MTLO and MULT: MFLO has the old value
    mtlo  $t1
    mflo  $t3
    mtlo  $t2
    mult  $t0, $t0
    mflo  $t4
    CHECK $t3, 7, 16
    CHECK $t4, 10000, 17

    END_TEST
