#!/usr/bin/env python3
# Author: Kyle D. Gilsdorf
"""The SCU probe's DSP programs (Saturn Gate 4 step 7, doc/SS_GATE4.md, decision I).

Assembles each program with scu_dsp_asm.py and runs it on scu_dsp_ref.py from the state
the probe gives the DSP: data RAM preset (PRESET, then the program's overrides), the
external memory as the probe fills it (SRC: ext_pattern; PRSRC: the program's words),
and the regions the DSP may write (DST in WRAM-H, VRAM_DST in VDP1's VRAM) cleared.
Writes, for scu_probe.c, a header with each program, its overrides, and what the model
predicts: PPAF after ENDI, the four data RAMs, and the non-zero longwords of DST and
VRAM_DST. Also writes a listing of the same, to read the probe's screen against.

    mk_scu_probe.py --header scu_probe_dsp.h --listing scu_probe_expect.txt

Every program starts with PRELUDE, which sets each register the program may read
(the CTs, RX, RY, P, A, TOP, LOP, RA0, WA0, the flags through one ADD): on the
Saturn the DSP keeps its registers from the program before, while the model starts
from reset. A program line "RAW $hex" puts that word in the program as it is (for
encodings the assembler refuses); such programs have no labels after the RAW line.
"""

import argparse
import os
import sys

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "tools"))
from scu_dsp_asm import assemble          # noqa: E402
from scu_dsp_ref import Dsp, M32          # noqa: E402

# The probe's memory (SCU / DSP addresses; the CPU adds H'2000_0000, cache-through)
SRC = 0x0606_0000          # 64 KB of ext_pattern, written by the CPU once
PRSRC = 0x0606_F000        # inside SRC: a program's words for a DMA into PR
DST = 0x0607_0000          # 2 KB cleared before each program
VRAM_DST = 0x05C6_0000     # 2 KB of VDP1 VRAM cleared before each program
WIN = 2048


def ext_pattern(a):
    """The longword the CPU writes at SCU address a in SRC (never 0 in either half)."""
    return (((a * 0x9E37_79B1) & M32) ^ 0x5A5A_5A5A) | 0x0001_0001


def preset(i):
    """Data RAM word i (RAM i >> 6, address i & 63) before a program."""
    return 0xC0DE_0000 | (i * 0x0101)


PRELUDE = """
        MOV #0,CT0
        MOV #0,CT1
        MOV #0,CT2
        MOV #0,CT3
        MOV M0,X  MOV M1,Y  CLR A  MOV #0,TOP
        MOV M2,P  MOV #0,LOP
        ADD  MOV #0,RA0
        MOV #0,WA0
"""

