// Author: Kyle D. Gilsdorf
//---------------------------------------------------------------------------------------
// posted_stores.S - what must not overtake a store that left the pipeline early
// (mips32_1's POSTED_STORES; every check also holds without it)
//
// The body runs from kseg0 with the instruction cache on, three times, so from the second
// pass on its fetches do not wait for the stores. Then:
//   1. a load right after 1 to 4 stores reads what they wrote, at every access size;
//   2. scratchpad and main RAM stores mixed, read back at once;
//   3. code written through kseg1 and run from there by the next instructions: the fetch
//      may not use words read before the stores, in a line run just before;
//      and the same with only scratchpad stores before it, which leave the bus free;
//   4. interrupts enabled right after the store that acknowledges one: none is taken;
//   5. an exception right after stores: the handler's loads and stores come after them;
//   6. a store that faults after two that do not.
//---------------------------------------------------------------------------------------
#include "ps1_cpu_test.inc"
#include "ps1_cpu_exc.inc"

#define BODY_K0 0x80004000
#define BODY_K1 0xA0004000
#define BUF_K0  0x80012000
#define CODE_RW 0xA0013000
#define SPAD    0x1F800000
#define ADDIU_V0_ZERO 0x24020000     /* addiu $v0,$zero,imm */
#define JR_RA         0x03E00008

_start:
    j     main
    nop

    .org  0x180
    EXC_HANDLER

main:
    EXC_INIT
    lui   $t1, 0xFFFE
    li    $t0, 0x800                 // instruction cache on
    sw    $t0, 0x130($t1)
    la    $t0, body
    la    $t1, body_end
    li    $t2, BODY_K1
1:  lw    $t3, 0($t0)
    addiu $t0, $t0, 4
    sw    $t3, 0($t2)
    bne   $t0, $t1, 1b
    addiu $t2, $t2, 4
    li    $t2, BODY_K0
    jr    $t2
    nop

body:
    li    $s0, BUF_K0
    li    $s1, SPAD
    li    $s2, CODE_RW
    li    $s3, 3                     // passes
    li    $s4, 0                     // exceptions so far
pass:
    li    $t0, 0x11223344
    addu  $t0, $t0, $s3
    nor   $t1, $t0, $zero
    li    $t2, 0x55667788
    sw    $t0, 0($s0)                // one store, then its word
    lw    $t4, 0($s0)
    sw    $t1, 0($s0)                // four stores, then the first's word
    sw    $t2, 4($s0)
    sw    $t0, 8($s0)
    sw    $t1, 12($s0)
    lw    $t5, 0($s0)
    lw    $t6, 12($s0)
    bne   $t4, $t0, fail
    li    $k1, 1
    bne   $t5, $t1, fail
    li    $k1, 2
    bne   $t6, $t1, fail
    li    $k1, 3
    sw    $zero, 16($s0)             // bytes and halfwords into one word
    sb    $t2, 16($s0)
    sb    $t2, 17($s0)
    sh    $t2, 18($s0)
    lw    $t4, 16($s0)
    li    $at, 0x77888888
    bne   $t4, $at, fail
    li    $k1, 4
    sw    $zero, 20($s0)             // an unaligned word across two
    sw    $zero, 24($s0)
    swr   $t2, 21($s0)
    swl   $t2, 24($s0)
    lw    $t4, 20($s0)
    lw    $t5, 24($s0)
    li    $at, 0x66778800
    bne   $t4, $at, fail
    li    $k1, 5
    li    $at, 0x00000055
    bne   $t5, $at, fail
    li    $k1, 6

    sw    $t0, 32($s0)               // main RAM and the scratchpad
    sw    $t1, 0($s1)
    sw    $t2, 36($s0)
    sw    $t0, 4($s1)
    lw    $t4, 4($s1)
    lw    $t5, 36($s0)
    lw    $t6, 0($s1)
    bne   $t4, $t0, fail
    li    $k1, 7
    bne   $t5, $t2, fail
    li    $k1, 8
    bne   $t6, $t1, fail
    li    $k1, 9

    li    $s5, 4                     // rewrite a routine four times, run it each time
    li    $s6, JR_RA
