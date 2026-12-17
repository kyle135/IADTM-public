; Author: Kyle D. Gilsdorf
; --------------------------------------------------------------------------------------
; Mega Drive Gate 4 Z80 program (self-written; assembled with sw/z80asm.py). The 68000
; program sw/md_gate4.s copies it to Z80 RAM at $0000 and releases the Z80's reset.
; It counts the VDP's V-interrupts on /INT (mode 1, $0038) and answers commands
; through a mailbox at the top of Z80 RAM:
;
;   $1F00  STATE    $5A once running, interrupts enabled
;   $1F01  INTS     /INT interrupts taken (byte, wraps)
;   $1F02  CMD      the 68000 writes a command; the Z80 clears it when done
;   $1F03  DONE     the Z80 writes the command it finished
;   $1F04  V0       command 1: the V counter through the window ($7F08)
;   $1F05  V1       the same, about 4,400 Z80 clocks (19 lines) later
;   $1F06  STAT_HI  command 1: the VDP status through the window ($7F04, $7F05)
;   $1F07  STAT_LO
;
; Commands: 1 read the V counter twice and the status; 2 write $9F, $BF, $DF, $FF to
; the PSG at $7F11 (silence all four channels).
; --------------------------------------------------------------------------------------

STATE    equ $1F00
INTS     equ $1F01
CMD      equ $1F02
DONE     equ $1F03
V0       equ $1F04
V1       equ $1F05
STAT_HI  equ $1F06
STAT_LO  equ $1F07
VDP_STAT equ $7F04
VDP_V    equ $7F08
PSG      equ $7F11

        org $0000
        di
        ld sp,$1F00
        im 1
        jp start

; /INT stays low for a whole line (228 Z80 clocks) and is level-sensitive, so the
; handler waits that out before it enables interrupts again (20 x 13 clocks).
        org $0038
vint:   push af
        push bc
        ld a,(INTS)
        inc a
        ld (INTS),a
        ld b,20
.hold:  djnz .hold
        pop bc
        pop af
        ei
        reti

start:  ld a,$5A
        ld (STATE),a
        ei
main:   ld a,(CMD)
        or a
        jr z,main
        cp 1
        jp z,cmd_hv
        cp 2
        jp z,cmd_psg
done:   ld a,(CMD)
        ld (DONE),a
        xor a
        ld (CMD),a
        jr main

; 1: the V counter twice, about 19 lines apart, and the status.
cmd_hv:
        ld a,(VDP_V)
        ld (V0),a
        ld b,0
.dly:   nop
        djnz .dly
        ld a,(VDP_V)
        ld (V1),a
        ld a,(VDP_STAT)
        ld (STAT_HI),a
        ld a,(VDP_STAT+1)
        ld (STAT_LO),a
        jp done

; 2: silence the PSG's four channels.
cmd_psg:
        ld a,$9F
        ld (PSG),a
        ld a,$BF
        ld (PSG),a
        ld a,$DF
        ld (PSG),a
        ld a,$FF
        ld (PSG),a
        jp done
