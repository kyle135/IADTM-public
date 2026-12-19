/*---------------------------------------------------------------------------------------
  Copyright (c) 2026 It's All Digital to Me
  SPDX-License-Identifier: CERN-OHL-P-2.0
  Author: Kyle D. Gilsdorf
  File:   s32x_gate3_crt0.S

  Start-up of the 32X Gate 3 test's SH-2 program, loaded at the
  bottom of the SDRAM by the boot ROM. Offset H'000 is the master's vector table and H'400
  the slave's; _m_start and _s_start are in the cartridge's 32X header at the fixed offsets
  H'800 and H'808.
---------------------------------------------------------------------------------------*/
        .section .vectors, "ax"
.macro TABLE start, sp
        .long   \start, \sp, \start, \sp
        .rept   124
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

fault:  mov.l   k_comm, r0              /* nothing may interrupt this program */
        mov.l   k_bad, r1
        mov.l   r1, @r0
1:      bra     1b
        nop
        .balign 4
k_sp:   .long   0x0603F000
k_main: .long   _main
k_comm: .long   0x20004028              /* comm 8 and A */
k_bad:  .long   0xEE00EE00