# name, source (after the prelude), RAM overrides {index: value}, PRSRC words source
PROGRAMS = [
    ("FLOW", """
        MOV #3,LOP
        LPS
        MOV #1,MC0
        MVI #5,LOP
        MOV #BODY,TOP
BODY:   MOV #2,MC1
        BTM
        MOV #3,MC2
        JMP SKIP
        MOV #4,MC3
        MOV #5,MC3
SKIP:   MVI #SUB,PC
        MOV #6,MC3
        CLR A
        JMP DONE
        NOP
SUB:    MOV #7,PL
        AD2 MOV ALU,A
        MOV #0,LOP
        MOV ALL,MC0
        JMP NZ,DONE
        MOV ALH,MC0
DONE:   MOV ALL,MC2
        MOV ALH,MC2
        ENDI
""", {}, None),
    ("AD2", """
        MVI #$7FFFFF,RX
        MOV #0,CT0
        MVI #$7FFFFF,MC0
        MOV #0,CT0
        MOV M0,Y
        MOV MUL,P
        CLR A
        MOV #0,CT1
        AD2 MOV ALU,A
        MOV ALL,MC1
        MOV ALH,MC1
        AD2 MOV ALU,A
        AD2 MOV ALU,A
        AD2 MOV ALU,A
        MOV ALL,MC1
        MOV ALH,MC1
        MVI #-1,RX
        MOV MUL,P
        AD2 MOV ALU,A
        AD2 MOV ALU,A
        AD2 MOV ALU,A
        AD2 MOV ALU,A
        AD2 MOV ALU,A
        MOV ALL,MC1
        MOV ALH,MC1
        ENDI
""", {}, None),
    ("ADD32", """
        MOV #0,CT3
        MOV MC3,A
        MOV MC3,P
        ADD MOV ALU,A MOV #0,CT1
        MOV ALL,MC1
        MOV ALH,MC1
        ENDI
""", {192: 0x7FFF_FFFF, 193: 0x0000_0001}, None),
    ("SUB", """
        MOV #0,CT3
        MOV MC3,A
        MOV MC3,P
        SUB MOV ALU,A MOV #0,CT1
        MOV ALL,MC1
        MOV ALH,MC1
        ENDI
""", {192: 0x0000_0000, 193: 0x0000_0001}, None),
    ("ALU", """
        MOV #0,CT3
        MOV MC3,A
        MOV MC3,P
        MOV #0,CT1
        NOP MOV ALU,A
        MOV ALL,MC1
        MOV ALH,MC1
        AND MOV ALL,MC1
        OR MOV ALL,MC1
        XOR MOV ALL,MC1
        SR MOV ALU,A
        MOV ALL,MC1
        MOV ALH,MC1
        RR MOV ALU,A
        MOV ALL,MC1
        MOV ALH,MC1
        SL MOV ALU,A
        MOV ALL,MC1
        MOV ALH,MC1
        RL MOV ALU,A
        MOV ALL,MC1
        MOV ALH,MC1
        RL8 MOV ALU,A
        MOV ALL,MC1
        MOV ALH,MC1
        ENDI
""", {192: 0x8001_2345, 193: 0x0F0F_00FF}, None),
    ("MUL", """
        MOV #0,CT3
        MOV #0,CT1
        MVI #-3,RX
        MOV MC3,Y
        MOV MUL,P CLR A
        AD2 MOV ALU,A
        MOV ALL,MC1
        MOV ALH,MC1
        MOV MC3,X
        MOV MC3,Y
        MOV MUL,P CLR A
        AD2 MOV ALU,A
        MOV ALL,MC1
        MOV ALH,MC1
        MOV MC3,X  MOV M3,Y
        MOV MUL,P CLR A
        AD2 MOV ALU,A
        MOV ALL,MC1
        MOV ALH,MC1
        ENDI
""", {192: 5, 193: 0x8000_0000, 194: 0x8000_0000, 195: 0x7FFF_FFFF}, None),
    ("PBUS", """
        MOV #0,CT3
        MOV #0,CT1
        MOV MC3,P CLR A
        AD2 MOV ALU,A
        MOV ALL,MC1
        MOV ALH,MC1
        MOV #-1,PL CLR A
        AD2 MOV ALU,A
        MOV ALL,MC1
        MOV ALH,MC1
        MVI #5,RX
        MOV MC3,Y
        MOV MUL,P  MOV #9,PL CLR A
        AD2 MOV ALU,A
        MOV ALL,MC1
        MOV ALH,MC1
        MOV MC3,P  MOV #7,PL CLR A
        AD2 MOV ALU,A
        MOV ALL,MC1
        MOV ALH,MC1
        ENDI
""", {192: 0x8000_0001, 193: 0x0000_0003, 194: 0x7000_0000}, None),
    ("BUSES", """
        MOV #0,CT1
        MOV MC0,X  MOV MC0,Y
        MOV M0,MC1
        MOV MC0,X  MOV MC0,Y  MOV MC0,MC1
        MOV M0,MC1
        MOV #5,CT0  MOV MC0,X
        MOV M0,MC1
        MOV MUL,P  CLR A
        AD2 MOV ALU,A
        MOV ALL,MC1
        MOV ALH,MC1
        ENDI
""", {}, None),
    ("DMA", f"""
        MVI #${SRC:X}>>2,RA0
        MOV #5,CT1
        DMA D0,M1,#3
        MOV #0,CT2
        DMA0 D0,M2,#2
        MVI #${DST:X}>>2,WA0
        MOV #0,CT0
        DMA2 M0,D0,#3
        MOV #3,CT0
        DMAH1 M0,D0,#1
        MVI #${VRAM_DST:X}>>2,WA0
        MOV #0,CT3
        DMA1 M3,D0,#4
        DMA0 M3,D0,#2
        DMA2 M3,D0,#2
        DMAH4 M3,D0,#3
        MOV #8,CT0
        MOV #$C0,MC0
        MOV #8,CT0
        MVI #${SRC + 0x100:X}>>2,RA0
        MOV #0,CT3
        DMA D0,M3,MC0
        MOV #0,CT0
        DMA D0,M0,#0
        ENDI
""", {}, None),
    ("STALL", f"""
        MVI #${SRC + 0x400:X}>>2,RA0
        MOV #0,CT0
        DMA D0,M0,#32
        MOV #31,CT0
        MOV #0,CT1
        MOV M0,MC1
        MOV #0,CT0
        MOV M0,MC1
        MVI #${SRC + 0x800:X}>>2,RA0
        MOV #0,CT2
        CLR A  MOV #1,PL
        DMA D0,M2,#0
LOOP:   JMP T0,LOOP
        ADD MOV ALU,A
        MOV #0,CT3
        MOV ALL,MC3
        ENDI
""", {}, None),
    ("PRLOAD", f"""
        MVI #${PRSRC:X}>>2,RA0
        DMA D0,PR,#2
        JMP 0
        NOP
""", {}, """
        MOV #$15,MC3
        ENDI
"""),
    ("MVI", """
        MOV #0,CT1
        MVI #5,MC1
        RAW $B4000007
        MOV #9,MC1
        RAW $B8000007
        RAW $BC000007
        MOV #10,MC2
        MOV #11,MC3
        CLR A
        AD2 MOV ALU,A
        MVI #3,MC1,Z
        MVI #4,MC1,NZ
        MOV ALL,MC1
        ENDI
""", {}, None),
]


