; Author: Kyle D. Gilsdorf
;---------------------------------------------------------------------------------------
; Neo Geo Gate 2 system ROM test (self-written; see ../README.md): I/O, interrupts and
; the watchdog.
;
; Built with mot_68000's vasm into a 128 KiB system ROM image ($C00000-$C1FFFF) and run
; by hvl/ng_gate2_tb.sv, which builds ng with a 20,000-clock watchdog period. The bench
; models ng_io, ng_irq and the watchdog from the bus and checks them every bus cycle;
; this program checks what software can see. The bench port sits in unmapped space:
;
;   BENCH_TEST  $FFFFF0  W  the test now running (1-14; 14 = all done)
;   BENCH_FAIL  $FFFFF4  W  a check failed: the test id ($EE: an unexpected exception)
;   BENCH_IN0   $FFFFE0  W  joypad inputs: D15-D8 P1, D7-D0 P2 (active-low)
;   BENCH_IN1   $FFFFE2  W  D15-D8 REG_STATUS_A (D7-D0, once the Z80 reply, unused
;                           since Gate 3: the Z80 runs sw/ng_idle_z80.s and replies $00)
;   BENCH_IN2   $FFFFE4  W  D3-D0: P2 select, P2 start, P1 select, P1 start (active-low)
;   BENCH_IRQ   $FFFFE6  W  D0: pulse V-blank (level 1), D1: pulse the timer (level 2)
;
; Interrupt handlers append their level to D6 as a hex digit (D6 = $21: level 2, then
; level 1) and acknowledge it. TEST kicks the watchdog, so only the tests that mean to
; let it fire run longer than its period without a kick.
;
; Registers: D7 = current test id, D6 = interrupt log.
;---------------------------------------------------------------------------------------

SROM            equ     $C00000
WRAM            equ     $100000
REG_P1CNT       equ     $300000
REG_DIPSW       equ     $300001
REG_SOUND       equ     $320000
REG_STATUS_A    equ     $320001
REG_P2CNT       equ     $340000
REG_STATUS_B    equ     $380000
REG_POUTPUT     equ     $380001
REG_CRDBANK     equ     $380011
REG_SLOT        equ     $380021         ; MVS only: ignored
REG_LEDLATCHES  equ     $380031         ; MVS only: ignored
SYS             equ     $3A0000
REG_NOSHADOW    equ     $3A0001
REG_SWPBIOS     equ     $3A0003
REG_SHADOW      equ     $3A0011
REG_SWPROM      equ     $3A0013
REG_PALBANK0    equ     $3A001F
REG_IRQACK      equ     $3C000C
BENCH_TEST      equ     $FFFFF0
BENCH_FAIL      equ     $FFFFF4
BENCH_IN0       equ     $FFFFE0
BENCH_IN1       equ     $FFFFE2
BENCH_IN2       equ     $FFFFE4
BENCH_IRQ       equ     $FFFFE6
STACK_TOP       equ     $00110000
MARKER          equ     $10F000         ; 'WDOG' while the watchdog test runs
SURVIVOR        equ     $10F004         ; written before the watchdog reset
NEST            equ     $10F008         ; word: a handler raises the other level once
PASS_PC         equ     SROM+$100
FAIL_PC         equ     SROM+$180
IRQ_L1          equ     4               ; REG_IRQACK bits
IRQ_L2          equ     2
IRQ_L3          equ     1

;--- macros -----------------------------------------------------------------------------

TEST    macro   ; id
        moveq   #\1,d7
        move.w  d7,(BENCH_TEST).l
        move.b  d7,(REG_DIPSW).l        ; kick the watchdog
        endm

CHKW    macro   ; address, value
        cmp.w   #(\2)&$FFFF,(\1).l
        bne.w   failed
        endm

CHKB    macro   ; address, value
        cmp.b   #(\2)&$FF,(\1).l
        bne.w   failed
        endm

CHKL    macro   ; address, value
        cmp.l   #\2,(\1).l
        bne.w   failed
        endm

CHKLOG  macro   ; expected interrupt log
        cmp.l   #\1,d6
        bne.w   failed
        moveq   #0,d6
        endm

; Set the bench inputs and read every register back: p1, p2, status_a, and the select
; and start nibble. The Z80 reply is $00.
INPUTS  macro
        move.w  #((\1)<<8)|(\2),(BENCH_IN0).l
        move.w  #((\3)<<8),(BENCH_IN1).l
        move.w  #\4,(BENCH_IN2).l
        CHKW    REG_P1CNT,((\1)<<8)|$FF
        CHKW    REG_SOUND,(\3)
        CHKW    REG_P2CNT,((\2)<<8)|$FF
        CHKW    REG_STATUS_B,((($70|(\4))<<8)|$FF)
        CHKB    REG_DIPSW,$FF
        CHKB    REG_STATUS_A,\3
        CHKB    REG_SOUND,$00
        CHKB    REG_P1CNT,\1
        CHKW    $31ABCE,((\1)<<8)|$FF   ; mirrors
        CHKW    $33FFFE,(\3)
        CHKW    $35FFFE,((\2)<<8)|$FF
        CHKW    $39FF80,((($70|(\4))<<8)|$FF)
        CHKW    $360000,$FFFF
        endm

