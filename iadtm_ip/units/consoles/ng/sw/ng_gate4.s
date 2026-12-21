; Author: Kyle D. Gilsdorf
;---------------------------------------------------------------------------------------
; Neo Geo Gate 4 system ROM test (self-written; see ../README.md): the LSPC registers,
; VRAM, raster counter, timer and V-blank interrupts, auto-animation, and the palette
; banks. Built with mot_68000's vasm into a 128 KiB system ROM image and run by
; hvl/ng_gate4_tb.sv in the 264-line mode, which models VRAM and the palette from the
; bus and times the interrupts. The bench port sits in unmapped space:
;
;   BENCH_TEST  $FFFFF0  W  the test now running (1-10; 10 = all done)
;   BENCH_FAIL  $FFFFF4  W  a check failed: the test id ($EE: an unexpected exception)
;
; The interrupt handlers store REG_LSPCMODE, as they read it, in LOG (a word per
; interrupt, at the index in D6) and acknowledge their level. Every wait loop kicks the
; watchdog.
;
; Registers: D7 = current test id, D6 = log index.
;---------------------------------------------------------------------------------------

SROM            equ     $C00000
WRAM            equ     $100000
PAL             equ     $400000
REG_DIPSW       equ     $300001
REG_PALBANK1    equ     $3A000F
REG_PALBANK0    equ     $3A001F
REG_VRAMADDR    equ     $3C0000
REG_VRAMRW      equ     $3C0002
REG_VRAMMOD     equ     $3C0004
REG_LSPCMODE    equ     $3C0006
REG_TIMERHIGH   equ     $3C0008
REG_TIMERLOW    equ     $3C000A
REG_IRQACK      equ     $3C000C
REG_TIMERSTOP   equ     $3C000E
BENCH_TEST      equ     $FFFFF0
BENCH_FAIL      equ     $FFFFF4
STACK_TOP       equ     $00110000
LOG             equ     $100000         ; interrupt log, a word each
PASS_PC         equ     SROM+$100
FAIL_PC         equ     SROM+$180
LINE_FIRST      equ     $0F8            ; 264-line mode
LINE_VBLANK     equ     $1F0
LINE_ACTIVE     equ     $110            ; first active line
FRAME_LINES     equ     264
RELOAD_PIX      equ     287             ; pixels of line $1F0 before the timer's D6 reload
TIMEOUT         equ     200000          ; polls before giving up

;--- macros -----------------------------------------------------------------------------

TEST    macro   ; id
        moveq   #\1,d7
        move.w  d7,(BENCH_TEST).l
        endm

CHKW    macro   ; address, value
        cmp.w   #(\2)&$FFFF,(\1).l
        bne.w   failed
        endm

; VRAM word at address \1 must be \2.
VCHK    macro
        move.w  #\1,(REG_VRAMADDR).l
        cmp.w   #(\2)&$FFFF,(REG_VRAMRW).l
        bne.w   failed
        endm

; Wait, with the interrupt mask at \2, until D6 (the log index) reaches \1.
WAITLOG macro
        move.l  #TIMEOUT,d0
        move.w  #$2000|((\2)<<8),sr
.w\@:   move.b  d0,(REG_DIPSW).l
        cmp.w   #\1,d6
        bcc.s   .d\@
        subq.l  #1,d0
        bne.s   .w\@
        bra.w   failed
.d\@:   move.w  #$2700,sr
        endm

; D0 = line field of LOG entry \1.
LOGLINE macro
        move.w  (LOG+2*(\1)).l,d0
        lsr.w   #7,d0
        endm

;--- vectors (seen at $000000-$00007F while the BIOS vectors are mapped) -------------------
        org     SROM
        dc.l    STACK_TOP               ; 0: reset SSP
        dc.l    start                   ; 1: reset PC
        rept    23
        dc.l    exception               ; 2-24
        endr
        dc.l    irq_vblank              ; 25: level 1, V-blank
        dc.l    irq_timer               ; 26: level 2, timer
        dc.l    irq_reset               ; 27: level 3
        rept    4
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

irq_vblank:
        move.l  a0,-(sp)
        lea     (LOG).l,a0
        move.w  (REG_LSPCMODE).l,(a0,d6.w)
        addq.w  #2,d6
        move.w  #4,(REG_IRQACK).l
        move.l  (sp)+,a0
        rte
