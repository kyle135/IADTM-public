; Author: Kyle D. Gilsdorf
;---------------------------------------------------------------------------------------
; Neo Geo ZedBoard demo, Z80 side (self-written): the M ROM. At reset it starts a steady
; SSG tone on channel A (440 Hz, level 15) and enables NMI. Each 68000 command (REG_SOUND)
; arrives by NMI and sets the tone:
;   1: 440 Hz   2: 554 Hz   3: 659 Hz   4: silence   others: ignored
; The SSG runs at 2 MHz (the YM2610's 8 MHz / 4): period = 2,000,000 / 16 / f.
; Assembled with SDCC's sdasz80 and linked with sdldz80, as the core's Z80 tests are.
;---------------------------------------------------------------------------------------

        .area   CODE (ABS)

P_CMD           = 0x00          ; read: the 68000's command
P_YM_A0         = 0x04          ; YM2610 port A address
P_YM_D0         = 0x05          ; YM2610 port A data
P_NMI_ON        = 0x08          ; write: enable NMI
P_REPLY         = 0x0C          ; write: reply to the 68000

.macro  YMW     r, v
        ld      a,#r
        out     (P_YM_A0),a
        ld      a,#v
        out     (P_YM_D0),a
.endm

        .org    0x0000
        di
        jp      start

        .org    0x0038                  ; IM 1: not used
        ei
        reti

        .org    0x0066                  ; NMI: a command
        jp      nmi

        .org    0x0100
start:  ld      sp,#0xFFFC
        im      1
        YMW     0x07, 0x3E              ; mixer: tone A only
        ld      hl,#284                 ; 440 Hz
        call    tone
        YMW     0x08, 0x0F              ; level 15
        out     (P_NMI_ON),a
idle:   jr      idle

; Tone A's period: HL
tone:   ld      a,#0x00
        out     (P_YM_A0),a
        ld      a,l
        out     (P_YM_D0),a
        ld      a,#0x01
        out     (P_YM_A0),a
        ld      a,h
        out     (P_YM_D0),a
        ret

nmi:    push    af
        push    hl
        in      a,(P_CMD)
        out     (P_REPLY),a
        cp      #1
        jr      nz,1$
        ld      hl,#284
        jr      5$
1$:     cp      #2
        jr      nz,2$
        ld      hl,#226
        jr      5$
2$:     cp      #3
        jr      nz,3$
        ld      hl,#190
        jr      5$
3$:     cp      #4
        jr      nz,6$
        YMW     0x08, 0x00              ; silence
        jr      6$
5$:     call    tone
        YMW     0x08, 0x0F
6$:     pop     hl
        pop     af
        retn
