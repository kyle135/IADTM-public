/* Author: Kyle D. Gilsdorf */
/*
 * Boot ROM image for the ML505 (single mips32_1x1 core).
 *
 * Code and read-only data run from the 16 KB boot ROM in kseg1 (unmapped, uncached):
 * the core resets to 0xBFC0_0000 (physical 0x1FC0_0000), and fpga_top decodes the
 * ROM on both the instruction and data ports. .data is stored in the ROM after
 * .rodata and copied to SRAM by crt0.S. .data, .bss and the stack use the top 64 KB
 * of the 1 MB ZBT SRAM, also through kseg1, leaving the bottom 960 KB free.
 *
 * Build with -mno-abicalls -fno-pic -G0: nothing sets $gp. Every input section is
 * placed or discarded here; the Makefile links with --orphan-handling=error.
 */
OUTPUT_ARCH(mips)
ENTRY(_start)

MEMORY {
    ROM (rx) : ORIGIN = 0xBFC00000, LENGTH = 16K   /* fpga_top boot ROM, 4 K words */
    RAM (rw) : ORIGIN = 0xA00F0000, LENGTH = 64K   /* top of the 1 MB ZBT SRAM     */
}

SECTIONS {
    .text : {
        KEEP(*(.text.boot))          /* crt0.S: reset vector and BEV exception vectors */
        *(.text.startup .text.startup.*)
        *(.text .text.*)
    } > ROM

    .rodata : {
        *(.rodata .rodata.*)
    } > ROM

    .data : ALIGN(4) {
        _data_start = .;
        *(.data .data.*)
        *(.sdata .sdata.*)
        . = ALIGN(4);
        _data_end = .;
    } > RAM AT > ROM
    _data_load = LOADADDR(.data);

    .bss (NOLOAD) : ALIGN(4) {
        _bss_start = .;
        *(.sbss .sbss.*)
        *(.bss .bss.*)
        *(COMMON)
        . = ALIGN(4);
        _bss_end = .;
    } > RAM

    _stack_top = ORIGIN(RAM) + LENGTH(RAM);

    /DISCARD/ : {
        *(.note.gnu.build-id)
        *(.note.GNU-stack)
        *(.comment)
        *(.MIPS.abiflags)
        *(.reginfo)
        *(.gnu.attributes)
        *(.pdr)
        *(.mdebug.*)
        *(.eh_frame)
    }
}
