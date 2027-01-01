/* ps7_net in the Zynq's OCM: the program in the 192 KB at 0, and what the Ethernet port reads and writes itself in the 64 KB
   at the top, which ps7_unpack_start.S leaves uncached */
ENTRY(_start)
MEMORY { ocm (rwx) : ORIGIN = 0, LENGTH = 0x2FFF0  top (rw) : ORIGIN = 0xFFFF0000, LENGTH = 0xFE00 }
SECTIONS
{
    .text : { *(.start) *(.text*) *(.rodata*) *(.data*) } > ocm
    .bss (NOLOAD) : ALIGN(4) { _bss = .; *(.bss*) *(COMMON) . = ALIGN(4); _bss_end = .; } > ocm
    .table (NOLOAD) : ALIGN(16K) { _table = .; . += 16K; } > ocm
    .stack (NOLOAD) : ALIGN(8) { . += 8K; _stack = .; } > ocm
    .port (NOLOAD) : ALIGN(8) { *(.port*) } > top
    /DISCARD/ : { *(.ARM.exidx*) *(.ARM.attributes) *(.comment) *(.eh_frame*) }
}
