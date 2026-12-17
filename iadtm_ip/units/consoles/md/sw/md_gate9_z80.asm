; Author: Kyle D. Gilsdorf
; --------------------------------------------------------------------------------------
; Mega Drive Gate 9 Z80 program (self-written; assembled with sw/z80asm.py): battery RAM
; through the bank window. With the bank at $200000 it copies the RAM's odd bytes
; $200101-$20011F to $1E00, and writes each one's complement to $200201 onward. Mailbox:
;
;   $1F00  DONE    $A5 once done
; --------------------------------------------------------------------------------------

DONE     equ $1F00
BANK     equ $6000

        org $0000
        di
        ld sp,$1F00
        ld hl,BANK              ; bank $040: bit 6 of nine, the lowest first
        ld b,6
        xor a
.lo:    ld (hl),a
        djnz .lo
        inc a
        ld (hl),a
        dec a
        ld (hl),a
        ld (hl),a
        ld hl,$8101
        ld de,$1E00
        ld b,16
.copy:  ld a,(hl)
        ld (de),a
        inc de
        inc hl
        inc hl
        djnz .copy
        ld hl,$8201
        ld de,$1E00
        ld b,16
.inv:   ld a,(de)
        cpl
        ld (hl),a
        inc de
        inc hl
        inc hl
        djnz .inv
        ld a,$A5
        ld (DONE),a
.hang:  jr .hang
