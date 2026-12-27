# Saturn Gate 7: SCSP and the sound CPU

`FEAT-082`, Gate 7 of [`SS_GATES.md`](SS_GATES.md#gate-7-scsp-and-the-sound-cpu).
Author: Kyle D. Gilsdorf.
**Status: step 1 passes in simulation and its board image meets timing (2026-12-23): 83% of the
LUTs, 95% of the slices. The user (2026-12-24): the ZedBoard stays for this gate, and
the CD block waits for the XC7K325T board ([D4](SS_SCOPE.md#3-decisions)). Steps 2 to 5 pass in
simulation (2026-12-24); the DSP is built but off by default (decision 1). Step 6's board
image meets timing and fits (2026-12-25): 93% of the LUTs, 99.6% of the slices. On the board
(2026-12-26) the user heard the test tones (scale, A4 panned, chord) and the US BIOS's menu
sounds, and after a power-cycle the BIOS's start-up chime.**

Today `ss_scsp` is a register file: what is written reads back, and the B-bus reaches sound
RAM, but nothing sounds and the 68000 waits at its first bus cycle. This gate makes the sound
block work: the 68EC000 running its driver from sound RAM, the SCSP's 32 slots, envelope, LFO,
FM, mixer, timers, interrupts, DMA and the effects DSP, and the ZedBoard's codec playing it.

Sources:
- **Sega's SCSP User's Manual (1997)**, the HTML copy at infochunk.com
  (`segahtml_en/hard/scsp`): chapter 1 (the sound block, its memory map, start-up, interrupts),
  2 (specifications), 3 (the two CPU interfaces), 4 (every register: the slot registers, tables
  4.1-4.33, figures 4.2-4.59) and 5 (the DSP: figure 5.1 and its memories).
- **Sega's SCSP/DSP Assembler User's Manual** (`segahtml_en/sndt/tool/dasm`): the DSP's
  instructions, operands and coefficient formats as the assembler writes them.
- **The BIOS:** the user's dump, for the 68000 driver it loads and the sounds it plays.
- Sega's copyright: read there, kept on disk only (outside the repository), never copied in.
- **No emulator or SDK source** ([the evidence rule](SS_GATES.md#what-counts-as-evidence)).

## Decisions

Confirmed by the user on 2026-12-23.

1. **The DSP is built, its instruction layout marked VERIFY.** No Sega document found gives
   where each field (TRA, TWT, TWA, XSEL, YSEL, IRA, IWT, IWA, TABLE, MWT, MRD, EWT, EWA,
   ADRL, FRCL, SHFT, YRL, NEGB, ZERO, BSEL, NOFL, COEF, MASA, ADREB, NXADR) sits in the 64-bit
   MPRO word: figure 5.1 names the fields and their widths, the assembler manual shows only hex.
   The data path follows figure 5.1; the field positions are one table, chosen by us and marked
   VERIFY, and the DSP's output (EFREG to the mixer) is off by default until a document gives the
   layout. Changing the layout then changes that table only.
2. **Where the manual gives no number, our own values, judged by ear.** The envelope's step
   for each rate (AR, D1R, D2R and RR say only "00 = minimum, 1F = maximum"), the LFO's noise
   generator, and the interpolation's and mixer's rounding are chosen from the manual's
   descriptions. Each is marked VERIFY in [`SS_HARDWARE.md`](SS_HARDWARE.md), and the check is by
   ear on the board (the BIOS's sounds, test tones of our own): the user's Saturn doesn't
   power on, so it can't be measured.

## What the manual gives

- **The sound block** (1.1, table 1.1): the 68EC000 at 11.2896 MHz sees sound RAM at
  H'000000-H'07FFFF and the SCSP's registers at H'100000-H'100EE3; the SH-2 sees them at
  H'05A0_0000 and H'05B0_0000. The SH-2 must not use byte accesses. The 68000 can't reach the
  main block. RESET and TAS are not to be used.
- **The slots** (4.1, tables 4.1-4.2): 32 slots of 32 bytes at H'100000-H'1003F7: key on and
  off (KYONEX, KYONB), the sample's start, loop start and loop end (SA, LSA, LEA), 8- or 16-bit
  two's complement (8B), loop modes (LPCTL: none, normal, reverse, alternating), the envelope
  (AR, D1R, D2R, RR, DL, KRS, EGHOLD, LPSLNK), FM input (MDL, MDXSL, MDYSL), level (TL),
  pitch (OCT, FNS: table 4.13), LFO (LFORE, LFOF, PLFOWS, PLFOS, ALFOWS, ALFOS: tables
  4.14-4.17), the mixer (ISEL, IMXL, DISDL, DIPAN, EFSDL, EFPAN), and SBCTL / SSCTL (sound
  source: sound RAM, noise or zero).
- **The common registers** (table 4.3): MVOL, DB, M4 (the memory size); RBL / RBP (the DSP's
  ring buffer); MIDI (MIBUF, MOBUF and their flags); the slot monitor (MSLC, CA, SGC, EG);
  DMA (DMEA, DRGA, DTLG, GA, DI, EX); the timers (TACTL / TIMA, TBCTL / TIMB, TCCTL / TIMC:
  tables 4.26-4.30); the interrupts (SCIEB, SCIPD, SCIRE, SCILV0-2 to the 68000 with
  autovectored levels; MCIEB, MCIPD, MCIRE to the SCU: table 4.31, figures 4.55-4.58).
- **The sound stack** (table 4.4): each slot's output, two generations, for FM.
- **The DSP** (5, table 4.5): COEF (64 × 13 bits), MADRS (32 × 16 bits), MPRO (128 × 64 bits),
  TEMP (128 × 24, a ring that moves by one each sample), MEMS (32 × 24), MIXS (16 × 20), EXTS
  (2 × 16, the CD's audio), EFREG (16 × 16); 128 steps a sample, a 24 × 13 multiplier and a
  26-bit adder.
- **The output:** 44.1 kHz stereo, linear interpolation of the sample data.

## The steps

Each step ends with its own bench passing, the earlier ones still passing (`make ss_smpc`,
`make bios_check`, `make bios_pad`, the board's `make sim_check`), and the docs and CHANGELOG
updated.

### Step 1: the sound CPU

- `mot_68000` on the SCSP's 68000 interface: sound RAM and the registers at their 68000
  addresses, held in reset until SNDON and again at SNDOFF, as now. The interrupt lines come in
  step 2.
- **A test program of our own** in 68000 assembly (`sw/snd/`, assembled with vasm): it writes
  known words to sound RAM and the registers, reads them back and leaves a result word that an
  SH-2 program reads.
- **Check:** the bench above; the BIOS still reaches its language screen (F1B01B06), now with
  its 68000 driver running (where it waits, logged).
- **Fit:** build the board image at once and record LUTs, slices and block RAM. The 68000 is
  about 11,000-12,000 LUTs on the ML505 and the image is at 66% LUTs and 82% slices, so this is
  the first measurement of whether the sound block fits ([SS_SCOPE.md](SS_SCOPE.md#fit-checkpoints)).

**Results (2026-12-23):**
- **The bus.** `ss_scsp`: a 68000 cycle starts at /AS with a data strobe and ends with
  /DTACK when the data is there. A20 picks sound RAM or the registers, and each of the two
  has the B-bus and the 68000 as masters, round-robin. The choices without a document are
  in [`SS_HARDWARE.md`](SS_HARDWARE.md#ss_scsp-the-sound-block), marked VERIFY.
- **A fix on the way.** `i_ce_68k` came at 11.2896 MHz, but `mot_68000` takes one enable a
  bus state, two a CPU clock: the 68000 would have run at 5.6 MHz. It now comes with every
  `i_ce_scsp` (22.5792 MHz) in `ss_zed_core` and every bench. The board bench's clock check
  wants 22.5792 MHz.
- **`make snd_cpu`:** `sw/snd/snd_test.s` (vasm) attached to `sw/cpu/snd.S`
  (`mk_ss_rom.py --attach`) on `ss_scu_sys_tb` (`+SND=1`). PASS with sound RAM answering at
  once and with 0-9 clocks of latency (`+SLAT=9`, `+CE_GAP=3 +LAT=7`). Both times the
  68000 passed all its checks: words, bytes, longwords, the top of sound RAM, the
  registers by word, byte and longword, and the word from the SH-2. The SH-2 saw the 68000's
  writes, and SNDOFF held it: it wrote nothing in reset. SNDON started it again from its
  reset vector (RUNS = 2). The 68000 and the B-bus asked for sound RAM on the same clock 44
  and 1,142 times.
- **Planted bugs** (in a scratch copy): the 68000's byte lanes swapped stop it at its byte
  check (RESULT H'BAD3, the SH-2's check H'105); an arbiter that drops its owner fails
  `snd_hold`, a sound RAM cycle changing while it waits.
- **`make bios_check`** (US 1.01a): PASS, its frame at V-blank 200 equal to both models'
  (CRC 4C42B3F3), no DDR error. The BIOS loads its sound driver and gives SNDOFF and SNDON
  (clocks 53.1 and 55.9 million). The 68000 then makes 3.4 million bus cycles: 33,695
  register reads and 2,511 writes. It waits in a loop at sound RAM H'011DA-H'011FE, logged as
  `bios_68k`.
- **Still passing:** `make top_lint` (no errors, 14 warnings, none in `ss_scsp`); `make ss_smpc`, `make ss_dual`, `make ss_devregs`,
  `make verilator_all` (12 benches), the board's `make sim_check` (both clock modes and with
  jitter, the 68000's enable at 22.58 MHz, never on two clocks in a row). `make bios_pad`: the two presses still move the
  highlight to Italiano, but the frame's CRC is now DDF45C54 (both models agree): the sound
  driver shifts the menu's animation, so `BIOS_PAD_CRC` was changed from E2D88E2F.
- **Timing.** The first `make bit` missed by about 7.6 ns in the 68000 (its read-ahead
  address, as its README says, 25 ns of logic), and Vivado 2024.2 then crashed (signal 11)
  in physical optimisation. The 68000 moves only on `i_ce_68k`, which never comes on two
  clocks in a row (`INC_SCSP` is less than half of 2^32; the board bench now checks it).
  So `ss_zedboard.xdc` gives its register-to-register paths two clocks, as for the SH-2s
  (D7) and the Mega Drive's 68000. The second build meets timing: the fabric clock WNS
  +0.272 ns, WHS +0.019 ns (the worst path is the SCU's to the DDR bridge); the USB host's
  48 MHz clock +10.911 ns.
- **Fit:** 44,339 LUTs (83.3%; +9,155, the 68000 and its bus), slices 12,682 of 13,300
  (95.4%; +1,807), 17,719 registers (16.7%), block RAM 133 of 140 tiles (unchanged), 17 DSPs.
  The 68000 is about what its README measured out of context (9,705 LUTs). What is left:
  8,861 LUTs and 618 slices for the SCSP's slots, envelope, LFO and DSP (steps 3-5), the
  rest of VDP2 (Gate 8) and the CD block (Gate 10). [`SS_SCOPE.md`](SS_SCOPE.md#fit-checkpoints)
  estimated 8,000-12,000 LUTs for the SCSP and the 68000 together and 4,000-6,000 for the CD
  block. That is over what is left, so D1 came back to the user, who chose (2026-12-24) to
  stay on the ZedBoard and take the first fallback: the CD block's firmware on the ARM (D4),
  which leaves about 1,000-2,000 LUTs of CD block in the PL. Later that day the user moved the
  firmware back to `mips32_1`, on the XC7K325T board that takes over from the ZedBoard, so the
  CD block takes none of what is left here.

### Step 2: timers, interrupts and DMA

- Timers A, B and C with their prescalers (tables 4.26-4.29), the sample interrupt, the
  interrupt controller to the 68000 (levels by SCILV0-2, autovectored) and to the SCU, the
  SCSP's DMA between its registers and sound RAM (DMEA, DRGA, DTLG, DI, GA, EX), and MIDI's
  registers reading as an empty buffer.
- **Check:** 68000 and SH-2 test programs of our own: each timer's period against table 4.30,
  each interrupt reaching its level, a DMA in both directions and with GA (zero fill).

**Result (2026-12-24): passes in simulation.**

- **Where:** `ss_scsp_ctl` (timers, interrupts, DMA, MIDI flags) and `ss_arb` (a round-robin
  for three masters) in `ss_scsp`; the 68000's interrupt acknowledge now takes /VPA. See
  [`SS_HARDWARE.md`](SS_HARDWARE.md#ss_scsp-the-sound-block).
- **`make snd_irq`:** `sw/snd/snd_irq.s` (the 68000's checks) attached to `sw/cpu/snd_irq.S`
  (the master SH-2's), on the whole top, once with sound RAM at once and once with the
  SH-2's bus slowed and sound RAM answering 0-9 clocks late. Both pass: the 68000's RESULT
  H'600D at its step 11, the SH-2's STAT_M 1. On the way:
  - MIDI reads empty; a 1 to SCIPD bit 5 interrupts the 68000 (level 2), from the 68000 and
    later from the SH-2.
  - Timer A with TACTL 0-7, timer B (TBCTL 1) and C (TCCTL 3): the bench times every
    request, 18 in all, each (255 − TIMx) × 2^TxCTL samples after its write, or 256 ×
    2^TxCTL after the one before: 0 wrong. Timer A at level 6, B and C at 3, and each
    request seen in SCIPD as its own bit.
  - The sample interrupt (level 3 by SCILV bit 7): 2-10 within timer A's 9 samples. With
    sound RAM at once the 68000 takes nearly every one; slowed, its handler outlasts a
    sample and requests merge.
  - DMA: 16 words from sound RAM to the DSP's coefficients (H'100700), back to sound RAM, then
    GA writing 8 words of zeros to sound RAM and 4 to the registers, the word after each left
    alone; each ends with EX reading 0 and one level-4 interrupt.
  - MCIEB and MCIPD bit 5: the SCU's vector H'46 on the SH-2, taken once; its handler resets
    MCIPD with MCIRE.
  - The 68000 acknowledged levels 2, 3, 4 and 6 only.
- **Planted bugs** (each in a scratch copy of `ss_scsp_ctl`): SCILV bit 7 serving sources
  6-10 (timer A then interrupts at level 3, over and over) stops the 68000 at its step 4;
  the DMA's direction reversed fails its step 7 (RESULT H'BA07); GA writing the last word
  read instead of zeros fails step 9 (H'BA09); a timer one count early fails `snd_timer`
  at every TxCTL (2 samples for 3, 4 for 6, ...). Each also stops the SH-2 at H'103.
- **`make bios_check`** (US 1.01a): PASS, the frame at V-blank 200 equal to both models'
  (CRC now C2970D31). The BIOS's sound driver now gets its timers and interrupts: its
  68000 reads the registers 14,794 times and writes them 16,282 times (33,695 and 2,511
  before), and still waits in its loop at H'011DA-H'011FE.
- **`make bios_pad`:** the highlight still moves to Italiano ("Messages will be in
  Italian", looked at in the saved frame); the frame's CRC is now 495BAA7A (both models
  agree), as the driver's new timing shifts the menu's animation again, so `BIOS_PAD_CRC`
  was changed from DDF45C54.
- **Still passing:** `make snd_cpu` (both runs, the same cycle counts as step 1), `make
  top_lint` (no errors, 14 warnings, none in `ss_scsp`, `ss_scsp_ctl` or `ss_arb`), `make
  ss_smpc`, `make verilator_all` (12 benches), the board's `make sim_check`. Run again after
  merging the 68000's new exception-frame order (`mot_68000` 1.43): `snd_irq`, `snd_cpu`,
  `top_lint`, `bios_check`, `bios_pad` and the board's `sim_check` pass, with the same CRCs.

### Step 3: the PCM slots and the mixer

- The slot engine, one slot at a time within each 44.1 kHz sample (512 SCSP clocks for 32
  slots): key on and off, the address pointer (OCT, FNS) and the loop modes, 8- and 16-bit
  data with linear interpolation, the envelope (decision 2), TL, the direct mix (DISDL, DIPAN)
  and MVOL; the slot monitor and the sound stack.
- **The reference:** `sw/tools/scsp_ref.py`, our own model from the manual, as for VDP1 and
  VDP2. `make scsp_samples`: test programs of our own (one tone, each loop mode, each envelope
  segment, pan, 32 slots at once), the RTL's output against the model's, sample for sample,
  over a fixed window.

**Result (2026-12-24): passes in simulation.**

- **Where:** `ss_scsp_slot` (the slots and the direct mix; sound RAM's fourth master), in
  `ss_scsp`; the model `sw/tools/scsp_ref.py`. What both compute, and our choices marked
  VERIFY: [`SS_HARDWARE.md`](SS_HARDWARE.md#ss_scsp-the-sound-block).
- **`make scsp_samples`:** the 68000's `sw/snd/snd_pcm.s` (started by `sw/cpu/snd_pcm.S`)
  plays six scenes: one tone and a pitch change; the four loop modes, and an alternating
  loop shorter than one step; each envelope segment, EGHOLD with LPSLNK, key rate scaling;
  DIPAN 00-1F, DISDL 6-0, each TL bit, SDIR, SBCTL, SSCTL; 32 slots at once (8- and 16-bit,
  OCT −2 to 2) with MVOL F, 8, 1, 0; the sound stack with STWINH. The bench logs every
  output sample and every slot register write the engine applied; the model, given that log
  and sound RAM, computes the same samples. Sound RAM at once: 8,774 samples, 0 differ
  (7,607 not silent), the sound stack's 64 words equal; slowed (+SLAT=9, the SH-2's bus
  slowed): 8,824 samples, 0 differ. No sample tick found the engine still busy.
- **Looked at, not only compared:** the tone's sawtooth repeats every 128 samples (256
  samples at twice the speed); DIPAN's left-right difference is 3.0 dB a step (01: −3.0,
  08: −24.1, 0E: −42.4), and 0F and 1F silence their side exactly. The first run showed
  EGHOLD wrong in both model and RTL (D1 began from the attack's hidden level, so the slot
  went silent at once); now D1 starts from 000, as figure 4.8 draws it.
- **Planted bugs** (each in a scratch copy of `ss_scsp_slot`), each caught by the
  comparison: interpolation with the wrong fraction bits (first difference at sample 515);
  the reverse loop turning at LEA (1538); key off ignored (815); the pan's sides swapped
  (915); an 8-bit word's bytes swapped (917); the sound stack's odd words in the other
  generation (62 of 64 stack words equal; the first version of the test left only an even
  slot playing at the end and missed it, so scene 6 now ends with slots 4-7 playing).
- **Still passing:** `make snd_irq`, `make snd_cpu`, `make ss_smpc`, `make top_lint` (no
  errors, 14 warnings, none in `ss_scsp*`), `make verilator_all` (12 benches; `ss_tb`'s
  `top_idle` now asks for silent samples instead of none, since the SCSP gives a sample
  every 44.1 kHz), the board's `make sim_check`; `make bios_check` and `make bios_pad` with
  the same CRCs as step 2 (C2970D31, 495BAA7A). On the merge with `mot_68000` 1.46 (CHANGELOG
  7.35): `verilator_all`, `snd_cpu`, `snd_irq`, `scsp_samples` and `top_lint` again.
- **Open:** sound RAM is in the DDR on the board, where a read takes longer than in these
  benches; 32 slots all moving more than one sample a sample need 64 reads a sample. Step 6
  measures it (the engine counts late ticks, `o_ovr`).

### Step 4: LFO, FM and noise

- The LFO (its four waveforms and noise, pitch and amplitude modulation: tables 4.14-4.17),
  FM through the sound stack (MDL, MDXSL, MDYSL, self-feedback: figures 4.24-4.37), SBCTL /
  SSCTL's noise and zero sources.
- **Check:** `make scsp_samples` with test programs for each.

**Result (2026-12-24): passes in simulation.**

- **Where:** `ss_scsp_slot` and `sw/tools/scsp_ref.py` again. What both compute, and our
  choices marked VERIFY: [`SS_HARDWARE.md`](SS_HARDWARE.md#ss_scsp-the-sound-block). A slot
  with FM takes two more clocks (its two stack words).
- **`make scsp_samples`:** `sw/snd/snd_pcm.s` now plays nine scenes; the new ones are
  6. the LFO (ALFO's four waveforms at ALFOS 7, ALFOS 1-6, PLFO's four at PLFOS 7, PLFOS
  1-6, LFORE, both at once); 7. noise (SSCTL 1 alone and with SBCTL, LFORE, SSCTL 2 with
  SBCTL 1, ALFO and PLFO noise); 8. FM (a modulator with no direct output; its carrier at
  MDL 5-F, the latest generation, the past one and one of each; self-feedback 20 / 00;
  carriers at 1D / 3D and 3C / 3C, the stack words the pipeline has not written yet; a
  carrier in a reverse loop, one in an alternating loop; a carrier of a later slot; an
  8-bit carrier of a noise modulator at MDL C, reading before SA). The sound stack scene is
  now 9, with those FM slots still playing. Sound RAM at once: 15,075 samples, 0 differ
  (13,424 not silent), the stack's 64 words equal; slowed: 15,158 samples, 0 differ. No
  tick found the engine busy.
- **Each part used:** with each one taken out of a copy of the model (ALFO, PLFO, FM, the
  noise, LFORE, the rule for MDXSL 3C-3F, FM's 11-bit clip, FM taken away while moving
  backward) the comparison fails, so the test reaches every one of them.
- **Looked at:** PLFO square at PLFOS 7 shortens the tone's period from 128 to 103 samples
  (128 / 1.25 = 102.4).
- **Planted bugs** (scratch copies of `ss_scsp_slot`), each caught: the 3C-3F words in the
  wrong order (first difference at sample 13711); PLFO without its MSB turned over (10284);
  FM added while moving backward (14114); the noise moving on only for slots that sound
  (9599); LFOF 1C a step of 5 samples instead of 4 (8704).
- **Still passing:** `make top_lint` (no errors, 14 warnings, none in `ss_scsp*`),
  `snd_irq`, `snd_cpu`, `ss_smpc`, `verilator_all`, the board's `make sim_check`; `make
  bios_check` and `make bios_pad` with the same CRCs (C2970D31, 495BAA7A).
- **Open:** FM makes a slot's reads jump, so the read cache helps less; the DDR budget on
  the board (step 6) now counts FM slots too. The LFO's and PLFO's sizes, the noise and
  FM's clip are ours, to be judged by ear on the board.

### Step 5: the DSP

- The data path of figure 5.1 with the field positions in one table (decision 1); MIXS from
  the slots (ISEL, IMXL), EXTS from the CD-audio input, the ring buffer in sound RAM (RBL,
  RBP), EFREG to the mixer (EFSDL, EFPAN). The output is off by default.
- **Check:** `scsp_ref.py`'s DSP on programs of our own, in our encoding, sample for sample;
  each field alone.

**Result (2026-12-24): passes in simulation.**

- **Where:** `ss_scsp_dsp` (new), the slot engine's MIXS and effect mix in `ss_scsp_slot`,
  and `Dsp` in `sw/tools/scsp_ref.py`. What they compute, our instruction layout and the
  choices marked VERIFY: [`SS_HARDWARE.md`](SS_HARDWARE.md#ss_scsp-the-sound-block). The
  DSP is sound RAM's fifth master; three clocks a step and its memory cycles, run while the
  slots work on the next sample. `ss`'s `SCSP_DSP` parameter is 0 (the DSP never runs, EFREG
  stays out of the mix) everywhere but `make scsp_samples`'s bench.
- **`make scsp_samples`:** `sw/snd/snd_pcm.s` adds scene 10: every slot released; slots 0-2
  into MIXS 0 and 1 at IMXL 7, 5 and 3 (two into one stack); EFSDL / EFPAN for EFREG 0-5 and
  EXTS 0-1; then the programs of `sw/tools/scsp_dsp_prog.py` in our layout: a stereo echo
  (the assembler manual's example on the slots, with both memory forms, LDY's two views,
  FRC_REG, NEGB, the four SHFT modes, ADREG from INPUTS and from the shifter, TABLE, EXTS
  and TEMP's ring) at RBL 3 and then 0, three programs of random words (every field and the
  unused bits at random, a memory cycle one step in eight) at RBL 1-3, and the zero program,
  with TEMP, MEMS and EFREG written by the 68000 and read back. The bench drives the CD's
  audio input with random samples about every 1,000 clocks and logs EXTS as taken and every
  DSP read of sound RAM. Sound RAM at once: 17,140 samples, 0 differ (15,350 not silent);
  the DSP's 15,739 reads at the model's addresses, its 5,667 words written equal to sound
  RAM at the end, TEMP / MEMS / EFREG's 176 words equal as the last run began. Slowed:
  17,339 samples, 0 differ, 16,112 reads, 5,782 words. No tick found the engine busy; its
  longest sample 530 clocks at once, 1,011 slowed (of the bench's 1,024: scene 5's 32
  slots).
- **Each field alone:** with each of the 25 fields forced to 0 in a copy of the model, and
  with MDEC_CT, either 16-bit conversion, IMXL, EXTS (in the DSP and in the mix), EFREG's
  mix, RBL, the overflow protection or the 68000's buffer writes taken out, the comparison
  fails, so the test reaches every one of them (ADREB and ADRL by their reads, 5 samples).
- **Planted bugs** (scratch copies), each caught: NEGB ignored (first difference at sample
  15306); TEMP written without MDEC_CT (the DSP's reads of sound RAM differ); the 16-bit
  form's shift at most 10 (the data read differs); ADRS_REG's store mode B a bit off (the
  read addresses differ); EXTS 0 taken from the right channel (sample 15252).
- **Still passing:** `make top_lint` (no errors, 14 warnings, none in `ss_scsp*`),
  `snd_irq`, `snd_cpu`, `ss_smpc`, `verilator_all`, the board's `make sim_check`; `make
  bios_check` and `make bios_pad` with the same CRCs (C2970D31, 495BAA7A).
- **Found on the way:** the slot engine's start pulse came a clock after it cleared MIXS,
  so the first run had the DSP working on zeros (the model's reads showed it at the 26th
  read); and the effect mix cost 4 clocks a source, enough for one late tick in the slowed
  run, now 2 for a source that isn't sent.
- **Open:** the layout and the 16-bit form are ours, so the DSP stays off until a document
  gives Sega's; the board's DDR (step 6) now has the DSP's cycles too, and the slowed bench
  already reaches 1,011 of 1,024 clocks with 32 slots.

### Step 6: the board

- Sound RAM on its own HP port (with a small cache if the slot and DSP reads need it: 32 slot
  reads a sample are 1.4 million a second), the codec through `adau1761_out` at 44.1 kHz (no
  resampling), SW5 volume as on every ZedBoard console.
- **Check:** the build meets timing and fits; test tones of our own sound right; the BIOS's
  menu sounds and start-up sound, by ear (the user).

**Result (2026-12-25): the build meets timing and fits; on the board (2026-12-26) the test tones, the BIOS's menu sounds and its start-up chime play.**

- **Sound RAM:** `ss_smem_axi` (new) on S_AXI_HP2, 512 KB at the Saturn's DDR base + 4 MB,
  behind an 8 KB two-way cache with 32-byte lines; how it works:
  [`SS_HARDWARE.md`](SS_HARDWARE.md#ss_smem_axi-sound-ram-on-the-zedboard). Straight to
  the DDR (17 clocks an access) the busiest sample of `make scsp_samples` took 2,712 clocks
  of its 1,298; direct-mapped, 1,361 (31 misses: the waveforms at H'10000, H'20000 and
  H'30000 shared sets); two-way with the set hashed, 574; with the request registered (for
  timing, below), 662, and no sample late.
- **The clock and the codec:** the SCSP's enable comes exactly 512 times in 1,298 fabric
  clocks, evenly (a counter, `ss_zed_core`'s SCSP_FRAME), so a sample is exactly the
  codec's frame: `adau1761_out` with FRAME_CLKS 1298 and its new AVERAGE = 0 (the frame's
  last sample, not the mean: none to average, and 0.7k LUTs less), its PLL from MCLK =
  fabric / 2; 44.093 kHz (22.574 MHz for 22.5792, -0.016%), nothing dropped or repeated.
  SW5 is the volume, as on the other ZedBoard consoles (`zedboard_volume`); LD5 says the
  codec is set up.
- **`make scsp_samples`** has a third pass as on the board: `ss_smem_axi` against a DDR
  model at the board's latency (`ss_axi_ddr_model`, 14 clocks to the first beat), a sample
  every 1,298 clocks, every read through the cache compared with the bench's copy of sound
  RAM (1,450,356 reads, 0 wrong; the DDR equals sound RAM at the end); all three passes 0
  samples differ. **`make scsp_tone`** (new): `sw/snd/snd_tone.s`, our test tones, the same
  way: a C major scale, A4 left, centre and right, a chord and silence; 147,937 samples, 0
  differ, the eight notes within 0.2% of their pitch (`sw/tools/scsp_tone_check.py`: 261.58
  to 523.18 Hz), left = right. **The board's `make sim SS_TEST=tone`** (new `zed_tone`
  check in `ss_zed_core_tb`, now `ss_qk7_core_tb`): the tone image through HP2 in the whole board core, a tone
  at the codec's input, left = right; `make sim_check` passes with HP2 in the bench.
- **Planted bugs** (each in a scratch copy, `make scsp_samples`'s board pass): the kept
  beat not updated by a write, a write hit not written, the byte lanes swapped, a fill into
  the wrong set, the wrong way read, a tag bit not compared, and the request register not
  released once answered are all caught (wrong reads, samples that differ, or both). Two
  are not: the reset sweep of the tags clearing half (the FPGA and the simulator both start
  with them clear: it matters only after a second reset), and a read miss not waiting for
  the write before it (the DDR model doesn't reorder them). Both are caught since 2026-12-27 by
  the cache's own bench, `ss_smem_axi_tb` (in `make verilator_all`): its memory takes a write only
  as it answers it, and every reset changes the memory behind the cache. It also catches the
  kept beat not updated, a dropped request answered, and a line kept after a failed read.
- **Timing:** met at 57.23 MHz, setup slack +0.183 ns, hold +0.024 ns: 49,457 LUTs (93%),
  19,458 registers, 13,246 of 13,300 slices (99.6%), 135.5 of 140 block RAM tiles, 26 DSP
  slices. Getting there: the first build did not place (9,769 slices wanted, 9,679 free: the
  cache's tags into distributed RAM and AVERAGE = 0 fixed it); then -11.7 ns, an SH-2's
  access through the C-bus and the SCSP's arbiter to the cache's tags in one clock (the
  cache now registers its request); then -4.0 ns in the slot engine's phase step (PLFO,
  multiply, octave shift and the loop's checks in one clock: the increment is now worked
  out in C0 and kept for C1) and -4.1 ns from the SH-2s into that request register (a
  two-clock path, as for `ss_ddr_arb`: added to the XDC's device list).
- **The board (2026-12-26):** `make program SS_TEST=tone`: the user heard the C major
  scale, A4 in the middle, then right, then left, and the chord on the line out, with SW5's
  volume; over the JTAG STAT_M was 1 (the 68000 started). Then `make program
  SS_BIOS=<US 1.01a>`: the BIOS loads its sound driver into sound RAM (the 68000's vectors
  at H'0: stack H'A000, start H'1000), the SMPC's SNDON lets the 68000 run it (two reads of
  sound RAM through the A9, 2 s apart: its stack below H'A000 and a count at H'9800 moved,
  H'8003 to H'8006), and the user heard the menu's sounds with each button press.
- **The start-up sound:** not heard on the first BIOS run (reprogrammed without a
  power-cycle, BUG-100, and the volume low at the start); after a power-cycle, with the
  volume raised at once, the user heard the BIOS's start-up chime.
- **Open:** the DSP on the board (off by default,
  decision 1).

## Decisions marked VERIFY

To be filled in as the steps make them. Known now: the DSP's instruction layout (decision 1);
the envelope's steps, the noise generator, the interpolation's and mixer's rounding
(decision 2). Step 1: the 68000's address decode (A19, A21-A23 not decoded), no fixed wait
states, round-robin between the B-bus and the 68000. Step 2: the DMA's place in the
round-robin, a TIMx write's first period (255 − TIMx counts, then 256), the prescaler's
restart, SCILV bit 7 for sources 7-10, a source winning over its reset, MIDI out always empty
([`SS_HARDWARE.md`](SS_HARDWARE.md#ss_scsp-the-sound-block)).
