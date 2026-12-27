/* Author: Kyle D. Gilsdorf
 * Copyright (c) 2026 It's All Digital to Me
 * SPDX-License-Identifier: CERN-OHL-P-2.0
 *
 * Start of the CD block's firmware, at mips32_1's reset vector: clear .bss, set the stack.
 * Nothing should raise an exception; one stops here and shows in o_status.
 */
    .set noreorder
    .section .text.start, "ax"
    .globl _start
_start:
    la      $sp, _stack
    la      $gp, _gp                    # newlib's small data, in the tests
    la      $t0, _bss
    la      $t1, _ebss
1:  sw      $zero, 0($t0)
    addiu   $t0, $t0, 4
    sltu    $t2, $t0, $t1
    bnez    $t2, 1b
     nop
    jal     main
     nop
    b       .
     nop
    .org    0x380                       /* Status.BEV = 1: the general vector */
    mfc0    $t0, $13                    /* Cause */
    mfc0    $t1, $14                    /* EPC */
    lui     $t2, 0xBF80
    lui     $t3, 0xEE00
    andi    $t0, $t0, 0x7C
    sll     $t0, $t0, 14
    or      $t3, $t3, $t0
    andi    $t1, $t1, 0xFFFF
    or      $t3, $t3, $t1               /* EE, 4 x ExcCode, EPC's low half */
    sw      $t3, 0x18($t2)
    b       .
     nop
