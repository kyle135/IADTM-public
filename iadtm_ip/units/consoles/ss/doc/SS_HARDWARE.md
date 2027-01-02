# Sega Saturn — How the RTL Works

This describes the RTL as it stands, block by block. It grows with each gate; what the
machine contains and the plan are in [SS_SCOPE.md](SS_SCOPE.md); the gates in [SS_GATES.md](SS_GATES.md).

**State (Gate 1 in progress):** the structure is in place. `ss_map`, `ss_cbus`, the
MINIT/SINIT pulses and the two SH-2 cores are real logic; every other block has its full
port list and an idle body. The master SH-2 runs from reset; the slave stays in reset
until the SMPC's SSHON, which arrives with the SMPC at Gate 3.

## Top level (`ss`)

```
 hit_sh2 master ─┐                          ┌─ o_cmem_*  BIOS, WRAM-L, WRAM-H, backup RAM
 hit_sh2 slave  ─┼─ ss_cbus ─ ss_map ─┬─────┤
 ss_scu DMA     ─┘   (arbiter) (decode)│     ├─ ss_smpc
                                       │     ├─ MINIT/SINIT → FRT input capture pins
                                       │     └─ ss_scu ─┬─ A-bus ─┬─ ss_cdblock (CS2)
                                       │                │         └─ o_cart_* (CS0, CS1, dummy)
                                       │                └─ B-bus ─┬─ ss_scsp (+ mot_68000) ─ o_smem_*
                                       │                          ├─ ss_vdp1 ─ o_v1mem_*
                                       │                          └─ ss_vdp2 (VRAM, colour RAM inside)
```

Every memory except VDP2's leaves the core on a port, so a board decides where it lives
(the ZedBoard puts them in PS DDR; see the memory plan in SS_SCOPE.md section 4).

### The port handshake

Every bus and memory port in the core uses one cycle form: the requester raises `req`
with its address, write, byte enables and write data, and holds them all until `ready` is
high for one clock; read data is valid in that clock. A device may give `ready` in the
same clock it sees `req`. Byte enables are big-endian, as on the SH-2: bit 3 is D31-D24.

### Clocks

