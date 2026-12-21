# Copyright (c) 2026 It's All Digital to Me
# SPDX-License-Identifier: CERN-OHL-P-2.0
# Author: Kyle D. Gilsdorf
# Four-core test for asic_top, in place of the boot ROM (hvl/asic_top_cores_tb.sv checks it).
#
# Core 0 copies `work` to DDR2, routes the peripheral interrupts to core 2 only and starts the
# others. All four run `work` at once: cores 0-2 from DDR2 through their I-caches (kseg0), core 3
# from the ROM. `work` is position independent. Results, at DDR2 0x2000 + 0x20 * core:
#   +00 CPUNum   +04 mismatches in the core's own 4 KB   +08 wrong bytes in the shared word
#   +0C IPI senders seen (one bit each)   +10 timer interrupts   +14 0xD0D0 + core at the end
# Shared: 0x3000 LL/SC counter, 0x3010 one byte a core, 0x3020 and 0x3024 barriers,
# 0x3030 UART lock, 0x3040 core 3's heartbeat, 0x3044 hold and release rounds passed,
# 0x3048 core 2 is done with the timer.
# Core 0 then holds core 3 in reset at arbitrary moments and starts it again, 24 times, and
# writes 0x600D to the GPIO outputs.
# Build: make cores_test_image.

        .equ  PERI,     0xB0000000
        .equ  CTRL,     0xBFFE0000
        .equ  START_PC, 0x80
        .equ  CORE_RUN, 0xC0
        .equ  WORK,     0x4000
        .equ  LOOPS,    64
        .equ  TICKS,    8
        .equ  PERIOD,   2000

        .set  noreorder
        .set  noat
        .text
        .globl _start
_start: b     reset
        nop

        .org  0x380                     # general exception, Status.BEV = 1; uses $k0, $k1
        mfc0  $k0, $13                  # Cause
        andi  $k1, $k0, 0x7c
        bnez  $k1, bad                  # not an interrupt
        andi  $k1, $k0, 0x4000          # IP6: hw_irq[4], the IPI
        beqz  $k1, 1f
        sll   $k1, $s7, 4
        addu  $k1, $k1, $s1
        lw    $k0, 8($k1)               # IPI_PENDING
        or    $s5, $s5, $k0
        sw    $k0, 8($k1)               # clear, and read back so that it has happened
        lw    $k0, 8($k1)
        b     2f
        nop
1:      andi  $k1, $k0, 0x0400          # IP2: hw_irq[0], timer 0
        beqz  $k1, 2f
        nop
        addiu $s6, $s6, 1
        li    $k0, TICKS
        bne   $s6, $k0, tick            # the last one stops the timer
        nop
        sw    $zero, 0x88($s2)
tick:   li    $k0, 1
        sw    $k0, 0x8C($s2)            # TIMER_STAT: clear, and read back
        lw    $k0, 0x8C($s2)
2:      eret
        nop
bad:    li    $k0, 0xBAD
        li    $k1, PERI
        sw    $k0, 0($k1)
3:      b     3b
        nop

        .org  0x480
reset:  mfc0  $s7, $15, 1
        andi  $s7, $s7, 0x3ff           # CPUNum
        li    $s0, 0x80000000           # DDR2, cached
        li    $s1, CTRL
        li    $s2, PERI
        move  $s5, $zero
        beqz  $s7, core0
        move  $s6, $zero
        sll   $t0, $s7, 2
        addu  $t0, $t0, $s1
        lw    $t0, START_PC($t0)
        jr    $t0
        nop

core0:  la    $t0, work
        la    $t1, work_end
        li    $t2, 0xA0000000 + WORK
1:      lw    $t3, 0($t0)
        sw    $t3, 0($t2)
        addiu $t0, $t0, 4
        bne   $t0, $t1, 1b
        addiu $t2, $t2, 4
        li    $t0, 0xA0003000           # clear the shared words
        li    $t1, 0xA0003050
