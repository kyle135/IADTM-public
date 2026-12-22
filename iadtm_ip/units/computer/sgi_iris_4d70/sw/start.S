/* Author: Kyle D. Gilsdorf
 * board_test.c's reset vector and exception handler. The code runs cached, from kseg0; the
 * stack is uncached. The handler counts the exception and goes on after the instruction, so
 * nothing that can fault may stand in a branch delay slot (-fno-delayed-branch). */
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
        .org    0x180
        lui     $26,0xA000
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
