#!/usr/bin/env python3
# Author: Kyle D. Gilsdorf
"""Gate 17: the cases SingleStepTests/m68000 leaves out, recorded from MAME's microcoded 68000.

golden_cases.py asm <out.s>              the program with every case (vasm, Motorola syntax)
golden_cases.py split <raw.log> <out>    MAME's bus log (golden_trace.lua) to the bench's file

The program stands in for the boot ROM of MAME's Atari ST (no Atari code is used), which has a
68000, interrupts at levels 4 (VBL, autovectored) and 6 (MFP timer, vectored) and a bus error on
every unmapped address. Each case starts from code that loads every register, so the bench can
run it alone after a reset, and ends with a write to END.

Output, per case (numbers hex):
  C <name> <kind> <level>     kind 0: no interrupt; 1: pending from the start; 2: comes later;
                              8: the core is known to differ
  <n>                         bus cycles
  <kind> <address> <data> <mask> <clock>   kind r, w, i (interrupt acknowledge); R, W: answered with /BERR
"""
import re
import sys

START, END, CONT = 0x1800, 0x1802, 0x1804
BAD, BADHI = 0x420000, 0x3FFFFE         # unmapped; the last mapped word before unmapped space

cases = []


def case(name, code, kind=0, level=0, count=0, sr=None):
    cases.append(dict(name=name, code=code, kind=kind, level=level, count=count, sr=sr))


