# MC68000 Instruction Execution Time Reference (Gate 13)

Source: *MC68000 8-/16-/32-Bit Microprocessors User's Manual*, Motorola, Rev. 8, 1993,
Section 8 ("MC68000 Instruction Execution Times"), Tables 8-1 through 8-14. Copy used:
`M68000UM_AD_M68000_Microprocessor_Users_Manual_Rev8_1993.pdf`, bitsavers.org
(`/components/motorola/68000/68000/`). Extracted verbatim with `pdftotext -layout` and
cross-checked by hand against the rendered page images where OCR artifacts were
suspected (e.g. "On" -> "Dn", "ADDO" -> "ADDQ", "Bee" -> "Bcc", "Sec" -> "Scc",
"ATS" -> "TAS").

All values are in **CPU clock periods** (the 68000's external CLK pin), not bus states.
This repo's bus model runs `i_clk` at twice the CPU clock (`o_clk = i_clk/2`): one
`i_clk` edge = one bus state (S0-S7 are 8 states = 4 CLK periods for a zero-wait-state
cycle), matching the real part's two-states-per-CLK-period convention. So:

```
datasheet clock periods == (retire-to-retire i_clk edge count) / 2
```

measured with `/DTACK` tied combinationally to `/AS` (zero wait states), exactly as
`hvl/mot_68000_timing_tb.sv` does.

The `N(r/w)` notation in the tables below (reproduced only where needed for the
comparison harness) means *N total clock periods, r read bus cycles, w write bus
cycles*.

## Table 8-1: Effective Address Calculation Times (clock periods added to the base
instruction time, Byte/Word -- Long when it differs)
| Mode | Byte/Word | Long |
|---|---|---|
| Dn, An (register direct) | 0 | 0 |
| (An) | 4 | 8 |
| (An)+ | 4 | 8 |
| -(An) | 6 | 10 |
| (d16,An) | 8 | 12 |
| (d8,An,Xn) | 10 | 14 |
| (xxx).W | 8 | 12 |
| (xxx).L | 12 | 16 |
| (d16,PC) | 8 | 12 |
| (d8,PC,Xn) | 10 | 14 |
| #&lt;data&gt; | 4 | 8 |

## Register-direct subset verified by `mot_68000_timing_tb.sv`

Only the *no effective-address-calculation* forms (both operands register-direct, or an
immediate feeding a data register) are checked by the first Gate 13 slice, since those
values need no additional EA-time arithmetic and are the least ambiguous to extract:

| Instruction | Clocks | Table |
|---|---|---|
| NOP | 4 | 8-12 |
| MOVE.W Dn,Dn | 4 | 8-2 |
| MOVE.L Dn,Dn | 4 | 8-3 |
| EXG Dn,Dn | 6 | 8-12 |
| SWAP Dn | 4 | 8-12 |
| EXT.W Dn | 4 | 8-12 |
| EXT.L Dn | 4 | 8-12 |
| CLR.W Dn | 4 | 8-6 |
| CLR.L Dn | 6 | 8-6 |
| NEG.W Dn | 4 | 8-6 |
| NOT.W Dn | 4 | 8-6 |
| TST.W Dn | 4 | 8-6 |
| TST.L Dn | 4 | 8-6 |
| NBCD Dn | 6 | 8-6 |
| MOVEQ #n,Dn | 4 | 8-5 |
| ADDQ.W #n,Dn | 4 | 8-5 |
| ADDQ.L #n,Dn | 8 | 8-5 |
| SUBQ.W #n,Dn | 4 | 8-5 |
| ADDI.W #n,Dn | 8 | 8-5 |
| ADDI.L #n,Dn | 16 | 8-5 |
| ADD.W Dn,Dn | 4 | 8-4 |
| ADD.L Dn,Dn | 8 | 8-4 (register-direct bumps the long base from 6 to 8, footnote **) |
| AND.W Dn,Dn | 4 | 8-4 |
| OR.W Dn,Dn | 4 | 8-4 |
| SUB.W Dn,Dn | 4 | 8-4 |
| CMP.W Dn,Dn | 4 | 8-4 |
| CMP.L Dn,Dn | 6 | 8-4 |
| ASL.W #3,Dn | 12 | 8-7 (6+2n, n=3) |
| ABCD Dn,Dn | 6 | 8-11 |
| SBCD Dn,Dn | 6 | 8-11 |
| Bcc.B not taken | 8 | 8-9 |
| Bcc.B taken | 10 | 8-9 |
| BRA.B | 10 | 8-9 |
| DBcc counter not expired | 10 | 8-9 |
| DBcc counter expired | 14 | 8-9 |
| TRAPV not taken | 4 | 8-12 |

**Explicitly deferred to a later Gate 13 slice** (excluded here because they need either
more EA-time bookkeeping or carry more interpretation risk from the datasheet's
footnotes/OCR): EOR (table row looked OCR-damaged and needs re-verification against the
original page image), MULU/MULS/DIVU/DIVS (`38+2n`/data-dependent `n`), RTS/RTR/JSR/JMP/
LEA/PEA/MOVEM/STOP/RESET, and every addressing mode beyond register-direct/immediate
(memory operands, indexed, PC-relative). Exception-processing times (Table 8-14) are not
covered yet either.