def build(name, src):
    """Assemble PRELUDE + src; RAW lines become their words. Returns the words used."""
    lines, raw = [], {}
    for ln in (PRELUDE + src).splitlines():
        s = ln.strip()
        if s.upper().startswith("RAW "):
            raw[len(lines)] = int(s.split()[1].lstrip("$"), 16)
            lines.append("        NOP")
        else:
            lines.append(ln)
    words = assemble("\n".join(lines))
    if raw:
        # A RAW line's address: count the instruction lines before it (no labels then)
        pre = assemble("\n".join(lines))
        addr_of = {}
        n = 0
        for i, ln in enumerate(lines):
            body = ln.split(";")[0].strip()
            if not body:
                continue
            if body.endswith(":"):
                raise SystemExit(f"{name}: a label alone on a line with RAW")
            if i in raw:
                addr_of[i] = n
            n += 1
        for i, w in raw.items():
            if pre[addr_of[i]] != 0:
                raise SystemExit(f"{name}: RAW placeholder is not a NOP")
            words[addr_of[i]] = w
    used = max(i for i, w in enumerate(words) if w) + 1
    return words, used


def run(name, src, overrides, prsrc_src):
    words, used = build(name, src)
    prsrc = assemble(prsrc_src)[:4] if prsrc_src else []
    mem = {}

    def rd(a):
        if PRSRC <= a < PRSRC + 4 * len(prsrc):
            return prsrc[(a - PRSRC) >> 2]
        if SRC <= a < SRC + 0x10000:
            return ext_pattern(a & ~3)
        raise SystemExit(f"{name}: DMA read outside SRC: {a:08X}")

    def wr(a, v, size):
        if not (DST <= a < DST + WIN or VRAM_DST <= a < VRAM_DST + WIN):
            raise SystemExit(f"{name}: DMA write outside DST and VRAM_DST: {a:08X}")
        for k in range(size):
            mem[a + k] = (v >> (8 * (size - 1 - k))) & 0xFF

    d = Dsp(read=rd, write=wr)
    for i in range(256):
        d.md[i >> 6][i & 63] = overrides.get(i, preset(i))
    d.load(words)
    d.start(0)
    n = d.run(limit=200000)
    if d.ex:
        raise SystemExit(f"{name}: did not end in {n} instructions")
    ppaf = d.ppaf_read()
    ram = [v for m in d.md for v in m]
    ext = []
    for base, tag in ((DST, 0), (VRAM_DST, 1)):
        for i in range(WIN // 4):
            a = base + 4 * i
            v = int.from_bytes(bytes(mem.get(a + k, 0) for k in range(4)), "big")
            if v:
                ext.append((tag * (WIN // 4) + i, v))
    return dict(name=name, words=words[:used], overrides=overrides, prsrc=prsrc,
                ppaf=ppaf, ram=ram, ext=ext, steps=n)


def c_array(t, name, vals, per=6):
    out = [f"static const {t} {name}[{max(len(vals), 1)}] = {{"]
    if not vals:
        out.append("    0")
    for i in range(0, len(vals), per):
        out.append("    " + ", ".join(vals[i:i + per]) + ",")
    out.append("};")
    return out


def main():
    ap = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    ap.add_argument("--header", required=True)
    ap.add_argument("--listing", required=True)
    a = ap.parse_args()

    res = [run(*p) for p in PROGRAMS]
    h = ["/* Generated by mk_scu_probe.py: the SCU probe's DSP programs and the model's",
         "   predictions (scu_dsp_ref.py). Do not edit. */",
         "#ifndef SCU_PROBE_DSP_H", "#define SCU_PROBE_DSP_H", "",
         f"#define SP_SRC      0x{SRC:08X}u",
         f"#define SP_PRSRC    0x{PRSRC:08X}u",
         f"#define SP_DST      0x{DST:08X}u",
         f"#define SP_VRAM_DST 0x{VRAM_DST:08X}u",
         f"#define SP_WIN      {WIN}u",
         f"#define SP_NPROG    {len(res)}", "",
         "struct sp_idx { uint16_t i; uint32_t v; };",
         "struct sp_prog {",
         "    const char *name;",
         "    const uint32_t *words; uint16_t nwords;",
         "    const struct sp_idx *ovr; uint16_t novr;",
         "    const uint32_t *prsrc; uint16_t nprsrc;",
         "    uint32_t ppaf;                      /* PPAF after ENDI */",
         "    const uint32_t *ram;                /* the four data RAMs after */",
         "    const struct sp_idx *ext; uint16_t next; /* non-zero DST, VRAM_DST longwords */",
         "};", ""]
    for k, r in enumerate(res):
        h += c_array("uint32_t", f"sp_w{k}", [f"0x{w:08X}u" for w in r["words"]])
        h += c_array("struct sp_idx", f"sp_o{k}",
                     [f"{{{i}, 0x{v:08X}u}}" for i, v in sorted(r["overrides"].items())], 3)
        h += c_array("uint32_t", f"sp_p{k}", [f"0x{w:08X}u" for w in r["prsrc"]])
        h += c_array("uint32_t", f"sp_r{k}", [f"0x{w:08X}u" for w in r["ram"]])
        h += c_array("struct sp_idx", f"sp_e{k}", [f"{{{i}, 0x{v:08X}u}}" for i, v in r["ext"]], 3)
    h.append("static const struct sp_prog sp_prog[SP_NPROG] = {")
    for k, r in enumerate(res):
        h.append(f"    {{\"{r['name']}\", sp_w{k}, {len(r['words'])}, sp_o{k}, {len(r['overrides'])}, "
                 f"sp_p{k}, {len(r['prsrc'])}, 0x{r['ppaf']:08X}u, sp_r{k}, sp_e{k}, {len(r['ext'])}}},")
    h += ["};", "", "#endif", ""]
    with open(a.header, "w") as f:
        f.write("\n".join(h))

    L = ["SCU probe: what scu_dsp_ref.py predicts for each DSP program (tags 4n0, 4n1).",
         "RAM index = RAM * 64 + address; ext index 0-511 = DST, 512-1023 = VRAM_DST.", ""]
    for k, r in enumerate(res):
        L.append(f"4{k:X}x {r['name']}: {len(r['words'])} words, {r['steps']} instructions, "
                 f"PPAF {r['ppaf']:08X}")
        changed = [(i, v) for i, v in enumerate(r["ram"])
                   if v != r["overrides"].get(i, preset(i))]
        for i, v in changed:
            L.append(f"    RAM{i >> 6}[{i & 63:2d}] = {v:08X}")
        for i, v in r["ext"]:
            L.append(f"    ext {i:4d} = {v:08X}")
    with open(a.listing, "w") as f:
        f.write("\n".join(L) + "\n")
    print(f"mk_scu_probe: {len(res)} programs; header {a.header}")


if __name__ == "__main__":
    main()
