# Author: Kyle D. Gilsdorf
# mips32_1x2_sysbus_tb program (SYSTEM_BUS = 1, DCACHE_WRITE_THROUGH = 1). It runs from the
# bench's boot ROM at 0xBFC0_0000 (kseg1, uncached). Results are stored through kseg1 to the
# bench's registers at physical 0x1000_0000 (one word each, in order); the bench checks them
# and checks memory itself behind the caches.
#   R0  64 words written through kseg0 (cached), checked by the bench in memory at once
#   R1  mismatches reading them back through kseg0
#   R2  a word the bench changed behind the D-cache, read after CACHE D-invalidate
#   R3  a routine in RAM called through kseg0, before the bench rewrites it
#   R4  the same routine after the rewrite and CACHE I-invalidate
#   R5  LL/SC counter after both cores added 200 each (core 1 is let run by core 0)
#   R6  core 1's CPUNum
# With the interrupt controller (IRQ_CTRL = 1; the bench's word 0x1000_0108 is then 1), both
# cores take interrupts (handler at the BEV = 1 vector, 0xBFC0_0380) and:
#   R7  IPIs core 1 took (OR of IPI_PENDING): core 0 sent 0x05
#   R8  IPIs core 0 took: core 1 sent 0x80 once it had its own
#   R9  hw_irq lines core 1 took (OR of IRQ_STATUS): the bench raises line 2
#   R10 times core 0 took a hw_irq line (its IRQ_MASK leaves line 2 out)
#   R11 IPI_PENDING of both cores ORed, at the end
#   R12 core 0's IRQ_MASK read back (0x3B written)
#   R13 CORE_RUN read back
#   R14 times core 1 took a hw_irq line
#   R15 1 when the program is done (the bench waits for it)
#   R16 Cause.IP bits core 0 saw on entry, ORed (line 2 must never reach it: IP6 alone)
#   R17 the same for core 1 (IP4 and IP6)
# The bench's handshake register at 0x1000_0100: the program writes n, the bench acts and
# writes n | 0x8000_0000 back; 0x1FFE_00C0 is CORE_RUN (bit n lets core n run): the bench's
# register, or the interrupt controller's. Handshake 4 raises hw_irq[2]; a write to
# 0x1000_010C drops it. Records per core at kseg0 0x8000_5000 + 0x100 n: +0 IPIs, +4 lines,
# +8 line count, +0xC Cause.IP bits seen, +0x40 the handler's saved registers.
# Build: make sysbus_boot (GNU as, mips*-linux-gnu-, -EL -march=mips32); the object is not linked
        .set noreorder
        .set noat
        .text
reset:
        lui   $s7, 0xb000           # results, kseg1 0xB000_0000
        lui   $s0, 0x8000           # RAM, kseg0
        mfc0  $t0, $15, 1           # EBase
        andi  $t0, $t0, 0x3ff       # CPUNum
        bnez  $t0, core1
        nop

        # R0, R1: 64 words through kseg0 at 0x1000, then read back through kseg0
        lui   $t0, 0xc0de
        addiu $t1, $s0, 0x1000
        li    $t2, 64
1:      sw    $t0, 0($t1)
        addiu $t0, $t0, 0x11
        addiu $t2, $t2, -1
        bnez  $t2, 1b
        addiu $t1, $t1, 4
        li    $a0, 1
        bal   handshake             # the bench checks memory now
        nop
        sw    $v0, 0($s7)           # R0: the bench's mismatch count
        lui   $t0, 0xc0de
        addiu $t1, $s0, 0x1000
        li    $t2, 64
        move  $v1, $zero
2:      lw    $t3, 0($t1)
        beq   $t3, $t0, 3f
        addiu $t0, $t0, 0x11
        addiu $v1, $v1, 1
