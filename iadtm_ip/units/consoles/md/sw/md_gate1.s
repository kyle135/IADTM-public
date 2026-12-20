; Author: Kyle D. Gilsdorf
;---------------------------------------------------------------------------------------
; Mega Drive Gate 1 cartridge test (self-written; see ../README.md).
;
; Built with mot_68000's vasm into a cartridge image at $000000. There is no BIOS: the
; 68000 takes its reset vectors from the cartridge, checks every region of the CPU
; memory map from software, and loops at PASS_PC. hvl/md_tb.sv watches every bus cycle
; as well (decode, offsets, cycle length) and reads the bench port below, which sits
; in unmapped space:
;
;   BENCH_TEST   W  the test now running (1-13; 13 = all done)
;   BENCH_DELAY  W  ready delays from the next cycle, in bus states after /AS:
;                   bits 7-4 cartridge reads, bits 3-0 devices
;   BENCH_FAIL   W  a check failed: the test id
;
; The bench's /TIME stand-in answers reads with $3 in bits 15-12 and the low 12 bits
; of the word offset the map gave it. The I/O region is md_io itself (Gate 2), Z80
; space and BUSREQ/RESET are md_zbus (Gate 3), and the VDP is md_vdp (Gate 4). The cartridge model holds this image, and every word past it holds
; pattern(word index) = index[15:0] ^ (index[20:16] << 11).
;
; Registers: D7 = current test id. No exceptions are expected; every vector but the
; reset pair lands on `exception`, which reports test id $EE.
;---------------------------------------------------------------------------------------

WRAM            equ     $FF0000
Z80             equ     $A00000
IO              equ     $A10000
CTRL            equ     $A11000
TIME            equ     $A13000
VDP             equ     $C00000
BENCH_TEST      equ     $BFFFF0
BENCH_DELAY     equ     $BFFFF2
BENCH_FAIL      equ     $BFFFF4
STACK_TOP       equ     $01000000       ; first push lands at $FFFFFC
PASS_PC         equ     $000200
FAIL_PC         equ     $000210

;--- macros -----------------------------------------------------------------------------

TEST    macro   ; id
        moveq   #\1,d7
        move.w  d7,(BENCH_TEST).l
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

; A cartridge word past the image: byte address.
PAT     macro
        CHKW    \1,((((\1)>>1)&$FFFF)^((((\1)>>17)&$1F)<<11))
        endm

; A stand-in device read: address, tag, region base, offset mask, offset shift.
STUB    macro
        CHKW    \1,(((\2)<<12)|((((((\1)-(\3))&(\4))>>(\5)))&$FFF))
        endm

;--- vectors -------------------------------------------------------------------------------
        org     $000000
        dc.l    STACK_TOP               ; 0: reset SSP
        dc.l    start                   ; 1: reset PC
        rept    62
        dc.l    exception
        endr

;--- header (the cartridge header a console reads; nothing here checks it) -------------
        org     $000100
        dc.b    "SEGA MEGA DRIVE "
        dc.b    "IADTM 2026.DEC  "
        dc.b    "MD GATE 1 TEST                                  "
        dc.b    "MD GATE 1 TEST                                  "

        org     PASS_PC
pass:   bra.s   pass

        org     FAIL_PC
failed: move.w  d7,(BENCH_FAIL).l
.hang:  bra.s   .hang
exception:
        move.w  #$EE,(BENCH_FAIL).l
.hang:  bra.s   .hang

;--- tests ------------------------------------------------------------------------------
        org     $000300
