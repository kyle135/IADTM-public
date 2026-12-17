; Author: Kyle D. Gilsdorf
;---------------------------------------------------------------------------------------
; Mega Drive timing cartridge (self-written; see ../README.md): how much the 68000 gets
; done in four frames while other things use the buses. For each load it runs a loop from
; one V-interrupt to the fourth after it and saves the number of passes, a long word, in
; battery RAM ($200001, odd bytes), then "DONE". `make timing_check` runs it on md and on
; MAME and prints both (sw/md_timing.py, which names the loads in this order).
; Registers in a loop: D0 = passes, D5 = VCOUNT to stop at, A3 = the load, A4 = results.
;---------------------------------------------------------------------------------------

VCOUNT          equ     $FF0000
BUF             equ     $FF1000
VDP_DATA        equ     $C00000
VDP_CTRL        equ     $C00004
Z80             equ     $A00000
BUSREQ          equ     $A11100
ZRESET          equ     $A11200
RAMREG          equ     $A130F1
RAM             equ     $200001
N_LOADS         equ     14
STACK_TOP       equ     $00FFFE00
FRAMES          equ     4

        org     $000000
        dc.l    STACK_TOP
        dc.l    start
        rept    28
        dc.l    hang
        endr
        dc.l    int6
        rept    33
        dc.l    hang
        endr

        org     $000100
        dc.b    "SEGA MEGA DRIVE "
        dc.b    "IADTM 2026.DEC  "
        dc.b    "MD TIMING                                       "
        dc.b    "MD TIMING                                       "
        org     $0001A0
        dc.l    $00000000,$0001FFFF
        dc.l    $00FF0000,$00FFFFFF
        dc.b    "RA",$F8,$20
        dc.l    $200001,$203FFF
        org     $0001F0
        dc.b    "JUE             "

hang:   bra.s   hang
int6:   addq.w  #1,(VCOUNT).l
        rte

        org     $000400
start:
        move.w  #$2700,sr
        clr.w   (VCOUNT).l
        move.b  #1,(RAMREG).l
        lea     RAM+8*N_LOADS,a4        ; no "DONE" of an earlier run
        moveq   #0,d0
        movep.l d0,0(a4)
        lea     VDP_CTRL,a6
        move.w  #$8004,(a6)
        move.w  #$8174,(a6)             ; display, V-interrupt and DMA on, Mode 5
        move.w  #$8230,(a6)
        move.w  #$8407,(a6)
        move.w  #$8560,(a6)
        move.w  #$8B00,(a6)
        move.w  #$8C81,(a6)             ; H40
        move.w  #$8D3F,(a6)
        move.w  #$8F02,(a6)
        move.w  #$9001,(a6)
        move.l  #$C0000000,(a6)         ; black
        moveq   #31,d1
.cram:  move.l  d0,(VDP_DATA).l
        dbra    d1,.cram
        lea     loads,a2
        lea     RAM,a4
        move.w  #$0100,(BUSREQ).l
        move.w  #$0100,(ZRESET).l
        move.w  #$2500,sr

next:   move.l  (a2)+,d1                ; the Z80's program
        bsr.w   z80
        move.l  (a2)+,d1                ; the load
        beq.s   done
        movea.l d1,a3
        move.w  (VCOUNT).l,d5
        addq.w  #1,d5
.sync:  cmp.w   (VCOUNT).l,d5
        bne.s   .sync
        addq.w  #FRAMES,d5
        moveq   #0,d0
.loop:  jsr     (a3)
        addq.l  #1,d0
        cmp.w   (VCOUNT).l,d5
        bne.s   .loop
        movep.l d0,0(a4)
        addq.l  #8,a4
        bra.s   next

done:   move.l  #"DONE",d0
        movep.l d0,0(a4)
.hang:  bra.s   .hang

; Stop the Z80 and, unless D1 is 0, start the program at D1 (32 bytes).
z80:    move.w  #$0100,(BUSREQ).l
        move.w  #$0100,(ZRESET).l
