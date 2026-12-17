; Author: Kyle D. Gilsdorf
;---------------------------------------------------------------------------------------
; Mega Drive Gate 2 cartridge test (self-written; see ../README.md): the version
; register, a 3-button pad on port 1, a 6-button pad on port 2, ports with no pad, and
; the three interrupt levels through md_irq. Since Gate 4 the V- and H-interrupts and
; the enables are the VDP's (md_vdp): register 1 bit 5 enables V, register 0 bit 4 H
; (register 10 = 150 gives one H-interrupt a frame, after line 150), register 11
; bit 3 the external interrupt.
;
; hvl/md_gate2_tb.sv runs it and stands in for the controllers and a light gun through
; a bench port in unmapped space:
;
;   BENCH_TEST   W  the test now running (1-10; 10 = all done)
;   BENCH_FAIL   W  a check failed: the test id ($EE: an unexpected exception)
;   BENCH_IRQ    W  bit 6: hold port 2's TH pin low (a light gun), else release it
;   BENCH_PAD1   W  port 1 buttons, {MODE,X,Y,Z,START,A,C,B,RIGHT,LEFT,DOWN,UP}, 1 = pressed
;   BENCH_PAD2   W  port 2 buttons
;   BENCH_TYPES  W  bits 1-0 port 1, bits 5-4 port 2: 0 none, 1 3-button, 2 6-button
;                   (out of reset: port 1 3-button, port 2 6-button)
;
; The autovector handlers for levels 2, 4 and 6 append their level to a byte log in
; work RAM (LOG_PTR points past the last entry). Registers: D7 = current test id.
;---------------------------------------------------------------------------------------

WRAM            equ     $FF0000
LOG_PTR         equ     $FF0000         ; long: next free log byte
LOG_BASE        equ     $FF0010
IO              equ     $A10000
VERSION         equ     IO+$01
DATA1           equ     IO+$03
DATA2           equ     IO+$05
DATA3           equ     IO+$07
CTRL1           equ     IO+$09
CTRL2           equ     IO+$0B
CTRL3           equ     IO+$0D
BENCH_TEST      equ     $BFFFF0
BENCH_FAIL      equ     $BFFFF4
BENCH_IRQ       equ     $BFFFF6
BENCH_PAD1      equ     $BFFFF8
BENCH_PAD2      equ     $BFFFFA
BENCH_TYPES     equ     $BFFFFC
STACK_TOP       equ     $01000000
VDP_CTRL        equ     $C00004
VDP_STAT_LO     equ     $C00005         ; status D7-D0 (D7 = F, V-interrupt pending)
VDP_V           equ     $C00008         ; HV counter: V
WAIT_POLLS      equ     $FFFF           ; polls (about 17 frames) before a wait fails
PASS_PC         equ     $000200
FAIL_PC         equ     $000210

TH2_LOW         equ     $40
R0_H_OFF        equ     $8004           ; register 0: H-interrupt disabled
R0_H_ON         equ     $8014           ;             enabled
R1_V_OFF        equ     $8144           ; register 1: display on, Mode 5, V disabled
R1_V_ON         equ     $8164           ;             V enabled
R10_150         equ     $8A96           ; register 10: one H-interrupt a frame
R11_EXT_OFF     equ     $8B00           ; register 11: external interrupt disabled
R11_EXT_ON      equ     $8B08           ;              enabled

;--- macros -----------------------------------------------------------------------------

TEST    macro   ; id
        moveq   #\1,d7
        move.w  d7,(BENCH_TEST).l
        endm

CHKB    macro   ; address, value
        cmp.b   #(\2)&$FF,(\1).l
        bne.w   failed
        endm

IRQ     macro   ; bench light-gun command
        move.w  #\1,(BENCH_IRQ).l
        endm

VREG    macro   ; VDP register word
        move.w  #\1,(VDP_CTRL).l
        endm

; The log holds exactly the levels given (0 to 2 of them).
LOG0    macro
        cmp.l   #LOG_BASE,(LOG_PTR).l
        bne.w   failed
        endm
LOG1    macro   ; level
        cmp.l   #LOG_BASE+1,(LOG_PTR).l
        bne.w   failed
        cmp.b   #\1,(LOG_BASE).l
        bne.w   failed
        endm
LOG2    macro   ; first, second
        cmp.l   #LOG_BASE+2,(LOG_PTR).l
        bne.w   failed
        cmp.b   #\1,(LOG_BASE).l
        bne.w   failed
        cmp.b   #\2,(LOG_BASE+1).l
        bne.w   failed
        endm

;--- vectors -------------------------------------------------------------------------------
        org     $000000
        dc.l    STACK_TOP               ; 0: reset SSP
        dc.l    start                   ; 1: reset PC
        rept    24
        dc.l    exception               ; 2-25: faults, traps, spurious, level 1
        endr
        dc.l    int2                    ; 26: level 2 autovector (external / TH)
        dc.l    exception               ; 27: level 3
        dc.l    int4                    ; 28: level 4 autovector (H-interrupt)
        dc.l    exception               ; 29: level 5
        dc.l    int6                    ; 30: level 6 autovector (V-interrupt)
        dc.l    exception               ; 31: level 7
        rept    32
        dc.l    exception               ; 32-63: TRAP #n and reserved
        endr

