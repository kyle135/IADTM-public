; Author: Kyle D. Gilsdorf
;---------------------------------------------------------------------------------------
; Neo Geo idle M ROM (self-written): the Z80 program of the Gate 1 and Gate 2 benches,
; which do not test the sound subsystem. It disables interrupts and halts. ng_zmc keeps
; NMI disabled from reset and the YM2610 timers are off, so nothing wakes it, and the
; reply to the 68000 stays at its reset value, $00.
;---------------------------------------------------------------------------------------
        .area   CODE (ABS)
        .org    0x0000
        di
1$:     halt
        jr      1$
