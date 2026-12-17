// Author: Kyle D. Gilsdorf
//---------------------------------------------------------------------------------------
// texpoly.S - Gate 5: textured triangles and quads (GP0 24h-27h, 2Ch-2Fh, 34h-37h,
// 3Ch-3Fh)
//
// Each corner has a vertex and a UV word (and, shaded, a colour before it). The CLUT is
// the first UV word's upper half, the texture page (E1h bits 0-8 and 11) the second's;
// E1h bits 9-10 and the flips (12-13) stay. U and V are interpolated as Gouraud colours
// are (top byte of T_tl * 2^24 + 2^23 + dT/dx (x - x_tl) + dT/dy (y - y_tl)), the flips
// do not apply, and the E2h window does. Unless raw, each channel is ((texel * colour)
// >> 4, plus the dither offset when E1h bit 9 is set) >> 3, clamped; the colour is the
// command's or, shaded, the interpolated one. A 0000h texel is not drawn and semi-
// transparency applies only to texels with bit 15.
//
// The single-row triangles below are (0,0) (8,0) (0,1) with UVs equal to the corner
// offsets, so dU/dx and dV/dy are exactly 1 and pixel x reads texel u = x.
//---------------------------------------------------------------------------------------
#include "ps1_cpu_test.inc"

#define GP0    0x810                /* offsets from $s0 = 0xBF801000 */
#define GP1    0x814
#define BUF_A  0xA0010000           /* read-back buffer in RAM */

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

// Fail unless word \i of BUF_A is \value. Clobbers $t1, $t4.
.macro WORD i, value, id
    li    $t4, BUF_A
    lw    $t1, 4 * \i($t4)
    nop
    CHECK $t1, \value, \id
.endm

// Write eight pixels at (x, y) with A0h (seven words, then wait)
.macro ROW8 x, y, p0, p1, p2, p3, p4, p5, p6, p7
    GP0W  0xA0000000
    GP0W  (\y << 16) | \x
    GP0W  0x00010008
    GP0W  (\p1 << 16) | \p0
    GP0W  (\p3 << 16) | \p2
    GP0W  (\p5 << 16) | \p4
    GP0W  (\p7 << 16) | \p6
.endm

// Flat textured single-row triangle at (x, y): command, then (x, y) uv (0,0) + CLUT,
// (x+8, y) uv (8,0) + page, (x, y+1) uv (0,1)
.macro TTRI cmd, x, y, clut, page
    GP0W  \cmd
    GP0W  (\y << 16) | \x
    GP0W  (\clut << 16)
    GP0W  (\y << 16) | (\x + 8)
    GP0W  (\page << 16) | 0x0008
    GP0W  ((\y + 1) << 16) | \x
    GP0W  0x00000100
.endm

