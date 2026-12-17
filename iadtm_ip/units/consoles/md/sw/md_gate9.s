; Author: Kyle D. Gilsdorf
;---------------------------------------------------------------------------------------
; Mega Drive Gate 9 cartridge test (self-written; see ../README.md): battery RAM at
; $200001-$203FFF, odd bytes, in a 4 MiB cartridge, so the RAM hides ROM and $A130F1
; chooses. hvl/md_gate9_tb.sv runs it twice: the first run saves a block, the bench takes
; the RAM out, puts it back and resets, and the second run must find the block.
; The bench reads the bench port in unmapped space:
;   BENCH_TEST  W  the test now running; 9 = all done
;   BENCH_FAIL  W  a check failed: the test id ($EE: an unexpected exception)
;   BENCH_OFF   W  the block is saved: switch off
;
;   1  after reset the ROM is there    5  DMA from the RAM
;   2  byte, word and MOVEP accesses   6  the Z80 reads and writes the RAM
;   3  write protection                7  save a block (first run)
;   4  unmapping                       8  check it (second run, straight after test 1)
; The bench's ROM holds, in every word the program does not set, its word number with
; bits 20-16 XORed into bits 15-11: $8000 at $200000.
; Registers: D7 = current test id.
;---------------------------------------------------------------------------------------

VDP_DATA        equ     $C00000
VDP_CTRL        equ     $C00004
Z80             equ     $A00000
BUSREQ          equ     $A11100
ZRESET          equ     $A11200
RAMREG          equ     $A130F1
RAM             equ     $200001         ; odd bytes
RAM_LAST        equ     $203FFF
SAVE_SIG        equ     RAM             ; "SAVE"
SAVE            equ     $201001         ; 1,024 bytes, then their 16-bit sum
BENCH_TEST      equ     $BFFFF0
BENCH_FAIL      equ     $BFFFF4
BENCH_OFF       equ     $BFFFF8
STACK_TOP       equ     $00FFFE00
PASS_PC         equ     $000200
FAIL_PC         equ     $000210
TIMEOUT         equ     $FFFF

TEST    macro   ; id
        moveq   #\1,d7
        move.w  d7,(BENCH_TEST).l
        endm

EXPECT  macro   ; address, word
        cmp.w   #\2,(\1).l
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
        dc.b    "MD GATE 9 TEST                                  "
        dc.b    "MD GATE 9 TEST                                  "
        org     $0001A0
        dc.l    $00000000,$003FFFFF     ; ROM
        dc.l    $00FF0000,$00FFFFFF     ; work RAM
        dc.b    "RA",$F8,$20            ; battery RAM, odd bytes
        dc.l    RAM,RAM_LAST

        org     PASS_PC
pass:   bra.s   pass

        org     FAIL_PC
failed: move.w  d7,(BENCH_FAIL).l
.hang:  bra.s   .hang
exception:
        move.w  #$EE,(BENCH_FAIL).l
.hang:  bra.s   .hang

;--- helpers ----------------------------------------------------------------------------
; The next byte of the saved block, in D0: D3 is the generator.
next:   mulu    #25173,d3
        add.w   #13849,d3
        move.w  d3,d0
        lsr.w   #8,d0
        rts

;--- tests ------------------------------------------------------------------------------
        org     $000400
start:
        move.w  #$2700,sr

        ; 1: the RAM starts below the end of the ROM, so reset leaves the ROM there.
        TEST    1
        EXPECT  $200000,$8000
        EXPECT  $2003FE,$81FF
        EXPECT  $203FFE,$9FFF
        move.b  #1,(RAMREG).l
        lea     SAVE_SIG,a0
        movep.l 0(a0),d0
        cmp.l   #"SAVE",d0
        beq.w   second

        ; 2: the RAM takes odd bytes; even ones read $FF. ROM goes on after it.
        TEST    2
        lea     RAM,a0
        move.w  #511,d1
        move.b  #$5A,d0
.fill:  move.b  d0,(a0)
        addq.l  #2,a0
        addq.b  #7,d0
        dbra    d1,.fill
        lea     RAM,a0
        move.w  #511,d1
        move.b  #$5A,d0
