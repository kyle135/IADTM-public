; Author: Kyle D. Gilsdorf
;---------------------------------------------------------------------------------------
; Mega Drive Gate 3 cartridge test (self-written; see ../README.md): the Z80 subsystem.
; The 68000 takes the Z80 bus, loads sw/md_gate3_z80.asm (assembled by sw/z80asm.py and
; included below) into Z80 RAM, releases the Z80, and drives it through the mailbox
; that program describes. The 68000 checks the Z80's results against its own reads.
;
; hvl/md_gate3_tb.sv runs it and reads the bench port in unmapped space:
;   BENCH_TEST  W  the test now running (1-10; 10 = all done)
;   BENCH_FAIL  W  a check failed: the test id ($EE: an unexpected exception)
;
; Registers: D7 = current test id; A5 = Z80 space base.
;---------------------------------------------------------------------------------------

WRAM            equ     $FF0000
Z80             equ     $A00000
Z_BOOT          equ     Z80+$1F00
Z_STATE         equ     Z80+$1F01
Z_CMD           equ     Z80+$1F02
Z_DONE          equ     Z80+$1F03
Z_TA_POLLS      equ     Z80+$1F04
Z_TB_POLLS      equ     Z80+$1F06
Z_ERR           equ     Z80+$1F08
Z_ECHO_IN       equ     Z80+$1F10
Z_ECHO_OUT      equ     Z80+$1F11
Z_RESULT        equ     Z80+$1000
YM_A0           equ     Z80+$4000
YM_D0           equ     Z80+$4001
BUSREQ          equ     $A11100
ZRESET          equ     $A11200
BENCH_TEST      equ     $BFFFF0
BENCH_FAIL      equ     $BFFFF4
STACK_TOP       equ     $00FFFE00       ; below the work RAM the Z80 reads at $FFFFxx
PASS_PC         equ     $000200
FAIL_PC         equ     $000210
TIMEOUT         equ     20000           ; polls before a wait counts as failed

;--- macros -----------------------------------------------------------------------------

TEST    macro   ; id
        moveq   #\1,d7
        move.w  d7,(BENCH_TEST).l
        endm

CHKB    macro   ; address, value
        cmp.b   #(\2)&$FF,(\1).l
        bne.w   failed
        endm

CHKW    macro   ; address, value
        cmp.w   #(\2)&$FFFF,(\1).l
        bne.w   failed
        endm

;--- vectors ----------------------------------------------------------------------------
        org     $000000
        dc.l    STACK_TOP
        dc.l    start
        rept    62
        dc.l    exception
        endr

        org     $000100
        dc.b    "SEGA MEGA DRIVE "
        dc.b    "IADTM 2026.DEC  "
        dc.b    "MD GATE 3 TEST                                  "
        dc.b    "MD GATE 3 TEST                                  "

        org     PASS_PC
pass:   bra.s   pass

        org     FAIL_PC
failed: move.w  d7,(BENCH_FAIL).l
.hang:  bra.s   .hang
exception:
        move.w  #$EE,(BENCH_FAIL).l
.hang:  bra.s   .hang

;--- Z80 bus helpers --------------------------------------------------------------------
; Take the Z80 bus: set BUSREQ and wait until D8 of BUSREQ reads 0.
z80_get:
        move.w  #$0100,(BUSREQ).l
        move.w  #TIMEOUT,d6
.w:     btst    #0,(BUSREQ).l
        beq.s   .ok
        dbra    d6,.w
        bra.w   failed
.ok:    rts

; Give the Z80 bus back.
z80_put:
        move.w  #$0000,(BUSREQ).l
        rts

; Run Z80 command D0: clear DONE, write CMD, then poll DONE (taking the bus for each
; look) until it equals D0, and check ERR.
z80_cmd:
        bsr.s   z80_get
        move.b  #0,(Z_DONE).l
        move.b  d0,(Z_CMD).l
        bsr.s   z80_put
        move.w  #TIMEOUT,d5
.poll:  bsr.s   z80_get
        move.b  (Z_DONE).l,d1
        bsr.s   z80_put
        cmp.b   d0,d1
        beq.s   .done
        dbra    d5,.poll
        bra.w   failed
.done:  bsr.s   z80_get
        tst.b   (Z_ERR).l
        bne.w   failed
        bsr.s   z80_put
        rts

; Wait until Z80 STATE reads $5A (the program started).
z80_wait_start:
        move.w  #TIMEOUT,d5
.poll:  bsr.s   z80_get
        move.b  (Z_STATE).l,d1
        bsr.s   z80_put
        cmp.b   #$5A,d1
        beq.s   .ok
        dbra    d5,.poll
        bra.w   failed
.ok:    rts

;--- tests ------------------------------------------------------------------------------
        org     $000400
start:
        move.w  #$2700,sr
        lea     Z80,a5

        ; 1: out of reset BUSREQ is clear (D8 = 1) and the Z80 is held in reset.
        TEST    1
        CHKW    BUSREQ,$0100
        CHKW    ZRESET,$0000

        ; 2: take the bus, check Z80 RAM, clear the mailbox, load the Z80 program.
        TEST    2
        bsr.w   z80_get
        move.b  #$C3,(Z80+$0123).l
        move.b  #$3C,(Z80+$1ABC).l
        CHKB    Z80+$0123,$C3
        CHKB    Z80+$1ABC,$3C
        lea     Z80+$1F00,a0
        moveq   #$7F,d0
.clr:   move.b  #0,(a0)+
        dbra    d0,.clr
        lea     z80_prog(pc),a0
        lea     Z80,a1
        move.w  #Z80_PROG_LEN-1,d0
