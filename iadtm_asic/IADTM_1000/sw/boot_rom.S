# Copyright (c) 2026 It's All Digital to Me
# SPDX-License-Identifier: CERN-OHL-P-2.0
# Author: Kyle D. Gilsdorf
# IADTM_1000 boot ROM: 64 KB at physical 0x1FC0_0000, run uncached at 0xBFC0_0000. Little-endian.
#
# Only core 0 leaves reset (CORE_RUN_RESET = 0001). It prints the banner, probes DDR2 (which
# waits for the controller's calibration), starts cores 1-3 once to count them, puts them back in
# reset and stops. UART0 shows:
#   IADTM v0.20 / DDR OK / CORES 4
#
# To start core n (mips32_1x4_irq_ctrl): write its entry address to START_PC[n], then set
# CORE_RUN bit n. The core leaves reset here, reads START_PC and jumps there; it parks if
# START_PC is 0. Memory used: DDR2 0x000-0x00F and 0x100-0x10F.
# Build: make boot_rom (writes boot_rom.hex and hdl/boot_rom_image_pkg.sv).

        .equ  PERI,     0xB0000000      # periph_top
        .equ  UART_DATA, 0x40
        .equ  UART_STAT, 0x44           # bit 0: transmitter idle
        .equ  CTRL,     0xBFFE0000      # mips32_1x4_irq_ctrl
        .equ  START_PC, 0x80
        .equ  CORE_RUN, 0xC0
        .equ  DDR,      0xA0000000      # uncached
        .equ  ALIVE,    0x100           # one word a core
        .equ  ALIVE_ID, 0x43505530      # "CPU0", plus the core number

        .set  noreorder
        .set  noat
        .text
        .globl _start
_start: b     reset
        nop

# Exception vectors with Status.BEV = 1. Nothing here enables interrupts, so any is a fault.
        .org  0x200                     # TLB refill
        b     fault
        nop
        .org  0x300                     # cache error
        b     fault
        nop
        .org  0x380                     # general
        b     fault
        nop
        .org  0x400                     # interrupt, Cause.IV = 1
        b     fault
        nop

        .org  0x480
reset:  mfc0  $s7, $15, 1               # EBase
        andi  $s7, $s7, 0x3ff           # CPUNum
        li    $s1, CTRL
        li    $s0, DDR
        beqz  $s7, core0
        li    $s2, PERI

        # A released core
        sll   $t0, $s7, 2
        addu  $t0, $t0, $s1
        lw    $t0, START_PC($t0)
        beqz  $t0, park
        nop
        jr    $t0
        nop
park:   wait
        b     park
        nop

core0:  la    $a1, s_banner
        bal   puts
        nop
        li    $t0, 0x5A5A5A5A
        sw    $t0, 0($s0)
        lw    $t1, 0($s0)
        bne   $t0, $t1, ddr_fail
        not   $t0, $t0
        sw    $t0, 0($s0)
        lw    $t1, 0($s0)
        bne   $t0, $t1, ddr_fail
        nop
        la    $a1, s_ddr_ok
        bal   puts
        nop

        # Start cores 1-3 at `alive` and count the ones that answer
        la    $t1, alive
        li    $t0, 3
1:      sll   $t2, $t0, 2
        addu  $t3, $t2, $s0
        sw    $zero, ALIVE($t3)
        addu  $t3, $t2, $s1
        sw    $t1, START_PC($t3)
        addiu $t0, $t0, -1
        bnez  $t0, 1b
        nop
        li    $t0, 0xF
        sw    $t0, CORE_RUN($s1)
        li    $s4, 20000                # polls before a core counts as missing
2:      li    $s3, 1                    # core 0
        li    $t0, 3
3:      sll   $t2, $t0, 2
        addu  $t3, $t2, $s0
        lw    $t3, ALIVE($t3)
        li    $t4, ALIVE_ID
        addu  $t4, $t4, $t0
        bne   $t3, $t4, 4f
        nop
        addiu $s3, $s3, 1
4:      addiu $t0, $t0, -1
        bnez  $t0, 3b
        nop
        li    $t0, 4
        beq   $s3, $t0, 5f
        addiu $s4, $s4, -1
        bnez  $s4, 2b
        nop
5:      li    $t0, 1                    # cores 1-3 back in reset, START_PC back to 0
        sw    $t0, CORE_RUN($s1)
        sw    $zero, (START_PC + 4)($s1)
        sw    $zero, (START_PC + 8)($s1)
        sw    $zero, (START_PC + 12)($s1)
        la    $a1, s_cores
        bal   puts
        nop
        bal   putc
        addiu $a0, $s3, 0x30
        la    $a1, s_crlf
6:      bal   puts
        nop
stop:   b     stop
        nop

ddr_fail:
        la    $a1, s_ddr_fail
        b     6b
        nop

fault:  mfc0  $s7, $15, 1
        andi  $s7, $s7, 0x3ff
        bnez  $s7, stop
        li    $s2, PERI
        la    $a1, s_fault
        b     6b
        nop

alive:  li    $t1, ALIVE_ID
        addu  $t1, $t1, $s7
        sll   $t0, $s7, 2
        addu  $t0, $t0, $s0
        sw    $t1, ALIVE($t0)
        b     park
        nop

# puts: string at $a1. putc: character in $a0. $s2 = PERI; both use $t8 and $t9.
puts:   move  $t9, $ra
1:      lbu   $a0, 0($a1)
        beqz  $a0, 2f
        addiu $a1, $a1, 1
        bal   putc
        nop
        b     1b
        nop
2:      jr    $t9
        nop
putc:   lw    $t8, UART_STAT($s2)
        andi  $t8, $t8, 1
        beqz  $t8, putc
        nop
        jr    $ra
        sw    $a0, UART_DATA($s2)

s_banner:   .asciz "IADTM v0.20\r\n"
s_ddr_ok:   .asciz "DDR OK\r\n"
s_ddr_fail: .asciz "DDR FAIL\r\n"
s_cores:    .asciz "CORES "
s_fault:    .asciz "FAULT\r\n"
s_crlf:     .asciz "\r\n"
        .balign 4
