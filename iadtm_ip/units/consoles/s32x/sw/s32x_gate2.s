; Author: Kyle D. Gilsdorf
;---------------------------------------------------------------------------------------
; 32X Gate 2 cartridge test (self-written): starts both SH-2s through the handshake in
; Sega's 32X Hardware Manual (5.1) and has them take every interrupt. The SH-2s' half is
; sw/s32x_gate2_sh2.c, which the boot ROM copies to the SDRAM; it describes the commands.
; hvl/s32x_gate2_tb.sv runs it, and reads the bench port in unmapped space:
;   BENCH_TEST  W  the test now running; 14 = all done
;   BENCH_BTN   W  press the reset button
;   BENCH_FAIL  W  a check failed: the test id ($EE: an unexpected exception)
;
;   1  ADEN = 0: the registers' first values; the communication words; no SH-2 runs
;   2  the handshake: ADEN, RES, "M_OK" and "S_OK", the check sum in comm 8
;   3  both SH-2s started with their own vector base, at SR level 15
;   4  communication, in words and bytes, both ways
;   5  registers one side writes and the other reads
;   6  CMD: one SH-2, both, masked and shown again
;   7  V, H and PWM for a frame, H count 0               8  H count 7
;   9  HEN = 1: H interrupts in V blank too
;  10  all four waiting: taken in the order V, H, CMD, PWM
;  11  the reset button: VRES on both; the 68000 starts again through the vector ROM
;  12  RV = 1 holds an SH-2's read of the cartridge
;  13  both SH-2s on the SDRAM at once; then RES = 0 and 1: the handshake once more
;
; Registers: D7 = current test id, D6 = the command's running number.
;---------------------------------------------------------------------------------------

VDP_CTRL        equ     $C00004
MARS_ID         equ     $A130EC
ADAPTER         equ     $A15100
INTCTL          equ     $A15102
DREQ            equ     $A15106
COMM            equ     $A15120
BENCH_TEST      equ     $BFFFF0
BENCH_BTN       equ     $BFFFF2
BENCH_FAIL      equ     $BFFFF4
RAM             equ     $FF0000         ; the program's copy
MARK            equ     $FFF000         ; long: the 68000 was running when it was reset
STACK_TOP       equ     $00FFFE00
FIXED           equ     $880000

OP_SELF         equ     1
OP_XOR          equ     2
OP_PEEK         equ     3
OP_POKE         equ     4
OP_SR           equ     5
OP_CLEAR        equ     6
OP_COUNT        equ     7
OP_LOG          equ     8
OP_ROM          equ     9
OP_STRESS       equ     10
BOTH            equ     $C000           ; parameter: which SH-2
MASTER          equ     $4000
SLAVE           equ     $8000

TEST    macro   ; id
        moveq   #\1,d7
        move.w  d7,(BENCH_TEST).l
        endm

CMD     macro   ; operation, parameter [, value for both]
        move.w  #\1,d0
        move.w  #\2,d1
        bsr.w   command
        endm

; Register offset \2 of the SH-2s \1 = \3
POKE    macro
        move.w  #\3,(COMM+$C).l
        move.w  #\3,(COMM+$E).l
        CMD     OP_POKE,\1+\2
        endm

; Both SH-2s counted between \2 and \3 interrupts of level \1
COUNT   macro
        CMD     OP_COUNT,\1
        cmp.w   #\2,d3
        bcs.w   failed
        cmp.w   #\3,d3
        bhi.w   failed
        cmp.w   #\2,d4
        bcs.w   failed
        cmp.w   #\3,d4
        bhi.w   failed
        endm

        org     $000000
        dc.l    STACK_TOP
        dc.l    boot
        rept    62
        dc.l    exception
        endr

        org     $000100
        dc.b    "SEGA 32X        "
        dc.b    "IADTM 2026.DEC  "
        dc.b    "32X GATE 2 TEST                                 "
        dc.b    "32X GATE 2 TEST                                 "
        org     $0001A0
        dc.l    0
        dc.l    rom_end-1

;--- the jump table the vector ROM points at, vector 1 up -------------------------------
        org     $000200
        jmp     (FIXED+boot).l
        rept    46
        jmp     (FIXED+exception).l
        endr

;--- the 32X header ---------------------------------------------------------------------
        org     $0003C0
        dc.b    "IADTM GATE2 TEST"
        dc.l    0
        dc.l    sh2_image
        dc.l    0
        dc.l    sh2_image_end-sh2_image
        dc.l    $06000800               ; _m_start, _s_start
        dc.l    $06000808
        dc.l    $06000000               ; vector bases
        dc.l    $06000400

        org     $000400
exception:
        move.w  #$EE,(BENCH_FAIL).l
.hang:  bra.s   .hang

; Power-on, and after the reset button through the vector ROM (ADEN = 1, so the cartridge
; is at $880000 and this is position-independent)
boot:   move.w  #$2700,sr
        lea     (STACK_TOP).l,sp
        btst    #0,(ADAPTER+1).l
        beq.s   .cold
        cmp.l   #"WARM",(MARK).l
        bne.s   exception
        jmp     (RAM+again).l
.cold:  lea     ($000000).l,a0
        lea     (RAM).l,a1
        move.w  #(code_end+3)/4-1,d0
.copy:  move.l  (a0)+,(a1)+
        dbra    d0,.copy
        jmp     (RAM+start).l

;--- helpers ----------------------------------------------------------------------------
failed: move.w  d7,(BENCH_FAIL).l
.hang:  bra.s   .hang

; Give both SH-2s the operation D0 with the parameter D1 and wait for both. D3, D4 = the
; master's and the slave's result. Uses D0.
command:
        move.w  d1,(COMM+2).l
        addq.w  #1,d6
        bset    #7,d6                   ; never 0
        lsl.w   #8,d6
        move.b  d0,d6
        move.w  d6,(COMM).l
        bsr.s   done
        lsr.w   #8,d6
        rts
done:   move.l  #14000,d0               ; about 4 frames
.wait:  cmp.w   (COMM+$8).l,d6
        bne.s   .not
        cmp.w   (COMM+$A).l,d6
        beq.s   .ok
.not:   subq.l  #1,d0
        bne.s   .wait
        bra.s   failed
.ok:    move.w  (COMM+$C).l,d3
        move.w  (COMM+$E).l,d4
        rts

; Wait for the start of the Mega Drive's next V blank
vblank: move.w  (VDP_CTRL).l,d0
        btst    #3,d0
        bne.s   vblank
.on:    move.w  (VDP_CTRL).l,d0
        btst    #3,d0
        beq.s   .on
        rts

; Both SH-2s have written their words; D5 = the check sum. Then let them go on.
handshake:
        move.l  #40000,d0
.m:     subq.l  #1,d0
        beq.w   failed
        cmp.l   #"M_OK",(COMM).l
        bne.s   .m
.s:     subq.l  #1,d0
        beq.w   failed
        cmp.l   #"S_OK",(COMM+4).l
        bne.s   .s
        cmp.w   (COMM+8).l,d5
        bne.w   failed
        moveq   #0,d0
        move.l  d0,(COMM+8).l
        move.l  d0,(COMM+$C).l
        move.l  d0,(COMM+4).l
        move.l  d0,(COMM).l
        rts

;--- the tests, in work RAM -------------------------------------------------------------
start:  TEST    1
        move.w  #$8144,(VDP_CTRL).l     ; display on: the V-blank flag then shows the raster
        cmp.l   #"MARS",(MARS_ID).l
        bne.w   failed
        cmp.w   #$0080,(ADAPTER).l
        bne.w   failed
        tst.w   (INTCTL).l
        bne.w   failed
        lea     (COMM).l,a0
        moveq   #7,d0
.clr:   tst.w   (a0)
        bne.w   failed
        move.w  d0,(a0)+
        dbra    d0,.clr
        move.w  #5000,d0                ; nobody else writes them
.idle:  dbra    d0,.idle
        lea     (COMM).l,a0
        moveq   #7,d0
.cmp:   cmp.w   (a0)+,d0
        bne.w   failed
        clr.w   -2(a0)
        dbra    d0,.cmp

        ; The sum the master's boot ROM puts in comm 8
        TEST    2
        lea     ($000200).l,a0
        move.l  ($0001A4).l,d0
        addq.l  #1,d0
        sub.l   a0,d0
        lsr.l   #1,d0
        moveq   #0,d5
