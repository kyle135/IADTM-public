/*---------------------------------------------------------------------------------------
  Copyright (c) 2026 It's All Digital to Me
  SPDX-License-Identifier: CERN-OHL-P-2.0
  Author: Kyle D. Gilsdorf
  File:   crt0.S

  Entry of the CD block probe (cdb_probe.c), linked at H'0600_4000 (cdb_probe.ld): the
  loader jumps to the first byte. Masks every interrupt (SR.I = 15), sets the stack at
  the top of WRAM-H's first 896 KB (the log sits above it), clears .bss and calls main.
---------------------------------------------------------------------------------------*/
        .section .text.start, "ax"
        .global _start
_start:
        mov.l   sr_mask, r0
        ldc     r0, sr
        mov.l   stack_top, r15
        mov.l   bss_start, r1
        mov.l   bss_end, r2
        mov     #0, r0
1:      cmp/hs  r2, r1
        bt      2f
        mov.l   r0, @r1
        bra     1b
        add     #4, r1
2:      mov.l   main_adr, r0
        jsr     @r0
        nop
3:      bra     3b
        nop

        .balign 4
sr_mask:   .long 0x000000F0
stack_top: .long 0x060C0000
bss_start: .long __bss_start
bss_end:   .long __bss_end
main_adr:  .long _main