;--- header ---------------------------------------------------------------------------
        org     $000100
        dc.b    "SEGA MEGA DRIVE "
        dc.b    "IADTM 2026.DEC  "
        dc.b    "MD GATE 2 TEST                                  "
        dc.b    "MD GATE 2 TEST                                  "

        org     PASS_PC
pass:   bra.s   pass

        org     FAIL_PC
failed: move.w  d7,(BENCH_FAIL).l
.hang:  bra.s   .hang
exception:
        move.w  #$EE,(BENCH_FAIL).l
.hang:  bra.s   .hang

;--- interrupt handlers -----------------------------------------------------------------
int2:   move.l  d0,-(sp)
        moveq   #2,d0
        bra.s   record
int4:   move.l  d0,-(sp)
        moveq   #4,d0
        bra.s   record
int6:   move.l  d0,-(sp)
        moveq   #6,d0
record: move.l  a0,-(sp)
        movea.l (LOG_PTR).l,a0
        move.b  d0,(a0)+
        move.l  a0,(LOG_PTR).l
        movea.l (sp)+,a0
        move.l  (sp)+,d0
        rte

log_clear:
        move.l  #LOG_BASE,(LOG_PTR).l
        rts

;--- expected pad reads, from the buttons in D0 (TH an output, data bit 7 = 0) ---------
; TH high: $40 | C B R L D U  (pins active-low: ~buttons[5:0])
exp_hi: move.w  d0,d1
        not.w   d1
        and.w   #$3F,d1
        or.w    #$40,d1
        rts
; TH low: START A 0 0 D U
exp_lo: move.w  d0,d1
        not.w   d1
        move.w  d1,d2
        lsr.w   #2,d2
        and.w   #$30,d2                 ; START, A
        and.w   #$03,d1                 ; DOWN, UP
        or.w    d2,d1
        rts
; 6-button, third TH low: START A 0 0 0 0
exp_lo3:
        bsr.s   exp_lo
        and.w   #$30,d1
        rts
; 6-button, fourth TH low: START A 1 1 1 1
exp_lo4:
        bsr.s   exp_lo3
        or.w    #$0F,d1
        rts
; 6-button, third TH high: $40 | C B MODE X Y Z
exp_hi3:
        move.w  d0,d1
        not.w   d1
        move.w  d1,d2
        lsr.w   #8,d2
        and.w   #$0F,d2                 ; MODE X Y Z
        and.w   #$30,d1                 ; C B
        or.w    d2,d1
        or.w    #$40,d1
        rts

; Compare port 2's data register with D1.
port2_is:   cmp.b   (DATA2).l,d1
        bne.w   failed
        rts

; Wait well past the 6-button timeout (1.5 ms is about 11,500 CPU clocks).
timeout:
        move.w  #2000,d5
.w:     dbra    d5,.w
        rts

;--- tests ------------------------------------------------------------------------------
        org     $000400
start:
        move.w  #$2700,sr
        bsr.w   log_clear

        ; 1: the version register: export, NTSC, no expansion unit, version 0.
        TEST    1
        CHKB    VERSION,$A0
        cmp.w   #$A0A0,(IO).l
        bne.w   failed

        ; 2: 3-button pad on port 1, every button alone and some sets, TH high and low.
        TEST    2
        move.b  #$40,(DATA1).l
        move.b  #$40,(CTRL1).l          ; TH an output, high
        lea     buttons(pc),a1
        moveq   #NBUTTONS-1,d6
.pad3:  move.w  (a1)+,d0
        move.w  d0,(BENCH_PAD1).l
        move.b  #$40,(DATA1).l
        bsr.w   exp_hi
        cmp.b   (DATA1).l,d1
        bne.w   failed
        move.b  #$00,(DATA1).l
        bsr.w   exp_lo
        cmp.b   (DATA1).l,d1
        bne.w   failed
        dbra    d6,.pad3
        move.w  #0,(BENCH_PAD1).l

        ; 3: 6-button pad on port 2: the eight reads of the TH sequence, then the
        ; timeout, for several button sets.
        TEST    3
        move.b  #$40,(DATA2).l          ; data first, so TH stays high
        move.b  #$40,(CTRL2).l
        bsr.w   timeout
        lea     buttons6(pc),a1
        moveq   #NBUTTONS6-1,d6
.pad6:  move.w  (a1)+,d0
        move.w  d0,(BENCH_PAD2).l
        bsr.w   exp_hi                  ; phase 0
        bsr.w   port2_is
        moveq   #1,d4                   ; falls 1 and 2: the 3-button reads
