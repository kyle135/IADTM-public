// Author: Kyle D. Gilsdorf
//---------------------------------------------------------------------------------------
// mdec_dma.S - the MDEC through the whole console (hvl/ps1_mdec_system_tb.sv, FEAT-085)
//
// make mdec_system builds this file with its data, which sw/tools/ps1_mdec_ref.py system
// writes after it: the tables, a 32 x 32 picture of four macroblocks, the words the model
// gives for it, and the 15-bit picture as VRAM holds it. The program:
//   1. copies the decode streams from the BIOS image to main RAM (DMA moves only RAM);
//   2. resets the MDEC, turns both requests on, and writes the tables to MDEC0 by CPU;
//   3. decodes at 24-bit: the command word by CPU, the parameters by DMA0, the output by
//      DMA1 (started first, as games do), both SyncMode 1 in blocks of 20h words;
//   4. decodes at 15-bit with the command word at the head of the DMA0 buffer;
//   5. checks both outputs in RAM against the model, word for word;
//   6. uploads the four 15-bit macroblocks to VRAM by DMA2 (GP0 A0h each, 16 x 16) and
//      reads the 32 x 32 picture back by GP0 C0h through GPUREAD.
// The status register is checked after reset and after each step.
// Failure ids: 1-99 a step; 1000h + n output word n of the 24-bit decode; 2000h + n of
// the 15-bit; 3000h + n VRAM word n.
//---------------------------------------------------------------------------------------
#include "ps1_cpu_test.inc"

// Offsets from $s0 = 0xBF801000
#define MADR(n) (0x080 + 0x10 * (n))
#define BCR(n)  (0x084 + 0x10 * (n))
#define CHCR(n) (0x088 + 0x10 * (n))
#define DPCR    0x0F0
#define GP0     0x810
#define GP1     0x814
#define MDEC0   0x820
#define MDEC1   0x824

// RAM (kseg1 views and physical addresses)
#define IN24    0xA0010000
#define IN15    0xA0012000
#define OUT24   0xA0014000
#define OUT15   0xA0018000
#define VX      64              /* where the picture goes in VRAM */
#define VY      32

.macro W off, value
    li    $t0, \value
    sw    $t0, \off($s0)
.endm
.macro R reg, off
    lw    \reg, \off($s0)
    nop
.endm

// Copy \n words from \src (a label) to \dst. Clobbers $t0-$t3.
.macro COPY src, dst, n
    la    $t1, \src
    li    $t2, \dst
    li    $t3, \n
1:  lw    $t0, 0($t1)
    addiu $t1, $t1, 4
    sw    $t0, 0($t2)
    addiu $t3, $t3, -1
    bne   $t3, $zero, 1b
    addiu $t2, $t2, 4
.endm

// Compare \n words at \ram with \want (a label); fail with \base + the word's index.
// Clobbers $t0-$t4.
.macro COMPARE ram, want, n, base
    li    $t1, \ram
    la    $t2, \want
    move  $t3, $zero
1:  lw    $t0, 0($t1)
    lw    $t4, 0($t2)
    addiu $t1, $t1, 4
    beq   $t0, $t4, 2f
    addiu $t2, $t2, 4
    b     fail
    addiu $k1, $t3, \base
2:  addiu $t3, $t3, 1
    li    $t0, \n
    bne   $t3, $t0, 1b
    nop
.endm

// Wait for channel \ch's CHCR bit 24 to clear. Clobbers $t1, $t2, $t4.
.macro WAITCH ch, id
    li    $t2, 200000
1:  lw    $t1, CHCR(\ch)($s0)
    addiu $t2, $t2, -1
    beq   $t2, $zero, fail
    addiu $k1, $zero, \id
    srl   $t4, $t1, 24
    andi  $t4, $t4, 1
    bne   $t4, $zero, 1b
    nop
.endm

// Wait until the MDEC is not busy (status bit 29). Clobbers $t1, $t2, $t4.
.macro MDEC_IDLE id
    li    $t2, 200000
1:  lw    $t1, MDEC1($s0)
    addiu $t2, $t2, -1
    beq   $t2, $zero, fail
    addiu $k1, $zero, \id
    srl   $t4, $t1, 29
    andi  $t4, $t4, 1
    bne   $t4, $zero, 1b
    nop
.endm

