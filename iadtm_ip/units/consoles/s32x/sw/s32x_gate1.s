; Author: Kyle D. Gilsdorf
;---------------------------------------------------------------------------------------
; 32X Gate 1 cartridge test (self-written): the adapter's address map as the 68000, the
; Z80's window and the Mega Drive VDP's DMA see it. hvl/s32x_gate1_tb.sv runs it with
; stand-ins for the registers, palette and frame buffer, checks every bus cycle against
; its own map, and reads the bench port in unmapped space:
;   BENCH_TEST  W  the test now running (1-10); 11 = all done
;   BENCH_FAIL  W  a check failed: the test id ($EE: an unexpected exception)
;
;   1  ADEN = 0: a Mega Drive, "MARS" and the system registers but nothing else
;   2  ADEN = 1: the vector ROM and its two routines; nothing at $000100-$3FFFFF
;   3  the fixed window                    4  the four banks
;   5  registers, palette, frame buffer and overwrite image, in words and bytes
;   6  RV = 1: the cartridge at $000100, nothing in the windows; writes to it both ways
;   7  code run from both windows; the V-interrupt through the jump table; the
;      H-interrupt through its own vector into work RAM with RV = 1
;   8  DMA to VRAM from every region       9  the Z80 reads every region
;  10  the Z80 writes to the registers, the frame buffer and the cartridge
;
; The cartridge disappears from $000100 when ADEN is set, so the program copies itself to
; work RAM and runs there. Its code is position independent: ROM offsets and work RAM
; offsets are the same. Registers: D7 = current test id.
;---------------------------------------------------------------------------------------

VDP_DATA        equ     $C00000
VDP_CTRL        equ     $C00004
Z80             equ     $A00000
Z_CMD           equ     Z80+$1F00
Z_BUF           equ     Z80+$1E00
BUSREQ          equ     $A11100
ZRESET          equ     $A11200
MARS_ID         equ     $A130EC
ADAPTER         equ     $A15100         ; D0 = ADEN
BANK_REG        equ     $A15104
DREQ            equ     $A15106         ; D0 = RV
COMM            equ     $A15120
VDP_REGS        equ     $A15180
PALETTE         equ     $A15200
FB              equ     $840000
FB_OVER         equ     $860000
FIXED           equ     $880000
BANKED          equ     $900000
CART_RAM        equ     $200000         ; the bench's cartridge takes writes here (64 KiB)
BENCH_TEST      equ     $BFFFF0
BENCH_FAIL      equ     $BFFFF4
RAM             equ     $FF0000         ; the program's copy
VCOUNT          equ     $FFF000         ; word: V-interrupts taken
HCOUNT          equ     $FFF002         ; word: H-interrupts taken
STACK_TOP       equ     $00FFFE00
TIMEOUT         equ     $FFFF

TEST    macro   ; id
        moveq   #\1,d7
        move.w  d7,(BENCH_TEST).l
        endm

VREG    macro   ; register word
        move.w  #\1,(VDP_CTRL).l
        endm

;--- the cartridge's own vectors, in use until ADEN is set -----------------------------
        org     $000000
        dc.l    STACK_TOP
        dc.l    boot
        rept    62
        dc.l    exception
        endr

        org     $000100
        dc.b    "SEGA 32X        "
        dc.b    "IADTM 2026.DEC  "
        dc.b    "32X GATE 1 TEST                                 "
        dc.b    "32X GATE 1 TEST                                 "

;--- the jump table the vector ROM points at, vector 1 up -------------------------------
        org     $000200
        jmp     (FIXED+boot).l
        rept    28
        jmp     (FIXED+exception).l     ; 2-29
        endr
        jmp     (FIXED+int6).l          ; 30: level 6, the V-interrupt
        rept    33
        jmp     (FIXED+exception).l     ; 31-63
        endr

        org     $000400
exception:
        move.w  #$EE,(BENCH_FAIL).l
.hang:  bra.s   .hang
int6:   addq.w  #1,(VCOUNT).l
        rte

; Called at FIXED and at BANKED: D0 = the address it runs at.
where:  lea     where(pc),a0
        move.l  a0,d0
        rts

boot:   move.w  #$2700,sr
        lea     ($000000).l,a0
        lea     (RAM).l,a1
        move.w  #(image_end+3)/4-1,d0
.copy:  move.l  (a0)+,(a1)+
        dbra    d0,.copy
        jmp     (RAM+start).l

;--- helpers ----------------------------------------------------------------------------
failed: move.w  d7,(BENCH_FAIL).l
.hang:  bra.s   .hang