def build():
    # ------------------------------------------------ divide by zero
    ea = {"dn": "d2", "an": "(a1)", "anp": "(a1)+", "man": "-(a1)", "d16": "(4,a1)",
          "xn": "(4,a1,d4.w)", "absw": "$2100.w", "absl": "$2100", "pc": "zero(pc)",
          "pcx": "zero(pc,d4.w)", "imm": "#0"}
    for op in ("divu", "divs"):
        for k, e in ea.items():
            case(f"{op}0_{k}", [f"{op} {e},d1", "nop"])
    case("divu0_user", ["divu d2,d1", "nop"], sr=0x0700)
    case("divu0_flags", ["move.w #$271f,sr", "divu d2,d1", "move.w sr,d3", "nop"])
    case("divs0_neg", ["divs d2,d5", "move.w sr,d3", "nop"])
    case("divu0_trace", ["move.w #$a700,sr", "divu d2,d1", "nop"])
    # ------------------------------------------------ MOVEM with an empty mask
    for sz, bit in (("w", 0), ("l", 0x40)):
        for k, m, x in (("an", 0x11, []), ("man", 0x21, []), ("d16", 0x29, [4]), ("xn", 0x31, [0x4004]),
                        ("absw", 0x38, [0x2100]), ("absl", 0x39, [0, 0x2100])):
            case(f"movem0_{sz}_to_{k}", ["dc.w " + ",".join("$%x" % v for v in [0x4880 | bit | m, 0] + x), "nop"])
        for k, m, x in (("an", 0x11, []), ("anp", 0x19, []), ("d16", 0x29, [4]), ("xn", 0x31, [0x4004]),
                        ("absw", 0x38, [0x2100]), ("absl", 0x39, [0, 0x2100]), ("pc", 0x3A, [4]), ("pcx", 0x3B, [0x4004])):
            case(f"movem0_{sz}_from_{k}", ["dc.w " + ",".join("$%x" % v for v in [0x4C80 | bit | m, 0] + x), "nop"])
    # ------------------------------------------------ bus errors
    # a2 = unmapped, a3 = the last mapped word (a long's second word faults)
    for sz in "bwl":
        for k, e in (("an", "(a2)"), ("anp", "(a2)+"), ("man", "-(a4)"), ("d16", "(4,a2)"),
                     ("xn", "(4,a2,d4.w)"), ("absl", "$420000")):
            case(f"be_rd_{sz}_{k}", [f"move.{sz} {e},d1", "nop"])
            case(f"be_wr_{sz}_{k}", [f"move.{sz} d1,{e}", "nop"])
            case(f"be_add_{sz}_{k}", [f"add.{sz} {e},d1", "nop"])
            case(f"be_rmw_{sz}_{k}", [f"addq.{sz} #1,{e}", "nop"])
        case(f"be_mm_src_{sz}", [f"move.{sz} (a2)+,(a1)+", "nop"])
        case(f"be_mm_dst_{sz}", [f"move.{sz} (a1)+,(a2)+", "nop"])
        case(f"be_mm_dstm_{sz}", [f"move.{sz} (a1)+,-(a4)", "nop"])
        case(f"be_mm_dstl_{sz}", [f"move.{sz} (a1),$420000", "nop"])
        case(f"be_dn_dstl_{sz}", [f"move.{sz} d1,$420000", "nop"])
        case(f"be_im_dst_{sz}", [f"move.{sz} #$12,(a2)", "nop"])
        case(f"be_immi_{sz}", [f"addi.{sz} #$12,(a2)", "nop"])
        case(f"be_clr_{sz}", [f"clr.{sz} (a2)", "nop"])
        case(f"be_tst_{sz}", [f"tst.{sz} (a2)", "nop"])
        case(f"be_cmpm_{sz}_y", [f"cmpm.{sz} (a2)+,(a1)+", "nop"])
        case(f"be_cmpm_{sz}_x", [f"cmpm.{sz} (a1)+,(a2)+", "nop"])
        case(f"be_addx_{sz}_y", [f"addx.{sz} -(a4),-(a1)", "nop"])
        case(f"be_addx_{sz}_x", [f"addx.{sz} -(a1),-(a4)", "nop"])
    case("be_l2_rd", ["move.l (a3),d1", "nop"])
    case("be_l2_rdp", ["move.l (a3)+,d1", "nop"])
    case("be_l2_wr", ["move.l d1,(a3)", "nop"])
    case("be_l2_rmw", ["addq.l #1,(a3)", "nop"])
    case("be_l2_movea", ["movea.l (a3),a5", "nop"])
    # (No TAS: MAME special-cases it, the vectors' authors mark it unverified, and a logged one repeats
    # for ever. mot_68000_bus_tb covers TAS.)
    case("be_st", ["st (a2)", "nop"])
    case("be_bset", ["bset d4,(a2)", "nop"])
    case("be_btst", ["btst d4,(a2)", "nop"])
    case("be_asl", ["asl.w (a2)", "nop"])
    case("be_abcd", ["abcd -(a4),-(a1)", "nop"])
    case("be_nbcd", ["nbcd (a2)", "nop"])
    case("be_chk", ["chk (a2),d1", "nop"])
    case("be_mulu", ["mulu (a2),d1", "nop"])
    case("be_divu", ["divu (a2),d1", "nop"])
    case("be_movep_rd", ["movep.l (0,a2),d1", "nop"])
    case("be_movep_wr", ["movep.w d1,(0,a2)", "nop"])
    case("be_movefsr", ["move.w sr,(a2)", "nop"])
    case("be_movetsr", ["move.w (a2),sr", "nop"])
    case("be_movetccr", ["move.w (a2),ccr", "nop"])
    for sz in "wl":
        case(f"be_movem_{sz}_to", [f"movem.{sz} d0-d3,(a2)", "nop"])
        case(f"be_movem_{sz}_tom", [f"movem.{sz} d0-d3,-(a4)", "nop"])
        case(f"be_movem_{sz}_from", [f"movem.{sz} (a2),d0-d3", "nop"])
        case(f"be_movem_{sz}_fromp", [f"movem.{sz} (a2)+,d0-d3", "nop"])
        case(f"be_movem_{sz}_mid", [f"movem.{sz} (a3)+,d0-d3", "nop"])
    case("be_movem_empty_from", ["dc.w $4c92,0", "nop"])
    # The faulting access on the user stack (a supervisor push there would be a double fault)
    for k, c in (("pea", "pea (a1)"), ("bsr", "bsr.w *+8"), ("jsr", "jsr sub1"), ("link", "link a5,#-8"), ("rts", "rts"),
                 ("rtr", "rtr"), ("push", "move.l d1,-(a7)"), ("pop", "move.w (a7)+,d1")):
        case("be_usp_" + k, ["move.l a4,a7", c, "nop"], sr=0x0700)
    case("be_unlk", ["unlk a2", "nop"], sr=0x0700)
    case("be_jmp", ["jmp (a2)", "nop"])
    case("be_jmpl", ["jmp $420000", "nop"])
    case("be_jmp_user", ["jmp (a2)", "nop"], sr=0x0700)
    case("be_jsr", ["jsr (a2)", "nop"])
    case("be_jsrl", ["jsr $420000", "nop"])
    case("be_jmpd", ["jmp (4,a2)", "nop"])
    case("be_rtr", ["move.l a2,-(a7)", "move.w #$1f,-(a7)", "rtr"])
    case("be_rts", ["move.l a2,-(a7)", "rts"])
    case("be_rte", ["move.l a2,-(a7)", "move.w #$2700,-(a7)", "rte"])
    # The same stack accesses with USP odd: address errors
    for k, c in (("pea", "pea (a1)"), ("bsr", "bsr.w *+8"), ("bsrs", "bsr.s *+8"), ("jsr", "jsr sub1"), ("jsran", "jsr (a2)"),
                 ("link", "link a5,#-8"), ("rts", "rts"), ("rtr", "rtr"), ("push", "move.l d1,-(a7)"), ("pop", "move.w (a7)+,d1")):
        case("ae_usp_" + k, ["lea ($3001).w,a7", c, "nop"], sr=0x0700)
    # A flow change into unmapped space, from the end of the ROM (see tail in asm())
    for k in ("bras", "braw", "bccw", "bsrw", "dbf"):
        case("be_to_" + k, ["jmp to_" + k])
    case("be_vec_trap", ["move.l a2,$84.w", "trap #1", "nop"])
    case("be_vec_illegal", ["move.l a2,$10.w", "illegal", "nop"])
    case("be_vec_chk", ["move.l a2,$18.w", "chk d0,d5", "nop"])
    # Running off the end of the ROM: a prefetch faults. The 68000 takes the bus error as soon as the
    # read ahead fails, before the ROM's last word runs; mot_68000 when the program gets to the bad
    # word. Known to differ (kind bit 3): the bench reports them and does not fail on them.
    for k in ("nop3", "nop2", "wr", "write", "rmw", "moveq", "movel"):
        case("be_off_" + k, ["jmp off_" + k], 8)
    case("be_rom_wr", ["move.w d1,sub1", "nop"])
    case("be_low_user", ["move.w $100.w,d1", "nop"], sr=0x0700)
    case("be_trace", ["move.w #$a700,sr", "move.w (a2),d1", "nop"])
    # ------------------------------------------------ interrupts: pending, then unmasked
    for nm, lv, m in (("mfp", 6, 0x2500), ("vbl", 4, 0x2300)):
        case(f"int_{nm}_movesr", [f"move.w #${m:x},sr", "nop", "nop", "nop"], 1, lv)
        case(f"int_{nm}_andisr", [f"andi.w #${m:x},sr", "nop", "nop", "nop"], 1, lv)
        case(f"int_{nm}_eorisr", [f"eori.w #${0x2700 ^ m:x},sr", "nop", "nop", "nop"], 1, lv)
        case(f"int_{nm}_movesr_mul", [f"move.w #${m:x},sr", "mulu d1,d5", "nop", "nop"], 1, lv)
        case(f"int_{nm}_dnsr", [f"move.w #${m:x},d1", "move.w d1,sr", "move.l d1,(a1)+", "nop"], 1, lv)
        case(f"int_{nm}_rte", ["pea after(pc)", f"move.w #${m:x},-(a7)", "rte", "nop"], 1, lv)
        case(f"int_{nm}_rte_user", ["pea after(pc)", f"move.w #${m & 0x700:x},-(a7)", "rte", "nop"], 1, lv)
        case(f"int_{nm}_user", [f"move.w #${m & 0x700:x},sr", "nop", "nop", "nop"], 1, lv)
        case(f"int_{nm}_stop", [f"stop #${m:x}", "nop", "nop"], 1, lv)
        case(f"int_{nm}_trap", ["pea trap3", "move.l (a7)+,$8c.w", "trap #3", "nop", "nop"], 1, lv)
        case(f"int_{nm}_masked", [f"move.w #${0x2000 | lv << 8:x},sr", "nop", "nop", "nop"], 1, lv)
    # ------------------------------------------------ interrupts that come in a run of one instruction
    run = {"nop": "nop", "moveq": "moveq #5,d1", "addl": "add.l d1,d5", "movell": "move.l (a1),(a5)",
           "movewr": "move.w d1,(a1)", "movelwr": "move.l d1,(a1)", "movelabs": "move.l $2100,$2200",
           "rmw": "addq.w #1,(a1)", "rmwl": "addq.l #1,(a1)", "mulu": "mulu d5,d1",
           "divu": "divu d6,d1", "shift": "lsl.l d6,d1", "movem": "movem.l d0-d7,(a5)", "movemr": "movem.l (a5),d0-d3",
           "clr": "clr.l (a1)", "lea": "lea (4,a1),a5", "link": "link a5,#-8\n\tunlk a5", "bsr": "bsr.w subr@",
           "bra": "bra.s *+2+2\n\tnop", "bccnt": "bne.w *+4", "dbf": "dbf d6,*+4", "scc": "st d1", "chk": "chk d6,d1",
           "movep": "movep.l d1,(0,a1)", "exg": "exg d1,d2", "trapv": "trapv", "abcd": "abcd d1,d2", "movesr": "move.w sr,d1",
           "cmpm": "cmpm.l (a1)+,(a1)+", "addxm": "addx.w -(a1),-(a1)", "imm": "addi.l #5,d1", "moveusp": "move.l usp,a5",
           "divu0": "divu d2,d1"}
    for k, c in run.items():
        for n in (7, 8, 9) if k not in ("nop",) else (5, 6, 7, 8, 9, 10):
            case(f"int_run_{k}_{n}", ["move.w #$2500,sr", "move.b #1,$fffffa19.w"] + [c] * 40, 2, 6, n)
    for k in ("nop", "mulu", "movell", "divu"):
        case(f"int_run_user_{k}", ["move.b #1,$fffffa19.w", "move.w #$0500,sr"] + [run[k]] * 40, 2, 6, 20)
        if k != "nop":                     # (it would meet the same)
            case(f"int_run_trace_{k}", ["move.b #1,$fffffa19.w", "move.w #$a500,sr"] + [run[k]] * 20, 2, 6, 20)
    case("int_stop_later", ["move.b #1,$fffffa19.w", "stop #$2500", "nop", "nop"], 2, 6, 40)
    # (No interrupt with a trace pending: MAME then acknowledges level 0 and goes through vector 0,
    # which no 68000 does. mot_68000_interrupt_tb F covers the two together.)


