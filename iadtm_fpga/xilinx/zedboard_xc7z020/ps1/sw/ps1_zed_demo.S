//---------------------------------------------------------------------------------------
// ps1_zed_demo.S - the PS1 ZedBoard demo: a picture from the GPU, a tune from the SPU
//
// Runs as the BIOS (from 0xBFC00000; tcl/ps7_program.tcl writes the binary to the
// BIOS's place in the DDR, 0120_0000h). It draws once: a shaded background, a shaded
// triangle, a dotted yellow frame, four step bars and a chord square, then turns the
// display on. Then forever: a four-chord arpeggio (C, Am, F, G), four steps a chord,
// on two SPU voices playing one looping ADPCM square-wave block: voice 0 the arpeggio,
// voice 1 the chord's bass note. Each step lights its bar; each chord colours the
// square. Steps are counted in vblanks (I_STAT bit 0), so the tempo follows the
// video timing, not the CPU's speed out of the DDR.
//
// Pitches: SPU pitch = f x 28 x 4096 / fs for the 28-sample block, with the board's
// fs = 33.854 MHz / 768 = 44,081 Hz (ps1_zedboard_clk; a PS1's is 44,100 Hz). Equal
// temperament, A4 = 440 Hz.
//---------------------------------------------------------------------------------------
#define IO      0xBF801000          /* $s0 */
#define GP0     0x810
#define GP1     0x814
#define ISTAT   0x070
#define KON     0xD88
#define KOFF    0xD8C
#define V(n, r) (0xC00 + 16 * (n) + (r))
#define XY(x, y) (((y) << 16) | (x))
#define FRAMES  10                  /* vblanks a step */
#define GATE    7                   /* vblanks before the key off */
#define BAR_Y   192
#define DIM     0x00404040
#define LIT     0x0030E0F0          /* GP0 colours are 0xBBGGRR */

    .set noreorder
    .set noat
    .text
    .globl _start

.macro PUT off, value
    li    $t0, \value
    sh    $t0, \off($s0)
.endm

.macro GP0W value
    li    $t0, \value
    sw    $t0, GP0($s0)
.endm

.macro GP1W value
    li    $t0, \value
    sw    $t0, GP1($s0)
.endm

// Wait for GPUSTAT bit 26 (ready for a command)
.macro GPUIDLE
1:  lw    $t1, GP1($s0)
    nop
    srl   $t1, $t1, 26
    andi  $t1, $t1, 1
    beq   $t1, $zero, 1b
    nop
.endm

// A halfword to sound RAM at the transfer address
.macro RAM value
    li    $t0, \value
    sh    $t0, 0xDA8($s0)
.endm

_start:
    li    $s0, IO

    //-----------------------------------------------------------------------------------
    // The picture (320 x 240 at VRAM (0, 0))
    //-----------------------------------------------------------------------------------
    GP1W  0x00000000                // reset
    GP1W  0x08000001                // 320 x 240, NTSC, 15-bit
    GP1W  0x05000000                // display start (0, 0)
    GP0W  0xE1000200                // dither
    GP0W  0xE3000000                // drawing area (0, 0)-(319, 239)
    GP0W  0xE4000000 | (239 << 10) | 319
    GP0W  0xE5000000                // offset (0, 0)
    GPUIDLE                         // background: navy at the top to plum at the bottom
    GP0W  0x38501810
    GP0W  XY(0, 0)
    GP0W  0x00501810
    GP0W  XY(320, 0)
    GP0W  0x00501860
    GP0W  XY(0, 240)
    GP0W  0x00501860
    GP0W  XY(320, 240)
    GPUIDLE                         // a shaded triangle: red, green, blue corners
    GP0W  0x300000FF
    GP0W  XY(230, 24)
    GP0W  0x0000FF00
    GP0W  XY(296, 150)
    GP0W  0x00FF0000
    GP0W  XY(164, 150)
    GPUIDLE                         // a dotted yellow frame
    GP0W  0x4800F0F0
    GP0W  XY(4, 4)
    GP0W  XY(315, 4)
    GP0W  XY(315, 235)
    GP0W  XY(4, 235)
    GP0W  XY(4, 4)
    GP0W  0x55555555
    GP1W  0x03000000                // display on

    //-----------------------------------------------------------------------------------
    // The SPU: one looping square-wave block at 1000h, two voices on it
    //-----------------------------------------------------------------------------------
    PUT   0xDAA, 0xC000             // SPUCNT: enabled, unmuted
    PUT   0xD80, 0x3FFF             // main volume
    PUT   0xD82, 0x3FFF
    PUT   0xDA6, 0x0200             // transfer address 1000h
    RAM   0x0701                    // loop start, end + repeat; filter 0, shift 1
    RAM   0x7777                    // 14 samples of +7, 14 of -7
    RAM   0x7777
    RAM   0x7777
    RAM   0x9977
    RAM   0x9999
    RAM   0x9999
    RAM   0x9999
    PUT   V(0, 0x0), 0x1800         // voice 0: the arpeggio
    PUT   V(0, 0x2), 0x1800
    PUT   V(0, 0x6), 0x0200         // start address 1000h
    PUT   V(0, 0x8), 0x1F6A         // attack linear 1Fh, decay 6, sustain level Ah
    PUT   V(0, 0xA), 0xD40B         // sustain exponential decrease 50h, release linear 0Bh
    PUT   V(1, 0x0), 0x1400         // voice 1: the bass
    PUT   V(1, 0x2), 0x1400
    PUT   V(1, 0x6), 0x0200
    PUT   V(1, 0x8), 0x1F6F
    PUT   V(1, 0xA), 0xD40E

    //-----------------------------------------------------------------------------------
    // The tune: $s1 = step 0-15
    //-----------------------------------------------------------------------------------
    move  $s1, $zero