; Let pending interrupts in for a moment, with the mask at \1, then mask them again.
OPEN    macro   ; mask level
        move.w  #$2000|((\1)<<8),sr
        nop
        nop
        nop
        move.w  #$2700,sr
        endm

;--- vectors (seen at $000000-$00007F while the BIOS vectors are mapped) -------------------
        org     SROM
        dc.l    STACK_TOP               ; 0: reset SSP
        dc.l    start                   ; 1: reset PC
        rept    23
        dc.l    exception               ; 2-24, spurious interrupt included
        endr
        dc.l    irq1                    ; 25: level 1 autovector ($64), V-blank
        dc.l    irq2                    ; 26: level 2 autovector ($68), timer
        dc.l    irq3                    ; 27: level 3 autovector ($6C), after reset
        rept    4
        dc.l    exception               ; 28-31
        endr

        org     PASS_PC
pass:   bra.s   pass

        org     FAIL_PC
failed: move.w  d7,(BENCH_FAIL).l
.hang:  bra.s   .hang
exception:
        move.w  #$EE,(BENCH_FAIL).l
.hang:  bra.s   .hang

; With NEST set, the handler raises the other level and waits before it acknowledges
; its own: level 2 interrupts the level 1 handler, level 1 waits for the level 2 one.
irq1:   lsl.l   #4,d6
        addq.l  #1,d6
        tst.w   (NEST).l
        beq.s   .ack
        move.w  #0,(NEST).l
        move.w  #2,(BENCH_IRQ).l
        nop
        nop
        nop
.ack:   move.w  #IRQ_L1,(REG_IRQACK).l
        rte
irq2:   lsl.l   #4,d6
        addq.l  #2,d6
        tst.w   (NEST).l
        beq.s   .ack
        move.w  #0,(NEST).l
        move.w  #1,(BENCH_IRQ).l
        nop
        nop
        nop
        cmp.l   #$2,d6                  ; level 1 has not run inside this handler
        bne.w   failed
.ack:   move.w  #IRQ_L2,(REG_IRQACK).l
        rte
irq3:   lsl.l   #4,d6
        addq.l  #3,d6
        move.w  #IRQ_L3,(REG_IRQACK).l
        rte

;--- boot -------------------------------------------------------------------------------
        org     SROM+$400
start:
        move.w  #$2700,sr
        moveq   #0,d6
        cmp.l   #'WDOG',(MARKER).l
        beq.w   after_watchdog
        move.l  #0,(MARKER).l
        move.w  #0,(NEST).l

;--- 1: joypads and status, every register and its mirrors -------------------------------
        TEST    1
        INPUTS  $FF,$FF,$FF,$F
        INPUTS  $00,$00,$00,$0
        INPUTS  $FE,$7F,$A5,$E
        INPUTS  $81,$18,$3C,$5
        INPUTS  $5A,$A5,$0F,$A

;--- 2: REG_POUTPUT and REG_CRDBANK (the bench checks the outputs) ------------------------
        TEST    2
        move.b  #$2A,(REG_POUTPUT).l    ; P1 2, P2 5
        move.b  #$05,(REG_CRDBANK).l
        move.w  #$FF15,(REG_POUTPUT-1).l ; word write: D7-D0 is the register
        move.b  #$3F,($39FF81).l        ; a mirror of REG_POUTPUT
        move.b  #$07,($39FF91).l        ; a mirror of REG_CRDBANK
        move.b  #$00,(REG_STATUS_B).l   ; D15-D8 only: no register
        move.b  #$00,(REG_SLOT).l       ; MVS registers: ignored
        move.b  #$00,(REG_LEDLATCHES).l
        move.b  #$00,($340001).l        ; another range: ignored
        move.b  #$01,(REG_POUTPUT).l
        move.b  #$02,(REG_CRDBANK).l

;--- 3: REG_SOUND commands (the bench checks the strobes and bytes) -----------------------
        TEST    3
        move.b  #$11,(REG_SOUND).l
        move.b  #$22,($33FFFE).l        ; a mirror
        move.w  #$3399,(REG_SOUND).l    ; word: the command is D15-D8
        move.b  #$EE,(REG_STATUS_A).l   ; D7-D0 only: no command
        move.b  #$44,($320002).l

;--- 4: the system latch, all 16 addresses -----------------------------------------------
        TEST    4
        lea     (SYS+$11).l,a0          ; set bits 0-7, by odd byte
        moveq   #7,d0
.set:   move.b  d0,(a0)
        addq.l  #2,a0
        dbra    d0,.set
        lea     (SYS).l,a0              ; clear bits 0-7, by word
        moveq   #7,d0