irq_timer:
        move.l  a0,-(sp)
        lea     (LOG).l,a0
        move.w  (REG_LSPCMODE).l,(a0,d6.w)
        addq.w  #2,d6
        move.w  #2,(REG_IRQACK).l
        move.l  (sp)+,a0
        rte
irq_reset:
        move.w  #1,(REG_IRQACK).l
        rte

;--- tests ------------------------------------------------------------------------------
        org     SROM+$400
start:
        move.w  #$2700,sr
        move.w  #1,(REG_IRQACK).l       ; level 3 from reset
        ; Palette colors 1-255 of both banks, for the bench's video port checks
        ; (test 8 uses colors 0 and $FFF).
        moveq   #1,d1
.pbank: lea     (PAL+2).l,a0
        move.w  #254,d0
.pfill: move.w  d0,d2
        eor.w   #$3C00,d2
        add.w   d1,d2
        move.w  d2,(a0)+
        dbra    d0,.pfill
        move.b  #0,(REG_PALBANK0).l     ; then bank 0
        dbra    d1,.pbank
        move.b  #0,(REG_PALBANK1).l
        moveq   #0,d6
        lea     (LOG).l,a2

;--- 1: VRAM through REG_VRAMADDR, REG_VRAMRW, modulo 1 ----------------------------------
        TEST    1
        move.w  #1,(REG_VRAMMOD).l
        CHKW    REG_VRAMMOD,1
        lea     vram_ranges,a1
.range: move.w  (a1)+,d2                ; first address ($FFFF ends the list)
        cmp.w   #$FFFF,d2
        beq.s   .done
        move.w  d2,(REG_VRAMADDR).l
        move.w  #255,d1
        move.w  d2,d3
.wr:    move.w  d3,d0
        eor.w   #$A55A,d0
        move.w  d0,(REG_VRAMRW).l       ; the address moves on by the modulo
        addq.w  #1,d3
        dbra    d1,.wr
        move.w  #255,d1
        move.w  d2,d3
.rd:    move.w  d3,(REG_VRAMADDR).l
        move.w  d3,d0
        eor.w   #$A55A,d0
        cmp.w   (REG_VRAMRW).l,d0
        bne.w   failed
        cmp.w   (REG_VRAMADDR).l,d0     ; both offsets read the word
        bne.w   failed
        addq.w  #1,d3
        dbra    d1,.rd
        bra.s   .range
.done:  VCHK    $8800,($8000^$A55A)     ; fast VRAM is mirrored every 2 Ki words
        VCHK    $F8FF,($80FF^$A55A)

;--- 2: modulo $20, -1, and the address wrap ---------------------------------------------
        TEST    2
        move.w  #$20,(REG_VRAMMOD).l
        move.w  #$1000,(REG_VRAMADDR).l
        moveq   #7,d1
        move.w  #$C000,d0
.col:   move.w  d0,(REG_VRAMRW).l
        addq.w  #1,d0
        dbra    d1,.col
        VCHK    $1000,$C000
        VCHK    $1020,$C001
        VCHK    $10E0,$C007
        VCHK    $0001,($0001^$A55A)     ; test 1's words elsewhere are untouched
        move.w  #$FFFF,(REG_VRAMMOD).l
        CHKW    REG_VRAMMOD,$FFFF
        move.w  #$2007,(REG_VRAMADDR).l
        moveq   #7,d1
        move.w  #$D000,d0
.back:  move.w  d0,(REG_VRAMRW).l
        addq.w  #1,d0
        dbra    d1,.back
        VCHK    $2007,$D000
        VCHK    $2000,$D007
        move.w  #1,(REG_VRAMMOD).l
        move.w  #$7FFF,(REG_VRAMADDR).l
        move.w  #$E001,(REG_VRAMRW).l
        move.w  #$E002,(REG_VRAMRW).l   ; $7FFF + 1 is $0000: A15 does not change
        VCHK    $7FFF,$E001
        VCHK    $0000,$E002
        move.w  #$FFFF,(REG_VRAMADDR).l
        move.w  #$E003,(REG_VRAMRW).l
        move.w  #$E004,(REG_VRAMRW).l   ; $FFFF + 1 is $8000
        VCHK    $87FF,$E003
        VCHK    $8000,$E004