_start:
    li    $s0, 0xBF801000
    GP0W  0xE3000000
    GP0W  0xE407FFFF
    GP0W  0xE5000000
    GP0W  0x02202020                 // grey 1084h under every target
    GP0W  0x01000100
    GP0W  0x00400100
    IDLE  31

    // (a) 15-bit raw, page x 200h from UV1, while E1h holds dither, an x flip and
    // another page: u = x (no flip), no dither (raw), and GPUSTAT shows the new page
    // with dither kept
    ROW8  0x200, 0, 1, 2, 3, 4, 5, 6, 7, 8
    GP0W  0xE1001209
    IDLE  1
    TTRI  0x25000000, 0x100, 0x120, 0x0000, 0x0108
    IDLE  2
    lw    $t1, GP1($s0)
    li    $t0, 0x87FF
    and   $t1, $t1, $t0
    CHECK $t1, 0x0308, 3
    GRAB  0x100, 0x120, 8, 1
    WORD  0, 0x00020001, 4
    WORD  1, 0x00040003, 5
    WORD  2, 0x00060005, 6
    WORD  3, 0x00080007, 7
    // the flip is still there for rectangles: u 1 then 0
    GP0W  0x65000000
    GP0W  0x01200110
    GP0W  0x00000001
    GP0W  0x00010002
    IDLE  8
    GRAB  0x110, 0x120, 2, 1
    WORD  0, 0x00010002, 9

    // (b) 4-bit CLUT from UV0 (300h, 10h), page x 240h: indices 0-3, then index 0
    ROW8  0x240, 0, 0x3210, 0, 0, 0, 0, 0, 0, 0
    ROW8  0x300, 0x10, 0x0000, 0x001F, 0x03E0, 0x7C00, 0, 0, 0, 0
    IDLE  10
    TTRI  0x25000000, 0x100, 0x122, 0x0430, 0x0009
    IDLE  11
    GRAB  0x100, 0x122, 8, 1
    WORD  0, 0x001F1084, 12          // index 0 is 0000h: not drawn
    WORD  1, 0x7C0003E0, 13
    WORD  2, 0x10841084, 14
    WORD  3, 0x10841084, 15

    // (c) Modulated by 808080h with dithering (E1h bit 9 kept from (a)): texel
    // (16,16,16) gives (2048 >> 4) = 128, plus the row-0 offsets -4 0 -3 1, >> 3: 15 or 16
    ROW8  0x280, 0, 0x4210, 0x4210, 0x4210, 0x4210, 0x4210, 0x4210, 0x4210, 0x4210
    IDLE  16
    TTRI  0x24808080, 0x100, 0x124, 0x0000, 0x010A
    IDLE  17
    GRAB  0x100, 0x124, 8, 1
    WORD  0, 0x42103DEF, 18
    WORD  1, 0x42103DEF, 19
    WORD  3, 0x42103DEF, 20

    // (d) The same without dithering: 16 everywhere
    GP0W  0xE100000A
    TTRI  0x24808080, 0x100, 0x126, 0x0000, 0x010A
    IDLE  21
    GRAB  0x100, 0x126, 8, 1
    WORD  0, 0x42104210, 22
    WORD  2, 0x42104210, 23

    // (e) Shaded and textured: red 0, 80h, 0 at the corners steps 16 a pixel, green and
    // blue stay 80h; texel 7FFFh gives red (31 * 16x) >> 4 >> 3 = 0 3 7 11 15 19 23 27
    // and green and blue (31 * 128) >> 7 = 31
    ROW8  0x2C0, 0, 0x7FFF, 0x7FFF, 0x7FFF, 0x7FFF, 0x7FFF, 0x7FFF, 0x7FFF, 0x7FFF
    IDLE  24
    GP0W  0x34808000
    GP0W  0x01280100
    GP0W  0x00000000
    GP0W  0x00808080
    GP0W  0x01280108
    GP0W  0x010B0008
    GP0W  0x00808000
    GP0W  0x01290100
    GP0W  0x00000100
    IDLE  25
    GRAB  0x100, 0x128, 8, 1
    WORD  0, 0x7FE37FE0, 26
    WORD  1, 0x7FEB7FE7, 27
    WORD  2, 0x7FF37FEF, 28
    WORD  3, 0x7FFB7FF7, 29

    // (f) 8-bit CLUT (300h, 11h), page x 3C0h: bytes 1, 2, then 0
    ROW8  0x3C0, 0, 0x0201, 0, 0, 0, 0, 0, 0, 0
    ROW8  0x300, 0x11, 0x0000, 0x1111, 0x2222, 0, 0, 0, 0, 0
    IDLE  30
    TTRI  0x25000000, 0x100, 0x12A, 0x0470, 0x008F
    IDLE  32
    GRAB  0x100, 0x12A, 8, 1
    WORD  0, 0x22221111, 33
    WORD  1, 0x10841084, 34

    // (g) Raw quad (2Dh), 8 x 8 at (100h, 12Ch), UVs at the corners' offsets, page x
    // 340h: (v0 v1 v2) covers x < 8 - y and (v2 v1 v3) the rest, each texel u = x, v = y
    ROW8  0x340, 0, 0x0101, 0x0102, 0x0103, 0x0104, 0x0105, 0x0106, 0x0107, 0x0108
    ROW8  0x340, 3, 0x0301, 0x0302, 0x0303, 0x0304, 0x0305, 0x0306, 0x0307, 0x0308
    ROW8  0x340, 7, 0x0701, 0x0702, 0x0703, 0x0704, 0x0705, 0x0706, 0x0707, 0x0708
    IDLE  35
    GP0W  0x2D000000
    GP0W  0x012C0100
    GP0W  0x00000000
    GP0W  0x012C0108
    GP0W  0x010D0008
    GP0W  0x01340100
    GP0W  0x00000800
    GP0W  0x01340108
    GP0W  0x00000808
    IDLE  36
    GRAB  0x100, 0x12C, 8, 8
    WORD  0, 0x01020101, 37
    WORD  3, 0x01080107, 38
    WORD  12, 0x03020301, 39
    WORD  14, 0x03060305, 40         // second triangle from x 5 on row 3
    WORD  15, 0x03080307, 41
    WORD  28, 0x07020701, 42         // only x 0 from the first triangle
    WORD  31, 0x07080707, 43

    // (h) Shaded raw semi-transparent quad (3Fh, 12 words), 4 x 2 at (100h, 134h); the
    // page word sets semi-transparency mode 1 (B + F): 8005h blends over grey to 9089h,
    // 0001h stays opaque, the 0000h row is not drawn, and raw ignores the colours
    ROW8  0x380, 0, 0x8005, 0x0001, 0x8005, 0x0001, 0, 0, 0, 0
    ROW8  0x380, 1, 0, 0, 0, 0, 0, 0, 0, 0
    IDLE  44
    GP0W  0x3F0000FF
    GP0W  0x01340100
    GP0W  0x00000000
    GP0W  0x0000FF00
    GP0W  0x01340104
    GP0W  0x012E0004
    GP0W  0x00FF0000
    GP0W  0x01360100
    GP0W  0x00000200
    GP0W  0x00FFFFFF
    GP0W  0x01360104
    GP0W  0x00000204
    IDLE  45
    lw    $t1, GP1($s0)
    nop
    andi  $t1, $t1, 0x7FF
    CHECK $t1, 0x012E, 46            // dither (bit 9) was cleared by (d)'s E1h
    GRAB  0x100, 0x134, 4, 2
    WORD  0, 0x00019089, 47
    WORD  1, 0x00019089, 48
    WORD  2, 0x10841084, 49
    WORD  3, 0x10841084, 50

    // (i) The E2h window applies: mask 1, offset 1 in x, so u 0-7 reads 8-15 on the
    // page of (a), whose row 0 holds 1-8 at u 0-7 and, written here, 9-16 at u 8-15
    ROW8  0x208, 0, 9, 10, 11, 12, 13, 14, 15, 16
    GP0W  0xE2000401
    IDLE  51
    TTRI  0x25000000, 0x100, 0x138, 0x0000, 0x0108
    IDLE  52
    GP0W  0xE2000000
    GRAB  0x100, 0x138, 8, 1
    WORD  0, 0x000A0009, 53
    WORD  1, 0x000C000B, 54
    WORD  3, 0x0010000F, 55

    END_TEST