; The H-interrupt's handler, in work RAM.
int4:   addq.w  #1,(HCOUNT).l
        rte

; D1 = the bench cartridge's word at byte offset D0 (past the image): the word index's
; low 16 bits, with bits 20-16 XORed into bits 15-11.
pattern:
        move.l  d0,d1
        lsr.l   #1,d1
        move.l  d1,d2
        clr.w   d2
        swap    d2
        lsl.w   #8,d2
        lsl.w   #3,d2
        eor.w   d2,d1
        rts

; The word at A0 must be the cartridge's at offset D0.
chk_cart:
        bsr.s   pattern
        cmp.w   (a0),d1
        bne.s   failed
        rts

; The word at A0 must read $FFFF.
chk_none:
        cmp.w   #$FFFF,(a0)
        bne.s   failed
        rts

; Compare D1 bytes at A0 and A1.
compare:
        subq.w  #1,d1
.c:     cmpm.b  (a0)+,(a1)+
        bne.s   failed
        dbra    d1,.c
        rts

; Write and read back a block of D1 + 1 words at A0, seed D0; then a byte of each kind.
wr_block:
        move.l  a0,a2
        move.w  d0,d2
        move.w  d1,d3
.w:     move.w  d2,(a0)+
        add.w   #$1235,d2
        dbra    d3,.w
        move.l  a2,a0
        move.w  d0,d2
        move.w  d1,d3
.r:     cmp.w   (a0)+,d2
        bne.w   failed
        add.w   #$1235,d2
        dbra    d3,.r
        rts
wr_bytes:
        move.w  #$A55A,(a0)
        move.b  #$3C,(a0)
        cmp.w   #$3C5A,(a0)
        bne.w   failed
        move.b  #$C3,1(a0)
        cmp.w   #$3CC3,(a0)
        bne.w   failed
        cmp.b   #$C3,1(a0)
        bne.w   failed
        rts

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

; Ask the Z80 for command D2 on D1 bytes at 68000 address D0, and wait until it is done.
; Returns with the Z80 stopped.
z80_do: bsr.s   z80_get
        lea     (Z_CMD).l,a3
        move.b  d1,1(a3)
        move.l  d0,d3
        move.b  d3,2(a3)                ; window address: $8000 + A14-A0
        lsr.l   #8,d3
        or.b    #$80,d3
        move.b  d3,3(a3)
        move.l  d0,d3
        lsr.l   #8,d3
        lsr.l   #7,d3
        move.b  d3,4(a3)                ; bank: A23-A15
        lsr.l   #8,d3
        move.b  d3,5(a3)
        move.b  d2,(a3)
        move.w  #TIMEOUT,d5
.wait:  bsr.s   z80_put
        moveq   #60,d4
.d:     dbra    d4,.d
        bsr.s   z80_get
        tst.b   (a3)
        beq.s   .done
        dbra    d5,.wait
        bra.w   failed
.done:  rts

; DMA of D1 words from D0 to VRAM $4000, then compare with the 68000's own reads.
dma_chk:
        move.l  d0,a0
        move.w  d1,d5
        lsr.l   #1,d0
        lea     (VDP_CTRL).l,a6
        move.w  #$9300,d4
        move.b  d1,d4
        move.w  d4,(a6)
        lsr.w   #8,d1
        move.w  #$9400,d4
        move.b  d1,d4
        move.w  d4,(a6)
        move.w  #$9500,d4
        move.b  d0,d4
        move.w  d4,(a6)
        lsr.l   #8,d0
        move.w  #$9600,d4
        move.b  d0,d4
        move.w  d4,(a6)
        lsr.l   #8,d0
        move.w  #$9700,d4
        move.b  d0,d4
        and.b   #$7F,d4
        move.w  d4,(a6)
        move.l  #$40000081,(a6)         ; VRAM write at $4000, DMA
        move.l  #$00000001,(a6)         ; VRAM read at $4000
        subq.w  #1,d5
.v:     move.w  (VDP_DATA).l,d2
        cmp.w   (a0)+,d2
        bne.w   failed
        dbra    d5,.v
        rts

rv_on:  move.b  #1,(DREQ+1).l
        rts
rv_off: move.b  #0,(DREQ+1).l
        rts

