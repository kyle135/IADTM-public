// Author: Kyle D. Gilsdorf
//---------------------------------------------------------------------------------------
// r3000_test.S - the core as the SGI IRIS 4D's CPU: R3000A mode, big-endian, TLB, R3010
// FPA and r3000_caches, all at once (mips32_1_r3000_tb; make verilator_r3000_check).
//
// Every check has a number; a wrong one ends the program with that number in the result
// word. The body runs twice: from uncached kseg1 and from cached kseg0. The bench gives
// memory random wait states and, when CTL_IRQ is on, random interrupts.
//
// ISOLATE_UNCACHED (default 1) is r3000_caches' parameter: does SR.IsC keep kseg1 accesses in
// the cache too?
//
// Registers: $s7 pass (0 uncached, 1 cached), $s6 = 0xA0000000, $k0/$k1 the handlers'.
//---------------------------------------------------------------------------------------
    .set  noreorder
    .set  noat

#ifndef ISOLATE_UNCACHED
#define ISOLATE_UNCACHED 1
#endif

#define SR_BASE   0x20400000            /* CU1, BEV */
#define SR_ISC    0x00010000
#define SR_SWC    0x00020000
#define SR_PZ     0x00040000
#define SR_CM     0x00080000
#define SR_PE     0x00100000
#define CHECKSUM  0x470F6168            /* what the last test computes */
#define SR_IRQ    0x00000401            /* IM2, IEc */

/* RAM (offsets from kseg1) */
#define RESULT    0x0700                /* 0 running, 0x600D600D pass, 0xBAD0nnnn fail */
#define X_COUNT   0x0710
#define X_CAUSE   0x0714
#define X_EPC     0x0718
#define X_BADV    0x071C
#define X_UTLB    0x0720
#define X_IRQS    0x0724
#define X_SR      0x0728
/* Bench registers, physical 0x1F000000 */
#define CTL       0xBF000000
#define CTL_IRQ   0x0                   /* 1: random interrupts */
#define CTL_ACK   0x4                   /* a store drops the interrupt */
#define CTL_BERR  0x8                   /* 1: 0x1E00xxxx answers with a bus error */
#define CTL_DREADS 0xC                  /* data transfers memory has seen (reads) */
#define BERR_K1   0xBE000000
#define BERR_K0   0x9E000000

.macro CHECK reg, val, id
    li    $at, \val
    bne   \reg, $at, fail
    li    $v0, \id
.endm
.macro SETSR val
    li    $at, \val
    mtc0  $at, $12
    nop
    nop
.endm
.macro GETSR reg
    mfc0  \reg, $12
    nop
.endm
// One exception since the last check, with this cause and EPC
.macro CHECK_EXC cause, epc, id
    lw    $t8, X_COUNT($s6)
    lw    $t9, X_CAUSE($s6)
    CHECK $t8, 1, \id
    li    $at, 0x8000007C
    and   $t9, $t9, $at
    CHECK $t9, \cause, \id + 1
    lw    $t9, X_EPC($s6)
    la    $t8, \epc
    sll   $t9, $t9, 3                   // the segment depends on the pass
    sll   $t8, $t8, 3
    bne   $t9, $t8, fail
    li    $v0, \id + 2
    sw    $zero, X_COUNT($s6)
.endm

    .globl _start
_start:
    j     main
    nop

    .org  0x100                         // UTLB miss: map the page to physical 0x300000
    lui   $k1, 0xA000
    lw    $k0, X_UTLB($k1)
    nop
    addiu $k0, $k0, 1
    sw    $k0, X_UTLB($k1)
    li    $k0, 0x00300600               // PFN 0x300, D, V, cacheable
    mtc0  $k0, $2
    mfc0  $k1, $14
    nop
    tlbwr
    jr    $k1
    rfe

    .org  0x180
    mfc0  $k0, $13
    lui   $k1, 0xA000
    andi  $k0, $k0, 0x7C
    bne   $k0, $zero, 1f
    lui   $k0, CTL >> 16
    sw    $zero, CTL_ACK($k0)           // an interrupt: acknowledge and count it
    lw    $k0, X_IRQS($k1)
    nop
    addiu $k0, $k0, 1
    sw    $k0, X_IRQS($k1)
    mfc0  $k0, $14
    lw    $zero, X_IRQS($k1)
    jr    $k0
    rfe