2:      sw    $zero, 0($t0)
        addiu $t0, $t0, 4
        bne   $t0, $t1, 2b
        nop
        sw    $zero, 0x00($s1)          # IRQ_MASK of cores 0, 1 and 3
        sw    $zero, 0x10($s1)
        sw    $zero, 0x30($s1)
        li    $t0, 0x80000000 + WORK
        sw    $t0, (START_PC + 4)($s1)
        sw    $t0, (START_PC + 8)($s1)
        la    $t1, work
        sw    $t1, (START_PC + 12)($s1)
        li    $t1, 0xF
        sw    $t1, CORE_RUN($s1)
        jalr  $t0
        nop

        # Hold and release core 3 while it runs from cached memory
        li    $t0, 0xA0002074           # until core 3 is done
        li    $t1, 0xD0D3
3:      lw    $t2, 0($t0)
        bne   $t2, $t1, 3b
        nop
        li    $s3, 24
4:      li    $t0, 7
        sw    $t0, CORE_RUN($s1)
        lw    $t0, CORE_RUN($s1)
        sw    $zero, 0x3040($s0)
        li    $t0, 0x80000000 + WORK + (beat - work)
        sw    $t0, (START_PC + 12)($s1)
        li    $t0, 0xF
        sw    $t0, CORE_RUN($s1)
        li    $t1, 20000
5:      lw    $t0, 0x3040($s0)          # its heartbeat must pass 3
        sltiu $t0, $t0, 4
        beqz  $t0, 6f
        addiu $t1, $t1, -1
        bnez  $t1, 5b
        nop
        b     8f
        nop
6:      sll   $t0, $s3, 1               # a different moment each round
        addu  $t0, $t0, $s3
7:      bnez  $t0, 7b
        addiu $t0, $t0, -1
        lw    $t0, 0x3044($s0)
        addiu $t0, $t0, 1
        sw    $t0, 0x3044($s0)
        addiu $s3, $s3, -1
        bnez  $s3, 4b
        nop
8:      li    $t0, 0x600D
        sw    $t0, 0($s2)
9:      b     9b
        nop

# ------------------------------------------------------------------------------------------
work:   sll   $s4, $s7, 5
        addu  $s4, $s4, $s0
        sw    $s7, 0x2000($s4)
        li    $t0, 0x00404401           # BEV, IM6 (IPI), IM2 (timer 0), IE
        mtc0  $t0, $12
        ehb

        # Own 4 KB: two passes of write, then read
        li    $s3, 2
        move  $v1, $zero
        sll   $t4, $s7, 12
        lui   $t5, 1
        addu  $t4, $t4, $t5
        addu  $t4, $t4, $s0             # 0x8001_0000 + core * 4 KB
        sll   $t6, $s7, 24
        ori   $t6, $t6, 0x1357
1:      move  $t1, $t4
        addiu $t2, $t4, 0x1000
        move  $t0, $t6
2:      sw    $t0, 0($t1)
        addiu $t1, $t1, 4
        bne   $t1, $t2, 2b
        addiu $t0, $t0, 0x4D
        move  $t1, $t4
        move  $t0, $t6
3:      lw    $t3, 0($t1)
        beq   $t3, $t0, 4f
        addiu $t1, $t1, 4
        addiu $v1, $v1, 1
4:      bne   $t1, $t2, 3b
        addiu $t0, $t0, 0x4D
        addiu $s3, $s3, -1
        bnez  $s3, 1b
        addiu $t6, $t6, 0x1111
        sw    $v1, 0x2004($s4)

        # LL/SC counter and one byte each of a shared word, together
        li    $s3, LOOPS
        move  $v1, $zero
        addu  $t4, $s0, $s7             # byte lane of this core
5:      ll    $t0, 0x3000($s0)
        addiu $t0, $t0, 1
        sc    $t0, 0x3000($s0)
        beqz  $t0, 5b
        nop
        sb    $s3, 0x3010($t4)
        lbu   $t1, 0x3010($t4)
        beq   $t1, $s3, 6f
        nop
        addiu $v1, $v1, 1
