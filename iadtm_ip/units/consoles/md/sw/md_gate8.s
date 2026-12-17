; Author: Kyle D. Gilsdorf
;---------------------------------------------------------------------------------------
; Mega Drive Gate 8 cartridge test (self-written; see ../README.md): sound. The 68000
; plays the PSG, and a Z80 driver (sw/md_gate8_z80.asm) the YM2612. The checks of the
; sound itself are hvl/md_gate8_tb.sv's, which reads the bench port in unmapped space:
;   BENCH_TEST  W  the test now running (1-7); 8 = all done
;   BENCH_FAIL  W  a check failed: the test id ($EE: an unexpected exception)
;   BENCH_SHOT  W  measure sound n from here (n is the test id)
;
;   1  silence                      5  FM left, DAC right and PSG together
;   2  a PSG tone                   6  the Z80 and YM2612 held in reset: the PSG goes on
;   3  DAC samples paced by timer A 7  the busy bit, seen by the 68000
;   4  an FM tone on the left
; Registers: D7 = current test id.
;---------------------------------------------------------------------------------------

VCOUNT          equ     $FF0000         ; word: V-interrupts taken
VDP_CTRL        equ     $C00004
PSG             equ     $C00011
Z80             equ     $A00000
YM_A0           equ     Z80+$4000
YM_D0           equ     Z80+$4001
Z_CMD           equ     Z80+$1F00
Z_DONE          equ     Z80+$1F01
BUSREQ          equ     $A11100
ZRESET          equ     $A11200
BENCH_TEST      equ     $BFFFF0
BENCH_FAIL      equ     $BFFFF4
BENCH_SHOT      equ     $BFFFF8
STACK_TOP       equ     $00FFFE00
PASS_PC         equ     $000200
FAIL_PC         equ     $000210
TIMEOUT         equ     $FFFF           ; polls before a wait counts as failed

TEST    macro   ; id
        moveq   #\1,d7
        move.w  d7,(BENCH_TEST).l
        endm

SHOT    macro   ; frames to leave the bench
        move.w  d7,(BENCH_SHOT).l
        moveq   #\1,d0
        bsr.w   wait_vints
        endm

PSGW    macro   ; byte
        move.b  #\1,(PSG).l
        endm

;--- vectors ----------------------------------------------------------------------------
        org     $000000
        dc.l    STACK_TOP
        dc.l    start
        rept    28
        dc.l    exception               ; 2-29
        endr
        dc.l    int6                    ; 30: level 6 autovector (V-interrupt)
        rept    33
        dc.l    exception               ; 31-63
        endr

        org     $000100
        dc.b    "SEGA MEGA DRIVE "
        dc.b    "IADTM 2026.DEC  "
        dc.b    "MD GATE 8 TEST                                  "
        dc.b    "MD GATE 8 TEST                                  "

        org     PASS_PC
pass:   bra.s   pass

        org     FAIL_PC
failed: move.w  d7,(BENCH_FAIL).l
.hang:  bra.s   .hang
exception:
        move.w  #$EE,(BENCH_FAIL).l
.hang:  bra.s   .hang

int6:   addq.w  #1,(VCOUNT).l
        rte

;--- helpers ----------------------------------------------------------------------------
; Wait until D0 more V-interrupts have been taken.
wait_vints:
        add.w   (VCOUNT).l,d0
        move.l  #TIMEOUT*8,d6
.w:     cmp.w   (VCOUNT).l,d0
        beq.s   .ok
        subq.l  #1,d6
        bne.s   .w
        bra.w   failed
.ok:    rts

z80_get:
        move.w  #$0100,(BUSREQ).l
        move.w  #TIMEOUT,d6
.w:     btst    #0,(BUSREQ).l
        beq.s   .ok
        dbra    d6,.w
        bra.w   failed
.ok:    rts

z80_put:
        move.w  #$0000,(BUSREQ).l
        rts

; Give the Z80 command D0.
z80_cmd:
        bsr.s   z80_get
        move.b  #0,(Z_DONE).l
        move.b  d0,(Z_CMD).l
        bra.s   z80_put

; The Z80 must have finished command D0.
z80_done:
        bsr.s   z80_get
        cmp.b   (Z_DONE).l,d0
        bne.w   failed
        bra.s   z80_put

;--- tests ------------------------------------------------------------------------------
        org     $000400
start:
        move.w  #$2700,sr
        clr.w   (VCOUNT).l
        move.w  #$8004,(VDP_CTRL).l
        move.w  #$8124,(VDP_CTRL).l     ; V-interrupt on, display off, Mode 5
        PSGW    $9F
        PSGW    $BF
        PSGW    $DF
        PSGW    $FF
        move.w  #$0100,(BUSREQ).l       ; load the driver
        move.w  #$0100,(ZRESET).l
        lea     z80_prog,a0
        lea     Z80,a1
        move.w  #z80_end-z80_prog-1,d0
.load:  move.b  (a0)+,(a1)+
        dbra    d0,.load
        move.w  #$0000,(ZRESET).l
        nop
        nop
        nop
        nop
        move.w  #$0100,(ZRESET).l
        bsr.w   z80_put
        move.w  #$2500,sr
        moveq   #1,d0
        bsr.w   wait_vints

        ; 1: nothing plays.
        TEST    1
        SHOT    2

        ; 2: PSG tone 1, N = 254, full level.
        TEST    2
        PSGW    $8E
        PSGW    $0F
        PSGW    $90
        SHOT    2
        PSGW    $9F

        ; 3: DAC samples.
        TEST    3
        move.w  d7,(BENCH_SHOT).l
        moveq   #1,d0
        bsr.w   z80_cmd
        moveq   #2,d0
        bsr.w   wait_vints
        moveq   #1,d0
        bsr.w   z80_done

        ; 4: an FM tone.
        TEST    4
        moveq   #2,d0
        bsr.w   z80_cmd
        moveq   #1,d0
        bsr.w   wait_vints
        moveq   #2,d0
        bsr.w   z80_done
        SHOT    2

        ; 5: the same tone, DAC samples on the right, and PSG tone 1 again.
        TEST    5
        PSGW    $90
        move.w  d7,(BENCH_SHOT).l
        moveq   #3,d0
        bsr.w   z80_cmd
        moveq   #2,d0
        bsr.w   wait_vints
        moveq   #3,d0
        bsr.w   z80_done

        ; 6: the Z80's reset line stops the YM2612 too; the PSG keeps its tone.
        TEST    6
        move.w  #$0000,(ZRESET).l
        SHOT    2

        ; 7: released with the Z80's bus taken, the YM2612 is idle; busy follows a data
        ; write and clears by itself.
        TEST    7
        PSGW    $9F
        move.w  #$0100,(BUSREQ).l
        move.w  #$0100,(ZRESET).l
        bsr.w   z80_get
        tst.b   (YM_A0).l
        bne.w   failed
        move.b  #$2A,(YM_A0).l
        tst.b   (YM_A0).l
        bne.w   failed
        move.b  #$80,(YM_D0).l
        tst.b   (YM_A0).l
        bpl.w   failed
        move.w  #100,d5
.busy:  tst.b   (YM_A0).l
        bpl.s   .idle
        dbra    d5,.busy
        bra.w   failed
.idle:
        TEST    8
        move.w  #$2700,sr
        jmp     (PASS_PC).l

;--- data -------------------------------------------------------------------------------
        even
z80_prog:
        incbin  "sw/out/md_gate8_z80.bin"
z80_end:
        even