start:
        ; 1: work RAM by word, at both ends and the middle.
        TEST    1
        move.w  #$1234,(WRAM).l
        move.w  #$A5C3,(WRAM+$7FFE).l
        move.w  #$0FF0,(WRAM+$FFFE).l
        CHKW    WRAM,$1234
        CHKW    WRAM+$7FFE,$A5C3
        CHKW    WRAM+$FFFE,$0FF0

        ; 2: work RAM by byte: even and odd lanes, read back by byte and by word.
        TEST    2
        move.w  #$0000,(WRAM+$100).l
        move.b  #$5A,(WRAM+$100).l
        move.b  #$C3,(WRAM+$101).l
        CHKB    WRAM+$100,$5A
        CHKB    WRAM+$101,$C3
        CHKW    WRAM+$100,$5AC3
        move.b  #$11,(WRAM+$101).l
        CHKW    WRAM+$100,$5A11
        ; TAS sets the flags from the byte it reads; its write never reaches work RAM.
        move.w  #$0041,(WRAM+$104).l
        tas     (WRAM+$104).l
        bne.w   failed
        tas     (WRAM+$105).l
        beq.w   failed
        bmi.w   failed
        CHKW    WRAM+$104,$0041
        move.b  #$92,(WRAM+$104).l      ; an ordinary write still does
        tas     (WRAM+$104).l
        bpl.w   failed
        CHKW    WRAM+$104,$9241

        ; 3: long words, the stack and MOVEM.
        TEST    3
        move.l  #$DEADBEEF,(WRAM+$200).l
        CHKL    WRAM+$200,$DEADBEEF
        CHKW    WRAM+$202,$BEEF
        move.l  #$01020304,d0
        move.l  #$A0B0C0D0,d1
        movem.l d0-d1,-(sp)
        moveq   #0,d0
        moveq   #0,d1
        movem.l (sp)+,d0-d1
        cmp.l   #$01020304,d0
        bne.w   failed
        cmp.l   #$A0B0C0D0,d1
        bne.w   failed
        bsr.s   .sub
        bra.s   .back
