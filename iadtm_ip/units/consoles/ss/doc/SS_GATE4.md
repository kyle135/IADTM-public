# Saturn Gate 4: the SCU (interrupts, DMA, timers, DSP)

`FEAT-082`, Gate 4 of [`SS_GATES.md`](SS_GATES.md#gate-4). Gate 3 left the SCU as a
bridge to the A- and B-bus with IMS, IST and VER, and interrupts for the sources that
exist (V-blank in and out, H-blank in, sound, SMPC, pad, sprite draw end). Gate 4
builds the rest of it: every interrupt source and register, the timers, the three DMA
levels and the DSP.

Sources:
- **Sega's SCU User's Manual (ST-97-R5, 3rd edition, 1996-11-01)**, with its appendices, the
  SCU DSP Assembler Instruction Manual (1994-07-08) and the DSP Simulator User's
  Manual (1994-08-25). Read from the HTML copy at infochunk.com
  (`segahtml_en/hard/scu_`). Its figures are images, and several hold only timing.
  It is Sega's copyright: kept on disk for reading, never committed.
- **The BIOS:** the user's dump, to see which SCU features it uses. It is never
  committed.
- **Not allowed, and used:** during steps 1-4 an emulator's SCU source (MAME's
  `saturn_scu.cpp`) was read where the manual is unclear, against the evidence rule of
  [`SS_GATES.md`](SS_GATES.md#what-counts-as-evidence). Nothing was copied, but four
  choices came from it: DSTP/DSTA (decision D), the WRAM-H add value and part of the
  illegal list (G), and indirect mode's table address after DxWUP (H). Each is marked
  **from an emulator** below and is to be settled again from the manual's figures or
  measured on the user's Saturn (step 7). No emulator source is read from here on.

## The steps

Each step ends with its own bench passing, the earlier ones still passing, and the
docs updated.

### Step 1: the interrupt controller and the registers

- **Every source** in the manual's table 2.1, bits 0-13 and the A-bus's external
  interrupts 0-15 (bits 16-31), with their levels and vectors. Timer 0/1, DSP end, the
  DMA ends and DMA illegal get their sources in the steps that build them; this step
  gives them inputs and checks them.
- **IMS** (bit 15 masks all the A-bus interrupts), **IST** (a write of 0 clears a bit,
  1 keeps it: section 1.3), **AIACK** (H'A8: an A-bus interrupt is taken through an
  acknowledge cycle, which clears AIACK until the CPU sets it again).
- **The register reset values and read-backs** of decision K in
  [`SS_GATE3.md`](SS_GATE3.md#decisions-marked-verify): DxAD H'101, DxMD H'7, AREF
  H'10, RSEL 0, PPAF and PDA 0; write-only registers (DxC, the timers, IMS's
  unused bits) read as the manual allows.
- **A log of the BIOS's SCU accesses** from `ss_bios_tb`: which registers, DMA
  levels, timers and DSP ports it touches, so the later steps can be checked against a
  real program as well as their benches.
- **Bench `ss_scu_tb`** (extended): every source at every level, masks, a lower level
  held while a higher one is served, two sources at one level (the lower bit first),
  a source that leaves before the vector fetch, IST writes, AIACK.

**Done (2026-12-17).** `ss_scu_tb` (in `verilator_all`):
- **`ss_scu`'s registers** are now the manual's, field by field, in place of Gate 3's
  `ss_regfile`: the DMA set registers of levels 0-2, the timers, IMS, IST, AIACK, the
  A-bus setting and refresh registers, RSEL and VER, with the reset values above.
  Unused addresses read 0 (Gate 3 read back whatever was written anywhere).
- **IST is 32 bits.** The A-bus request takes its type data into bits 16-31 while
  AIACK is 1 and then clears AIACK; levels 7, 4 and 1, vectors H'50-H'5F; IMS bit 15
  masks all sixteen. In `ss.sv` the CD block's interrupt is external interrupt 0
  (decision C).
- **The bench** checks every register's reset value and 40 random writes with random
  byte enables to each; the directed interrupt checks of Gate 3; the A-bus requests and
  AIACK; and 4,000 random operations against a model of the controller in the bench.
  Three planted bugs (IMS bit 15 ignored, the highest bit served first within a level,
  AIACK not cleared) are each caught.
- **A bench fault found on the way:** a variable declared with an initial value in a
  loop inside an `initial` block is static, so its value is set once. The first run
  wrote all three levels' registers at level 0's offsets, and the random run made the
  same choice every time. They are now assigned, not initialised.
- **What the US BIOS does with the SCU** (`make bios_check BIOS_ARGS=+SCULOG=1`, 168
  million clocks): it writes RSEL = 1 first, then, at 45.6 million clocks, every DMA
  set register (DxMD = 7, the rest 0), H'60 = 0, PPAF = 0, ASR0 = ASR1 = H'1FF01FF0,
  AREF = H'1F, AIACK = 1, T0C = H'3FF, T1S = H'1FF, T1MD = 0. After that only IMS
  (536 writes, the values H'FFFFFE7C, H'FFFFFFFC, H'FFFFFFFE, H'FFFFFFFF) and IST
  (13 writes). It reads no SCU register, starts no DMA and no DSP program, and leaves
  the timers off, as far as the run goes (its per-frame loop).

### Step 2: timers 0 and 1

- Timer 0 counts H-blank-in and clears at V-blank-out; an interrupt when it equals T0C
  (T0C = 0 fires with V-blank-out; past the line count, never).
- Timer 1 loads T1S at H-blank-in and counts down at a quarter of the system clock
  (about 7 MHz, one dot in the 320 modes); 0 is 512. At 0 it interrupts on every line
  (T1MD = 0) or only on timer 0's line (T1MD = 1). TENB turns both on.
- They are DMA start factors too (step 3).
- **Bench `ss_scu_timer_tb`** with the VDP2's real timing (`ss_vdp2`): each interrupt
  on the right line and dot, in the 320 and 352 modes, against a count kept by the
  bench.

**Done (2026-12-17).** `ss_scu_timer_tb` (in `verilator_all`):
- **The timers** in `ss_scu`: timer 0 counts the VDP2's H-blank-ins and clears at its
  V-blank-out; timer 1 loads T1S at an H-blank-in that finds it stopped and counts down
  every fourth system clock. Each event is a one-clock pulse, set into IST bits 3 and 4
  and kept for step 3's start factors. TENB gates the events; the counters always run
  (decision E).
- **The bench** runs `ss_vdp2` and `ss_scu` together, the dot clock every fourth system
  clock. A model in the bench, in its own terms (timer 1 ends 4 x T1S system clocks after
  its load), must agree with the SCU's events on every clock, for T0C 0, 1, 2, 100, 224,
  225, 263, 264 and 1023, T1S 1, 5, 200, H'1AA, H'1C6, 0 (512) and 300 with T1MD 0 and
  1, and TENB 0, in the 320 and 352 modes; then the IST bits and the levels C and B.
  Two frames each; also with the system clock enable on random clocks (`+GAP=1`).
- **Planted bugs**, each caught: timer 1 counting every clock, reloading while it runs,
  timer 0 compared before its increment, T1MD ignored.
- With the VDP2 as it is (V-blank-out at the start of line 0), T0C = n fires at the
  H-blank-in that ends line n-1. The manual places V-blank-out "a little earlier" than
  the first line; that is the VDP2's timing, Gate 5.

### Step 3: DMA in direct mode

- **Levels 0-2:** DxR, DxW, DxC (20 bits for level 0, 12 for 1 and 2; 0 means the
  largest), DxAD, DxEN/DxGO, DxMD; every start factor (V-blank in/out, H-blank in,
  timer 0/1, sound request, sprite draw end, DxGO).
- **The transfer:** longwords through the SCU's buffer, bytes at unaligned ends
  (figure 2.1); the write-address add values (2 to 128 bytes on the B-bus, where a
  longword goes as two 16-bit cycles); read and write address update (DxRUP, DxWUP).
- **The buses:** the SCU masters the C-bus (WRAM-H only: no WRAM-L, `ss_cbus` port 0)
  and the A- and B-bus. A CPU cycle to the A- or B-bus waits while DMA holds them.
  Transfers the SCU cannot make raise DMA illegal and move nothing (decision G).
- **End interrupts** per level.
- **Bench `ss_scu_dma_tb`:** random transfers between WRAM-H, the A-bus and the B-bus
  memories, each checked byte by byte against a reference copy kept by the bench,
  with random memory latency.

**Done (2026-12-17).** `ss_scu_dma_tb` (in `verilator_all`):
- **The engine** in `ss_scu`: one transfer at a time (decision F), stepped on the
  system clock enable like the SH-2s. A start (a factor while DxEN is set, or a DxEN
  write with GO when DxFT is 7) waits per level; the highest waiting level goes next.
  An 8-byte buffer: aligned longword reads, writes of 4 bytes (2 on the B-bus) with
  the partial ones at the ends; the write address adds 4 on WRAM-H, else DxWA's value.
  At the end, the level's interrupt and DxR/DxW updated if DxRUP/DxWUP. Writes to a
  running level's registers are ignored. DSTA shows each level's running and waiting
  bits; DSTP drops everything.
- **The buses:** the engine is `ss_cbus` master 0; its A- and B-bus cycles go through
  `ss_map` like a CPU's. Illegal starts (decision G: an A-bus or unmapped destination,
  source and destination on one bus, a read from the VDP2) raise DMA illegal and move
  nothing.
