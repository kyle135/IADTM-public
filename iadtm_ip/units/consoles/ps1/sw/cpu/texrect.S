// Author: Kyle D. Gilsdorf
//---------------------------------------------------------------------------------------
// texrect.S - Gate 5: textured rectangles (GP0 64h-7Fh)
//
// The texture page is E1h's (x base bits 0-3 * 64, y base bit 4 * 256, colour mode bits
// 7-8); the CLUT word sits in the UV word's upper half (x = bits 0-5 * 16, y = bits
// 6-14). A texel of 0000h is not drawn, semi-transparency applies only to texels with
// bit 15 set, modulation is (texel * colour) >> 7 clamped (raw: the texel as it is), the
// E2h window is (u & ~(mask * 8)) | ((offset & mask) * 8), E1h bits 12-13 flip, and the
// CLUT cache reloads only when the CLUT word changes (GP0 01h empties it).
//---------------------------------------------------------------------------------------
#include "ps1_cpu_test.inc"

#define GP0    0x810                /* offsets from $s0 = 0xBF801000 */
#define GP1    0x814
#define BUF_A  0xA0010000           /* read-back buffers in RAM */
#define BUF_B  0xA0012000

.macro GP0W value
    li    $t0, \value
    sw    $t0, GP0($s0)
.endm

.macro IDLE id
    li    $t2, 400000
1:  lw    $t1, GP1($s0)
    addiu $t2, $t2, -1
    beq   $t2, $zero, fail
    addiu $k1, $zero, \id
    srl   $t1, $t1, 26
    andi  $t1, $t1, 1
    beq   $t1, $zero, 1b
    nop
.endm

// Read a w x h area (w * h even) into \buf. Clobbers $t0-$t4.
.macro GRAB x, y, w, h, buf
    GP0W  0xC0000000
    GP0W  (\y << 16) | \x
    GP0W  (\h << 16) | \w
    li    $t3, (\w * \h) / 2
    li    $t4, \buf
2:  lw    $t1, GP0($s0)
    addiu $t3, $t3, -1
    sw    $t1, 0($t4)
    bne   $t3, $zero, 2b
    addiu $t4, $t4, 4
.endm

// Fail unless \n words at BUF_A and BUF_B match. Clobbers $t1-$t5.
.macro SAME n, id
    li    $t3, \n
    li    $t4, BUF_A
    li    $t5, BUF_B
3:  lw    $t1, 0($t4)
    lw    $t2, 0($t5)
    addiu $t3, $t3, -1
    bne   $t1, $t2, fail
    addiu $k1, $zero, \id
    addiu $t4, $t4, 4
    bne   $t3, $zero, 3b
    addiu $t5, $t5, 4
.endm

// Fail unless word \i of BUF_A is \value. Clobbers $t1, $t4.
.macro WORD i, value, id
    li    $t4, BUF_A
    lw    $t1, 4 * \i($t4)
    nop
    CHECK $t1, \value, \id
.endm

// Write two pixels (lo, hi) at (x, y) with A0h
.macro PIX2 x, y, lo, hi
    GP0W  0xA0000000
    GP0W  (\y << 16) | \x
    GP0W  0x00010002
    GP0W  (\hi << 16) | \lo
.endm

// Textured rectangle, variable size: command, (x, y), UV + CLUT word, w x h
.macro TRECT cmd, x, y, uvclut, w, h
    GP0W  \cmd
    GP0W  (\y << 16) | \x
    GP0W  \uvclut
    GP0W  (\h << 16) | \w
.endm