;--- tests ------------------------------------------------------------------------------
start:
        lea     (STACK_TOP).l,sp
        clr.l   (VCOUNT).l
        VREG    $8004
        VREG    $8114                   ; display off, DMA on, Mode 5
        VREG    $8C81
        VREG    $8F02

        ; 1: ADEN = 0.
        TEST    1
        cmp.l   #"MARS",(MARS_ID).l
        bne.w   failed
        cmp.l   #STACK_TOP,($000000).l
        bne.w   failed
        cmp.l   #exception,($000070).l
        bne.w   failed
        move.l  #$3FFFFE,d0
        move.l  d0,a0
        bsr.w   chk_cart
        lea     none_0(pc),a1
        bsr.w   none_list
        move.w  #$55AA,(COMM).l
        cmp.w   #$55AA,(COMM).l
        bne.w   failed

        ; 2: ADEN = 1.
        TEST    2
        move.w  #$0001,(ADAPTER).l
        btst    #0,(ADAPTER+1).l
        beq.w   failed
        cmp.l   #"MARS",(MARS_ID).l
        bne.w   failed
        lea     ($000000).l,a0
        tst.l   (a0)+
        bne.w   failed
        move.l  #$00880200,d0
        moveq   #46,d1                  ; vectors 1-47
.vec:   cmp.l   (a0)+,d0
        bne.w   failed
        addq.l  #6,d0
        dbra    d1,.vec
        move.l  #$12345678,($000004).l  ; the ROM takes no write
        cmp.l   #$00880200,($000004).l
        bne.w   failed
        move.l  #$12345678,($000070).l  ; the H-interrupt's vector does
        cmp.l   #$12345678,($000070).l
        bne.w   failed
        move.b  #$9A,($000071).l
        move.b  #$BC,($000072).l
        cmp.l   #$129ABC78,($000070).l
        bne.w   failed
        cmp.l   #$0088029C,($00006C).l
        bne.w   failed
        cmp.l   #$008802A8,($000074).l
        bne.w   failed
        move.b  #$5A,d0                 ; the routine at $C0: D0 to a cartridge register
        lea     (CART_RAM+$101).l,a1
        jsr     ($0000C0).l
        btst    #0,(DREQ+1).l
        bne.w   failed
        move.w  #1,(DREQ).l
        cmp.b   #$5A,(CART_RAM+$101).l
        bne.w   failed
        move.w  #0,(DREQ).l
        move.l  #$12345678,d0           ; the one at $D4: eight bytes to $A130F1-$A130FF
        lea     (RAM+$400).l,a0
        lea     ($123456).l,a1
        jsr     ($0000D4).l
        cmp.l   #$12345678,d0
        bne.w   failed
        cmpa.l  #$123456,a1
        bne.w   failed
        cmpa.l  #RAM+$408,a0
        bne.w   failed
        btst    #0,(DREQ+1).l
        bne.w   failed
        lea     none_1(pc),a1
        bsr.w   none_list

        ; 3: the cartridge's first 512 KiB at $880000.
        TEST    3
        cmp.l   #STACK_TOP,(FIXED).l
        bne.w   failed
        lea     fixed_ofs(pc),a1
.f:     move.l  (a1)+,d0
        bmi.s   .fdone
        move.l  d0,a0
        add.l   #FIXED,a0
        bsr.w   chk_cart
        bra.s   .f
.fdone: move.w  #0,(FIXED+$8000).l      ; to the cartridge, whose ROM ignores it

        ; 4: bank b of the cartridge at $900000.
        TEST    4
        moveq   #0,d6
.bank:  move.w  d6,(BANK_REG).l
        lea     bank_ofs(pc),a1
.b:     move.l  (a1)+,d0
        bmi.s   .bdone
        move.l  d0,a0
        add.l   #BANKED,a0
        move.l  d6,d1
        swap    d1
        lsl.l   #4,d1
        add.l   d1,d0
        bsr.w   chk_cart
        bra.s   .b
.bdone: move.l  #FIXED+$40000,a0        ; the fixed window stays
        move.l  #$40000,d0
        bsr.w   chk_cart
        addq.w  #1,d6
        cmp.w   #4,d6
        bne.s   .bank

        ; 5: the stand-ins take and return words and bytes.
        TEST    5
        lea     blocks(pc),a1
.k:     move.l  (a1)+,d0
        beq.s   .kdone
        move.l  d0,a0
        move.w  (a1)+,d1
        move.w  #$0817,d0
        bsr.w   wr_block
        tst.w   (a1)+
        beq.s   .k                      ; words only
        move.l  a2,a0
        bsr.w   wr_bytes
        bra.s   .k
