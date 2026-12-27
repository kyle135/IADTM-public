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

**Done (2026-12-16).** `make verilator_all` (`ss_cdblock_tb`) and `make ss_devregs`:
- **`ss_regfile`** (new): a device's register area as memory with byte enables. It
  keeps what is written and answers on the clock after the request. It has no reset,
  so it can be block RAM. Each device overlays the registers that have behaviour.
- **`ss_cdblock`** answers as a drive with no disc, in RTL, until mips32_1 and the
  firmware replace it at Gate 10 (decision L):
  - **Registers:** HIRQ (a write ANDs), HMASK, CR1-CR4, and DTR (reads H'FFFF).
  - **After reset:** "CDBLOCK" in CR1-CR4; HIRQ and HMASK H'FFFF.
  - **Commands:** a CR1 write marks a command pending; a CR4 write starts it and
    clears CMOK. The response comes `CMD_CLOCKS` later with CMOK and the command's
    flags; a CR4 read ends the pending state. Answered: 00, 01, 02, 03, 04, 06, 48, 75,
    E0 and E1. Any other command gets REJECT.
  - **Status report:** while nothing is pending, every `PERIOD` (16.7 ms) CR1 =
    H'27FF (NODISC with PERI), CR2-CR4 = H'FFFF, and SCDQ is set.
  - SMPC CDOFF holds the block in reset. Its timing runs on the SMPC's clock enable.
- **`ss_vdp2`:**
  - **Register file:** H'000-H'11F, mirrored every 512 bytes.
  - **TVMD, EXTEN, VRSIZE:** also kept in flops.
  - **TVSTAT:** VBLANK (also 1 while DISP is 0), HBLANK, ODD 1, PAL 0.
  - **HCNT and VCNT:** latched by an EXTEN read unless EXLTEN is set. HCNT holds 2 x
    the dot, the manual's form for the normal modes.
  - **Timing:** counted on `i_ce_dot`: 427 dots a line in the 320 modes and 455 in the
    352 modes (decision I), 263 lines, 224 or 240 of them shown (VRESO).
  - **Outputs:** `o_vblank_in`, `o_vblank_out` and `o_hblank_in` (one-clock pulses to
    the SCU and the SMPC), plus `o_vblank` and `o_hres352`.
  - VRAM, colour RAM and the picture are still Gate 5.
- **`ss_vdp1`:**
  - **Register file:** H'00-H'17, so the write-only registers read back as written.
  - **EDSR:** CEF and BEF.
  - **MODR:** version 1, with FBCR's and TVMR's bits.
  - **Drawing:** a PTMR draw (PTM 01 at once, 10 at each frame change) takes no time
    until Gate 6. It sets CEF and pulses `o_draw_end`.
  - **Frame change:** at each V-blank start BEF takes CEF and CEF clears (decision J).
- **`ss_scu`:**
  - **Register file:** H'00-H'FF.
  - **IMS:** H'BFFF after reset.
  - **IST:** reads 0 until Gate 4.
  - **VER:** reads 4 (decision K).
  - The DMA and timer registers keep no reset value of their own until Gate 4.
- **`ss_scsp`:**
  - **Register file:** H'000-H'FFF, the whole register area, mirrored every 4 KB.
  - **The sound 68000:** set to `HALT_INPUT(0)`, and its /HALT is a plain wire, not a
    `tri1`: Vivado builds a `tri1` net as a constant 0 (`mot_68000` 1.36, CHANGELOG
    4.42).
- **`ss.sv`:**
  - New parameters `CD_PERIOD` and `CD_CMD_CLOCKS`.
  - The CD block runs on `i_ce_smpc`.
  - The SMPC's reset button now sees real V-blank starts.
- **`hvl/ss_cdblock_tb.sv`** checks the CD block alone (`verilator_all`):
  - the reset values;
  - HIRQ's AND, HMASK on either half, and `o_irq`;
  - each command's exact time, CMOK clearing at the CR4 write, and each response
    (written out from the libyaul and Yabause reading, not taken from the DUT);
  - Init's AND (H'FFE5);
  - no report while a command is pending;
  - the report's contents and period;
  - CDOFF.
