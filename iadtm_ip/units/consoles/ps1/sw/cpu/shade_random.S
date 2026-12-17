// Author: Kyle D. Gilsdorf
//---------------------------------------------------------------------------------------
// shade_random.S - Gate 5: 48 pseudo-random Gouraud triangles, every pixel compared
//
// As tri_random.S, with a random colour at each vertex and dithering on for every other
// triangle. An LFSR picks each triangle's vertices from -16 to 47 around a 32 x 32 drawing area at
// (200h, 180h), so edges cross the area and get clipped. Each triangle is drawn into the
// cleared area and the whole area is read back through GPUREAD; the trace comparison
// checks every word against the reference model's exact-fraction coverage.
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

// A random vertex word in \reg: x and y each 200h/180h - 16 + 0..63
.macro VERTEX reg
    LFSR
    andi  \reg, $s1, 0x3F
    addiu \reg, \reg, 0x200 - 16
    LFSR
    andi  $t1, $s1, 0x3F
    addiu $t1, $t1, 0x180 - 16
    sll   $t1, $t1, 16
    or    \reg, \reg, $t1
.endm

_start:
    li    $s0, 0xBF801000
    li    $s1, 0x1234ABCD            // LFSR seed
    GP0W  0xE3060200                 // drawing area (200h, 180h)-(21Fh, 19Fh)
    GP0W  0xE4067E1F
    GP0W  0xE5000000
    li    $s2, 48                    // triangles

1:  GP0W  0x02000000                 // clear the area (fill ignores the drawing area)
    GP0W  0x01800200
    GP0W  0x00200020
    andi  $t0, $s2, 1                // dithering on for odd counts
    sll   $t0, $t0, 9
    lui   $t1, 0xE100
    or    $t0, $t0, $t1
    sw    $t0, GP0($s0)
    LFSR                             // colour 0 with the command and semi-transparency bit
    li    $t0, 0x02FFFFFF
    and   $t2, $s1, $t0
    lui   $t0, 0x3000
    or    $t2, $t2, $t0
    sw    $t2, GP0($s0)
    VERTEX $t3
    sw    $t3, GP0($s0)
    LFSR
    li    $t0, 0x00FFFFFF
    and   $t2, $s1, $t0
    sw    $t2, GP0($s0)
    VERTEX $t3
    sw    $t3, GP0($s0)
    LFSR
    li    $t0, 0x00FFFFFF
    and   $t2, $s1, $t0
    sw    $t2, GP0($s0)
    VERTEX $t3
    sw    $t3, GP0($s0)
    li    $t2, 200000                // wait for idle
2:  lw    $t1, GP1($s0)
    addiu $t2, $t2, -1
    beq   $t2, $zero, fail
    addiu $k1, $zero, 1
    srl   $t1, $t1, 26
    andi  $t1, $t1, 1
    beq   $t1, $zero, 2b
    nop
    GP0W  0xC0000000                 // read the area back
    GP0W  0x01800200
    GP0W  0x00200020
    li    $t3, 512
3:  lw    $t1, GP0($s0)
    addiu $t3, $t3, -1
    bne   $t3, $zero, 3b
    nop
    addiu $s2, $s2, -1
    bne   $s2, $zero, 1b
    nop

    END_TEST
