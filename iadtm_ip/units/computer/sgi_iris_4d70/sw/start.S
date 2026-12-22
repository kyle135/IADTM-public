/* Author: Kyle D. Gilsdorf
 * board_test.c's reset vector and exception handler. The code runs cached, from kseg0; the
 * stack is uncached. An exception is counted at 0xA000_0300 and the program goes on after the
 * instruction, so nothing that can fault may stand in a branch delay slot
 * (-fno-delayed-branch). An interrupt is counted at 0xA000_0310, with Cause and the EPC, and
 * the program goes on at the EPC with every interrupt masked. */
        .set noreorder
        .set noat
        .section .text.start,"ax"
        .globl _start
_start: lui     $26,0x2040              /* CU1, BEV; interrupts off */
        mtc0    $26,$12
        nop
        lui     $29,0xA002              /* stack below 0x20000 */
        addiu   $29,$29,-32
        lui     $26,%hi(board_test)
        addiu   $26,$26,%lo(board_test)
        lui     $27,0xDFFF              /* kseg1 -> kseg0 */
        ori     $27,$27,0xFFFF
        and     $26,$26,$27
        jr      $26
        nop
        .org    0x100                   /* TLB refill (kuseg) */
        lui     $26,0xA000
        lw      $27,0x320($26)
        nop
        addiu   $27,$27,1
        b       general
        sw      $27,0x320($26)
        .org    0x180                   /* everything else */
general:
        lui     $26,0xA000
        mfc0    $27,$13
        nop
        andi    $27,$27,0x7C
        beqz    $27,interrupt
        nop
        lw      $27,0x300($26)
        nop
        addiu   $27,$27,1
        sw      $27,0x300($26)
        mfc0    $27,$13
        nop
        sw      $27,0x304($26)
        mfc0    $27,$8
        nop
        sw      $27,0x30C($26)
        mfc0    $27,$14
        nop
        sw      $27,0x308($26)
        addiu   $27,$27,4
        jr      $27
        rfe
interrupt:
        lw      $27,0x310($26)
        nop
        addiu   $27,$27,1
        sw      $27,0x310($26)
        mfc0    $27,$13
        nop
        sw      $27,0x314($26)
        mfc0    $27,$12
        nop
        srl     $27,$27,16              /* clear the interrupt masks, SR 15-8 */
        sll     $27,$27,16
        sw      $27,0x31C($26)
        mfc0    $27,$12
        nop
        andi    $27,$27,0x00FF
        lw      $26,0x31C($26)
        nop
        or      $27,$27,$26
        mtc0    $27,$12
        nop
        lui     $26,0xA000
        mfc0    $27,$14
        nop
        sw      $27,0x318($26)
        jr      $27
        rfe