- **The bench** puts a memory model on the DMA port (random latency, ready held until
  the clock enable, a FIFO at H'581_8000 for a fixed read address) and checks, against
  its own model of the transfer: 400 random transfers (WRAM-H to the B-bus, the A-bus
  to WRAM-H and to the B-bus, the B-bus to WRAM-H, every alignment, DxRA/DxWA, the
  counts' 0), every byte of memory around them and the final DxR/DxW; nine illegal
  starts; priority among three waiting levels; DSTA while running; writes ignored while
  running; DSTP; one 1 MB transfer on level 0.
- **Planted bugs**, each caught: byte lanes reversed, the B-bus add value fixed at 2,
  DxRUP ignored, the levels' order reversed, same-bus transfers allowed, a count of 0
  meaning 0, DSTP ignored.
- **The BIOS** writes only the DMA registers' reset values (DxMD 7, no start), so it
  runs as before.

### Step 4: DMA in indirect mode, and the levels together

- **Indirect mode:** DxW points to a table of (count, write address, read address)
  entries; bit 31 of the read address marks the last one.
- **Several levels at once:** level 2 above 1 above 0; the manual's limits (two at
  once keep their priority; level 2 not started while level 1 runs) are recorded, not
  enforced.
- **A program on the SH-2:** `sw/cpu/scu.S` in an `ss_dual_tb`-style run starts DMA
  from the CPU, takes the end interrupts and checks memory, so the whole path
  (registers, C-bus, B-bus through `ss_b16`, interrupts to the master) is tested.
- **The BIOS run** again, now with DMA.

**Done (2026-12-17).** `ss_scu_dma_tb` (`verilator_all`) and `make scu_dma`:
- **Indirect mode** in `ss_scu` (decision H): the engine reads an entry's three
  longwords, checks it as a direct start, makes the transfer, and goes on to the next
  until the one marked last; one end interrupt; DxW past the table with DxWUP.
- **`ss_scu_dma_tb`** adds 100 indirect starts of 1-5 entries each (every bus pair, the
  FIFO, DxRA and DxWA), one in eight with an illegal entry (the entries before it moved,
  the rest not, no end interrupt), and DxR and DxW checked after. The levels together:
  `dma_prio` (three waiting levels, ending 2, 1, 0) and `dma_dsta`, from step 3.
- **`sw/cpu/scu.S` on the whole top** (`hvl/ss_scu_sys_tb.sv`, with VDP1's VRAM, sound
  RAM and a cartridge as memories): the master starts level 0 by D0GO (WRAM-H to VDP1
  VRAM, D0R and D0W updated), level 1 with both ends unaligned (VDP1 VRAM to WRAM-H,
  every byte and the bytes around checked), level 2 by V-blank-in (the cartridge to sound
  RAM), an indirect table of three entries on level 0 (the third reading what the first
  wrote), and an illegal start; it takes each end interrupt and DMA illegal by the SCU's
  vectors (H'49-H'4C, ICR's VECMD set) and counts them. Passes with the clock enable
  every other clock and memory at once, and with gaps and latency (`+CE_GAP=3 +LAT=7`).
- **Planted bugs**, each caught: DxWUP giving the last entry's end, the last-entry bit
  ignored, entries 16 bytes apart, illegal entries moved, DxWA ignored in entries.
- Not done here: the manual's limits for levels running together are not modelled
  (decision F), and the BIOS run uses no DMA (it writes only the reset values).

### Step 5: the DSP reference model

- **`sw/tools/scu_dsp_ref.py`:** the DSP from chapter 4 and the instruction pages
  (4.5): the ALU (32-bit, AD2 48-bit), the multiplier (32 × 32, low 48 bits to PH:PL),
  the X, Y and D1 buses, MVI with conditions, JMP, BTM/LPS, END/ENDI, the flags, the
  data RAM counters CT0-3 with their increments, DMA D0 ↔ RAM (and DMAH), and the one
  delayed instruction after a jump.
- **`sw/tools/scu_dsp_asm.py`:** an assembler for the manual's syntax, so test programs
  and the manual's samples can be written as text.
- **Checks:** the manual's sample programs give their stated results; directed tests
  per instruction.

**Done (2026-12-17).** `make scu_dsp_ref` (`sw/tools/scu_dsp_ref_test.py`, 505 checks):
- **`scu_dsp_ref.py`**, from the manual alone (3.3, 4.1-4.5, the assembler appendix):
  one instruction a step; inside an instruction every part reads the registers as they
  were before it, and MOV ALU,A, ALL and ALH carry that instruction's ALU result (the
  manual's sample 2b needs both). The ALU and its flags (V kept until PPAF is read), the
  signed multiplier, the X, Y and D1 buses with the CT counters, MVI with its ten
  conditions, JMP and MVI to PC with one delayed instruction, BTM and LPS, END and ENDI
  (the end interrupt), D0 DMA both ways with DMAH, its add values and the B-bus's 16-bit
  halves, and the ports PPAF, PPD, PDA and PDD. A disassembler.
- **`scu_dsp_asm.py`** for the appendix's syntax: labels, `=`/EQU, ORG, ENDS, IF/IFDEF,
  `$`/`%` numbers and expressions with the manual's priorities, several operations to an
  arithmetic instruction (two on one bus refused), DMA's add as a suffix.
- **Checks:** the appendix's sample programs give their stated results (sample 1 copies
  12 words; 2a and 2b give 2 x 3 + 4 x 5 = 26; sample 3 moves a 3 x 4 matrix, checked
  against the arithmetic); 46 instructions built by hand from 4.5's bit layouts equal
  the assembler's words and disassemble back to them, and 7 wrong lines are refused;
  directed checks of every ALU operation with its flags, the buses, the multiplier,
  every condition against every flag setting for MVI and JMP, delay slots, loops, a
  subroutine, LPS counts, END/ENDI, DMA and the ports.
- **Planted bugs**, each caught: no delay slot, an unsigned multiplier, AD2's carry from
  bit 31, MOV ALU,A taking the old A, LPS one pass more, SR logical, V not kept, DMAH
  updating its registers, MVI PC saving the wrong return address, conditions' sense
  ignored, the assembler's Y source one bit off.
- Timing: the model counts one cycle an instruction and makes a DMA whole within its
  instruction (T0 reads 0 after it). How the RTL's DMA overlaps the program, and the
  cycle counts the gate asks for, are settled with the RTL in step 6.

### Step 6: the DSP in RTL

- `ss_scu_dsp`: PPAF (EX, LE, the program address, the flags; reading clears V and E),
  PPD, PDA, PDD; the program and data RAMs; the instruction set; its DMA on the SCU's
  buses; the end interrupt.
- **Bench `ss_scu_dsp_tb`:** directed and random programs run in the RTL and in
  `scu_dsp_ref.py`; the registers and data RAMs after each instruction must match bit
  for bit (as `make sh2_trace` does for the SH-2).

**Done (2026-12-17).** `make scu_dsp_trace` and the DSP step of `make scu_dma`:
- **`hdl/ss_scu_dsp.sv`** built from `scu_dsp_ref.py`, branch for branch: one
  instruction on each `i_ce` clock while EX is set; the state after an instruction is
  worked out from the state before it, so every bus reads the old registers and the ALU
  result reaches MOV ALU,A, ALL and ALH in the same instruction. Each data RAM has one
  address an instruction (its CT), one write port and the CPU's read port at PDA. A D0
  transfer goes out longword by longword (two 16-bit halves to the B-bus) on the SCU's
  C-bus master port, stepping on `i_ce` like the DMA levels; the program waits for it
  (decision I). ENDI pulses IST bit 5. Cycles: one system clock an instruction, as in
  the model; a DMA instruction lasts as long as its bus cycles. How a real DSP's DMA
  overlaps its program is left to the measurement in step 7.
- **`ss_scu`:** the ports at H'80-H'8C; the DSP and the DMA levels share master port 0
  a cycle at a time; IST bit 5 and vector H'45 from the DSP's end. `ss_scu_tb` gains
  `scu_dsp_ports` (the ports through the SCU) in place of H'80-H'8C reading 0.
- **`hvl/ss_scu_dsp_tb.sv` with `sw/tools/run_scu_dsp_trace.py`:** the bench loads each
  program and the data RAMs through PPAF, PPD, PDA and PDD, runs it, makes CPU reads
  of PPAF and PDD at chosen instruction counts, stops it and reads everything back; the
  model does the same through its ports. After every instruction the registers (the
  internal LPS and delayed-jump state too), each data and program RAM word that changed
  and each external write must match. Programs: the manual's samples 1, 2a, 2b and 3;
  directed ones for D0 DMA (every add value, the B-bus halves, DMAH, the count from a
  RAM, loads into program RAM), loops, delayed jumps, subroutines and AD2's 48-bit
  flags; 300 constrained-random programs of up to 1500 instructions. All 307 match with
  `i_ce` every clock and memory answering at once, and with 0-3 idle clocks and 0-7
  wait states.
- **Planted bugs**, 21, each caught: SUB's carry, AD2's V, RL8's carry, an unsigned
  multiplier, ALH from the old A, a CT's increment winning over its write, no delay
  slot, LPS one pass short, BTM to TOP + 1, MVI PC saving the old PC, the B-bus's
  second half address, DMAH not restoring, reads adding the write add value, a count of
  0 as 255, program RAM loads into RAM0, a PPAF read leaving E, a PDD read not counting,
  the count from RAM not counting CT, the D0 port stepping without `i_ce`, MVI's 19-bit
  value not sign-extended, the condition sense from the wrong bit.
- **`sw/cpu/scu.S` step 7** on the whole top (`make scu_dma`, both runs): the master
  loads a program and a constant through the ports; the DSP reads 8 longwords from
  WRAM-H, adds the constant in an LPS loop, writes the result to VDP1 VRAM and to
  WRAM-H and ends with ENDI; vector H'45 is taken once, PPAF shows E then clears it,
  and memory and RAM1 (read through PDD) hold the expected words.

### Step 7: the board

- The ZedBoard build with the whole SCU: timing met, the resources recorded.
- On the board: `sw/cpu/scu.S` (DMA, timers, the DSP) passes, read back with
  `make read`, and the US BIOS runs as far as before.
- On the user's Saturn: a probe of our own (as `cdb_probe` is for the CD block) that
  reads DSTA while transfers run and wait, makes the transfers decisions G and H leave
  open (WRAM-H to WRAM-H, DxWA to WRAM-H, DxWUP in indirect mode) and records what
  happened, so the choices marked **from an emulator** are replaced by measurements.

**Status (2026-12-19): the ZedBoard checks pass; the probe is deferred.** The user's Saturn
does not power on, so the probe cannot run, and the work goes on without it. Decisions D, G
and H stay as they are, marked **from an emulator** and unmeasured, and so do decision I's
gaps in the DSP's manual. If a game or the BIOS disagrees with one, suspect it first. The
probe is ready for any working Saturn.

- **On the board, `scu.S` passes** (`make program read SS_TEST=scu`): STAT_M 1 at step 9,
  end interrupts 2 1 1 1 1, no DDR error, with the cache on and off. The dual test
  passes on the same bitstream, with the cache on and off.
  - The first run failed, check H'134: the test expected words it never wrote to be 0.
    The simulated memory starts at 0; the board's DDR does not, and the loader clears
    only the first 4 KB of WRAM-H. With WRAM-H filled with H'A5 the bytes around the DMA's
    target kept H'A5, so the DMA was right. `scu.S` now clears the five words it checks.
- **The US BIOS 1.01a runs as far as before**: the frame loop of the function at
  H'0604_0068, in its wait (H'0604_02E0) on the V-blank count at H'0602_0240, which goes up
  by 59.8 a second, with no DDR error.
