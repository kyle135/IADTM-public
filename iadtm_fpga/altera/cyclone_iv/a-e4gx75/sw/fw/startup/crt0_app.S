/* Author: Kyle D. Gilsdorf */
/*
 * A-E4GX program-RAM entry: zero .bss, then tail-call main on the loader's
 * stack, so main's return goes straight back to the boot-ROM loader.
 */
.set noreorder
.set noat

.section .text.boot, "ax"
.globl _start
_start:
    la    $t0, _bss_start
    la    $t1, _bss_end
1:
    beq   $t0, $t1, 2f
    nop
    sw    $zero, 0($t0)
    b     1b
    addiu $t0, $t0, 4
2:
    j     main
    nop
