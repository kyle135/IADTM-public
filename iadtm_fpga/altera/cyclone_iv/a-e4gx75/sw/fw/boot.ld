/* Author: Kyle D. Gilsdorf */
/*
 * A-E4GX boot ROM image (mips32_1x1). Code and read-only data run from the
 * 16 KiB boot ROM at the reset vector 0xBFC0_0000 (physical 0x1FC0_0000). .data
 * (stored in the ROM, copied by crt0), .bss and the stack use the top 8 KiB of
 * the program RAM, which loaded programs leave alone.
 * Build with -mno-abicalls -fno-pic -G0; the Makefile links with
 * --orphan-handling=error.
 */
OUTPUT_ARCH(mips)
ENTRY(_start)

MEMORY {
    ROM (rx) : ORIGIN = 0xBFC00000, LENGTH = 16K
    RAM (rw) : ORIGIN = 0xA001E000, LENGTH = 8K
}

SECTIONS {
    .text : {
        KEEP(*(.text.boot))
        *(.text.startup .text.startup.*)
        *(.text .text.*)
    } > ROM
    .rodata : { *(.rodata .rodata.*) } > ROM
    .data : ALIGN(4) {
        _data_start = .;
        *(.data .data.*) *(.sdata .sdata.*)
        . = ALIGN(4);
        _data_end = .;
    } > RAM AT > ROM
    _data_load = LOADADDR(.data);
    .bss (NOLOAD) : ALIGN(4) {
        _bss_start = .;
        *(.sbss .sbss.*) *(.bss .bss.*) *(COMMON)
        . = ALIGN(4);
        _bss_end = .;
    } > RAM
    _stack_top = ORIGIN(RAM) + LENGTH(RAM);
    _stack1_top = _stack_top - 0x800;  /* core 1: below core 0's 2 KiB */
    ASSERT(_bss_end <= _stack1_top - 0x800, "no room for core 1's stack")
    /DISCARD/ : {
        *(.note.gnu.build-id) *(.note.GNU-stack) *(.comment) *(.MIPS.abiflags)
        *(.reginfo) *(.gnu.attributes) *(.pdr) *(.mdebug.*) *(.eh_frame)
    }
}
