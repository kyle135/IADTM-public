// Author: Kyle D. Gilsdorf
//---------------------------------------------------------------------------------------
// tri.S - Gate 5: flat triangles and quads (GP0 20h-23h, 28h-2Bh)
//
// Coverage: rows y0 <= y < y2 of the y-sorted vertices; on each row ceil(left crossing)
// <= x < ceil(right crossing) (DuckStation's rule). Each area is read back through
// GPUREAD into RAM; the trace comparison checks every pixel against the reference
// model, which computes the crossings with exact fractions. The checks here are the
// ones that need no table: hand-worked rows, the same triangle in all six vertex
// orders, a quad whose halves must meet without a gap or an overlap, and culling.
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

_start:
    li    $s0, 0xBF801000
    GP0W  0xE3000000                 // drawing area: all of VRAM
    GP0W  0xE407FFFF
    GP0W  0xE5000000

    // (0,0), (8,0), (0,8) at (100h, 100h): row y has x 0 .. 7-y; row 8 is empty
    TRI   0x200000FF, 0x100, 0x100, 0x108, 0x100, 0x100, 0x108
    IDLE  1
    GRAB  0x100, 0x100, 10, 10, BUF_A
    WORD  0, 0x001F001F, 2           // row 0: x 0-1
    WORD  3, 0x001F001F, 3           // row 0: x 6-7
    WORD  4, 0x00000000, 4           // row 0: x 8-9, right of the edge
    WORD  35, 0x0000001F, 5          // row 7: x 0 drawn, x 1 not
    WORD  40, 0x00000000, 6          // row 8: empty

    // The same triangle in all six vertex orders, each against the first
    TRI   0x200000FF, 0x203, 0x101, 0x209, 0x104, 0x201, 0x10A     // reference
    IDLE  10
    GRAB  0x200, 0x100, 12, 12, BUF_A
    TRI   0x200000FF, 0x229, 0x104, 0x223, 0x101, 0x221, 0x10A     // b, a, c
    IDLE  11
    GRAB  0x220, 0x100, 12, 12, BUF_B
    SAME  72, 12
    TRI   0x200000FF, 0x241, 0x10A, 0x249, 0x104, 0x243, 0x101     // c, b, a
    IDLE  13
    GRAB  0x240, 0x100, 12, 12, BUF_B
    SAME  72, 14
    TRI   0x200000FF, 0x263, 0x101, 0x261, 0x10A, 0x269, 0x104     // a, c, b
    IDLE  15
    GRAB  0x260, 0x100, 12, 12, BUF_B
    SAME  72, 16
    TRI   0x200000FF, 0x289, 0x104, 0x281, 0x10A, 0x283, 0x101     // b, c, a
    IDLE  17
    GRAB  0x280, 0x100, 12, 12, BUF_B
    SAME  72, 18
    TRI   0x200000FF, 0x2A1, 0x10A, 0x2A3, 0x101, 0x2A9, 0x104     // c, a, b
    IDLE  19
    GRAB  0x2A0, 0x100, 12, 12, BUF_B
    SAME  72, 20

    // Thin and steep: fractional crossings on every row (checked by the trace)
    TRI   0x200000FF, 0x300, 0x100, 0x30B, 0x103, 0x302, 0x10B
    TRI   0x200000FF, 0x320, 0x10B, 0x32B, 0x100, 0x321, 0x101
    IDLE  21
    GRAB  0x300, 0x100, 12, 12, BUF_A
    GRAB  0x320, 0x100, 12, 12, BUF_A

    // A quad: two triangles (0,1,2) and (1,2,3) meet on the diagonal. Drawn additively
    // (B + F) over a grey square, every pixel of the 8 x 8 square must be grey + red
    // exactly once, and nothing outside it
    GP0W  0x60202020                 // grey (4, 4, 4): 24-bit (20h, 20h, 20h)
    GP0W  0x01000380
    GP0W  0x000A000A                 // 10 x 10 at (380h, 100h)
    GP0W  0xE1000020                 // semi-transparency mode 1: B + F
    GP0W  0x2A000040                 // semi-transparent quad, red (8, 0, 0)
    GP0W  0x01010381
    GP0W  0x01010389
    GP0W  0x01090381
    GP0W  0x01090389
    IDLE  22
    GP0W  0xE1000000
    GRAB  0x380, 0x100, 10, 10, BUF_A
    li    $t3, 0                     // row
    li    $t4, BUF_A
4:  li    $t5, 0                     // column
5:  lhu   $t1, 0($t4)
    sltiu $t6, $t3, 1                // inside: 1 <= row <= 8 and 1 <= column <= 8
    sltiu $t7, $t3, 9
    xori  $t6, $t6, 1
    and   $t6, $t6, $t7
    sltiu $t7, $t5, 1
    xori  $t7, $t7, 1
    and   $t6, $t6, $t7
    sltiu $t7, $t5, 9
    and   $t6, $t6, $t7
    li    $t7, 0x1084                // grey
    beq   $t6, $zero, 6f
    nop
    li    $t7, 0x108C                // grey + red (8)
6:  bne   $t1, $t7, fail
    addiu $k1, $zero, 23
    addiu $t4, $t4, 2
    addiu $t5, $t5, 1
    sltiu $at, $t5, 10
    bne   $at, $zero, 5b
    nop
    addiu $t3, $t3, 1
    sltiu $at, $t3, 10
    bne   $at, $zero, 4b
    nop

    // Culling: 1024 wide or 512 high is dropped, 1023 or 511 drawn; collinear draws nothing
    TRI   0x200000FF, -1, 0x180, 0x3FF, 0x180, 0, 0x181             // 1024 wide
    TRI   0x200000FF, 0, 0x182, 0x3FF, 0x182, 0, 0x183              // 1023 wide
    TRI   0x200000FF, 0x3A0, 0, 0x3A1, 0, 0x3A0, 0x200              // 512 high
    TRI   0x200000FF, 0x3B0, 0, 0x3B1, 0, 0x3B0, 0x1FF              // 511 high
    TRI   0x200000FF, 0x3C0, 0x10, 0x3C4, 0x14, 0x3C8, 0x18         // collinear
    IDLE  24
    GRAB  0x3FE, 0x180, 2, 1, BUF_A
    WORD  0, 0, 25                   // (3FEh, 180h) and (3FFh, 180h): not drawn
    GRAB  0x3FC, 0x182, 4, 1, BUF_A
    WORD  0, 0x001F001F, 26          // (3FCh..3FDh, 182h) drawn
    WORD  1, 0x0000001F, 27          // (3FEh) drawn, (3FFh) not: right edge exclusive
    GRAB  0x3A0, 0x100, 2, 1, BUF_A
    WORD  0, 0, 28
    GRAB  0x3B0, 0x000, 2, 1, BUF_A
    WORD  0, 0x0000001F, 29
    GRAB  0x3C0, 0x10, 10, 10, BUF_A   // collinear: the trace checks it is empty

    // The draw offset and the drawing area clip a triangle: offset (+20h, +8), area
    // (340h, 108h)-(345h, 10Bh)
    GP0W  0xE5004020
    GP0W  0xE3042340
    GP0W  0xE4042F45
    TRI   0x200000FF, 0x31C, 0xFC, 0x32C, 0x100, 0x31C, 0x110
    IDLE  31
    GP0W  0xE5000000
    GP0W  0xE3000000
    GP0W  0xE407FFFF
    GRAB  0x33E, 0x106, 10, 8, BUF_A

    // E6h bit 1 keeps a masked pixel
    GP0W  0xE6000001
    TRI   0x200000FF, 0x360, 0x140, 0x362, 0x140, 0x360, 0x142
    GP0W  0xE6000002
    TRI   0x2000FF00, 0x360, 0x140, 0x364, 0x140, 0x360, 0x144
    IDLE  32
    GP0W  0xE6000000
    GRAB  0x360, 0x140, 4, 1, BUF_A
    WORD  0, 0x801F801F, 33          // masked red stays
    WORD  1, 0x03E003E0, 34          // green where it was not masked

    END_TEST
