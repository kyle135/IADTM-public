// Author: Kyle D. Gilsdorf
//---------------------------------------------------------------------------------------
// peripherals.S - Gate 2: every peripheral register access completes (BUG-047)
//
// The controller ports and SIO1 (0x1F801040-0x1F80105F): every access is acknowledged,
// the JOY_* registers hold what is written, and SIO1 is a stub that drops writes and
// reads 0. Before BUG-047, ps1.sv's stubs never acknowledged, so the first access to any
// of them stalled the CPU for good. (gpu.S and cdrom_spu.S cover the other windows.)
// hvl/ps1_io_tb.sv runs transfers with controllers; here no byte is ever sent.
//
// The block takes the writes a BIOS makes early on, then every access size at the
// first and last register of its window, through kseg1 as the BIOS does and through
// kuseg and kseg0. Every load starts from a register holding 0xFFFFFFFF.
//---------------------------------------------------------------------------------------
#include "ps1_cpu_test.inc"

#define IO_KSEG1  0xBF801000      /* kseg1 view of the I/O page, physical 0x1F801000 */
#define IO_KUSEG  0x1F801000
#define IO_KSEG0  0x9F801000

// Load with \op from \off(\base) into $t1, preset to all ones, and check it
.macro READ op, off, base, value, id
    li    $t1, 0xFFFFFFFF
    \op   $t1, \off(\base)
    nop
    CHECK $t1, \value, \id
.endm

_start:
    li    $s0, IO_KSEG1
    li    $s1, IO_KUSEG
    li    $s2, IO_KSEG0
    li    $s3, DATA0

    // Controller ports and SIO1: JOY_CTRL reset, a JOY_DATA byte, SIO1 control;
    // then JOY_DATA, JOY_STAT and the last SIO1 register
    li    $t0, 0x0040
    sh    $t0, 0x04A($s0)            // JOY_CTRL: reset
    li    $t0, 0x01
    sb    $t0, 0x040($s0)            // JOY_DATA: controller address byte
    li    $t0, 0x0040
    sh    $t0, 0x05A($s0)            // SIO_CTRL: reset
    READ  lbu, 0x040, $s0, 0, 31     // JOY_DATA: nothing received
    READ  lw,  0x044, $s0, 0, 32     // JOY_STAT: a byte held, TXEN off
    READ  lhu, 0x04A, $s0, 0, 33     // JOY_CTRL: cleared by its reset bit
    READ  lhu, 0x05E, $s0, 0, 34     // SIO_BAUD, the window's last halfword
    READ  lw,  0x05C, $s0, 0, 35
    READ  lw,  0x044, $s1, 0, 36     // JOY_STAT through kuseg
    READ  lw,  0x048, $s2, 0, 37     // JOY_MODE and JOY_CTRL through kseg0

    // The registers hold the bits they have, a halfword at a time, until the reset bit
    sh    $t0, 0x04A($s0)            // drops the held byte
    READ  lw,  0x044, $s0, 0x5, 38   // JOY_STAT: ready and idle
    li    $t0, 0x000D
    sh    $t0, 0x048($s0)            // JOY_MODE: 8 bits, factor 1
    li    $t0, 0x2012
    sh    $t0, 0x04A($s0)            // JOY_CTRL: select port 2, acknowledge (reads 0)
    li    $t0, 0x0088
    sh    $t0, 0x04E($s0)            // JOY_BAUD: 250 kHz
    READ  lw,  0x048, $s0, 0x2002000D, 39
    READ  lhu, 0x04E, $s0, 0x0088, 40
    li    $t0, 0x0040
    sh    $t0, 0x04A($s0)
    READ  lw,  0x048, $s0, 0, 43
    READ  lhu, 0x04E, $s0, 0, 44

    // Back-to-back accesses, then main RAM still answers
    sh    $t0, 0x04A($s0)
    lw    $t1, 0x040($s0)
    lw    $t2, 0x05C($s0)
    lw    $t3, 0x044($s0)
    lw    $t4, 0x048($s0)
    nop
    or    $t1, $t1, $t2
    or    $t1, $t1, $t3
    or    $t1, $t1, $t4
    CHECK $t1, 0x5, 41
    li    $t0, 0x5A5A1234
    sw    $t0, 0($s3)
    lw    $t1, 0($s3)
    nop
    CHECK $t1, 0x5A5A1234, 42

    END_TEST