One fabric clock, `i_clk`, and clock enables from the board: `i_ce_sys` (the SH-2s, SCU
and VDP1, 26.8465 or 28.6364 MHz: `o_clk352` from the SMPC says which), `i_ce_dot` (VDP2),
`i_ce_scsp` (22.5792 MHz; on the ZedBoard 512 in every 1,298 clocks, the codec's frame),
`i_ce_68k` (the 68000's bus states: with `i_ce_scsp`, two to a 11.2896 MHz CPU clock, as
`mot_68000` counts them) and `i_ce_smpc`. A clock
generator (`ss_clkgen`) comes with the first board build.

### Resets

`i_rst_n` resets everything. The SMPC holds the slave SH-2 (until SSHON) and the 68000
(until SNDON) in reset, and its SYSRES/CKCHG reset (`w_sys_reset`) resets the master too.

## `ss_map`: address decode

Combinational. The SH-2 external address is A26-A0; `ss_map` compares its 64 KB page
(A26-A16) with the window edges and gives a region code (`ss_defs.svh`) and the offset in
the window, with mirrors folded (only the address bits the device decodes are kept).
Unmapped space is `SS_RGN_NONE`: it answers at once, reads 0 and drops writes.

| Region | Window | Mirror | Offset bits |
| --- | --- | --- | --- |
| BIOS | `0x000_0000`-`0x00F_FFFF` | 512 KB | A18-A0 |
| SMPC | `0x010_0000`-`0x017_FFFF` | 128 B | A6-A0 |
| Backup RAM | `0x018_0000`-`0x01F_FFFF` | 64 KB (32 KB on odd bytes) | A15-A0 |
| WRAM-L | `0x020_0000`-`0x03F_FFFF` | 1 MB | A19-A0 |
| MINIT / SINIT | `0x100_0000`-`0x17F_FFFF` / `0x180_0000`-`0x1FF_FFFF` | — | — |
| A-bus CS0 / CS1 / dummy | `0x200_0000`-`0x3FF_FFFF` / `0x400_0000`-`0x4FF_FFFF` / `0x500_0000`-`0x57F_FFFF` | none / none / none | A24-A0 / A23-A0 / A22-A0 |
| A-bus CS2 (CD block: registers and data port at `0x589_xxxx`, the port also at `0x581_8000`) | `0x580_0000`-`0x58F_FFFF` | 1 MB | A19-A0 |
| Sound RAM / SCSP | `0x5A0_0000`-`0x5AF_FFFF` / `0x5B0_0000`-`0x5BF_FFFF` | 512 KB / 4 KB | A18-A0 / A11-A0 |
| VDP1 VRAM / FB / registers | `0x5C0_0000` / `0x5C8_0000` / `0x5D0_0000` (512 KB windows) | 512 KB / 256 KB / 32 B | A18-A0 / A17-A0 / A4-A0 |
| VDP2 VRAM / colour RAM / registers | `0x5E0_0000` (1 MB) / `0x5F0_0000` (512 KB) / `0x5F8_0000` (256 KB) | 512 KB / 4 KB / 512 B | A18-A0 / A11-A0 / A8-A0 |
| SCU | `0x5FE_0000`-`0x5FE_FFFF` | 256 B | A7-A0 |
| WRAM-H | `0x600_0000`-`0x7FF_FFFF` | 1 MB | A19-A0 |

The register mirror sizes are the smallest power of two that holds each device's
registers. Check them against the manuals when each device's registers are built.

## `ss_cbus`: C-bus arbiter

Three masters: 0 the SCU's DMA (its levels and its DSP's D0 transfers, which share the
port a cycle at a time), 1 the master SH-2, 2 the slave SH-2. When the bus is idle and
anyone asks, the lowest index wins, and the grant is held until that cycle's
`ready`. A new grant takes one idle clock. This is a placeholder for the real protocol
(the SH-2s' BREQ/BACK and the SCU holding the bus for DMA, Gate 3). While the SCU's DMA has
a transfer, the SH-2s' accesses to the A- and B-bus and their writes to its registers wait.

## MINIT and SINIT

A write anywhere in `0x100_0000`-`0x17F_FFFF` pulses the slave SH-2's FRT input capture
pin (`i_fti`) for the clock of the write, and `0x180_0000`-`0x1FF_FFFF` the master's (Sega's
ST-202). This is how the two CPUs signal each other. The cycle finishes at once.

## SMPC data lanes

The SMPC's registers are bytes on odd addresses. A read returns the byte on both odd
lanes (D23-D16 and D7-D0); a write takes D23-D16 when byte enable 2 is set, otherwise
D7-D0.

## The SH-2s

Both are [`hit_sh2`](../../../cpu/hit_sh2/README.md), the Gate 1 core: every SH-2
instruction, delayed branches, exceptions, IRL and NMI interrupts, and of the on-chip
modules only the interrupt controller's ICR. It runs the SH-2's five-stage pipeline
with the manual's cycle counts, with no cache (Gate 2), so every fetch is a C-bus
cycle; the 32-bit fetch saves the second fetch of each pair. Neither CPU
has an interrupt source yet: `i_irl` is 0 until the SCU's interrupt controller
(Gate 4). The core's own checks are in its README; here, `ss_tb` boots the master
from a small BIOS.

## `ss_scsp`: the sound block

Gate 7 ([`SS_GATE7.md`](SS_GATE7.md)). Step 1: the sound CPU. `mot_68000` runs from sound
RAM, held in reset until the SMPC's SNDON and again at SNDOFF.

- **Its bus:** a cycle starts when /AS and a data strobe are low and ends with /DTACK as soon
  as the data is there. A20 = 0 is sound RAM, A20 = 1 the registers (manual 1.1, table 1.1).
  An interrupt acknowledge is answered with /VPA (an autovector, 24 + its level), from
  step 2.
- **Two masters:** sound RAM (one 16-bit port, `o_mem_*`) and the registers (an
  `ss_regfile`, still without behaviour) each go to the B-bus or the 68000: a free port to
  whichever asks, to the one not served last when both do. A B-bus longword is two sound
  RAM cycles, and a 68000 cycle may come between them. A port whose master's request goes
  away (SNDOFF in the middle of a cycle) is freed. From step 2 the registers have a third
  master, the SCSP's DMA, and sound RAM too (`ss_arb`, round-robin over three).

