; Author: Kyle D. Gilsdorf
;---------------------------------------------------------------------------------------
; Neo Geo Gate 1 system ROM test (self-written; see ../README.md).
;
; Built with mot_68000's vasm into a 128 KiB system ROM image ($C00000-$C1FFFF). The
; 68000 boots from it through the BIOS vectors that ng_cpu_map maps over $000000-$00007F
; at reset, checks every region of the CPU memory map from software, and jumps to
; PASS_PC. hvl/ng_tb.sv watches every bus cycle as well (decode, offsets, wait states)
; and reads the bench port below, which sits in unmapped space:
;
;   BENCH_TEST  W  the test now running (1-16; 16 = all done)
;   BENCH_WAIT  W  cartridge wait pins from the next cycle: bit 2 ROMWAIT, bits 1-0 PWAIT
;   BENCH_FAIL  W  a check failed: the test id
;
; The bench's stand-in devices answer reads with a tag (the region's address nibble) in
; bits 15-12 and the low 12 bits of the word offset the map gave them. Since Gate 2 the
; I/O and system latch regions are ng_io: tests 9 and 10 read its registers with the
; joypad and status inputs ng_tb holds fixed (P1 $E1, P2 $D2, REG_STATUS_A $C3,
; REG_STATUS_B $76); the Z80 runs sw/ng_idle_z80.s, so its reply is $00. The P ROM model holds pattern(word index) =
; index[15:0] ^ (index[19:16] << 12).
;
; Registers: D7 = current test id. No exceptions are expected; every vector but the
; reset pair lands on `exception`, which reports test id $EE.
;---------------------------------------------------------------------------------------

SROM            equ     $C00000
WRAM            equ     $100000
PWIN            equ     $200000
IO              equ     $300000
SYS             equ     $3A0000
LSPC            equ     $3C0000
PAL             equ     $400000
MCARD           equ     $800000
REG_SWPBIOS     equ     $3A0003         ; write: BIOS vectors over $000000-$00007F
REG_SWPROM      equ     $3A0013         ; write: cartridge vectors
BENCH_TEST      equ     $FFFFF0
BENCH_WAIT      equ     $FFFFF2
BENCH_FAIL      equ     $FFFFF4
STACK_TOP       equ     $00110000       ; top of work RAM
PASS_PC         equ     SROM+$100
FAIL_PC         equ     SROM+$180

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

; A P ROM word: address, P ROM byte offset.
PAT     macro
        CHKW    \1,((((\2)>>1)&$FFFF)^((((\2)>>17)&$F)<<12))
        endm

; A stand-in device read: address, tag, region base, mirror mask.
STUB    macro
        CHKW    \1,(((\2)<<12)|((((((\1)-(\3))&(\4))>>1))&$FFF))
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
failed:   move.w  d7,(BENCH_FAIL).l
.hang:  bra.s   .hang
exception:
        move.w  #$EE,(BENCH_FAIL).l
.hang:  bra.s   .hang

sig:    dc.w    $C0DE,$1E57             ; read back through every system ROM copy

;--- tests ------------------------------------------------------------------------------
        org     SROM+$200
start:
        move.w  #$2700,sr

;--- 1: work RAM by word ----------------------------------------------------------------
        TEST    1
        move.w  #$1234,(WRAM).l
        move.w  #$5678,(WRAM+2).l
        CHKW    WRAM,$1234
        CHKW    WRAM+2,$5678
        move.w  #$FFFF,(WRAM+$FFFE).l
        CHKW    WRAM+$FFFE,$FFFF
        lea     (WRAM+$100).l,a0
        move.w  #$A5C3,(a0)+
        move.w  #$3CA5,(a0)
        move.w  -(a0),d0
        cmp.w   #$A5C3,d0
        bne.w   failed