def asm(path):
    o = []
    w = o.append
    w("\torg $fc0000\n\tdc.l $10000,boot")
    w("""boot:	move.w #$2700,sr
	reset
	move.b #$0a,$ffff8001.w
	move.l #480000,d0		; the logger starts meanwhile
.w:	subq.l #1,d0
	bne.s .w
	lea $8.w,a0
	move.w #253,d0
.v:	move.l #quit,(a0)+
	dbf d0,.v
	move.l #div0,$14.w
	move.l #trace,$24.w
	move.l #next,$80.w		; TRAP #0
	move.l #irq,$70.w		; VBL
	move.l #irq,$134.w		; MFP timer A ($40 + 13)
	move.b #$40,$fffffa17.w
	move.b #0,$fffffa09.w
	jmp prep0
quit:	move.w #1,$1802.w		; a bus error, or an exception with nothing to return to
next:	lea $10000,a7
	move.w #$2700,sr
	move.b #0,$fffffa19.w
	move.b #0,$fffffa07.w
	movea.l $1804.w,a0
	jmp (a0)
done:	move.w #0,$1802.w
	trap #0
div0:	rte
trace:	rte
irq:	move.b #0,$fffffa19.w
	rte
trap3:	andi.w #$2500,sr
	nop
	rte
sub1:	nop
	rts
regs:	dc.l $00010203,$12345678,0,$33333333,4,$87654321,$00000011,$77777777
	dc.l $00002300,$00002100,$00420000,$003ffffe,$00420010,$00002200,$00002400
	dcb.b $100-(*&$ff),0""")
    for i, c in enumerate(cases):
        w(f"prep{i}:")
        w(f"\tmove.l #prep{i + 1},${CONT:x}.w")
        w("\tmove.l #quit,$10.w\n\tmove.l #quit,$18.w\n\tmove.l #next,$84.w")
        w("\tmoveq #0,d0\n\tlea $2000.w,a0\n\tmove.w #$3ff,d1\n.c:\tmove.b d0,(a0)+\n\tdbf d1,.c")
        if c["name"].startswith("be_") or c["name"].startswith("int_run"):
            w("\tmove.l #$01020304,$2100.w\n\tmove.l #$05060708,$2104.w")
        if c["kind"] == 1 and c["level"] == 6:
            w("\tmove.b #$20,$fffffa07.w\n\tmove.b #$20,$fffffa13.w\n\tmove.b #2,$fffffa1f.w\n\tmove.b #1,$fffffa19.w")
            w(".p:\tbtst #5,$fffffa0b.w\n\tbeq.s .p\n\tmove.b #0,$fffffa19.w")
        elif c["kind"] == 1:
            w("\tmove.l #11000,d0\n.p:\tsubq.l #1,d0\n\tbne.s .p")
        elif c["kind"] == 2:
            w("\tmove.b #$20,$fffffa07.w\n\tmove.b #$20,$fffffa13.w")
            w(f"\tmove.b #{c['count']},$fffffa1f.w")
        w(f"\tmove.w #{i},${START:x}.w\n\tjmp case{i}")
        w("\tcnop 0,16")
        w(f"case{i}:\tlea $10000,a7\n\tmovea.l #$3000,a0\n\tmove.l a0,usp\n\tmovem.l regs,d0-d7/a0-a6")
        if c["sr"] is not None:
            w(f"\tmove.w #${c['sr']:x},sr")
        for l in c["code"]:
            if "after(pc)" in l:
                l = l.replace("after(pc)", f"after{i}(pc)")
            w("\t" + l.replace("zero(pc", f"zero{i}(pc").replace("subr@", f"subr{i}"))
            if l == "rte" and c["name"].startswith("int_"):
                w(f"after{i}:\tnop")
        w("\tnop\n\tjmp done")
        w(f"zero{i}:\tdc.l 0,0,0,0\nsubr{i}:\trts")
    w(f"prep{len(cases)}:\tmove.w #$ffff,${START:x}.w\n\tbra *")
    # The last words of the ROM; $FF0000 is unmapped
    w("""	dcb.b $feffa0-*,0
to_bras: bra.s *+$60
to_braw: bra.w $ff0004
to_bccw: moveq #1,d0
	bne.w $ff0004
to_bsrw: bsr.w $ff0004
to_dbf:	dbf d6,$ff0004
	dcb.w ($fefff0-*)/2,$4e71
off_write: move.w d1,(a1)
off_rmw: addq.w #1,(a1)
off_movel: move.l d1,(a1)+
off_moveq: moveq #3,d3
	nop
off_nop3: nop
off_nop2: nop
off_wr:	move.w d1,(a1)		; the word before the bad one: does it run?""")
    open(path, "w").write("\n".join(o) + "\n")


