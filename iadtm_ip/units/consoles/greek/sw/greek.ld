/* Author: Kyle D. Gilsdorf */
/* A Greek program: code and constants in the boot ROM, variables at the bottom of the work RAM,
   the stack down from its top. There is no .data: a variable with a value would need a copy. */
SECTIONS
{
    . = 0x00000000;
    .text : { *(.vectors) *(.text .text.* .rodata .rodata.*) . = ALIGN(4); }
    . = 0x06000000;
    _bss_start = .;
    .bss (NOLOAD) : { *(.bss .bss.* COMMON) . = ALIGN(4); }
    _bss_end = .;
    _stack_top = 0x06020000;
    .data : { *(.data .data.*) }
    ASSERT(SIZEOF(.data) == 0, "a variable has a value from the start")
    ASSERT(SIZEOF(.text) <= 0x4000, "the program is larger than the boot ROM")
    /DISCARD/ : { *(.comment) *(.note*) }
}
