/* Author: Kyle D. Gilsdorf */
/* The 32X Gate 4 test's SH-2 program: all of it at the bottom of the SDRAM. */
SECTIONS
{
    . = 0x06000000;
    .text : { *(.vectors) *(.text .text.* .rodata .rodata.*) . = ALIGN(4); *(.data .data.*) . = ALIGN(16); }
    /DISCARD/ : { *(.comment) *(.note*) }
}
