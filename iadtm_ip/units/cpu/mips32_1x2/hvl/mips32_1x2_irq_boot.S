# Author: Kyle D. Gilsdorf
# mips32_1x2_irq_tb boot image: every core runs this from the boot ROM (kseg1 0xBFC00000).
# Each core logs every interrupt it takes, then masks the lines it saw, so a level that
# stays high is logged once. Log of core n: physical 0x1000_0000 + 0x100 * n, one word
# per interrupt (the Cause value read in the handler), on the peripheral port p_*.
# Build: llvm-mc -triple=mipsel -mcpu=mips32 -filetype=obj; llvm-objcopy -O binary -j .text
        .set noreorder
        .set noat
        .text
        .org 0x000
reset:
        mfc0  $t0, $15, 1           # EBase
        andi  $t0, $t0, 0x3ff       # CPUNum
        sll   $t1, $t0, 8
        lui   $s1, 0xb000           # kseg1 view of the peripheral window
        addu  $s1, $s1, $t1         # this core's log
        move  $s2, $zero            # entries logged
        li    $t2, -1
        mtc0  $t2, $11              # Compare = FFFFFFFF: no timer interrupt in the test
        nop
        lui   $t3, 0x0040           # BEV = 1 (vectors stay in the boot ROM), ERL = 0
        ori   $t3, $t3, 0xfc01      # IM7..IM2 (hw_irq[5:0]) and IE
        mtc0  $t3, $12              # Status
        nop
        nop
        sw    $t3, 0x80($s1)        # "ready": the Status value just written
idle:
        b     idle
        nop

        .org 0x380                  # General exception vector, BEV = 1
handler:
        mfc0  $k0, $13              # Cause
        nop
        sll   $k1, $s2, 2
        addu  $k1, $k1, $s1
        sw    $k0, 0($k1)           # log it
        addiu $s2, $s2, 1
        andi  $k0, $k0, 0xfc00      # the hardware lines pending
        nor   $k0, $k0, $zero
        mfc0  $k1, $12
        nop
        and   $k1, $k1, $k0         # mask them
        mtc0  $k1, $12
        nop
        nop
        eret
        nop
