; Author: Kyle D. Gilsdorf
; --------------------------------------------------------------------------------------
; Mega Drive Gate 3 Z80 program (self-written; assembled with sw/z80asm.py). The 68000
; program sw/md_gate3.s copies it to Z80 RAM at $0000, releases the Z80's reset, and
; drives it through a mailbox at the top of Z80 RAM:
;
;   $1F00  BOOT     incremented at every start (RAM survives a Z80 reset)
;   $1F01  STATE    $5A once running
;   $1F02  CMD      the 68000 writes a command; the Z80 clears it when done
;   $1F03  DONE     the Z80 writes the command it finished
;   $1F04  TA_POLLS timer A: status reads until its flag set (word, little-endian)
;   $1F06  TB_POLLS timer B: the same
;   $1F08  ERR      0, or the code of a check that failed here
;   $1F10  ECHO_IN  command 4 input; $1F11 ECHO_OUT = ECHO_IN + 1
;   $1000  RESULT   command 1 output: 4 bytes per bank
;
; Commands: 1 read through the bank window ($8000, $8001, $C123, $FFFF) for every bank
; in BANKTAB; 2 write through the window (work RAM at $FFF000) and to the PSG at $7F11;
; 3 run the YM2612's timers A and B to their flags; 4 echo.
; --------------------------------------------------------------------------------------

BOOT     equ $1F00
STATE    equ $1F01
CMD      equ $1F02
DONE     equ $1F03
TA_POLLS equ $1F04
TB_POLLS equ $1F06
ERR      equ $1F08
ECHO_IN  equ $1F10
ECHO_OUT equ $1F11
TABPTR   equ $1F20
RESPTR   equ $1F22
RESULT   equ $1000
YM_A0    equ $4000
YM_D0    equ $4001
BANKREG  equ $6000
PSG      equ $7F11

        org $0000
start:  di
        ld sp,$1F00
        im 1
        ld hl,BOOT
        inc (hl)
        ld a,$5A
        ld (STATE),a

main:   ld a,(CMD)
        or a
        jr z,main
        cp 1
        jp z,cmd_banks
        cp 2
        jp z,cmd_write
        cp 3
        jp z,cmd_timers
        cp 4
        jp z,cmd_echo
        ld a,$EE
        ld (ERR),a
done:   ld a,(CMD)
        ld (DONE),a
        xor a
        ld (CMD),a
        jr main

; Bank register from HL (9 bits), A15 first.
setbank:
        ld b,9
        ld de,BANKREG
.loop:  ld a,l
        ld (de),a
        srl h
        rr l
        djnz .loop
        ret

; 1: four bytes through the window for every bank in BANKTAB.
cmd_banks:
        ld hl,BANKTAB
        ld (TABPTR),hl
        ld hl,RESULT
        ld (RESPTR),hl
.next:  ld hl,(TABPTR)
        ld e,(hl)
        inc hl
        ld d,(hl)
        inc hl
        ld (TABPTR),hl
        ld a,d
        cp $FF
        jp z,done
        ex de,hl
        call setbank
        ld hl,(RESPTR)
        ld a,($8000)
        ld (hl),a
        inc hl
        ld a,($8001)
        ld (hl),a
        inc hl
        ld a,($C123)
        ld (hl),a
        inc hl
        ld a,($FFFF)
        ld (hl),a
        inc hl
        ld (RESPTR),hl
        jr .next

; 2: write work RAM through the window, read one byte back, and write the PSG.
cmd_write:
        ld hl,$01FF
        call setbank
        ld a,$11
        ld ($F000),a
        ld a,$22
        ld ($F001),a
        ld a,$33
        ld ($F002),a
        ld a,$44
        ld ($F003),a
        ld a,$9F
        ld (PSG),a
        ld a,($F001)
        cp $22
        jp z,done
        ld a,1
        ld (ERR),a
        jp done

; 3: timer A with N = 1020 (4 counts), then timer B with N = 254 (2 counts). Each
; flag must clear when its reset bit is written.
cmd_timers:
        ld a,$24
        ld (YM_A0),a
        ld a,$FF
        ld (YM_D0),a
        ld a,$25
        ld (YM_A0),a
        xor a
        ld (YM_D0),a
        ld a,$27
        ld (YM_A0),a
        ld a,$15                ; reset flag A, enable A, load A
        ld (YM_D0),a
        ld de,0
.pa:    inc de
        ld a,(YM_A0)
        and $01
        jr z,.pa
        ex de,hl
        ld (TA_POLLS),hl
        ld a,$15                ; reset flag A (the timer keeps running)
        ld (YM_D0),a
        ld a,(YM_A0)
        and $01
        jr z,.a_clear
        ld a,2
        ld (ERR),a
.a_clear:
        ld a,$10                ; stop A
        ld (YM_D0),a

        ld a,$26
        ld (YM_A0),a
        ld a,254
        ld (YM_D0),a
        ld a,$27
        ld (YM_A0),a
        ld a,$2A                ; reset flag B, enable B, load B
        ld (YM_D0),a
        ld de,0
.pb:    inc de
        ld a,(YM_A0)
        and $02
        jr z,.pb
        ex de,hl
        ld (TB_POLLS),hl
        ld a,$20                ; reset flag B, stop B
        ld (YM_D0),a
        ld a,(YM_A0)
        and $02
        jp z,done
        ld a,3
        ld (ERR),a
        jp done

; 4: echo.
cmd_echo:
        ld a,(ECHO_IN)
        inc a
        ld (ECHO_OUT),a
        jp done

; Banks for command 1 (the 68000 program holds the same list): each bank bit alone,
; then the top of the cartridge, two alternating patterns, work RAM, I/O, the VDP
; and the Z80's own space. $FFFF ends the list.
BANKTAB:
        dw $000, $001, $002, $004, $008, $010, $020, $040, $080, $100
        dw $07F, $155, $0AA, $1FF, $142, $180, $140
        dw $FFFF
