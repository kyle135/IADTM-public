// Author: Kyle D. Gilsdorf
//---------------------------------------------------------------------------------------
// timers.S - the root counters (timers 0-2 at 0x1F801100)
//
// What a counter reads depends on when the read happens, so the checks here are the
// ones timing cannot change (flags, interrupts, counts of external clock edges, whether
// a counter moves); the trace comparison checks every value read exactly, with the
// reference model stepping its counters to the cycles in the RTL trace's T records.
// The bench's port at 0x1F802108 drives the GPU timing lines in place of the GPU's
// (bit 3 set): bit 0 hblank, bit 1 vblank, bit 2 the dot clock. gpu_timing.S checks
// the timers on the GPU's own timing.
//---------------------------------------------------------------------------------------
#include "ps1_cpu_test.inc"
#include "ps1_cpu_exc.inc"

#define T0       0x100              /* offsets from $s0 = 0xBF801000 */
#define T1       0x110
#define T2       0x120
#define CNT      0
#define MODE     4
#define TGT      8
#define ISTAT    0x070
#define IMASK    0x074
#define GPU_PORT 0x108              /* offset from $s2 = 0xBF802000 */
#define HBLANK   1
#define VBLANK   2
#define DOT      4

#define SYNC     0x001              /* mode register */
#define ZRET     0x008
#define IRQ_T    0x010
#define IRQ_M    0x020
#define REPEAT   0x040
#define TOGGLE   0x080
#define EXT      0x100
#define DIV8     0x200
#define INTF     0x400
#define HIT_T    0x800
#define HIT_M    0x1000

// Load a word of the I/O page into \reg
.macro RD reg, off
    lw    \reg, \off($s0)
    nop
.endm

// Store a constant to the I/O page. Clobbers $t0.
.macro WR off, value
    li    $t0, \value
    sw    $t0, \off($s0)
.endm

// Drive the timers' GPU timing lines from the bench. Clobbers $t0.
.macro LINES value
    li    $t0, (\value) | 8
    sw    $t0, GPU_PORT($s2)
.endm

// About 8 or more cycles per iteration (two uncached fetches). Clobbers $t9.
.macro WAIT count
    li    $t9, \count
9:  bne   $t9, $zero, 9b
    addiu $t9, $t9, -1
.endm

// Fail unless \reg < \limit (unsigned)
.macro CHECK_LT reg, limit, id
    sltiu $at, \reg, \limit
    beq   $at, $zero, fail
    addiu $k1, $zero, \id
.endm

// Fail unless \a < \b (unsigned)
.macro CHECK_RISE a, b, id
    sltu  $at, \a, \b
    beq   $at, $zero, fail
    addiu $k1, $zero, \id
.endm

// Fail unless \a == \b
.macro CHECK_SAME a, b, id
    bne   \a, \b, fail
    addiu $k1, $zero, \id
.endm

// Fail unless (\reg & \mask) == \value. Clobbers $t8.
.macro CHECK_BITS reg, mask, value, id
    andi  $t8, \reg, \mask
    CHECK $t8, \value, \id
.endm

// Read a counter twice, \gap waits apart, into $t1 and $t2
.macro TWICE off, gap
    RD    $t1, \off
    WAIT  \gap
    RD    $t2, \off
.endm

_start:
    j     main
    nop

    .org  0x180
    EXC_HANDLER

main:
    EXC_INIT
    li    $s0, 0xBF801000
    li    $s2, 0xBF802000
    LINES 0                          // the bench drives the timing lines from here on

    // Reset: each mode reads 0x400 (no interrupt requested, nothing reached), the
    // targets 0, and the counters run on the system clock
    RD    $t1, T0+MODE
    CHECK $t1, INTF, 1
    RD    $t1, T1+MODE
    CHECK $t1, INTF, 2
    RD    $t1, T2+MODE
    CHECK $t1, INTF, 3
    RD    $t1, T2+TGT
    CHECK $t1, 0, 4
    TWICE T0+CNT, 1
    CHECK_RISE $t1, $t2, 5

    // A mode write zeroes the counter; with target 0 it also reaches the target
    // (bit 11), which a read of the mode register clears
    WR    T0+MODE, 0
    RD    $t1, T0+CNT
    CHECK_LT $t1, 0x40, 6
    RD    $t1, T0+MODE
    CHECK $t1, INTF|HIT_T, 7
    RD    $t1, T0+MODE
    CHECK $t1, INTF, 8

    // A written count holds, then counts on
    WR    T0+CNT, 0x1234
    RD    $t1, T0+CNT
    addiu $t1, $t1, -0x1234
    CHECK_LT $t1, 0x40, 9

    // Reset at target 5: the counter never passes 5 (period 7: the target for one
    // cycle, 0 for two); 24 reads in a row
    WR    T1+TGT, 5
    WR    T1+MODE, ZRET
    li    $t3, 24
