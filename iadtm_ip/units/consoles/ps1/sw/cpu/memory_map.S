// Author: Kyle D. Gilsdorf
//---------------------------------------------------------------------------------------
// memory_map.S - Gate 1/2: the PS1 CPU's address map, with no TLB and no data cache
//
//   * kuseg, kseg0 and kseg1 views of a main-RAM word always agree: there is no TLB
//     (kuseg maps straight through) and no data cache (a kseg1 store is visible through
//     kseg0 at once). Main RAM repeats four times through the first 8 MB.
//   * The 1 KB scratchpad at physical 0x1F800000 answers through kuseg and kseg0 and
//     never reaches the bus; the trace bench reports any bus access to it.
//   * The cache-control register at 0xFFFE0130 (kseg2) is stored and read back inside
//     the CPU.
// ps1_cpu gets this from mips32_1's R3000A mode (no TLB, no data cache) and its own
// scratchpad and cache-control register (BUG-045).
//---------------------------------------------------------------------------------------
#include "ps1_cpu_test.inc"

#define RAM_KUSEG 0x00030000
#define RAM_KSEG0 0x80030000
#define RAM_KSEG1 0xA0030000
#define SPAD_KUSEG 0x1F800000
#define SPAD_KSEG0 0x9F800000

_start:
    li    $s0, RAM_KUSEG
    li    $s1, RAM_KSEG0
    li    $s2, RAM_KSEG1
    li    $s3, SPAD_KUSEG
    li    $s4, SPAD_KSEG0

    // kuseg maps straight to physical memory
    li    $t0, 0x1234
    sw    $t0, 0($s0)
    lw    $t1, 0($s2)
    lw    $t2, 0($s1)
    nop
    CHECK $t1, 0x1234, 1
    CHECK $t2, 0x1234, 2
    sb    $zero, 1($s2)
    lw    $t1, 0($s0)
    nop
    CHECK $t1, 0x0034, 3

    // The 2 MB of main RAM repeat through the first 8 MB, and the BIOS answers
    // through kuseg too
    li    $t5, 0xA0630000            // physical 0x00630000, the fourth copy of 0x00030000
    li    $t0, 0x00C0FFEE
    sw    $t0, 8($t5)
    lw    $t1, 8($s1)
    li    $t6, 0x1FC00000            // kuseg view of the reset-vector word
    lw    $t2, 0($t6)
    li    $t6, 0xBFC00000            // kseg1 view of the same word
    lw    $t3, 0($t6)
    CHECK $t1, 0x00C0FFEE, 7
    bne   $t2, $t3, fail
    addiu $k1, $zero, 8

    // A kseg1 store is visible through kseg0 right after a kseg0 load of the same word
    li    $t0, 0x1111
    sw    $t0, 4($s1)
    lw    $t1, 4($s1)
    li    $t2, 0x2222
    sw    $t2, 4($s2)
    lw    $t3, 4($s1)
    nop
    CHECK $t1, 0x1111, 4
    CHECK $t3, 0x2222, 5
    li    $t2, 0x3333
    sh    $t2, 6($s0)                // kuseg sub-word store
    lw    $t3, 4($s1)
    nop
    CHECK $t3, 0x33332222, 6

    // Scratchpad through kuseg and kseg0, every access size
    li    $t0, 0x13121110
    sw    $t0, 0($s3)
    lw    $t1, 0($s4)
    lbu   $t2, 3($s3)
    lh    $t3, 2($s4)
    CHECK $t1, 0x13121110, 10
    CHECK $t2, 0x13, 11
    CHECK $t3, 0x1312, 12
    li    $t0, 0x80
    sb    $t0, 1($s4)
    lb    $t1, 1($s3)
    lw    $t2, 0($s3)
    CHECK $t1, 0xFFFFFF80, 13
    CHECK $t2, 0x13128010, 14
    li    $t0, 0xBEEF
    sh    $t0, 2($s3)
    lw    $t1, 0($s4)
    nop
    CHECK $t1, 0xBEEF8010, 15

    // The scratchpad's last word, and the unaligned forms
    li    $t0, 0x17161514
    sw    $t0, 0x3FC($s3)
    lw    $t1, 0x3FC($s4)
    nop
    CHECK $t1, 0x17161514, 16
    li    $t0, 0x44332211
    sw    $zero, 8($s3)
    sw    $zero, 12($s3)
    swr   $t0, 9($s3)
    swl   $t0, 12($s3)
    lw    $t1, 8($s4)
    lw    $t2, 12($s4)
    CHECK $t1, 0x33221100, 17
    CHECK $t2, 0x00000044, 18
    lwr   $t3, 9($s4)
    lwl   $t3, 12($s4)
    nop
    CHECK $t3, 0x44332211, 19

    // A load from the scratchpad has a delay slot too
    li    $t1, 0x5555
    lw    $t1, 0x3FC($s3)
    addu  $t2, $t1, $zero
    CHECK $t2, 0x5555, 20
    CHECK $t1, 0x17161514, 21

    // The scratchpad does not alias main RAM at physical 0
    li    $t0, 0x600DD00D
    li    $t5, 0xA0000000
    sw    $t0, 0($t5)
    sw    $zero, 0($s3)
    lw    $t1, 0($t5)
    nop
    CHECK $t1, 0x600DD00D, 22

    // Cache-control register: stored and read back, byte lanes included
    lui   $t5, 0xFFFE
    li    $t0, 0x00000804
    sw    $t0, 0x130($t5)
    lw    $t1, 0x130($t5)
    nop
    CHECK $t1, 0x00000804, 30
    li    $t0, 0x1E
    sb    $t0, 0x132($t5)
    lw    $t1, 0x130($t5)
    nop
    CHECK $t1, 0x001E0804, 31

    END_TEST
