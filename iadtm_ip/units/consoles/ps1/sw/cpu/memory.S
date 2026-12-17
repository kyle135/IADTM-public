// Author: Kyle D. Gilsdorf
//---------------------------------------------------------------------------------------
// memory.S - Gate 1: every load and store form at every alignment
//
// The same suite runs through the kseg1 window (DATA1) and the kseg0 window (DATA0;
// ps1_cpu has no data cache): LB/LBU/LH/LHU/LW, SB/SH/SW,
// LWL/LWR merging into a register, SWL/SWR merging into memory, the unaligned-word
// LWR+LWL and SWR+SWL pairs, negative offsets, and a load straight after a store to the
// same word. It then covers words that would conflict in a 2 KB data cache, and loads
// from the BIOS.
//---------------------------------------------------------------------------------------
#include "ps1_cpu_test.inc"

// Reset the word at \off(\base) to \value.
.macro PRESET base, off, value
    li    $t8, \value
    sw    $t8, \off(\base)
.endm

.macro LOADCHECK op, base, off, value, id
    \op   $t2, \off(\base)
    CHECK $t2, \value, \id
.endm

// rt preset to 0xAABBCCDD, then LWL/LWR merges the word at \base+0 (0x13121110)
.macro MERGECHECK op, base, off, value, id
    li    $t2, 0xAABBCCDD
    \op   $t2, \off(\base)
    CHECK $t2, \value, \id
.endm

// Word at \off(\base) preset to 0xFFFFFFFF, then SWL/SWR of 0x44332211 at byte \k
.macro STOREMERGE op, base, off, k, value, id
    PRESET \base, \off, 0xFFFFFFFF
    li    $t0, 0x44332211
    \op   $t0, \off + \k(\base)
    lw    $t2, \off(\base)
    CHECK $t2, \value, \id
.endm

.macro MEMSUITE base, id
    PRESET \base, 0, 0x13121110
    PRESET \base, 4, 0x17161514
    LOADCHECK lw,  \base, 0, 0x13121110, \id + 0
    LOADCHECK lw,  \base, 4, 0x17161514, \id + 1

    // LBU / LB at each byte
    LOADCHECK lbu, \base, 0, 0x10, \id + 2
    LOADCHECK lbu, \base, 1, 0x11, \id + 3
    LOADCHECK lbu, \base, 2, 0x12, \id + 4
    LOADCHECK lbu, \base, 3, 0x13, \id + 5
    LOADCHECK lbu, \base, 7, 0x17, \id + 6
    PRESET \base, 8, 0x807F80FF
    LOADCHECK lb,  \base, 8,  0xFFFFFFFF, \id + 7
    LOADCHECK lb,  \base, 9,  0xFFFFFF80, \id + 8
    LOADCHECK lb,  \base, 10, 0x0000007F, \id + 9
    LOADCHECK lb,  \base, 11, 0xFFFFFF80, \id + 10
    LOADCHECK lbu, \base, 9,  0x00000080, \id + 11

    // LH / LHU at both halves
    LOADCHECK lh,  \base, 8,  0xFFFF80FF, \id + 12
    LOADCHECK lh,  \base, 10, 0xFFFF807F, \id + 13
    LOADCHECK lhu, \base, 8,  0x000080FF, \id + 14
    LOADCHECK lhu, \base, 10, 0x0000807F, \id + 15
    LOADCHECK lh,  \base, 0,  0x00001110, \id + 16
    LOADCHECK lhu, \base, 2,  0x00001312, \id + 17

    // SB at each byte stores only the low byte
    PRESET \base, 12, 0xFFFFFFFF
    li    $t1, 0x1234565A
    sb    $t1, 12(\base)
    LOADCHECK lw,  \base, 12, 0xFFFFFF5A, \id + 20
    li    $t1, 0x123456A5
    sb    $t1, 13(\base)
    LOADCHECK lw,  \base, 12, 0xFFFFA55A, \id + 21
    sb    $zero, 14(\base)
    LOADCHECK lw,  \base, 12, 0xFF00A55A, \id + 22
    li    $t1, 0x3C
    sb    $t1, 15(\base)
    LOADCHECK lw,  \base, 12, 0x3C00A55A, \id + 23

    // SH at both halves stores only the low half
    PRESET \base, 16, 0
    li    $t1, 0xDEADBEEF
    sh    $t1, 16(\base)
    LOADCHECK lw,  \base, 16, 0x0000BEEF, \id + 24
    li    $t1, 0x1234CAFE
    sh    $t1, 18(\base)
    LOADCHECK lw,  \base, 16, 0xCAFEBEEF, \id + 25

    // Negative offsets
    addiu $t5, \base, 32
    LOADCHECK lw,  $t5, -32, 0x13121110, \id + 26
    LOADCHECK lbu, $t5, -29, 0x13, \id + 27
    li    $t1, 0x600DF00D
    sw    $t1, -12($t5)
    LOADCHECK lw,  \base, 20, 0x600DF00D, \id + 28

    // LWL / LWR merge with rt
    MERGECHECK lwl, \base, 0, 0x10BBCCDD, \id + 30
    MERGECHECK lwl, \base, 1, 0x1110CCDD, \id + 31
    MERGECHECK lwl, \base, 2, 0x121110DD, \id + 32
    MERGECHECK lwl, \base, 3, 0x13121110, \id + 33
    MERGECHECK lwr, \base, 0, 0x13121110, \id + 34
    MERGECHECK lwr, \base, 1, 0xAA131211, \id + 35
    MERGECHECK lwr, \base, 2, 0xAABB1312, \id + 36
    MERGECHECK lwr, \base, 3, 0xAABBCC13, \id + 37

    // Unaligned word loads: LWR then LWL back to back (the LWL takes the LWR's
    // pending value), and in the other order
    lwr   $t2, 1(\base)
    lwl   $t2, 4(\base)
    CHECK $t2, 0x14131211, \id + 40
    lwr   $t2, 2(\base)
    lwl   $t2, 5(\base)
    CHECK $t2, 0x15141312, \id + 41
    lwl   $t2, 6(\base)
    lwr   $t2, 3(\base)
    CHECK $t2, 0x16151413, \id + 42
    lwl   $t2, 3(\base)
    lwr   $t2, 0(\base)
    CHECK $t2, 0x13121110, \id + 43

    // SWL / SWR merge into memory
    STOREMERGE swl, \base, 24, 0, 0xFFFFFF44, \id + 50
    STOREMERGE swl, \base, 24, 1, 0xFFFF4433, \id + 51
    STOREMERGE swl, \base, 24, 2, 0xFF443322, \id + 52
    STOREMERGE swl, \base, 24, 3, 0x44332211, \id + 53
    STOREMERGE swr, \base, 24, 0, 0x44332211, \id + 54
    STOREMERGE swr, \base, 24, 1, 0x332211FF, \id + 55
    STOREMERGE swr, \base, 24, 2, 0x2211FFFF, \id + 56
    STOREMERGE swr, \base, 24, 3, 0x11FFFFFF, \id + 57

    // Unaligned word store: SWR then SWL across two words
    PRESET \base, 32, 0xFFFFFFFF
    PRESET \base, 36, 0xFFFFFFFF
    li    $t0, 0x44332211
    swr   $t0, 33(\base)
    swl   $t0, 36(\base)
    LOADCHECK lw, \base, 32, 0x332211FF, \id + 60
    LOADCHECK lw, \base, 36, 0xFFFFFF44, \id + 61

    // A load straight after a store to the same word sees the store
    li    $t1, 0x0BADCAFE
    sw    $t1, 40(\base)
    lw    $t2, 40(\base)
    nop
    CHECK $t2, 0x0BADCAFE, \id + 62
    li    $t1, 0x77
    sb    $t1, 41(\base)
    lw    $t2, 40(\base)
    nop
    CHECK $t2, 0x0BAD77FE, \id + 63
    sh    $zero, 42(\base)
    lhu   $t2, 42(\base)
    nop
    CHECK $t2, 0, \id + 64

    // A sub-word store to a word not loaded before, then a load of it
    sb    $t1, 64(\base)
    lw    $t2, 64(\base)
    nop
    CHECK $t2, 0x00000077, \id + 65