1:  lw    $k0, X_COUNT($k1)
    nop
    addiu $k0, $k0, 1
    sw    $k0, X_COUNT($k1)
    mfc0  $k0, $14
    nop
    sw    $k0, X_EPC($k1)
    mfc0  $k0, $8
    nop
    sw    $k0, X_BADV($k1)
    mfc0  $k0, $12
    nop
    sw    $k0, X_SR($k1)
    mfc0  $k0, $13
    nop
    sw    $k0, X_CAUSE($k1)
    andi  $k0, $k0, 0x7C
    addiu $k0, $k0, -(6 << 2)
    beq   $k0, $zero, 2f                // IBE: return to $ra
    lw    $k0, X_CAUSE($k1)
    lw    $k1, X_EPC($k1)
    bgez  $k0, 3f
    nop
    addiu $k1, $k1, 4                   // in a delay slot: past the slot
3:  addiu $k1, $k1, 4
    jr    $k1
    rfe
2:  jr    $ra
    rfe

fail:
    lui   $at, 0xBAD0
    or    $v0, $v0, $at
    sll   $s7, $s7, 12
    or    $v0, $v0, $s7
    SETSR SR_BASE
    lui   $s6, 0xA000
    sw    $v0, RESULT($s6)
9:  b     9b
    nop

main:
    lui   $s6, 0xA000
    li    $s7, 0
    SETSR SR_BASE
    sw    $zero, RESULT($s6)
    lui   $t0, CTL >> 16
    sw    $zero, CTL_IRQ($t0)
    sw    $zero, CTL_BERR($t0)

pass_start:
    sw    $zero, X_COUNT($s6)
    sw    $zero, X_UTLB($s6)
    sw    $zero, X_IRQS($s6)

    // ── Cache sizes, as the PROMs find them: isolated, a marker at each power of two
    //    until one lands on index 0 ────────────────────────────────────────────────────
    SETSR SR_BASE | SR_ISC
    li    $t0, 0x80000000
    li    $t1, 0x1000
1:  addu  $t2, $t0, $t1
    sw    $zero, 0($t2)
    sll   $t1, $t1, 1
    li    $t3, 0x40000
    bne   $t1, $t3, 1b
    nop
    li    $t4, 0xA5A5A5A5
    sw    $t4, 0($t0)
    li    $t1, 0x1000
2:  addu  $t2, $t0, $t1
    lw    $t3, 0($t2)
    nop
    beq   $t3, $t4, 3f
    nop
    b     2b
    sll   $t1, $t1, 1
3:  move  $s0, $t1
    SETSR SR_BASE
    CHECK $s0, 0x8000, 1                // 32 KB data cache

    // The same with the caches swapped. The instruction fetches use the data cache now.
    SETSR SR_BASE | SR_ISC | SR_SWC
    li    $t1, 0x1000
1:  addu  $t2, $t0, $t1
    sw    $zero, 0($t2)
    sll   $t1, $t1, 1
    li    $t3, 0x40000
    bne   $t1, $t3, 1b
    nop
    sw    $t4, 0($t0)
    li    $t1, 0x1000
2:  addu  $t2, $t0, $t1
    lw    $t3, 0($t2)
    nop
    beq   $t3, $t4, 3f
    nop
    b     2b
    sll   $t1, $t1, 1
3:  move  $s0, $t1
    SETSR SR_BASE
    CHECK $s0, 0x10000, 2               // 64 KB instruction cache

    // The markers are valid words of their addresses: flush them, in both caches
    SETSR SR_BASE | SR_ISC
    li    $t0, 0x80000000
    sb    $zero, 0($t0)
    li    $t1, 0x1000
1:  addu  $t2, $t0, $t1
    sb    $zero, 0($t2)
    sll   $t1, $t1, 1
    li    $t3, 0x40000
    bne   $t1, $t3, 1b
    nop
    SETSR SR_BASE | SR_ISC | SR_SWC
    sb    $zero, 0($t0)
    li    $t1, 0x1000