Step 2: `ss_scsp_ctl` gives the registers their timers, interrupts, DMA and MIDI flags.

- **Timers A, B and C** (H'418-H'41C) count once every 2^TxCTL samples (a sample is 512
  clocks of the 22.58 MHz enable). A write of TIMx starts the count there; the request comes
  when it reaches H'FF, and the count goes on from H'00, so every 256 × 2^TxCTL samples.
- **Interrupts.** Sources 0-10 as table 4.3 lists them (INT0-2N, MIDI in, DMA end, CPU,
  timers A-C, MIDI out, sample) set SCIPD and MCIPD; SCIRE and MCIRE reset them, and a 1
  written to bit 5 of SCIPD or MCIPD sets it. The 68000's level is the highest
  SCILV2-0 value among the enabled (SCIEB) pending sources, SCILV bit 7 covering sources
  7-10. The main side's request (MCIPD & MCIEB) goes to the SCU, where it is the sound
  request (bit 6, vector H'46).
- **DMA** (H'412-H'416): EX starts it; DTLG bytes move a word at a time between sound RAM
  at DMEA and the registers at DRGA, DI = 0 to the registers, DI = 1 to sound RAM. GA writes
  zeros without reading. EX reads 1 while it runs; the end sets source 4.
- **MIDI** (H'404): no MIDI port; MOEMP reads 1, the buffers empty, and source 9 (MIDI out
  empty) is always pending.

Step 3: `ss_scsp_slot` plays the 32 slots and mixes them, computing what our model
`sw/tools/scsp_ref.py` computes, sample for sample.

- **When:** once a sample (512 clocks of the 22.58 MHz enable) it outputs the sample it
  computed the time before, applies the slot register and MVOL writes made since (they wait
  in a 64-entry queue; a writer waits while it is full), then works through slots 0-31 in
  turn. KYONEX acts as figure 4.2 shows: each slot with KYONB 1 that is off or releasing
  starts; each with KYONB 0 that is sounding releases.
- **Pitch** (4.2.5): the read position moves (1024 + FNS) × 2^OCT / 1024 samples a
  sample, OCT signed (−8 to 7). It is kept as 17.18 fixed point.
- **The data:** SA in bytes; 16-bit words at SA + 2n, or 8-bit bytes at SA + n made
  16-bit (big-endian, as the 68000 sees them). Linear interpolation between the data at the
  position and the one after it, with 10 bits of the fraction. Each slot keeps the two
  values it read, so it reads sound RAM only when its position moves on. SBCTL inverts the
  sign bit and the others; SSCTL 1 gives the noise generator's value, 2 zeros.
- **Loops** (4.2.1, figure 4.4): LSA and LEA count samples from SA. Off: the slot stops when
  the position reaches LEA. Normal: back by LEA − LSA. Reverse: forward to LSA, then from
  LEA backward to LSA, again and again. Alternating: forward to LEA, backward to LSA, forward
  again.
- **The envelope** (4.2.2): a 10-bit attenuation, 000 loudest, 3FF silent, in steps of
  6/64 dB. Each segment moves it by a rate (below). The attack falls to 000; with
  LPSLNK it then holds 000 until the position reaches LSA, and the slot goes to D1 at that
  moment wherever the attack has got to. With EGHOLD the output holds 000 through the
  attack while the attack's time runs as usual, and D1 starts from 000. D1 rises until its
  top five bits reach DL; D2 goes on to 3FF; the release goes to 3FF and the slot stops.
- **Level:** the slot's attenuation is the envelope + 4 × TL (TL bit 0 = 0.375 dB, bit 4 =
  6 dB: table 4.18); SDIR leaves both out. The direct mix adds (7 − DISDL) × 6 dB and
  DIPAN's 3 dB steps on one side (table 4.21; 0F and 1F silence that side). An attenuation
  a becomes the gain 2^(−a/64) from a 64-entry table and a shift.
