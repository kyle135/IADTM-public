; Author: Kyle D. Gilsdorf
;---------------------------------------------------------------------------------------
; Mega Drive Gate 5 cartridge test (self-written; see ../README.md): five screens drawn
; by the VDP's planes and window, each held for the bench to compare with the frame
; sw/md_gate5_gen.py draws. The screens' data, the raster screen's split code and the
; screen table come from the generator's sw/out/md_gate5_data.inc.
;
; hvl/md_gate5_tb.sv runs it and reads the bench port in unmapped space:
;   BENCH_TEST  W  the screen now set up, plus 1 (1-5); NSCREENS + 1 = all done
;   BENCH_FAIL  W  a wait timed out: the test id ($EE: an unexpected exception)
;   BENCH_SHOT  W  screen n is up: compare the next whole frame with frame n
;
; For each screen, from a V-interrupt: its registers (display off first), its blocks (8
; words at a time), the FIFO drained, display on, one V-interrupt, the shot, two V-interrupts (the frame after the shot is the one
; compared). On the raster screen the H-interrupt (after lines 110 and 221) runs
; raster_split1 then raster_split2, and the V-interrupt raster_restore.
; Registers: D7 = current test id.
;---------------------------------------------------------------------------------------

VCOUNT          equ     $FF0000         ; word: V-interrupts taken
RASTER          equ     $FF0002         ; word: nonzero while the raster screen is up
HSPLIT          equ     $FF0004         ; word: H-interrupts taken this frame
VDP_DATA        equ     $C00000
VDP_CTRL        equ     $C00004
BENCH_TEST      equ     $BFFFF0
BENCH_FAIL      equ     $BFFFF4
BENCH_SHOT      equ     $BFFFF8
STACK_TOP       equ     $00FFFE00
PASS_PC         equ     $000200
FAIL_PC         equ     $000210
TIMEOUT         equ     $FFFF           ; polls before a wait counts as failed

;--- vectors ----------------------------------------------------------------------------
        org     $000000
        dc.l    STACK_TOP
        dc.l    start
        rept    26
        dc.l    exception               ; 2-27
        endr
        dc.l    int4                    ; 28: level 4 autovector (H-interrupt)
        dc.l    exception               ; 29
        dc.l    int6                    ; 30: level 6 autovector (V-interrupt)
        rept    33
        dc.l    exception               ; 31-63
        endr

        org     $000100
        dc.b    "SEGA MEGA DRIVE "
        dc.b    "IADTM 2026.DEC  "
        dc.b    "MD GATE 5 TEST                                  "
        dc.b    "MD GATE 5 TEST                                  "

        org     PASS_PC
pass:   bra.s   pass

        org     FAIL_PC
failed: move.w  d7,(BENCH_FAIL).l
.hang:  bra.s   .hang
exception:
        move.w  #$EE,(BENCH_FAIL).l
.hang:  bra.s   .hang

;--- handlers ---------------------------------------------------------------------------
int6:   addq.w  #1,(VCOUNT).l
        tst.w   (RASTER).l
        beq.s   .out
        clr.w   (HSPLIT).l
        jsr     raster_restore
.out:   rte

int4:   tst.w   (RASTER).l
        beq.s   .out
        tst.w   (HSPLIT).l
        bne.s   .second
        jsr     raster_split1
        bra.s   .count
.second:
        cmp.w   #1,(HSPLIT).l
        bne.s   .out
        jsr     raster_split2
.count: addq.w  #1,(HSPLIT).l
.out:   rte

;--- helpers ----------------------------------------------------------------------------
; Wait until D0 more V-interrupts have been taken.
wait_vints:
        add.w   (VCOUNT).l,d0
        move.l  #TIMEOUT*4,d6
.w:     cmp.w   (VCOUNT).l,d0
        beq.s   .ok
        subq.l  #1,d6
        bne.s   .w
        bra.w   failed
.ok:    rts

; Write the register words at A0 (ending with 0).
set_regs:
        move.w  (a0)+,d0
        beq.s   .done
        move.w  d0,(VDP_CTRL).l
        bra.s   set_regs
.done:  rts

; Write the blocks at A0: {command long, 8-word groups - 1, words}, ending with a 0
; command.
set_blocks:
        lea     VDP_DATA,a1
.block: move.l  (a0)+,d0
        beq.s   .done
        move.l  d0,(VDP_CTRL).l
        move.w  (a0)+,d1
.grp:   move.l  (a0)+,(a1)
        move.l  (a0)+,(a1)
        move.l  (a0)+,(a1)
        move.l  (a0)+,(a1)
        dbra    d1,.grp
        bra.s   .block
.done:  rts

;--- main -------------------------------------------------------------------------------
        org     $000400
start:
        move.w  #$2700,sr
        clr.w   (VCOUNT).l
        clr.w   (RASTER).l
        clr.w   (HSPLIT).l
        move.w  #$8124,(VDP_CTRL).l     ; display off, V-interrupt on, Mode 5
        move.w  #$2500,sr               ; V-interrupts only
        moveq   #0,d5                   ; screen
.screen:
        move.w  d5,d7
        addq.w  #1,d7
        move.w  d7,(BENCH_TEST).l
        moveq   #1,d0                   ; set up just after a V-interrupt
        bsr.w   wait_vints
        lea     screen_table,a2
        move.w  d5,d0
        lsl.w   #3,d0
        move.l  0(a2,d0.w),a0
        bsr.w   set_regs                ; display off first
        lea     screen_table,a2
        move.w  d5,d0
        lsl.w   #3,d0
        move.l  4(a2,d0.w),a0
        bsr.w   set_blocks
        move.w  #TIMEOUT,d6             ; wait for the FIFO to drain
.drain: btst    #1,(VDP_CTRL).l         ; D9: EMPTY
        bne.s   .empty
        dbra    d6,.drain
        bra.w   failed
.empty: move.w  #DISPLAY_ON,(VDP_CTRL).l
        cmp.w   #RASTER_SCREEN,d5
        bne.s   .shoot
        move.w  #1,(RASTER).l
        move.w  #$2300,sr               ; and H-interrupts
.shoot: moveq   #1,d0
        bsr.w   wait_vints
        move.w  d5,(BENCH_SHOT).l
        moveq   #2,d0
        bsr.w   wait_vints
        move.w  #$2500,sr
        clr.w   (RASTER).l
        addq.w  #1,d5
        cmp.w   #NSCREENS,d5
        bne.w   .screen
        move.w  #NSCREENS+1,(BENCH_TEST).l
        move.w  #$2700,sr
        jmp     (PASS_PC).l

;--- data -------------------------------------------------------------------------------
        even
        include "sw/out/md_gate5_data.inc"
