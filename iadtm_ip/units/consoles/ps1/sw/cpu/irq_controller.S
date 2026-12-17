// Author: Kyle D. Gilsdorf
//---------------------------------------------------------------------------------------
// irq_controller.S - Gate 3: the interrupt controller (I_STAT, I_MASK)
//
// I_STAT (0x1F801070) latches a rising edge on each of eleven sources; writing a 0 bit
// acknowledges it, a 1 leaves it. I_MASK (0x1F801074) enables sources, and Cause.IP2
// is set while I_STAT and I_MASK share a bit. Bits 11-31 read as 0; a byte or halfword
// write leaves the other lanes' bits alone. The bench's port at 0x1F802104 drives the
// sources (bits 10:0).
//---------------------------------------------------------------------------------------
#include "ps1_cpu_test.inc"
#include "ps1_cpu_exc.inc"

_start:
    j     main
    nop

    .org  0x180
    EXC_HANDLER

main:
    EXC_INIT
    syscall                          // Cause.ExcCode's reset value is undefined: set it
    lui   $s0, CTRL_HI               // I_STAT, I_MASK and the port off $s0

    // I_MASK keeps bits 0-10
    li    $t0, 0xFFFFFFFF
    sw    $t0, I_MASK_LO($s0)
    lw    $t1, I_MASK_LO($s0)
    nop
    CHECK $t1, 0x000007FF, 1
    sw    $zero, I_MASK_LO($s0)
    lw    $t1, I_MASK_LO($s0)
    nop
    CHECK $t1, 0, 2

    // A rising source sets its bit; the bit stays when the source falls
    lw    $t1, I_STAT_LO($s0)
    nop
    CHECK $t1, 0, 3
    li    $t0, 0x008                 // source 3 (DMA)
    sw    $t0, IRQ_PORT_LO($s0)
    lw    $t1, I_STAT_LO($s0)
    nop
    CHECK $t1, 0x008, 4
    sw    $zero, IRQ_PORT_LO($s0)
    lw    $t1, I_STAT_LO($s0)
    nop
    CHECK $t1, 0x008, 5
    li    $t0, 0x408                 // sources 3 and 10 rise
    sw    $t0, IRQ_PORT_LO($s0)
    lw    $t1, I_STAT_LO($s0)
    nop
    CHECK $t1, 0x408, 6

    // Acknowledge: a written 0 clears, a written 1 keeps; a source that stays high does
    // not set its bit again
    li    $t0, 0xFFFFFFF7
    sw    $t0, I_STAT_LO($s0)
    lw    $t1, I_STAT_LO($s0)
    nop
    CHECK $t1, 0x400, 7
    li    $t0, 0xFB                  // byte 0: clears bit 2 only (already clear)
    sb    $t0, I_STAT_LO($s0)
    lw    $t1, I_STAT_LO($s0)
    nop
    CHECK $t1, 0x400, 8
    sb    $zero, I_STAT_LO + 1($s0)  // byte 1: clears bits 8-10
    lw    $t1, I_STAT_LO($s0)
    nop
    CHECK $t1, 0, 9
    lhu   $t2, I_STAT_LO($s0)
    nop
    CHECK $t2, 0, 10

    // Sub-word writes to I_MASK
    li    $t0, 0x03
    sb    $t0, I_MASK_LO + 1($s0)    // bits 8-9
    lw    $t1, I_MASK_LO($s0)
    nop
    CHECK $t1, 0x300, 11
    li    $t0, 0x81
    sb    $t0, I_MASK_LO($s0)        // bits 0 and 7
    lw    $t1, I_MASK_LO($s0)
    nop
    CHECK $t1, 0x381, 12
    sh    $zero, I_MASK_LO + 2($s0)  // the upper half has no bits
    lhu   $t1, I_MASK_LO($s0)
    nop
    CHECK $t1, 0x381, 13
    sw    $zero, I_MASK_LO($s0)
    sw    $zero, IRQ_PORT_LO($s0)

    // A masked bit does not interrupt; unmasking it does
    li    $t0, 0x00400401            // BEV, IM2, IEc
    mtc0  $t0, $12
    li    $t0, 0x020                 // source 5 (timer 1)
    sw    $t0, IRQ_PORT_LO($s0)
    lw    $t1, I_STAT_LO($s0)
    nop
    CHECK $t1, 0x020, 20
    CHECK_LOG EXC_COUNT, 1, 21
    mfc0  $t1, $13
    nop
    andi  $t1, $t1, 0x0400
    CHECK $t1, 0, 22                 // IP2 low while masked
    li    $t0, 0x020
    sw    $t0, I_MASK_LO($s0)
irq1_window:
    lui   $t8, 0xA000
irq1_poll:
    lw    $t1, EXC_COUNT($t8)
    nop
    sltiu $t1, $t1, 2
    bne   $t1, $zero, irq1_poll
    nop
irq1_end:
    CHECK_LOG EXC_COUNT, 2, 23
    CHECK_LOG EXC_CAUSE, 0x00000400, 24  // Int, IP2
    CHECK_EPC_IN irq1_window, irq1_end, 25
    lw    $t1, I_STAT_LO($s0)
    nop
    CHECK $t1, 0, 26                 // the handler acknowledged it

    // Two sources, one enabled: only the enabled one interrupts
    li    $t0, 0x200                 // enable source 9 (SPU) only
    sw    $t0, I_MASK_LO($s0)
    li    $t0, 0x002                 // source 1 (GPU) rises: masked
    sw    $t0, IRQ_PORT_LO($s0)
    lw    $t1, I_STAT_LO($s0)
    nop
    CHECK $t1, 0x002, 30
    mfc0  $t1, $13
    nop
    andi  $t1, $t1, 0x0400
    CHECK $t1, 0, 31
    li    $t0, 0x202                 // source 9 rises too
    sw    $t0, IRQ_PORT_LO($s0)
irq2_window:
    lui   $t8, 0xA000
irq2_poll:
    lw    $t1, EXC_COUNT($t8)
    nop
    sltiu $t1, $t1, 3
    bne   $t1, $zero, irq2_poll
    nop
irq2_end:
    CHECK_LOG EXC_COUNT, 3, 32
    CHECK_EPC_IN irq2_window, irq2_end, 33

    sw    $zero, I_MASK_LO($s0)
    li    $t0, 0x00400000
    mtc0  $t0, $12
    END_TEST
