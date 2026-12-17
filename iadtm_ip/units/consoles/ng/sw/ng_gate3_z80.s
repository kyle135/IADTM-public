; Author: Kyle D. Gilsdorf
;---------------------------------------------------------------------------------------
; Neo Geo Gate 3 M ROM test (self-written; see ../README.md): the Z80 side of the sound
; subsystem without sound. Assembled with SDCC's sdasz80 into the start of the 512 KiB
; M ROM; hvl/ng_gate3_tb.sv fills the rest of the M ROM with the byte pattern of
; hvl/ng_rom_model.sv, pattern(a) = a[7:0] ^ a[15:8] ^ a[18:16], which the bank checks
; below compute with the assembler.
;
; At reset the Z80 checks its RAM, every NEO-ZMC bank window through IN A,(n) and
; IN r,(C) and their port mirrors, and the YM2610 register read-back, then replies
; READY ($A5) to the 68000, or $E0 + the failed check. It then enables NMI and serves
; commands: the NMI handler stores the command, and the main loop runs it and replies.
;
;   Command   Action                                                 Reply
;   $20       timer A, N = 1000, three IRQs at $38                   $20
;   $21       timer B, N = 254, three IRQs at $38                    $21
;   $22       timer A without its enable: no flag; then the flag     $22
;             by polling, cleared by the reset bit
;   $30       disable NMI, reply, wait, enable NMI again (the        $30
;             command the 68000 sent meanwhile is then taken)
;   $40       write port $00 (clears the command), read it back      $40
;   $50       SSG tone A at period 1, level 15, for a while, then     $50
;             silence (Gate 8: the bench watches the SSG output)
;   $60       ADPCM-A channel 0 over V ROM $000000-$0000FF; wait     $60
;             for its end flag (status 1), reset it through $1C
;   $70       ADPCM-B over its ROM $000000-$0000FF at Delta-N $FFFF;  $70
;             wait for its end flag (status 1 D7), reset it
;   $90       FM: channel 1 (port A, right only) and channel 5 (port   $90
;             B, left only), algorithm 7, keyed on for a while, then
;             off; waits out the release (the bench watches the FM)
;   others    -                                                      the command, inverted
;---------------------------------------------------------------------------------------

        .area   CODE (ABS)

READY           = 0xA5
FAIL            = 0xE0
P_CMD           = 0x00          ; read: command; write: clear it
P_YM_A0         = 0x04          ; YM2610 port A address / status 0
P_YM_D0         = 0x05          ; YM2610 port A data
P_YM_A1         = 0x06          ; YM2610 port B address / status 1
P_YM_D1         = 0x07          ; YM2610 port B data
P_NMI_ON        = 0x08          ; write: enable NMI
P_NMI_OFF       = 0x18          ; write: disable NMI
P_REPLY         = 0x0C          ; write: reply to the 68000
RAM             = 0xF800
CMD             = 0xF800        ; last command (NMI handler)
CMD_FLAG        = 0xF801        ; nonzero: a command is waiting
IRQ_CNT         = 0xF802        ; timer IRQs taken
YM_MODE         = 0xF803        ; the value of $27 the IRQ handler keeps

; Select bank bk of a window through IN A,(n) on port p, then check the window's last
; byte against the pattern of its M ROM address, ((bk masked to the latch) x size) +
; size - 1. w: window base, size: window size, bits: latch width, id: failure code.
.macro  BANK_N  p, bk, w, size, bits, id
        ld      a,#bk
        in      a,(p)
        ld      a,(w + size - 1)
        za = (((bk) & ((1 << (bits)) - 1)) * (size)) + (size) - 1
        zx = (za ^ (za >> 8) ^ ((za >> 16) & 7)) & 0xFF
        cp      #zx
        ld      d,#id
        jp      nz,failed
.endm

; The same through IN r,(C), with the bank in B.
.macro  BANK_C  p, bk, w, size, bits, id
        ld      b,#bk
        ld      c,#p
        in      e,(c)
        ld      a,(w + size - 1)
        za = (((bk) & ((1 << (bits)) - 1)) * (size)) + (size) - 1
        zx = (za ^ (za >> 8) ^ ((za >> 16) & 7)) & 0xFF
        cp      #zx
        ld      d,#id
        jp      nz,failed
.endm

; Write YM2610 port B register r with v.
.macro  YMB     r, v
        ld      a,#r
        out     (P_YM_A1),a
        ld      a,#v
        out     (P_YM_D1),a
.endm

; Write YM2610 port A register r with v.
.macro  YMW     r, v
        ld      a,#r
        out     (P_YM_A0),a
        ld      a,#v
        out     (P_YM_D0),a
.endm