// DMA1 from the MDEC to \out (\outn words), then DMA0 from \in (\inn words) to it
.macro DECODE in, inn, out, outn, id
    W     MADR(1), (\out & 0x1FFFFF)
    W     BCR(1), ((\outn / 32) << 16) | 32
    W     CHCR(1), 0x01000200           // from the device, SyncMode 1, start
    W     MADR(0), (\in & 0x1FFFFF)
    W     BCR(0), ((\inn / 32) << 16) | 32
    W     CHCR(0), 0x01000201           // to the device, SyncMode 1, start
    WAITCH 1, \id
    R     $t1, CHCR(0)                  // all the input went in before the last output
    srl   $t1, $t1, 24
    andi  $t1, $t1, 1
    CHECK $t1, 0, \id + 1
    R     $t1, MADR(1)                  // the address after the last word
    CHECK $t1, ((\out & 0x1FFFFF) + 4 * \outn), \id + 2
    R     $t1, BCR(1)                   // no blocks left
    CHECK $t1, 32, \id + 3
.endm

_start:
    li    $s0, 0xBF801000
    COPY  mdec_in24, IN24, IN24_WORDS
    COPY  mdec_in15, IN15, IN15_WORDS

    W     MDEC1, 0x80000000             // reset
    R     $t1, MDEC1
    CHECK $t1, 0x80040000, 1
    W     MDEC1, 0x60000000             // both requests on
    R     $t1, MDEC1
    CHECK $t1, 0x90040000, 2            // output empty, room for a block

    // The tables by CPU
    la    $t1, mdec_tables
    li    $t3, TAB_WORDS
1:  lw    $t0, 0($t1)
    addiu $t1, $t1, 4
    sw    $t0, MDEC0($s0)
    addiu $t3, $t3, -1
    bne   $t3, $zero, 1b
    nop
    MDEC_IDLE 3
    R     $t1, MDEC1
    CHECK $t1, 0x9004FFFF, 4            // no parameters owed

    W     DPCR, 0x076543A9              // channels 0 and 1 on

    // 24-bit: the command by CPU, the parameters by DMA0
    W     MDEC0, CMD24
    R     $t1, MDEC1                    // busy, room, command bits 28-25 = 8, Cr next,
    CHECK $t1, 0xB4040000 | (IN24_WORDS - 1), 10    // IN24_WORDS - 1 owed
    DECODE IN24, IN24_WORDS, OUT24, OUT24_WORDS, 11
    MDEC_IDLE 15
    R     $t1, MDEC1
    CHECK $t1, 0x9404FFFF, 16           // command bits 28-25 in 26-23, the count at FFFFh

    // 15-bit: the command at the head of the DMA0 buffer
    DECODE IN15, IN15_WORDS, OUT15, OUT15_WORDS, 21
    MDEC_IDLE 25
    R     $t1, MDEC1
    CHECK $t1, 0x9684FFFF, 26           // depth 3 and bit 15: 1101b in bits 26-23

    COMPARE OUT24, mdec_out24, OUT24_WORDS, 0x1000
    COMPARE OUT15, mdec_out15, OUT15_WORDS, 0x2000

    // The 15-bit macroblocks to VRAM by DMA2, in the encoder's order (by columns)
    W     GP1, 0x04000002               // DMA direction: CPU to GP0
    W     DPCR, 0x07654BA9              // and channel 2
    li    $s1, OUT15 & 0x1FFFFF         // the macroblock's words
    li    $s2, (VY << 16) | VX          // its position
    li    $s3, 4
mb: W     GP0, 0xA0000000
    sw    $s2, GP0($s0)
    W     GP0, 0x00100010               // 16 x 16
    sw    $s1, MADR(2)($s0)
    W     BCR(2), 0x00080010            // 8 blocks of 16 words
    W     CHCR(2), 0x01000201
    WAITCH 2, 30
    addiu $s1, $s1, 512
    li    $t0, 16 << 16                 // down a macroblock
    addu  $s2, $s2, $t0
    li    $t0, (VY + 32) << 16
    srl   $t1, $s2, 16
    sll   $t1, $t1, 16
    bne   $t1, $t0, 2f
    nop
    li    $t0, (32 << 16) - 16          // the next column, back to the top
    subu  $s2, $s2, $t0
2:  addiu $s3, $s3, -1
    bne   $s3, $zero, mb
    nop

    W     GP0, 0xC0000000               // read the picture back
    W     GP0, (VY << 16) | VX
    W     GP0, 0x00200020               // 32 x 32
    la    $t2, mdec_vram
    move  $t3, $zero
3:  lw    $t0, GP0($s0)
    lw    $t4, 0($t2)
    addiu $t2, $t2, 4
    beq   $t0, $t4, 4f
    nop
    b     fail
    addiu $k1, $t3, 0x3000
4:  addiu $t3, $t3, 1
    li    $t0, 512
    bne   $t3, $t0, 3b
    nop

    END_TEST