3:      addiu $t2, $t2, -1
        bnez  $t2, 2b
        addiu $t1, $t1, 4
        sw    $v1, 4($s7)           # R1

        # R2: read 0x2000 (cached), the bench changes memory, CACHE D-invalidate, read again
        lw    $t0, 0x2000($s0)
        li    $a0, 2
        bal   handshake             # the bench writes 0x600D_DA7A at 0x2000
        nop
        cache 0x01, 0($zero)
        lw    $t0, 0x2000($s0)
        sw    $t0, 8($s7)           # R2

        # R3, R4: the routine at 0x3000 returns a constant the bench then rewrites
        lui   $t9, 0x8000
        ori   $t9, $t9, 0x3000
        jalr  $t9
        nop
        sw    $v0, 12($s7)          # R3
        li    $a0, 3
        bal   handshake             # the bench rewrites the routine to return 0x0000_BEEF
        nop
        cache 0x00, 0($zero)
        jalr  $t9
        nop
        sw    $v0, 16($s7)          # R4

        # R5: core 1 runs; both add 200 to the counter at 0x4000 with LL/SC
        lui   $t0, 0xbffe
        li    $t1, 3
        sw    $t1, 0xc0($t0)        # CORE_RUN = 3
        bal   add200
        nop
        addiu $t1, $s0, 0x4004      # wait for core 1's done flag (cached: write-through, shared)
4:      lw    $t2, 0($t1)
        beqz  $t2, 4b
        nop
        lw    $t2, 0x4000($s0)
        sw    $t2, 20($s7)          # R5
        lw    $t2, 0x4008($s0)
        sw    $t2, 24($s7)          # R6
        lw    $t0, 0x108($s7)       # the interrupt controller is there?
        beqz  $t0, 9f
        nop

        # R7-R14: interrupts through the controller (its window: kseg1 0xBFFE_0000)
        addiu $t1, $s0, 0x400c      # wait until core 1 takes interrupts
10:     lw    $t2, 0($t1)
        beqz  $t2, 10b
        nop
        lui   $s6, 0xbffe
        li    $t0, 0x3b
        sw    $t0, 0($s6)           # core 0's IRQ_MASK: every line but 2
        bal   irq_on
        nop
        li    $a0, 4
        bal   handshake             # the bench raises hw_irq[2]
        nop
        addiu $t1, $s0, 0x5104      # wait until core 1 has taken it
11:     lw    $t2, 0($t1)
        beqz  $t2, 11b
        nop
        li    $t0, 0x05
        sw    $t0, 0x1c($s6)        # IPI_SET of core 1: messages 0 and 2
        addiu $t1, $s0, 0x5000      # wait for core 1's answer
12:     lw    $t2, 0($t1)
        beqz  $t2, 12b
        nop
        lw    $t2, 0x5100($s0)
        sw    $t2, 28($s7)          # R7
        lw    $t2, 0x5000($s0)
        sw    $t2, 32($s7)          # R8
        lw    $t2, 0x5104($s0)
        sw    $t2, 36($s7)          # R9
        lw    $t2, 0x5008($s0)
        sw    $t2, 40($s7)          # R10
        lw    $t2, 0x08($s6)
        lw    $t3, 0x18($s6)
        or    $t2, $t2, $t3
        sw    $t2, 44($s7)          # R11
        lw    $t2, 0x00($s6)
        sw    $t2, 48($s7)          # R12
        lw    $t2, 0xc0($s6)
        sw    $t2, 52($s7)          # R13
        lw    $t2, 0x5108($s0)
        sw    $t2, 56($s7)          # R14
        lw    $t2, 0x500c($s0)
        sw    $t2, 64($s7)          # R16
        lw    $t2, 0x510c($s0)
        sw    $t2, 68($s7)          # R17
9:      li    $t0, 1
        sw    $t0, 60($s7)          # R15: done
5:      b     5b
        nop