step:
    la    $t2, melody               // voice 0's pitch
    sll   $t3, $s1, 1
    addu  $t2, $t2, $t3
    lhu   $t4, 0($t2)
    nop
    sh    $t4, V(0, 0x4)($s0)
    andi  $t5, $s1, 3
    bne   $t5, $zero, 2f            // not a chord's first step
    li    $s3, 1                    // key on mask: voice 0

    srl   $t5, $s1, 2               // the chord: bass pitch, square colour
    la    $t2, bass
    sll   $t3, $t5, 1
    addu  $t2, $t2, $t3
    lhu   $t4, 0($t2)
    nop
    sh    $t4, V(1, 0x4)($s0)
    la    $t2, colour
    sll   $t3, $t5, 2
    addu  $t2, $t2, $t3
    lw    $t4, 0($t2)
    GPUIDLE
    lui   $t0, 0x0200               // fill rectangle
    or    $t0, $t0, $t4
    sw    $t0, GP0($s0)
    GP0W  XY(32, 32)
    GP0W  XY(96, 96)
    li    $s3, 3                    // key on mask: voices 0 and 1
2:
    sh    $s3, KON($s0)

    li    $s4, 0                    // the bars: dim, the step's lit
3:  li    $t8, DIM
    jal   bar
    move  $t7, $s4
    addiu $s4, $s4, 1
    slti  $t1, $s4, 4
    bne   $t1, $zero, 3b
    nop
    li    $t8, LIT
    jal   bar
    andi  $t7, $s1, 3

    li    $s2, GATE
4:  jal   vblank
    nop
    addiu $s2, $s2, -1
    bne   $s2, $zero, 4b
    nop
    andi  $t5, $s1, 3               // key off: voice 0, and voice 1 at a chord's end
    xori  $t5, $t5, 3
    bne   $t5, $zero, 5f
    li    $t6, 1
    li    $t6, 3
5:  sh    $t6, KOFF($s0)
    li    $s2, FRAMES - GATE
6:  jal   vblank
    nop
    addiu $s2, $s2, -1
    bne   $s2, $zero, 6b
    nop
    addiu $s1, $s1, 1
    b     step
    andi  $s1, $s1, 15

// Fill bar $t7 (0-3) with colour $t8. Clobbers $t0, $t1.
bar:
    GPUIDLE
    lui   $t0, 0x0200
    or    $t0, $t0, $t8
    sw    $t0, GP0($s0)
    sll   $t0, $t7, 6               // x = 32 + 64 x i
    addiu $t0, $t0, 32
    lui   $t1, BAR_Y
    or    $t0, $t0, $t1
    sw    $t0, GP0($s0)
    GP0W  XY(48, 24)
    jr    $ra
    nop

// Wait for the next vblank and acknowledge it. Clobbers $t1.
vblank:
    lw    $t1, ISTAT($s0)
    nop
    andi  $t1, $t1, 1
    beq   $t1, $zero, vblank
    nop
    li    $t1, -2                   // a 0 bit acknowledges
    jr    $ra
    sw    $t1, ISTAT($s0)

    .align 2
melody:                             // C5 E5 G5 C6, A4 C5 E5 A5, F4 A4 C5 F5, G4 B4 D5 G5
    .half 0x0551, 0x06B3, 0x07F8, 0x0AA3
    .half 0x0479, 0x0551, 0x06B3, 0x08F2
    .half 0x038D, 0x0479, 0x0551, 0x0719
    .half 0x03FC, 0x0505, 0x05F8, 0x07F8
bass:                               // C3, A2, F2, G2
    .half 0x0154, 0x011E, 0x00E3, 0x00FF
colour:                             // the chord square
    .word 0x0030A0F0, 0x00F07030, 0x0040D060, 0x00C040D0
