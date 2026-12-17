// Author: Kyle D. Gilsdorf
//---------------------------------------------------------------------------------------
// vram.S - Gate 5: VRAM through the GP0 FIFO: CPU-to-VRAM (A0h), VRAM-to-CPU (C0h),
//          fill (02h) and VRAM-to-VRAM copy (80h)
//
// Everything is read back through GPUREAD. How long a command keeps the GPU busy is
// ps1_gpu's own timing (a FIFO word or a pixel per cycle, two per copied pixel), so the
// checks wait for GPUSTAT's idle bit; the trace comparison checks every GPUSTAT read
// against the reference model's copy of that timing.
//---------------------------------------------------------------------------------------
#include "ps1_cpu_test.inc"

#define GP0    0x810                /* offsets from $s0 = 0xBF801000 */
#define GP1    0x814

.macro GP0W value
    li    $t0, \value
    sw    $t0, GP0($s0)
.endm
.macro GP1W value
    li    $t0, \value
    sw    $t0, GP1($s0)
.endm

// Wait for GPUSTAT bit 26 (idle). Clobbers $t1, $t2.
.macro IDLE id
    li    $t2, 100000
1:  lw    $t1, GP1($s0)
    addiu $t2, $t2, -1
    beq   $t2, $zero, fail
    addiu $k1, $zero, \id
    srl   $t1, $t1, 26
    andi  $t1, $t1, 1
    beq   $t1, $zero, 1b
    nop
.endm

// Read GPUREAD and check it. Clobbers $t1.
.macro READ value, id
    lw    $t1, GP0($s0)
    nop
    CHECK $t1, \value, \id
.endm

// C0h: start a VRAM-to-CPU transfer of \w x \h at (\x, \y)
.macro FETCH x, y, w, h
    GP0W  0xC0000000
    GP0W  (\y << 16) | \x
    GP0W  (\h << 16) | \w
.endm

_start:
    li    $s0, 0xBF801000

    // CPU-to-VRAM, 4 x 2 at (10h, 20h), then back
    GP0W  0xA0000000
    GP0W  0x00200010
    GP0W  0x00020004
    GP0W  0x22221111
    GP0W  0x44443333
    GP0W  0x66665555
    GP0W  0x88887777
    IDLE  1
    FETCH 0x10, 0x20, 4, 2
    lw    $t1, GP1($s0)              // bit 27 while the first word is fetched
    nop
    srl   $t1, $t1, 27
    andi  $t1, $t1, 1
    CHECK $t1, 1, 31
    READ  0x22221111, 2
    READ  0x44443333, 3
    lw    $t1, GP1($s0)              // bit 27: still sending
    nop
    srl   $t1, $t1, 27
    andi  $t1, $t1, 1
    CHECK $t1, 1, 4
    READ  0x66665555, 5
    READ  0x88887777, 6
    IDLE  7                          // done: idle, bit 27 clear
    lw    $t1, GP1($s0)
    nop
    srl   $t1, $t1, 27
    andi  $t1, $t1, 1
    CHECK $t1, 0, 8
    READ  0x88887777, 9              // GPUREAD keeps the last word

    // An odd width: the last word's second pixel is dropped on the way in; on the way
    // out it is the next pixel in raster order (here the start of the next row)
    GP0W  0xA0000000
    GP0W  0x00100100
    GP0W  0x00010003
    GP0W  0xBBBBAAAA
    GP0W  0xDDDDCCCC
    IDLE  10
    FETCH 0x100, 0x10, 3, 1
    READ  0xBBBBAAAA, 11             // straight after the parameters: may wait
    READ  0x0000CCCC, 12

    // Fill: 24-bit colour to 15-bit; x down and width up to 16 pixels
    GP0W  0x02FF8040                 // r 40h, g 80h, b FFh: 7E08h
    GP0W  0x00300023                 // (20h, 30h)
    GP0W  0x00020011                 // 32 x 2
    lw    $t1, GP1($s0)              // busy
    IDLE  13
    FETCH 0x1F, 0x30, 2, 1           // the pixel before, and the first
    READ  0x7E080000, 14
    FETCH 0x3F, 0x31, 2, 1           // the last, and the one after
    READ  0x00007E08, 15

    // VRAM-to-VRAM copy with the mask bit set (E6h bit 0), 4 x 2 to (200h, 100h)
    GP0W  0xE6000001
    GP0W  0x80000000
    GP0W  0x00200010
    GP0W  0x01000200
    GP0W  0x00020004
    IDLE  16
    GP0W  0xE6000000
    FETCH 0x200, 0x100, 4, 2
    READ  0xA2229111, 17
    READ  0xC444B333, 18
    READ  0xE666D555, 19
    READ  0x8888F777, 20

    // CPU-to-VRAM wraps around VRAM: 2 x 2 at (3FFh, 1FFh)
    GP0W  0xA0000000
    GP0W  0x01FF03FF
    GP0W  0x00020002
    GP0W  0x00020001                 // (3FFh, 1FFh), (0, 1FFh)
    GP0W  0x00040003                 // (3FFh, 0), (0, 0)
    IDLE  21
    FETCH 0x3FF, 0x1FF, 2, 1
    READ  0x00020001, 22
    FETCH 0x000, 0x000, 1, 1         // (0, 0), then (0, 1)
    READ  0x00000004, 23

    // GP1(01h) stops a transfer: 16 x 1 with two words sent writes four pixels
    GP0W  0xA0000000
    GP0W  0x00400000
    GP0W  0x00010010
    GP0W  0x12341234
    GP0W  0x56785678
    GP1W  0x01000000
    IDLE  24
    FETCH 0, 0x40, 6, 1
    READ  0x12341234, 25
    READ  0x56785678, 26
    READ  0x00000000, 27

    // The FIFO holds 16 words: during a long fill, 20 E1h words leave the 16th
    GP0W  0x02000000
    GP0W  0x01000000                 // (0, 100h)
    GP0W  0x001003FF                 // 1024 (3FFh rounded up) x 16
    li    $t3, 1
2:  lui   $t0, 0xE100
    or    $t0, $t0, $t3
    sw    $t0, GP0($s0)
    addiu $t3, $t3, 1
    sltiu $at, $t3, 21
    bne   $at, $zero, 2b
    nop
    GP1W  0x04000001                 // DMA direction FIFO: bit 25 is "not full"
    lw    $t1, GP1($s0)
    nop
    srl   $t1, $t1, 25
    andi  $t1, $t1, 0x9              // bits 25 and 28: full, and busy filling
    CHECK $t1, 0, 28
    IDLE  29
    lw    $t1, GP1($s0)
    nop
    andi  $t1, $t1, 0x7FF
    CHECK $t1, 16, 30
    GP1W  0x04000000

    END_TEST