.grant: btst    #0,(BUSREQ).l
        bne.s   .grant
        tst.l   d1
        beq.s   .off
        movea.l d1,a0
        lea     Z80,a1
        moveq   #31,d1
.copy:  move.b  (a0)+,(a1)+
        dbra    d1,.copy
        move.w  #$0000,(ZRESET).l
        moveq   #10,d1
.rst:   dbra    d1,.rst
        move.w  #$0100,(ZRESET).l
        move.w  #$0000,(BUSREQ).l
.off:   rts

loads:  dc.l    0,nothing
        dc.l    0,romread
        dc.l    0,ramcopy
        dc.l    0,muldiv
        dc.l    0,status
        dc.l    0,fifo
        dc.l    0,dma_ram
        dc.l    0,dma_rom
        dc.l    0,dma_vb
        dc.l    0,fill
        dc.l    z_idle,romread
        dc.l    z_window,romread
        dc.l    z_window,nothing
        dc.l    z_idle,busreq
        dc.l    0,0

;--- loads ------------------------------------------------------------------------------
nothing:
        rts

romread:                                ; 64 bytes of ROM
        lea     start,a0
        rept    16
        move.l  (a0)+,d1
        endr
        rts

ramcopy:                                ; 64 bytes of work RAM
        lea     BUF,a0
        lea     BUF+$100,a1
        rept    16
        move.l  (a0)+,(a1)+
        endr
        rts

muldiv: move.l  #$5A5A,d1
        mulu    #$1234,d1
        divu    #$5678,d1
        lsl.l   #8,d1
        rts

status:                                 ; 16 reads of the VDP's status
        rept    16
        move.w  (a6),d1
        endr
        rts

fifo:                                   ; 64 bytes to VRAM by the data port
        move.l  #$40000000,(a6)
        lea     VDP_DATA,a1
        rept    16
        move.l  d0,(a1)
        endr
        rts

; DMA of 256 words: from work RAM and from ROM; and 3,584 words from work RAM after each
; V-interrupt only, about the most a V-blank holds.
dma_ram:
        move.l  #$93009401,(a6)
        move.l  #$95009688,(a6)         ; BUF
        move.w  #$977F,(a6)
        bra.s   dma_go
dma_rom:
        move.l  #$93009401,(a6)
        move.l  #$95009602,(a6)         ; $000400
        move.w  #$9700,(a6)
dma_go: move.l  #$40000080,(a6)
        rts
dma_vb: move.w  (VCOUNT).l,d1
        cmp.w   (BUF-2).l,d1
        beq.s   .no
        move.w  d1,(BUF-2).l
        move.l  #$9300940E,(a6)
        move.l  #$95009688,(a6)
        move.w  #$977F,(a6)
        bra.s   dma_go
.no:    rts

fill:                                   ; a 256-byte VRAM fill, and wait for it
        move.w  #$8F01,(a6)
        move.l  #$93009401,(a6)
        move.w  #$9780,(a6)
        move.l  #$40000080,(a6)
        move.w  #0,(VDP_DATA).l
.busy:  move.w  (a6),d1
        btst    #1,d1
        bne.s   .busy
        move.w  #$8F02,(a6)
        rts

busreq:                                 ; take the Z80's bus and give it back
        move.w  #$0100,(BUSREQ).l
.grant: btst    #0,(BUSREQ).l
        bne.s   .grant
        move.w  #$0000,(BUSREQ).l
        rts

;--- Z80 programs (32 bytes each) -------------------------------------------------------
z_idle: dc.b    $F3,$18,$FE             ; di; jr $
        dcb.b   29,0
z_window:
        dc.b    $F3,$21,$00,$84         ; di; ld hl,$8400: $000400 in bank 0
        dc.b    $AF,$06,$09             ; xor a; ld b,9
        dc.b    $32,$00,$60,$10,$FB     ; .b: ld ($6000),a; djnz .b
        dcb.b   16,$7E                  ; .r: ld a,(hl), sixteen times
        dc.b    $18,$EE                 ; jr .r
        dcb.b   2,0
        even
        dcb.b   $200,0