.endm

_start:
    li    $s0, DATA1
    li    $s1, DATA0

    MEMSUITE $s0, 100
    MEMSUITE $s1, 200

    // kseg0 words 2 KB and 4 KB apart (one index of a 2 KB direct-mapped data cache)
    li    $t1, 0x11111111
    li    $t3, 0x22222222
    li    $t4, 0x33333333
    sw    $t1, 0x100($s1)
    sw    $t3, 0x900($s1)
    sw    $t4, 0x1100($s1)
    lw    $t2, 0x100($s1)
    lw    $t5, 0x900($s1)
    lw    $t6, 0x1100($s1)
    CHECK $t2, 0x11111111, 300
    CHECK $t5, 0x22222222, 301
    CHECK $t6, 0x33333333, 302
    lw    $t2, 0x900($s1)
    sb    $zero, 0x903($s1)
    lw    $t5, 0x100($s1)
    lw    $t6, 0x900($s1)
    CHECK $t5, 0x11111111, 303
    CHECK $t6, 0x00222222, 304

    // Loads from the BIOS through kseg1 and kseg0
    la    $t0, rom_table
    lw    $t2, 0($t0)
    lw    $t3, 4($t0)
    CHECK $t2, 0xC001D00D, 310
    CHECK $t3, 0x8BADF00D, 311
    lbu   $t2, 5($t0)
    lh    $t3, 6($t0)
    CHECK $t2, 0xF0, 312
    CHECK $t3, 0xFFFF8BAD, 313
    li    $at, 0x20000000
    subu  $t0, $t0, $at          // 0xBFCxxxxx -> 0x9FCxxxxx
    lw    $t2, 0($t0)
    lw    $t3, 4($t0)
    CHECK $t2, 0xC001D00D, 314
    CHECK $t3, 0x8BADF00D, 315

    END_TEST

    .align 2
rom_table:
    .word 0xC001D00D
    .word 0x8BADF00D
