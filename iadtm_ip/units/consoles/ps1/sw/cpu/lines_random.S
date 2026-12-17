// Author: Kyle D. Gilsdorf
//---------------------------------------------------------------------------------------
// lines_random.S - Gate 5: 48 pseudo-random lines and polylines, every pixel compared
//
// An LFSR picks each primitive: the command (40h-5Fh: flat or shaded, single or poly,
// opaque or semi-transparent), the semi-transparency mode, the colours, two to five
// vertices from -16 to 47 around a 32 x 32 drawing area at (100h, 180h), so segments
// cross the area and are clipped; dithering is on for every other primitive. A polyline
// ends with 55555555h where its next vertex would start. Each is drawn into the cleared
// area and the whole area is read back through GPUREAD; the trace comparison checks
// every word against the reference model.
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

// A random colour word (24 bits) in \reg
.macro COLOUR reg
    LFSR
    li    $t0, 0x00FFFFFF
    and   \reg, $s1, $t0
.endm

// Wait until the GPU is idle (clobbers $t1, $t2)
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

_start:
    li    $s0, 0xBF801000
    li    $s1, 0x0A11CE55            // LFSR seed
    GP0W  0xE3060100                 // drawing area (100h, 180h)-(11Fh, 19Fh)
    GP0W  0xE4067D1F
    GP0W  0xE5000000
    li    $s2, 48                    // primitives

9:  GP0W  0x02000000                 // clear the area (fill ignores the drawing area)
    GP0W  0x01800100
    GP0W  0x00200020
    IDLE  1
    LFSR                             // dithering on for odd counts, semi mode random
    andi  $t3, $s1, 0x60
    andi  $t0, $s2, 1
    sll   $t0, $t0, 9
    or    $t3, $t3, $t0
    lui   $t0, 0xE100
    or    $t3, $t3, $t0
    sw    $t3, GP0($s0)
    LFSR                             // command 40h-5Fh with colour 0
    srl   $s3, $s1, 24
    andi  $s3, $s3, 0x1A             // shaded, poly, semi
    ori   $s3, $s3, 0x40
    COLOUR $t2
    sll   $t1, $s3, 24
    or    $t2, $t2, $t1
    sw    $t2, GP0($s0)
    andi  $s4, $s3, 0x08             // vertices: 2, or 2-5 for a polyline
    beq   $s4, $zero, 4f
    li    $s4, 2
    LFSR
    andi  $s4, $s1, 3
    addiu $s4, $s4, 2
4:  move  $s6, $zero                 // vertex index
2:  andi  $t1, $s3, 0x10             // shaded: a colour before every vertex but the first
    beq   $t1, $zero, 5f
    nop
    beq   $s6, $zero, 5f
    nop
    COLOUR $t3
    sw    $t3, GP0($s0)
5:  VERTEX $t3
    sw    $t3, GP0($s0)
    addiu $s6, $s6, 1
    bne   $s6, $s4, 2b
    nop
    andi  $t1, $s3, 0x08             // a polyline's terminator
    beq   $t1, $zero, 6f
    nop
    li    $t3, 0x55555555
    sw    $t3, GP0($s0)
6:  IDLE  2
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