core1:
        bal   add200
        nop
        mfc0  $t0, $15, 1
        andi  $t0, $t0, 0x3ff
        sw    $t0, 0x4008($s0)      # CPUNum
        li    $t0, 1
        sw    $t0, 0x4004($s0)      # done
        lw    $t0, 0x108($s7)       # the interrupt controller is there?
        beqz  $t0, 6f
        nop
        bal   irq_on
        nop
        li    $t0, 1
        sw    $t0, 0x400c($s0)      # core 1 takes interrupts
        addiu $t1, $s0, 0x5100      # wait for core 0's IPI
13:     lw    $t2, 0($t1)
        beqz  $t2, 13b
        nop
        lui   $t0, 0xbffe
        li    $t2, 0x80
        sw    $t2, 0x0c($t0)        # IPI_SET of core 0: message 7
6:      b     6b
        nop

        # Interrupts on: no timer (Compare = all ones), Status = BEV, IM4 (line 2), IM6 (line 4, the IPIs), IE
irq_on: li    $t0, -1
        mtc0  $t0, $11
        nop
        lui   $t0, 0x0040
        ori   $t0, $t0, 0x5001
        mtc0  $t0, $12
        nop
        jr    $ra
        nop

        # 200 LL/SC increments of the word at 0x4000 (kseg0)
add200: li    $t3, 200
        addiu $t4, $s0, 0x4000
7:      ll    $t5, 0($t4)
        addiu $t5, $t5, 1
        sc    $t5, 0($t4)
        beqz  $t5, 7b
        nop
        addiu $t3, $t3, -1
        bnez  $t3, 7b
        nop
        jr    $ra
        nop

        # Write a0 to the handshake register, wait for a0 | 0x8000_0000; v0 = the bench's word 0x104
handshake:
        sw    $a0, 0x100($s7)
        lui   $t8, 0x8000
        or    $t8, $t8, $a0
8:      lw    $t7, 0x100($s7)
        bne   $t7, $t8, 8b
        nop
        jr    $ra
        lw    $v0, 0x104($s7)

        .org 0x380                  # General exception vector, BEV = 1 (both cores)
handler:
        mfc0  $k0, $15, 1           # EBase
        nop
        andi  $k0, $k0, 0x3ff       # CPUNum
        sll   $k0, $k0, 8
        lui   $k1, 0x8000
        addu  $k1, $k1, $k0
        addiu $k1, $k1, 0x5000      # this core's records
        sw    $t0, 0x40($k1)
        sw    $t1, 0x44($k1)
        sw    $t2, 0x48($k1)
        mfc0  $t0, $13              # Cause: the lines that brought the core here
        nop
        andi  $t0, $t0, 0xfc00
        lw    $t2, 0xc($k1)
        or    $t2, $t2, $t0
        sw    $t2, 0xc($k1)
        srl   $t0, $k0, 4           # CPUNum * 0x10: this core's register bank
        lui   $t1, 0xbffe
        addu  $t1, $t1, $t0
        lw    $t2, 8($t1)           # IPI_PENDING
        beqz  $t2, 14f
        nop
        sw    $t2, 8($t1)           # clear what was seen (write 1 to clear)
        lw    $t0, 0($k1)
        or    $t0, $t0, $t2
        sw    $t0, 0($k1)
14:     lw    $t2, 4($t1)           # IRQ_STATUS: hw_irq lines after IRQ_MASK
        beqz  $t2, 15f
        nop
        lw    $t0, 4($k1)
        or    $t0, $t0, $t2
        sw    $t0, 4($k1)
        lw    $t0, 8($k1)
        addiu $t0, $t0, 1
        sw    $t0, 8($k1)
        lui   $t1, 0xb000
        sw    $t0, 0x10c($t1)       # the bench drops the line
        lw    $t0, 0x10c($t1)       # and has done so once this load returns
15:     lw    $t0, 0x40($k1)
        lw    $t1, 0x44($k1)
        lw    $t2, 0x48($k1)
        eret
        nop
