/* Copyright (c) 2026 It's All Digital to Me
   SPDX-License-Identifier: CERN-OHL-P-2.0
   Author: Kyle D. Gilsdorf
   File:   cdb_probe.ld

   The CD block probe in WRAM-H from H'0600_4000; the log is at H'060C_0000 and the
   stack grows down from there. */
OUTPUT_ARCH(sh)
ENTRY(_start)

SECTIONS
{
    . = 0x06004000;
    .text   : { *(.text.start) *(.text .text.*) }
    .rodata : { *(.rodata .rodata.*) }
    .data   : { *(.data .data.*) }
    . = ALIGN(4);
    __bss_start = .;
    .bss    : { *(.bss .bss.* COMMON) }
    . = ALIGN(4);
    __bss_end = .;
    /DISCARD/ : { *(.comment) *(.note*) }
}

ASSERT(__bss_end < 0x060B0000, "probe too large: it would meet the stack")
