/* Author: Kyle D. Gilsdorf */
/*
 * A-E4GX boot ROM reset entry (copied from the ML505), linked at the reset vector 0xBFC0_0000 (kseg1).
 *
 * Sets up the stack, copies .data from the ROM to the program RAM, zeroes .bss and calls main.
 * The BEV exception vectors sit at fixed offsets from the reset vector, so they are
 * reserved here: an exception stops the core at its vector, and the firmware's
 * mailbox shows how far it got.
 */
.set noreorder
.set noat

.section .text.boot, "ax"
.globl _start
_start:
    mfc0  $t0, $15, 1           /* EBase.CPUNum: core 1 has its own stack and  */
    andi  $t0, $t0, 0x3FF       /* never touches .data or .bss                 */
    bnez  $t0, core1
    nop
    la    $sp, _stack_top

    la    $t0, _data_load       /* copy .data from the ROM to SRAM             */
    la    $t1, _data_start
    la    $t2, _data_end
1:
    beq   $t1, $t2, 2f
    nop
    lw    $t3, 0($t0)
    addiu $t0, $t0, 4
    sw    $t3, 0($t1)
    b     1b
    addiu $t1, $t1, 4
2:
    la    $t0, _bss_start       /* zero .bss                                   */
    la    $t1, _bss_end
3:
    beq   $t0, $t1, 4f
    nop
    sw    $zero, 0($t0)
    b     3b
    addiu $t0, $t0, 4
4:
    jal   main
    nop

core1:
    la    $sp, _stack1_top
    jal   core1_main
    nop

.globl park
park:
    b     park
    nop

.org 0x200                      /* TLB refill (Status.BEV = 1)                 */
.globl exc_tlb_refill
exc_tlb_refill:
    b     exc_tlb_refill
    nop

.org 0x380                      /* general exception                           */
.globl exc_general
exc_general:
    b     exc_general
    nop
