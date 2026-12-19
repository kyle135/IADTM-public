/*---------------------------------------------------------------------------------------
  Copyright (c) 2026 It's All Digital to Me
  SPDX-License-Identifier: CERN-OHL-P-2.0
  Author: Kyle D. Gilsdorf
  File:   s32x_boot.inc

  Common part of our replacements for the 32X's two SH-2 boot ROMs (decision D3 in
  doc/S32X_SCOPE.md): addresses, the vector table and the first steps.

  They follow the flow in Sega's 32X Hardware Manual, section 5.1, which the programs on a
  cartridge rely on. Nothing in them is Sega's code. Left out: the check that the cartridge
  holds Sega's initial program (a cartridge without it starts here), the 32X CD's path, the
  standby change register, and the bus state controller's settings, since hit_sh2's bus has
  its times from the hardware around it.
---------------------------------------------------------------------------------------*/

#define SYS     0x20004000              /* system registers, also GBR */
#define COMM0   0x20
#define COMM4   0x24
#define COMM8   0x28
#define CCR     0xFFFFFE92
#define CART    0x22000000              /* cache-through */
#define CART_C  0x02000000              /* cached */
#define SDRAM   0x26000000
#define SDRAM_E 0x26040000

/* The cartridge's headers */
#define H_END   0x1A4                   /* Mega Drive: last address of the ROM */
#define H_SRC   0x3D4                   /* 32X: source, destination, size in bytes */
#define H_DST   0x3D8
#define H_SIZE  0x3DC
#define H_MPC   0x3E0                   /* master and slave start */
#define H_SPC   0x3E4
#define H_MVBR  0x3E8                   /* master and slave vector base */
#define H_SVBR  0x3EC

/* Vector table: power-on and manual reset, then every other vector to a stop */
.macro VECTORS sp
        .long   _start, \sp, _start, \sp
        .rept   124
        .long   stop
        .endr
.endm

/* GBR = the registers; wait for ADEN; purge the cache and turn it on */
.macro FIRST
        mov.l   9f, r0
        ldc     r0, gbr
1:      mov.w   @(0, gbr), r0           /* ADEN is bit 9 */
        shlr8   r0
        tst     #2, r0
        bt      1b
        mov.l   8f, r1
        mov     #0x10, r0
        mov.b   r0, @r1
        mov     #0x01, r0
        bra     7f
        mov.b   r0, @r1
        .balign 4
9:      .long   SYS
8:      .long   CCR
7:
.endm
