// Author: Kyle D. Gilsdorf
//---------------------------------------------------------------------------------------
// gpu_timing.S - Gate 5: the GPU's video timing, and the timers and VBLANK on it
//
// The timing starts at line 16 (the first displayed line) from power-up. A line is
// about 2150 system clocks (3413 GPU ticks at 715909/451584 per clock) and an NTSC
// frame 263 lines, so this program runs for about one frame. What it reads depends on
// the cycle; the checks here are the ones timing cannot change, and the trace
// comparison checks every value read against the reference model's timing.
//---------------------------------------------------------------------------------------
#include "ps1_cpu_test.inc"
#include "ps1_cpu_exc.inc"

#define GP0    0x810                /* offsets from $s0 = 0xBF801000 */
#define GP1    0x814
#define ISTAT  0x070
#define IMASK  0x074
#define T0     0x100
#define T1     0x110
#define CNT    0
#define MODE   4
#define SYNC   0x001
#define EXT    0x100

.macro GP1W value
    li    $t0, \value
    sw    $t0, GP1($s0)
.endm

.macro WR off, value
    li    $t0, \value
    sw    $t0, \off($s0)
.endm

.macro RD reg, off
    lw    \reg, \off($s0)
    nop
.endm

// About 8 or more cycles per iteration. Clobbers $t9.
.macro WAIT count
    li    $t9, \count
9:  bne   $t9, $zero, 9b
    addiu $t9, $t9, -1
.endm

// Fail unless \lo <= \reg <= \hi (unsigned)
.macro CHECK_IN reg, lo, hi, id
    sltiu $at, \reg, \lo
    bne   $at, $zero, fail
    addiu $k1, $zero, \id
    sltiu $at, \reg, \hi + 1
    beq   $at, $zero, fail
    nop
.endm

_start:
    j     main
    nop

    .org  0x180
    EXC_HANDLER

main:
    EXC_INIT
    li    $s0, 0xBF801000

    // Outside vblank in 240-line mode, GPUSTAT bit 31 is the parity of the line on
    // display: 48 reads spread over several lines see it both ways
    li    $t3, 48
    move  $t4, $zero                 // OR of the reads
    li    $t5, -1                    // AND of the reads
1:  lw    $t1, GP1($s0)
    WAIT  30
    or    $t4, $t4, $t1
    and   $t5, $t5, $t1
    addiu $t3, $t3, -1
    bne   $t3, $zero, 1b
    nop
    srl   $t4, $t4, 31
    CHECK $t4, 1, 1
    srl   $t5, $t5, 31
    CHECK $t5, 0, 2

    // Timer 1 counts hblanks (one per line), timer 0 dots (256 wide: video clock / 10)
    WR    T1+MODE, EXT
    WR    T0+MODE, EXT
    WAIT  600
    RD    $t1, T1+CNT
    CHECK_IN $t1, 1, 8, 3
    RD    $t1, T0+CNT
    CHECK_IN $t1, 100, 4000, 4
    // Other widths: 640 (/4), 368 (/7), 320 (/8), 512 (/5)
    GP1W  0x08000003
    WR    T0+MODE, EXT
    WAIT  50
    RD    $t1, T0+CNT
    GP1W  0x08000040
    WR    T0+MODE, EXT
    WAIT  50
    RD    $t1, T0+CNT
    GP1W  0x08000001
    WR    T0+MODE, EXT
    WAIT  50
    RD    $t1, T0+CNT
    GP1W  0x08000002
    WR    T0+MODE, EXT
    WAIT  50
    RD    $t1, T0+CNT
    GP1W  0x08000000

    // Timer 0 paused in hblank (sync mode 0) and zeroed as it ends (sync mode 1), on the
    // system clock: 16 reads of each
    WR    T0+MODE, SYNC
    li    $t3, 16
2:  RD    $t1, T0+CNT
    WAIT  20
    addiu $t3, $t3, -1
    bne   $t3, $zero, 2b
    nop
    WR    T0+MODE, SYNC|2
    li    $t3, 16
3:  RD    $t1, T0+CNT
    WAIT  20
    addiu $t3, $t3, -1
    bne   $t3, $zero, 3b
    nop

    // Vblank: with GP1(07h) Y2 = 30h it starts at line 48, sets I_STAT bit 0, and the
    // CPU takes the interrupt
    sw    $zero, ISTAT($s0)
    GP1W  0x0700C010                 // Y1 = 10h, Y2 = 30h
    WR    IMASK, 0x001
    li    $t0, 0x00400401            // BEV, IM2, IEc
    mtc0  $t0, $12
    li    $t3, 100000
    lui   $t8, 0xA000
