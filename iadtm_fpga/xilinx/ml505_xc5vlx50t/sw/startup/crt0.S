/* Author: Kyle D. Gilsdorf */
/*
 * ML505 reset entry, linked at the reset vector 0xBFC0_0000 (kseg1).
 *
 * Sets up the stack, copies .data from the ROM to SRAM, zeroes .bss and calls main.
 * The BEV exception vectors sit at fixed offsets from the reset vector, so they are
 * reserved here: an exception records which vector it took (0x200 or 0x380),
 * BadVAddr, Cause and EPC in mailbox 2 words 12-15 (APB slot 6, also on JTAG
 * USER1), then stops the core at its vector.
 */

/* Mailbox 2 is at kseg1 0xB000_0180; words 12-15 are at +0x30. */
.macro record_exception vec
    lui   $k0, 0xB000
    li    $k1, \vec
    sw    $k1, 0x1B0($k0)
    mfc0  $k1, $8               /* BadVAddr */
    nop
    sw    $k1, 0x1B4($k0)
    mfc0  $k1, $13              /* Cause    */
    nop
    sw    $k1, 0x1B8($k0)
    mfc0  $k1, $14              /* EPC      */
    nop
    sw    $k1, 0x1BC($k0)
.endm
.set noreorder
.set noat

.section .text.boot, "ax"
.globl _start
_start:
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

.globl park
park:
    b     park
    nop

.org 0x200                      /* TLB refill (Status.BEV = 1)                 */
.globl exc_tlb_refill
exc_tlb_refill:
    record_exception 0x200
1:
    b     1b
    nop

.org 0x380                      /* general exception                           */
.globl exc_general
exc_general:
    record_exception 0x380
1:
    b     1b
    nop
