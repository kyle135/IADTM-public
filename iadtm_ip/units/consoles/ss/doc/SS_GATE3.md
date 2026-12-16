# Saturn Gate 3: two CPUs on the bus; the BIOS starts

`FEAT-082`, Gate 3 of [`SS_GATES.md`](SS_GATES.md#gate-3). The master and slave SH-2
share the C-bus, the memories answer, the SMPC starts the slave, and the BIOS runs as
far as its first VDP2 register writes. The board is the ZedBoard (D1, confirmed
2026-12-14) and the SH-2s run on its fabric clock with `i_ce` (D7).

Sources:
- **SH7604 hardware manual (HM):** as for Gates 1-2, in `hit_sh2/doc` (not committed).
- **Sega's SMPC User's Manual (1997):** the register map (its figure 1.3), the
  command table (tables 2.1-2.3) and the command procedure (section 2.2). Read from
  the HTML copy at infochunk.com (`segahtml_en/hard/smpc`).
- **The CD block:** Sega's CD communication interface documents (ST-162 and the CD
  part of the programmer's guide) for the registers and the "no disc" state. MAME's
  `saturn_cdb.cpp` is read only to check our reading, never copied.
- **The BIOS:** the user's dump, for step 5 only. It is never committed.

## The steps

Each step ends with its own bench passing, the earlier ones still passing, and the
docs updated.

### Step 1: the C-bus on the SH-2's clock, and the slave's start

The Gate 0 arbiter gives ready for one fabric clock, which `hit_sh2` misses unless it
falls on an `i_ce` clock. The slave can't start, since the SMPC is a port list.

- **`ss_cbus`:**
  - ready and read data are held for the master until an `i_ce_sys` clock takes them,
    so the devices behind it (the DDR port above all) may answer on any fabric clock;
  - a line fill (`o_bus_burst`, four reads) keeps the bus;
  - the SCU's DMA first, then the master and slave in turn (decision A below).
- **The SMPC, just enough to start the slave:**
  - SF (set by the SH-2, cleared by the SMPC at a command's end);
  - COMREG, and OREG31 (the command code, set as a command starts);
  - SSHON and SSHOFF hold the slave's reset. The other commands are step 2.
- **A bench of the whole top, `ss_dual_tb`:**
  - memories with random latency, and the `i_ce` gaps of `make sh2_trace_ce`;
  - a program in the BIOS slot that both CPUs run, telling them apart by BCR1.MASTER;
  - the master starts the slave with SSHON. The two then pass a count back and forth
    through cache-through WRAM-H, each waking the other with MINIT or SINIT (the other
    CPU's FRT input capture), and each checks every value it gets;
  - one run with the slave's cache on and one with it off;
  - a status word for each CPU, and the bench fails on either.

**Done (2026-12-14).** `make ss_dual`:
- **`ss_cbus`** works as planned. If a master's request drops before the device
  answers (a reset in mid-cycle), its grant is given up; a master held in reset
  (`i_m_off`) loses a line fill's lock, so the bus can't hang on it.
- **`ss_smpc`:** IREG0-6, COMREG, OREG0-31, SR, SF. Every command takes 120
  SMPC clocks (30 us at 4 MHz). SSHON and SSHOFF hold the slave's reset; the other
  commands only set OREG31 and clear SF.
- **MINIT/SINIT** pull the other CPU's FTI low for one SH-2 clock. The pin idles
  high: Gate 0 drove it low with a high pulse, which would set ICF just after reset.
- **A bug found on the way: both SH-2s started from a manual reset.** The SH7604 takes
  a manual reset when its NMI pin is low as reset ends (HM 4.2). The top drove the
  master's pin straight from the SMPC's NMI request (0), and tied the slave's to 0.
  Both pins now idle high; an SMPC NMI request pulls the master's low. `ss_tb`'s
  test BIOS has 0 in vectors 2-3, so its master had been running its vector table as
  code and reached its loop by chance; its check now accepts either instruction of
  the loop.
- **`hvl/ss_dual_tb.sv` with `sw/cpu/dual.S`:**
  - the master starts the slave twice (32 exchanges, then 4), stopping it with
    SSHOFF after each round once it sleeps;
  - four runs: the cache off and on, each with `i_ce_sys` every other clock and memory
    answering at once, and with up to 3 extra idle clocks between `i_ce_sys` and up to
    7 clocks of memory latency;
  - all pass, and the slave makes no request while it is off.
- **Planted bugs, each caught:**
  - `make ss_dual`: the old FTI polarity, SSHON not letting the slave go, the SMPC
    never clearing SF, and ready not held until `i_ce` (the last one with the random
    gaps: MINIT and SINIT writes go missing);
  - `ss_cbus_tb`: no line fill lock, the CPUs' turn reversed, and ready not held
    (each with its own check).
- **`ss_cbus_tb`** now has an `i_ce` that comes on random clocks, line fills, and
  the checks `cbus_ready_ce` and `cbus_burst`; `cbus_priority` follows decision A.
- **Regressions:** `make top_lint` (no new warnings) and `make verilator_all`
  (`ss_tb`, `ss_cbus_tb`, `ss_map_tb`) pass.

Not covered yet: the SCU's DMA as a C-bus master (Gate 4 builds it).

### Step 2: the SMPC's commands

The commands are the manual's tables 2.1-2.3, except INTBACK's peripheral data
(Gate 9). Each command sets OREG31, then clears SF once it has run.
- **Reset and power:**
  - SSHON/SSHOFF (done in step 1), SNDON/SNDOFF (the 68000's reset), CDON/CDOFF;
  - SYSRES: everything except the backup RAM;
  - NMIREQ, RESENAB/RESDISA (the reset button's NMI) and SR's RESB.
- **The clock:**
  - CKCHG352/CKCHG320 switch `o_clk352`, which the board's `i_ce_sys` generator
    follows;
  - they turn the slave off and reset VDP1, VDP2, the SCU and the SCSP, then send the
    master an NMI (decision C).
- **INTBACK's status part:** OREG0-15, the RTC (SETTIME) and SMEM (SETSMEM), and the
  SMPC interrupt to the SCU.
- **Timing:** each command takes the manual's minimum time, counted on `i_ce_smpc`.
- **Checking:** `sw/cpu/smpc.S` on the top: every command's OREG31 and SF, the slave
  stopped and started again, the clock change, and the NMI's PC.

**Done (2026-12-16).** `make verilator_all` (`ss_smpc_tb`) and `make ss_smpc`:
- **`ss_smpc`** runs every command of tables 2.1-2.3 (the table is in its header):
  - **Times**, in i_ce at the SMPC's 4 MHz: 30 us, 40 us (CDON, CDOFF, SETSMEM), 70 us
    (SETTIME), 300 us for INTBACK ("about 300 us", section 2.2), and LONG_CLOCKS (the
    manual's "100 ms + alpha", 400,000) for SYSRES and CKCHG.
  - **SYSRES** resets the master and every device but the CD block for its whole time
    (new output `o_dev_reset` besides `o_sys_reset`), and turns the slave and the 68000
    off as it starts; the master then starts again from its power-on vector.
  - **CKCHG352/320** turn the slave and the 68000 off and reset the SCU, VDP1, VDP2
    and the SCSP for their whole time; at the end `o_clk352` changes and the master
    gets an NMI (decision C). The master is not reset.
  - **INTBACK's status part** (with IREG0 bit 0): OREG0-15 as in section 2.4, SR =
    H'40 with RESB, then the SMPC interrupt for one SMPC clock (the SCU doesn't take it
    until Gate 4). Peripheral data stays Gate 9.
  - **The RTC** counts from the cold-reset time (Friday 1993-12-31 23:59:59) in BCD,
    with the Gregorian leap rule; SETTIME sets it and STE. **SMEM** (SETSMEM) and the
    RTC keep their values over SYSRES.
  - **The reset button:** SR's RESB is the button at each V-blank start; with RESENAB,
    held for 3 V-blank starts it gives one NMI per press (the manual's 3 VINT).
  - **The NMI** to the master lasts one SMPC clock, so the SH-2 (which looks for its
    edge on `i_ce`) can't miss it.
  - The CD block is on after power-on (CDON and CDOFF are the BIOS's).
- **`ss.sv`:** SYSRES and CKCHG reset the SCU, VDP1, VDP2 and the SCSP through
  `o_dev_reset`; the SMPC gets the VDP2's V-blank start (still 0 until step 3); the top
  has the parameters `SMPC_HZ`, `SMPC_LONG_CLOCKS` and `SMPC_AREA` (H'4, North America).
  No board generator follows `o_clk352` yet: that waits for the top's board (step 4).
- **`hvl/ss_smpc_tb.sv`** (the SMPC alone, `verilator_all`): every command's exact time,
  OREG31 and SF; a COMREG write while busy is ignored; the outputs and resets; one NMI of
  one SMPC clock for NMIREQ and CKCHG, none from the rest; INTBACK's OREG0-15 and SR; the
  RTC across every kind of carry (11 cases, against a day-counting reference: leap and
  non-leap Februaries, 2000 and 2100, 30- and 31-day months, years and centuries); SMEM
  over SYSRES; the button. Eleven planted bugs each fail it (a command's time, the
  century leap rule, the day of the week, the NMI's length, the button's count, CKCHG
  leaving the slave on, SNDRES's sense, COMREG while busy, INTBACK without status, SYSRES
  without the device reset, a 31-day April).
- **`sw/cpu/smpc.S` on the top** (`hvl/ss_smpc_sys_tb.sv`, `make ss_smpc`): the master
  runs every command but INTBACK's peripheral data the manual's way (SF, IREGs, COMREG,
  SF, OREG31); SETTIME and INTBACK's time and status bytes; SETSMEM; the slave started
  and stopped twice; NMIREQ, CKCHG352 and CKCHG320 each with the NMI's stacked PC inside
  the master's wait loop, and DOTSEL after each; then SYSRES, with SMEM telling the
  restart from power-on, and SF, OREG31, STE and SMEM checked after it. The bench checks
  the slave never asks for the bus while off, one clock change each way, one SYSRES and 3
  device resets, two power-on vector fetches and 3 NMIs. Two runs (`i_ce_sys` every other
  clock; random gaps and memory latency) pass. Planted at this level, CKCHG without its
  NMI and SYSRES without the master's reset each fail it.
- **Regressions:** `top_lint` (no new warnings), `verilator_all`, `ss_dual`,
  `sh2_board_sim`, `sh2_trace` and `sh2_trace_ce` pass.

Not covered yet: the SMPC interrupt reaching the master (the SCU is Gate 4), the button
on the top (V-blank comes in step 3), INTBACK's peripheral data and the pad ports
(Gate 9).

### Step 3: what the BIOS reads before the VDP2

- **The CD block:**
  - its host registers (HIRQ, HIRQ mask, CR1-CR4) answer as a drive with no disc;
  - the periodic status report, and the commands the BIOS sends at startup (Get
    Status, Get Hardware Info, Initialize): answered, never executed.
- **Register files:** the SCU (a register file now; interrupts and DMA are Gate 4),
  VDP1, VDP2 (with TVSTAT's VBLANK and HBLANK from a counter) and the SCSP. They
  answer reads and keep writes, so the BIOS's checks see its own writes.
- **Checking:** a directed program reads and writes every register the BIOS is known
  to touch early.

### Step 4: the C-bus memories in the DDR

- **The board's memory path:** BIOS, WRAM-L, WRAM-H and backup RAM go to the PS DDR
  through `zedboard_ps7_hp0`, as on the PS1 and TurboDuo:
  - a DDR layout;
  - backup RAM on odd bytes, as `ss_map` gives it;
  - BIOS writes dropped.
- **Measuring the miss latency:** a ZedBoard bitstream like the Gate 2 smoke test
  times reads through HP0 (the first beat, and a four-beat line fill). The number goes
  into the bench's DDR model, and into the risk table.
- **Checking:** `ss_dual_tb` runs again on the DDR model with the measured latency.

### Step 5: the user's BIOS

- **The run:** `make bios_check BIOS=<path>` runs the top in Verilator with the BIOS
  in the DDR model.
- **The pass condition:** the master reaches its first VDP2 register write, and the
  slave is started (SSHON) and fetches its first instruction.
- **The log:** SMPC commands, CD block commands, and the first access to each device
  window.
- **Where it stops,** if it stops first: recorded, and fixed in the step it belongs to.

The dump is read from the user's path and never copied into the tree.

## Decisions marked VERIFY

Choices that only a real Saturn, or a document not yet in hand, can settle:

- **A. C-bus arbitration.**
  - On the real machine the master SH-2 owns the bus by default. The slave asks for it
    with BREQ/BACK, and the SCU holds both off for its DMA.
  - Here: the SCU first, then the two CPUs in turn, a line fill held whole.
  - This changes only timing, which is Gate 13's.
- **B. TAS.B across the two CPUs.** The SH7604 doesn't release the bus between TAS.B's
  read and write, but whether the Saturn's bus arbitration keeps the other CPU out is
  not known. `hit_sh2` has no lock output yet. It is added only if a program shows the
  need.
- **C. The clock change.** The manual gives each part's state after CKCHG ("Master
  SH-2: return from boot ROM clock change routine", "Slave SH-2: OFF", the video
  chips, the SCU and the SCSP at their power-on values) but not how the master
  returns. Here it is an NMI after the change. MAME (read to check, 2026-12-16) also
  ends CKCHG with an NMI to the master and turns the slave and the 68000 off.
- **D. The 320-mode clock.** The SMPC manual gives 26.8741 MHz; `SS_GATES.md` and D7
  use 26.8465 MHz (53.693175 MHz / 2). This affects only the `i_ce_sys` generator's
  ratio.
- **E. RESENAB or RESDISA after power-on.** The RESENAB page says the reset button's
  NMI is enabled at boot, while INTBACK's OREG0 marks "reset disable" as the default.
  Here it is disabled until RESENAB, which is the safer choice for the BIOS's early
  code. MAME also starts with it disabled.
- **F. INTBACK's status bits the manual leaves unclear** (step 2):
  - OREG10's bits 5, 4 and 2 are 1, as the manual's table shows; MAME reports the
    slave's state in bit 4. MSHNMI and SYSRES read 0 (the manual doesn't say what they
    show).
  - SNDRES and CDRES read 1 while the 68000 runs and while the CD is on ("0: OFF 1:
    ON"), as in MAME.
  - SR after the status part is H'40 with RESB, as on the INTBACK page; figure 3.13's
    layout (bit 7 always 1, PDL, NPE) is for peripheral data (Gate 9).
- **G. SYSRES and the slave.** "All functions are reset", so the slave and the 68000
  are off after SYSRES until SSHON and SNDON. MAME leaves them as they were.
- **H. The reset button's 3 VINT.** The manual says the NMI comes after the button is
  held for 3 V-blanks; here, after 3 V-blank starts with the button down. MAME has no
  count (it says it should).
