        .set noreorder
        .set nomips16
        .section .text.start, "ax"
        .globl _start
_start: lui   $t0, 0x0040
        mtc0  $t0, $12              # Status = BEV
        ehb
        lui   $sp, 0xa000
        ori   $sp, $sp, 0x1800      # stack: top of the bench's stack RAM (physical 0x1000-0x17FF)
        jal   test_main             # GCC emits JALX when test_main is MIPS16e
        nop
        move  $s7, $v0
        li    $v0, 1
1:      b     1b
        nop