- **The ZedBoard build meets timing** at 57.23 MHz: setup slack +0.369 ns, hold
  +0.056 ns. 26,595 LUTs (50 %), 9,090 registers (9 %), 1.5 block
  RAM tiles, 12 DSP slices; 65 % of the slices are in use. This is the bitstream the
  board results above are from (the first one, at +0.027 ns and 31,703 LUTs, gave the same
  results; its routing ended at -0.708 ns). A build with an older `mot_68000` ended at
  +0.288 ns, its tightest paths inside the slave SH-2 (two clocks) and from the SCU DMA's
  request to `ss_ddr` (one clock).
- **What gave the room** (no cycle count changed in any test):
  - `hit_sh2`: a register read on the peripheral bus waited for the cache's hit, through
    the arbiter's grant, which cannot change its result. The bus's address is now picked
    without it, and the modules decode read data by address alone. A simulation check
    holds the two choices equal whenever the bus is used.
  - `ss_scu_dsp`: Vivado built the four data RAMs from 8,192 registers, as one array
    [4][64]. Each is now an array of its own, and distributed RAM: 5,200 LUTs and 8,300
    registers less after synthesis.
  - The SH-2s' resets: `ss` tells `ss_cbus` one system clock before a reset reaches an
    SH-2, so the bus is taken away before the SH-2's outputs change. The reset then has
    two clocks to the devices. `ss_cbus_tb` (`cbus_off`) resets an SH-2 that holds the bus
    about 300 times a run; three planted bugs were caught.
