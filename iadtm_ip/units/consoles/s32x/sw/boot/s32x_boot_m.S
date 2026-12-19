/*---------------------------------------------------------------------------------------
  Copyright (c) 2026 It's All Digital to Me
  SPDX-License-Identifier: CERN-OHL-P-2.0
  Author: Kyle D. Gilsdorf
  File:   s32x_boot_m.S

  Our master SH-2 boot ROM (2 KB at most). See s32x_boot.inc. In the manual's order:
    1. wait for ADEN, cache on
    2. test the SDRAM's address and data lines ("SDER" in comm 0 and stop, if it fails),
       then clear all of it
    3. without a cartridge, stop
    4. add up the cartridge's words from H'200 to its header's end; the low 16 bits to
       comm 8. That this is what the original adds up is our guess: the manual only says
       "check sum"; it is the Mega Drive header's own sum, so a program can compare it
    5. copy the initial data from the cartridge to the SDRAM
    6. "M_OK" to comm 0, then start the program
---------------------------------------------------------------------------------------*/
#include "s32x_boot.inc"

        .text
        .global _start
        VECTORS 0x06040000

_start:
        FIRST

/*--- 2: each longword whose offset is 0 or a power of two, with a pattern and its inverse */
        mov     #0, r7                  /* r7 = the pattern's mask: 0, then ~0 */
test:   mov.l   k_sdram, r1
        mov.l   k_pattern, r3
        mov     #0, r2                  /* offset */
1:      mov     r1, r4
        add     r2, r4
        mov     r3, r5
        add     r2, r5
        xor     r7, r5
        mov.l   r5, @r4
        bsr     next
        nop
        bf      1b
        mov     #0, r2
2:      mov     r1, r4
        add     r2, r4
        mov     r3, r5
        add     r2, r5
        xor     r7, r5
        mov.l   @r4, r6
        cmp/eq  r5, r6
        bf      bad
        bsr     next
        nop
        bf      2b
        not     r7, r7
        tst     r7, r7
        bf      test

        mov.l   k_sdram_e, r1           /* clear, from the end down */
        mov.l   k_lines, r2
        mov     #0, r0
3:      mov.l   r0, @-r1
        mov.l   r0, @-r1
        mov.l   r0, @-r1
        mov.l   r0, @-r1
        dt      r2
        mov.l   r0, @-r1
        mov.l   r0, @-r1
        mov.l   r0, @-r1
        bf/s    3b
        mov.l   r0, @-r1

/*--- 3: CART is bit 8 ---------------------------------------------------------------*/
4:      mov.w   @(0, gbr), r0
        shlr8   r0
        tst     #1, r0
        bf      4b

/*--- 4 ------------------------------------------------------------------------------*/
        mov.l   k_h_end, r1
        mov.l   @r1, r2                 /* last address, odd */
        mov.l   k_max, r3
        cmp/hi  r3, r2
        bf      5f
        mov     r3, r2                  /* none of the header's business: the whole ROM */
5:      mov.l   k_first, r3
        sub     r3, r2
        add     #1, r2
        shlr    r2                      /* words */
        mov     #0, r0
        mov.l   k_sum, r1
        cmp/pl  r2
        bf      7f
6:      mov.w   @r1+, r3
        dt      r2
        bf/s    6b
        add     r3, r0
7:      mov.w   r0, @(COMM8, gbr)

/*--- 5 ------------------------------------------------------------------------------*/
        mov.l   k_h_src, r4
        mov.l   @r4+, r1                /* source */
        mov.l   @r4+, r2                /* destination */
        mov.l   @r4+, r3                /* size in bytes */
        mov.l   k_cart, r0
        add     r0, r1
        mov.l   k_sdram, r0
        add     r0, r2
        shlr2   r3
        tst     r3, r3
        bt      9f
8:      mov.l   @r1+, r0
        dt      r3
        mov.l   r0, @r2
        bf/s    8b
        add     #4, r2

/*--- 6 ------------------------------------------------------------------------------*/
9:      mov.l   @r4+, r5                /* start (r4 = H_MPC) */
        add     #4, r4
        mov.l   @r4, r0                 /* vector base (r4 = H_MVBR) */
        ldc     r0, vbr
        mov.l   k_ccr, r1               /* nothing of the cartridge stays in the cache */
        mov     #0x10, r0
        mov.b   r0, @r1
        mov     #0x01, r0
        mov.b   r0, @r1
        mov.l   k_stack, r15
        mov.l   k_m_ok, r0
        mov.l   r0, @(COMM0, gbr)
        jmp     @r5
        nop

/* next: r2 = 0, 4, 8, 16 ... H'20000; T = 1 after the last */
next:   tst     r2, r2
        bf/s    1f
        shll    r2
        mov     #4, r2
1:      mov.l   k_size, r0
        rts
        cmp/eq  r0, r2

bad:    mov.l   k_sder, r0
        mov.l   r0, @(COMM0, gbr)
stop:   bra     stop
        nop

        .balign 4
k_sdram:    .long   SDRAM
k_sdram_e:  .long   SDRAM_E
k_size:     .long   SDRAM_E - SDRAM
k_lines:    .long   (SDRAM_E - SDRAM) / 32
k_pattern:  .long   0x5AA533CC
k_h_end:    .long   CART + H_END
k_max:      .long   0x003FFFFF
k_first:    .long   0x200
k_sum:      .long   CART_C + 0x200
k_h_src:    .long   CART + H_SRC
k_cart:     .long   CART
k_ccr:      .long   CCR
k_stack:    .long   0x06040000
k_m_ok:     .ascii  "M_OK"
k_sder:     .ascii  "SDER"