.chk:   cmp.b   (a0),d0
        bne.w   failed
        cmp.b   #$FF,-1(a0)
        bne.w   failed
        addq.l  #2,a0
        addq.b  #7,d0
        dbra    d1,.chk
        move.w  #$1234,($203FFE).l
        EXPECT  $203FFE,$FF34
        move.b  #$77,($203FFE).l        ; the even byte is nowhere
        EXPECT  $203FFE,$FF34
        lea     $200801,a0
        move.l  #$89ABCDEF,d0
        movep.l d0,0(a0)
        EXPECT  $200800,$FF89
        EXPECT  $200806,$FFEF
        movep.w 2(a0),d1
        cmp.w   #$ABCD,d1
        bne.w   failed
        EXPECT  $204000,$A000
        move.w  #$5555,($204000).l      ; a write to ROM
        EXPECT  $204000,$A000
        EXPECT  $1FFFFE,$87FF

        ; 3: D1 protects it.
        TEST    3
        move.b  #3,(RAMREG).l
        move.b  #$66,($203FFF).l
        EXPECT  $203FFE,$FF34
        move.b  #1,(RAMREG).l
        EXPECT  $203FFE,$FF34
        move.b  #$35,($203FFF).l
        EXPECT  $203FFE,$FF35

        ; 4: D0 takes it away and brings it back as it was.
        TEST    4
        move.b  #0,(RAMREG).l
        EXPECT  $203FFE,$9FFF
        move.b  #$66,($203FFF).l
        EXPECT  $200000,$8000
        move.w  #$0001,(RAMREG-1).l     ; a word write works as well
        EXPECT  $203FFE,$FF35
        EXPECT  $200000,$FF5A

        ; 5: the last 257 words of it and one of the ROM after it to VRAM by DMA.
        TEST    5
        lea     VDP_CTRL,a6
        move.w  #$8114,(a6)             ; display off, DMA on, Mode 5
        move.w  #$8F02,(a6)
        move.w  #$9302,(a6)             ; 258 words
        move.w  #$9401,(a6)
        move.l  #$95FF961E,(a6)        ; from $203DFE
        move.w  #$9710,(a6)
        move.l  #$40000080,(a6)
        move.l  #$00000000,(a6)
        lea     VDP_DATA,a1
        lea     $203DFE,a0
        move.w  #257,d1
.dma:   move.w  (a1),d2
        cmp.w   (a0)+,d2
        bne.w   failed
        dbra    d1,.dma
        cmp.w   #$A000,d2
        bne.w   failed

        ; 6: the Z80 copies 16 bytes from the RAM and writes 16.
        TEST    6
        move.w  #$0100,(BUSREQ).l
        move.w  #$0100,(ZRESET).l
        lea     z80_prog,a0
        lea     Z80,a1
        move.w  #z80_end-z80_prog-1,d0
.load:  move.b  (a0)+,(a1)+
        dbra    d0,.load
        move.b  #0,(Z80+$1F00).l
        move.w  #$0000,(ZRESET).l
        nop
        nop
        nop
        nop
        move.w  #$0100,(ZRESET).l
        move.w  #$0000,(BUSREQ).l
        move.w  #200,d5
.wait:  move.w  #100,d0                 ; leave it the bus for a while
.delay: dbra    d0,.delay
        move.w  #$0100,(BUSREQ).l
.grant: btst    #0,(BUSREQ).l
        bne.s   .grant
        cmp.b   #$A5,(Z80+$1F00).l
        beq.s   .ran
        move.w  #$0000,(BUSREQ).l
        dbra    d5,.wait
        bra.w   failed
.ran:   lea     Z80+$1E00,a0
        lea     $200101,a1
        lea     $200201,a2
        moveq   #15,d1
.z:     move.b  (a0)+,d0
        cmp.b   (a1),d0
        bne.w   failed
        not.b   d0
        cmp.b   (a2),d0
        bne.w   failed
        addq.l  #2,a1
        addq.l  #2,a2
        dbra    d1,.z
        move.w  #$0000,(BUSREQ).l

        ; 7: save the block, protect it, and wait for the end.
        TEST    7
        lea     SAVE,a0
        move.w  #$2026,d3
        moveq   #0,d2
        move.w  #1023,d1
.save:  bsr.w   next
        move.b  d0,(a0)
        addq.l  #2,a0
        add.w   d0,d2
        dbra    d1,.save
        movep.w d2,0(a0)
        lea     SAVE_SIG,a0
        move.l  #"SAVE",d0
        movep.l d0,0(a0)
        move.b  #2,(RAMREG).l
        move.w  d7,(BENCH_OFF).l
.hang:  bra.s   .hang

        ; 8: the second run.
second: TEST    8
        lea     SAVE,a0
        move.w  #$2026,d3
        moveq   #0,d2
        move.w  #1023,d1
.load2: bsr.w   next
        cmp.b   (a0),d0
        bne.w   failed
        addq.l  #2,a0
        add.w   d0,d2
        dbra    d1,.load2
        movep.w 0(a0),d0
        cmp.w   d0,d2
        bne.w   failed
        TEST    9
        jmp     (PASS_PC).l

;--- data -------------------------------------------------------------------------------
        even
z80_prog:
        incbin  "sw/out/md_gate9_z80.bin"
z80_end:
        even
