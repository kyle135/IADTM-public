/* ps7_unpack in the Zynq's OCM, the 192 KB at 0; its last 16 bytes are the script's */
ENTRY(_start)
MEMORY { ocm (rwx) : ORIGIN = 0, LENGTH = 0x2FFF0 }
SECTIONS
{
    .text : { *(.start) *(.text*) *(.rodata*) *(.data*) } > ocm
    .bss (NOLOAD) : ALIGN(4) { _bss = .; *(.bss*) *(COMMON) . = ALIGN(4); _bss_end = .; } > ocm
    .table (NOLOAD) : ALIGN(16K) { _table = .; . += 16K; } > ocm
    .stack (NOLOAD) : ALIGN(8) { . += 8K; _stack = .; } > ocm
    /DISCARD/ : { *(.ARM.exidx*) *(.ARM.attributes) *(.comment) *(.eh_frame*) }
}
