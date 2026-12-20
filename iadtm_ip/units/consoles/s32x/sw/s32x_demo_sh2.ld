/* Author: Kyle D. Gilsdorf */
/* The 32X demo's SH-2 program: all of it at the bottom of the SDRAM, its variables (not in
   the image; the boot ROM clears the SDRAM) after it. */
SECTIONS
{
    . = 0x06000000;
    .text : { *(.vectors) *(.text .text.* .rodata .rodata.*) . = ALIGN(4); *(.data .data.*) . = ALIGN(16); }
    .bss (NOLOAD) : { *(.bss .bss.* COMMON) }
    /DISCARD/ : { *(.comment) *(.note*) }
}
