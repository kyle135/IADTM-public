// Author: Kyle D. Gilsdorf
//---------------------------------------------------------------------------------------
// rect.S - Gate 5: flat rectangles (GP0 60h-7Bh, untextured): sizes, the draw offset,
//          the drawing area, mask bits and semi-transparency; and the parameter words
//          of commands not drawn yet (polygons, lines, polylines, textured rectangles)
//
// Pixels are read back through GPUREAD (C0h). Colours: GP0 takes 24-bit BGR, VRAM holds
// 15-bit (r >> 3 in bits 0-4, g >> 3 in 5-9, b >> 3 in 10-14).
//---------------------------------------------------------------------------------------
#include "ps1_cpu_test.inc"

#define GP0    0x810                /* offsets from $s0 = 0xBF801000 */
#define GP1    0x814

.macro GP0W value
    li    $t0, \value
    sw    $t0, GP0($s0)
.endm

// Wait for GPUSTAT bit 26 (idle). Clobbers $t1, $t2.
.macro IDLE id
    li    $t2, 200000
1:  lw    $t1, GP1($s0)
    addiu $t2, $t2, -1
    beq   $t2, $zero, fail
    addiu $k1, $zero, \id
    srl   $t1, $t1, 26
    andi  $t1, $t1, 1
    beq   $t1, $zero, 1b
    nop
.endm

.macro READ value, id
    lw    $t1, GP0($s0)
    nop
    CHECK $t1, \value, \id
.endm

.macro FETCH x, y, w, h
    GP0W  0xC0000000
    GP0W  (\y << 16) | \x
    GP0W  (\h << 16) | \w
.endm

// Write one pixel with A0h
.macro PIXEL x, y, value
    GP0W  0xA0000000
    GP0W  (\y << 16) | \x
    GP0W  0x00010001
    GP0W  \value
.endm

