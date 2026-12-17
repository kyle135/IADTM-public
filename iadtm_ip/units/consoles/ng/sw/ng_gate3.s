; Author: Kyle D. Gilsdorf
;---------------------------------------------------------------------------------------
; Neo Geo Gate 3 system ROM test (self-written; see ../README.md): the 68000 side of the
; sound subsystem without sound. The Z80 runs sw/ng_gate3_z80.s from the M ROM; this
; program waits for its boot checks, then sends it commands through REG_SOUND and checks
; each reply. Built with mot_68000's vasm into a 128 KiB system ROM image and run by
; hvl/ng_gate3_tb.sv, which also checks both buses. The bench port sits in unmapped
; space:
;
;   BENCH_TEST  $FFFFF0  W  the test now running (1-13; 13 = all done)
;   BENCH_FAIL  $FFFFF4  W  a check failed: the test id ($EE: an unexpected exception)
;
; Registers: D7 = current test id, D1 = the reply SEND waits for.
;---------------------------------------------------------------------------------------

SROM            equ     $C00000
REG_DIPSW       equ     $300001
REG_SOUND       equ     $320000
BENCH_TEST      equ     $FFFFF0
BENCH_FAIL      equ     $FFFFF4
STACK_TOP       equ     $00110000
PASS_PC         equ     SROM+$100
FAIL_PC         equ     SROM+$180
READY           equ     $A5             ; the Z80 passed its boot checks
TIMEOUT         equ     40000           ; polls of REG_SOUND before giving up

;--- macros -----------------------------------------------------------------------------

TEST    macro   ; id
        moveq   #\1,d7
        move.w  d7,(BENCH_TEST).l
        endm

; Wait until the Z80's reply is \1.
REPLY   macro
        move.b  #\1,d1
        bsr.w   wait_reply
        endm

; Send command \1 and wait for reply \2.
SEND    macro
        move.b  #\1,(REG_SOUND).l
        REPLY   \2
        endm

;--- vectors (seen at $000000-$00007F while the BIOS vectors are mapped) -------------------
        org     SROM
        dc.l    STACK_TOP               ; 0: reset SSP
        dc.l    start                   ; 1: reset PC
        rept    30
        dc.l    exception
        endr

        org     PASS_PC
pass:   bra.s   pass

        org     FAIL_PC
failed: move.w  d7,(BENCH_FAIL).l
.hang:  bra.s   .hang
exception:
        move.w  #$EE,(BENCH_FAIL).l
.hang:  bra.s   .hang

; Poll REG_SOUND until it reads D1, kicking the watchdog; fail on a timeout.
wait_reply:
        move.l  #TIMEOUT,d0
.poll:  move.b  d0,(REG_DIPSW).l
        cmp.b   (REG_SOUND).l,d1
        beq.s   .done
        subq.l  #1,d0
        bne.s   .poll
        bra.w   failed
.done:  rts

;--- tests ------------------------------------------------------------------------------
        org     SROM+$400
start:
        move.w  #$2700,sr

;--- 1: the Z80 boots and passes its checks (RAM, banks, YM2610 read-back) ---------------
        TEST    1
        REPLY   READY

;--- 2: round trips: each command comes back inverted -----------------------------------
        TEST    2
        SEND    $01,$FE
        SEND    $02,$FD
        SEND    $55,$AA
        SEND    $AA,$55
        SEND    $7F,$80
        SEND    $80,$7F
        SEND    $00,$FF
        SEND    $FF,$00

;--- 3: a Z80 write of port $00 clears the command --------------------------------------
        TEST    3
        SEND    $40,$40

;--- 4: timer A IRQs, served at $38 ------------------------------------------------------
        TEST    4
        SEND    $20,$20

;--- 5: timer B IRQs ---------------------------------------------------------------------
        TEST    5
        SEND    $21,$21

;--- 6: no flag without the enable; the flag by polling ----------------------------------
        TEST    6
        SEND    $22,$22

;--- 7: the NMI gate: a command sent while NMI is disabled is taken when it is enabled ---
        TEST    7
        SEND    $30,$30
        SEND    $31,$CE

;--- 8: an SSG tone (Gate 8; the bench checks the SSG output) ---------------------------
        TEST    8
        SEND    $50,$50

;--- 9: ADPCM-A channel 0 to its end (Gate 8; the bench checks the V ROM reads) --------
        TEST    9
        SEND    $60,$60

;--- 10: ADPCM-B to its end (Gate 8; the bench checks the ROM reads) --------------------
        TEST    10
        SEND    $70,$70

;--- 11: FM on channels 1 and 5 (Gate 8; the bench checks the FM output) --------------
        TEST    11
        SEND    $90,$90

;--- 12: a last round trip after everything ---------------------------------------------
        TEST    12
        SEND    $3C,$C3

;--- done -------------------------------------------------------------------------------
        TEST    13
        jmp     (pass).l

;--- the last words of the 128 KiB image ------------------------------------------------
        org     SROM+$1FFFC
        dc.w    $E0D1,$E0D2