1:  addu  $t2, $t0, $t1
    sb    $zero, 0($t2)
    sll   $t1, $t1, 1
    li    $t3, 0x40000
    bne   $t1, $t3, 1b
    nop
    SETSR SR_BASE

    // ── Isolated loads and stores ──────────────────────────────────────────────────────
    li    $t0, 0xA0002000
    li    $t1, 0x80002000
    li    $t2, 0x11112222
    sw    $t2, 0($t0)                   // memory
    lw    $t3, 0($t1)                   // cached: a miss, or a hit in the second pass
    lw    $t3, 0($t1)                   // a hit
    nop
    CHECK $t3, 0x11112222, 10
    GETSR $t4
    li    $t5, SR_CM
    and   $t4, $t4, $t5
    CHECK $t4, 0, 11                    // SR.CM: the last cached load hit
    li    $t6, CTL
    lw    $s1, CTL_DREADS($t6)
    SETSR SR_BASE | SR_ISC
    li    $t2, 0x33334444
    sw    $t2, 0($t1)                   // the cache only
    lw    $t3, 0($t1)
    lw    $t4, 0($t0)                   // kseg1: isolated too, or memory
    GETSR $t5
    lui   $t7, 0x8002                   // the same index, another tag
    ori   $t7, $t7, 0x2000
    lw    $t6, 0($t7)
    GETSR $t7
    SETSR SR_BASE
    CHECK $t3, 0x33334444, 12
#if ISOLATE_UNCACHED
    CHECK $t4, 0x33334444, 13
#else
    CHECK $t4, 0x11112222, 13
#endif
    CHECK $t6, 0x33334444, 14
    li    $t8, SR_CM
    and   $t5, $t5, $t8
    CHECK $t5, 0, 15                    // hit
    and   $t7, $t7, $t8
    CHECK $t7, SR_CM, 16                // miss
    li    $t6, CTL
    lw    $s2, CTL_DREADS($t6)
    addiu $s1, $s1, 2 - ISOLATE_UNCACHED // the first read of the counter, and kseg1's
    bne   $s1, $s2, fail
    li    $v0, 17
    lw    $t3, 0($t0)
    lw    $t4, 0($t1)
    CHECK $t3, 0x11112222, 18           // memory kept its word
    CHECK $t4, 0x33334444, 19           // and the cache its own
    SETSR SR_BASE | SR_ISC
#if ISOLATE_UNCACHED
    sb    $zero, 0($t0)                 // a partial store invalidates (the IP4 PROM's flush)
#else
    sb    $zero, 0($t0)                 // reaches memory, and leaves the cache its word
    lw    $s3, 0($t1)
    GETSR $s4
    sb    $zero, 0($t1)                 // a partial store invalidates
#endif
    lw    $t5, 0($t1)
    GETSR $t6
    SETSR SR_BASE
    li    $t8, SR_CM
    and   $t6, $t6, $t8
    CHECK $t6, SR_CM, 20
    lw    $t4, 0($t1)
    nop
#if ISOLATE_UNCACHED
    CHECK $t4, 0x11112222, 21           // read again from memory
#else
    CHECK $t4, 0x00112222, 21
#endif
    GETSR $t5                           // that load missed; writing SR clears CM
    SETSR SR_BASE
    GETSR $t6
    li    $t8, SR_CM
    and   $t5, $t5, $t8
    and   $t6, $t6, $t8
    CHECK $t5, SR_CM, 22
    CHECK $t6, 0, 23
#if !ISOLATE_UNCACHED
    CHECK $s3, 0x33334444, 24
    li    $t8, SR_CM
    and   $s4, $s4, $t8
    CHECK $s4, 0, 25

    // The IP7 PROM's cache test: a fill and a check of the isolated cache with the pointer and
    // the count on a kseg1 stack whose own cache lines are among those filled
    li    $t0, 0xA0002000
    li    $t1, 0x80002000
    li    $t2, 64
    SETSR SR_BASE | SR_ISC
    sw    $t1, 0x40($t0)
    sw    $t2, 0x44($t0)