.kdone: move.w  #$1234,(FB+$100).l      ; a zero byte is not written to the image
        move.w  #$5600,(FB_OVER+$100).l
        cmp.w   #$5634,(FB+$100).l
        bne.w   failed
        cmp.w   #$5634,(FB_OVER+$100).l
        bne.w   failed

        ; 6: RV = 1, from work RAM with interrupts off.
        TEST    6
        move.w  #2,(BANK_REG).l
        move.l  #$CAFE1234,(BANKED+$0040).l     ; cartridge $200040
        cmp.l   #$CAFE1234,(BANKED+$0040).l
        bne.w   failed
        bsr.w   rv_on
        cmp.l   #$CAFE1234,(CART_RAM+$0040).l
        bne.w   failed
        move.l  #$0BADF00D,(CART_RAM+$FFFC).l
        move.b  #$77,(CART_RAM+$0041).l
        cmp.l   #"SEGA",($000100).l
        bne.w   failed
        cmp.l   #$008802F0,($0000A4).l          ; the vector ROM stays
        bne.w   failed
        move.l  #$3FFFFE,d0
        move.l  d0,a0
        bsr.w   chk_cart
        move.l  #$123456,d0
        move.l  d0,a0
        bsr.w   chk_cart
        lea     none_2(pc),a1
        bsr.w   none_list
        move.l  #$FFFFFFFF,(BANKED+$0040).l     ; lost
        bsr.w   rv_off
        cmp.l   #$CA771234,(BANKED+$0040).l
        bne.w   failed
        cmp.l   #$0BADF00D,(BANKED+$FFFC).l
        bne.w   failed

        ; 7: code from the windows, and interrupts.
        TEST    7
        jsr     (FIXED+where).l
        cmp.l   #FIXED+where,d0
        bne.w   failed
        move.w  #0,(BANK_REG).l
        jsr     (BANKED+where).l
        cmp.l   #BANKED+where,d0
        bne.w   failed
        VREG    $8134                   ; V-interrupt on
        move.w  #$2500,sr
        move.l  #$40000,d0
.v:     tst.w   (VCOUNT).l
        bne.s   .vok
        subq.l  #1,d0
        bne.s   .v
        bra.w   failed
.vok:   move.w  #$2700,sr
        VREG    $8114
        lea     int4(pc),a0
        move.l  a0,($000070).l
        bsr.w   rv_on
        VREG    $8A00                   ; every line
        VREG    $8014                   ; H-interrupt on
        move.w  #$2300,sr
        move.l  #$40000,d0
.h:     cmp.w   #4,(HCOUNT).l
        bcc.s   .hok
        subq.l  #1,d0
        bne.s   .h
        bra.w   failed
.hok:   move.w  #$2700,sr
        VREG    $8004
        bsr.w   rv_off

        ; 8: DMA.
        TEST    8
        move.w  #3,(BANK_REG).l
        lea     dma_0(pc),a4
        bsr.s   dma_list
        bsr.w   rv_on
        lea     dma_1(pc),a4
        bsr.s   dma_list
        bsr.w   rv_off
        bra.s   z80_tests

dma_list:
        move.l  (a4)+,d0
        beq.s   .done
        move.w  (a4)+,d1
        bsr.w   dma_chk
        bra.s   dma_list
.done:  rts

none_list:
        move.l  (a1)+,d0
        beq.s   .done
        move.l  d0,a0
        move.w  #$1234,(a0)             ; nothing takes it
        bsr.w   chk_none
        bra.s   none_list
.done:  rts

        ; 9: load the Z80's program, then have it read every region.
z80_tests:
        TEST    9
        move.w  #$0100,(ZRESET).l
        bsr.w   z80_get
        lea     z80_prog(pc),a0
        lea     (Z80).l,a1
        move.w  #z80_prog_end-z80_prog-1,d0
.load:  move.b  (a0)+,(a1)+
        dbra    d0,.load
        clr.b   (Z_CMD).l
        move.w  #$0000,(ZRESET).l
        moveq   #40,d0
.rst:   dbra    d0,.rst
        move.w  #$0100,(ZRESET).l
        bsr.w   z80_put
        lea     zrd_0(pc),a4
        bsr.s   z80_list
        bsr.w   z80_put
        bsr.w   rv_on
        lea     zrd_1(pc),a4
        bsr.s   z80_list
        bsr.w   z80_put
        bsr.w   rv_off

        ; 10: the Z80 writes "0123..." at each address; the 68000 reads it back.
        TEST    10
        move.w  #2,(BANK_REG).l
        lea     zwr(pc),a4
