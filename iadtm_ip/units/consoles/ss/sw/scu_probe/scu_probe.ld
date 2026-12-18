/* Copyright (c) 2026 It's All Digital to Me
   SPDX-License-Identifier: CERN-OHL-P-2.0
   Author: Kyle D. Gilsdorf
   File:   scu_probe.ld

   The SCU probe in WRAM-H from H'0600_4000, below its buffers at H'0606_0000; the
   stack grows down from H'060C_0000, the log is there (cdb_log.h), the DSP's RAM dumps
   from H'060D_0000. */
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

ASSERT(__bss_end < 0x06060000, "probe too large: it would meet its buffers at H'0606_0000")
