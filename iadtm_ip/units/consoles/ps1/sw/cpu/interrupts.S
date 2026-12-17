// Author: Kyle D. Gilsdorf
//---------------------------------------------------------------------------------------
// interrupts.S - Gate 3: interrupts through the general vector and back through RFE
//
// Software interrupts (Cause.IP0/IP1) and the external line (Cause.IP2, the interrupt
// controller's output, from a source the bench's port at 0x1F802104 raises) are each
// held off while SR.IEc or their SR.IM bit is clear, taken once both allow them, and
// cleared by the handler (irq_controller.S checks the controller itself). When an interrupt is taken depends on timing, so the
// checks here accept any EPC inside the window where it was pending; the trace
// comparison replays the RTL's choice into the reference model and checks EPC, Cause.BD
// and everything after it exactly.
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

    // IP0 pending while IEc is clear: nothing happens
    li    $t0, 0x00400100            // BEV, IM0, IEc clear
    mtc0  $t0, $12
    li    $t0, 0x00000100
    mtc0  $t0, $13                   // IP0
    nop
    nop
    nop
    CHECK_LOG EXC_COUNT, 1, 1
    mfc0  $t1, $13
    nop
    CHECK $t1, 0x00000120, 2             // IP0, ExcCode 8 from the SYSCALL

    // Setting IEc lets it in; the handler clears IP0 and returns to EPC
    li    $t0, 0x00400101
    mtc0  $t0, $12
sw0_window:
    nop
    nop
    nop
    nop
sw0_end:
    CHECK_LOG EXC_COUNT, 2, 3
    CHECK_LOG EXC_CAUSE, 0x00000100, 4   // Int, IP0 pending at entry
    CHECK_EPC_IN sw0_window, sw0_end, 5
    CHECK_LOG EXC_SR, 0x00400104, 6      // IEc pushed to IEp
    mfc0  $t1, $12
    nop
    CHECK $t1, 0x00400101, 7             // RFE restored IEc

    // IP1 pending with IEc set but IM1 clear: nothing; then IM1 lets it in
    li    $t0, 0x00000200
    mtc0  $t0, $13
    nop
    nop
    nop
    CHECK_LOG EXC_COUNT, 2, 10
    li    $t0, 0x00400201
    mtc0  $t0, $12
sw1_window:
    nop
    nop
    nop
    nop
sw1_end:
    CHECK_LOG EXC_COUNT, 3, 11
    CHECK_LOG EXC_CAUSE, 0x00000200, 12
    CHECK_EPC_IN sw1_window, sw1_end, 13

    // The external line (IP2), held off by IM2, then let in; the program polls the
    // count in a loop, so the interrupt can land on the load, its delay slot, the
    // branch or the branch's delay slot.
    li    $t0, 0x00400001            // IEc, no IM bits
    mtc0  $t0, $12
    lui   $s0, CTRL_HI
    li    $t0, 1
    sw    $t0, I_MASK_LO($s0)        // the controller passes source 0 (VBLANK)
    sw    $t0, IRQ_PORT_LO($s0)      // raise it
    lui   $t8, 0xA000
    lw    $t1, EXC_COUNT($t8)        // a load after the store: the store reached the bus
    nop
    nop
    nop
    CHECK_LOG EXC_COUNT, 3, 20
    mfc0  $t1, $13
    nop
    andi  $t1, $t1, 0x0400
    CHECK $t1, 0x0400, 21            // IP2 visible in Cause
    li    $t0, 0x00400401            // IM2
    mtc0  $t0, $12
ip2_window:
    lui   $t8, 0xA000
poll:
    lw    $t1, EXC_COUNT($t8)
    nop
    sltiu $t1, $t1, 4
    bne   $t1, $zero, poll
    nop
poll_end:
    lui   $t8, 0xA000
    lw    $t1, EXC_CAUSE($t8)
    nop
    andi  $t2, $t1, 0x7C
    CHECK $t2, 0, 23                 // Int
    andi  $t2, $t1, 0x0400
    CHECK $t2, 0x0400, 24            // IP2 pending at entry
    CHECK_EPC_IN ip2_window, poll_end, 25
    mfc0  $t1, $13
    nop
    andi  $t1, $t1, 0x0400
    CHECK $t1, 0, 26                 // the handler dropped the line

    // A second external interrupt, raised from a loop that keeps branching
    lui   $s0, CTRL_HI
    li    $t0, 1
    sw    $t0, IRQ_PORT_LO($s0)
irq2_window:
    lui   $t8, 0xA000
    li    $t3, 0
spin:
    addiu $t3, $t3, 1
    lw    $t1, EXC_COUNT($t8)
    sltiu $t2, $t3, 200              // give up after 200 turns
    beq   $t2, $zero, fail
    addiu $k1, $zero, 30
    sltiu $t1, $t1, 5
    bne   $t1, $zero, spin
    addiu $t4, $t3, 0                // delay slot
spin_end:
    CHECK_LOG EXC_COUNT, 5, 31
    CHECK_EPC_IN irq2_window, spin_end, 32

    li    $t0, 0x00400000
    mtc0  $t0, $12
    END_TEST
