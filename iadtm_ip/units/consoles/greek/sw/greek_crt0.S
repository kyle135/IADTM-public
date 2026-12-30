! Author: Kyle D. Gilsdorf
! Greek's start: the SH-2's vectors at 0, a cache that is on, variables that are 0, then main
    .section .vectors, "a"
    .long   _start, _stack_top              ! Power-on reset: PC, SP
    .long   _start, _stack_top              ! Manual reset
    .rept   64                              ! 4 to 67: nothing that should come
    .long   _unexpected
    .endr
    .long   _sprites_irq                    ! 68: IRL level 8, the sprite engine
    .rept   59
    .long   _unexpected
    .endr

    .text
    .global _start
_start:
    mov.l   1f, r1                          ! CCR: purge the cache and switch it on
    mov     #0x11, r0
    mov.b   r0, @r1
    mov.l   2f, r1                          ! .bss
    mov.l   3f, r2
    mov     #0, r0
4:  cmp/hs  r2, r1
    bt      5f
    mov.l   r0, @r1
    bra     4b
    add     #4, r1
5:  mov     #0, r0
    ldc     r0, vbr
    mov.l   6f, r0
    jsr     @r0
    nop
    .global _unexpected
_unexpected:
    bra     _unexpected
    nop
    .align  2
1:  .long   0xFFFFFE92
2:  .long   _bss_start
3:  .long   _bss_end
6:  .long   _main