1:  lw    $t3, 0x40($t0)
    li    $t4, 0xA5A5A5A5
    sw    $t4, 0($t3)
    lw    $t5, 0x44($t0)
    addiu $t3, $t3, 4
    sw    $t3, 0x40($t0)
    addiu $t5, $t5, -1
    bnez  $t5, 1b
    sw    $t5, 0x44($t0)
    sw    $t1, 0x40($t0)
    sw    $t2, 0x44($t0)
    li    $s3, 0
2:  lw    $t3, 0x40($t0)
    nop
    lw    $t4, 0($t3)
    lw    $t5, 0x44($t0)
    li    $t6, 0xA5A5A5A5
    xor   $t4, $t4, $t6
    or    $s3, $s3, $t4                 // any word that differs
    sb    $zero, 0($t3)                 // leave no line behind
    addiu $t3, $t3, 4
    sw    $t3, 0x40($t0)
    addiu $t5, $t5, -1
    bnez  $t5, 2b
    sw    $t5, 0x44($t0)
    SETSR SR_BASE
    CHECK $s3, 0, 26
    lw    $t3, 0x40($t0)
    lw    $t5, 0x44($t0)
    CHECK $t3, 0x80002100, 27
    CHECK $t5, 0, 28
#endif

    // ── Write-through, partial stores ──────────────────────────────────────────────────
    li    $t2, 0x55667788
    sw    $t2, 4($t1)
    li    $t3, 0xAB
    sb    $t3, 5($t1)                   // hit: updates the word
    li    $t3, 0xCDEF
    sh    $t3, 6($t1)
    lw    $t4, 4($t1)
    lw    $t5, 4($t0)
    CHECK $t4, 0x55ABCDEF, 30
    CHECK $t5, 0x55ABCDEF, 31
    li    $t3, 0xA1B2C3D4
    sw    $zero, 8($t1)
    sw    $zero, 12($t1)
    swl   $t3, 9($t1)
    swr   $t3, 12($t1)
    lw    $t4, 8($t1)
    lw    $t5, 12($t0)
    CHECK $t4, 0x00A1B2C3, 32
    CHECK $t5, 0xD4000000, 33
    li    $t4, 0
    lwl   $t4, 9($t1)
    lwr   $t4, 12($t1)
    nop
    CHECK $t4, 0xA1B2C3D4, 34
    lbu   $t4, 9($t1)
    lh    $t5, 10($t1)
    CHECK $t4, 0xA1, 35
    CHECK $t5, 0xFFFFB2C3, 36

    sw    $zero, 16($t0)                // the IP4 PROM's check: memory changes behind the
    li    $t2, -1                       // cache, and a partial store drops the old word
    sw    $t2, 16($t1)
    sw    $zero, 16($t0)
    lw    $t4, 16($t1)
    sb    $zero, 16($t1)
    lw    $t5, 16($t1)
    CHECK $t4, -1, 37
    CHECK $t5, 0, 38

    // ── Parity: SR.PZ writes bad parity, a load reports it in SR.PE ────────────────────
    SETSR SR_BASE | SR_PE               // clear PE
    GETSR $t3

    li    $t8, SR_PE
    and   $t3, $t3, $t8
    CHECK $t3, 0, 40
    li    $t2, 0x01000000               // a byte with odd parity
    sw    $t2, 16($t0)
    SETSR SR_BASE | SR_ISC | SR_PZ
    li    $t3, 0x01000001
    sw    $t3, 16($t1)
    SETSR SR_BASE | SR_ISC
    lw    $t4, 16($t1)
    GETSR $t5
    SETSR SR_BASE
    CHECK $t4, 0x01000001, 41
    li    $t8, SR_PE
    and   $t5, $t5, $t8
    CHECK $t5, SR_PE, 42
    GETSR $t5
    and   $t5, $t5, $t8
    CHECK $t5, SR_PE, 43                // writing 0 leaves it
    SETSR SR_BASE | SR_PE
    GETSR $t5
    li    $t8, SR_PE
    and   $t5, $t5, $t8
    CHECK $t5, 0, 44                    // writing 1 clears it
    lw    $t4, 16($t1)                  // not isolated: read again from memory
    GETSR $t5
    CHECK $t4, 0x01000000, 45
    li    $t8, SR_PE
    and   $t5, $t5, $t8
    CHECK $t5, SR_PE, 46
    SETSR SR_BASE | SR_PE

    // ── The swapped caches: code written into the I-cache runs, memory's does not ───────
    li    $t0, 0xA0003000               // jr $ra; li $v1, 1
    li    $t2, 0x03E00008
    sw    $t2, 0($t0)
    li    $t3, 0x24030001
    sw    $t3, 4($t0)
    li    $t1, 0x80003000
    SETSR SR_BASE | SR_ISC | SR_SWC
    sw    $t2, 0($t1)
    li    $t3, 0x24030002               // li $v1, 2
    sw    $t3, 4($t1)
    SETSR SR_BASE
    jalr  $t1
    nop
    CHECK $v1, 2, 50
    lw    $t4, 4($t0)
    nop
    CHECK $t4, 0x24030001, 51
    SETSR SR_BASE | SR_ISC | SR_SWC
    sb    $zero, 4($t1)                 // invalidate the word
    SETSR SR_BASE
    jalr  $t1
    nop
    CHECK $v1, 1, 52
    li    $t3, 0x24030003               // memory changes; the I-cache does not snoop
    sw    $t3, 4($t0)
    li    $t5, 0x80003800               // (leave the core's own fetch buffer)
    li    $t2, 0x03E00008
    sw    $t2, 0($t5)
    sw    $zero, 4($t5)
    jalr  $t5
    nop
    jalr  $t1
    nop
    CHECK $v1, 1, 53
    SETSR SR_BASE | SR_ISC | SR_SWC
    sb    $zero, 0($t1)
    sb    $zero, 4($t1)
    sb    $zero, 0($t5)
    sb    $zero, 4($t5)
    SETSR SR_BASE
    jalr  $t1
    nop
    CHECK $v1, 3, 54

    // ── Bus errors ─────────────────────────────────────────────────────────────────────
    li    $t0, CTL
    li    $t1, 1
    sw    $t1, CTL_BERR($t0)
    li    $t0, BERR_K1
    li    $t1, BERR_K0
    li    $t2, 0x1234
    mfc0  $s3, $8                       // BadVAddr: a bus error leaves it
