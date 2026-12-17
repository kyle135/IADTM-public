; Author: Kyle D. Gilsdorf
;---------------------------------------------------------------------------------------
; Mega Drive Gate 4 cartridge test (self-written; see ../README.md): the VDP's ports,
; registers, memories, FIFO and interrupts, from the 68000 and from the Z80. The Z80
; program is sw/md_gate4_z80.asm (assembled by sw/z80asm.py and included below).
;
; hvl/md_gate4_tb.sv runs it and reads the bench port in unmapped space:
;   BENCH_TEST  W  the test now running (1-12; 12 = all done)
;   BENCH_FAIL  W  a check failed: the test id ($EE: an unexpected exception)
;
; The level 6 handler counts frames (VCOUNT) and moves the H-interrupts counted by the
; level 4 handler over the last frame into HLAST. Registers: D7 = current test id.
;---------------------------------------------------------------------------------------

VCOUNT          equ     $FF0000         ; word: V-interrupts taken
HCOUNT          equ     $FF0002         ; word: H-interrupts this frame
HLAST           equ     $FF0004         ; word: H-interrupts in the last whole frame
VDP_DATA        equ     $C00000
VDP_CTRL        equ     $C00004
VDP_V           equ     $C00008
PSG             equ     $C00011
Z80             equ     $A00000
Z_STATE         equ     Z80+$1F00
Z_INTS          equ     Z80+$1F01
Z_CMD           equ     Z80+$1F02
Z_DONE          equ     Z80+$1F03
Z_V0            equ     Z80+$1F04
Z_V1            equ     Z80+$1F05
Z_STAT_HI       equ     Z80+$1F06
BUSREQ          equ     $A11100
ZRESET          equ     $A11200
BENCH_TEST      equ     $BFFFF0
BENCH_FAIL      equ     $BFFFF4
STACK_TOP       equ     $00FFFE00
PASS_PC         equ     $000200
FAIL_PC         equ     $000210
TIMEOUT         equ     $FFFF           ; polls before a wait counts as failed

;--- macros -----------------------------------------------------------------------------

TEST    macro   ; id
        moveq   #\1,d7
        move.w  d7,(BENCH_TEST).l
        endm

CHKW    macro   ; address, value
        cmp.w   #(\2)&$FFFF,(\1).l
        bne.w   failed
        endm

VREG    macro   ; register word
        move.w  #\1,(VDP_CTRL).l
        endm

VCMD    macro   ; command long
        move.l  #\1,(VDP_CTRL).l
        endm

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
        dc.b    "MD GATE 4 TEST                                  "
        dc.b    "MD GATE 4 TEST                                  "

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
        move.w  (HCOUNT).l,(HLAST).l
        clr.w   (HCOUNT).l
        rte

int4:   addq.w  #1,(HCOUNT).l
        rte

;--- helpers ----------------------------------------------------------------------------
; Wait until D0 more V-interrupts have been taken.
wait_vints:
        add.w   (VCOUNT).l,d0
        move.w  #TIMEOUT,d6
.w:     cmp.w   (VCOUNT).l,d0
        beq.s   .ok
        dbra    d6,.w
        bra.w   failed
.ok:    rts

; Wait until the V counter reads D0 (a byte).
wait_line:
        move.w  #TIMEOUT,d6
.w:     cmp.b   (VDP_V).l,d0
        beq.s   .ok
        dbra    d6,.w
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

; Run Z80 command D0 and wait for it.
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
.done:  rts

; D1 = the Z80's interrupt count, read at line $10 of the next frame.
z80_ints:
        moveq   #1,d0
        bsr.w   wait_vints
        moveq   #$10,d0
        bsr.w   wait_line
        bsr.s   z80_get
        moveq   #0,d1
        move.b  (Z_INTS).l,d1
        bsr.s   z80_put
        rts

;--- tests ------------------------------------------------------------------------------
        org     $000400
start:
        move.w  #$2700,sr
        clr.l   (VCOUNT).l
        clr.w   (HLAST).l

        ; 1: status out of reset: FIFO empty, V-blank (display off); F and H-blank vary.
        TEST    1
        move.w  (VDP_CTRL).l,d0
        and.w   #$FF7B,d0
        cmp.w   #$3608,d0
        bne.w   failed

        ; 2: the register set for the memory tests: Mode 5, display off, H32,
        ; increment 2.
        TEST    2
        VREG    $8004
        VREG    $8104
        VREG    $8C00
        VREG    $8F02
        VREG    $8A00
        VREG    $8B00

        ; 3: VRAM: 512 long writes at $C000 read back as 1,024 words; an odd address.
        TEST    3
        VCMD    $40000003               ; VRAM write $C000
        lea     VDP_DATA,a0
        move.l  #$01234567,d1
        move.w  #511,d0
.wr:    move.l  d1,(a0)
        add.l   #$02040608,d1
        dbra    d0,.wr
        VCMD    $00000003               ; VRAM read $C000
        move.l  #$01234567,d1
        move.w  #511,d0