- **What was wrong** (the first build ended at -2.683 ns and crashed Vivado): an SH-2's
  address through the decode and ready logic into four C-bus registers, and the DSP's
  DMA address (an adder and a compare ahead of the C-bus).
  - `ss_cbus`: `r_done`, `r_lock` and `r_beats` now have two clocks in
    `ss_zedboard.xdc`, as the read data already had (D7).
    A simulation check stops the run if an SH-2 that owns the bus changes its outputs
    during a cycle; a planted bug (the grant outliving the cycle) sets it off.
  - `ss_scu_dsp`: the DMA address, byte enables and write data are registers, loaded
    in the clock that raises the request. The cycle timing is unchanged.
- **In the board's simulation** (`make sim SS_TEST=...`, the DDR modelled): `dual`,
  `scu` and `scu_probe` pass. The probe logs 77 records, and its 12 DSP programs match
  the model. That shows the probe works and what this design does, not what a Saturn does.
- **The probe's VDP2 result is not checked here:** VDP2 has no VRAM until Gate 5, so
  the transfer to it moves nothing and the probe's screen is not seen in simulation.
- **If the probe's last test (a DMA read of VDP2 VRAM) hangs a console,** only the last
  log page is on the screen; the pages cycle only after it. The whole log is still in
  memory at H'060C_0000.

