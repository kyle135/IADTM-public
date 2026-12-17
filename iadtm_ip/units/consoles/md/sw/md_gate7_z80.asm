; Author: Kyle D. Gilsdorf
; --------------------------------------------------------------------------------------
; Mega Drive Gate 7 Z80 program (self-written; assembled with sw/z80asm.py). It sums the
; 256 cartridge bytes at $000400 through the bank window, over and over, while the 68000
; (sw/md_gate7.s) runs DMA transfers, so its window cycles and the VDP ask for the 68000
; bus together. Mailbox at the top of Z80 RAM:
;
;   $1F00  STATE   $5A once running
;   $1F01  ERR     nonzero after a sum that differed from EXPECT
;   $1F02  EXPECT  the 68000 writes the right sum before it releases the Z80
;   $1F03  LOOPS   sums done (byte, wraps)
; --------------------------------------------------------------------------------------

STATE    equ $1F00
ERR      equ $1F01
EXPECT   equ $1F02
LOOPS    equ $1F03
BANK     equ $6000

        org $0000
        di
        ld sp,$1F00
        xor a
        ld (ERR),a
        ld (LOOPS),a
        ld b,9                  ; bank 0: nine zeroes
.bank:  ld (BANK),a
        djnz .bank
        ld a,$5A
        ld (STATE),a
loop:   ld hl,$8400
        ld b,0
        xor a
.sum:   add a,(hl)
        inc hl
        djnz .sum
        ld c,a
        ld a,(EXPECT)
        cp c
        jr z,.ok
        ld a,1
        ld (ERR),a
.ok:    ld a,(LOOPS)
        inc a
        ld (LOOPS),a
        jr loop