;--- vectors ----------------------------------------------------------------------------
        .org    0x0000
        di
        ld      sp,#0x0000              ; the stack grows down from $FFFF
        im      1
        jp      start

        .org    0x0038                  ; IM 1: YM2610 timer IRQ
        jp      irq

        .org    0x0066                  ; NMI: a command from the 68000
        jp      nmi

;--- boot checks ------------------------------------------------------------------------
        .org    0x0100
start:
        ; RAM: a byte at each end, then a walk over 256 bytes.
        ld      a,#0x5A
        ld      (RAM),a
        ld      a,#0xC3
        ld      (0xFFFF),a
        ld      a,(RAM)
        cp      #0x5A
        ld      d,#1
        jp      nz,failed
        ld      a,(0xFFFF)
        cp      #0xC3
        jp      nz,failed
        ld      hl,#RAM + 0x100
        ld      b,#0
1$:     ld      (hl),b
        inc     hl
        djnz    1$
        ld      hl,#RAM + 0x100
        ld      b,#0
2$:     ld      a,(hl)
        cp      b
        ld      d,#2
        jp      nz,failed
        inc     hl
        djnz    2$

        ; Window 0, $F000-$F7FF: 2 KiB banks, 8 bits, port $08 and mirrors.
        BANK_N  0x08, 0x01, 0xF000, 0x0800, 8, 3
        BANK_N  0x08, 0x80, 0xF000, 0x0800, 8, 3
        BANK_N  0x08, 0xFF, 0xF000, 0x0800, 8, 3
        BANK_N  0x38, 0x55, 0xF000, 0x0800, 8, 3
        BANK_C  0x08, 0xAA, 0xF000, 0x0800, 8, 4
        BANK_C  0xF8, 0x23, 0xF000, 0x0800, 8, 4
        ; Window 1, $E000-$EFFF: 4 KiB banks, 7 bits, port $09.
        BANK_N  0x09, 0x01, 0xE000, 0x1000, 7, 5
        BANK_N  0x09, 0x40, 0xE000, 0x1000, 7, 5
        BANK_N  0x09, 0xFF, 0xE000, 0x1000, 7, 5
        BANK_N  0x49, 0x2A, 0xE000, 0x1000, 7, 5
        BANK_C  0x09, 0x55, 0xE000, 0x1000, 7, 6
        BANK_C  0xD9, 0x7E, 0xE000, 0x1000, 7, 6
        ; Window 2, $C000-$DFFF: 8 KiB banks, 6 bits, port $0A.
        BANK_N  0x0A, 0x01, 0xC000, 0x2000, 6, 7
        BANK_N  0x0A, 0x20, 0xC000, 0x2000, 6, 7
        BANK_N  0x0A, 0xFF, 0xC000, 0x2000, 6, 7
        BANK_N  0x9A, 0x15, 0xC000, 0x2000, 6, 7
        BANK_C  0x0A, 0x2A, 0xC000, 0x2000, 6, 8
        BANK_C  0x6A, 0x33, 0xC000, 0x2000, 6, 8
        ; Window 3, $8000-$BFFF: 16 KiB banks, 5 bits, port $0B.
        BANK_N  0x0B, 0x02, 0x8000, 0x4000, 5, 9
        BANK_N  0x0B, 0x10, 0x8000, 0x4000, 5, 9
        BANK_N  0x0B, 0xFF, 0x8000, 0x4000, 5, 9
        BANK_N  0xEB, 0x0A, 0x8000, 0x4000, 5, 9
        BANK_C  0x0B, 0x15, 0x8000, 0x4000, 5, 10
        BANK_C  0x1B, 0x0F, 0x8000, 0x4000, 5, 10
        ; Each window again, now that the others have moved.
        BANK_N  0x08, 0x02, 0xF000, 0x0800, 8, 11
        BANK_N  0x09, 0x03, 0xE000, 0x1000, 7, 11
        BANK_N  0x0A, 0x04, 0xC000, 0x2000, 6, 11
        BANK_N  0x0B, 0x05, 0x8000, 0x4000, 5, 11

        ; YM2610: status reads 0; SSG registers read back; others read 0.
        in      a,(P_YM_A0)
        or      a
        ld      d,#12
        jp      nz,failed
        in      a,(P_YM_A1)
        or      a
        jp      nz,failed
        YMW     0x00, 0x5A
        YMW     0x0F, 0xA5
        YMW     0x24, 0x77
        ld      a,#0x00
        out     (P_YM_A0),a
        in      a,(P_YM_D0)
        cp      #0x5A
        ld      d,#13
        jp      nz,failed
        ld      a,#0x0F
        out     (P_YM_A0),a
        in      a,(P_YM_D0)
        cp      #0xA5
        jp      nz,failed
        ld      a,#0x24
        out     (P_YM_A0),a
        in      a,(P_YM_D0)
        or      a
        jp      nz,failed
        ld      a,#0x01                 ; a port B write must not reach port A
        out     (P_YM_A1),a
        ld      a,#0x99
        out     (P_YM_D1),a
        ld      a,#0x01
        out     (P_YM_A0),a
        in      a,(P_YM_D0)
        or      a
        jp      nz,failed

        ; Ready: clear the command state, enable NMI, reply.
        xor     a
        ld      (CMD_FLAG),a
        ld      (IRQ_CNT),a
        out     (P_NMI_ON),a
        ld      a,#READY
        out     (P_REPLY),a