;--- 2: work RAM by byte ----------------------------------------------------------------
        TEST    2
        move.w  #$0000,(WRAM+$10).l
        move.b  #$5A,(WRAM+$10).l       ; even byte: /UDS only
        CHKW    WRAM+$10,$5A00
        move.b  #$A5,(WRAM+$11).l       ; odd byte: /LDS only
        CHKW    WRAM+$10,$5AA5
        move.w  #$1122,(WRAM+$12).l
        CHKB    WRAM+$12,$11
        CHKB    WRAM+$13,$22
        move.w  #$FFFF,(WRAM+$14).l
        move.b  #$00,(WRAM+$15).l
        CHKW    WRAM+$14,$FF00
        move.b  #$00,(WRAM+$14).l
        CHKW    WRAM+$14,$0000
        lea     (WRAM+$20).l,a0
        moveq   #7,d0
.fill:  move.b  d0,(a0)+                ; bytes 7..0 at $100020-$100027
        dbra    d0,.fill
        CHKL    WRAM+$20,$07060504
        CHKL    WRAM+$24,$03020100

;--- 3: work RAM by long, and the stack -------------------------------------------------
        TEST    3
        move.l  #$89ABCDEF,(WRAM+$30).l
        CHKW    WRAM+$30,$89AB
        CHKW    WRAM+$32,$CDEF
        CHKL    WRAM+$30,$89ABCDEF
        bsr.s   .sub                    ; pushes the return address at $10FFFC
.ret:   bra.s   .back
.sub:   CHKL    $10FFFC,.ret
        rts
.back:

;--- 4: work RAM mirror over $100000-$1FFFFF --------------------------------------------
        TEST    4
        move.w  #$BEEF,(WRAM+$40).l
        CHKW    $110040,$BEEF
        CHKW    $180040,$BEEF
        CHKW    $1F0040,$BEEF
        move.w  #$CAFE,($1FFFFE).l
        CHKW    $10FFFE,$CAFE
        move.b  #$42,($15F301).l        ; $10F300 up is ordinary RAM to the hardware
        CHKB    $10F301,$42

;--- 5: P ROM fixed bank, $000080-$0FFFFF -----------------------------------------------
        TEST    5
        PAT     $000080,$000080
        PAT     $000100,$000100
        PAT     $012346,$012346
        PAT     $080000,$080000
        PAT     $0FFFFE,$0FFFFE
        move.w  #$0000,($000100).l      ; ROM: the write is ignored
        PAT     $000100,$000100

;--- 6: vector swap (REG_SWPROM, REG_SWPBIOS) -------------------------------------------
        TEST    6
        CHKL    $000000,STACK_TOP       ; BIOS vectors from reset
        CHKL    $000004,start
        move.b  #0,(REG_SWPROM).l
        PAT     $000000,$000000
        PAT     $000004,$000004
        PAT     $00007E,$00007E
        move.b  #0,(REG_SWPBIOS).l
        CHKL    $000000,STACK_TOP
        CHKL    $000004,start
        PAT     $000080,$000080         ; just past the swapped range

;--- 7: P ROM window, $200000-$2FFFFF ---------------------------------------------------
        TEST    7
        PAT     $200000,$100000
        PAT     $212346,$112346
        PAT     $2FFFFE,$1FFFFE
        move.w  #$0003,(PWIN).l         ; a bank write (a strobe only at Gate 1)
        PAT     $200000,$100000

;--- 8: system ROM mirror over $C00000-$CFFFFF ------------------------------------------
        TEST    8
        CHKW    sig,$C0DE
        CHKW    sig+$20000,$C0DE
        CHKW    sig+$40000,$C0DE
        CHKW    sig+$60000,$C0DE
        CHKW    sig+$80000,$C0DE
        CHKW    sig+$A0000,$C0DE
        CHKW    sig+$C0000,$C0DE
        CHKW    sig+$E0000,$C0DE
        CHKW    sig+$E0002,$1E57
        CHKW    $C1FFFC,$E0D1           ; the image's last words, through the first
        CHKW    $CFFFFE,$E0D2           ; and the last copy
        move.w  #$0000,(SROM).l         ; ROM: the write is ignored
        CHKW    SROM,$0011