;--- 3: the line counter, one whole frame ------------------------------------------------
        TEST    3
        move.l  #TIMEOUT,d0             ; wait for line $F8
.sync:  move.b  d0,(REG_DIPSW).l
        move.w  (REG_LSPCMODE).l,d3
        btst    #3,d3                   ; the 264-line mode
        bne.w   failed
        lsr.w   #7,d3
        cmp.w   #LINE_FIRST,d3
        beq.s   .count
        subq.l  #1,d0
        bne.s   .sync
        bra.w   failed
.count: moveq   #1,d4                   ; lines seen
        move.l  #TIMEOUT,d0
.next:  move.b  d0,(REG_DIPSW).l
        move.w  (REG_LSPCMODE).l,d2
        lsr.w   #7,d2
        cmp.w   d3,d2
        beq.s   .same
        cmp.w   #$1FF,d3                ; after $1FF comes $F8
        bne.s   .inc
        cmp.w   #LINE_FIRST,d2
        bne.w   failed
        cmp.w   #FRAME_LINES,d4
        bne.w   failed
        bra.s   .frame
.inc:   addq.w  #1,d3
        cmp.w   d3,d2                   ; every line in order
        bne.w   failed
        addq.w  #1,d4
.same:  subq.l  #1,d0
        bne.s   .next
        bra.w   failed
.frame:

;--- 4: V-blank interrupts at line $1F0, auto-animation every frame (speed 0) -------------
        TEST    4
        moveq   #0,d6
        lea     (LOG).l,a2
        move.w  #4,(REG_IRQACK).l       ; test 3 ran a frame masked: drop that V-blank
        WAITLOG 6,0                     ; three V-blanks (the timer is off)
        moveq   #0,d5
.vb:    move.w  (a2,d5.w),d0
        lsr.w   #7,d0
        cmp.w   #LINE_VBLANK,d0
        bne.w   failed
        addq.w  #2,d5
        cmp.w   #6,d5
        bne.s   .vb
        move.w  (LOG+2).l,d0            ; the counter advanced by one each frame
        sub.w   (LOG).l,d0
        and.w   #7,d0
        cmp.w   #1,d0
        bne.w   failed
        move.w  (LOG+4).l,d0
        sub.w   (LOG+2).l,d0
        and.w   #7,d0
        cmp.w   #1,d0
        bne.w   failed

;--- 5: the timer every 4 lines (reload at 0, load on REG_TIMERLOW) ----------------------
        TEST    5
        moveq   #0,d6
        lea     (LOG).l,a2
        move.w  #0,(REG_TIMERHIGH).l
        move.w  #$00B0,(REG_LSPCMODE).l ; D7 reload at 0, D5 load on low, D4 interrupt
        move.w  #4*384-1,(REG_TIMERLOW).l
        WAITLOG 10,1                    ; five timer interrupts; V-blank masked
        move.w  #$0000,(REG_LSPCMODE).l ; stop reloading; the last period runs out
        move.w  #3000,d0                ; let it (no interrupt without D4) before test 6
.dly:   dbra    d0,.dly
        move.w  #$0006,(REG_IRQACK).l   ; drop pending levels 1 and 2
        moveq   #2,d5                   ; each entry 4 lines after the last (the
                                        ; handler reads the line a few pixels late, so 3-5)
.t4:    move.w  (a2,d5.w),d0
        lsr.w   #7,d0
        move.w  (-2,a2,d5.w),d1
        lsr.w   #7,d1
        sub.w   d1,d0
        bpl.s   .pos
        add.w   #FRAME_LINES,d0
.pos:   subq.w  #3,d0
        cmp.w   #2,d0
        bhi.w   failed
        addq.w  #2,d5
        cmp.w   #10,d5
        bne.s   .t4

;--- 6: the timer reloaded once a frame (D6), 287 pixels into line $1F0: an interrupt at
;    the first active line, value + 1 pixels later -----------------------------------------
        TEST    6
        move.w  #$0004,(REG_IRQACK).l   ; drop the V-blank of this test's frames
        moveq   #0,d6
        lea     (LOG).l,a2
        move.w  #0,(REG_TIMERHIGH).l
        move.w  #(FRAME_LINES+LINE_ACTIVE-LINE_VBLANK)*384-RELOAD_PIX-1,(REG_TIMERLOW).l   ; no D5: no load
        move.w  #$0050,(REG_LSPCMODE).l ; D6 reload once a frame, D4 interrupt
        move.w  #$2100,sr               ; level 2 only
        move.l  #TIMEOUT*4,d0
