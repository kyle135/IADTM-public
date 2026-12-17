/* Author: Kyle D. Gilsdorf */
/*
 * A-E4GX program-RAM image: linked at 0x8000_0000 (kseg0, physical 0), copied
 * there from DDR2 by the boot-ROM loader and entered at _start. Everything
 * lives in the loadable 120 KiB; the program runs on the loader's stack (top
 * 8 KiB of the RAM) and may return to it.
 */
OUTPUT_ARCH(mips)
ENTRY(_start)

MEMORY {
    RAM (rwx) : ORIGIN = 0x80000000, LENGTH = 120K
}

SECTIONS {
    .text : {
        KEEP(*(.text.boot))
        *(.text.startup .text.startup.*)
        *(.text .text.*)
    } > RAM
    .rodata : { *(.rodata .rodata.*) } > RAM
    .data : ALIGN(4) { *(.data .data.*) *(.sdata .sdata.*) . = ALIGN(4); } > RAM
    .bss (NOLOAD) : ALIGN(4) {
        _bss_start = .;
        *(.sbss .sbss.*) *(.bss .bss.*) *(COMMON)
        . = ALIGN(4);
        _bss_end = .;
    } > RAM
    /DISCARD/ : {
        *(.note.gnu.build-id) *(.note.GNU-stack) *(.comment) *(.MIPS.abiflags)
        *(.reginfo) *(.gnu.attributes) *(.pdr) *(.mdebug.*) *(.eh_frame)
    }
}
