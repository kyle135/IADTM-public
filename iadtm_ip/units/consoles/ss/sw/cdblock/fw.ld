/* Author: Kyle D. Gilsdorf
 * The CD block's firmware in ss_qk7_cdcpu's block RAM; --defsym=RAM_SIZE=... for the tests */
ENTRY(_start)
SECTIONS
{
    . = 0xBFC00000;
    .text   : { *(.text.start) *(.text .text.*) *(.rodata .rodata.* .sdata2*) . = ALIGN(4); _rom_end = .; }
    .data   : { *(.data .data.*) . = ALIGN(8); _gp = . + 0x7FF0; *(.sdata .sdata.*) . = ALIGN(4); _data_end = .; }
    .bss (NOLOAD) : { _bss = .; *(.sbss .sbss.* .scommon) *(.bss .bss.* COMMON) . = ALIGN(4); _ebss = .; }
    _end = .;
    _stack = 0xBFC00000 + RAM_SIZE;
    /DISCARD/ : { *(.comment) *(.MIPS.abiflags) *(.reginfo) *(.gnu.attributes) *(.pdr) *(.mdebug*) *(.eh_frame*) }
}
ASSERT(DEFINED(ALLOW_DATA) || _data_end - _rom_end < 8, "initialised data: a reset would not load it again")
ASSERT(_ebss + 2048 <= _stack, "no room for the stack")