.rd:    move.l  d1,d2
        swap    d2
        cmp.w   (a0),d2                 ; high word first
        bne.w   failed
        cmp.w   (a0),d1
        bne.w   failed
        add.l   #$02040608,d1
        dbra    d0,.rd
        VCMD    $40010000               ; VRAM write $0001: bytes swapped
        move.w  #$1234,(a0)
        VCMD    $00000000
        CHKW    VDP_DATA,$3412

        ; 4: CRAM: 64 colours, read back in the 9-bit format.
        TEST    4
        VCMD    $C0000000
        moveq   #0,d1
        moveq   #63,d0
.cw:    move.w  d1,(a0)
        add.w   #$0123,d1
        dbra    d0,.cw
        VCMD    $00000020
        moveq   #0,d1
        moveq   #63,d0
.cr:    move.w  (a0),d2
        move.w  d1,d3
        and.w   #$0EEE,d3
        cmp.w   d3,d2
        bne.w   failed
        add.w   #$0123,d1
        dbra    d0,.cr

        ; 5: VSRAM: 40 entries of 11 bits.
        TEST    5
        VCMD    $40000010
        move.w  #$0400,d1
        moveq   #39,d0
.sw:    move.w  d1,(a0)
        add.w   #$0135,d1
        dbra    d0,.sw
        VCMD    $00000010
        move.w  #$0400,d1
        moveq   #39,d0
.sr:    move.w  (a0),d2
        move.w  d1,d3
        and.w   #$07FF,d3
        cmp.w   d3,d2
        bne.w   failed
        add.w   #$0135,d1
        dbra    d0,.sr

        ; 6: the FIFO on an active H40 line: eight quick VRAM writes fill it (the
        ; 68000 waits), the status shows FULL, then EMPTY once it drains; the words
        ; read back.
        TEST    6
        VREG    $8C81
        VREG    $8144
        moveq   #$20,d0
        bsr.w   wait_line
        VCMD    $40000002               ; VRAM write $8000
        move.w  #$A000,d1
        rept    8
        move.w  d1,(a0)
        addq.w  #1,d1
        endr
        btst    #0,(VDP_CTRL).l         ; D8: FULL
        beq.w   failed
        move.w  #TIMEOUT,d6
.empty: btst    #1,(VDP_CTRL).l         ; D9: EMPTY
        bne.s   .drained
        dbra    d6,.empty
        bra.w   failed
.drained:
        VCMD    $00000002
        move.w  #$A000,d1
        moveq   #7,d0
.fr:    cmp.w   (a0),d1
        bne.w   failed
        addq.w  #1,d1
        dbra    d0,.fr

        ; 7: V-interrupts: three taken at mask 5.
        TEST    7
        VREG    $8164
        move.w  #$2500,sr
        moveq   #3,d0
        bsr.w   wait_vints

        ; 8: H-interrupts a frame: 7 in H40 with register 10 = 31 (after lines 31,
        ; 63, ..., 223), then 2 in H32 with 99 (after lines 99 and 199).
        TEST    8
        VREG    $8A1F
        VREG    $8014
        move.w  #$2300,sr
        moveq   #3,d0
        bsr.w   wait_vints
        cmp.w   #7,(HLAST).l
        bne.w   failed
        VREG    $8C00
        VREG    $8A63
        moveq   #3,d0
        bsr.w   wait_vints
        cmp.w   #2,(HLAST).l
        bne.w   failed
        VREG    $8004

        ; 9: the Z80 takes the VDP's V-interrupt on /INT: three in three frames.
        TEST    9
        bsr.w   z80_get
        lea     Z80+$1F00,a1
        moveq   #$7F,d0
.clr:   move.b  #0,(a1)+
        dbra    d0,.clr
        lea     z80_prog(pc),a1
        lea     Z80,a2
        move.w  #Z80_PROG_LEN-1,d0
.copy:  move.b  (a1)+,(a2)+
        dbra    d0,.copy
        move.w  #$0100,(ZRESET).l
        bsr.w   z80_put
        move.w  #TIMEOUT,d5
.st:    bsr.w   z80_get
        move.b  (Z_STATE).l,d1
        bsr.w   z80_put
        cmp.b   #$5A,d1
        beq.s   .started
        dbra    d5,.st
        bra.w   failed
.started:
        bsr.w   z80_ints
        move.w  d1,d4
        bsr.w   z80_ints                ; three frames later
        bsr.w   z80_ints
        bsr.w   z80_ints
        sub.b   d4,d1
        cmp.b   #3,d1
        bne.w   failed

        ; 10: the Z80 reads the V counter and the status through the window, then
        ; writes the PSG.
        TEST    10
        moveq   #1,d0
        bsr.w   z80_cmd
        bsr.w   z80_get
        move.b  (Z_V0).l,d1
        cmp.b   (Z_V1).l,d1
        beq.w   failed
        move.b  (Z_STAT_HI).l,d1
        and.b   #$FC,d1
        cmp.b   #$34,d1
        bne.w   failed
        bsr.w   z80_put
        moveq   #2,d0
        bsr.w   z80_cmd

        ; 11: the 68000 writes the PSG.
        TEST    11
        move.b  #$9F,(PSG).l

        ; 12: done.
        TEST    12
        move.w  #$2700,sr
        jmp     (PASS_PC).l

;--- data -------------------------------------------------------------------------------
        even
z80_prog:
        incbin  "sw/out/md_gate4_z80.bin"
z80_prog_end:
Z80_PROG_LEN    equ     z80_prog_end-z80_prog
        even
