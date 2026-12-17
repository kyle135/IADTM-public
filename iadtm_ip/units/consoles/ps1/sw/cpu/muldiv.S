// Author: Kyle D. Gilsdorf
//---------------------------------------------------------------------------------------
// muldiv.S - Gate 1: MULT, MULTU, DIV, DIVU, MFHI, MFLO, MTHI, MTLO
//
// Includes the R3000A divide-by-zero and overflow results:
//   DIV  rs/0:  LO = -1 if rs >= 0, else +1;  HI = rs
//   DIVU rs/0:  LO = 0xFFFFFFFF;              HI = rs
//   DIV  0x80000000 / -1:  LO = 0x80000000;   HI = 0
// Every MFHI/MFLO is followed by two instructions before the next HI/LO writer, and a
// MULT or DIV is always read back before the next one starts, so each sequence has a
// defined result on any MIPS I implementation.
//---------------------------------------------------------------------------------------
#include "ps1_cpu_test.inc"

// Run \op on \a, \b and check HI and LO.
.macro HILO op, a, b, hi, lo, id
    li    $t0, \a
    li    $t1, \b
    \op   $zero, $t0, $t1
    mfhi  $t2
    mflo  $t3
    CHECK $t2, \hi, \id
    CHECK $t3, \lo, \id + 1
.endm

.macro HILO_MUL op, a, b, hi, lo, id
    li    $t0, \a
    li    $t1, \b
    \op   $t0, $t1
    mfhi  $t2
    mflo  $t3
    CHECK $t2, \hi, \id
    CHECK $t3, \lo, \id + 1
.endm

_start:
    // Signed and unsigned multiply
    HILO_MUL mult,  0x00000003, 0xFFFFFFFE, 0xFFFFFFFF, 0xFFFFFFFA, 1
    HILO_MUL mult,  0x80000000, 0x80000000, 0x40000000, 0x00000000, 3
    HILO_MUL multu, 0xFFFFFFFF, 0xFFFFFFFF, 0xFFFFFFFE, 0x00000001, 5
    HILO_MUL mult,  0xFFFFFFFF, 0xFFFFFFFF, 0x00000000, 0x00000001, 7
    HILO_MUL mult,  0x7FFFFFFF, 0x80000000, 0xC0000000, 0x80000000, 9
    HILO_MUL multu, 0x12345678, 0x9ABCDEF0, 0x0B00EA4E, 0x242D2080, 11
    HILO_MUL mult,  0x12345678, 0x9ABCDEF0, 0xF8CC93D6, 0x242D2080, 13
    HILO_MUL mult,  0x80000000, 0xFFFFFFFF, 0x00000000, 0x80000000, 15
    HILO_MUL multu, 0x80000000, 0xFFFFFFFF, 0x7FFFFFFF, 0x80000000, 17
    HILO_MUL multu, 0x00000000, 0xFFFFFFFF, 0x00000000, 0x00000000, 19

    // Signed and unsigned divide: quotient truncates toward zero, remainder takes the
    // dividend's sign
    HILO div,  0x00000007, 0x00000002, 0x00000001, 0x00000003, 30
    HILO div,  0xFFFFFFF9, 0x00000002, 0xFFFFFFFF, 0xFFFFFFFD, 32
    HILO div,  0x00000007, 0xFFFFFFFE, 0x00000001, 0xFFFFFFFD, 34
    HILO div,  0xFFFFFFF9, 0xFFFFFFFE, 0xFFFFFFFF, 0x00000003, 36
    HILO div,  0x12345678, 0xFFFFEDCC, 0x00000DA8, 0xFFFEFFFC, 38
    HILO divu, 0xFFFFFFFF, 0x00000002, 0x00000001, 0x7FFFFFFF, 40
    HILO divu, 0x9ABCDEF0, 0x00001234, 0x000006D0, 0x00088028, 42
    HILO div,  0x00000005, 0x00000007, 0x00000005, 0x00000000, 44

    // R3000A edge cases
    HILO div,  0x80000000, 0xFFFFFFFF, 0x00000000, 0x80000000, 50
    HILO div,  0x00000005, 0x00000000, 0x00000005, 0xFFFFFFFF, 52
    HILO div,  0xFFFFFFFB, 0x00000000, 0xFFFFFFFB, 0x00000001, 54
    HILO div,  0x00000000, 0x00000000, 0x00000000, 0xFFFFFFFF, 56
    HILO div,  0x80000000, 0x00000000, 0x80000000, 0x00000001, 58
    HILO divu, 0x00000005, 0x00000000, 0x00000005, 0xFFFFFFFF, 60
    HILO divu, 0x80000000, 0x00000000, 0x80000000, 0xFFFFFFFF, 62

    // MTHI / MTLO, read back in both orders
    li    $t0, 0xCAFEF00D
    li    $t1, 0x8BADF00D
    mthi  $t0
    mtlo  $t1
    mflo  $t3
    mfhi  $t2
    CHECK $t2, 0xCAFEF00D, 70
    CHECK $t3, 0x8BADF00D, 71
    mtlo  $zero
    nop
    mflo  $t3
    CHECK $t3, 0, 72

    // MFLO straight after DIV waits for the result (interlock), and its result is
    // usable by the next instruction
    li    $t0, 1000
    li    $t1, 7
    divu  $zero, $t0, $t1
    mflo  $t3
    addiu $t4, $t3, 1
    mfhi  $t2
    CHECK $t3, 142, 80
    CHECK $t4, 143, 81
    CHECK $t2, 6, 82

    // MULT result feeding a branch through MFHI
    li    $t0, 0x10000
    mult  $t0, $t0
    mfhi  $t2
    beq   $t2, $zero, fail
    addiu $k1, $zero, 83

    // Source registers change straight after the operation starts
    li    $t0, 6
    li    $t1, 7
    mult  $t0, $t1
    li    $t0, 0
    li    $t1, 0
    mflo  $t3
    CHECK $t3, 42, 84

    END_TEST