- **`sw/cpu/devregs.S` on the top** (`hvl/ss_devregs_tb.sv`, `make ss_devregs`): the
  master runs these checks.
  - **CD block:** the reset values.
  - **SCU:** IMS's reset value and readback, IST, VER, and a DMA and a timer register,
    also through the mirror.
  - **SCSP:** the BIOS's H'0200 to H'400, a slot word beside an untouched one, a DSP
    longword, and the mirror.
  - **VDP1:** the write-only registers read back, MODR, and a PTMR draw setting CEF.
  - **VDP2:** TVMD, VRSIZE, TVSTAT's fixed bits, BGON, and the mirror.
  - **A frame change:** VDP1's BEF.
  - **HCNT/VCNT:** latched just after H-blank starts (HCNT 640-852), latched again
    later with new values, and not latched with EXLTEN set.
  - **CD block, command 01:** CMOK clears, then sets with its response. After that,
    the next status report.

  The bench runs on to the second V-blank end. It checks one-clock pulses, 427-dot
  lines, a 263-line frame, and one draw end. Two runs (`i_ce_sys` every other clock;
  random gaps and memory latency) pass.
- **Planted bugs:** 16 bugs, each caught.
  - **The CD block alone** (8):
    - a HIRQ write that ORs;
    - no pending state from CR1;
    - CMOK left set at CR4;
    - a command one clock short;
    - Init without its AND;
    - a wrong session-info response;
    - CDOFF ignored;
    - a period one clock long.
  - **The top** (8):
    - the latch ignoring EXLTEN;
    - HCNT not doubled;
    - a 428-dot line;
    - no BEF at the frame change;
    - IMS's reset value;
    - the register file ignoring byte enables;
    - MODR's fields swapped;
    - a wrong hardware-info response.

  The first versions of the benches missed two of these: CMOK left set (the bench
  had cleared CMOK itself) and HCNT not doubled (the old check was too loose). Both
  checks were tightened.
- **Regressions:** `top_lint` (no new warnings), `verilator_all`, `ss_smpc`,
  `ss_dual` and `sh2_board_sim` pass.
- **Fit:** the SCSP's 4 KB register file is one block RAM tile. The others are small
  enough to be LUT RAM, which still has to be confirmed against the VDP2's tile budget
  (checkpoint after Gate 6).

Not covered yet:
- a disc (Gate 10);
- the SCU's interrupts, DMA and timers (Gate 4);
- the interlaced and PAL timings, and the 352 modes' count of 455 dots, which is
  derived and not measured (decision I);
- the BIOS itself (step 5).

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

