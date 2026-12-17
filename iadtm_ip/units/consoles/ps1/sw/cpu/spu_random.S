// Author: Kyle D. Gilsdorf
//---------------------------------------------------------------------------------------
// spu_random.S - Gate 6: pseudo-random SPU voices, every audio sample compared
//
// An LFSR fills 32 ADPCM blocks at 1000h with random headers (any shift, any filter,
// any flags) and data, then runs 16 rounds. Each round writes random values to every
// register of eight voices (start among the 32 blocks, any pitch, ADSR and volume,
// fixed or swept), PMON, NON, mute, the noise clock and the main volume, keys on a
// random set and off another, sometimes writes an ADSR volume or repeat address directly,
// waits a random time, and reads back each voice's ADSR volume, repeat address and
// current volumes, ENDX and SPUSTAT. The trace comparison checks those loads and every
// audio sample against the reference model.
//---------------------------------------------------------------------------------------
#include "ps1_cpu_test.inc"

#define IO     0xBF801000           /* $s0 */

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

// Spin $t3 x 4 clocks or so
.macro SPIN
1:  addiu $t3, $t3, -1
    bne   $t3, $zero, 1b
    nop
.endm

_start:
    li    $s0, IO
    li    $s1, 0x5EED5A1D            // LFSR seed
    li    $t0, 0xC000                // SPUCNT: enabled, unmuted
    sh    $t0, 0xDAA($s0)

    // 32 blocks at 1000h (transfer address 200h): 256 halfwords
    li    $t0, 0x0200
    sh    $t0, 0xDA6($s0)
    li    $s2, 256
1:  LFSR
    andi  $t1, $s2, 7                // a header every eighth halfword: flags 0-7
    bne   $t1, $zero, 2f
    andi  $t2, $s1, 0xFFFF
    andi  $t2, $s1, 0x07FF
2:  sh    $t2, 0xDA8($s0)
    addiu $s2, $s2, -1
    bne   $s2, $zero, 1b
    nop

    li    $s5, 16                    // rounds
9:  move  $s6, $zero                 // voice offset (16 bytes a voice)
3:  addu  $s7, $s0, $s6
    LFSR                             // volume left and right: any value
    sh    $s1, 0xC00($s7)
    srl   $t1, $s1, 16
    sh    $t1, 0xC02($s7)
    LFSR                             // pitch: any value
    sh    $s1, 0xC04($s7)
    LFSR                             // start: one of the 32 blocks
    andi  $t1, $s1, 0x3E
    addiu $t1, $t1, 0x0200
    sh    $t1, 0xC06($s7)
    LFSR                             // ADSR: any value
    sh    $s1, 0xC08($s7)
    srl   $t1, $s1, 16
    sh    $t1, 0xC0A($s7)
    addiu $s6, $s6, 16
    li    $t1, 128
    bne   $s6, $t1, 3b
    nop
    LFSR                             // PMON and NON among voices 0-7
    andi  $t1, $s1, 0xFF
    sh    $t1, 0xD90($s0)
    srl   $t1, $s1, 8
    andi  $t1, $t1, 0x0F             // noise on at most four
    sh    $t1, 0xD94($s0)
    LFSR                             // SPUCNT: enabled, muted or not, random noise clock
    andi  $t1, $s1, 0x7F00
    ori   $t1, $t1, 0x8000
    sh    $t1, 0xDAA($s0)
    LFSR                             // main volume: any value
    sh    $s1, 0xD80($s0)
    srl   $t1, $s1, 16
    sh    $t1, 0xD82($s0)
    LFSR                             // key on a random set, off another
    andi  $t1, $s1, 0xFF
    sh    $t1, 0xD88($s0)
    srl   $t1, $s1, 8
    andi  $t1, $t1, 0xFF
    srl   $t2, $s1, 16
    andi  $t2, $t2, 3
    bne   $t2, $zero, 4f             // key off only one round in four
    nop
    sh    $t1, 0xD8C($s0)
4:  li    $t3, 1500                  // let them play
    SPIN
    LFSR                             // now and then: an ADSR volume, a repeat address
    andi  $t1, $s1, 0x70             // voice 0-7
    addu  $s7, $s0, $t1
    srl   $t2, $s1, 8
    andi  $t2, $t2, 3
    bne   $t2, $zero, 5f
    nop
    srl   $t1, $s1, 16
    sh    $t1, 0xC0C($s7)
    andi  $t1, $s1, 0x3F
    addiu $t1, $t1, 0x0200
    sh    $t1, 0xC0E($s7)
5:  LFSR                             // a random wait
    andi  $t3, $s1, 0x7FF
    addiu $t3, $t3, 1500
    SPIN
    move  $s6, $zero                 // read back voices 0-7
6:  addu  $s7, $s0, $s6
    lhu   $t1, 0xC0C($s7)
    nop
    lhu   $t1, 0xC0E($s7)
    srl   $t2, $s6, 2
    addu  $t2, $s0, $t2
    lw    $t1, 0xE00($t2)
    nop
    addiu $s6, $s6, 16
    li    $t1, 128
    bne   $s6, $t1, 6b
    nop
    lw    $t1, 0xD9C($s0)            // ENDX
    nop
    lhu   $t1, 0xDAE($s0)            // SPUSTAT
    nop
    lw    $t1, 0xDB8($s0)            // current main volume
    nop
    addiu $s5, $s5, -1
    bne   $s5, $zero, 9b
    nop

    END_TEST
