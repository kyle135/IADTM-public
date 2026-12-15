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
  returns. Here it is an NMI after the change.
- **D. The 320-mode clock.** The SMPC manual gives 26.8741 MHz; `SS_GATES.md` and D7
  use 26.8465 MHz (53.693175 MHz / 2). This affects only the `i_ce_sys` generator's
  ratio.
- **E. RESENAB or RESDISA after power-on.** The RESENAB page says the reset button's
  NMI is enabled at boot, while INTBACK's OREG0 marks "reset disable" as the default.
  Here it is disabled until RESENAB, which is the safer choice for the BIOS's early
  code.
