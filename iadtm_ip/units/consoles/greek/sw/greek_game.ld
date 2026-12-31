/* Author: Kyle D. Gilsdorf */
/* A program in Greek's DDR, which the boot ROM starts: code and constants at its bottom, up to where the
   art begins; variables at the bottom of the work RAM, the stack down from its top. There is no .data. */
SECTIONS
{
    . = 0x04000000;
    .text : { *(.header) *(.vectors) *(.text .text.* .rodata .rodata.*) . = ALIGN(4); }
    . = 0x03000000;
    _bss_start = .;
    .bss (NOLOAD) : { *(.bss .bss.* COMMON) . = ALIGN(4); }
    _bss_end = .;
    _stack_top = 0x03020000;
    .data : { *(.data .data.*) }
    ASSERT(SIZEOF(.data) == 0, "a variable has a value from the start")
    ASSERT(SIZEOF(.text) <= 0x40000, "the program reaches into the art")
    ASSERT(_bss_end <= _stack_top - 0x1000, "no room for the stack")
    /DISCARD/ : { *(.comment) *(.note*) }
}