.clr:   move.w  d0,(a0)+
        dbra    d0,.clr
        move.b  #0,(REG_SHADOW).l
        move.b  #0,(REG_PALBANK0).l
        move.b  #0,(SYS+$1A).l          ; bit 5 (REG_CRTFIX), by even byte
        CHKW    SYS,$FFFF               ; write-only
        CHKW    REG_PALBANK0-1,$FFFF
        move.b  #0,(REG_SWPROM).l       ; cartridge vectors, then back
        cmp.l   #STACK_TOP,($000000).l
        beq.w   failed
        move.b  #0,(REG_SWPBIOS).l
        CHKL    $000000,STACK_TOP

;--- 5: level 3, pending since reset -----------------------------------------------------
        TEST    5
        OPEN    0
        CHKLOG  $3
        OPEN    0                       ; acknowledged: not taken again
        CHKLOG  0

;--- 6: levels 1 and 2 alone -------------------------------------------------------------
        TEST    6
        move.w  #1,(BENCH_IRQ).l
        OPEN    0
        CHKLOG  $1
        move.w  #2,(BENCH_IRQ).l
        OPEN    0
        CHKLOG  $2
        OPEN    0
        CHKLOG  0

;--- 7: priority, level 2 before level 1 -------------------------------------------------
        TEST    7
        move.w  #3,(BENCH_IRQ).l
        OPEN    0
        CHKLOG  $21
        move.w  #1,(BENCH_IRQ).l
        move.w  #2,(BENCH_IRQ).l
        OPEN    0
        CHKLOG  $21

;--- 8: the 68000 mask against each level ------------------------------------------------
        TEST    8
        move.w  #3,(BENCH_IRQ).l
        OPEN    2                       ; mask 2: neither
        CHKLOG  0
        OPEN    1                       ; mask 1: level 2 only
        CHKLOG  $2
        OPEN    1
        CHKLOG  0
        OPEN    0                       ; level 1 still pending
        CHKLOG  $1

;--- 9: REG_IRQACK by bit and by byte lane -----------------------------------------------
        TEST    9
        move.w  #3,(BENCH_IRQ).l
        move.b  #IRQ_L2,(REG_IRQACK).l  ; even byte: the 68000 puts it on both halves
        OPEN    0
        CHKLOG  $1
        move.w  #3,(BENCH_IRQ).l
        move.b  #IRQ_L1,(REG_IRQACK+1).l ; odd byte
        OPEN    0
        CHKLOG  $2
        move.w  #3,(BENCH_IRQ).l
        move.w  #IRQ_L1|IRQ_L2,(REG_IRQACK).l
        OPEN    0
        CHKLOG  0
        move.w  #3,(BENCH_IRQ).l
        move.w  #$FFF8,(REG_IRQACK).l   ; no acknowledge bits
        move.w  #$FFFF,($3C000A).l      ; another LSPC register
        OPEN    0
        CHKLOG  $21

;--- 10: interrupts nest by level --------------------------------------------------------
        TEST    10
        move.w  #1,(NEST).l
        move.w  #1,(BENCH_IRQ).l
        OPEN    0                       ; level 2 inside the level 1 handler
        CHKLOG  $12
        move.w  #1,(NEST).l
        move.w  #2,(BENCH_IRQ).l
        OPEN    0                       ; level 1 after the level 2 handler
        CHKLOG  $21

;--- 11: kicked, the watchdog never fires (the bench checks there is no reset) ------------
        TEST    11
        move.w  #600,d0
.kick:  move.b  d0,(REG_DIPSW).l
        move.w  d0,(REG_P1CNT).l        ; word: kicks too
        move.b  d0,($31FFFF).l          ; a mirror
        dbra    d0,.kick

;--- 12: not kicked, it fires; writes with D15-D8 only and other ranges do not kick ------
        TEST    12
        move.l  #$5EED1234,(SURVIVOR).l
        move.b  #0,(REG_SWPROM).l       ; state the reset must clear
        move.b  #0,(REG_SHADOW).l
        move.b  #0,(REG_PALBANK0).l
        move.b  #$3F,(REG_POUTPUT).l
        move.b  #$07,(REG_CRDBANK).l
        move.w  #3,(BENCH_IRQ).l        ; levels 1 and 2 pending, masked
        move.l  #'WDOG',(MARKER).l
        move.b  #0,(REG_DIPSW).l        ; the last kick
.wait:  move.b  d0,(REG_P1CNT).l        ; D15-D8 only
        move.b  d0,(REG_STATUS_A).l     ; D7-D0 in another range
        move.b  d0,($340001).l
        move.b  d0,(REG_POUTPUT).l
        addq.w  #1,d0
        bra.s   .wait                   ; the watchdog resets the system from here

;--- 13: after the watchdog reset --------------------------------------------------------
after_watchdog:
        TEST    13
        move.l  #0,(MARKER).l
        CHKL    SURVIVOR,$5EED1234      ; work RAM keeps its contents
        CHKL    $000000,STACK_TOP       ; BIOS vectors again
        OPEN    0                       ; only level 3 is pending
        CHKLOG  $3
        INPUTS  $C3,$3C,$99,$9

;--- done -------------------------------------------------------------------------------
        TEST    14
        jmp     (pass).l

;--- the last words of the 128 KiB image ------------------------------------------------
        org     SROM+$1FFFC
        dc.w    $E0D1,$E0D2