x1: lw    $t2, 0($t0)                   // uncached load
    nop
    CHECK_EXC 7 << 2, x1, 60
    CHECK $t2, 0x1234, 63               // its register too
    lw    $t3, X_BADV($s6)
    nop
    bne   $t3, $s3, fail
    li    $v0, 64
x2: lbu   $t2, 9($t1)                   // cached load
    nop
    CHECK_EXC 7 << 2, x2, 65
    CHECK $t2, 0x1234, 68
x3: sw    $t2, 4($t0)                   // uncached store
    nop
    CHECK_EXC 7 << 2, x3, 70
x4: sw    $t2, 4($t1)                   // cached store
    nop
    CHECK_EXC 7 << 2, x4, 73
x5: b     1f
    lw    $t2, 0($t0)                   // in a delay slot: EPC is the branch
1:  CHECK_EXC 0x8000001C, x5, 76
    CHECK $t2, 0x1234, 79
    lui   $t3, 0x4000
    mtc1  $t3, $f2
x6: lwc1  $f2, 0($t0)                   // to the FPA
    nop
    CHECK_EXC 7 << 2, x6, 80
    mfc1  $t4, $f2
    nop
    CHECK $t4, 0x40000000, 83
    // A load's slot: the older load lands, the one with the error does not
    li    $t5, 0x7777
    sw    $t5, 0x2100($s6)
    li    $t6, 0
    lw    $t6, 0x2100($s6)