.w6:    move.b  d0,(REG_DIPSW).l
        cmp.w   #4,d6
        bcc.s   .d6
        subq.l  #1,d0
        bne.s   .w6
        bra.w   failed
.d6:    move.w  #$2700,sr
        move.w  #$0000,(REG_LSPCMODE).l
        move.w  #$0002,(REG_IRQACK).l
        LOGLINE 0
        cmp.w   #LINE_ACTIVE,d0
        bne.w   failed
        LOGLINE 1
        cmp.w   #LINE_ACTIVE,d0
        bne.w   failed
        move.w  #$0004,(REG_IRQACK).l

;--- 7: the counter goes on with auto-animation off (D3), then speed 1 --------------------
        TEST    7
        move.w  #$0008,(REG_LSPCMODE).l ; off, speed 0: still every frame
        move.w  #$0006,(REG_IRQACK).l
        moveq   #0,d6
        lea     (LOG).l,a2
        WAITLOG 6,0
        move.w  (LOG).l,d0
        and.w   #7,d0
        move.w  (LOG+4).l,d1
        and.w   #7,d1
        sub.w   d0,d1                   ; two V-blanks apart
        and.w   #7,d1
        cmp.w   #2,d1
        bne.w   failed
        move.w  #$0100,(REG_LSPCMODE).l ; speed 1: every 2 frames
        moveq   #0,d6
        lea     (LOG).l,a2
        WAITLOG 10,0                    ; 5 V-blanks, after line $100 of frames 1-5: advances
                                        ; at 1, 3, 5, so entries 0 and 4 differ by 2
        move.w  (LOG+8).l,d0
        sub.w   (LOG).l,d0
        and.w   #7,d0
        cmp.w   #2,d0
        bne.w   failed
        move.w  #$0000,(REG_LSPCMODE).l

;--- 8: palette banks, byte lanes and mirrors --------------------------------------------
        TEST    8
        move.w  #$1111,(PAL).l          ; bank 1 after reset
        move.w  #$1FFF,(PAL+$1FFE).l    ; bank 1 backdrop
        move.b  #0,(REG_PALBANK0).l
        move.w  #$2222,(PAL).l
        move.w  #$8000,(PAL+$1FFE).l    ; bank 0 backdrop
        CHKW    PAL,$2222
        CHKW    $402000,$2222
        move.b  #0,(REG_PALBANK1).l
        CHKW    PAL,$1111
        CHKW    PAL+$1FFE,$1FFF
        move.b  #$5A,(PAL+1).l          ; odd byte
        CHKW    PAL,$115A
        move.b  #$A5,($600000).l        ; even byte, through a mirror
        CHKW    PAL,$A55A
        move.b  #0,(REG_PALBANK0).l
        CHKW    PAL,$2222
        CHKW    $7FFFFE,$8000
        move.b  #0,(REG_PALBANK1).l

;--- 9: REG_TIMERSTOP and offsets 4-7 read as 0-3 ----------------------------------------
        TEST    9
        move.w  #1,(REG_TIMERSTOP).l    ; only acts in the 312-line mode
        move.w  #$1234,(REG_VRAMMOD).l
        CHKW    REG_IRQACK,$1234        ; offset 6 reads the modulo
        move.w  (REG_LSPCMODE).l,d0
        move.w  (REG_TIMERSTOP).l,d1    ; offset 7 reads REG_LSPCMODE: the same mode
        eor.w   d0,d1                   ; and counter bits (the line may move on)
        and.w   #$007F,d1
        bne.w   failed
        move.w  #0,(REG_TIMERSTOP).l

;--- done -------------------------------------------------------------------------------
        TEST    10
        jmp     (pass).l

vram_ranges:
        dc.w    $0000,$7F00,$8000,$FFFF

;--- the last words of the 128 KiB image ------------------------------------------------
        org     SROM+$1FFFC
        dc.w    $E0D1,$E0D2
