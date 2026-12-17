; Author: Kyle D. Gilsdorf
;------------------------------------------------------------------------------
; Minimal SDCC startup for bare-metal Z80 test programs.
;------------------------------------------------------------------------------
    .module crt0

    .globl _main

    .area _HOME

_start:
    jp _main

_hang:
    halt
    jr _hang