**In progress (2026-12-16).** Done in simulation; the measurement waits for the board.
- **`hdl/ss_ddr.sv`** connects ss's C-bus memory port to an AXI3 master of 64 bits
  (the ZedBoard's HP0).
  - **The layout:** BIOS at H'0200_0000 (512 KB), WRAM-L at H'0210_0000, WRAM-H at
    H'0220_0000 (1 MB each), backup RAM at H'0230_0000 (64 KB, odd bytes).
  - **Byte order:** each byte keeps its Saturn address, so a dump loads into the DDR
    as it is.
  - BIOS writes are dropped; any other region reads 0.
  - **One transaction at a time:**
    - a write is one beat with strobes;
    - a read is one beat;
    - a cache line fill (new output `o_cmem_burst` on ss) is one 16-byte burst. Its
      other three reads answer from a line buffer on the next clock.
  - **Errors:** a bad response or a timeout sets `o_err` and ends the cycle with 0.
- **`hvl/ss_axi_ddr_model.sv`:** an AXI DDR model with set latencies (RLAT, RGAP,
  WLAT, JITTER). It checks the protocol the PS port needs. Its latencies count clocks
  the way the probe does, so a board number goes into the model as it is.
- **`hvl/ss_ddr_tb.sv`** (`verilator_all`): 20,000 random cycles, line fills
  included, at fixed and at random latency, against a byte-level reference.
  - It checks the DDR's layout byte for byte at the end, BIOS writes, the burst for
    each fill, the AXI protocol and the timeout.
  - **Planted bugs:** 8, each caught: the write's lane swap, the strobe order, the
    read's half, BIOS writes, the line buffer kept over a write, the fill's word, the
    backup mask and the timeout. The first version missed the backup mask, so the
    bench now drives the high offset bits.
- **`ss_dual` on the DDR** (`+DDR=1`, two more runs in `make ss_dual`): the caches
  off and on, at `SS_DDR_RLAT`/`RGAP`/`WLAT` (placeholders 16/1/8 then; the board's
  14/1/8 since, below) with 0-4 clocks of jitter. Both pass with no AXI error.
  - With the caches off, the run takes 107,534 clocks against 23,454 with memory
    answering at once: 4.6 times as long.
  - With the caches on, 27,555 against 15,756.
- **The board directory** `iadtm_fpga/xilinx/zedboard_xc7z020/ss/` ([its
  README](../../../../../iadtm_fpga/xilinx/qmtech_xc7k325t/ss/doc/SS_ZEDBOARD.md); moved to the XC7K325T on 2026-12-27) held
  the ZedBoard build:
  - `hdl/ss_zed_core.sv`: ss, ss_ddr and the clock enables from phase accumulators
    on the one 57.23 MHz clock (D7). `i_ce_sys` comes every other clock in the 352
    mode and at 26.8465 MHz otherwise, never on two clocks in a row; the dot clock is
    every fourth; the SCSP, 68000 and SMPC enables run at 22.5792, 11.2896 and 4 MHz.
  - `hdl/ss_zedboard_top.sv`: the MMCM, the PS7 and the core. Its LEDs show a DDR
    error, the reset released, the master past the reset vector, the slave running
    and the 352 mode. `make read` (xsdb) prints the PCs, `i_ce_sys`'s rate and the
    dual test's result words in the DDR.
  - `syn/ss_zedboard.xdc`: two-clock paths only inside each SH-2, as D7 allows.
  - `make program` writes the dual test (`sw/cpu/dual.S`) into the DDR as the BIOS,
    or the user's BIOS with `SS_BIOS=<path>` (never stored in the repository).
  - `hvl/ss_zed_core_tb.sv` (`make sim_check`): the dual test from the modelled DDR
    on the board's own clock enables, in both clock modes and with DDR jitter. It
    checks each enable's count against its exact rate (within 2) and that `i_ce_sys`
    never comes twice in a row. Planted bugs caught: the dot clock every other
    `i_ce_sys`, the SCSP rate off by 0.1 %, and `i_ce_sys` without the guard.
- **The SH-2s' inputs change only on `i_ce_sys` clocks (D7 amended).** The first
  board builds missed timing: -15.264 ns with the two-clock constraint dropped
  (XDC has no `foreach`), then -8.624 ns with it, on a path from the SMPC's
  command register through SYSRES into the slave's MAC. A value held until an
  `i_ce` clock is captured correctly, but its path has one clock when it changes
  on the clock before. So `ss_cbus` passes its answer to the masters on an `i_ce`
  clock (`r_m_ready`, `r_m_rdat`; new check `cbus_ce_only`), and `ss` registers the
  SH-2s' resets, NMI, FTI, IRL and vector answer on `i_ce_sys`. The board's XDC
  gives those registers' paths into the SH-2s two clocks. Each C-bus cycle takes
  one system clock more: the board's dual test went from 21,400 to 22,492 clocks.
- **Out of the SH-2s, and the MAC.** `ss_cbus`'s `o_req` now comes from its own
  registers only (it had ANDed in the master's request, so a master reset mid-cycle
  dropped it at once; now a clock later). With the grant registered, a device acts
  on an SH-2's address, data and enables two clocks after they change, so those
  paths, and `ss_cbus`'s `r_rdat`, are two-clock too. `hit_sh2` now accumulates a
  MAC one SH-2 clock after its second operand's MA, from registers; the multiplier's
  busy count already holds back every reader, so programs and cycle counts are
  unchanged (`sh2_trace`, `sh2_trace_ce`, `sh2_timing`, `sh2_yaul` pass; a
  simulation-only check compares the write with the trace). The flow gained
  `XILINX_IMPL_EXPLORE=1` (harder directives and a post-route `phys_opt_design`).
- **Timing met** (2026-12-16): setup +0.052 ns, hold +0.032 ns at 57.23 MHz; 22,503
  LUTs, 7,883 registers, 2 block RAM tiles. The margin is thin; the worst path is
  the slave's fetch address into `ss_cbus`'s line-fill count (one clock).
- **The latency probe** measures HP0 on the board at the fabric clock (57.23 MHz).
  It is in the board directory too:
  - `hdl/ss_hp0_probe.sv` writes 256 places spread over 4 MB, reads them back one
    beat at a time, then as 16-byte bursts, checking the data. It records the minimum,
    maximum and mean of each latency: read, burst first beat, beat gap, write
    response, and the address handshakes.
  - `hdl/ss_hp0_zedboard.sv` is its board top (the PS7 and the LEDs); results come
    out through the PS GPIO's EMIO pins.
  - `hvl/ss_hp0_probe_tb.sv` (`make probe_sim`, also in `sim_check`) checks that it
    measures the model's latencies exactly, stays in range with jitter, and catches
    a corrupted byte.
  - `make probe_bit` builds it: WNS +3.742 ns, hold +0.191 ns.
  - `make probe_program` loads it (ps7_init first); `make probe_read` prints the
    latencies (`sw/ss_hp0_probe.tcl`).
- **Regressions:** `top_lint` (no new warnings), `verilator_all`, `ss_dual` (six
  runs), `ss_devregs`, `ss_smpc` and `sh2_board_sim` pass.

On the board (2026-12-16):
- **The probe** (20 runs of 256 transactions, no errors): a read takes 13-27 fabric
  clocks to its first beat, 14.15 on average (247 ns); a burst's beats come on
  consecutive clocks; a write's response always 8 clocks (140 ns). `SS_DDR_RLAT`/
  `RGAP`/`WLAT` are now 14/1/8 in both Makefiles (RGAP 1 is the model's fastest).
- **`ss_dual` at them:** all six runs pass; on the DDR, 110,600 clocks with the
  caches off and 28,958 with them on. The board's `sim_check` passes (22,044 clocks),
  and so does a run at the worst read seen, `SS_DDR_RLAT=27` with jitter (26,040).
- **The dual test on the ZedBoard** passes with the caches on and off: SDONE 2, both
  status words right, no DDR error, `i_ce_sys` at 26.85 MHz.

Step 4 is done.

### Step 5: the user's BIOS

- **The run:** `make bios_check BIOS=<path>` runs the top in Verilator with the BIOS
  in the DDR model.
- **The pass condition:** the master reaches its first VDP2 register write, and the
  slave is started (SSHON) and fetches its first instruction. (Changed in the run,
  below: with no disc the BIOS starts no slave.)
- **The log:** SMPC commands, CD block commands, and the first access to each device
  window.
- **Where it stops,** if it stops first: recorded, and fixed in the step it belongs to.

The dump is read from the user's path and never copied into the tree.

**Done (2026-12-16), with the US BIOS 1.01a.** `make bios_check BIOS=<path>`
(`hvl/ss_bios_tb.sv`) runs the top with the C-bus memories in the DDR model at the
board's latency (14/1/8) and the clock enables at the ZedBoard's rates. Sound RAM and
VDP1's VRAM and framebuffers are in the same DDR model through `ss_ddr_arb`, as on the
board (they were modelled in the bench until 2026-12-16; see below). It logs each SMPC and CD block
command and the first access to each window; on a timeout it prints the last 32 C-bus
cycles, and `+DUMP=<file>` writes WRAM-H out for disassembly (kept outside the tree).

What the BIOS does, in fabric clocks (57.23 MHz):
- RESDISA, then clears WRAM (uncached from the DDR: about 15 M clocks), then waits
  half a second in a delay loop (30 M clocks, the same time as on the console).
- Two INTBACKs, reads VDP2, then polls the CD block for "CDBLOCK" (decision M).
- **Found:** the CD block's status report had replaced the signature 16.7 ms after
  reset, so the BIOS never saw it. Fixed: the signature stays until the host's first
  CR4 read (`ss_cdblock`, check `cdb_sig` in `ss_cdblock_tb`; the old reset fails it).
- CD command 01, VDP1 VRAM and registers, **the first VDP2 register write (bios_vdp2
  passes, 45.6 M clocks)**, RESENAB, a read of A-bus CS1, SNDOFF, the SCSP registers.
- **Found:** the BIOS writes H'A000 to sound RAM and reads it back until it matches;
  sound RAM read 0. Fixed: `ss_b16` (new) passes B-bus cycles onto the 16-bit memory
  port behind `ss_scsp` (sound RAM) and `ss_vdp1` (VRAM and the framebuffer window,
  buffer 0 until Gate 6), one memory cycle per half; `hvl/ss_b16_tb.sv`
  (`verilator_all`) checks 3,000 random cycles against a byte reference at random
  latency, and catches each of three planted bugs (the halves' order, their enables,
  an early ready). On the board those ports answered 0 at first; since 2026-12-16
  both memories are in the PS DDR with the C-bus's (below).
- SNDON, then the BIOS's main code in WRAM-H (H'0602_xxxx), VDP2 VRAM writes, IMS =
  H'FFFF_FE7C (V-blank in and out, SMPC and pad unmasked).
- **Found:** at about 90 M clocks the BIOS waits, in a loop at H'0602_831C, for a
  counter that its V-blank interrupt handler advances; the SCU raised no interrupts
  (Gate 4). Pulled forward (decision N): `ss_scu` sets IST and raises IRL for the
  sources that exist and answers the master's vector fetch. `hvl/ss_scu_tb.sv`
  (`verilator_all`) checks the reset values, IST while masked, a masked request
  firing once unmasked, the priority order with each vector, the answer held until
  the fetch ends, IST's AND write, and that the A-bus line raises nothing; it catches
  each of three planted bugs (two levels swapped, the answer not held, a request not
  ended by its fetch). `devregs.S`'s IST check now allows the live sources' bits.
- With the interrupts the BIOS goes on: CD commands 00, 75, 06, 01 and 67 (our CD
  block rejects 67), VDP2 VRAM and colour RAM, backup RAM, then its menu loop: once a
  frame a CD status (00) and an INTBACK.
- **The slave:** with no disc the BIOS never starts it. Over 5.2 s of its time it
  sends only RESDISA, INTBACK, RESENAB, SNDOFF and SNDON, and its SMPC calls in WRAM-H
  load no SSHON; the console starts the slave when a game boots. **The pass condition
  is changed (2026-12-16):** the master's first VDP2 register write (`bios_vdp2`),
  then 30 V-blank-in interrupts taken and 30 INTBACKs (`bios_menu`: the menu loop
  running), with no DDR error. `bios_slave` is still reported and is required with
  `+SLAVE=1`, for when a disc can boot (Gate 8).
- **Passes:** `make bios_check BIOS=<US 1.01a>` in 112,046,775 clocks (1.96 s of the
  console's time, about 9 minutes of simulation): VDP2 at 45.6 M clocks, then 30
  frames; 27,972 AXI reads and 1,560,569 writes, no error.

**Sound RAM and VDP1 memory in the DDR (2026-12-16, after step 5).** On the board the
sound RAM and VDP1 ports answered 0, so the BIOS would have stopped at its sound RAM
test. Both memories are now in the PS DDR with the C-bus's: sound RAM at BASE + 4 MB
(512 KB), VDP1's VRAM and framebuffers at BASE + 5 MB (1 MB, as `ss_vdp1`'s
`o_mem_adr`). `ss_ddr` gains the two regions (`SND_BASE`, `VDP1_BASE`), and the new
`hdl/ss_ddr_arb.sv` shares `ss_ddr` among the C-bus, sound RAM and VDP1 ports, one
cycle at a time, round robin, a 16-bit cycle on its half of the longword. A lone C-bus
cycle goes through on its first clock, so the CPUs' DDR timing is unchanged (the
board's `sim_check` runs in the same 22,044 / 22,032 / 22,918 clocks).
- This is the interim layout: all on HP0, through one transaction at a time.
  `SS_GATES.md`'s plan (VDP1 on HP1 with a texture cache, sound RAM on HP2 with a small
  cache) stands for when VDP1 draws (Gate 6) and the SCSP plays (Gate 7).
