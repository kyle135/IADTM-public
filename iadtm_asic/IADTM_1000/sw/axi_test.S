# Copyright (c) 2026 It's All Digital to Me
# SPDX-License-Identifier: CERN-OHL-P-2.0
# Author: Kyle D. Gilsdorf
# External SRAM and UART1 test for asic_top, in place of the boot ROM (hvl/asic_top_axi_tb.sv
# checks it, FEAT-046). Core 0 does steps 1 to 6 alone, then all four cores do step 7 at once.
# Results, uncached at DDR2 0x2000:
#   +00 step 1: wrong words after writing 1,024 words
#   +04 step 2: wrong words after a byte store to each lane (the other three bytes must stay)
#   +08 step 3: the same for halfwords, and SWR with SWL across two words
#   +0C, +10 step 4: the SRAM's last word; what a read just past the end gives (0)
#   +14 step 4: SRAM word 0 after a write just past the end
#   +18, +1C step 5: UART1 BAUD after a word store and after a byte store
#   +20 step 5: the byte UART1 received   +24 what a read past UART1's registers gives (0)
#   +28 step 6: wrong values when DDR2, GPIO, SRAM and UART1 accesses follow each other
#   +40 + 4 * core, step 7: wrong bytes. Each core owns one byte of 64 SRAM words.
# UART1 sends "UART1 OK", waits for a byte and sends it back inverted. Then GPIO = 0x600D.
# Build: make axi_test_image.

        .equ  DDR,      0xA0000000
        .equ  PERI,     0xB0000000
        .equ  SRAM,     0xB1000000
        .equ  SRAM_END, 0xB1080000      # 512 KB
        .equ  UART1,    0xB1800000
        .equ  TXDATA,   0x00
        .equ  BAUD,     0x04
        .equ  STATUS,   0x0C            # bit 0: byte received, bit 3: transmitter ready
        .equ  RXDATA,   0x10
        .equ  CTRL,     0xBFFE0000
        .equ  START_PC, 0x80
        .equ  CORE_RUN, 0xC0
        .equ  RATE,     1000000

        .set  noreorder
        .set  noat
        .text
        .globl _start
_start: b     reset
        nop
        .org  0x380                     # any exception
        li    $k0, 0xBAD
        li    $k1, PERI
        sw    $k0, 0($k1)
1:      b     1b
        nop

        .org  0x480
reset:  mfc0  $s7, $15, 1
        andi  $s7, $s7, 0x3ff           # CPUNum
        li    $s0, DDR
        li    $s1, SRAM
        li    $s2, PERI
        li    $s3, UART1
        bnez  $s7, work
        li    $s4, CTRL

        # 1. Words
        li    $t0, 0x13579BDF
        li    $t1, 0x01010101 + 0x4D
        move  $t2, $s1
        addiu $t3, $s1, 0x1000
1:      sw    $t0, 0($t2)
        addiu $t2, $t2, 4
        bne   $t2, $t3, 1b
        addu  $t0, $t0, $t1
        li    $t0, 0x13579BDF
        move  $t2, $s1
        move  $v0, $zero
2:      lw    $t4, 0($t2)
        beq   $t4, $t0, 3f
        addiu $t2, $t2, 4
        addiu $v0, $v0, 1
3:      bne   $t2, $t3, 2b
        addu  $t0, $t0, $t1
        sw    $v0, 0x2000($s0)

        # 2. Bytes: lane $t0 of a word of $s5
        li    $s5, 0xA5C396E1
        move  $v0, $zero
        move  $t0, $zero
4:      addiu $t1, $t0, 0x5A            # the byte
        addu  $t2, $s1, $t0
        sw    $s5, 0x1000($s1)
        sb    $t1, 0x1000($t2)
        lw    $t3, 0x1000($s1)
        lbu   $t4, 0x1000($t2)
        sll   $t5, $t0, 3
        li    $t6, 0xFF
        sllv  $t6, $t6, $t5
        nor   $t6, $t6, $zero
        and   $t6, $t6, $s5
        sllv  $t5, $t1, $t5
        or    $t6, $t6, $t5
        beq   $t3, $t6, 5f
        nop
        addiu $v0, $v0, 1
5:      beq   $t4, $t1, 6f
        nop
        addiu $v0, $v0, 1
6:      addiu $t0, $t0, 1
        sltiu $t1, $t0, 4
        bnez  $t1, 4b
        nop
        sw    $v0, 0x2004($s0)

        # 3. Halfwords, then an unaligned word over bytes 1 to 4 of two words
        move  $v0, $zero
        li    $t1, 0x1234
        sw    $s5, 0x1000($s1)
        sh    $t1, 0x1000($s1)
        lw    $t3, 0x1000($s1)
        li    $t6, 0xA5C31234
        beq   $t3, $t6, 7f
        nop
        addiu $v0, $v0, 1
7:      sw    $s5, 0x1000($s1)
        sh    $t1, 0x1002($s1)
        lw    $t3, 0x1000($s1)
        li    $t6, 0x123496E1
        beq   $t3, $t6, 8f
        nop
        addiu $v0, $v0, 1
8:      sw    $s5, 0x1000($s1)
        sw    $s5, 0x1004($s1)
        li    $t1, 0x44332211
        swr   $t1, 0x1001($s1)
        swl   $t1, 0x1004($s1)
        lw    $t3, 0x1000($s1)
        li    $t6, 0x332211E1
        beq   $t3, $t6, 9f
        nop
        addiu $v0, $v0, 1
9:      lw    $t3, 0x1004($s1)
        li    $t6, 0xA5C39644
        beq   $t3, $t6, 10f
        nop
        addiu $v0, $v0, 1
10:     sw    $v0, 0x2008($s0)

        # 4. The end of the SRAM, and just past it
        li    $t2, SRAM_END
        li    $t1, 0xFEEDC0DE
        sw    $t1, -4($t2)
        sw    $zero, 0($t2)
        lw    $t3, -4($t2)
        sw    $t3, 0x200C($s0)
        lw    $t3, 0($t2)
        sw    $t3, 0x2010($s0)
        lw    $t3, 0($s1)
        sw    $t3, 0x2014($s0)

        # 5. UART1
        li    $t0, 0x00AB4240           # 1,000,000 with byte 2 wrong
        sw    $t0, BAUD($s3)
        lw    $t1, BAUD($s3)
        sw    $t1, 0x2018($s0)
        li    $t0, RATE >> 16
        sb    $t0, (BAUD + 2)($s3)
        lw    $t1, BAUD($s3)
        sw    $t1, 0x201C($s0)
        la    $a1, s_ok
11:     lbu   $a0, 0($a1)
        beqz  $a0, 12f
        addiu $a1, $a1, 1
        bal   putc
        nop
        b     11b
        nop
12:     lw    $t0, STATUS($s3)
        andi  $t0, $t0, 1
        beqz  $t0, 12b
        nop
        lbu   $a0, RXDATA($s3)
        sw    $a0, 0x2020($s0)
        bal   putc
        nor   $a0, $a0, $zero
        lw    $t0, 0x40($s3)
        sw    $t0, 0x2024($s0)

        # 6. The data bus moves between its slaves with no idle clock between accesses
        move  $v0, $zero
        li    $t0, 32
13:     sw    $t0, 0x2100($s0)
        sw    $t0, 0x1100($s1)
        sw    $t0, 0x00($s2)
        sb    $t0, 0x1104($s1)
        lw    $t1, 0x2100($s0)
        lw    $t2, 0x1100($s1)
        lw    $t3, 0x00($s2)
        lbu   $t4, 0x1104($s1)
        lw    $t5, BAUD($s3)
        lw    $t6, 0x2100($s0)
        xor   $t1, $t1, $t0
        xor   $t2, $t2, $t0
        xor   $t3, $t3, $t0
        xor   $t4, $t4, $t0
        xor   $t6, $t6, $t0
        or    $t1, $t1, $t2
        or    $t1, $t1, $t3
        or    $t1, $t1, $t4
        or    $t1, $t1, $t6
        li    $t2, RATE
        xor   $t5, $t5, $t2
        or    $t1, $t1, $t5
        beqz  $t1, 14f
        addiu $t0, $t0, -1
        addiu $v0, $v0, 1
14:     bnez  $t0, 13b
        nop
        sw    $v0, 0x2028($s0)

        # 7. All four cores
        sw    $zero, 0x2030($s0)        # cores ready
        sw    $zero, 0x2034($s0)        # cores done
        la    $t0, work
        sw    $t0, (START_PC + 4)($s4)
        sw    $t0, (START_PC + 8)($s4)
        sw    $t0, (START_PC + 12)($s4)
        li    $t0, 0xF
        sw    $t0, CORE_RUN($s4)

work:   li    $a0, 0x2030
        bal   meet
        nop
        move  $v0, $zero
        addu  $s5, $s1, $s7             # this core's byte of each word
        sll   $s6, $s7, 6
        li    $t0, 8                    # rounds
15:     addiu $t1, $s5, 0x2000
        addiu $t2, $t1, 0x100
        addu  $t3, $s6, $t0             # (64 * core + round + word) & 0xFF
16:     sb    $t3, 0($t1)
        addiu $t1, $t1, 4
        bne   $t1, $t2, 16b
        addiu $t3, $t3, 1
        addiu $t1, $s5, 0x2000
        addu  $t3, $s6, $t0
17:     lbu   $t4, 0($t1)
        andi  $t5, $t3, 0xFF
        beq   $t4, $t5, 18f
        addiu $t1, $t1, 4
        addiu $v0, $v0, 1
18:     bne   $t1, $t2, 17b
        addiu $t3, $t3, 1
        addiu $t0, $t0, -1
        bnez  $t0, 15b
        nop
        sll   $t0, $s7, 2
        addu  $t0, $t0, $s0
        sw    $v0, 0x2040($t0)
        li    $a0, 0x2034
        bal   meet
        nop
        bnez  $s7, 19f
        li    $t0, 0x600D
        sw    $t0, 0($s2)
19:     b     19b
        nop

# meet: wait until all four cores have come to the counter at DDR2 + $a0
meet:   li    $t8, 0x80000000
        addu  $t8, $t8, $a0
1:      ll    $t9, 0($t8)
        addiu $t9, $t9, 1
        sc    $t9, 0($t8)
        beqz  $t9, 1b
        nop
2:      lw    $t9, 0($t8)
        sltiu $t9, $t9, 4
        bnez  $t9, 2b
        nop
        jr    $ra
        nop

putc:   lw    $t8, STATUS($s3)
        andi  $t8, $t8, 8
        beqz  $t8, putc
        nop
        jr    $ra
        sb    $a0, TXDATA($s3)

s_ok:   .asciz "UART1 OK"
        .balign 4
