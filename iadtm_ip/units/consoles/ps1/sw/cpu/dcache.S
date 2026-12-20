// Author: Kyle D. Gilsdorf
//---------------------------------------------------------------------------------------
// dcache.S - ps1_cpu's main RAM data cache, which no program may be able to see
//
// The PS1 has no data cache, so every load must return what RAM holds. Loads and stores of
// every size over words held and not held by the cache, through kuseg, kseg0, kseg1 and the
// RAM's mirrors; words that share a line (4 KB apart); a channel 6 (ordering-table) DMA
// over words the cache holds, read back, stored to in part, and run again; the scratchpad
// between them. The trace comparison checks every loaded value against the reference model.
//---------------------------------------------------------------------------------------
#include "ps1_cpu_test.inc"

#define MADR6  0x0E0
#define BCR6   0x0E4
#define CHCR6  0x0E8
#define DPCR   0x0F0
#define BASE   0x80012000
#define WORDS  24

// Read WORDS words from \reg on, twice (the second time from the cache)
.macro READ2 reg
    .rept 2
    move  $t8, \reg
    addiu $t9, \reg, 4 * WORDS
1:  lw    $t0, 0($t8)
    lw    $t1, 4($t8)
    addiu $t8, $t8, 8
    bne   $t8, $t9, 1b
    addu  $t2, $t0, $t1
    .endr
.endm

// Clear an ordering table of \n words that ends at \adr, and wait
.macro OTC adr, n
    li    $t0, \adr
    sw    $t0, MADR6($s0)
    li    $t0, \n
    sw    $t0, BCR6($s0)
    li    $t0, 0x11000002
    sw    $t0, CHCR6($s0)
2:  lw    $t1, CHCR6($s0)
    nop
    srl   $t1, $t1, 24
    andi  $t1, $t1, 1
    bne   $t1, $zero, 2b
    nop
.endm

_start:
    lui   $s0, 0xBF80
    ori   $s0, $s0, 0x1000
    li    $s1, BASE               // kseg0
    li    $s2, BASE + 0x20000000  // kseg1
    li    $s3, 0x00012000         // kuseg
    li    $s4, 0x80412000         // a mirror
    li    $s5, BASE + 0x1000      // the same lines, other words
    li    $s6, 0x1F800000         // scratchpad
    li    $t0, 0x08000000
    sw    $t0, DPCR($s0)

    // Fill both areas and the scratchpad, read them back by every way in
    li    $t3, 0x11223344
    li    $t4, 0x01030507
    move  $t5, $zero
1:  addu  $t6, $s1, $t5
    addu  $t7, $s5, $t5
    addu  $t8, $s6, $t5
    sw    $t3, 0($t6)
    addu  $t3, $t3, $t4
    sw    $t3, 0($t7)
    lw    $t0, 0($t6)
    addu  $t3, $t3, $t4
    sw    $t3, 0($t8)
    lw    $t1, 0($t7)
    lw    $t2, 0($t8)
    addiu $t5, $t5, 4
    slti  $t9, $t5, 4 * WORDS
    bne   $t9, $zero, 1b
    addu  $t3, $t3, $t4
    READ2 $s1
    READ2 $s5
    READ2 $s2
    READ2 $s3
    READ2 $s4
    READ2 $s6

    // Stores of part of a word, over a word the cache holds and one it does not
    lw    $t0, 0($s1)
    li    $t3, 0xA1B2C3D4
    sb    $t3, 1($s1)
    lw    $t0, 0($s1)
    sh    $t3, 2($s1)
    lw    $t0, 0($s1)
    lbu   $t1, 1($s1)
    lh    $t2, 2($s1)
    swl   $t3, 5($s1)
    lw    $t0, 4($s1)
    swr   $t3, 10($s1)
    lw    $t0, 8($s1)
    lwl   $t0, 6($s1)
    lwr   $t0, 3($s1)
    nop
    lw    $t1, 0($s5)             // takes the line over
    sb    $t3, 3($s1)             // not held: RAM only
    lw    $t1, 0($s5)
    lw    $t0, 0($s1)
    sw    $t3, 0($s4)             // through the mirror
    lw    $t0, 0($s1)
    nop
    sh    $t0, 2($s2)             // through kseg1
    lw    $t0, 0($s3)
    nop
    CHECK $t0, 0xC3D4C3D4, 1

    // A DMA over words the cache holds
    READ2 $s1
    OTC   0x0001203C, 16
    lw    $t0, 0($s1)
    nop
    CHECK $t0, 0x00FFFFFF, 2
    lw    $t0, 0x3C($s1)
    nop
    CHECK $t0, 0x00012038, 3
    READ2 $s1
    READ2 $s5

    // After a DMA: a part store to a word it wrote, a whole store, then the DMA again
    READ2 $s1
    OTC   0x0001203C, 16
    sb    $t3, 5($s1)
    lw    $t0, 4($s1)
    nop
    CHECK $t0, 0x0001D400, 4
    sw    $t3, 8($s1)
    lw    $t0, 8($s1)
    sh    $t4, 10($s1)
    lw    $t0, 8($s1)
    nop
    CHECK $t0, 0x0507C3D4, 5
    OTC   0x0001203C, 16
    READ2 $s1
    lw    $t0, 8($s1)
    nop
    CHECK $t0, 0x00012004, 6

    // Through a mirrored DMA address, and with stores and loads while it runs
    READ2 $s1
    li    $t0, 0x0001205C
    sw    $t0, MADR6($s0)
    li    $t0, 24
    sw    $t0, BCR6($s0)
    li    $t0, 0x11000002
    sw    $t0, CHCR6($s0)
    .rept 6
    sw    $t3, 0x10($s5)
    lw    $t1, 0x10($s5)
    sb    $t4, 0x11($s5)
    lw    $t1, 0x10($s5)
    sw    $t1, 0x20($s6)
    lw    $t1, 0x20($s6)
    .endr
2:  lw    $t1, CHCR6($s0)
    nop
    srl   $t1, $t1, 24
    andi  $t1, $t1, 1
    bne   $t1, $zero, 2b
    nop
    READ2 $s1
    READ2 $s5
    READ2 $s2
    END_TEST