.copy:  move.b  (a0)+,(a1)+
        dbra    d0,.copy
        lea     z80_prog(pc),a0         ; verify
        lea     Z80,a1
        move.w  #Z80_PROG_LEN-1,d0
.ver:   cmpm.b  (a0)+,(a1)+
        bne.w   failed
        dbra    d0,.ver

        ; 3: release the Z80's reset and its bus: it starts, counts one boot and says
        ; hello.
        TEST    3
        move.w  #$0100,(ZRESET).l
        bsr.w   z80_put
        bsr.w   z80_wait_start
        bsr.w   z80_get
        CHKB    Z_BOOT,1
        bsr.w   z80_put

        ; 4: the Z80 reads through the bank window for every bank in the table; each
        ; byte must match the 68000's own read of the same address. Work RAM first gets
        ; a pattern where the window will read it.
        TEST    4
        move.b  #$A1,($FF8000).l
        move.b  #$B2,($FF8001).l
        move.b  #$C3,($FFC123).l
        move.b  #$D4,($FFFFFF).l
        moveq   #1,d0
        bsr.w   z80_cmd
        bsr.w   z80_get
        lea     banktab(pc),a2
        lea     Z_RESULT,a3
.bank:  move.w  (a2)+,d2
        cmp.w   #$FFFF,d2
        beq.s   .banks_done
        moveq   #0,d3
        move.w  d2,d3
        moveq   #15,d4
        lsl.l   d4,d3                   ; 68000 address of the window's base
        move.l  d3,a0
        move.b  (a0),d1                 ; $8000
        cmp.b   (a3)+,d1
        bne.w   failed
        move.b  1(a0),d1                ; $8001
        cmp.b   (a3)+,d1
        bne.w   failed
        move.b  $4123(a0),d1            ; $C123
        cmp.b   (a3)+,d1
        bne.w   failed
        lea     $7FFF(a0),a1            ; $FFFF
        move.b  (a1),d1
        cmp.b   (a3)+,d1
        bne.w   failed
        bra.s   .bank
.banks_done:
        bsr.w   z80_put

        ; 5: the Z80 writes work RAM through the window (and the PSG through $7F11).
        TEST    5
        moveq   #2,d0
        bsr.w   z80_cmd
        CHKW    $FFF000,$1122
        CHKW    $FFF002,$3344

        ; 6: the Z80 runs the YM2612's timers to their flags: timer A (4 counts of
        ; 1,008 master clocks) and timer B (2 counts of 16,128). A Z80 status poll
        ; takes about 570 master clocks, but this program's polling for DONE stops
        ; the Z80 often, so the counts only show the flags came, timer B's later than
        ; timer A's; md_gate3_tb measures the periods exactly.
        TEST    6
        moveq   #3,d0
        bsr.w   z80_cmd
        bsr.w   z80_get
        move.b  (Z_TA_POLLS+1).l,d1     ; little-endian word
        lsl.w   #8,d1
        move.b  (Z_TA_POLLS).l,d1
        move.w  d1,d2                   ; timer A polls
        beq.w   failed
        cmp.w   #12,d1
        bhi.w   failed
        move.b  (Z_TB_POLLS+1).l,d1
        lsl.w   #8,d1
        move.b  (Z_TB_POLLS).l,d1
        cmp.w   d2,d1                   ; timer B: more polls than timer A
        bls.w   failed
        cmp.w   #80,d1
        bhi.w   failed
        bsr.w   z80_put

        ; 7: the 68000 runs timer A itself through Z80 space while it holds the bus.
        TEST    7
        bsr.w   z80_get
        move.b  #$24,(YM_A0).l
        move.b  #$FF,(YM_D0).l
        move.b  #$25,(YM_A0).l
        move.b  #$03,(YM_D0).l          ; N = 1023: one count
        move.b  #$27,(YM_A0).l
        move.b  #$15,(YM_D0).l
        move.w  #TIMEOUT,d5
.ta:    btst    #0,(YM_A0).l
        bne.s   .ta_set
        dbra    d5,.ta
        bra.w   failed
.ta_set:
        move.b  #$10,(YM_D0).l          ; clear the flag and stop
        CHKB    YM_A0,$80               ; busy, no flag
        move.w  #TIMEOUT,d5
.busy:  tst.b   (YM_A0).l
        dbpl    d5,.busy
        CHKB    YM_A0,$00
        bsr.w   z80_put

        ; 8: a round trip through Z80 RAM.
        TEST    8
        bsr.w   z80_get
        move.b  #$41,(Z_ECHO_IN).l
        bsr.w   z80_put
        moveq   #4,d0
        bsr.w   z80_cmd
        bsr.w   z80_get
        CHKB    Z_ECHO_OUT,$42
        bsr.w   z80_put

        ; 9: reset the Z80 mid-run: it starts again from $0000 (its RAM kept).
        TEST    9
        bsr.w   z80_get
        move.b  #0,(Z_STATE).l
        move.w  #$0000,(ZRESET).l
        bsr.w   z80_put
        moveq   #20,d0
.hold:  dbra    d0,.hold
        move.w  #$0100,(ZRESET).l
        bsr.w   z80_wait_start
        bsr.w   z80_get
        CHKB    Z_BOOT,2
        bsr.w   z80_put

        ; 10: done.
        TEST    10
        jmp     (PASS_PC).l

;--- data -------------------------------------------------------------------------------
banktab:                                ; the Z80 program's BANKTAB
        dc.w    $000,$001,$002,$004,$008,$010,$020,$040,$080,$100
        dc.w    $07F,$155,$0AA,$1FF,$142,$180,$140
        dc.w    $FFFF

        even
z80_prog:
        incbin  "sw/out/md_gate3_z80.bin"
z80_prog_end:
Z80_PROG_LEN    equ     z80_prog_end-z80_prog
        even