1:  li    $t3, ADDIU_V0_ZERO
    addu  $t3, $t3, $s5
    sw    $zero, 40($s0)             // the buffer is full before the code's stores
    sw    $zero, 44($s0)
    sw    $s6, 4($s2)
    sw    $zero, 8($s2)
    sw    $t3, 0($s2)
    jalr  $s2                    // (a store in this delay slot would come after the fetch)
    nop
    bne   $v0, $s5, fail
    li    $k1, 10
    addiu $s5, $s5, -1
    bne   $s5, $zero, 1b
    nop

    li    $t3, ADDIU_V0_ZERO + 0x100
    addu  $t3, $t3, $s3
    jalr  $s2                    // its line is in the fetch buffer again
    nop
    sw    $t0, 8($s1)
    sw    $t3, 0($s2)
    jalr  $s2
    nop
    addiu $v0, $v0, -0x100
    bne   $v0, $s3, fail
    li    $k1, 21
    li    $t3, ADDIU_V0_ZERO + 0x200
    addu  $t3, $t3, $s3
    jalr  $s2                    // its line is in the fetch buffer again
    nop
    sw    $t0, 8($s1)
    sw    $t0, 12($s1)
    sw    $t3, 0($s2)
    jalr  $s2
    nop
    addiu $v0, $v0, -0x200
    bne   $v0, $s3, fail
    li    $k1, 22
    li    $t3, ADDIU_V0_ZERO + 0x300
    addu  $t3, $t3, $s3
    jalr  $s2                    // its line is in the fetch buffer again
    nop
    sw    $t0, 8($s1)
    sw    $t0, 12($s1)
    sw    $t0, 16($s1)
    sw    $t3, 0($s2)
    jalr  $s2
    nop
    addiu $v0, $v0, -0x300
    bne   $v0, $s3, fail
    li    $k1, 23
    li    $t3, ADDIU_V0_ZERO + 0x400
    addu  $t3, $t3, $s3
    jalr  $s2                    // its line is in the fetch buffer again
    nop
    sw    $t0, 8($s1)
    sw    $t0, 12($s1)
    sw    $t0, 16($s1)
    sw    $t0, 20($s1)
    sw    $t3, 0($s2)
    jalr  $s2
    nop
    addiu $v0, $v0, -0x400
    bne   $v0, $s3, fail
    li    $k1, 24
    li    $t3, ADDIU_V0_ZERO + 0x500
    addu  $t3, $t3, $s3
    jalr  $s2                    // its line is in the fetch buffer again
    nop
    sw    $t0, 8($s1)
    sw    $t0, 12($s1)
    sw    $t0, 16($s1)
    sw    $t0, 20($s1)
    sw    $t0, 24($s1)
    sw    $t3, 0($s2)
    jalr  $s2
    nop
    addiu $v0, $v0, -0x500
    bne   $v0, $s3, fail
    li    $k1, 25
    // Four stores, then the two that lower and acknowledge an interrupt, then interrupts
    // on: none may come. (The NOPs are for the bus without POSTED_STORES.)
    li    $t9, 0xBF800000
    li    $t3, 1
    sw    $t3, 0x1074($t9)           // I_MASK: source 0
    ori   $t8, $t9, 0x2104
    sw    $t3, 0($t8)                // raise it
    lw    $zero, 0x1074($t9)
    li    $t3, 0x00400401            // BEV, IM2, IEc
    lw    $zero, 0x1074($t9)
    sw    $zero, 0($t8)
    sw    $t0, 64($s0)
    sw    $t1, 68($s0)
    sw    $t2, 72($s0)
    sw    $t0, 76($s0)
    sw    $zero, 0x1070($t9)         // acknowledge
    .rept 10
    nop
    .endr
    mtc0  $t3, $12
    nop
    nop
    nop
    nop
    li    $t3, 0x00400000
    mtc0  $t3, $12
    nop
    nop
    nop

    sw    $t0, 48($s0)
    sw    $t1, 52($s0)
    syscall
    addiu $s4, $s4, 1
    lw    $t4, 52($s0)
    nop
    bne   $t4, $t1, fail
    li    $k1, 11

    sw    $t1, 56($s0)
    sw    $t0, 60($s0)
    sw    $t2, 62($s0)               // AdES: nothing written
    addiu $s4, $s4, 1
    lw    $t4, 60($s0)
    lw    $t5, 56($s0)
    bne   $t4, $t0, fail
    li    $k1, 12
    bne   $t5, $t1, fail
    li    $k1, 13
    li    $t8, 0xA0001000
    lw    $t8, 0($t8)                // EXC_COUNT
    nop
    bne   $t8, $s4, fail
    li    $k1, 14

    addiu $s3, $s3, -1
    bne   $s3, $zero, pass
    nop
    END_TEST
    nop
body_end:
