// Author: Kyle D. Gilsdorf
//---------------------------------------------------------------------------------------
// lines.S - Gate 5: lines and polylines (GP0 40h-5Fh)
//
// DuckStation's DrawLine: vertex + offset; not drawn if |dx| >= 1024 or |dy| >= 512;
// k = max(|dx|, |dy|) and k + 1 pixels; the ends swap when x0 >= x1 (k > 0); x and y
// step by ((d << 32) +/- (k - 1)) / k (away from zero, then truncated) from
// x0 + 1/2 - 1024/2^32 and y0 + 1/2, less 1024/2^32 if dy < 0; colours step by
// (d << 12) / k, truncated, from c0 + 1/2. Lines dither whenever E1h bit 9 is set,
// flat or shaded. A polyline runs to a 5xxx5xxx word where a vertex (for a shaded one,
// its colour) would start, from the third vertex on.
//---------------------------------------------------------------------------------------
#include "ps1_cpu_test.inc"

#define GP0    0x810                /* offsets from $s0 = 0xBF801000 */
#define GP1    0x814
#define BUF_A  0xA0010000           /* read-back buffer in RAM */
#define W      0x7FFF
#define BG     0x1084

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

// Read a w x h area (w * h even) into BUF_A. Clobbers $t0-$t4.
.macro GRAB x, y, w, h
    GP0W  0xC0000000
    GP0W  (\y << 16) | \x
    GP0W  (\h << 16) | \w
    li    $t3, (\w * \h) / 2
    li    $t4, BUF_A
2:  lw    $t1, GP0($s0)
    addiu $t3, $t3, -1
    sw    $t1, 0($t4)
    bne   $t3, $zero, 2b
    addiu $t4, $t4, 4
.endm

// Fail unless word \i of BUF_A holds pixels (lo, hi). Clobbers $t1, $t4.
.macro PAIR i, lo, hi, id
    li    $t4, BUF_A
    lw    $t1, 4 * \i($t4)
    nop
    CHECK $t1, ((\hi) << 16) | (\lo), \id
.endm

// Flat line: command (with colour), (x0, y0), (x1, y1)
.macro LINE cmd, x0, y0, x1, y1
    GP0W  \cmd
    GP0W  (\y0 << 16) | \x0
    GP0W  (\y1 << 16) | \x1
.endm

_start:
    li    $s0, 0xBF801000
    GP0W  0xE3000000
    GP0W  0xE407FFFF
    GP0W  0xE5000000
    GP0W  0xE1000000
    GP0W  0x02202020                 // grey 1084h under every target
    GP0W  0x010000F0
    GP0W  0x00400120
    IDLE  1

    // (a) Horizontal, k = 7: eight pixels, both ends included
    LINE  0x400000F8, 0x100, 0x110, 0x107, 0x110
    IDLE  2
    GRAB  0x0FE, 0x110, 12, 1
    PAIR  0, BG, BG, 3
    PAIR  1, 0x001F, 0x001F, 4
    PAIR  4, 0x001F, 0x001F, 5
    PAIR  5, BG, BG, 6

    // (b) The same drawn right to left: the ends swap, same pixels
    LINE  0x4000F800, 0x107, 0x112, 0x100, 0x112
    IDLE  7
    GRAB  0x0FE, 0x112, 12, 1
    PAIR  0, BG, BG, 8
    PAIR  1, 0x03E0, 0x03E0, 9
    PAIR  4, 0x03E0, 0x03E0, 10
    PAIR  5, BG, BG, 11

    // (c) A 45-degree diagonal, k = 3
    LINE  0x40F8F8F8, 0x100, 0x114, 0x103, 0x117
    IDLE  12
    GRAB  0x100, 0x114, 4, 4
    PAIR  0, W, BG, 13
    PAIR  2, BG, W, 14
    PAIR  5, W, BG, 15
    PAIR  7, BG, W, 16

    // (d) Slope 1/2 down (y = y0 + 1/2 + i/2: rows 0 1 1 2 2) and up (the dy < 0
    // bias puts the second pixel on the row above: rows 2 1 1 0 0)
    LINE  0x40F8F8F8, 0x100, 0x11A, 0x104, 0x11C
    LINE  0x40F8F8F8, 0x108, 0x11C, 0x10C, 0x11A
    IDLE  17
    GRAB  0x100, 0x11A, 14, 3
    PAIR  0, W, BG, 18
    PAIR  1, BG, BG, 19
    PAIR  5, BG, W, 20
    PAIR  6, W, BG, 21
    PAIR  7, BG, W, 22
    PAIR  8, W, BG, 23
    PAIR  9, BG, BG, 24
    PAIR  11, BG, W, 25
    PAIR  12, W, BG, 26
    PAIR  15, BG, W, 27
    PAIR  16, W, BG, 28
    PAIR  18, W, BG, 29
    PAIR  19, BG, BG, 30

    // (e) Shaded (50h): red 0 to E0h over k = 7 steps 32 a pixel: 0 4 8 ... 28
    GP0W  0x50000000
    GP0W  0x01240100
    GP0W  0x000000E0
    GP0W  0x01240107
    IDLE  31
    GRAB  0x100, 0x124, 8, 1
    PAIR  0, 0x0000, 0x0004, 32
    PAIR  1, 0x0008, 0x000C, 33
    PAIR  2, 0x0010, 0x0014, 34
    PAIR  3, 0x0018, 0x001C, 35

    // (f) A flat line dithers too: 808080h on row 126h (y & 3 = 2, offsets -3 1 -4 0)
    GP0W  0xE1000200
    LINE  0x40808080, 0x100, 0x126, 0x103, 0x126
    IDLE  36
    GP0W  0xE1000000
    GRAB  0x100, 0x126, 4, 1
    PAIR  0, 0x3DEF, 0x4210, 37
    PAIR  1, 0x3DEF, 0x4210, 38

    // (g) Semi-transparent (42h), mode 1 (B + F): red 5 over grey (4,4,4) is (9,4,4)
    GP0W  0xE1000020
    LINE  0x42000028, 0x100, 0x128, 0x101, 0x128
    IDLE  39
    GP0W  0xE1000000
    GRAB  0x100, 0x128, 2, 1
    PAIR  0, 0x1089, 0x1089, 40

    // (h) Polyline (48h): right 3, then down 2, then the terminator; a one-pixel line
    // after it is parsed as a command of its own
    GP0W  0x48F80000
    GP0W  0x012A0100
    GP0W  0x012A0103
    GP0W  0x012C0103
    GP0W  0x55555555
    LINE  0x400000F8, 0x106, 0x12A, 0x106, 0x12A
    IDLE  41
    GRAB  0x100, 0x12A, 8, 3
    PAIR  0, 0x7C00, 0x7C00, 42
    PAIR  1, 0x7C00, 0x7C00, 43
    PAIR  2, BG, BG, 44
    PAIR  3, 0x001F, BG, 45
    PAIR  5, BG, 0x7C00, 46
    PAIR  9, BG, 0x7C00, 47

    // (i) Shaded polyline (58h): red to green right 2, green to blue down 2 (drawn up
    // from blue: the ends swap at equal x), terminator where the next colour would be
    GP0W  0x580000F8
    GP0W  0x01300100
    GP0W  0x0000F800
    GP0W  0x01300102
    GP0W  0x00F80000
    GP0W  0x01320102
    GP0W  0x55555555
    IDLE  48
    GRAB  0x100, 0x130, 4, 3
    PAIR  0, 0x001F, 0x01EF, 49
    PAIR  1, 0x03E0, BG, 50
    PAIR  3, 0x3DE0, BG, 51
    PAIR  5, 0x7C00, BG, 52

    // (j) |dx| = 1024 is not drawn; 1023 is (all 1024 pixels of the row)
    LINE  0x400000F8, 0x7FF, 0x134, 0x3FF, 0x134
    LINE  0x400000F8, 0x000, 0x136, 0x3FF, 0x136
    IDLE  53
    GRAB  0x100, 0x134, 2, 3
    PAIR  0, BG, BG, 54
    PAIR  2, 0x001F, 0x001F, 55

    // (k) The drawing area clips: x 102h-105h of a line from 100h to 107h
    GP0W  0xE3000102
    GP0W  0xE4000105 | (0x1FF << 10)
    LINE  0x400000F8, 0x100, 0x138, 0x107, 0x138
    IDLE  56
    GP0W  0xE3000000
    GP0W  0xE407FFFF
    GRAB  0x100, 0x138, 8, 1
    PAIR  0, BG, BG, 57
    PAIR  1, 0x001F, 0x001F, 58
    PAIR  2, 0x001F, 0x001F, 59
    PAIR  3, BG, BG, 60

    // (l) A vertical line swaps too (x0 >= x1): red 0 at the top to AFh 6 rows down is
    // drawn up from AFh, so the truncated step gives row 3 red 11 (from the top: 10)
    GP0W  0x50000000
    GP0W  0x01100110
    GP0W  0x000000AF
    GP0W  0x01160110
    IDLE  61
    GRAB  0x110, 0x113, 2, 1
    PAIR  0, 0x000B, BG, 62

    END_TEST