4:  lw    $t1, EXC_COUNT($t8)
    addiu $t3, $t3, -1
    beq   $t3, $zero, fail
    addiu $k1, $zero, 5
    beq   $t1, $zero, 4b
    nop
    li    $t0, 0x00400000
    mtc0  $t0, $12
    WR    IMASK, 0
    lw    $t1, EXC_CAUSE($t8)
    nop
    andi  $t1, $t1, 0x047C
    CHECK $t1, 0x400, 6              // Int, IP2
    lw    $t1, GP1($s0)              // bit 31 is 0 in vblank
    nop
    srl   $t1, $t1, 31
    CHECK $t1, 0, 7
    // Timer 1, sync mode 2: counts only while vblank is high, as it is now
    WR    T1+MODE, SYNC|4
    RD    $t1, T1+CNT
    WAIT  20
    RD    $t2, T1+CNT
    sltu  $at, $t1, $t2
    beq   $at, $zero, fail
    addiu $k1, $zero, 8

    // Interlaced 240-line mode: GPUSTAT bit 13 is the field, which changes as the
    // frame wraps
    GP1W  0x08000020
    lw    $t5, GP1($s0)
    li    $t6, 0x2000
    and   $t5, $t5, $t6
    li    $t3, 100000
5:  lw    $t1, GP1($s0)
    addiu $t3, $t3, -1
    beq   $t3, $zero, fail
    addiu $k1, $zero, 9
    and   $t1, $t1, $t6
    beq   $t1, $t5, 5b
    nop

    // 480i: outside vblank GPUSTAT bit 31 is the field, 1 in this one; vblank ends at
    // line 16 (the display range back at 10h-100h)
    GP1W  0x08000024
    GP1W  0x07040010
    li    $t3, 100000
6:  lw    $t1, GP1($s0)
    addiu $t3, $t3, -1
    beq   $t3, $zero, fail
    addiu $k1, $zero, 10
    bgez  $t1, 6b
    nop

    // Y1 = Y2: vblank starts there and does not end (the start wins), so I_STAT bit 0
    // is set and bit 31 reads 0 about 16 lines later
    GP1W  0x07006018                 // Y1 = Y2 = 18h
    sw    $zero, ISTAT($s0)
    WAIT  4000
    lw    $t1, ISTAT($s0)
    nop
    CHECK $t1, 0x001, 12
    lw    $t1, GP1($s0)
    nop
    srl   $t1, $t1, 31
    CHECK $t1, 0, 13

    // The next frame is the odd field, one line shorter: wait for bit 13 to change back,
    // then for the first odd-parity display line (17) in interlaced 240-line mode; the
    // trace comparison sees where each wait ends
    GP1W  0x08000020
    GP1W  0x07040010
    lw    $t5, GP1($s0)
    li    $t6, 0x2000
    and   $t5, $t5, $t6
    li    $t3, 100000
7:  lw    $t1, GP1($s0)
    addiu $t3, $t3, -1
    beq   $t3, $zero, fail
    addiu $k1, $zero, 14
    and   $t1, $t1, $t6
    beq   $t1, $t5, 7b
    nop
    li    $t3, 100000
8:  lw    $t1, GP1($s0)
    addiu $t3, $t3, -1
    beq   $t3, $zero, fail
    addiu $k1, $zero, 15
    bgez  $t1, 8b
    nop
    sw    $zero, ISTAT($s0)

    // PAL: 3406 ticks per line. Timer 1 counts hblanks; timer 0, zeroed as each hblank
    // ends (sync mode 1), reads the system clocks since, so every read shows the line
    // phase
    GP1W  0x08000008
    WR    T1+MODE, EXT
    WR    T0+MODE, SYNC|2
    li    $t3, 24
3:  RD    $t1, T0+CNT
    WAIT  60
    addiu $t3, $t3, -1
    bne   $t3, $zero, 3b
    nop
    RD    $t1, T1+CNT
    CHECK_IN $t1, 1, 40, 11
    GP1W  0x08000000
    sw    $zero, ISTAT($s0)

    END_TEST