;--- 9: I/O, $300000-$39FFFF (ng_io since Gate 2) ---------------------------------------
        TEST    9
        CHKW    $300000,$E1FF           ; REG_P1CNT, REG_DIPSW ($FF on the AES)
        CHKW    $300002,$E1FF
        CHKW    $31FFFE,$E1FF
        CHKW    $320000,$00C3           ; REG_SOUND (Z80 reply), REG_STATUS_A
        CHKW    $3401FE,$D2FF           ; REG_P2CNT
        CHKW    $360000,$FFFF           ; nothing in $360000-$37FFFF
        CHKW    $380000,$76FF           ; REG_STATUS_B
        CHKW    $39FFFE,$76FF
        CHKB    $300000,$E1
        CHKB    $300001,$FF
        move.b  #0,($300001).l          ; REG_DIPSW (the watchdog kick)
        move.w  #$1234,($380000).l      ; REG_POUTPUT

;--- 10: system latches, $3A0000-$3A001F ------------------------------------------------
        TEST    10
        CHKW    $3A0000,$FFFF           ; write-only latches (ng_io since Gate 2)
        CHKW    $3A001E,$FFFF
        CHKW    $3A0020,$FFFF           ; past the latches: unmapped
        move.b  #0,($3A0001).l          ; REG_NOSHADOW
        move.b  #0,($3A0011).l          ; REG_SHADOW

;--- 11: LSPC, $3C0000-$3C000F (ng_lspc since Gate 4) ----------------------------------
        TEST    11
        move.w  #$0001,($3C0004).l      ; REG_VRAMMOD
        CHKW    $3C0004,$0001
        CHKW    $3C000C,$0001           ; offsets 4-7 read as 0-3
        move.w  #$7000,($3C0000).l      ; REG_VRAMADDR
        move.w  #$1234,($3C0002).l      ; REG_VRAMRW: $7000, then the address is $7001
        move.w  #$7000,($3C0000).l
        CHKW    $3C0002,$1234
        CHKW    $3C0000,$1234
        CHKW    $3C0010,$FFFF           ; past the registers: unmapped
        move.w  #$0007,($3C000C).l      ; REG_IRQACK

;--- 12: palette RAM, $400000-$7FFFFF, 8 KiB mirrored (ng_palette since Gate 4) ---------
        TEST    12
        move.w  #$1234,(PAL).l
        CHKW    $402000,$1234           ; mirrors
        CHKW    $7FE000,$1234
        move.w  #$5555,($5ABCDE).l
        CHKW    $401CDE,$5555
        move.w  #$ABCD,($401FFE).l
        CHKW    $7FFFFE,$ABCD
        move.w  #$7FFF,(PAL).l
        move.b  #$00,($7FFFFF).l        ; the odd byte of $401FFE only
        CHKW    $401FFE,$AB00
        CHKW    PAL,$7FFF

;--- 13: memory card, $800000-$BFFFFF ---------------------------------------------------
        TEST    13
        STUB    $800000,$8,MCARD,$3FFFFF
        STUB    $812344,$8,MCARD,$3FFFFF
        STUB    $BFFFFE,$8,MCARD,$3FFFFF
        move.b  #$55,($800001).l

;--- 14: unmapped space -----------------------------------------------------------------
        TEST    14
        CHKW    $3B0000,$FFFF
        CHKW    $3C0010,$FFFF
        CHKW    $3E0000,$FFFF
        CHKW    $3FFFFE,$FFFF
        CHKW    $D00000,$FFFF
        CHKW    $E12344,$FFFF
        CHKW    $FFFFE0,$FFFF
        move.w  #$0000,($D00000).l
        CHKW    $D00000,$FFFF

;--- 15: ROMWAIT and PWAIT, every setting -----------------------------------------------
        TEST    15
        moveq   #0,d1
.waits: move.w  d1,(BENCH_WAIT).l
        PAT     $000100,$000100
        PAT     $200100,$100100
        addq.w  #1,d1
        cmp.w   #8,d1
        bne.s   .waits
        move.w  #0,(BENCH_WAIT).l

;--- done -------------------------------------------------------------------------------
        TEST    16
        jmp     (pass).l

;--- the last words of the 128 KiB image ------------------------------------------------
        org     SROM+$1FFFC
        dc.w    $E0D1,$E0D2
