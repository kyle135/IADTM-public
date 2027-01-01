! Author: Kyle D. Gilsdorf
! The start of a program in DDR: what the boot ROM looks for, two options for the benches (charon.c), its own
! vectors, since those in the ROM belong to the player of recordings, then the stack, the code for the work RAM, variables that are 0, and main
    .section .header, "a"
    .long   0x47524B50, _start, 0, 0

    .section .vectors, "a"
    .balign 1024
_vectors:
    .rept   68
    .long   _unexpected
    .endr
    .long   _game_irq                       ! 68: IRL level 8, the sprite engine
    .rept   59
    .long   _unexpected
    .endr

    .text
    .global _start
_start:
    mov.l   1f, r15
    mov.l   8f, r1                          ! .fast, the code that runs from the work RAM
    mov.l   9f, r2
    mov.l   10f, r3
11: cmp/hs  r2, r1
    bt      12f
    mov.l   @r3+, r0
    mov.l   r0, @r1
    bra     11b
    add     #4, r1
12:
    mov.l   2f, r1                          ! .bss
    mov.l   3f, r2
    mov     #0, r0
4:  cmp/hs  r2, r1
    bt      5f
    mov.l   r0, @r1
    bra     4b
    add     #4, r1
5:  mov.l   7f, r0
    ldc     r0, vbr
    mov.l   6f, r0
    jsr     @r0
    nop
_unexpected:
    bra     _unexpected
    nop
    .align  2
1:  .long   _stack_top
2:  .long   _bss_start
3:  .long   _bss_end
6:  .long   _main
7:  .long   _vectors
8:  .long   _fast_start
9:  .long   _fast_end
10: .long   _fast_from

! What the compiler calls for a signed division, r4 / r5 to r0, instead of the one in libgcc: the SH-2's divider takes 39
! clocks, 32 steps of div1 about 75. Changes only r0 and r1. An interrupt must not divide: it would take the divider away.
! A division by 0 gives the largest or smallest number, not 0 as in libgcc
    .section .text.divide, "ax"
    .align  2
    .global ___sdivsi3
___sdivsi3:
    mov     #-1, r1
    shll8   r1                              ! H'FFFFFF00: DVSR, then DVDNT, which starts it
    mov.l   r5, @r1
    mov.l   r4, @(4, r1)
    rts
    mov.l   @(4, r1), r0                    ! Waits until it is done