.sub:   rts
.back:

        ; 4: work RAM mirrors: $E00000-$FEFFFF fold onto $FF0000-$FFFFFF.
        TEST    4
        move.w  #$4321,($E01234).l
        CHKW    WRAM+$1234,$4321
        CHKW    $F51234,$4321
        move.b  #$77,($F0FFFF).l
        CHKB    WRAM+$FFFF,$77
        move.w  #$6789,(WRAM+$2468).l
        CHKW    $EE2468,$6789

        ; 5: the cartridge past the image, and a write there, which changes nothing.
        TEST    5
        PAT     $001000
        PAT     $0ABCDE
        PAT     $100000
        PAT     $200002
        PAT     $2A5A56
        PAT     $3FFFFE
        move.w  #$0000,($100000).l
        PAT     $100000
        CHKB    $123457,(((($123456>>1)&$FFFF)^((($123456>>17)&$1F)<<11))&$FF)

        ; 6: Z80 space (md_zbus since Gate 3; the Z80 is held in reset): RAM bytes at
        ; both lanes, a word write (the even byte), a word read (the byte on both
        ; lanes), the $2000 mirror, the YM2612 status, the bank register and
        ; unmapped Z80 space.
        TEST    6
        move.b  #$12,(Z80+$0001).l
        move.b  #$34,(Z80+$0000).l
        CHKB    Z80+$0001,$12
        CHKB    Z80+$0000,$34
        CHKW    Z80+$0000,$3434
        move.w  #$A5C3,(Z80+$1FFE).l    ; writes $A5 at $1FFE only
        CHKB    Z80+$1FFE,$A5
        CHKB    Z80+$3FFE,$A5           ; the mirror
        move.b  #$77,(Z80+$3FFF).l
        CHKB    Z80+$1FFF,$77
        CHKW    Z80+$4000,$0000         ; YM2612 status: timers idle
        move.b  #$01,(Z80+$6000).l      ; bank register
        CHKW    Z80+$6000,$FFFF
        CHKW    Z80+$7000,$FFFF
        CHKW    Z80+$8000,$FFFF
        move.w  #$3456,(Z80+$8000).l

        ; 7: I/O (md_io since Gate 2): the version on both lanes, reset values, and
        ; registers at A4-A1 written by byte and read back. No controller is attached,
        ; so input pins read high.
        TEST    7
        CHKW    IO,$A0A0
        CHKB    IO+$01,$A0
        CHKB    IO+$09,$00
        CHKB    IO+$0F,$FF
        CHKB    IO+$13,$00
        CHKB    IO+$07,$7F              ; port 3: data 0, every pin an input, high
        move.b  #$40,(IO+$09).l         ; port 1 TH an output
        CHKB    IO+$09,$40
        move.b  #$00,(IO+$03).l
        CHKB    IO+$03,$3F              ; TH (output) low, the rest pulled high
        move.b  #$5A,(IO+$1B).l         ; port 3 TxData
        CHKW    IO+$1A,$5A5A
        move.b  #$00,(IO+$09).l

        ; 8: memory mode, BUSREQ and RESET (md_zbus since Gate 3): A9-A8, each
        ; mirrored through $100 bytes. BUSREQ reads D8 = 1 until it is set; with the
        ; Z80 in reset the bus is granted at once. RESET stays 0 (the Z80 never runs).
        TEST    8
        CHKW    CTRL+$100,$0100
        CHKW    CTRL+$1FE,$0100         ; mirror
        CHKW    CTRL,$0000
        CHKW    CTRL+$200,$0000
        move.w  #$0100,(CTRL+$100).l
        CHKW    CTRL+$100,$0000
        CHKW    CTRL+$1F0,$0000
        move.b  #$00,(CTRL+$101).l      ; odd byte: ignored
        CHKW    CTRL+$100,$0000
        move.b  #$00,(CTRL+$100).l
        CHKW    CTRL+$100,$0100
        move.w  #$0000,(CTRL+$200).l
        move.w  #$0000,(CTRL+$0F0).l

        ; 9: the cartridge's /TIME registers, A7-A1.
        TEST    9
        STUB    TIME,$3,TIME,$FF,1
        STUB    TIME+$F0,$3,TIME,$FF,1
        STUB    TIME+$FE,$3,TIME,$FF,1
        move.b  #$01,(TIME+$F1).l

        ; 10: the VDP (md_vdp): status and its mirror (FIFO empty, V-blank with the
        ; display off; F and H-blank vary), a register write, a VRAM round trip
        ; through both data-port addresses, the HV counter's first and last mirrors,
        ; the PSG, and the unused ports.
        TEST    10
        move.w  (VDP+$04).l,d0
        and.w   #$FF7B,d0
        cmp.w   #$3608,d0
        bne.w   failed
        move.w  (VDP+$06).l,d0
        and.w   #$FF7B,d0
        cmp.w   #$3608,d0
        bne.w   failed
        move.w  #$8F02,(VDP+$04).l      ; auto-increment 2
        move.l  #$40000000,(VDP+$04).l  ; VRAM write at $0000
        move.w  #$1234,(VDP).l
        move.w  #$5678,(VDP+$02).l
        move.l  #$00000000,(VDP+$04).l  ; VRAM read at $0000
        CHKW    VDP,$1234
        CHKW    VDP+$02,$5678
        move.w  (VDP+$08).l,d0
        move.w  (VDP+$0E).l,d0
        CHKW    VDP+$10,$FFFF
        CHKW    VDP+$1C,$FFFF
        move.b  #$9F,(VDP+$11).l

        ; 11: unmapped space reads $FFFF and ignores writes.
        TEST    11
        CHKW    $400000,$FFFF
        CHKW    $800000,$FFFF
        CHKW    $9FFFFE,$FFFF
        CHKW    $A10020,$FFFF
        CHKW    $A11300,$FFFF
        CHKW    $A14000,$FFFF
        CHKW    $B00000,$FFFF
        CHKW    $C00020,$FFFF
        CHKW    $DFFFFE,$FFFF
        move.w  #$0000,($A14000).l
        CHKW    $A14000,$FFFF

        ; 12: ready delays: cartridge reads and device cycles wait for their ready
        ; inputs, 0 to 9 bus states late; work RAM never waits.
        TEST    12
        moveq   #0,d1                   ; cartridge delay
.sweep: move.w  d1,d0
        lsl.w   #4,d0
        moveq   #9,d2
        sub.w   d1,d2                   ; device delay = 9 - cartridge delay
        or.w    d2,d0
        move.w  d0,(BENCH_DELAY).l
        PAT     $1FFFFE
        STUB    TIME+$10,$3,TIME,$FF,1
        move.w  #$1111,(IO+$02).l
        CHKW    WRAM,$1234
        addq.w  #1,d1
        cmp.w   #10,d1
        bne.s   .sweep
        move.w  #$0000,(BENCH_DELAY).l

        ; 13: done.
        TEST    13
        jmp     (PASS_PC).l