_start:
    li    $s0, 0xBF801000
    GP0W  0xE3000000                 // drawing area (0, 0)-(3FFh, 1FFh)
    GP0W  0xE407FFFF
    GP0W  0xE5000000                 // no offset

    // 60h, 4 x 2 at (10h, 10h), red: 001Fh
    GP0W  0x600000FF
    GP0W  0x00100010
    GP0W  0x00020004
    IDLE  1
    FETCH 0x0F, 0x10, 6, 2
    READ  0x001F0000, 2
    READ  0x001F001F, 3
    READ  0x0000001F, 4
    READ  0x001F0000, 5
    READ  0x001F001F, 6
    READ  0x0000001F, 7
    FETCH 0x10, 0x12, 2, 1           // the row below is untouched
    READ  0, 8

    // 68h 1 x 1 (green, 03E0h), 70h 8 x 8 and 78h 16 x 16 (blue, 7C00h): last pixels
    GP0W  0x6800FF00
    GP0W  0x00100020
    GP0W  0x70FF0000
    GP0W  0x00200030
    GP0W  0x78FF0000
    GP0W  0x00400040
    IDLE  9
    FETCH 0x20, 0x10, 2, 1
    READ  0x000003E0, 10
    FETCH 0x37, 0x27, 2, 1
    READ  0x00007C00, 11
    FETCH 0x30, 0x28, 2, 1
    READ  0, 12
    FETCH 0x4F, 0x4F, 2, 1
    READ  0x00007C00, 13

    // The draw offset (E5h): +5, -3
    GP0W  0xE53FE805
    GP0W  0x68FFFFFF                 // white 7FFFh
    GP0W  0x00500050
    IDLE  14
    GP0W  0xE5000000
    FETCH 0x55, 0x4D, 2, 1
    READ  0x00007FFF, 15
    // A rectangle starting at x = -2 keeps its two pixels from x = 0
    GP0W  0x60FFFFFF
    GP0W  0x006007FE
    GP0W  0x00010004
    IDLE  16
    FETCH 0, 0x60, 4, 1
    READ  0x7FFF7FFF, 17
    READ  0x00000000, 18

    // The drawing area (E3h/E4h, inclusive): (100h, 100h)-(103h, 101h)
    GP0W  0xE3040100
    GP0W  0xE4040503
    GP0W  0x600000FF
    GP0W  0x00FF00FE                 // 8 x 4 at (FEh, FFh)
    GP0W  0x00040008
    IDLE  19
    GP0W  0xE3000000
    GP0W  0xE407FFFF
    FETCH 0xFF, 0x100, 6, 1
    READ  0x001F0000, 20
    READ  0x001F001F, 21
    READ  0x0000001F, 22
    FETCH 0x100, 0xFF, 2, 1
    READ  0, 23
    FETCH 0x100, 0x102, 2, 1
    READ  0, 24

    // E6h bit 0 sets bit 15; with bit 1, masked pixels keep their colour
    GP0W  0xE6000001
    GP0W  0x680000FF
    GP0W  0x00700070
    GP0W  0xE6000002
    GP0W  0x6800FF00                 // over the masked pixel: no change
    GP0W  0x00700070
    GP0W  0x6800FF00                 // next to it: drawn
    GP0W  0x00700071
    IDLE  25
    GP0W  0xE6000000
    FETCH 0x70, 0x70, 2, 1
    READ  0x03E0801F, 26

    // Semi-transparency, modes 0-3 (E1h bits 5-6): F (8, 4, 31) over B (16, 16, 16)
    PIXEL 0x80, 0x80, 0x4210
    PIXEL 0x81, 0x80, 0x4210
    PIXEL 0x82, 0x80, 0x4210
    PIXEL 0x83, 0x80, 0x4210
    PIXEL 0x84, 0x80, 0x4210
    GP0W  0xE1000000
    GP0W  0x6AF82040
    GP0W  0x00800080
    GP0W  0xE1000020
    GP0W  0x6AF82040
    GP0W  0x00800081
    GP0W  0xE1000040
    GP0W  0x6AF82040
    GP0W  0x00800082
    GP0W  0xE1000060
    GP0W  0x6AF82040
    GP0W  0x00800083
    GP0W  0x68F82040                 // opaque: F itself
    GP0W  0x00800084
    IDLE  27
    GP0W  0xE1000000
    FETCH 0x80, 0x80, 6, 1
    READ  0x7E985D4C, 28             // B/2 + F/2 = (12, 10, 23); B + F = (24, 20, 31)
    READ  0x5E320188, 29             // B - F = (8, 12, 0); B + F/4 = (18, 17, 23)
    READ  0x00007C88, 30             // F = (8, 4, 31)

    // Commands not drawn yet take their parameter words: a flat triangle, a shaded
    // textured quad, a textured 16 x 16 rectangle, a line, a flat polyline and a shaded
    // one. Each parameter word here would draw a red dot at (FFh, 0) if it were taken
    // as a command, and the dot drawn last would be lost if a polyline ended early
    GP0W  0x20000000
    .rept 3
    GP0W  0x680000FF
    .endr
    GP0W  0x3C000000                 // 4 x (vertex, texture word) + 3 colours = 11
    .rept 11
    GP0W  0x680000FF
    .endr
    GP0W  0x7C000000                 // (drawn now: wait so the FIFO does not overflow)
    GP0W  0x680000FF
    GP0W  0x680000FF
    IDLE  38
    GP0W  0x40000000
    GP0W  0x680000FF
    GP0W  0x680000FF
    GP0W  0x48000000                 // flat polyline: vertices, then the terminator
    GP0W  0x680000FF
    GP0W  0x680000FF
    GP0W  0x680000FF
    GP0W  0x55555555
    GP0W  0x58000000                 // shaded polyline: v0, c1, v1, c2, v2, end
    GP0W  0x680000FF
    GP0W  0x680000FF
    GP0W  0x680000FF
    GP0W  0x00FFFFFF
    GP0W  0x55555555                 // a vertex word may look like the terminator...
    GP0W  0x50005000                 // ...but only where a vertex starts (its colour) does it end
    GP0W  0x6800FF00                 // green dot at (90h, 90h)
    GP0W  0x00900090
    IDLE  31
    FETCH 0x90, 0x90, 2, 1
    READ  0x000003E0, 32
    FETCH 0xFF, 0x00, 2, 1
    READ  0, 33
    FETCH 0x00, 0x00, 2, 1           // where a misread polyline would put one
    READ  0, 37

    // A zero-size rectangle draws nothing; a large one keeps the GPU busy
    GP0W  0x600000FF
    GP0W  0x00A000A0
    GP0W  0x00000004
    GP0W  0x60FF0000
    GP0W  0x01000100
    GP0W  0x00800100                 // 256 x 128
    lw    $t1, GP1($s0)
    IDLE  34
    FETCH 0xA0, 0xA0, 2, 1
    READ  0, 35
    FETCH 0x1FF, 0x17F, 2, 1
    READ  0x00007C00, 36

    END_TEST