;--- main loop: wait for a command, run it --------------------------------------------
; Busy loops, not HALT: a command arriving between a check and a HALT would be missed.
main:   ld      a,(CMD_FLAG)
        or      a
        jr      z,main
        xor     a
        ld      (CMD_FLAG),a
        ld      a,(CMD)
        cp      #0x20
        jp      z,c_timer_a
        cp      #0x21
        jp      z,c_timer_b
        cp      #0x22
        jp      z,c_timer_poll
        cp      #0x30
        jp      z,c_nmi_gate
        cp      #0x40
        jp      z,c_cmd_clear
        cp      #0x50
        jp      z,c_ssg_tone
        cp      #0x60
        jp      z,c_adpcma
        cp      #0x70
        jp      z,c_adpcmb
        cp      #0x90
        jp      z,c_fm
        cpl
reply:  out     (P_REPLY),a
        jr      main

;--- $20, $21: a timer's IRQs at $38 ---------------------------------------------------
c_timer_a:
        YMW     0x24, 0xFA              ; N = 1000 = $3E8: bits 9-2
        YMW     0x25, 0x00              ; bits 1-0
        ld      a,#0x15                 ; reset flag A, enable A, load A
        jr      timer_run
c_timer_b:
        YMW     0x26, 254
        ld      a,#0x2A                 ; reset flag B, enable B, load B
timer_run:
        ld      (YM_MODE),a
        ld      b,a
        xor     a
        ld      (IRQ_CNT),a
        ld      a,#0x27
        out     (P_YM_A0),a
        ld      a,b
        out     (P_YM_D0),a
        ei
1$:     ld      a,(IRQ_CNT)
        cp      #3
        jr      c,1$
        di
        YMW     0x27, 0x30              ; stop both, clear both flags
        in      a,(P_YM_A0)
        or      a
        ld      d,#14
        jp      nz,failed
        ld      a,(CMD)
        jp      reply

;--- $22: no flag without the enable; the flag by polling ------------------------------
c_timer_poll:
        YMW     0x24, 0xFF              ; N = 1020 = $3FC: 4 counts
        YMW     0x25, 0x00
        YMW     0x27, 0x01              ; load A, no enable
        ld      bc,#400                 ; several periods
1$:     dec     bc
        ld      a,b
        or      c
        jr      nz,1$
        in      a,(P_YM_A0)
        or      a
        ld      d,#15
        jp      nz,failed
        YMW     0x27, 0x05              ; enable A, keep it loaded
2$:     in      a,(P_YM_A0)
        and     #0x01
        jr      z,2$
        YMW     0x27, 0x10              ; reset flag A, stop
        in      a,(P_YM_A0)
        or      a
        ld      d,#16
        jp      nz,failed
        ld      a,(CMD)
        jp      reply

;--- $30: the NMI gate -----------------------------------------------------------------
c_nmi_gate:
        out     (P_NMI_OFF),a
        ld      a,(CMD)
        out     (P_REPLY),a             ; the 68000 now sends another command
        ld      bc,#300
1$:     dec     bc
        ld      a,b
        or      c
        jr      nz,1$
        ld      a,(CMD_FLAG)            ; no NMI while disabled
        or      a
        ld      d,#17
        jp      nz,failed
        out     (P_NMI_ON),a            ; the pending NMI is taken now
        jp      main

;--- $40: a write of port $00 clears the command ---------------------------------------
c_cmd_clear:
        out     (P_CMD),a
        in      a,(P_CMD)
        or      a
        ld      d,#18
        jp      nz,failed
        ld      a,#0x40
        jp      reply

;--- $50: an SSG tone ------------------------------------------------------------------
c_ssg_tone:
        YMW     0x00, 0x01              ; tone A period 1: 16 SSG clocks a cycle
        YMW     0x01, 0x00
        YMW     0x07, 0x3E              ; tone A only
        YMW     0x08, 0x0F              ; level 15
        ld      bc,#200
