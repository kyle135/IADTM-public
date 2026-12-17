/* Author: Kyle D. Gilsdorf */
ENTRY(_start)

MEMORY {
    RAM (rwx) : ORIGIN = 0x00000000, LENGTH = 64K
}

SECTIONS {
    .text : {
        *(.text.startup)
        *(.text*)
    } > RAM

    .rodata : {
        *(.rodata*)
    } > RAM

    .data : {
        *(.data*)
    } > RAM

    .bss (NOLOAD) : {
        *(.bss*)
        *(COMMON)
    } > RAM

    . = ALIGN(16);
    _end = .;
    . = ORIGIN(RAM) + LENGTH(RAM);
    _stack_top = .;

    /DISCARD/ : {
        *(.comment)
        *(.MIPS.abiflags)
        *(.reginfo)
        *(.gnu.attributes)
        *(.note.gnu.build-id)
    }
}