1:  RD    $t1, T1+CNT
    CHECK_LT $t1, 6, 10
    addiu $t3, $t3, -1
    bne   $t3, $zero, 1b
    nop
    RD    $t1, T1+MODE
    CHECK $t1, ZRET|INTF|HIT_T, 11

    // A pulse interrupt at the target, one-shot: I_STAT bit 4 once
    WR    T0+TGT, 0x80
    WR    T0+MODE, ZRET|IRQ_T
    WAIT  64
    RD    $t1, ISTAT
    CHECK $t1, 0x010, 12
    WR    ISTAT, 0
    WAIT  64
    RD    $t1, ISTAT
    CHECK $t1, 0, 13
    RD    $t1, T0+MODE
    CHECK $t1, ZRET|IRQ_T|INTF|HIT_T, 14

    // Repeat: a pulse at every target
    WR    T0+MODE, ZRET|IRQ_T|REPEAT
    WAIT  64
    RD    $t1, ISTAT
    CHECK $t1, 0x010, 15
    WR    ISTAT, 0
    WAIT  64
    RD    $t1, ISTAT
    CHECK $t1, 0x010, 16

    // Toggle, repeat: bit 10 inverts at each target and I_STAT latches every second
    // one; 40 reads of the mode register in a row
    WR    T0+MODE, ZRET|IRQ_T|REPEAT|TOGGLE
    WR    ISTAT, 0
    li    $t3, 40
2:  RD    $t1, T0+MODE
    addiu $t3, $t3, -1
    bne   $t3, $zero, 2b
    nop
    WAIT  64
    RD    $t1, ISTAT
    CHECK $t1, 0x010, 17

    // Toggle, one-shot: bit 10 stays 0 after the first target
    WR    T0+MODE, ZRET|IRQ_T|TOGGLE
    WAIT  64
    RD    $t1, T0+MODE
    CHECK $t1, ZRET|IRQ_T|TOGGLE|HIT_T, 18
    WR    T0+MODE, 0
    WR    ISTAT, 0

    // FFFFh: timer 2 from FFF0h through the wrap sets bit 12 and raises its interrupt;
    // with target 0 the mode write and the wrap reach the target too
    WR    T2+MODE, IRQ_M
    WR    T2+CNT, 0xFFF0
    WAIT  16
    RD    $t1, T2+CNT
    CHECK_LT $t1, 0x200, 19
    RD    $t1, T2+MODE
    CHECK $t1, IRQ_M|INTF|HIT_T|HIT_M, 20
    RD    $t1, ISTAT
    CHECK $t1, 0x040, 21
    WR    ISTAT, 0

    // Target FFFFh with ZRET: reaching FFFFh is a target event (and an interrupt), and
    // the counter still wraps to 0
    WR    T2+TGT, 0xFFFF
    WR    T2+MODE, ZRET|IRQ_T
    WR    T2+CNT, 0xFFF0
    WAIT  16
    RD    $t1, T2+CNT
    CHECK_LT $t1, 0x200, 22
    RD    $t1, T2+MODE
    CHECK $t1, ZRET|IRQ_T|INTF|HIT_T|HIT_M, 23
    RD    $t1, ISTAT
    CHECK $t1, 0x040, 24
    WR    ISTAT, 0

    // A count written above the target runs to FFFFh, wraps, then resets at the target
    WR    T1+TGT, 0x10
    WR    T1+MODE, ZRET
    WR    T1+CNT, 0xFFF8
    WAIT  32
    RD    $t1, T1+CNT
    CHECK_LT $t1, 0x11, 25
    RD    $t1, T1+MODE
    CHECK $t1, ZRET|INTF|HIT_T|HIT_M, 26

    // Timer 2 on the system clock / 8
    WR    T2+TGT, 0
    WR    T2+MODE, DIV8
    TWICE T2+CNT, 32
    subu  $t2, $t2, $t1
    CHECK_LT $t2, 200, 27
    sltiu $at, $t2, 8
    bne   $at, $zero, fail
    addiu $k1, $zero, 28

    // Timer 2's sync modes: 0 and 3 stop it, 1 and 2 run freely
    WR    T2+MODE, SYNC
    TWICE T2+CNT, 4
    CHECK_SAME $t1, $t2, 29
    WR    T2+MODE, SYNC|6
    TWICE T2+CNT, 4
    CHECK_SAME $t1, $t2, 30
    WR    T2+MODE, SYNC|2
    TWICE T2+CNT, 4
    CHECK_RISE $t1, $t2, 31
    WR    T2+MODE, SYNC|4
    TWICE T2+CNT, 4
    CHECK_RISE $t1, $t2, 32

    // External clocks: timer 0 counts dot clock edges, timer 1 hblank edges
    WR    T0+MODE, EXT
    .rept 5
    LINES DOT
    LINES 0
    .endr
    RD    $t1, T0+CNT
    CHECK $t1, 5, 33
    WR    T1+MODE, EXT
    .rept 3
    LINES HBLANK
    LINES 0
    .endr
    RD    $t1, T1+CNT
    CHECK $t1, 3, 34
    RD    $t1, T0+CNT
    CHECK $t1, 5, 35

    // Timer 0, sync mode 0: paused while hblank is high
    WR    T0+MODE, SYNC
    LINES HBLANK
    TWICE T0+CNT, 4
    CHECK_SAME $t1, $t2, 36
    LINES 0
    WAIT  4
    RD    $t3, T0+CNT
    CHECK_RISE $t2, $t3, 37

    // Timer 0, sync mode 1: zeroed as hblank falls
    WR    T0+MODE, SYNC|2
    WAIT  32
    LINES HBLANK
    LINES 0
    RD    $t1, T0+CNT
    CHECK_LT $t1, 0x40, 38

    // Timer 1, sync mode 2: zeroed as vblank rises, counting only while it is high
    WR    T1+MODE, SYNC|4
    TWICE T1+CNT, 4
    CHECK_SAME $t1, $t2, 39
    LINES VBLANK
    WAIT  8
    RD    $t1, T1+CNT
    CHECK_RISE $zero, $t1, 40
    LINES 0
    TWICE T1+CNT, 4
    CHECK_SAME $t1, $t2, 41

    // Timer 1, sync mode 3: paused until vblank, counting while it is high, then free
    // running with bit 0 cleared once it falls
    WR    T1+MODE, SYNC|6
    TWICE T1+CNT, 4
    CHECK_SAME $t1, $t2, 42
    LINES VBLANK
    LINES 0
    RD    $t1, T1+MODE
    CHECK_BITS $t1, 0x7FF, INTF|6, 43
    TWICE T1+CNT, 4
    CHECK_RISE $t1, $t2, 44

    // A timer interrupt reaches the CPU: the handler acknowledges it each time (the
    // period is longer than the handler, so the loop makes progress between them)
    WR    T0+TGT, 0x400
    WR    T0+MODE, ZRET|IRQ_T|REPEAT
    WR    ISTAT, 0
    WR    IMASK, 0x010
    li    $t0, 0x00400401            // BEV, IM2, IEc
    mtc0  $t0, $12
    WAIT  300
    li    $t0, 0x00400000
    mtc0  $t0, $12
    WR    IMASK, 0
    WR    T0+MODE, 0
    lui   $t8, 0xA000
    lw    $t1, EXC_COUNT($t8)
    nop
    beq   $t1, $zero, fail
    addiu $k1, $zero, 45
    lw    $t1, EXC_CAUSE($t8)
    nop
    CHECK_BITS $t1, 0x047C, 0x400, 46    // Int, IP2

    // The FFFFh event comes with the step to 0, not with FFFFh itself: write counts
    // just below FFFFh and read the mode register as the counter gets there, then clear
    // its flags (the trace comparison checks every read)
    WR    T2+TGT, 0x8000
    WR    T2+MODE, 0
    li    $t3, 24
    li    $t4, 0xFFFF