## Decisions marked VERIFY

Choices that only a real Saturn, or a document not yet in hand, can settle. Each step
adds its own.

- **A. IST writes.** Section 1.3 says a write of 0 clears a bit and 1 keeps it;
  section 3.5 says writing IST is prohibited. Here a write ANDs, as in Gate 3 (the
  BIOS clears bits this way).
- **B. Write-only registers read back.** The manual marks DxC, DxAD, DxEN, DxMD, the
  timers, IMS and the A-bus registers write-only, and says a DxC read is not
  guaranteed. Here every writable field reads back what was written (DxGO reads 0),
  as Gate 3's register file did; unused bits and addresses read 0.
- **C. The A-bus interrupt.** The manual says an A-bus request starts an acknowledge
  cycle that fetches 16 bits of type data and clears AIACK, but gives neither the
  cycle's address nor its timing. Here the requester supplies the type data with the
  request (`i_abus_ivec`), it is taken in one clock, and it is taken whatever IMS bit 15
  says (IMS masks the CPU interrupt only, as for the other bits). The CD block's
  interrupt is external interrupt 0: not confirmed. The BIOS sets AIACK and keeps IMS
  bit 15 set, so the interrupt never reaches the CPU either way.
- **D. H'60 and H'7C.** This edition of the manual lists H'60-H'7F as unused, but the
  BIOS writes 0 to H'60. Here H'60 is DSTP (a write with bit 0 set stops the transfer
  and drops every waiting start) and H'7C is DSTA, with DxMV (running) at bits 4, 8
  and 12 and DxWT (waiting) at bits 5, 9 and 13; the DSP's (bits 0-1) and the
  bus-access bits (20-22) read 0. **From an emulator:** this layout; to be measured.