- `hvl/ss_ddr_arb_tb.sv` (`verilator_all`): three requesters at once (C-bus reads,
  writes and line fills to WRAM; sound and VDP1 16-bit cycles, some back to back as
  `ss_b16` makes them) through `ss_ddr` into the DDR model with jitter. Checks: every
  read against a byte reference, the model's bytes at each memory's base, a ready only
  to the one port it serves, at most two other grants while a port waits, and a lone
  C-bus request reaching `ss_ddr` on its first clock. It catches each of four planted
  bugs (the halves' lanes swapped, a ready to the wrong port, a fixed priority that
  starves VDP1, a grant a clock late). A fifth, the C-bus always first after itself,
  passes and is harmless: the C-bus always leaves a clock between its cycles.
- `ss_bios_tb` now uses the same path (`ss_ddr_arb`, the memories in the DDR model)
  and checks `bios_snd`: sound RAM cycles reached the DDR and its bytes are not all 0.
  **Passes** in 114,919,703 clocks (the sound RAM test takes 2.7 M clocks instead of
  1.6 M at the DDR's latency): 176,253 sound RAM and 38 VDP1 cycles, 152,076 AXI reads
  and 1,612,142 writes, no error. The default `+TIMEOUT` is now 200 M clocks.
- **Found in the board build:** step 5's SCU acted on the master's vector fetch
  (`o_iack`, `o_iack_lvl`) in its first clock, but the board's XDC gives an SH-2's
  outputs two clocks to a device (D7), and its comment had said the SCU must not.
  Simulation cannot show this. Fixed: `ss.sv` registers `o_iack` and `o_iack_lvl` on
  `i_ce_sys`, like the SH-2s' other handshake signals, before the SCU sees them; the
  answer comes a system clock later. The XDC's device cells now include `u_arb`,
  which acts on the C-bus port as `ss_ddr` does.

### Step 6: the CD block measured on the user's Saturn

The no-disc CD block (step 3, decisions L and M) was written from an SDK's register map
and an emulator's source. Sega's CD communication interface specification (ST-38-R1)
describes the C library, not the registers. So the registers are measured on the
user's Saturn by our own program, and those readings become `ss_cdblock`'s answers and
`ss_cdblock_tb`'s expectations. Outside material (the SDK, emulators, the Yabause wiki)
only says which addresses to look at; no value is taken from it.

- **The program:** `sw/cdb_probe` (`cdb_probe.c`, `cdb_screen.c`, `crt0.S`, our own 5x7
  font from `mk_font.py`). `make cdb_probe` builds `obj_cdb_probe/cdb_probe.bin` with
  the `sh-elf` toolchain, linked at H'0600_4000; `make cdb_probe_screen` checks the
  screen code on the host and writes sample pages as PGM images.
- **Loading it:** any loader that copies a binary to H'0600_4000 in WRAM-H and jumps
  there, from the BIOS's state, keeping the Saturn's own CD drive (a USB data-link
  cartridge, for example). A drive emulator changes the drive side and is not used.
- **What it does,** master SH-2 only, interrupts masked, each result logged and shown:

  | Step | Tags | Measures |
  | --- | --- | --- |
  | 0 | `000` | The clock: TVSTAT (V0); FRT ticks per frame over 16 frames (V1 low, V2 high, and TICKS) |
  | A | `A00`, `A01` | The block as the loader left it: HIRQ, HMASK, CR1-CR3 without a CR4 read, then all six |
  | B | `B00`-`B0F` | SMPC CDOFF, 100 ms, CDON; then HIRQ, HMASK, CR1-CR3 (no CR4 read) every 100 us for 2 s, one record per change, TICKS from CDON. Shows when "CDBLOCK" appears and whether a status report replaces it before CR4 is read (decision M) |
  | C | `C00`-`C0F` | One CR4 read, then all six for 1 s, one record per change: the report after it and the report period |
  | D | `Dn0`-`Dn2` | Commands: n = 0 get status without clearing CMOK first, 1 get status, 2 hardware info, 3 TOC, 4 end transfer, 5 session info (session 0), 6 authentication status, 7 code H'0F (not in our list). `Dn0`: HIRQ before, after writing 0 to CMOK, just after the CR4 write, at the end; the CR1 sent; H'FFFF if no CMOK came within 200 ms; TICKS from CR1 to CMOK. `Dn1`: the response (HIRQ, HMASK, CR1-CR4). `Dn2`: the same 50 ms later |
  | E | `E00`, `E01` | HIRQ before, after writing H'FFFF, after writing H'0000; HMASK before, after writing H'0000, after H'FFFF (then restored). `E01`: all six 50 ms later |
  | F | `F00`, `F01` | The page's other words: H'00, H'04, H'10, H'14, H'28, H'2C; then H'30-H'3C, HIRQ's address + H'1000, and H'0008 in CS2's H'80000 page. The screen is redrawn before each read, so a read that hangs shows where |

- **The screen:** VDP2 NBG0 as a 320 x 224, 8-bit bitmap. A title line (version, step,
  record count in hex, page), then 23 records a page: tag, V0-V5 (`----` if not read)
  and TICKS, all in hex. One FRT tick is 8 SH-2 clocks (0.298 us at 26.8465 MHz; step 0
  gives the real rate). When every step is done the pages change every five seconds.
  The log is also in WRAM-H at H'060C_0000 (`cdb_log.h`), for a RAM dump.
- **The runs:** (1) lid closed, no disc; (2) lid open; (3) the run (1) again, to see
  what varies. For each: a photo of every page, or the RAM dump. If the screen stays
  dark, the dump alone will do.
- **Then:** the readings go into `SS_HARDWARE.md` with how they were measured (the
  evidence rule in `SS_GATES.md`), `ss_cdblock`'s answers and
  timing (`PERIOD`, `CMD_CLOCKS`, the HIRQ bits and the status values) follow them,
  `ss_cdblock_tb` checks them, and decisions L and M are rewritten from the
  measurements.
- **Not measured here:** CD block register behaviour that Sega documents only for its
  library (data transfer, filters, partitions) waits for Gate 10, with a disc.

**Status.** Program written (2026-12-17); `make cdb_probe_screen` passes. Not yet built
with `sh-elf` or run on the Saturn.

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
- **D. The 320-mode clock.** The SMPC manual gives 26.8741 MHz; `SS_SCOPE.md` and D7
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
- **I. The VDP2's line length.** A line here is 427 dots in the 320 modes and 455 in
  the 352 modes, and a frame is 263 lines (NTSC, not interlaced). The VDP2 manual's
  timing charts were not in hand; these counts are derived from the dot clocks and
  the 15.7 kHz line rate. HCNT holds 2 x the dot (HCT0 unused), the manual's form for
  the normal modes.
- **J. VDP1 before Gate 6.** A draw takes no time: CEF sets as it starts. The frame
  changes at every V-blank start, with BEF taking CEF. The real VDP1 changes frames
  as FBCR's FCM and FCT say, and that waits for Gate 6. (Replaced in
  [Gate 6 step 2](SS_GATE6.md#step-2-registers-frames-and-memory).)
- **K. SCU registers before Gate 4.** VER reads 4; the value was not found in the
  documents at hand. IMS is H'BFFF after reset. The DMA registers' reset values
  (D0AD H'101, D0MD 7 and so on) and the write-only registers' reads are left to
  Gate 4: until then they read what was written, or 0.
- **L. The no-disc CD block.** The responses and HIRQ flags come from libyaul's
  register map and Yabause's `cs2.c` (both read to check, 2026-12-16), not from a Sega
  document. Step 6 replaces them with measurements from the user's Saturn. The command time is `CD_CMD_CLOCKS` (50 us at the SMPC's 4 MHz), chosen
  here, and DTR reads H'FFFF with no data. A TOC request answers H'CC words, but no
  TOC data follows.
- **M. The CD block's signature stays until it is read.** After reset CR1-CR4 hold
  "CDBLOCK", and no status report replaces it until the host's first CR4 read. The
  US BIOS (1.01a) waits half a second after reset (3,600,000 turns of a delay loop),
  then polls CR1-CR4 up to 200,000 times for the signature, and only then sends its
  first command: with a report every 16.7 ms from reset it never sees it (Gate 3
  step 5's first run). Yabause's `cs2.c` reports from reset (its only guard is a
  pending command), so this reading comes from the BIOS, not from an emulator or a
  Sega document.
- **N. The SCU's interrupts, pulled forward from Gate 4.** The BIOS waits for a
  V-blank interrupt before it starts the slave, so the SCU's interrupt controller
  comes in step 5 for the sources that exist: V-blank in and out, H-blank in, the
  sound request, the SMPC, the pad and VDP1's draw end. The levels (F, E, D, 9, 8,
  8, 2) and vectors (H'40 + the IST bit) are the SCU manual's table. How a request
  ends is chosen here: a source's edge sets its IST bit and leaves a request; the
  master's vector fetch ends the request it answers, and IST keeps the bit until the
  CPU writes 0 to it. A request made while masked fires once IMS lets it through.
  The timers, the DSP, DMA and the A-bus's external interrupts stay off until Gate 4
  (the CD block's line is high from reset, with HIRQ and HMASK both H'FFFF).