x7: lw    $t2, 0($t0)
    nop
    CHECK_EXC 7 << 2, x7, 84
    CHECK $t6, 0x7777, 87
    // Fetches: uncached, cached, and a jump to one good word before a bad one
    la    $ra, 1f
    sll   $t9, $s7, 29                 // the same place in this pass's segment
    subu  $ra, $ra, $t9
    jr    $t0
    nop
1:  lw    $t3, X_COUNT($s6)
    lw    $t4, X_CAUSE($s6)
    lw    $t5, X_EPC($s6)
    CHECK $t3, 1, 90
    li    $t8, 0x8000007C
    and   $t4, $t4, $t8
    CHECK $t4, 6 << 2, 91
    CHECK $t5, BERR_K1, 92
    sw    $zero, X_COUNT($s6)
    la    $ra, 1f
    sll   $t9, $s7, 29                 // the same place in this pass's segment
    subu  $ra, $ra, $t9
    jr    $t1
    nop
1:  lw    $t3, X_COUNT($s6)
    lw    $t5, X_EPC($s6)
    CHECK $t3, 1, 93
    CHECK $t5, BERR_K0, 94
    sw    $zero, X_COUNT($s6)
    // With the error gone the same words read well: nothing was left in a cache or in the
    // fetch buffer. The bench answers 0x1E00xxxx with "jr $ra" at 0 and address + 0x24030000
    li    $t3, CTL
    sw    $zero, CTL_BERR($t3)
    li    $v1, 0
    jalr  $t1
    nop
    CHECK $v1, 4, 95
    lw    $t4, 4($t1)
    lw    $t5, 8($t1)
    CHECK $t4, 0x24030004, 96
    CHECK $t5, 0x24030008, 97
    lw    $t3, X_COUNT($s6)
    nop
    CHECK $t3, 0, 98
    // Leave no line of that region behind for the next pass
    SETSR SR_BASE | SR_ISC
    sb    $zero, 0($t1)
    sb    $zero, 4($t1)
    sb    $zero, 8($t1)
    SETSR SR_BASE | SR_ISC | SR_SWC
    sb    $zero, 0($t1)
    sb    $zero, 4($t1)
    sb    $zero, 8($t1)
    sb    $zero, 12($t1)
    SETSR SR_BASE

    // ── TLB: a UTLB miss refilled, then cached accesses through the page ───────────────
    li    $t0, 0xA0300000
    li    $t1, 0xCAFEF00D
    li    $t2, 0x80300000               // through the cache, which may hold the word
    sw    $t1, 0x24($t2)
    sll   $t2, $s7, 13                  // a new page each pass
    ori   $t2, $t2, 0x5000
    lw    $t3, 0x24($t2)
    nop
    CHECK $t3, 0xCAFEF00D, 100
    li    $t4, 0x77
    sb    $t4, 0x27($t2)
    lbu   $t3, 0x25($t2)
    lw    $t5, 0x24($t0)
    CHECK $t3, 0xFE, 101
    CHECK $t5, 0xCAFEF077, 102
    lw    $t3, X_UTLB($s6)
    nop
    CHECK $t3, 1, 103
    lw    $t3, 0x24($t2)
    GETSR $t4
    CHECK $t3, 0xCAFEF077, 104
    li    $t8, SR_CM
    and   $t4, $t4, $t8
    CHECK $t4, 0, 105                   // from the cache

    // ── Doubles ────────────────────────────────────────────────────────────────────────
    lui   $t0, 0x3FF8                   // 1.5
    mtc1  $t0, $f1
    mtc1  $zero, $f0
    lui   $t0, 0x4004                   // 2.5
    mtc1  $t0, $f3
    mtc1  $zero, $f2
    nop
    mul.d $f4, $f0, $f2
    add.d $f4, $f4, $f0                 // 5.25
    div.d $f6, $f0, $f2                 // 0.6
    li    $t1, 0x80002200
    swc1  $f5, 0($t1)
    swc1  $f4, 4($t1)
    swc1  $f7, 8($t1)
    swc1  $f6, 12($t1)
    lw    $t2, 0($t1)
    lw    $t3, 4($t1)
    lw    $t4, 8($t1)
    lw    $t5, 12($t1)
    CHECK $t2, 0x40150000, 110
    CHECK $t3, 0, 111
    CHECK $t4, 0x3FE33333, 112
    CHECK $t5, 0x33333333, 113

    // ── One instruction a clock from the I-cache: Random counts clocks (the PROM's test)
    beq   $s7, $zero, 5f
    li    $s0, 3                        // the first rounds fill the cache
    .balign 16
