# Author: Kyle D. Gilsdorf
# mips32_1x2_ddr_tb boot image (BUG-094): core 0 uses DDR through kseg0 and kseg1 from the boot
# ROM (kseg1 0xBFC00000), then calls a routine it copied there. Results go to the peripheral port,
# one word each from physical 0x1000_0000; the bench checks them.
# Core 1 meanwhile writes and reads its own 256 bytes at 0x20000 eight times, against core 0 for
# the shared caches, and reports its mismatches at 0x1000_0100.
# The D-cache keeps 4 lines of 16 bytes whichever segment is used, so reading 64 or more bytes
# elsewhere writes a line back to memory. Calls are PC-relative (bal): the object is not linked.
# Build: llvm-mc -triple=mipsel -mcpu=mips32 -filetype=obj; llvm-objcopy -O binary -j .text
        .set noreorder
        .set noat
        .text
reset:
        lui   $s7, 0xb000           # results, kseg1
        lui   $s0, 0x8000           # DDR, kseg0
        lui   $s1, 0xa000           # DDR, kseg1
        mfc0  $t0, $15, 1           # EBase
        andi  $t0, $t0, 0x3ff       # CPUNum
        bnez  $t0, core1
        nop

        # Result 0: 64 words written through kseg0, mismatches read through kseg1
        lui   $t0, 0xc0de
        move  $t1, $s0
        li    $t2, 64
1:      sw    $t0, 0($t1)
        addiu $t0, $t0, 0x11
        addiu $t2, $t2, -1
        bnez  $t2, 1b
        addiu $t1, $t1, 4
        lui   $t0, 0xc0de
        move  $t1, $s1
        li    $t2, 64
        move  $v1, $zero
2:      lw    $t3, 0($t1)
        beq   $t3, $t0, 3f
        addiu $t0, $t0, 0x11
        addiu $v1, $v1, 1
3:      addiu $t2, $t2, -1
        bnez  $t2, 2b
        addiu $t1, $t1, 4
        sw    $v1, 0($s7)

        # Result 1: byte and halfword stores through kseg1, read through kseg0
        lui   $t0, 0x1122
        ori   $t0, $t0, 0x3344
        sw    $t0, 0x200($s1)
        li    $t1, 0xaa
        sb    $t1, 0x201($s1)
        li    $t1, 0x5566
        sh    $t1, 0x202($s1)
        lw    $v0, 0x200($s0)
        sw    $v0, 4($s7)

        # Result 2: the last word of the 256 MB window
        lui   $t4, 0x8fff
        ori   $t4, $t4, 0xfffc
        lui   $t0, 0x0dd2
        sw    $t0, 0($t4)
        bal   evict
        nop
        lui   $t4, 0xafff
        ori   $t4, $t4, 0xfffc
        lw    $v0, 0($t4)
        sw    $v0, 8($s7)

        # Results 3 and 4: a routine copied to DDR, fetched through kseg0 and then kseg1
        lui   $t1, 0xbfc0
        ori   $t1, $t1, %lo(routine)
        addiu $t2, $s0, 0x1000
        li    $t3, 4
4:      lw    $t0, 0($t1)
        sw    $t0, 0($t2)
        addiu $t1, $t1, 4
        addiu $t3, $t3, -1
        bnez  $t3, 4b
        addiu $t2, $t2, 4
        bal   evict
        nop
        addiu $t9, $s0, 0x1000
        move  $v0, $zero
        jalr  $t9
        nop
        sw    $v0, 12($s7)
        addiu $t9, $s1, 0x1000
        move  $v0, $zero
        jalr  $t9
        nop
        sw    $v0, 16($s7)
done:   b     done
        nop

core1:  lui   $s2, 0x8002
        li    $s3, 8                # passes
        move  $v1, $zero
        lui   $t0, 0x1c01
6:      move  $t1, $s2
        li    $t2, 64
        move  $t4, $t0
7:      sw    $t0, 0($t1)
        addiu $t0, $t0, 0x35
        addiu $t2, $t2, -1
        bnez  $t2, 7b
        addiu $t1, $t1, 4
        move  $t1, $s2
        li    $t2, 64
8:      lw    $t3, 0($t1)
        beq   $t3, $t4, 9f
        addiu $t4, $t4, 0x35
        addiu $v1, $v1, 1
9:      addiu $t2, $t2, -1
        bnez  $t2, 8b
        addiu $t1, $t1, 4
        addiu $s3, $s3, -1
        bnez  $s3, 6b
        nop
        sw    $v1, 0x100($s7)
        b     done
        nop

evict:  li    $t5, 16
        addiu $t6, $s0, 0x4000
5:      lw    $zero, 0($t6)
        addiu $t5, $t5, -1
        bnez  $t5, 5b
        addiu $t6, $t6, 16
        jr    $ra
        nop

routine:
        lui   $v0, 0xf37c
        jr    $ra
        ori   $v0, $v0, 0x4ed0
        nop
