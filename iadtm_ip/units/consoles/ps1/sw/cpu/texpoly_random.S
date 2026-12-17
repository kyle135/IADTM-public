// Author: Kyle D. Gilsdorf
//---------------------------------------------------------------------------------------
// texpoly_random.S - Gate 5: 48 pseudo-random textured triangles and quads, every pixel
// compared
//
// A 32 x 32 block of random texels at (200h, 0) and a random 256-entry CLUT at
// (300h, 20h) are written first. An LFSR then picks each primitive: the command (24h-3Fh
// with the texture bit, so flat or shaded, triangle or quad, raw or modulated, opaque or
// semi-transparent), the colours, vertices from -16 to 47 around a 32 x 32 drawing area at
// (100h, 180h), UVs 0-31, and a texture page at x 200h with a random colour mode and
// semi-transparency mode; dithering is on for every other primitive. Each is drawn into
// the cleared area and the whole area is read back through GPUREAD; the trace comparison
// checks every word against the reference model.
//---------------------------------------------------------------------------------------
#include "ps1_cpu_test.inc"

#define GP0    0x810                /* offsets from $s0 = 0xBF801000 */
#define GP1    0x814

.macro GP0W value
    li    $t0, \value
    sw    $t0, GP0($s0)
.endm

// Next LFSR value in $s1 (32-bit Galois, taps 80200003h); $t0 clobbered
.macro LFSR
    andi  $t0, $s1, 1
    srl   $s1, $s1, 1
    beq   $t0, $zero, 7f
    nop
    li    $t0, 0x80200003
    xor   $s1, $s1, $t0
7:
.endm

// A random vertex word in \reg: x and y each 100h/180h - 16 + 0..63
.macro VERTEX reg
    LFSR
    andi  \reg, $s1, 0x3F
    addiu \reg, \reg, 0x100 - 16
    LFSR
    andi  $t1, $s1, 0x3F
    addiu $t1, $t1, 0x180 - 16
    sll   $t1, $t1, 16
    or    \reg, \reg, $t1
.endm

// Wait until the GPU is idle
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

// Write \n random pixels (two per word) through A0h at (x, y), w x h
.macro RANDOM_RECT x, y, w, h
    GP0W  0xA0000000
    GP0W  (\y << 16) | \x
    GP0W  (\h << 16) | \w
    li    $t3, (\w * \h) / 2
4:  LFSR
    sw    $s1, GP0($s0)
    addiu $t3, $t3, -1
    bne   $t3, $zero, 4b
    nop
.endm

_start:
    li    $s0, 0xBF801000
    li    $s1, 0x5EED1234            // LFSR seed
    GP0W  0xE3060100                 // drawing area (100h, 180h)-(11Fh, 19Fh)
    GP0W  0xE4067D1F
    GP0W  0xE5000000
    RANDOM_RECT 0x200, 0, 32, 32     // texels
    IDLE  1
    RANDOM_RECT 0x300, 0x20, 256, 1  // the CLUT
    IDLE  2
    li    $s2, 48                    // primitives

9:  GP0W  0x02000000                 // clear the area (fill ignores the drawing area)
    GP0W  0x01800100
    GP0W  0x00200020
    andi  $t0, $s2, 1                // dithering on for odd counts
    sll   $t0, $t0, 9
    lui   $t1, 0xE100
    or    $t0, $t0, $t1
    sw    $t0, GP0($s0)
    IDLE  3                          // the fill is done; the FIFO is empty
    LFSR                             // the page: x 200h, colour and semi modes random
    andi  $s5, $s1, 0x1E0
    ori   $s5, $s5, 0x0008
    sll   $s5, $s5, 16
    LFSR                             // command 24h-3Fh, textured, with colour 0
    srl   $s3, $s1, 24
    andi  $s3, $s3, 0x1B
    ori   $s3, $s3, 0x24
    LFSR
    li    $t0, 0x00FFFFFF
    and   $t2, $s1, $t0
    sll   $t1, $s3, 24
    or    $t2, $t2, $t1
    sw    $t2, GP0($s0)
    andi  $s4, $s3, 0x08             // corners: 3, or 4 for a quad
    srl   $s4, $s4, 3
    addiu $s4, $s4, 3
    move  $s6, $zero                 // corner index
2:  andi  $t1, $s3, 0x10             // shaded: a colour before every corner but the first
    beq   $t1, $zero, 5f
    nop
    beq   $s6, $zero, 5f
    nop
    LFSR
    li    $t0, 0x00FFFFFF
    and   $t2, $s1, $t0
    sw    $t2, GP0($s0)
5:  VERTEX $t3
    sw    $t3, GP0($s0)
    LFSR                             // UV 0-31; CLUT on the first, page on the second
    andi  $t3, $s1, 0x1F1F
    bne   $s6, $zero, 6f
    nop
    lui   $t1, 0x0830
    or    $t3, $t3, $t1
6:  addiu $t1, $s6, -1
    bne   $t1, $zero, 8f
    nop
    or    $t3, $t3, $s5
8:  sw    $t3, GP0($s0)
    addiu $s6, $s6, 1
    bne   $s6, $s4, 2b
    nop
    IDLE  4
    GP0W  0xC0000000                 // read the area back
    GP0W  0x01800100
    GP0W  0x00200020
    li    $t3, 512
3:  lw    $t1, GP0($s0)
    addiu $t3, $t3, -1
    bne   $t3, $zero, 3b
    nop
    addiu $s2, $s2, -1
    bne   $s2, $zero, 9b
    nop

    END_TEST
