// Author: Kyle D. Gilsdorf
//---------------------------------------------------------------------------------------
// load_store.S - what loads and stores cost the pipeline (cpu_trace, ddr_trace)
//
// Short loops from the instruction cache, each a section marked by
// `ori $zero, $zero, N` (it starts section N). Each loop runs once first to
// fill the caches. Sections 1 to 9 have one pattern each; 10 has a vertex loop's mix of
// loads, stores and arithmetic. The sums are checked, and the trace against the reference.
//---------------------------------------------------------------------------------------
#include "ps1_cpu_test.inc"

#define RAM   0x80012000
#define SPAD  0x1F800000
#define LOOPS 64

// Run the loop body between BEGIN and FINISH once, then LOOPS times in section \n
.macro BEGIN n
    li    $s6, 1                  // the first pass: one turn
    li    $s7, 0
20\n:
    ori   $zero, $zero, 0
    beq   $s7, $zero, 21\n\()f
    nop
    ori   $zero, $zero, \n
21\n:
.endm
.macro FINISH n
    addiu $s6, $s6, -1
    bne   $s6, $zero, 21\n\()b
    nop
    ori   $zero, $zero, 0
    li    $s6, LOOPS
    beq   $s7, $zero, 20\n\()b
    li    $s7, 1
.endm

_start:
    lui   $t0, 0xFFFE             // the BIOS's cache control: I-cache and scratchpad on
    li    $t1, 0x0001E988
    sw    $t1, 0x0130($t0)
    la    $t0, cached             // go on through kseg0, so that the code is cached
    li    $t1, 0xDFFFFFFF
    and   $t0, $t0, $t1
    jr    $t0
    nop
cached:
    li    $s0, RAM
    li    $s1, SPAD
    li    $s2, 0                  // running sum
    li    $s3, 0x01020304
    move  $t0, $zero              // known data in both
1:  addu  $t1, $s0, $t0
    addu  $t2, $s1, $t0
    sw    $s3, 0($t1)
    sw    $s3, 0($t2)
    addiu $t0, $t0, 4
    slti  $t3, $t0, 256
    bne   $t3, $zero, 1b
    addu  $s3, $s3, $t0

    BEGIN 1                       // arithmetic only
    .rept 8
    addu  $t0, $t1, $t2
    xor   $t1, $t2, $t0
    .endr
    FINISH 1

    BEGIN 2                       // a store to RAM, then arithmetic
    .rept 4
    sw    $s3, 0($s0)
    addu  $t0, $t1, $t2
    xor   $t1, $t2, $t0
    addu  $t2, $t1, $t0
    .endr
    FINISH 2

    BEGIN 3                       // four stores in a row to RAM
    .rept 2
    sw    $s3, 0($s0)
    sw    $s3, 4($s0)
    sw    $s3, 8($s0)
    sw    $s3, 12($s0)
    addu  $t0, $t1, $t2
    xor   $t1, $t2, $t0
    addu  $t2, $t1, $t0
    xor   $t3, $t1, $t0
    .endr
    FINISH 3

    BEGIN 4                       // four stores in a row to the scratchpad
    .rept 2
    sw    $s3, 0($s1)
    sw    $s3, 4($s1)
    sw    $s3, 8($s1)
    sw    $s3, 12($s1)
    addu  $t0, $t1, $t2
    xor   $t1, $t2, $t0
    addu  $t2, $t1, $t0
    xor   $t3, $t1, $t0
    .endr
    FINISH 4

    BEGIN 5                       // a store and a load in turn, RAM
    .rept 4
    sw    $s3, 0($s0)
    lw    $t0, 32($s0)
    addu  $t1, $t2, $t3
    xor   $t2, $t0, $t1
    .endr
    FINISH 5

    BEGIN 6                       // a RAM load, its value read by the second instruction
    .rept 4
    lw    $t0, 32($s0)
    addu  $t1, $t2, $t3
    addu  $s2, $s2, $t0
    xor   $t2, $t1, $t3
    .endr
    FINISH 6

    BEGIN 7                       // ... by the third
    .rept 4
    lw    $t0, 32($s0)
    addu  $t1, $t2, $t3
    xor   $t2, $t1, $t3
    addu  $s2, $s2, $t0
    .endr
    FINISH 7

    BEGIN 8                       // two RAM loads in a row
    .rept 4
    lw    $t0, 32($s0)
    lw    $t1, 36($s0)
    addu  $s2, $s2, $t0
    addu  $s2, $s2, $t1
    .endr
    FINISH 8

    BEGIN 9                       // a scratchpad load, read by the second instruction
    .rept 4
    lw    $t0, 32($s1)
    addu  $t1, $t2, $t3
    addu  $s2, $s2, $t0
    xor   $t2, $t1, $t3
    .endr
    FINISH 9

    BEGIN 10                      // a vertex loop: 24 instructions, 5 loads, 3 stores
    lw    $t0, 32($s0)
    lw    $t1, 36($s0)
    sll   $t4, $t0, 16
    sra   $t4, $t4, 16
    addu  $t5, $t1, $t4
    lhu   $t2, 40($s0)
    nop
    addu  $t5, $t5, $t2
    sw    $t5, 0($s1)
    lw    $t3, 4($s1)
    srl   $t6, $t5, 2
    and   $t6, $t6, $s3
    addu  $t7, $t6, $t3
    sw    $t7, 64($s0)
    sw    $t6, 68($s0)
    lw    $t8, 8($s1)
    slt   $t9, $t7, $t6
    addu  $s2, $s2, $t8
    beq   $t9, $zero, 2f
    addu  $s2, $s2, $t5
    addu  $s2, $s2, $t7
2:
    FINISH 10

    ori   $zero, $zero, 0
    move  $t4, $s2                // the sum: any value lost or late changes it
    CHECK $t4, 0xA14A2AD0, 1
    END_TEST
