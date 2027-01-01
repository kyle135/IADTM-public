/* Author: Kyle D. Gilsdorf */
/* A program in Greek's DDR, which the boot ROM starts: code and constants at its bottom, up to where the
   art begins; the busiest code and the variables at the bottom of the work RAM, the stack down from its top. There is no .data. */
SECTIONS
{
    /* What the SH-2 would wait for most, had it to come from the DDR: a line of the cache takes 23 of its
       clocks from there and 5 from the work RAM. Charon's own by measure, those that save most for their
       size (doc/GREEK_HARDWARE.md); the start-up code brings them over */
    .fast 0x03000000 : AT(0x04000000 + SIZEOF(.text))
    {
        *_sdivsi3*.o(.text .text.*) *_udivsi3*.o(.text .text.*) *_lshiftrt*.o(.text .text.*) *_ashiftrt*.o(.text .text.*)
        *(.text.scene .text.act .text.hud .text.keep .text.place .text.field_more .text.bar .text.view .text.tinted .text.angle .text.wall
          .text.draw_at .text.draw .text.clear_way .text.foe_image .text.draw_fx .text.draw_sized .text.game_show .text.field_at .text.room_at .text.blocked)
        *(.rodata.ROOM .rodata.DOOR .rodata.TILE .rodata.SINE)
        . = ALIGN(4);
    }
    _fast_start = ADDR(.fast);
    _fast_end = ADDR(.fast) + SIZEOF(.fast);
    _fast_from = LOADADDR(.fast);
    .text 0x04000000 : AT(0x04000000) { *(.header) *(.vectors) *(.text .text.* .rodata .rodata.*) . = ALIGN(4); }
    . = _fast_end;
    _bss_start = .;
    .bss (NOLOAD) : { *(.bss .bss.* COMMON) . = ALIGN(4); }
    _bss_end = .;
    _stack_top = 0x03020000;
    .data : { *(.data .data.*) }
    ASSERT(SIZEOF(.data) == 0, "a variable has a value from the start")
    ASSERT(SIZEOF(.text) + SIZEOF(.fast) <= 0x40000, "the program reaches into the art")
    ASSERT(_bss_end <= _stack_top - 0x1000, "no room for the stack")
    /DISCARD/ : { *(.comment) *(.note*) }
}