.sum:   add.w   (a0)+,d5
        subq.l  #1,d0
        bne.s   .sum
        move.w  #$0001,(ADAPTER).l      ; ADEN
        move.w  #$0003,(ADAPTER).l      ; and RES: the SH-2s run
        bsr.w   handshake

        TEST    3
        moveq   #0,d6
        CMD     OP_SELF,0
        cmp.w   #$0200,d3               ; ADEN, a cartridge, no masks
        bne.w   failed
        cmp.w   #$0200,d4
        bne.w   failed

        TEST    4
        move.w  #$1234,d2
        moveq   #15,d5
.xor:   move.w  #OP_XOR,d0
        move.w  d2,d1
        bsr.w   command
        eor.w   d2,d3
        eor.w   d2,d4
        cmp.w   #$A5A5,d3
        bne.w   failed
        cmp.w   #$5A5A,d4
        bne.w   failed
        rol.w   #1,d2
        addq.w  #7,d2
        dbra    d5,.xor
        move.b  #$77,(COMM+$C).l        ; our bytes
        cmp.b   #$77,(COMM+$C).l
        bne.w   failed

        TEST    5
        move.b  #$80,(ADAPTER).l        ; FM from this side, seen and cleared by the other
        CMD     OP_PEEK,BOTH+$00
        cmp.w   #$8200,d3
        bne.w   failed
        cmp.w   #$8200,d4
        bne.w   failed
        POKE    SLAVE,$00,$0000
        cmp.w   #$0083,(ADAPTER).l
        bne.w   failed
        POKE    MASTER,$00,$8000
        cmp.w   #$8083,(ADAPTER).l
        bne.w   failed
        move.b  #$00,(ADAPTER).l
        move.l  #$00123456,($A15108).l  ; the DREQ registers
        move.l  #$00012340,($A1510C).l
        move.w  #$0457,($A15110).l
        CMD     OP_PEEK,BOTH+$0A
        cmp.w   #$3456,d3
        bne.w   failed
        CMD     OP_PEEK,BOTH+$0E
        cmp.w   #$2340,d4
        bne.w   failed
        CMD     OP_PEEK,BOTH+$10
        cmp.w   #$0454,d3
        bne.w   failed
        POKE    MASTER,$04,$0012        ; one H count for both
        CMD     OP_PEEK,SLAVE+$04
        cmp.w   #$0012,d4
        bne.w   failed
        POKE    MASTER,$00,$000A        ; but a mask each
        CMD     OP_PEEK,BOTH+$00
        cmp.w   #$020A,d3
        bne.w   failed
        cmp.w   #$0200,d4
        bne.w   failed

        TEST    6
        POKE    BOTH,$00,$0002          ; CMD
        CMD     OP_CLEAR,0
        CMD     OP_SR,1
        move.w  #$0001,(INTCTL).l
        bsr.w   int_gone
        CMD     OP_COUNT,8
        cmp.w   #1,d3
        bne.w   failed
        tst.w   d4
        bne.w   failed
        move.w  #$0002,(INTCTL).l
        bsr.w   int_gone
        COUNT   8,1,1
        move.w  #$0003,(INTCTL).l
        bsr.w   int_gone
        COUNT   8,2,2
        POKE    BOTH,$00,$0000          ; masked: it waits
        move.w  #$0003,(INTCTL).l
        move.w  #200,d0
.hold:  dbra    d0,.hold
        cmp.w   #$0003,(INTCTL).l
        bne.w   failed
        COUNT   8,2,2
        POKE    BOTH,$00,$0002
        bsr.w   int_gone
        COUNT   8,3,3

        ; V, H and PWM: the counts between the starts of two V blanks. At H count 0 there
        ; are 224 H blanks outside V blank; a frame is 384,017 SH-2 clocks, 367 PWM cycles.
        TEST    7
        POKE    BOTH,$04,$0000
        POKE    MASTER,$32,1047
        POKE    MASTER,$30,$0105        ; TM = 1, both channels on
        POKE    BOTH,$00,$000D
        bsr.w   frame
        COUNT   12,1,1
        COUNT   10,224,224
        COUNT   6,364,372

        TEST    8
        POKE    BOTH,$04,$0007
        bsr.w   frame
        COUNT   12,1,1
        COUNT   10,28,28

        TEST    9
        POKE    BOTH,$04,$0000
        POKE    BOTH,$00,$008C          ; HEN; no PWM
        bsr.w   frame
        COUNT   12,1,1
        COUNT   10,260,266

        ; All four waiting behind SR
        TEST    10
        CMD     OP_SR,15
        POKE    BOTH,$04,$00FF
        POKE    BOTH,$00,$000F
        POKE    MASTER,$32,$0000        ; 4,095 clocks, TM = 2
        POKE    MASTER,$30,$0205
        bsr.w   vblank
        bsr.w   vblank
        move.w  #$0003,(INTCTL).l
        CMD     OP_CLEAR,0
        move.w  #20000,d0               ; until H blanks 256 lines on and PWM have come
