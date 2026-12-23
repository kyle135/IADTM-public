// Author: Kyle D. Gilsdorf
//---------------------------------------------------------------------------------------
// load_slot.S - mips32_1's load slot (LOAD_SLOT): loads that leave EX before their data
//
// With LOAD_SLOT a GPR load leaves EX as its address goes out; its value lands later.
// The program's results must not change: these are the cases the first version got
// wrong (2026-12-23), and the ones around them. The values expected are the R3000A's as
// load_delay.S states them (a load-class instruction in a load's delay slot, to the same
// register, cancels that load: DuckStation), and every case runs through main RAM by
// kseg0, where ps1_cpu's data cache is, as well as by kseg1.
//---------------------------------------------------------------------------------------
#include "ps1_cpu_test.inc"

#define CACHED    0x80020000          /* DATA1's word through kseg0 */
#define ALIAS     0x80030000          /* 64 KB on: the same data cache line, another tag */

_start:
    li    $s0, DATA1
    li    $s1, CACHED
    li    $s2, ALIAS
    li    $t0, 0x11223344
    sw    $t0, 0($s0)
    li    $t0, 0x55667788
    sw    $t0, 4($s0)
    li    $t0, 0x99AABBCC
    sw    $t0, 8($s0)

    // LWR, LWL in its delay slot, LWR in that one's: each cancels the one before, and
    // each merges with its value. The store in the last one's delay slot sees the
    // register from before all three (mem_7).
    li    $t1, 0x0000001F
    lwr   $t1, 2($s1)
    lwl   $t1, 1($s1)
    lwr   $t1, 5($s1)
    sw    $t1, 16($s0)                // delay slot of the last LWR: old
    addu  $t3, $t1, $zero             // the chain's value
    lw    $t2, 16($s0)
    nop
    CHECK $t2, 0x0000001F, 1
    CHECK $t3, 0x33556677, 2              // {33 from the LWL, 556677 from word 1}

    // The same with no instruction before the first load reaching RD in time: the load
    // in a jump's delay slot (its own delay slot comes later)
    li    $t1, 0xABCD
    j     1f
    lw    $t1, 0($s1)
1:  addu  $t2, $t1, $zero             // delay slot of the load: old
    addu  $t3, $t1, $zero
    CHECK $t2, 0xABCD, 3
    CHECK $t3, 0x11223344, 4
    li    $t1, 0x7777
    j     2f
    lw    $t1, 0($s1)
2:  lw    $t1, 4($s1)                 // a load in its delay slot cancels it
    addu  $t2, $t1, $zero             // from before both
    addu  $t3, $t1, $zero
    CHECK $t2, 0x7777, 5
    CHECK $t3, 0x55667788, 6

    // MFC0 in a load's delay slot, to the same register, cancels it; its own delay slot
    // reads the register from before both (random_10, there with MFC2)
    li    $t1, 0x4444
    lw    $t1, 8($s1)
    mfc0  $t1, $12
    addu  $t2, $t1, $zero             // from before both
    mfc0  $t4, $12
    nop
    CHECK $t2, 0x4444, 7
    bne   $t1, $t4, fail              // $t1 is Status, not the load's word
    addiu $k1, $zero, 8

    // An ALU write in the delay slot comes later and wins; so does one after it
    lw    $t1, 0($s1)
    addiu $t1, $zero, 0x123
    nop
    CHECK $t1, 0x123, 9
    lw    $t1, 0($s1)
    nop
    addiu $t1, $zero, 0x456
    CHECK $t1, 0x456, 10

    // Loads back to back, each read at once after its delay slot
    lw    $t1, 0($s1)
    lw    $t2, 4($s1)
    lw    $t3, 8($s1)
    addu  $t5, $t1, $t2
    addu  $t5, $t5, $t3
    CHECK $t5, 0x00336698, 11             // the three words' sum, modulo 2^32

    // A store soon after a load, to another address on the same data cache line: the
    // line has just been filled for the load and must not take the store (mem_11). The
    // store comes 1, 2 and 3 instructions after the load. Fetched from the BIOS these do
    // not reach the cycle that failed (the store's address phase in the fill's cycle):
    // the random program mem_11 does, and it is the check for that.
    li    $t6, 0xBF
    li    $t0, 0x0BADF00D
    sw    $t0, 0($s2)                 // the line holds ALIAS
    lw    $t1, 0($s1)                 // misses: the line is filled for CACHED
    sb    $t6, 3($s2)                 // hits ALIAS's old tag only if read stale
    nop
    lw    $t2, 0($s1)
    nop
    CHECK $t1, 0x11223344, 12
    CHECK $t2, 0x11223344, 13
    sw    $t0, 0($s2)
    lw    $t1, 0($s1)
    addiu $t5, $zero, 1
    sb    $t6, 3($s2)
    nop
    lw    $t2, 0($s1)
    nop
    CHECK $t2, 0x11223344, 14
    sw    $t0, 0($s2)
    lw    $t1, 0($s1)
    addiu $t5, $zero, 1
    addiu $t5, $zero, 2
    sb    $t6, 3($s2)
    nop
    lw    $t2, 0($s1)
    lw    $t3, 0($s2)
    nop
    CHECK $t2, 0x11223344, 15
    CHECK $t3, 0xBFADF00D, 16

    // A load then a store to the same word in its delay slot, then the word read back
    lw    $t1, 4($s1)
    sw    $zero, 4($s1)
    lw    $t2, 4($s1)
    nop
    CHECK $t1, 0x55667788, 17
    CHECK $t2, 0, 18

    END_TEST