def split(raw, out):
    # On an address error MAME logs the access the 68000 never makes (/AS stays high): the cycle
    # before the frame's first push, in the ae_ cases.
    cur, n, f = None, 0, open(out, "w")
    f.write("; Recorded by golden_trace.lua; see golden_cases.py\n")
    ready = None
    for line in open(raw):
        sp, k, a, d, m, t = line.split()
        a, d, m, t = int(a, 16), int(d, 16), int(m, 16), round(float(t))
        if sp == "C":
            k = "i"
        elif cur is not None and (0x400000 <= a < 0xFA0000 or 0xFF0000 <= a < 0xFF8000 or (k == "w" and 0xFC0000 <= a < 0xFF0000)
                                  or (a == 0x100 and cases[cur]["name"] == "be_low_user")):
            k = k.upper()                     # the ST answers with a bus error
        if cur is None and k == "w" and a == START:
            if d == 0xFFFF:
                break
            ready = d
            continue
        if cur is None and ready is not None and a == case_at[ready]:
            cur, buf = ready, []
        if cur is not None:
            buf.append((k, a, d, m, t))
            if k == "w" and a == END:
                c = cases[cur]
                t0 = buf[0][4]
                if c["name"].startswith("ae_"):
                    i = [j for j, b in enumerate(buf) if b[0] == "w" and b[1] == 0xFFFE][0] - 1
                    if buf[i][0] in "rw":
                        del buf[i]
                f.write("C %s %x %x\n%x\n" % (c["name"], c["kind"], c["level"], len(buf)))
                for b in buf:
                    f.write("%s %06x %04x %04x %x\n" % (b[0], b[1], b[2], b[3], b[4] - t0))
                n += 1
                cur = ready = None
    f.write("E\n")
    print(f"{out}: {n} of {len(cases)} cases")


build()
case_at = {}
if sys.argv[1] == "asm":
    asm(sys.argv[2])
else:
    for l in open(sys.argv[4]):               # the symbols at the end of vasm's listing
        m = re.match(r"([0-9A-F]{8}) case(\d+)\s*$", l)
        if m:
            case_at[int(m[2])] = int(m[1], 16)
    split(sys.argv[2], sys.argv[3])
