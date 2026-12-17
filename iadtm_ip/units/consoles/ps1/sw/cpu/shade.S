// Author: Kyle D. Gilsdorf
//---------------------------------------------------------------------------------------
// shade.S - Gate 5: Gouraud-shaded triangles and quads (GP0 30h-33h, 38h-3Bh)
//
// The colour at (x, y) is C_tl * 2^24 + 2^23 + dC/dx (x - x_tl) + dC/dy (y - y_tl), mod 2^32,
// per 8-bit channel (the top byte), with each step (N * 4096 / det, truncated) << 12 and
// the origin chosen by x (DuckStation's rasterizer). With E1h bit 9 the 4 x 4 dither
// offset is added before the shift to 5 bits. The checks here are worked by hand; the
// trace comparison checks every pixel read against the reference model.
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

// Flat triangle in red at (x, y) + three vertex offsets
.macro TRI cmd, xa, ya, xb, yb, xc, yc
    GP0W  \cmd
    GP0W  ((\ya) << 16) | ((\xa) & 0x7FF)
    GP0W  ((\yb) << 16) | ((\xb) & 0x7FF)
    GP0W  ((\yc) << 16) | ((\xc) & 0x7FF)
.endm

// Shaded triangle: colours c0-c2 at (xa, ya), (xb, yb), (xc, yc)
.macro STRI cmd, c0, xa, ya, c1, xb, yb, c2, xc, yc
    GP0W  \cmd | \c0
    GP0W  ((\ya) << 16) | ((\xa) & 0x7FF)
    GP0W  \c1
    GP0W  ((\yb) << 16) | ((\xb) & 0x7FF)
    GP0W  \c2
    GP0W  ((\yc) << 16) | ((\xc) & 0x7FF)
.endm

_start:
    li    $s0, 0xBF801000
    GP0W  0xE3000000
    GP0W  0xE407FFFF
    GP0W  0xE5000000
    GP0W  0xE1000000                 // no dithering

    // Red 0 at (0,0) and (0,32), 128 at (32,0): dR/dx = 4 per pixel, so pixel x is 4x,
    // x >> 1 in 5 bits
    STRI  0x30000000, 0x00, 0x100, 0x100, 0x80, 0x120, 0x100, 0x00, 0x100, 0x120
    IDLE  1
    GRAB  0x100, 0x100, 32, 2, BUF_A
    WORD  0, 0x00000000, 2           // x 0, 1
    WORD  5, 0x00050005, 3           // x 10, 11
    WORD  15, 0x000F000F, 4          // x 30, 31: 120 and 124, both 15
    WORD  16, 0x00000000, 5          // row 1: x 0, 1

    // A uniform quad, red 64, with and without dithering: (64 + M[y&3][x&3]) >> 3
    GP0W  0xE1000200                 // dither
    GP0W  0x38000040
    GP0W  0x01400140
    GP0W  0x00000040
    GP0W  0x01400148
    GP0W  0x00000040
    GP0W  0x01480140
    GP0W  0x00000040
    GP0W  0x01480148
    GP0W  0xE1000000
    GP0W  0x38000040
    GP0W  0x01400150
    GP0W  0x00000040
    GP0W  0x01400158
    GP0W  0x00000040
    GP0W  0x01480150
    GP0W  0x00000040
    GP0W  0x01480158
    IDLE  6
    GRAB  0x140, 0x140, 8, 4, BUF_A
    WORD  0, 0x00080007, 7           // row 0: 7 8 7 8
    WORD  1, 0x00080007, 8
    WORD  4, 0x00070008, 9           // row 1: 8 7 8 7
    WORD  8, 0x00080007, 10          // row 2: 7 8 7 8
    WORD  12, 0x00070008, 11         // row 3: 8 7 8 7
    GRAB  0x150, 0x140, 8, 4, BUF_A
    WORD  0, 0x00080008, 12          // no dithering: 8
    WORD  13, 0x00080008, 13

    // Dithering clamps at both ends: colour 0 stays 0, 255 stays 31 (all channels)
    GP0W  0xE1000200
    STRI  0x30000000, 0x000000, 0x180, 0x140, 0x000000, 0x188, 0x140, 0x000000, 0x180, 0x148
    STRI  0x30000000, 0xFFFFFF, 0x190, 0x140, 0xFFFFFF, 0x198, 0x140, 0xFFFFFF, 0x190, 0x148
    IDLE  14
    GP0W  0xE1000000
    GRAB  0x180, 0x140, 4, 1, BUF_A
    WORD  0, 0, 15
    WORD  1, 0, 16
    GRAB  0x190, 0x140, 4, 1, BUF_A
    WORD  0, 0x7FFF7FFF, 17
    WORD  1, 0x7FFF7FFF, 18

    // A shaded quad with four colours, semi-transparent, and a steep shaded triangle
    // (checked by the trace)
    GP0W  0xE1000220
    GP0W  0x3A0000FF
    GP0W  0x01800100
    GP0W  0x0000FF00
    GP0W  0x0180010F
    GP0W  0x00FF0000
    GP0W  0x018C0100
    GP0W  0x00FFFFFF
    GP0W  0x018C010F
    STRI  0x30000000, 0x123456, 0x121, 0x180, 0xFEDCBA, 0x12A, 0x183, 0x0F0F0F, 0x123, 0x18F
    IDLE  19
    GP0W  0xE1000000
    GRAB  0x100, 0x180, 16, 16, BUF_A
    GRAB  0x120, 0x180, 12, 16, BUF_A

    // Ties for the shading origin (two vertices share the smallest x). Choosing the other
    // tied vertex moves the result by the gradient's truncation error times their
    // distance, so these are tall (300 rows between the tied vertices) and their colours
    // do not divide evenly; the quad's second half, (v2, v1, v3), has the same tie between
    // v2 and v1 (checked by the trace)
    GP0W  0xE1000000
    STRI  0x30000000, 0x0B1D37, 0x300, 0x000, 0xC86413, 0x300, 0x12C, 0x3277E1, 0x31B, 0x095
    GP0W  0x380B1D37
    GP0W  0x00000340
    GP0W  0x00C86413
    GP0W  0x00010324
    GP0W  0x003277E1
    GP0W  0x012D0324
    GP0W  0x006F0A9C
    GP0W  0x012E0340
    IDLE  20
    GRAB  0x300, 0x000, 32, 304, BUF_A
    GRAB  0x320, 0x000, 32, 304, BUF_A

    END_TEST