- **The sum:** all slots' left and right, then MVOL, then clipped to 16 bits.
- **The sound stack** (H'600-H'67F): each slot writes its output after the envelope and TL
  (before the mix) at word 32 × g + n, g changing each sample; a slot that is off writes 0;
  STWINH stops the writes. CA (H'408 bits 10-7) is the read position of slot MSLC divided by
  4096.

Step 4 adds the LFO, FM and noise to `ss_scsp_slot` (and to the model):

- **The LFO** (4.2.6, figure 4.46): each slot's LFO has a position 0-255 that moves on once
  every 44100 / (256 f) samples, f from table 4.14 (1013 samples at LFOF 00, 1 at 1F);
  LFORE 1 holds it at 0. Its waveforms from the position a: saw a, square (0 below 128,
  else FF), triangle (2a, then 511 − 2a), noise. ALFO is that value; PLFO is the same
  waveform with its MSB turned over (figure 4.46's note), read signed (−128 to 127).
- **ALFO** adds ALFO >> (7 − ALFOS) to the slot's attenuation (none at ALFOS 0): ALFOS 7
  is 24 dB at FF, each step less half (table 4.17). SDIR leaves it out with EG and TL.
- **PLFO** moves 1024 + FNS by (1024 + FNS) × PLFO × 2^(PLFOS − 1) / 32768 before OCT's
  shift: ±25% (about +390 / −500 cents) at PLFOS 7, half each step less (table 4.17).
- **Noise:** one 17-bit LFSR (x^17 + x^14 + 1) that moves on once a slot, 32 times a
  sample; a slot takes its low 16 bits. SSCTL 1 plays that value as the slot's data; the LFO's
  noise waveform is its top 8 bits, and LFORE and LFOF don't touch it.
- **FM** ("FM sound source method" 2-3): MDL 5-F. The slot reads two stack words, at its
  own word 32 × g + n plus MDXSL and plus MDYSL (6 bits, wrapping in 64), averages them
  ((X + Y) / 2, rounding down) and shifts the average left MDL + 3 places in 1/2^18-sample
  units: ±32 samples at MDL 5 to ±32768 at F, as table 4.10 gives. The displacement keeps
  11 bits of whole samples (±1024: "the effective address bit for displacement is 10 bits"),
  and is added to the read position, taken away while the slot moves backward. Only the
  read changes: the position, its loops and CA go on as without FM. The read may land
  outside SA to LEA, before SA too.
- **Which generation:** the SCSP's slots are a pipeline; a slot reads its modulation
  before the four slots before it have written theirs. So MDXSL / MDYSL 3C-3F (those four
  words) read what the words held before. With that, table 4.16's values give what the
  manual says: 20 a slot's own latest output, 00 the one before; 1F slot n − 1's latest,
  3F the one before.

Step 5 adds the effect DSP, `ss_scsp_dsp` (and `Dsp` in the model; manual 4.3 and chapter 5,
figure 5.1, and the SCSP/DSP Assembler User's Manual):

- **Its input:** each slot adds its output (after the envelope, TL and ALFO, as on the stack)
  into MIXS[ISEL] at IMXL's level: 0 dB at 7, 6 dB less each step down, nothing at 0. MIXS is
  20 bits, 4 below the slot's 16, and has no overflow protection (4.2.7): the sum wraps. EXTS
  is the CD's last stereo sample when the slots are done.
- **A run:** once a sample, after the slots, the 128 steps of MPRO in order. In a step:
  INPUTS by IRA (MEMS 00-1F, MIXS 20-2F, EXTS 30-31, 0 above) and TEMP at TRA + MDEC_CT;
  X is TEMP or INPUTS (XSEL); Y is FRC_REG, COEF[COEF], YREG bits 23-11 or 0 and YREG bits
  15-4 (YSEL: the assembler's YREGH and YREGL); B is TEMP or SFT_REG (BSEL), 0 with ZERO,
  negated with NEGB. SFT_REG = X × Y / 4096 + B, 26 bits. The shifter gives 24 bits: SHFT 0
  ×1 and 1 ×2 with overflow protection, 2 ×2 and 3 ×1 without (the assembler's S1-S3).
- **Sound RAM:** MRD reads and MWT writes the word at MADRS[MASA] + ADRS_REG (with ADREB) +
  NXADR + MDEC_CT, kept inside the ring buffer (RBL: 8K to 64K words) that starts at RBP × 4K
  words. With TABLE the address leaves out MDEC_CT and the ring (16 bits from RBP). NOFL
  keeps the data's top 16 bits; without it, our 16-bit form below. IWT puts the data read in
  MEMS[IWA].
- **Stores** use the step's own result: TEMP[TWA + MDEC_CT] (TWT); EFREG[EWA], the shifter's
  top 16 bits (EWT); FRC_REG (FRCL: the shifter's bits 23-11, or 0 and bits 11-0 at SHFT 3);
  ADRS_REG (ADRL: INPUTS bits 23-16 with their sign, or the shifter's bits 23-12 at SHFT 3:
  the assembler's store modes A and B); YREG = INPUTS (YRL). MDEC_CT goes down by one a run,
  so TEMP and the ring buffer move by one each sample.
- **The output:** EFREG 0-15 with slots 0-15's EFSDL / EFPAN and EXTS 0-1 with slots 16-17's
  (table 4.24), levels and pans as DISDL / DIPAN, join the sum before MVOL. A run works on its
  sample's MIXS, so EFREG reaches the output one sample after the slots that fed it.
- **Off by default.** The instruction layout is ours (below), so `ss_scsp`'s DSP parameter is
  0 except in `make scsp_samples`'s bench: the DSP doesn't run and EFREG stays out of the mix
  (a program written for the SCSP's own layout would read and write sound RAM wrongly in
  ours). EXTS still goes through EFSDL, and the registers keep what is written.
- **The registers:** writes to COEF, MADRS, MPRO, TEMP, MEMS, EFREG and H'400 (RBL, RBP) go
  through the slot engine's queue and wait while the DSP runs. TEMP, MEMS, MIXS and EFREG read
  the DSP's own (TEMP at its index in the buffer, MDEC_CT left out); a write to MIXS is lost.
- **Time:** three clocks a step and each memory cycle, about 400 clocks a run; it runs while
  the slots work on the next sample, and the slot engine waits for it before its effect mix.

Our instruction layout (bits of the 64-bit MPRO word; H'800 + 8s holds bits 63-48 of step s):

| Bits | Field | Bits | Field | Bits | Field |
| --- | --- | --- | --- | --- | --- |
| 63-57 | TRA | 37-33 | IWA | 19 | YRL |
| 56 | TWT | 31 | TABLE | 18 | NEGB |
| 55-49 | TWA | 30 | MWT | 17 | ZERO |
| 47 | XSEL | 29 | MRD | 16 | BSEL |
| 46-45 | YSEL | 28 | EWT | 15 | NOFL |
| 44-39 | IRA | 27-24 | EWA | 14-9 | COEF (its address) |
| 38 | IWT | 23 | ADRL | 8-4 | MASA |
| | | 22 | FRCL | 3 | ADREB |
| | | 21-20 | SHFT | 2 | NXADR |

Bits 48, 32, 1 and 0 are unused. Sound RAM's 16-bit form (NOFL 0) is ours too: the sign, a
4-bit shift e (how many of the bits below the sign repeat it, at most 11) and the 11 bits that
follow the sign once the value is shifted left by e; read back, they are shifted right by e.

Our choices, marked VERIFY until a document or a console says otherwise:

| Choice | Why |
| --- | --- |
| A19 and A21-A23 are not decoded: sound RAM repeats at H'080000, the registers every 4 KB from H'100000, and both again every 2 MB | Table 1.1 gives only the two windows |
| No fixed wait states for the 68000; it waits only for the memory | The manual gives no access time for the 68000's side |
| Round-robin between the B-bus and the 68000 | The manual says both reach sound RAM, not in what order |
| The DMA shares the same round-robin, and takes no fixed time per word | The manual gives no DMA timing |
| A TIMx write starts that count, so the first request comes after 255 − TIMx counts, then every 256 | Table 4.30's longest time (TIMx 0) suggests 256 counts; whether a write's first period is 255 or 256 is not stated |
| The prescaler restarts when TIMx is written | Not stated |
| SCILV bit 7 serves sources 7-10 | Table 4.3 gives SCILV only 8 bits |
| A source's set wins over a SCIRE reset on the same clock | Not stated |
| MIDI out empties at once, so source 9 is always pending | There is no MIDI port on the console's board we copy |
| Slot register writes take effect at the next sample, in the order written | The manual doesn't say when a write reaches a slot |
| The envelope's rates: rate r (0-31) becomes e = 2r + k, at most 63, k the key rate scaling (KRS + OCT, 0-15; none when KRS = F); each sample the attenuation moves (4 + e mod 4) × 2^(e div 4) / 8192 steps; an attack with e of 62 or 63 is at 000 at once | "00 = minimum, 1F = maximum" only (decision 2): judged by ear on the board |
| The attack is linear in dB, like the other segments | Figure 4.8 draws straight lines |
| EGHOLD: the output holds 000 during the attack and D1 starts from 000 | The text says "held at 000H" with EGHOLD = 1; figure 4.8 has its two drawings the other way round |
| LPSLNK: D1 begins when the position reaches LSA, wherever the attack is | Figures 4.9-4.11 |
| A 10-bit attenuation in steps of 6/64 dB; TL adds 4 steps per bit 0 | TL's table: bit 0 is 0.4 dB, bit 4 6 dB |
| Interpolation with 10 fraction bits, rounding down | Linear interpolation is all the manual says |
| A slot that is off adds nothing and writes 0 to the stack | Not stated |
| The stack's two generations alternate each sample | "Two generations" only (table 4.4) |
| MVOL: 3 dB a step below F, 0 silent | MVOL's levels are not given |
| The loop's ends: off stops at LEA; normal loops when the position reaches LEA; a step longer than the loop lands on LSA (normal), LEA (reverse) or the far end (alternating) | Figure 4.4 shows the order of the parts, not the end samples |
| The LFO's frequency: one step of 256 every round(44100 / (256 f)) samples | Table 4.14 gives the frequencies only |
| The LFO's waveforms as given above; PLFO is ALFO's waveform with the MSB turned over | Figures in table 4.15-4.16 and figure 4.46's note; the start of each waveform is not stated |
| ALFO: ALFO >> (7 − ALFOS) steps of 6/64 dB (ALFOS 1 is 0.28 dB at FF, table 4.17 says 0.4) | Table 4.17's levels, made a shift |
| PLFO: ±25% at PLFOS 7, linear in frequency, halved each step | Table 4.17's cents (494 at 7), made linear |
| The noise: a 17-bit LFSR (x^17 + x^14 + 1) moving once a slot | "White noise" only |
| FM: (X + Y) / 2 rounded down, shifted by MDL + 3; 11 bits of whole samples kept | Tables 4.8 and 4.10, and the clipping text |
| FM's displacement moves the read only, not the position or the loop | "The waveform address pointer adds the phase" |
| MDXSL / MDYSL 3C-3F read the word's old data | Table 4.16 and the slot connection formula, with the pipeline of figure 4.25 |
| SDIR leaves out ALFO with EG and TL | Not stated |
| The DSP's field positions in MPRO (the table above) | No Sega document gives them (decision 1): figure 5.1 names the fields and widths, the assembler manual shows only hex |
| A DSP step in order: operands, multiply and add, memory, stores; a store takes the step's own result | The assembler's view ("no need to be aware of pipeline processing"); the SCSP's pipeline is not given |
| X × Y / 4096 rounded down, a 26-bit sum that wraps | Figure 5.1's widths; COEF's format (4096 = 1.0) |
| MRD and MWT in one step: the read, then the write | Not stated |
| ADRS_REG adds as a signed 12-bit number | Store mode A gives it INPUTS's sign |
| Sound RAM's 16-bit form (NOFL 0) as above | Figure 5.1's "CONVERTER" only |
| Ring buffer addresses in words from RBP × 4K words; TABLE leaves out MDEC_CT and the ring | RBP's 4K-word boundary; figure 5.1's TABLE gate after MDEC_CT |
| MIXS: IMXL in 6 dB steps like DISDL, 4 bits below the slot's 16, wrapping | Table 4.19's levels; MIXS's 20 bits; "no overflow protection" |
| EFREG reaches the output a sample after its slots; EXTS is the CD's last sample when the slots are done | Not stated |
| DSP register writes wait while the DSP runs; MIXS writes are lost | Not stated |
| The DSP off unless built with DSP = 1 | Decision 1: our layout until a document gives Sega's |

## `ss_smem_axi`: sound RAM on the ZedBoard

Gate 7 step 6. Sound RAM lives in the PS DDR (512 KB at the Saturn's DDR base + 4 MB, each byte
at its own address, as `ss_ddr` laid it out before), reached through S_AXI_HP2, a port of its
own. A read straight from the DDR takes 14 to 27 clocks (the HP0 probe's numbers), and a
sample is 1,298 clocks on the board: with every access going to the DDR, the slot engine's
busiest sample in `make scsp_samples` took 2,712 clocks (17 clocks an access). So the port has a
cache:

- **8 KB, two-way set associative, lines of 32 bytes** (four 64-bit beats; one block RAM a
  way), the way used longer ago refilled. The set is address bits 5 and up crossed (XOR) with
  the tag moved up two bits, so blocks on round boundaries fall in different sets: the
  test's waveforms at H'10000, H'20000 and H'30000 shared a set in a direct-mapped cache and
  cost 31 misses in one sample (1,361 clocks); now the busiest sample takes 662 clocks of its
  1,298 (`make scsp_samples`, the pass with the cache).
- **The request is registered first.** The SH-2s reach sound RAM through the C-bus and the
  SCSP's arbiter, and the first build, with the request going straight to the tags, missed
  timing by 11.7 ns (37 logic levels from the master SH-2 to the tag RAM's write enable). So
  every access starts a clock after its request; the times below count from there.
- **The last beat read is kept in a register** and a read in it answers at once: the slots
  read a word and the next, the 68000 its code in order. Another hit answers a clock later.
- **A miss** reads the whole line as one INCR burst of four beats from its start and answers
  when its own beat arrives; it waits first for a write still in flight, as AXI doesn't order
  a read after a write.
- **Writes go through** (one beat, two byte strobes), answer at once unless the last one is
  still waiting for its response, and update the line and the kept beat if they hold it; a
  write miss doesn't fill. Nothing else writes sound RAM in the DDR, so the cache never goes
  stale.
- **Errors:** a response other than OKAY or a handshake missing for 65,536 clocks sets
  `o_err` (LD0 on the board, with the other ports'); a timed-out read answers 0.

The board's SCSP enable comes exactly 512 times in 1,298 clocks, evenly, so a sample is
exactly the codec's frame (`adau1761_out`, FRAME_CLKS 1298): no sample is dropped or repeated,
at 44.093 kHz (22.574 MHz for 22.5792, -0.016%).

## Blocks still idle

In `ss_scsp`, the DSP is built but off (step 5: its layout is ours, VERIFY), so EFREG doesn't
reach the mix; the slots, MIXS and EXTS work. On the ZedBoard the SCSP plays through the codec
(step 6). The other blocks are covered gate by gate in
[`SS_GATES.md`](SS_GATES.md).

## Checks

| Bench | What it checks |
| --- | --- |
| `ss_map_tb` | 235,513 addresses against a reference decode written as plain ranges: every 64 KB page at 16 offsets, both sides of every window edge, mirrors, 200,000 random addresses |
| `ss_cbus_tb` | 9,000 random cycles from three masters against a device with 0-5 clocks of wait: each cycle gets exactly one `ready` with the right address, data and owner; the device side holds still while waiting; priority at an idle bus; read data |
| `ss_tb` | The whole top elaborates with `mot_68000`. A 13-longword BIOS boots the master SH-2, which stores 0x12345678 to WRAM-H and loops (`master_boot`: exactly that one write, its PC in the loop, the slave still in reset); the cartridge, VDP1, sound, CD, sector and audio ports stay idle and the C-bus stays with the master for 20,000 clocks (`top_idle`); the video is one black pixel a dot clock (`top_video`) |
| `make sh2_trace` | `hit_sh2` alone against `sw/tools/sh2_ref.py`: 257 programs, directed and random (see the [`hit_sh2` README](../../../cpu/hit_sh2/README.md)) |
| `make top_lint` | Verilator `-Wall` over the whole design: no errors |