3:  subu  $t0, $t4, $t3
    sw    $t0, T2+CNT($s0)
    RD    $t1, T2+MODE
    WAIT  4
    RD    $t1, T2+MODE
    addiu $t3, $t3, -1
    bne   $t3, $zero, 3b
    nop

    // An I_STAT acknowledge commits once, so an interrupt latched in its second cycle
    // stays: sweep acknowledges across pulse periods of 31 and 37 cycles
    WR    T0+TGT, 0x1D
    WR    T0+MODE, ZRET|IRQ_T|REPEAT
    li    $t3, 64
4:  sw    $zero, ISTAT($s0)
    RD    $t1, ISTAT
    addiu $t3, $t3, -1
    bne   $t3, $zero, 4b
    nop
    WR    T0+TGT, 0x23
    WR    T0+MODE, ZRET|IRQ_T|REPEAT
    li    $t3, 64
5:  sw    $zero, ISTAT($s0)
    RD    $t1, ISTAT
    addiu $t3, $t3, -1
    bne   $t3, $zero, 5b
    nop
    WR    T0+MODE, 0
    WR    ISTAT, 0

    // A write to the mode register's upper halfword is no mode write: the count stays
    WR    T2+CNT, 0x4000
    li    $t0, 0x0040
    sh    $t0, T2+MODE+2($s0)
    RD    $t1, T2+CNT
    addiu $t1, $t1, -0x4000
    CHECK_LT $t1, 0x100, 53

    // Access widths: byte and halfword writes merge into the low halfword, a write to
    // the upper halfword changes nothing, and +0xC reads 0
    WR    T2+TGT, 0x1234
    li    $t0, 0x56
    sb    $t0, T2+TGT($s0)
    RD    $t1, T2+TGT
    CHECK $t1, 0x1256, 47
    li    $t0, 0xAB
    sb    $t0, T2+TGT+1($s0)
    RD    $t1, T2+TGT
    CHECK $t1, 0xAB56, 48
    li    $t0, 0x7777
    sh    $t0, T2+TGT+2($s0)
    RD    $t1, T2+TGT
    CHECK $t1, 0xAB56, 49
    lhu   $t1, T2+TGT($s0)
    nop
    CHECK $t1, 0xAB56, 50
    lbu   $t1, T2+TGT+1($s0)
    nop
    CHECK $t1, 0xAB, 51
    RD    $t1, T2+0xC
    CHECK $t1, 0, 52

    END_TEST
