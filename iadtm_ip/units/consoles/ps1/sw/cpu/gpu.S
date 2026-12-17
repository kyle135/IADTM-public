// Author: Kyle D. Gilsdorf
//---------------------------------------------------------------------------------------
// gpu.S - Gate 5: the GPU's registers (GP0 rendering attributes, GP1 display control,
//         GPUSTAT, GPU info through GPUREAD), without drawing
//
// GPUSTAT bit 31 follows the video timing, so the checks mask it; the trace comparison
// checks every GPUSTAT read whole, against the reference model's video timing at the
// cycle the RTL read it. gpu_timing.S covers the timing itself.
//---------------------------------------------------------------------------------------
#include "ps1_cpu_test.inc"

#define GP0    0x810                /* offsets from $s0 = 0xBF801000 */
#define GP1    0x814
#define ISTAT  0x070

// Write \value to GP0 or GP1. Clobbers $t0.
.macro GP0W value
    li    $t0, \value
    sw    $t0, GP0($s0)
.endm
.macro GP1W value
    li    $t0, \value
    sw    $t0, GP1($s0)
.endm

// Fail unless (GPUSTAT & \mask) == \value. Clobbers $t1, $t8.
.macro STAT mask, value, id
    lw    $t1, GP1($s0)
    li    $t8, \mask
    and   $t1, $t1, $t8
    CHECK $t1, \value, \id
.endm

// Fail unless GPUREAD == \value. Clobbers $t1.
.macro GPUREAD value, id
    lw    $t1, GP0($s0)
    nop
    CHECK $t1, \value, \id
.endm

_start:
    li    $s0, 0xBF801000

    // Power-up: GPUSTAT 14802000h (display off, ready, field bit 13 set), GPUREAD 0
    STAT  0x7FFFFFFF, 0x14802000, 1
    GPUREAD 0, 2

    // GP0(E1h): bits 0-10 to GPUSTAT 0-10, bit 11 to 15; the flip bits (12-13) stay out
    GP0W  0xE10037FF
    STAT  0x0000FFFF, 0x000027FF, 36     // bit 13 is 1 with interlace off
    GP0W  0xE1003FFF
    STAT  0x0000FFFF, 0x0000A7FF, 3
    // GP0(E6h): bits 0-1 to GPUSTAT 11-12
    GP0W  0xE6000003
    STAT  0x00001800, 0x00001800, 4

    // GP1(10h) GPU info: index 2-5 the E2h-E5h values, 7 the version, 8 zero
    GP0W  0xE2012345
    GP0W  0xE3FFFFFF
    GP0W  0xE40ABCDE
    GP0W  0xE53FFFFF
    GP1W  0x10000002
    GPUREAD 0x00012345, 5
    GP1W  0x10000003
    GPUREAD 0x000FFFFF, 6
    GP1W  0x10000004
    GPUREAD 0x000ABCDE, 7
    GP1W  0x10000005
    GPUREAD 0x003FFFFF, 8
    GP1W  0x10000008
    GPUREAD 0, 9
    GP1W  0x10000007
    GPUREAD 2, 10
    // Other indexes keep the latch; 11h-1Fh are the same command; the index is bits 0-3
    GP1W  0x10000006
    GPUREAD 2, 11
    GP1W  0x1000000F
    GPUREAD 2, 12
    GP1W  0x1F000004
    GPUREAD 0x000ABCDE, 13
    GP1W  0x10FFFF12
    GPUREAD 0x00012345, 14
    // Every command 11h-1Eh is GPU info too: index 8 (0), then 7 (2)
    li    $t3, 0x11
1:  sll   $t4, $t3, 24
    ori   $t0, $t4, 8
    sw    $t0, GP1($s0)
    GPUREAD 0, 37
    ori   $t0, $t4, 7
    sw    $t0, GP1($s0)
    GPUREAD 2, 38
    addiu $t3, $t3, 1
    sltiu $at, $t3, 0x1F
    bne   $at, $zero, 1b
    nop

    // GP1(08h): display mode bits to GPUSTAT 14 and 16-22, and back
    GP1W  0x080000DF                     // all but interlace: bit 13 stays 1
    STAT  0x007F6000, 0x003F6000, 15
    GP1W  0x08000000
    STAT  0x007F6000, 0x00002000, 16

    // GP1(03h): display enable is GPUSTAT 23 (1 = off)
    GP1W  0x03000000
    STAT  0x00800000, 0, 17
    GP1W  0x03000001
    STAT  0x00800000, 0x00800000, 18
    GP1W  0x03000000

    // GP1(04h): DMA direction in 29-30; bit 25 by direction (an idle GPU: ready for
    // commands and DMA in 26 and 28, nothing to send in 27)
    GP1W  0x04000000
    STAT  0x7E000000, 0x14000000, 19
    GP1W  0x04000001
    STAT  0x7E000000, 0x36000000, 20
    GP1W  0x04000002
    STAT  0x7E000000, 0x56000000, 21
    GP1W  0x04000003
    STAT  0x7E000000, 0x74000000, 22

    // GP0(1Fh) raises the GPU interrupt (GPUSTAT 24, I_STAT bit 1); GP1(02h) clears it
    GP0W  0x1F000000
    STAT  0x01000000, 0x01000000, 23
    lw    $t1, ISTAT($s0)
    nop
    CHECK $t1, 0x002, 24
    GP1W  0x02000000
    STAT  0x01000000, 0, 25
    sw    $zero, ISTAT($s0)
    lw    $t1, ISTAT($s0)
    nop
    CHECK $t1, 0, 26

    // GP1(05h)-(07h) and (09h) leave GPUSTAT's register bits alone; commands past 1Fh
    // and unused GP0 words do nothing
    GP1W  0x05040201
    GP1W  0x06C00260
    GP1W  0x07040010
    GP1W  0x09000001
    GP1W  0x40000000
    GP1W  0x20000000
    GP0W  0xE7FFFFFF
    STAT  0x7FFFFFFF, 0x7400BFFF, 27

    // GP1(00h) resets the registers but keeps GPUREAD
    GP0W  0x1F000000
    GP1W  0x080000FF
    GP1W  0x10000007
    GP1W  0x00000000
    STAT  0x7FFFFFFF, 0x14802000, 28
    GPUREAD 2, 29
    GP1W  0x10000002
    GPUREAD 0, 30
    GP1W  0x10000003
    GPUREAD 0, 31
    GP1W  0x10000004
    GPUREAD 0, 32
    GP1W  0x10000005
    GPUREAD 0, 33
    sw    $zero, ISTAT($s0)

    // Narrow loads and other segments reach the same registers
    lhu   $t1, GP1+2($s0)
    nop
    andi  $t1, $t1, 0x7FFF
    CHECK $t1, 0x1480, 34
    li    $s1, 0x1F801000
    lw    $t1, GP1($s1)
    li    $t8, 0x7FFFFFFF
    and   $t1, $t1, $t8
    CHECK $t1, 0x14802000, 35

    END_TEST