- **E. TENB.** The manual says TENB turns "timer operation" on and off. Here the counters
  always run and TENB only lets their events through, so turning it on mid-frame gives
  events at once on the right lines.
- **F. One DMA engine.** The three levels share one engine; a transfer runs to its end,
  and the highest level waiting starts next (2, then 1, then 0). The manual's limits
  (two levels at once keep their priority, three do not; level 2 not started during
  level 1) suggest the real SCU interleaves levels; that, and the cycle timing, are
  Gate 13's. A start for a level that is already running waits and runs after it.
- **G. Illegal transfers.** From the manual (section 2.1's precautions and figure 2.2):
  no DMA writes to the A-bus, no DMA reads from the VDP2 (the manual says neither "can
  be used"), and of the work RAMs only WRAM-H. Here only WRAM-H, the A-bus and the B-bus
  can be either end (the BIOS, WRAM-L, backup RAM, the SCU's own registers and the rest
  cannot). **From an emulator:** both ends on one bus (WRAM-H to WRAM-H included) is
  illegal, and a write to WRAM-H always adds 4 whatever DxWA says; to be checked
  against figure 2.2 and measured. Each illegal start raises DMA illegal (IST bit 12)
  and moves nothing.
- **H. Indirect mode.** The translated manual describes the table only in a figure that
  is not in the text. Here DxW points to entries of three longwords (the count, the
  write address, the read address with bit 31 marking the last entry), read in order
  from DxW aligned down to a longword. Each entry uses the level's DxRA and DxWA and is
  checked as a direct start is (decision G); an illegal entry raises DMA illegal, drops
  the rest of the table and gives no end interrupt. The end interrupt comes once, after
  the last entry. DxR is never changed. **From an emulator:** with DxWUP, DxW takes the
  address after the last entry; to be checked against the figure and measured. The
  manual forbids indirect mode for reads from the CD block's buffer; that is not
  enforced.
- **I. The DSP where the manual is silent** (`scu_dsp_ref.py`; each to be measured
  with a DSP program on the user's Saturn):
  - BTM jumps after one delayed instruction, as JMP and MVI to PC do (the manual says
    so of jumps and of MVI to PC; BTM's figure is an image).
  - With an ALU NOP, MOV ALU,A, ALL and ALH carry A unchanged; the 32-bit operations
    (AND to SUB, the shifts) keep ACH in the 48-bit result. ADD and SUB set V on a
    32-bit signed overflow (the page says 48 bits, copied from AD2).
  - D1 and MVI writes to PL leave PH (the X-bus's MOV [s],P sign-extends, as the manual
    says); a D1 write wins over an X-bus write to P, and a CT written by D1 over its
    increment. A RAM read by several buses in one instruction gives them one word and
    adds 1 to its CT once.
  - The multiplier is signed.
  - DMA: a count of 0 is 256; a count is the number of words (the appendix's sample 3
    loads three words with a count of 2; the check uses 3); reads add 0 or 1
    longword (bit 15), writes 0-64; a write to the B-bus is two 16-bit halves 2 x add
    bytes apart; a load into program RAM starts at address 0; the transfer is done whole
    within the DMA instruction.
  - In the RTL (step 6) the program waits while its DMA runs: T0 is 1 then, seen only
    by a CPU reading PPAF, and the program goes on when the last cycle is done. A real
    DSP may well run on and leave the wait to `JMP T0` loops; programs written that way
    work either way, but their cycle counts differ.
  - The DSP's DMA and the SCU's DMA levels share one C-bus master port a cycle at a
    time; between cycles the levels go first.
  - PPD, PDA and PDD writes are taken only while the DSP is stopped and no DSP DMA runs.
    A CPU write of EX in the clock an instruction executes wins over END; a PPAF read in
    the clock an instruction sets V or E leaves it set. The four ports ignore the byte
    enables: a byte or word write writes the whole register.

## After the gate: the SH-2s held during a DMA

2027-01-01, found with the US BIOS's start-up animation (Gate 10 step 7), which starts a transfer right after another.

- **Held:** while a transfer runs or waits, `ss_cbus` gives an SH-2 no access to the A- or B-bus (Sega has it "on standby", ST-210 No. 12) and
  no write to the three levels' registers, until the DMA has ended. ST-210 No. 23 forbids such a write ("hang up occurs"), and the BIOS makes
  it all the same, so on a real Saturn it can't come before the end. That the hold covers every transfer, not only one between the A- and
  B-bus, is ours (VERIFY). Everything else goes on: WRAM, the BIOS, the SMPC, reading DSTA, DSTP, the interrupt registers.
- **Faster:** WRAM-H is read by lines of 16 bytes (`ss_ddr`'s line buffer), and two units on the B-bus that make an aligned longword go out as one
  cycle, as an SH-2's longword write does. A longword from WRAM-H to VDP1 takes 11 system clocks, not 44, with the DDR's model of
  `make bios_disc`; Sega gives no figure.
- **Checks:** `ss_cbus_tb` (`cbus_dma`: 60,000 clocks held, no forbidden cycle begun, six seeds), `ss_scu_dma_tb`, and
  [`sw/cpu/listdma.S`](../sw/cpu/listdma.S) on the whole board image (`SS_TEST=listdma` in `make top_sim`): two pairs of transfers as the
  BIOS makes them, compared halfword by halfword. It failed before the change.
