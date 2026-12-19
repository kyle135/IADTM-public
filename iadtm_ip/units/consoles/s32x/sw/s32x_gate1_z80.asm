; Author: Kyle D. Gilsdorf
; --------------------------------------------------------------------------------------
; 32X Gate 1 Z80 program (self-written; assembled with ../md/sw/z80asm.py): copies bytes
; between its RAM and 68000 space through the bank window, as the 68000 asks.
;
;   $1F00  CMD     1 read the window into BUF, 2 write BUF to the window; 0 when done
;   $1F01  COUNT   bytes (1-128)
;   $1F02  WADR    window address, $8000-$FFFF (low byte first)
;   $1F04  BANKNO  68000 A23-A15 (low byte first)
;   $1E00  BUF
; --------------------------------------------------------------------------------------

CMD      equ $1F00
COUNT    equ $1F01
WADR     equ $1F02
BANKNO   equ $1F04
BUF      equ $1E00
BANK     equ $6000

        org $0000
        di
        ld sp,$1E00
loop:   ld a,(CMD)
        or a
        jr z,loop
        ld hl,(BANKNO)
        ld b,9                  ; the bank register takes a bit at a time, A15 first
.bank:  ld a,l
        ld (BANK),a
        srl h
        rr l
        djnz .bank
        ld a,(COUNT)
        ld c,a
        ld b,0
        ld a,(CMD)
        cp 2
        jr z,.write
        ld hl,(WADR)
        ld de,BUF
        ldir
        jr .done
.write: ld hl,(WADR)
        ex de,hl
        ld hl,BUF
        ldir
.done:  xor a
        ld (CMD),a
        jr loop
