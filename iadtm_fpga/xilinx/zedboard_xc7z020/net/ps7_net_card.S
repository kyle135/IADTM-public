/* Author: Kyle D. Gilsdorf
   The loader on an SD card. AMD's first-stage boot loader (../boot) sits in the on-chip memory itself and can't put a program there, so
   it loads this one into the DDR and starts it, with the caches off; this moves the loader to 0 and starts it as xsdb would.
   WAIT=1: there is no game on the card, so the console goes back into reset until one comes over Ethernet.
   The word at 2FFF0h tells the loader where it came from. */
    .syntax unified
    .arch armv7-a
    .arm
    .section .start, "ax"
    .global _start
_start:
    cpsid   if
#if WAIT
    ldr     r0, =0xF8000000             /* SLCR: FCLK_RESET0_N */
    ldr     r1, =0xDF0D
    str     r1, [r0, #8]
    mov     r1, #1
    str     r1, [r0, #0x240]
    ldr     r1, =0x767B
    str     r1, [r0, #4]
#endif
    ldr     r0, =0xF8F02000             /* The level 2 cache: the loader looks after the first level alone */
    ldr     r1, [r0, #0x100]
    tst     r1, #1
    beq     2f
    ldr     r1, =0xFF                   /* All 8 ways written back and forgotten */
    str     r1, [r0, #0x7FC]
1:  ldr     r2, [r0, #0x7FC]
    tst     r2, r1
    bne     1b
    mov     r1, #0
    str     r1, [r0, #0x730]
    dsb
    str     r1, [r0, #0x100]
    dsb
2:  ldr     r0, =image
    ldr     r1, =image_end
    mov     r2, #0
3:  ldr     r3, [r0], #4
    str     r3, [r2], #4
    cmp     r0, r1
    blo     3b
    ldr     r0, =0x2FFF0
    ldr     r1, =(0x43415244 + WAIT)    /* "CARD" */
    str     r1, [r0]
    dsb
    mov     r0, #0
    mcr     p15, 0, r0, c7, c5, 0       /* Nothing old in the instruction cache, the prediction */
    mcr     p15, 0, r0, c7, c5, 6
    dsb
    isb
    bx      r0
    .ltorg
    .balign 4
image:
    .incbin IMAGE
    .balign 4
image_end:
