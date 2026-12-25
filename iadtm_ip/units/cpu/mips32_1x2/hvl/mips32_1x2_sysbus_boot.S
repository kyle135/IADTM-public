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
# The bench's handshake register at 0x1000_0100: the program writes n, the bench acts and
# writes n | 0x8000_0000 back; 0x1FFE_00C0 is the bench's CORE_RUN (bit n lets core n run).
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
6:      b     6b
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
