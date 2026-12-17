// Author: Kyle D. Gilsdorf
//---------------------------------------------------------------------------------------
// spu.S - Gate 6: SPU voices, checked through the audio samples and the read-back
//
// Sound RAM is filled through 1DA6h/1DA8h with five ADPCM blocks: a square wave that
// loops (loop start, then an end+repeat block with filter 1), a one-shot (filter 2,
// end without repeat), and blocks with filters 3 and 4 and shifts 0, 4, 9 and 13. Four
// voices play them: an exponential attack with decay and a decreasing sustain, a swept
// left volume, pitch modulation from voice 1, and noise. Mid-way: key off (release),
// a pitch above 3FFFh, a direct ADSR-volume write, a repeat-address write, a main
// volume sweep; at the end SPUCNT bit 15 is cleared. The voices' ADSR volume, repeat
// address and current volumes, ENDX, KON, SPUSTAT and the main volume are read back
// on the way; the trace comparison checks those loads and every audio sample (A
// records) against the reference model.
//---------------------------------------------------------------------------------------
#include "ps1_cpu_test.inc"

#define IO     0xBF801000           /* $s0 */
#define V(n, r) (0xC00 + 16 * (n) + (r))

.macro PUT off, value
    li    $t0, \value
    sh    $t0, \off($s0)
.endm

// Read a halfword into $t1 (the trace compares it)
.macro PEEK off
    lhu   $t1, \off($s0)
    nop
.endm

// Store \value at the transfer address (1DA8h)
.macro RAM value
    li    $t0, \value
    sh    $t0, 0xDA8($s0)
.endm

// One 16-byte block: header, then seven data halfwords
.macro BLOCK hdr, d1, d2, d3, d4, d5, d6, d7
    RAM \hdr
    RAM \d1
    RAM \d2
    RAM \d3
    RAM \d4
    RAM \d5
    RAM \d6
    RAM \d7
.endm

// Spin about \n x 4 clocks
.macro WAIT n
    li    $t3, \n
1:  addiu $t3, $t3, -1
    bne   $t3, $zero, 1b
    nop
.endm

_start:
    li    $s0, IO
    PUT   0xDAA, 0xC000             // SPUCNT: enabled, unmuted
    PUT   0xD80, 0x3FFF             // main volume, fixed
    PUT   0xD82, 0x3000

    // Sound RAM from 1000h (address register 200h)
    PUT   0xDA6, 0x0200
    // 1000h: square wave, filter 0, shift 0, loop start
    BLOCK 0x0400, 0x7777, 0x7777, 0x7777, 0x8877, 0x8888, 0x8888, 0x8888
    // 1010h: filter 1, shift 4, end + repeat (back to 1000h)
    BLOCK 0x0314, 0x1234, 0x5678, 0x9ABC, 0xDEF0, 0x0F1E, 0x2D3C, 0x4B5A
    // 1020h: one-shot, filter 2, shift 2, end
    BLOCK 0x0122, 0x7531, 0x8642, 0x1357, 0x2468, 0xF0F0, 0x0F0F, 0x7F80
    // 1030h: filter 3, shift 9, loop start; 1040h: filter 4, shift 13 (as 9), end+repeat
    BLOCK 0x0439, 0x4321, 0xCDEF, 0x0123, 0x89AB, 0x7654, 0xFEDC, 0x3210
    BLOCK 0x034D, 0x1111, 0x2222, 0xEEEE, 0xDDDD, 0x7070, 0x0707, 0x8181

    // Voice 0: the square wave; exponential attack 10h, decay 4, sustain level 8,
    // sustain linear decreasing rate 20h, release 0Ah
    PUT   V(0, 0x0), 0x3FFF
    PUT   V(0, 0x2), 0x2000
    PUT   V(0, 0x4), 0x1000
    PUT   V(0, 0x6), 0x0200
    PUT   V(0, 0x8), 0x9048
    PUT   V(0, 0xA), 0x480A
    // Voice 1: the one-shot; left swept (exponential increase, rate 30h), right fixed
    PUT   V(1, 0x0), 0xC030
    PUT   V(1, 0x2), 0x1800
    PUT   V(1, 0x4), 0x0800
    PUT   V(1, 0x6), 0x0204
    PUT   V(1, 0x8), 0x00FF
    PUT   V(1, 0xA), 0x0000
    // Voice 2: filters 3 and 4, pitch-modulated by voice 1
    PUT   V(2, 0x0), 0x2000
    PUT   V(2, 0x2), 0x2000
    PUT   V(2, 0x4), 0x1800
    PUT   V(2, 0x6), 0x0206
    PUT   V(2, 0x8), 0x0A0F
    PUT   V(2, 0xA), 0x1F45
    // Voice 3: noise
    PUT   V(3, 0x0), 0x1000
    PUT   V(3, 0x2), 0x0800
    PUT   V(3, 0x4), 0x1000
    PUT   V(3, 0x6), 0x0200
    PUT   V(3, 0x8), 0x050F
    PUT   V(3, 0xA), 0x0000
    PUT   0xD90, 0x0004             // PMON: voice 2
    PUT   0xD94, 0x0008             // NON: voice 3
    PUT   0xDAA, 0xD100             // noise shift 4, step 1

    PUT   0xD88, 0x000F             // key on 0-3
    PEEK  0xD88
    WAIT  1000
    PEEK  0xD88
    PEEK  0xD9C                     // ENDX
    PEEK  V(0, 0xC)
    PEEK  V(0, 0xE)
    PEEK  0xDAE
    WAIT  6000
    PEEK  V(0, 0xC)
    PEEK  V(1, 0xC)
    PEEK  V(2, 0xC)
    PEEK  V(3, 0xC)
    PEEK  V(0, 0xE)
    PEEK  V(2, 0xE)
    PEEK  0xD9C
    PEEK  0xE04                     // voice 1's current volumes
    PEEK  0xE06
    PEEK  0xDAE

    PUT   0xD8C, 0x0001             // key off voice 0: release
    PUT   V(2, 0x4), 0x7000         // above 3FFFh
    PUT   V(3, 0xC), 0x2000         // ADSR volume, directly
    PUT   V(0, 0xE), 0x0202         // repeat address: the end+repeat block itself
    PUT   0xD80, 0xA040             // main left: linear decrease, rate 40h
    WAIT  6000
    PEEK  V(0, 0xC)
    PEEK  V(3, 0xC)
    PEEK  V(0, 0xE)
    PEEK  0xD9C
    PEEK  0xDB8                     // current main volume
    PEEK  0xDBA
    PEEK  0xDAE

    PUT   0xD88, 0x0002             // key voice 1 on again
    WAIT  3000
    PEEK  V(1, 0xC)
    PEEK  0xD9C
    PUT   0xDAA, 0x4000             // SPUCNT bit 15 clear: every voice off
    WAIT  500
    PEEK  V(1, 0xC)
    PEEK  V(2, 0xC)

    END_TEST