_start:
    li    $s0, 0xBF801000
    GP0W  0xE3000000
    GP0W  0xE407FFFF
    GP0W  0xE5000000
    GP0W  0x02202020                 // grey 1084h under every target
    GP0W  0x01000100
    GP0W  0x00400100
    IDLE  31                         // a long fill: let the FIFO drain

    // 15-bit direct, raw, page x 200h: a 0000h texel leaves the grey
    PIX2  0x200, 0, 0x0001, 0x0002
    PIX2  0x202, 0, 0x0003, 0x0004
    PIX2  0x200, 1, 0x8005, 0x0000
    PIX2  0x202, 1, 0x7FFF, 0x0010
    GP0W  0xE1000108                 // page x 8 * 64, 15-bit
    TRECT 0x65000000, 0x100, 0x100, 0x00000000, 4, 2
    IDLE  1
    GRAB  0x100, 0x100, 4, 2, BUF_A
    WORD  0, 0x00020001, 2
    WORD  1, 0x00040003, 3
    WORD  2, 0x10848005, 4
    WORD  3, 0x00107FFF, 5

    // 4-bit CLUT, page x 240h: word 3210h holds indices 0-3; CLUT at (300h, 10h)
    PIX2  0x240, 0, 0x3210, 0x0000
    PIX2  0x300, 0x10, 0x0000, 0x001F
    PIX2  0x302, 0x10, 0x03E0, 0x7C00
    GP0W  0xE1000009
    TRECT 0x65000000, 0x100, 0x104, 0x04300000, 4, 1
    IDLE  6
    GRAB  0x100, 0x104, 4, 1, BUF_A
    WORD  0, 0x001F1084, 7           // index 0 is 0000h: not drawn
    WORD  1, 0x7C0003E0, 8

    // 8-bit CLUT, page x 280h: bytes 1, 2; CLUT at (300h, 11h)
    PIX2  0x280, 0, 0x0201, 0x0000
    PIX2  0x300, 0x11, 0x0000, 0x1111
    PIX2  0x302, 0x11, 0x2222, 0x0000
    GP0W  0xE100008A
    TRECT 0x65000000, 0x100, 0x106, 0x04700000, 2, 1
    IDLE  9
    GRAB  0x100, 0x106, 2, 1, BUF_A
    WORD  0, 0x22221111, 10

    // Modulation: 7FFFh with (80h, 40h, FFh) gives (31, 15, 31); 0001h with 80h gives 1
    GP0W  0xE1000108
    PIX2  0x204, 0, 0x7FFF, 0x0001
    TRECT 0x64FF4080, 0x100, 0x108, 0x00000004, 1, 1
    TRECT 0x64000080, 0x101, 0x108, 0x00000005, 1, 1
    IDLE  11
    GRAB  0x100, 0x108, 2, 1, BUF_A
    WORD  0, 0x00017DFF, 12

    // The window: mask 1, offset 1 in x, so u 0-3 reads 8-11
    PIX2  0x208, 0, 0x0A0A, 0x0B0B
    PIX2  0x20A, 0, 0x0C0C, 0x0D0D
    GP0W  0xE2000401
    TRECT 0x65000000, 0x100, 0x10A, 0x00000000, 4, 1
    IDLE  13
    GP0W  0xE2000000
    GRAB  0x100, 0x10A, 4, 1, BUF_A
    WORD  0, 0x0B0B0A0A, 14
    WORD  1, 0x0D0D0C0C, 15

    // X flip (E1h bit 12): from u 3 down
    GP0W  0xE1001108
    TRECT 0x65000000, 0x100, 0x10C, 0x00000003, 4, 1
    IDLE  16
    GP0W  0xE1000108
    GRAB  0x100, 0x10C, 4, 1, BUF_A
    WORD  0, 0x00030004, 17
    WORD  1, 0x00010002, 18

    // Clipped on the left by the drawing area: the first drawn pixel reads u 1
    GP0W  0xE3000101
    TRECT 0x65000000, 0x100, 0x10E, 0x00000000, 4, 1
    IDLE  19
    GP0W  0xE3000000
    GRAB  0x100, 0x10E, 4, 1, BUF_A
    WORD  0, 0x00021084, 20
    WORD  1, 0x00040003, 21

    // Semi-transparency (mode 1, B + F) only where the texel has bit 15: 8005h blends
    // over grey (4,4,4) to (9,4,4) with bit 15 kept, 0001h stays opaque
    GP0W  0xE1000128
    PIX2  0x206, 0, 0x8005, 0x0001
    TRECT 0x67000000, 0x100, 0x110, 0x00000006, 2, 1
    IDLE  22
    GP0W  0xE1000108
    GRAB  0x100, 0x110, 2, 1, BUF_A
    WORD  0, 0x00019089, 23

    // The CLUT cache: change entry 1 under an unchanged CLUT word and the old colour
    // stays, until GP0 01h empties the cache
    GP0W  0xE1000009
    TRECT 0x65000000, 0x100, 0x112, 0x04300000, 2, 1
    PIX2  0x300, 0x10, 0x0000, 0x5555
    TRECT 0x65000000, 0x102, 0x112, 0x04300000, 2, 1
    GP0W  0x01000000
    TRECT 0x65000000, 0x104, 0x112, 0x04300000, 2, 1
    IDLE  24
    GRAB  0x100, 0x112, 6, 1, BUF_A
    WORD  0, 0x001F1084, 25
    WORD  1, 0x001F1084, 26          // stale
    WORD  2, 0x55551084, 27          // reloaded

    // Two rectangles with one CLUT, then one with another: the third loads its own (the
    // cache's CLUT word is compared with this rectangle's, not with the one before)
    PIX2  0x300, 0x12, 0x0000, 0x2A2A
    GP0W  0x01000000
    TRECT 0x65000000, 0x100, 0x113, 0x04300000, 2, 1
    TRECT 0x65000000, 0x102, 0x113, 0x04300000, 2, 1
    TRECT 0x65000000, 0x104, 0x113, 0x04B00000, 2, 1
    IDLE  32
    GRAB  0x100, 0x113, 6, 1, BUF_A
    WORD  0, 0x55551084, 33
    WORD  1, 0x55551084, 34
    WORD  2, 0x2A2A1084, 35

    // The mask bit from E6h bit 0, and a 16 x 16 fixed-size rectangle (7Dh, raw)
    GP0W  0xE6000001
    GP0W  0xE1000108
    GP0W  0x7D000000
    GP0W  0x01140100
    GP0W  0x00000000
    IDLE  28
    GP0W  0xE6000000
    GRAB  0x100, 0x114, 4, 2, BUF_A
    WORD  0, 0x80028001, 29
    WORD  3, 0x80108000 | 0x7FFF, 30

    END_TEST