.norm:  move.b  #$00,(DATA2).l
        bsr.w   exp_lo
        bsr.w   port2_is
        move.b  #$40,(DATA2).l
        bsr.w   exp_hi
        bsr.w   port2_is
        dbra    d4,.norm
        move.b  #$00,(DATA2).l          ; fall 3: the 6-button signature
        bsr.w   exp_lo3
        bsr.w   port2_is
        move.b  #$40,(DATA2).l          ; MODE X Y Z
        bsr.w   exp_hi3
        bsr.w   port2_is
        move.b  #$00,(DATA2).l          ; fall 4
        bsr.w   exp_lo4
        bsr.w   port2_is
        move.b  #$40,(DATA2).l
        bsr.w   exp_hi
        bsr.w   port2_is
        bsr.w   timeout
        dbra    d6,.pad6
        move.w  #0,(BENCH_PAD2).l

        ; 4: no controllers: the input pins read high on every port.
        TEST    4
        move.w  #$0000,(BENCH_TYPES).l
        move.w  #$0FFF,(BENCH_PAD1).l
        move.w  #$0FFF,(BENCH_PAD2).l
        move.b  #$00,(CTRL1).l
        move.b  #$00,(CTRL2).l
        CHKB    DATA1,$7F
        CHKB    DATA2,$7F
        CHKB    DATA3,$7F
        move.w  #$0021,(BENCH_TYPES).l  ; back to 3-button and 6-button
        move.w  #0,(BENCH_PAD1).l
        move.w  #0,(BENCH_PAD2).l

        ; 5: a V-interrupt waits for the mask, is taken once, and its acknowledge
        ; clears it.
        TEST    5
        bsr.w   log_clear
        VREG    R0_H_OFF
        VREG    R10_150
        VREG    R11_EXT_OFF
        VREG    R1_V_OFF
        bsr.w   wait_vpend
        VREG    R1_V_ON
        nop
        nop
        LOG0
        move.w  #$2500,sr               ; level 6 > mask 5
        nop
        nop
        LOG1    6
        move.w  #$2000,sr
        nop
        nop
        LOG1    6
        move.w  #$2700,sr

        ; 6: V and H together: V first; H follows once the V handler returns. Both
        ; are pending, disabled, from line 160 of the frame after a V-interrupt.
        TEST    6
        bsr.w   log_clear
        VREG    R1_V_OFF
        bsr.w   wait_vpend
        moveq   #-96,d0                 ; line 160 ($A0)
        bsr.w   wait_line
        VREG    R0_H_ON
        VREG    R1_V_ON
        nop
        move.w  #$2300,sr
        nop
        nop
        LOG2    6,4
        move.w  #$2700,sr
        VREG    R1_V_OFF
        VREG    R0_H_OFF

        ; 7: an H-interrupt waits while the mask is 4, and is taken at mask 3.
        TEST    7
        bsr.w   log_clear
        moveq   #-32,d0                 ; line 224, then line 160 of the next frame:
        bsr.w   wait_line               ; past a fresh H-interrupt
        moveq   #-96,d0
        bsr.w   wait_line
        VREG    R0_H_ON
        move.w  #$2400,sr
        nop
        nop
        LOG0
        move.w  #$2300,sr
        nop
        nop
        LOG1    4
        move.w  #$2700,sr
        VREG    R0_H_OFF

        ; 8: a V-interrupt with V disabled stays pending; enabling V takes it at once.
        TEST    8
        bsr.w   log_clear
        bsr.w   wait_vpend
        move.w  #$2000,sr
        nop
        nop
        LOG0
        VREG    R1_V_ON
        nop
        nop
        LOG1    6
        move.w  #$2700,sr
        VREG    R1_V_OFF

        ; 9: the TH interrupt: port 2's TH an input with its interrupt on, and a
        ; light gun pulling TH low, gives level 2 through IE2.
        TEST    9
        bsr.w   log_clear
        move.b  #$80,(CTRL2).l
        VREG    R11_EXT_ON
        move.w  #$2000,sr
        nop
        LOG0
        IRQ     TH2_LOW
        nop
        nop
        LOG1    2
        btst    #6,(DATA2).l            ; TH reads low while held
        bne.w   failed
        IRQ     0
        nop
        nop
        LOG1    2                       ; the rise is no interrupt
        move.w  #$2700,sr
        VREG    R11_EXT_OFF
        move.b  #$00,(CTRL2).l

        ; 10: done.
        TEST    10
        jmp     (PASS_PC).l

; Wait until the VDP's status shows a V-interrupt pending (F).
wait_vpend:
        move.w  #WAIT_POLLS,d6
.w:     btst    #7,(VDP_STAT_LO).l
        bne.s   .ok
        dbra    d6,.w
        bra.w   failed
.ok:    rts

; Wait until the V counter reads D0 (a byte).
wait_line:
        move.w  #WAIT_POLLS,d6
.w:     cmp.b   (VDP_V).l,d0
        beq.s   .ok
        dbra    d6,.w
        bra.w   failed
.ok:    rts

;--- button sets ------------------------------------------------------------------------
buttons:
        dc.w    $001,$002,$004,$008,$010,$020,$040,$080,$100,$200,$400,$800
        dc.w    $000,$FFF,$0FF,$F00,$5A5,$A5A,$0C3,$93C
NBUTTONS equ    (*-buttons)/2
buttons6:
        dc.w    $001,$010,$040,$080,$100,$200,$400,$800,$000,$FFF,$5A5,$A5A
NBUTTONS6 equ   (*-buttons6)/2
