/*---------------------------------------------------------------------------------------
  Copyright (c) 2026 It's All Digital to Me
  SPDX-License-Identifier: CERN-OHL-P-2.0
  Author: Kyle D. Gilsdorf
  File:   s32x_gate2_crt0.S

  Start-up and interrupt entries of the 32X Gate 2 test's SH-2 program, loaded at the
  bottom of the SDRAM by the boot ROM. Offset H'000 is the master's vector table and H'400
  the slave's; _m_start and _s_start are in the cartridge's 32X header at the fixed offsets
  H'800 and H'808.
---------------------------------------------------------------------------------------*/
        .section .vectors, "ax"
.macro TABLE start, sp
        .long   \start, \sp, \start, \sp
        .rept   63
        .long   fault
        .endr
        .long   irq6, irq8, irq10, irq12, irq14         /* 67-71: auto vectors */
        .rept   56
        .long   fault
        .endr
.endm
        TABLE   _m_start, 0x0603F000
        .org    0x400
        TABLE   _s_start, 0x0603E000

        .org    0x800
        .global _m_start
_m_start:
        mov     #0, r4
        bra     start
        nop
        nop
        .global _s_start
_s_start:
        mov     #1, r4
        bra     start
        nop
start:  mov.l   k_sp, r15               /* the slave's stack is 4 KB lower */
        mov     r4, r0
        shll8   r0
        shll2   r0
        shll2   r0
        sub     r0, r15
        mov.l   k_main, r0
        jmp     @r0
        nop

.macro IRQ level
irq\level:
        mov.l   r0, @-r15
        bra     irq
        mov     #\level, r0
.endm
        IRQ     6
        IRQ     8
        IRQ     10
        IRQ     12
        IRQ     14
fault:  mov.l   r0, @-r15
        mov     #0, r0
irq:    mov.l   r1, @-r15
        mov.l   r2, @-r15
        mov.l   r3, @-r15
        mov.l   r4, @-r15
        mov.l   r5, @-r15
        mov.l   r6, @-r15
        mov.l   r7, @-r15
        sts.l   pr, @-r15
        sts.l   macl, @-r15
        sts.l   mach, @-r15
        stc     sr, r5                  /* isr(level, SR) */
        mov.l   k_isr, r1
        jsr     @r1
        mov     r0, r4
        lds.l   @r15+, mach
        lds.l   @r15+, macl
        lds.l   @r15+, pr
        mov.l   @r15+, r7
        mov.l   @r15+, r6
        mov.l   @r15+, r5
        mov.l   @r15+, r4
        mov.l   @r15+, r3
        mov.l   @r15+, r2
        mov.l   @r15+, r1
        mov.l   @r15+, r0
        rte                             /* pops PC and SR before its delay slot */
        nop
        .balign 4
k_sp:   .long   0x0603F000
k_main: .long   _main
k_isr:  .long   _isr