6:      addiu $s3, $s3, -1
        bnez  $s3, 5b
        nop
        sw    $v1, 0x2008($s4)
        addiu $t0, $s7, 0xA0            # last value: 0xA0 + core
        sb    $t0, 0x3010($t4)

7:      ll    $t0, 0x3020($s0)          # barrier: every core can take interrupts
        addiu $t0, $t0, 1
        sc    $t0, 0x3020($s0)
        beqz  $t0, 7b
        nop
8:      lw    $t0, 0x3020($s0)
        sltiu $t0, $t0, 4
        bnez  $t0, 8b
        nop

        # An IPI to each other core, bit = sender; the same moment on all four
        li    $t0, 1
        sllv  $t0, $t0, $s7
        li    $t1, 4
        move  $t2, $s1
9:      addiu $t1, $t1, -1
        sltu  $t3, $t1, $s7             # skip this core
        sltu  $t5, $s7, $t1
        or    $t3, $t3, $t5
        beqz  $t3, 10f
        sll   $t3, $t1, 4
        addu  $t3, $t3, $t2
        sw    $t0, 0xC($t3)             # IPI_SET
10:     bnez  $t1, 9b
        nop
        xori  $t1, $t0, 0xF             # wait for the other three
        li    $t2, 20000
11:     beq   $s5, $t1, 12f
        addiu $t2, $t2, -1
        bnez  $t2, 11b
        nop
12:     sw    $s5, 0x200C($s4)

        # Timer 0 runs freely and reloads; core 2 takes TICKS interrupts from it, the others none
        bnez  $s7, 13f
        li    $t0, PERIOD - 1
        sw    $zero, 0x80($s2)
        sw    $t0, 0x84($s2)
        li    $t0, 7                    # enable, irq_enable, auto_reload
        sw    $t0, 0x88($s2)
13:     li    $t0, 2
        bne   $s7, $t0, 14f
        nop
        li    $t1, 100000               # core 2 gives up after this many looks
        li    $t2, TICKS
23:     beq   $s6, $t2, 24f
        addiu $t1, $t1, -1
        bnez  $t1, 23b
        nop
24:     li    $t0, 1
        sw    $t0, 0x3048($s0)
14:     lw    $t0, 0x3048($s0)
        beqz  $t0, 14b
        nop
        sw    $s6, 0x2010($s4)

        # "<n>" on UART0 under a lock
15:     ll    $t0, 0x3030($s0)
        bnez  $t0, 15b
        nop
        li    $t0, 1
        sc    $t0, 0x3030($s0)
        beqz  $t0, 15b
        nop
        sync
        li    $s3, 0x3E003C             # '<' and '>', the digit between
        addiu $t0, $s7, 0x30
        sll   $t0, $t0, 8
        or    $s3, $s3, $t0
16:     lw    $t0, 0x44($s2)
        andi  $t0, $t0, 1
        beqz  $t0, 16b
        nop
        andi  $t0, $s3, 0xff
        sw    $t0, 0x40($s2)
        srl   $s3, $s3, 8
        bnez  $s3, 16b
        nop
        sync
        sw    $zero, 0x3030($s0)

        li    $t0, 0xD0D0
        addu  $t0, $t0, $s7
        sw    $t0, 0x2014($s4)
17:     ll    $t0, 0x3024($s0)          # every core is done
        addiu $t0, $t0, 1
        sc    $t0, 0x3024($s0)
        beqz  $t0, 17b
        nop
18:     lw    $t0, 0x3024($s0)
        sltiu $t0, $t0, 4
        bnez  $t0, 18b
        nop
        mtc0  $zero, $12                # interrupts off
        ehb
        beqz  $s7, 20f
        nop
19:     b     19b
        nop
20:     jr    $ra
        nop

beat:   move  $t0, $zero                # core 3, restarted
        addu  $t4, $s0, $zero
21:     addiu $t0, $t0, 1
        sw    $t0, 0x3040($s0)
        lw    $t1, 0x5000($t4)          # keeps line fills going
        addiu $t4, $t4, 16
        andi  $t4, $t4, 0x7ff
        b     21b
        addu  $t4, $t4, $s0
work_end:
        nop
