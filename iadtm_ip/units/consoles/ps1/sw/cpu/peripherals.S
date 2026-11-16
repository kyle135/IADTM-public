//---------------------------------------------------------------------------------------
// peripherals.S - Gate 2: every peripheral register access completes (BUG-047)
//
// The GPU (GP0 0x1F801810, GP1 0x1F801814), the SPU (0x1F801C00-0x1F801FFF), the
// controller ports and SIO1 (0x1F801040-0x1F80105F) and the CD-ROM (0x1F801800-
// 0x1F801803) are stubs until Gates 5-8 give them registers: each access is
// acknowledged, writes are dropped and reads return 0. Before, ps1.sv's stubs never
// acknowledged, so the first access to any of them stalled the CPU for good.
//
// Each block takes the writes a BIOS makes early on, then every access size at the
// first and last register of its window, through kseg1 as the BIOS does and through
// kuseg and kseg0. Every load starts from a register holding 0xFFFFFFFF.
//---------------------------------------------------------------------------------------
#include "ps1_cpu_test.inc"

#define IO_KSEG1  0xBF801000      /* kseg1 view of the I/O page, physical 0x1F801000 */
#define IO_KUSEG  0x1F801000
#define IO_KSEG0  0x9F801000

// Load with \op from \off(\base) into $t1, preset to all ones; the stub reads 0
.macro READ0 op, off, base, id
    li    $t1, 0xFFFFFFFF
    \op   $t1, \off(\base)
    nop
    CHECK $t1, 0, \id
.endm

_start:
    li    $s0, IO_KSEG1
    li    $s1, IO_KUSEG
    li    $s2, IO_KSEG0
    li    $s3, DATA0

    // GPU: GP1 reset and display off, a GP0 draw-mode word, then GPUREAD and GPUSTAT
    sw    $zero, 0x814($s0)          // GP1(00h): reset
    li    $t0, 0x03000001            // GP1(03h): display off
    sw    $t0, 0x814($s0)
    li    $t0, 0xE1000000            // GP0(E1h): draw mode
    sw    $t0, 0x810($s0)
    READ0 lw,  0x810, $s0, 1         // GPUREAD
    READ0 lw,  0x814, $s0, 2         // GPUSTAT
    READ0 lw,  0x814, $s1, 3         // GPUSTAT through kuseg
    READ0 lw,  0x814, $s2, 4         // GPUSTAT through kseg0
    READ0 lhu, 0x816, $s0, 5         // upper half of GPUSTAT
    READ0 lbu, 0x817, $s0, 6

    // SPU: SPUCNT, the main volume, a voice register; then reads at both window ends
    li    $t0, 0xC000
    sh    $t0, 0xDAA($s0)            // SPUCNT: enable, unmute
    li    $t0, 0x3FFF
    sh    $t0, 0xD80($s0)            // main volume left
    sh    $t0, 0xD82($s0)            // main volume right
    sh    $t0, 0xC00($s0)            // voice 0 volume left
    READ0 lhu, 0xDAA, $s0, 11        // SPUCNT reads back 0
    READ0 lhu, 0xDAE, $s0, 12        // SPUSTAT
    READ0 lh,  0xC00, $s0, 13
    READ0 lh,  0xFFE, $s0, 14        // last halfword of the window
    READ0 lw,  0xFFC, $s0, 15
    READ0 lbu, 0xC01, $s1, 16        // through kuseg

    // CD-ROM: select index 1, write the interrupt flag register, read all four
    li    $t0, 1
    sb    $t0, 0x800($s0)            // index register
    li    $t0, 0x1F
    sb    $t0, 0x803($s0)            // index 1: acknowledge interrupt flags
    READ0 lbu, 0x800, $s0, 21        // status
    READ0 lbu, 0x801, $s0, 22
    READ0 lbu, 0x802, $s0, 23
    READ0 lbu, 0x803, $s0, 24
    READ0 lb,  0x800, $s2, 25        // through kseg0
    READ0 lw,  0x800, $s0, 26

    // Controller ports and SIO1: JOY_CTRL reset, a JOY_DATA byte, SIO1 control;
    // then JOY_DATA, JOY_STAT and the last SIO1 register
    li    $t0, 0x0040
    sh    $t0, 0x04A($s0)            // JOY_CTRL: reset
    li    $t0, 0x01
    sb    $t0, 0x040($s0)            // JOY_DATA: controller address byte
    li    $t0, 0x0040
    sh    $t0, 0x05A($s0)            // SIO_CTRL: reset
    READ0 lbu, 0x040, $s0, 31        // JOY_DATA
    READ0 lw,  0x044, $s0, 32        // JOY_STAT
    READ0 lhu, 0x04A, $s0, 33        // JOY_CTRL reads back 0
    READ0 lhu, 0x05E, $s0, 34        // SIO_BAUD, the window's last halfword
    READ0 lw,  0x05C, $s0, 35
    READ0 lw,  0x044, $s1, 36        // JOY_STAT through kuseg

    // Back-to-back stub accesses, then main RAM still answers
    sw    $t0, 0x814($s0)
    lw    $t1, 0x814($s0)
    lhu   $t2, 0xDAE($s0)
    lw    $t3, 0x044($s0)
    lw    $t4, 0x800($s0)
    nop
    or    $t1, $t1, $t2
    or    $t1, $t1, $t3
    or    $t1, $t1, $t4
    CHECK $t1, 0, 41
    li    $t0, 0x5A5A1234
    sw    $t0, 0($s3)
    lw    $t1, 0($s3)
    nop
    CHECK $t1, 0x5A5A1234, 42

    END_TEST