4:  mfc0  $t0, $1
    nop
    nop
    nop
    nop
    mfc0  $t1, $1
    nop
    srl   $t0, $t0, 8
    srl   $t1, $t1, 8
    subu  $t2, $t0, $t1
    bgez  $t2, 6f
    nop
    addiu $t2, $t2, 56                  // it wrapped from 8 to 63
6:  addiu $s0, $s0, -1
    bne   $s0, $zero, 4b
    nop
    CHECK $t2, 5, 120
5:
    // ── Interrupts at random while a program works: a checksum over cached, uncached and
    //    mapped memory with stores, a multiply, a divide and doubles ─────────────────────
    li    $t0, CTL
    li    $t1, 1
    sw    $t1, CTL_IRQ($t0)
    SETSR SR_BASE | SR_IRQ
    li    $t0, 0x80004000
    li    $t1, 0xA0004000
    li    $s0, 256
    li    $s1, 0x12345
    li    $s2, 0
    mtc1  $zero, $f8
    mtc1  $zero, $f9
    cvt.d.w $f10, $f8                   // 0.0
    lui   $t2, 0x3FF0
    mtc1  $t2, $f9                      // 1.0 in f8/f9
1:  li    $t3, 0x41C64E6D
    multu $s1, $t3
    mflo  $s1
    addiu $s1, $s1, 0x3039
    sw    $s1, 0($t0)
    srl   $t4, $s1, 9
    sb    $t4, 1($t0)
    lw    $t5, 0($t1)                   // uncached: the store reached memory
    lw    $t6, 0($t0)
    nop
    bne   $t5, $t6, fail
    li    $v0, 130
    li    $t7, 1000
    divu  $zero, $t5, $t7
    mfhi  $t7
    addu  $s2, $s2, $t7
    xor   $s2, $s2, $t6
    add.d $f10, $f10, $f8
    addiu $t0, $t0, 4
    addiu $s0, $s0, -1
    bne   $s0, $zero, 1b
    addiu $t1, $t1, 4
    cvt.w.d $f12, $f10
    mfc1  $t3, $f12
    nop
    CHECK $t3, 256, 131
    SETSR SR_BASE
    li    $t0, CTL
    sw    $zero, CTL_IRQ($t0)
    sw    $zero, CTL_ACK($t0)
    lw    $t0, X_IRQS($s6)
    nop
    sltiu $t1, $t0, 5
    bne   $t1, $zero, fail              // interrupts were taken
    li    $v0, 132
    CHECK $s2, CHECKSUM, 133
    lw    $t3, X_COUNT($s6)
    nop
    CHECK $t3, 0, 134

    // ── BC0F/BC0T: CpCond0 is "write buffer empty", always so with no posted stores ─────
    li    $t2, 0
    li    $t3, 0x1234
    sw    $t3, 0x2100($s6)
7:  bc0f  7b                            // the PROM's wait for the write buffer
    addiu $t2, $t2, 1                   // the delay slot, once
    CHECK $t2, 1, 140
    bc0t  8f
    addiu $t2, $t2, 1                   // the delay slot runs
    addiu $t2, $t2, 16                  // passed over
8:  CHECK $t2, 2, 141
    lw    $t3, X_COUNT($s6)
    nop
    CHECK $t3, 0, 142                   // no Reserved Instruction

    // ── Again from kseg0 ───────────────────────────────────────────────────────────────
    bne   $s7, $zero, done
    nop
    li    $s7, 1
    la    $t0, pass_start
    li    $t1, 0x20000000
    subu  $t0, $t0, $t1
    jr    $t0
    nop
done:
    li    $v0, 0x600D600D
    sw    $v0, RESULT($s6)
9:  b     9b
    nop
