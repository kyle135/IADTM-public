; Author: Kyle D. Gilsdorf
;---------------------------------------------------------------------------------------
; prefetch: Gate 14, what a program that writes ahead of itself sees. The 68000 has read
; the next instruction's word, and for some instructions the one after, before its write;
; those run as they were, the later ones as written. Each routine is copied to RAM, writes
; MOVEQ #2,D2 over the MOVEQ #1,D2 at .t, and runs into it. Which one runs is the order of
; the bus cycles in the SingleStepTests/m68000 vectors. Test ids $12xx.
;---------------------------------------------------------------------------------------

; Copy the routine to SCRATCH. A0 = where the MOVEQ lands there (plus \2), A2 = the same,
; A1 -> a MOVEQ #2,D2 in memory.
PF_COPY macro   ; label of the routine, offset for A0
        lea     (\1).l,a0
        lea     (SCRATCH).l,a1
        rept    8
        move.w  (a0)+,(a1)+
        endr
        lea     (SCRATCH+\1_t-\1).l,a2
        lea     (SCRATCH+\1_t-\1+\2).l,a0
        lea     (pf_new).l,a1
        move.w  (a1),d0
        move.l  (pf_new).l,d1
        moveq   #0,d3
        moveq   #0,d2
        jsr     (SCRATCH).l
        endm

prefetch_tests:
        TEST    $1200                   ; write to the next instruction: already read
        PF_COPY pf_0,0
        CHECK_L d2,1
        move.w  (SCRATCH+pf_0_t-pf_0).l,d2      ; written all the same
        CHECK_W d2,$7402

        TEST    $1201                   ; write to the word after it: not read yet
        PF_COPY pf_1,0
        CHECK_L d2,2
        move.w  (SCRATCH+pf_1_t-pf_1).l,d2      ; written all the same
        CHECK_W d2,$7402

        TEST    $1202                   ; -(An): both words are read before the write
        PF_COPY pf_2,2
        CHECK_L d2,1
        move.w  (SCRATCH+pf_2_t-pf_2).l,d2      ; written all the same
        CHECK_W d2,$7402

        TEST    $1203                   ; -(An): the third word is not
        PF_COPY pf_3,2
        CHECK_L d2,2
        move.w  (SCRATCH+pf_3_t-pf_3).l,d2      ; written all the same
        CHECK_W d2,$7402

        TEST    $1204                   ; read-modify-write: both words are read before the write
        PF_COPY pf_4,0
        CHECK_L d2,1
        move.w  (SCRATCH+pf_4_t-pf_4).l,d2      ; written all the same
        CHECK_W d2,$7402

        TEST    $1205                   ; read-modify-write: the third word is not
        PF_COPY pf_5,0
        CHECK_L d2,2
        move.w  (SCRATCH+pf_5_t-pf_5).l,d2      ; written all the same
        CHECK_W d2,$7402

        TEST    $1206                   ; memory to (xxx).L: the write comes before the next instruction is read
        PF_COPY pf_6,0
        CHECK_L d2,2
        move.w  (SCRATCH+pf_6_t-pf_6).l,d2      ; written all the same
        CHECK_W d2,$7402

        TEST    $1207                   ; memory to (An): the next instruction is read before the write
        PF_COPY pf_7,0
        CHECK_L d2,1
        move.w  (SCRATCH+pf_7_t-pf_7).l,d2      ; written all the same
        CHECK_W d2,$7402

        TEST    $1208                   ; memory to (An): the word after it is not
        PF_COPY pf_8,0
        CHECK_L d2,2
        move.w  (SCRATCH+pf_8_t-pf_8).l,d2      ; written all the same
        CHECK_W d2,$7402

        TEST    $1209                   ; a jump to a word already read reads it again
        PF_COPY pf_9,2
        CHECK_L d2,2
        move.w  (SCRATCH+pf_9_t-pf_9).l,d2      ; written all the same
        CHECK_W d2,$7402

        TEST    $120A                   ; MOVE to CCR reads the words after it again
        PF_COPY pf_10,2
        CHECK_L d2,2
        move.w  (SCRATCH+pf_10_t-pf_10).l,d2      ; written all the same
        CHECK_W d2,$7402

        TEST    $120B                   ; the long write to -(An) puts its low word first, after both words
        PF_COPY pf_11,4
        CHECK_L d2,1
        move.w  (SCRATCH+pf_11_t-pf_11).l,d2      ; written all the same
        CHECK_W d2,$7402

        TEST    $120C                   ; a taken branch reads its destination after the write
        PF_COPY pf_12,0
        CHECK_L d2,2
        move.w  (SCRATCH+pf_12_t-pf_12).l,d2      ; written all the same
        CHECK_W d2,$7402

        bra     pf_done

pf_new: dc.w    $7402,$4E71             ; moveq #2,d2 / nop
pf_0:
        move.w  d0,(a0)
pf_0_t:
        moveq   #1,d2
        rts
pf_1:
        move.w  d0,(a0)
        nop
pf_1_t:
        moveq   #1,d2
        rts
pf_2:
        move.w  d0,-(a0)
        nop
pf_2_t:
        moveq   #1,d2
        rts
pf_3:
        move.w  d0,-(a0)
        nop
        nop
pf_3_t:
        moveq   #1,d2
        rts
pf_4:
        addq.w  #1,(a0)
        nop
pf_4_t:
        moveq   #1,d2
        rts
pf_5:
        addq.w  #1,(a0)
        nop
        nop
pf_5_t:
        moveq   #1,d2
        rts
pf_6:
        move.w  (a1),(SCRATCH+pf_6_t-pf_6).l
pf_6_t:
        moveq   #1,d2
        rts
pf_7:
        move.w  (a1),(a0)
pf_7_t:
        moveq   #1,d2
        rts
pf_8:
        move.w  (a1),(a0)
        nop
pf_8_t:
        moveq   #1,d2
        rts
pf_9:
        move.w  d0,-(a0)
        jmp     (a2)
pf_9_t:
        moveq   #1,d2
        rts
pf_10:
        move.w  d0,-(a0)
        move.w  d3,ccr
pf_10_t:
        moveq   #1,d2
        rts
pf_11:
        move.l  d1,-(a0)
pf_11_t:
        moveq   #1,d2
        nop
        rts
pf_12:
        move.w  d0,(a0)
        bra.s   pf_12_t
        nop
pf_12_t:
        moveq   #1,d2
        rts
        dcb.w   8,$4E71
pf_done:
