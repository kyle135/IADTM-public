.set noreorder

.section .text.startup
.globl _start
_start:
    la   $sp, _stack_top
    jal  main
    nop

1:
    j    1b
    nop