1$:     dec     bc
        ld      a,b
        or      c
        jr      nz,1$
        YMW     0x08, 0x00              ; silence
        ld      a,#0x50
        jp      reply

;--- $60: ADPCM-A channel 0 ------------------------------------------------------------
c_adpcma:
        in      a,(P_YM_A1)             ; no end flag yet
        or      a
        ld      d,#19
        jp      nz,failed
        YMB     0x10, 0x00              ; start $0000 x 256
        YMB     0x18, 0x00
        YMB     0x20, 0x00              ; end $0000 x 256 + 255
        YMB     0x28, 0x00
        YMB     0x08, 0xDF              ; both sides, level 31
        YMB     0x01, 0x3F              ; total level 63
        YMB     0x00, 0x01              ; key on channel 0
1$:     in      a,(P_YM_A1)             ; wait for the end flag
        and     #0x01
        jr      z,1$
        YMW     0x1C, 0x01              ; reset it (and mask)
        in      a,(P_YM_A1)
        and     #0x01
        ld      d,#20
        jp      nz,failed
        YMW     0x1C, 0x00              ; unmask
        ld      a,#0x60
        jp      reply

;--- $70: ADPCM-B -----------------------------------------------------------------------
c_adpcmb:
        YMW     0x12, 0x00              ; start $0000 x 256
        YMW     0x13, 0x00
        YMW     0x14, 0x00              ; end $0000 x 256 + 255
        YMW     0x15, 0x00
        YMW     0x19, 0xFF              ; Delta-N $FFFF: a nibble almost every sample
        YMW     0x1A, 0xFF
        YMW     0x11, 0xC0              ; both sides
        YMW     0x1B, 0xFF              ; full level
        YMW     0x10, 0x80              ; start
1$:     in      a,(P_YM_A1)             ; wait for the end flag
        and     #0x80
        jr      z,1$
        YMW     0x1C, 0x80              ; reset it (and mask)
        in      a,(P_YM_A1)
        and     #0x80
        ld      d,#21
        jp      nz,failed
        YMW     0x1C, 0x00              ; unmask
        ld      a,#0x70
        jp      reply

;--- $90: FM ----------------------------------------------------------------------------
; Channel 1 is port A offset 1, channel 5 port B offset 1: four operators each at
; multiple 1, TL 0, AR 31 and RR 15, algorithm 7 (all four to the output).
c_fm:
        YMW     0xB1, 0x07              ; algorithm 7, no feedback
        YMW     0xB5, 0x40              ; right only
        YMB     0xB1, 0x07
        YMB     0xB5, 0x80              ; left only
        .irp    s, 0x00, 0x04, 0x08, 0x0C
        YMW     0x31+s, 0x01            ; multiple 1
        YMW     0x41+s, 0x00            ; TL 0
        YMW     0x51+s, 0x1F            ; AR 31
        YMW     0x81+s, 0x0F            ; SL 0, RR 15
        YMB     0x31+s, 0x01
        YMB     0x41+s, 0x00
        YMB     0x51+s, 0x1F
        YMB     0x81+s, 0x0F
        .endm
        YMW     0xA5, 0x22              ; block 4, FNUM $269 (the latch, then A1)
        YMW     0xA1, 0x69
        YMB     0xA5, 0x1A              ; block 3, FNUM $200
        YMB     0xA1, 0x00
        YMW     0x28, 0xF1              ; key on channel 1
        YMW     0x28, 0xF5              ; key on channel 5
        ld      bc,#2000
1$:     dec     bc
        ld      a,b
        or      c
        jr      nz,1$
        YMW     0x28, 0x01              ; key off
        YMW     0x28, 0x05
        ld      bc,#1500                ; release: RR 15 reaches silence in ~350 samples
2$:     dec     bc
        ld      a,b
        or      c
        jr      nz,2$
        ld      a,#0x90
        jp      reply

;--- handlers ---------------------------------------------------------------------------
nmi:    push    af
        in      a,(P_CMD)               ; the command; clears the pending NMI
        ld      (CMD),a
        ld      a,#1
        ld      (CMD_FLAG),a
        pop     af
        retn

irq:    push    af
        push    bc
        ld      a,(IRQ_CNT)
        inc     a
        ld      (IRQ_CNT),a
        ld      a,(YM_MODE)
        or      #0x30                   ; clear both flags, keep the timer running
        ld      b,a
        ld      a,#0x27
        out     (P_YM_A0),a
        ld      a,b
        out     (P_YM_D0),a
        pop     bc
        pop     af
        ei
        reti

failed: di
        ld      a,#FAIL
        add     a,d
        out     (P_REPLY),a
1$:     halt
        jr      1$