.fill:  dbra    d0,.fill
        CMD     OP_SR,1
        move.w  #200,d0
.take:  dbra    d0,.take
        CMD     OP_LOG,0
        cmp.w   #12,d3
        bne.w   failed
        cmp.w   #12,d4
        bne.w   failed
        CMD     OP_LOG,1
        cmp.w   #10,d3
        bne.w   failed
        cmp.w   #10,d4
        bne.w   failed
        CMD     OP_LOG,2
        cmp.w   #8,d3
        bne.w   failed
        cmp.w   #8,d4
        bne.w   failed
        CMD     OP_LOG,3
        cmp.w   #6,d3
        bne.w   failed
        cmp.w   #6,d4
        bne.w   failed
        POKE    MASTER,$30,$0000        ; PWM off

        TEST    11
        POKE    BOTH,$00,$0000
        CMD     OP_CLEAR,0
        COUNT   14,0,0
        move.l  #"WARM",(MARK).l
        move.w  d6,(MARK+4).l
        move.w  #1,(BENCH_BTN).l
.reset: bra.s   .reset
again:  moveq   #11,d7
        move.w  (MARK+4).l,d6
        move.w  #$8144,(VDP_CTRL).l
        COUNT   14,1,1
        cmp.w   #$0083,(ADAPTER).l
        bne.w   failed

        TEST    12
        move.w  #$0001,(DREQ).l         ; RV
        CMD     OP_PEEK,BOTH+$06
        cmp.w   #$4001,d3
        bne.w   failed
        move.w  #$01E0,(COMM+2).l       ; OP_ROM, the words at $3C0 and $3C2, not waited for
        addq.w  #1,d6
        lsl.w   #8,d6
        move.b  #OP_ROM,d6
        move.w  d6,(COMM).l
        move.w  #500,d0
.held:  cmp.w   (COMM+$8).l,d6
        beq.w   failed
        cmp.w   (COMM+$A).l,d6
        beq.w   failed
        dbra    d0,.held
        cmp.w   #"IA",($0003C0).l       ; ours meanwhile
        bne.w   failed
        move.w  #$0000,(DREQ).l
        bsr.w   done
        lsr.w   #8,d6
        cmp.w   #"IA",d3
        bne.w   failed
        cmp.w   #"DT",d4
        bne.w   failed

        TEST    13
        CMD     OP_STRESS,$6A09
        CMD     OP_STRESS,$BB67
        move.w  #$0001,(ADAPTER).l      ; both stop
        move.w  #$0003,(ADAPTER).l      ; and start again
        lea     (FIXED+$200).l,a0       ; the sum, from the window now
        move.l  (FIXED+$1A4).l,d0
        sub.l   #$1FF,d0
        lsr.l   #1,d0
        moveq   #0,d5
.sum2:  add.w   (a0)+,d5
        subq.l  #1,d0
        bne.s   .sum2
        bsr.w   handshake
        moveq   #0,d6
        CMD     OP_SELF,0
        COUNT   14,0,0
        TEST    14
.end:   bra.s   .end

; Wait until both SH-2s have cleared their command interrupt
int_gone:
        move.w  #2000,d0
.w:     tst.w   (INTCTL).l
        beq.s   .ok
        dbra    d0,.w
        bra.w   failed
.ok:    rts

; Count from the start of one V blank to the start of the next. The 32X's V interrupt
; comes a few lines before the Mega Drive's flag is seen, so both ends are after it.
frame:  bsr.w   vblank
        CMD     OP_CLEAR,0
        bsr.w   vblank
        rts
code_end:

;--- the SH-2s' program -----------------------------------------------------------------
        org     $001800
sh2_image:
        incbin  "sw/out/s32x_gate2_sh2.bin"
sh2_image_end:
rom_end:
