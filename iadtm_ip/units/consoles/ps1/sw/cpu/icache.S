// Author: Kyle D. Gilsdorf
//---------------------------------------------------------------------------------------
// icache.S - Gate 2: the instruction cache and the BIOS's way of flushing it (BUG-046)
//
// The PS1's only cache holds instructions fetched through kuseg and kseg0 while
// cache-control bit 11 (0xFFFE0130) is set. Code changed in memory keeps running from
// the cache until its lines are invalidated: with SR.IsC set and cache-control bit 2
// (tag test) set, a store invalidates the line its address selects and changes no memory.
// The BIOS flushes the whole cache that way. Here a routine of two 16-byte lines runs
// from kseg0 (this program runs from kseg1, which is not cached) and is changed in
// memory between calls; every word of it runs before it is changed, so which words are
// cached does not depend on how a miss fills the line. Each case gives a different v0.
//---------------------------------------------------------------------------------------
#include "ps1_cpu_test.inc"
#include "ps1_cpu_exc.inc"

#define ROUTINE_K0 0x80004000
#define ROUTINE_K1 0xA0004000
#define SR_ISOLATE 0x00410000        /* BEV, IsC */
#define ADDIU_V0   0x24420000        /* addiu $v0,$v0,imm */

_start:
    lui   $s7, 0xFFFE                // cache-control register at 0x130($s7)
    li    $s0, ROUTINE_K1
    li    $s1, ROUTINE_K0
    li    $t0, 0x800                 // instruction cache on
    sw    $t0, 0x130($s7)
    COPY_WORDS routine, ROUTINE_K1, 8
    jalr  $s1
    nop
    CHECK $v0, 0x1111, 1

    // Changed in memory, the routine still runs its cached copy
    li    $t0, ADDIU_V0 | 0x2000     // word 4: +0x2000 for +0x1000
    sw    $t0, 16($s0)
    jalr  $s1
    nop
    CHECK $v0, 0x1111, 2

    // Flush the whole cache as the BIOS does. The cache-control register is written
    // while SR.IsC is set; the isolated stores leave main RAM alone.
    li    $t0, 0xCAFE
    sw    $t0, 0x100($zero)
    li    $t0, SR_ISOLATE
    mtc0  $t0, $12
    li    $t0, 0x804                 // tag test, cache on
    sw    $t0, 0x130($s7)
    li    $t1, 0
    li    $t2, 0x1000
1:  sw    $zero, 0($t1)
    addiu $t1, $t1, 16
    bne   $t1, $t2, 1b
    nop
    li    $t0, 0x800
    sw    $t0, 0x130($s7)
    li    $t0, 0x00400000
    mtc0  $t0, $12
    nop
    lw    $t3, 0x100($zero)
    nop
    CHECK $t3, 0xCAFE, 3
    jalr  $s1
    nop
    CHECK $v0, 0x2111, 4

    // Invalidate only the routine's second line, through the address of its third word:
    // the whole line is fetched again, the first line runs its cached copy
    li    $t0, ADDIU_V0 | 0x4000     // word 5 (second line): +0x4000 for the nop
    sw    $t0, 20($s0)
    li    $t0, ADDIU_V0 | 2          // word 1 (first line): +2 for +1
    sw    $t0, 4($s0)
    li    $t0, SR_ISOLATE
    mtc0  $t0, $12
    li    $t0, 0x804
    sw    $t0, 0x130($s7)
    nop
    sw    $zero, 24($s1)             // word 6, in the second line
    li    $t0, 0x800
    sw    $t0, 0x130($s7)
    li    $t0, 0x00400000
    mtc0  $t0, $12
    move  $v0, $zero
    addiu $t5, $s1, 20               // enter the second line at word 5: it misses
    jalr  $t5
    nop
    CHECK $v0, 0x4000, 5
    jalr  $s1
    nop
    CHECK $v0, 0x6111, 7

    // With the cache off, fetches read memory
    sw    $zero, 0x130($s7)
    jalr  $s1
    nop
    CHECK $v0, 0x6112, 6
    li    $t0, 0x800
    sw    $t0, 0x130($s7)

    END_TEST

    .align 4
routine:
    addiu $v0, $zero, 0
    addiu $v0, $v0, 1
    addiu $v0, $v0, 0x10
    addiu $v0, $v0, 0x100
    addiu $v0, $v0, 0x1000
    nop
    jr    $ra
    nop