.zw:    move.l  (a4)+,d0
        beq.s   .zdone
        moveq   #8,d1
        move.l  d0,-(sp)
        bsr.w   z80_get
        lea     digits(pc),a0
        lea     (Z_BUF).l,a1
        moveq   #7,d2
.zc:    move.b  (a0)+,(a1)+
        dbra    d2,.zc
        move.l  (sp),d0
        moveq   #2,d2
        bsr.w   z80_do
        bsr.w   z80_put
        move.l  (sp)+,a0
        lea     digits(pc),a1
        moveq   #8,d1
        bsr.w   compare
        bra.s   .zw
.zdone:
        move.w  #11,(BENCH_TEST).l
.end:   bra.s   .end

; Have the Z80 read each block of the list at A4, and compare with the 68000's own reads.
z80_list:
        move.l  (a4)+,d0
        beq.s   .done
        moveq   #0,d1
        move.w  (a4)+,d1
        move.l  d0,-(sp)
        move.w  d1,-(sp)
        moveq   #1,d2
        bsr.w   z80_do
        move.w  (sp)+,d1
        move.l  (sp)+,a0
        lea     (Z_BUF).l,a1
        bsr.w   compare
        bra.s   z80_list
.done:  rts

;--- tables -----------------------------------------------------------------------------
digits: dc.b    "01234567"
none_0: dc.l    $800000,$840000,$860000,$880200,$9FFFFE,$A15180,$A15200,$A153FE,0
none_1: dc.l    $000100,$200040,$3FFFFE,$800000,$83FFFE,$A15400,$A150FE,0
none_2: dc.l    $880000,$8FFFFE,$900000,$9FFFFE,$800000,0
fixed_ofs:
        dc.l    $8000,$12344,$5AAAA,$7FFFE,-1
bank_ofs:
        dc.l    $8000,$10000,$7FFFE,$80000,$A5A5A,$FFFFE,-1
blocks: dc.l    COMM                    ; address; words - 1, bytes too
        dc.w    7,1
        dc.l    VDP_REGS
        dc.w    5,1
        dc.l    PALETTE
        dc.w    255,0
        dc.l    FB
        dc.w    99,1
        dc.l    FB+$1FF80
        dc.w    63,1
        dc.l    0
dma_0:  dc.l    FIXED+$7FF80            ; source; words
        dc.w    64
        dc.l    BANKED+$FFF00           ; bank 3
        dc.w    128
        dc.l    FB
        dc.w    100
        dc.l    FB_OVER+$1FF80
        dc.w    64
        dc.l    COMM
        dc.w    8
        dc.l    VDP_REGS
        dc.w    6
        dc.l    PALETTE
        dc.w    256
        dc.l    $000040                 ; the vector ROM, then nothing
        dc.w    128
        dc.l    $800000
        dc.w    4
        dc.l    RAM+$400                ; work RAM, as ever
        dc.w    64
        dc.l    0
dma_1:  dc.l    $000080                 ; the vector ROM, then the cartridge
        dc.w    128
        dc.l    $3FFF00
        dc.w    128
        dc.l    CART_RAM
        dc.w    64
        dc.l    $880000                 ; nothing
        dc.w    4
        dc.l    $9FFFF0
        dc.w    4
        dc.l    0
zrd_0:  dc.l    FIXED+$200
        dc.w    96
        dc.l    BANKED+$FFFC0
        dc.w    64
        dc.l    FB+$20
        dc.w    32
        dc.l    FB_OVER+$1FFE0
        dc.w    32
        dc.l    COMM
        dc.w    16
        dc.l    VDP_REGS
        dc.w    12
        dc.l    PALETTE+$1F0
        dc.w    16
        dc.l    MARS_ID
        dc.w    4
        dc.l    $0000E0                 ; the vector ROM, then nothing
        dc.w    64
        dc.l    $83FFF8
        dc.w    8
        dc.l    0
zrd_1:  dc.l    $0000E0                 ; the vector ROM, then the cartridge
        dc.w    64
        dc.l    CART_RAM+$3C
        dc.w    16
        dc.l    $8FFFF8                 ; nothing
        dc.w    8
        dc.l    0
zwr:    dc.l    COMM
        dc.l    VDP_REGS
        dc.l    PALETTE+$20
        dc.l    FB+$12340
        dc.l    FB_OVER+$00400
        dc.l    BANKED+$1238            ; bank 2: the cartridge's RAM
        dc.l    0
        even
z80_prog:
        incbin  "sw/out/s32x_gate1_z80.bin"
z80_prog_end:
        even
image_end:
