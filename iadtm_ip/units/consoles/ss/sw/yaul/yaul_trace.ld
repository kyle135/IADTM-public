/*---------------------------------------------------------------------------------------
  Copyright (c) 2026 It's All Digital to Me
  SPDX-License-Identifier: CERN-OHL-P-2.0
  Author: Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
  File:   yaul_trace.ld
  The trace bench's map for a Yaul-built program: everything from address 0 (start.o's
  vector table first) in the 1 MB the bench and sh2_ref.py share, below sh2_test.inc's
  counters (H'E0000), with the stack at H'F0000. Yaul's own yaul.x links at H'06004000.
---------------------------------------------------------------------------------------*/
OUTPUT_FORMAT ("elf32-sh")
OUTPUT_ARCH (sh)
ENTRY (_start)

MEMORY {
  ram (Wx) : ORIGIN = 0x00000000, LENGTH = 0x000E0000
}

SECTIONS
{
  .text : {
    *start.o(.text)
    *(.text .text.* .gnu.linkonce.t.*)
    . = ALIGN (4);
  } > ram
  .rodata : {
    . = ALIGN (4);
    *(.rdata .rodata .rodata.* .gnu.linkonce.r.*)
  } > ram
  .data : {
    . = ALIGN (4);
    *(.data .data.* .gnu.linkonce.d.* .sdata .sdata.*)
  } > ram
  .bss : {
    . = ALIGN (4);
    PROVIDE (___bss_start = .);
    *(.bss .bss.* .gnu.linkonce.b.* .sbss .sbss.* .scommon COMMON)
    . = ALIGN (4);
    PROVIDE (___bss_end = .);
  } > ram
  /* As in Yaul's yaul.x: run from the cache-through area (H'2xxxxxxx), loaded after .bss */
  .uncached (0x20000000 | ___bss_end) : AT (___bss_end) {
    *(.uncached .uncached.*)
    . = ALIGN (4);
  }
  /DISCARD/ : { *(.comment) *(.eh_frame) }
}
