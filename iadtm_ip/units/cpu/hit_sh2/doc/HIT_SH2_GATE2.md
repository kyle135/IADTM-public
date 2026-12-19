# hit_sh2 Gate 2: the cache and the on-chip modules

Saturn Gate 2 ([`SS_GATES.md`](../../../consoles/ss/doc/SS_GATES.md#gate-2)) adds the parts
of the SH7604 around the CPU core that Saturn software uses directly:

- the 4 KB cache;
- the division unit (DIVU);
- the free-running timer (FRT);
- the watchdog timer (WDT);
- the two-channel DMA controller (DMAC);
- the rest of the interrupt controller (INTC);
- the bus state controller's registers (BSC);
- stubs for the user break controller (UBC) and the serial interface (SCI).

This note fixes the structure and the order of work, as
[`HIT_SH2_PIPELINE.md`](HIT_SH2_PIPELINE.md) did for Gate 1.

Sources:
- **HM:** the SH7604 Hardware Manual (ADE-602-085C):
  - section 5, the INTC;
  - section 7.11.2, the internal buses;
  - section 8, the cache;
  - section 9, the DMAC;
  - section 10, the DIVU;
  - section 11, the FRT;
  - section 12, the WDT.
- **PM:** the SH-1/SH-2 Programming Manual.

## Structure

The SH7604 has three buses inside (HM 7.11.2):

- the **cache bus**, which joins the CPU and the cache;
- the **internal bus**, which joins the DMAC, the BSC and the way off the chip;
- the **peripheral bus**, for the slow modules.

The cache bus can reach the internal bus, and the internal bus can reach the peripheral
bus, but neither goes the other way. So the DMAC never writes the cache, and it can
reach the DIVU, the FRT and the SCI, but not itself, the BSC or the UBC.

`hit_sh2` follows that split:

```
                       hit_sh2 (the SH7604)
  +---------------------------------------------------------------+
  |  hit_sh2_core ---- cache bus ---- hit_sh2_cache --+           |
  |   (Gate 1 CPU)                    (step 3)        |           |
  |       |                                           v           |
  |       |  on-chip registers               external bus  <----- hit_sh2_dmac
  |       v  (H'FFFFFE00-FFFFFFFF)            arbiter               (step 4)
  |   peripheral bus <-------------------------------------------- (DMAC side)
  |    |      |      |      |      |                  |           |
  |   INTC   DIVU   FRT    WDT    BSC regs   UBC/SCI stubs        |
  |   (1)    (1)    (2)    (2)    (2)        (2)                  |
  +---------------------------------------------------------------+
```

- **`hit_sh2_core`** is the Gate 1 CPU, renamed from `hit_sh2`. It keeps the pipeline
  and the exception sequences. It loses ICR: NMIE and VECMD now come from the INTC.
  It gains two things:
  - **A peripheral port.** The MA stage's on-chip accesses leave the core on a
    req/ready port. Data arrives on its byte lanes, as on the external bus. A module
    can hold ready low: the DIVU does while it divides.
  - **A module interrupt input.** The INTC passes in the winning module request, with
    its level, vector and source.
- **`hit_sh2`** keeps its port list. It decodes the peripheral port to the modules and
  ORs their read data.
- **Address errors** stay in the core: misalignment and HM table 4.6. The modules never
  see a faulting access.

### Interrupt arbitration (HM 5.4, table 5.4)

- **NMI** wins.
- **IRL** is next, if `i_irl` is above SR.I. A module on the same level loses to IRL.
- **Modules.** The INTC picks the highest IPRA/IPRB level among the requesting modules.
  It breaks ties in the table's default order: DIVU, DMAC0, DMAC1, WDT ITI, BSC CMI,
  SCI ERI, RXI, TXI and TEI, then FRT ICI, OCI and OVI. Level 0 masks a module.
- **The vector:**
  - a module's comes from its vector register;
  - IRL's is the auto vector, or the external vector fetch with ICR.VECMD = 1, as at
    Gate 1.

  A module never makes an external vector fetch.
- **The trace.** The core keeps the source it took, and the trace monitor names it in
  the X record with `sh2_ref.py`'s names (`divu`, `frt-ovi`, ...).

## Verification

The trace comparison stays the main check, as it was for Gate 1. `sh2_ref.py` gains each
module's registers and behaviour as the module arrives.

- **Self-checking programs.** Each module has a directed program in `ss/sw/cpu/` that
  checks known answers from the HM and stores a status. These are the gate's
  "self-checking benches": both models could misread the manual the same way, and the
  known answers catch that.
- **Replayed reads.** Some values depend on time: the FRT and WDT counters, the
  DMAC's flags, and a flag set while the program waits. The reference can't know
  those. The RTL trace therefore gets a new record:

  `V <address> <size> <value>`

  The monitor writes one for every read of a *volatile* on-chip register. The
  reference replays those values in order, as it already replays interrupts. It checks
  that the address and size match its own read. It then uses the RTL's value for that
  read, and for nothing else. The rest of the module state stays the reference's own.
- **Module interrupts.**
  - For a module the reference models fully, it computes the request itself: the DIVU's
    OVF and OVFIE, for example. It checks each replayed interrupt from that module
    against it.
  - For a module driven by time (the timers), it accepts the replayed interrupt if the
    level and vector fit, as it does for an unscheduled IRL now.
- **Timing.** `make sh2_timing` keeps checking the manual's pipeline counts:
  - The programs with the cache off still run with one-clock memory.
  - With the cache on, a hit is that same one-clock access.
  - Two things belong to Gate 13 (timing accuracy) and are not checked here: on-chip
    module access times (the HM's extra peripheral-bus cycles) and cache misses.
  - A program whose timing depends on them carries `/* timing: skip */`, and
    `make sh2_timing` leaves it out.

## Steps

### Step 1: the split, the peripheral port, the INTC and the DIVU

**Done (2026-12-13).**
- **Regression:** `make sh2_trace` passes 262 of 262 with `intc.S` and `divu.S`.
  `make sh2_timing` passes 260 of 260, with those two skipped. `make sh2_yaul` and
  `make top_lint` pass, and Verilator `-Wall` is clean on the four `hit_sh2` files.
- **Deliberate bugs**, each in a scratch copy of the RTL:

  | Bug | Caught by |
  | --- | --- |
  | The DIVU never makes an access wait | the trace comparison |
  | The remainder takes the divisor's sign | the trace comparison |
  | A module interrupt ignores SR.I | the reference's replay check |
  | A module wins a tie with IRL | `intc.S`'s own check |
  | IPRA's reserved bits become writable | the trace comparison |

- **The split.**
  - `hit_sh2.sv` becomes `hit_sh2_core.sv` (git mv, so the history stays).
  - A new `hit_sh2.sv` holds the core and the modules.
  - The bench and the monitor follow the new hierarchy (`u_cpu.u_core`).
- **`hit_sh2_intc.sv`** holds these registers, with the writable bits `sh2_ref.py`
  already uses:
  - ICR: NMIL reads the pin; NMIE and VECMD are writable;
  - IPRA and IPRB;
  - VCRA-VCRD;
  - VCRWDT;
  - VCRDMA0 and VCRDMA1, until the DMAC owns them (step 4).

  It also does the arbitration above.
- **`hit_sh2_divu.sv`.**
  - **Registers:** DVSR, DVDNT, DVCR, VCRDIV, DVDNTH and DVDNTL.
  - **Starting:** a write to DVDNT starts a 32 ÷ 32 division. It also writes DVDNTL and
    sign-extends into DVDNTH. A write to DVDNTL starts a 64 ÷ 32 division.
  - **Results:** the division is signed. The quotient truncates toward zero. The
    remainder takes the dividend's sign and goes to DVDNTH, and the quotient goes to
    DVDNTL. DVDNT and DVDNTL are one register.
  - **Overflow:** a zero divisor, or a quotient outside 32 bits signed, sets DVCR.OVF.
    - With OVFIE = 1, it requests OVFI.
    - With OVFIE = 0, DVDNTL takes H'7FFFFFFF or H'80000000 by the quotient's sign.
  - **The interrupt request** is OVF and OVFIE.
  - **Busy time:** one bit per clock, busy for 39 clocks (HM 10.3). A DIVU access while
    it is busy waits for the end (HM 10.4.1).
  - **Not done (Gate 13):** the 6-clock end of an overflow, and the extra clock for a
    read right after a write.
- **`sh2_ref.py`:**
  - the DIVU registers and the division itself;
  - the `divu` request comes from DVCR;
  - replay checks a modelled source's interrupts.
- **Programs:**
  - `intc.S`: every INTC register, its writable bits and its access sizes; a DIVU
    overflow interrupt at each IPRA level against SR.I; a tie between levels.
  - `divu.S`: 32 ÷ 32 and 64 ÷ 32 with every sign combination; a remainder; overflow
    by a zero divisor, by H'80000000 ÷ -1 and by a 64-bit quotient, each with OVFIE 0
    and 1; OVF staying set until written 0; a read during the division, which must
    wait.

### Step 2: FRT, WDT, BSC, SBYCR, UBC and SCI stubs, V records

**Done (2026-12-13).**
- **New modules:** `hit_sh2_frt`, `hit_sh2_wdt`, `hit_sh2_bsc` and `hit_sh2_stubs`
  (SBYCR, the SCI and the UBC).
- **V records.** The monitor writes one for every on-chip read.
  - `sh2_ref.py` models every register that doesn't depend on time.
  - For the registers that do (`VOLATILE`), it replays the RTL's value.
  - `compare` checks the V stream.
- **Regression:** `make sh2_trace` passes 266 of 266 with `frt.S`, `wdt.S`, `bsc.S`
  and `stubs.S`. `make sh2_timing` passes 264 of 264, these four included, since FRT,
  WDT and BSC accesses never wait; `intc.S` and `divu.S` are skipped. `make sh2_yaul`,
  `make top_lint` and Verilator `-Wall` on the unit are clean.
- **Deliberate bugs**, each in a scratch copy of the RTL:

  | Bug | Caught by |
  | --- | --- |
  | FRC's high-byte read doesn't load TEMP | `frt.S`'s own check |
  | CCLRA is ignored | `frt.S`'s own check |
  | ICR captures FRC + 1 | `frt.S`'s own check |
  | The WDT takes any key as WTCNT's | `wdt.S`'s own check |
  | The WDT clears OVF without the read as 1 | `wdt.S`'s own check |
  | The BSC writes without the H'A55A key | the reference's V check |
  | The FRT's OCI and OVI are swapped at the INTC | the reference's replay check |

  The time-dependent registers are replayed, so their behaviour rests on the
  programs' own known-answer checks. The trace comparison catches the rest.

**As built,** differing from the plan below:
- The watchdog's internal reset (RSTE) isn't modelled; RSTE and RSTS are only bits.
- The bench's input capture pin is driven by `+FTI_FALL_AT` and `+FTI_RISE_AT`.
- The stubs have their own program, `stubs.S`.

- **FRT:**
  - FRC counts at φ/8, φ/32 or φ/128, or not at all for the external clock: FTCI isn't
    on a Saturn pin.
  - OCRA and OCRB share an address, picked by TOCR.OCRS. A compare match A can clear
    FRC (CCLRA).
  - Input capture comes on `i_fti`, the edge TCR.IEDG selects. ICR is the 16-bit
    capture register, read high byte first through the TEMP latch (HM 11.3).
  - OVF, OCFA, OCFB and ICF have their TIER enables. A flag clears when software reads
    it as 1, then writes 0.
  - The Saturn uses FRT input capture for MINIT/SINIT (Gate 3).
- **WDT** in interval mode:
  - the WTCSR, WTCNT and RSTCSR write protocol (word writes with H'A5 and H'5A keys);
  - the eight clock divisors;
  - ITI from OVF.

  Watchdog mode's reset is decoded, but only a power-on reset of the core: the Saturn
  doesn't use it.
- **BSC:**
  - BCR1, BCR2, WCR, MCR, RTCSR, RTCNT and RTCOR;
  - writes need H'A55A in the upper 16 bits (HM 7.1.4);
  - RTCNT counts with RTCSR's clock, and compare match sets CMF and requests CMI.

  The registers don't change the external bus: the Saturn's bus timing is the
  system's.
- **SBYCR** is a plain register.
- **UBC and SCI:** registers with their reset values and no function. SCI's TDRE and
  TEND read 1, so a polling program never hangs.
- **V records** for the volatile registers: FRC, ICR, FTCSR, WTCNT, WTCSR, RSTCSR,
  RTCNT and RTCSR.
- **Programs:** `frt.S`, `wdt.S` and `bsc.S`. The bench's `+FTI_AT` raises the input
  capture pin.

### Step 3: the cache

**Done (2026-12-13).**
- **New module:** `hit_sh2_cache`, between the core's bus port and the pins, with CCR
  on the peripheral bus. The SH-1 build (`SH1 = 1`) has no cache: everything passes
  straight through and CCR reads 0.
- **The core's bus port** now carries all 32 address bits, so the cache can decode
  A31-A29. It also flags an instruction fetch (for ID) and TAS.B's read (which
  bypasses the cache). Stores to the purge and array areas stay inside the CPU, so
  they make no S record.
- **New address errors** (HM table 4.6), SH-2 only: a PC-relative access to the
  purge or address array area, and TAS.B to those or the data array area.
- **`sh2_ref.py`** has a `Cache` class: tags, valid bits, LRU, 4 KB of data and CCR,
  with fetches in program order.
- **Programs:**
  - **`cache.S`**: 87 known-answer checks, worked by hand from HM tables 8.3 and 8.4.
    It runs in the cache-through area with VBR on a cache-through vector table. Its
    only cached code is a 16-byte routine, so the RTL's fetch-ahead can't make the
    two models' caches differ.
  - **`cache_random1-50`**: the random programs with init purging and enabling the
    cache first (`sh2_random.py`'s `cache=True`, `run_sh2_trace.py --cache-seeds`).
    They have about 275 line fills each, with random wait states.
- **The bench** checks every line fill: four reads of the line the CPU wants, from
  the longword after the wanted one, so that the wanted one comes last; never a
  write; never cut short. The runner prints the number of fills.
- **Regression:**
  - `make sh2_trace`: 317 of 317, with `cache.S` and the 50 cache seeds.
  - `make sh2_timing`: 264 of 264, with `cache.S` skipped: its misses are Gate 13's.
  - `make sh2_yaul`, `make top_lint`, `sh2_ref_test.py` (77 tests, 5 of them on the
    `Cache` class) and Verilator `-Wall` on the unit (both builds) are clean.
- **Deliberate bugs**, each in a scratch copy of the RTL. Sixteen, all caught:

  | Bug | Caught by |
  | --- | --- |
  | A fill starts with the wanted longword | the bench's fill check |
  | Table 8.3's way 2 row sets LRU bit 0 | `cache.S` (check 19) |
  | A write hit doesn't update the line | `cache.S` (14); the random programs' I stream |
  | TAS.B reads through the cache | `cache.S` (52) |
  | A purge clears every way of the entry | `cache.S` (35) |
  | OD is ignored | `cache.S` (44) |
  | ID and OD are swapped | `cache.S` (44) |
  | Two-way mode fills ways 0 and 1 | `cache.S` (76) |
  | A fill prefers an invalid way | `cache.S` (41) |
  | A cache-through write updates the line | `cache.S` (12) |
  | CP leaves the LRU | `cache.S` (87), added after the trace comparison caught it alone |
  | An address array write takes V from A3 | `cache.S` (70) |
  | The data array's A11 and A10 are swapped | `cache.S` (85) |
  | TAS.B to the cache's areas isn't an error | `cache.S` (83) |
  | The core never flags a fetch | `cache.S` (64) |
  | The array areas' stores reach the bus | the trace comparison (S stream) |

**As built,** differing from the plan below:
- Not tested: a PC-relative access to the purge or address array areas. The PC would
  have to be at the top of the cache-through area.
- The arrays are inferred as RAM with asynchronous reads, which fits LUT RAM. Whether
  block RAM is better is for the fit (step 5).
- VERIFY I-M below are new.

The plan:

`hit_sh2_cache.sv`:

- **Geometry:** 64 entries of four ways. Each entry has a 19-bit tag and a valid bit
  per way, and the six-bit pseudo-LRU of HM table 8.3 and 8.4.
- **Data:** 4 KB in one block RAM (or LUT RAM, whichever the fit prefers).
- **CCR:** W1-W0, CP, TW, OD, ID and CE. CE clears on reset.
- **Reads and fills:**
  - A read of the cache area (A31-A29 = 000) with CE = 1 looks up the tag. A hit
    answers in the clock of the request, so the core sees Gate 1's one-clock memory.
  - A miss reads four longwords with `o_bus_burst`. It starts with the longword after
    the one wanted and wraps, so the wanted one comes last (HM 8.4.1, figure 8.4).
  - The line is replaced as the LRU picks, unless OD or ID forbids it for that kind of
    access.
- **Writes** go through to memory every time. They update the data on a hit only.
- **Other areas:**
  - Cache-through (001) and I/O (111) bypass the cache.
  - The associative purge area (010) clears the matching line.
  - The address array (011) reads and writes a tag, the LRU and the valid bit of the
    way CCR.W picks.
  - The data array (110) is 4 KB of RAM, or the 2 KB of ways 0 and 1 with TW = 1.
- **TAS.B** reads past the cache and writes through it (HM 8.4.4).
- **TW = 1** replaces only ways 2 and 3.
- **CP** clears every valid bit and the LRU.
- **`sh2_ref.py`** models the arrays, the LRU and the areas, with fetches in program
  order. The RTL fetches ahead of the reference's order, so the LRU of a set shared by
  code and data could differ. The programs keep code and the data they test in
  different sets, and the note will say so if replay is ever needed instead.
- **Programs:** `cache.S` covers:
  - fills, hits and LRU order;
  - cache-through;
  - purges, by line and by CP;
  - the address and data arrays, and the 2 KB RAM;
  - OD and ID;
  - TAS.B;
  - stale data after memory changes behind the cache, made through the cache-through
    alias.

  The constrained-random programs also run with the cache on.

### Step 4: the DMAC

**Done (2026-12-13).**
- **New module:** `hit_sh2_dmac`, with its registers on the peripheral bus and the
  transfers on the internal bus. VCRDMA0/1 stay in the INTC, which already gives the
  vectors. The SH-1 build includes it too, as it does the other modules; no SH-1
  program uses it.
- **One engine** moves one transfer unit at a time for either channel: a read, then
  a write; four reads, then up to four writes, for a 16-byte unit. Between units it
  picks the next channel by DMAOR.PR.
- **The internal bus arbiter** in `hit_sh2` shares the pins and the peripheral bus
  between the CPU side (the cache's misses and through-accesses, the core's on-chip
  accesses) and the DMAC:
  - an access in progress, or a line fill with beats still to come, keeps the bus;
  - otherwise the DMAC gets it while it is moving a unit or holding a burst;
  - when a cycle-steal unit ends, a waiting CPU access goes first. If none is waiting the
    DMAC goes on, and a CPU request that comes during its access waits for the end of it
    (until 2026-12-19 such a request took the bus away in the middle).
- **DREQ0/1** are new `hit_sh2` inputs, synchronized by two flops. `ss.sv` ties them
  high (inactive) until Gate 3 decides what drives them on the board.
- **The core** takes the DMA address error as vector 10 at the next instruction
  boundary that is not a delay slot, and wakes from SLEEP for it. It tells the DMAC
  of each NMI edge, which sets NMIF.
- **The trace:**
  - the monitor writes a `D <channel> <address> <size> <value>` record for each
    write the DMAC makes;
  - a DMA address error's X record is tagged `dmaae`.
- **`sh2_ref.py`:**
  - The DMAC's registers.
  - A channel's whole transfer runs as soon as a register write or a DREQ change
    lets it start, with the RTL's choice of channel.
  - DREQ pins come from a schedule (`--dreq-pin`), which the runner builds from the
    bench plusargs.
  - It takes vector 10 where the RTL's `dmaae` record says, and only if its own
    transfer made the error.
  - `compare` checks each channel's D stream in order. The two channels' writes
    interleave differently in the two models, so they are not compared across
    channels.
- **Programs:** `dmac.S`, 90 known-answer checks:
  - the registers;
  - NMIF from a bench NMI;
  - the read-1/write-0 clear of TE, AE and NMIF;
  - round robin from reset and fixed priority, seen in the last write to a shared
    destination;
  - every unit size and address mode, burst and cycle steal;
  - 16-byte units with TCR 8 and 6, and with the destination fixed;
  - DEI on both channels;
  - both kinds of address error, with vector 10;
  - the DIVU as destination and source;
  - a DMA write behind a cached line;
  - DREQ0 by level and DREQ1 by edge, from bench plusargs (`+DREQ<n>_FALL_AT`,
    `_RISE_AT`).
- **Regression:**
  - `make sh2_trace`: 318 of 318, with `dmac.S`.
  - `make sh2_timing`: 264 of 264, with `dmac.S` skipped: its stolen bus cycles
    are Gate 13's.
  - `make sh2_yaul`, `make top_lint`, `sh2_ref_test.py` (84 tests, 7 of them on the
    DMAC) and Verilator `-Wall` on the unit (both builds) are clean.
- **Deliberate bugs**, each in a scratch copy of the RTL. Eighteen, all caught. A
  nineteenth, DRCR0 taken from DRCR1's data lanes, can't change anything: the core
  copies a byte store into all four lanes.

  | Bug | Caught by |
  | --- | --- |
  | Round robin starts with channel 0 | `dmac.S` (check 15) |
  | Fixed priority prefers channel 1 | `dmac.S` (19) |
  | A TE write of 0 clears it without a read of 1 | `dmac.S` (20) |
  | The same for AE | `dmac.S` (73), added after a first run missed it |
  | The same for NMIF | `dmac.S` (4), added after a first run missed it |
  | A 16-byte unit with DM fixed writes four addresses | `dmac.S` (61) |
  | A word source decrements by 1 | the trace comparison: a DMA address error the reference doesn't make |
  | A 16-byte unit always writes four longwords | `dmac.S` never ends: TCR wraps past 0 |
  | A byte at A1-A0 = 1 is taken from the wrong lane | `dmac.S` (30) |
  | A faulting read gives memory's value, not 0 | `dmac.S` (68) |
  | AE doesn't stop the channels | the trace comparison: a second DMA address error |
  | An NMI doesn't set NMIF | `dmac.S` (2) |
  | An edge's request isn't used up by its unit | `dmac.S` (88) |
  | DREQ's level is inverted | `dmac.S` (85), after a pause was added before the check |
  | DEI goes to the other channel's vector | `dmac.S` never ends: it waits for vector 72 |
  | DRCR0 is written from DRCR1's byte enable | `dmac.S` (13) |
  | The core ignores the DMA address error | `dmac.S` never ends: it waits for vector 10 |
  | TCR loses bit 0 on a write | `dmac.S` (9) |

**As built,** differing from the plan below:
- Not built: single address mode (TA = 1), which needs a device with DACK. A
  channel with TA = 1 never transfers. The SCI's requests (DRCR = 1 or 2) never
  come, since the SCI is a stub.
- Not run: Yaul's startup clearing VDP1 memory with the DMAC. The smoke program
  doesn't use the DMAC, and VDP1 memory arrives with Gate 3's bus.
- Not tested: a DE or DME write of 0 in the middle of a transfer (VERIFY P). The
  reference moves a transfer all at once, so only the RTL could see it stop.
- VERIFY N-P below are new.

The plan:

`hit_sh2_dmac.sv`:

- **Registers:** SAR, DAR, TCR, CHCR, VCRDMA and DRCR for each channel, and DMAOR.
- **Transfers:**
  - auto request (the Saturn's use) and DREQ;
  - cycle-steal and burst;
  - dual address;
  - byte, word, longword and 16-byte units;
  - the source and destination address modes.
- **Ending and errors:**
  - TE at the end, with its interrupt;
  - DMAOR's DME, priority mode, AE (address error) and NMIF (an NMI stops DMA).
- **Bus access.** It masters the external bus through an arbiter with the cache. It can
  also reach the peripheral bus (DIVU, FRT, SCI), but never the cache.
- **Checking:**
  - The monitor writes DMA stores as their own trace stream (`D`).
  - The reference performs a channel's whole transfer when it starts.
  - Programs wait for TE (a volatile read, replayed) before they read the destination.
- **Programs:** `dmac.S`, and Yaul's own startup, which clears VDP1 memory with the
  DMAC, run as far as the bench's memory allows.

### Step 5: fit checkpoint 1 and the clocking decision

**Done (2026-12-13).** The clocking decision is `SS_SCOPE.md` D7, confirmed.

- **The fit:** `make sh2_pair_fit` places and routes the master and the slave, each a
  whole `hit_sh2` (`syn/ss_sh2_pair.sv`, separate ports so neither can be merged into
  the other), out of context on the XC7Z020. Vivado 2024.2:

  | | Two `hit_sh2` | One, synthesis only |
  | --- | --- | --- |
  | LUTs | 21,591 (40.6%) | 11,135 |
  | of them LUT RAM | | 976 (the cache) |
  | Flip-flops | 6,514 | 3,253 |
  | DSP48E1 | 8 | 4 |
  | Block RAM | 0 | 0 |
  | Timing | WNS +0.21 ns at 57.27 MHz, two clocks a path | |

  One core by module, after synthesis: the CPU core 7,471 LUTs, the DMAC 1,564, the
  cache 1,425 (976 of them LUT RAM), the DIVU 449, the FRT 92, the INTC 76, the BSC 44,
  the WDT 14, the stubs none (279 flip-flops).
- **The longest path** is one clock of: the MA stage's address, the cache's tag
  lookup and hit, the internal bus arbiter, the read data mux, MAC's operand, the
  33 x 33 multiply and the 64-bit accumulate (34.7 ns, 46 levels). Gate 1's 53.0 MHz
  never saw it: out of context the read data came from an input port, which isn't
  timed. With the cache inside, a single-clock core would make about 28.8 MHz, only
  just over the Saturn's 28.64.
- **The clock** (D7): one fabric clock for the whole Saturn, at least
  twice the SH-2's (57.27 MHz here), with `i_ce` marking the SH-2's clocks. Every
  `hit_sh2` register moves only on `i_ce`, so its paths get two fabric clocks
  (`syn/sh2_fit_mc.xdc`: a multicycle path of 2). The system must hold what it gives
  `hit_sh2` (ready, read data, the vector) until an `i_ce` clock takes it.
- **Checking it:** the bench's `+CE_GAP=<n>` puts 0 to n idle clocks after each
  `i_ce`, with its memory and pins moving only on `i_ce`; `make sh2_trace_ce` runs the
  whole suite so (`--ce-gap 3`), and the traces must not change. It found two bugs,
  each invisible with `i_ce` always high, now fixed:
  - The core saw an NMI edge on any clock, but the DMAC only on `i_ce`, so NMIF
    could be missed (`dmac.S` check 2, one run in three). The core now samples the
    pin on `i_ce`.
  - The FRT's FTI synchronizer ran every clock, but its edge was used only on
    `i_ce`, so an input capture could be missed (`frt.S`, every run). It now runs
    on `i_ce`.
- **Regression:** `make sh2_trace` and `make sh2_trace_ce` 318 of 318 each, `make
  sh2_timing` 264 of 264 (4 skipped), `make sh2_yaul`.

**The board smoke test (2026-12-14).** One `hit_sh2` on the ZedBoard, clocked as D7
says, runs eight of the directed programs:

- **The system** (`syn/ss_sh2_zedboard.sv`, `syn/ss_sh2_board_sys.sv` in `consoles/ss`):
  - an MMCM makes 57.23 MHz from the board's 100 MHz, and `i_ce` is every other clock
    (an SH-2 clock of 28.6 MHz);
  - the programs are `branch`, `exceptions`, `muldiv`, `onchip_access`, `divu`, `wdt`,
    `bsc` and `cache`, in block RAM;
  - each in turn is copied into a cleared RAM, the core is reset and runs it, and the
    program's STATUS word decides pass or fail;
  - the LEDs show the results. All switches off, LDn stays lit while program n has
    passed every run. SW3 runs the program SW2-SW0 selects, again and again, and the
    LEDs latch the first failure's check number.
- **Targets:** `make sh2_board_sim` (one round in Verilator), `make sh2_board_bit`
  (written only if timing is met) and `make sh2_board_program` (JTAG; a power cycle
  erases it).
- **The build:** 11,139 LUTs, 3,643 flip-flops, 64 block RAM tiles, 4 DSPs, WNS
  +0.354 ns (Fmax 58.4 MHz). The XDC gives two clocks only to paths between the
  system's own registers; paths from the `i_ce` register keep one.
- **A D7 bug it found:** the core ANDed `i_ce` into the fetch's bus request (`w_fdo`).
  - That request heads the cache lookup, the bus arbiter and MAC's operand, so those
    paths started at a register that changes every clock, and had one clock, not two.
    The first build missed timing by 11.2 ns.
  - The out-of-context fit missed it: there `i_ce` came from an input port, and paths
    from input ports aren't timed.
  - Now `w_fdo` is the same on both fabric clocks of an SH-2 clock; only the slot's end
    takes `i_ce`. The rule: `i_ce` may enable a register, but must not enter logic at
    the head of a two-clock path.
  - After the fix: `make sh2_trace` and `make sh2_trace_ce` 318 of 318, `make
    sh2_timing` 264 of 264 (4 skipped), `make sh2_yaul` and `make top_lint` pass.
- **On the board:** all eight pass, round after round, after BTNC and straight after a
  fresh configuration. `divu` alone ran for minutes, thousands of runs, without a
  failure.
- **Not explained:** on an earlier build (WNS +0.120 ns), `divu`'s LED was once seen
  dark. It never recurred; a switch left on, or a rare timing failure, are both
  possible.

**Left for later:**
- The 0.21 ns margin is thin. Taking MAC's memory operand from a register (it already
  waits in the mm states) would cut the longest path; the timing model must agree.
- Area: the caches in block RAM would save about 1,000 LUTs a core; the DMAC (1,564)
  is larger than its job needs.

The plan:

- **The fit:** two `hit_sh2`, with caches and modules, out of context on the XC7Z020.
  It is recorded in `SS_SCOPE.md`'s fit budget as checkpoint 1.
- **The clock:** decide how the cores are clocked in the system. The Gate 1 core alone
  makes 53.0 MHz, limited by MAC.

## Decisions marked VERIFY

As in `sh2_ref.py`, these are choices that only the real chip can settle. Both models
make the same choice:

- **D. The DIVU after an overflow.** HM table 10.2 says DVDNTH, and DVDNTL with
  OVFIE = 1, "hold the results of operations until overflow generation is detected",
  which isn't specified. Here they hold the dividend as written:
  - DVDNTH holds the high word, or the sign extension after a DVDNT write;
  - DVDNTL holds the low word.

  With OVFIE = 0, DVDNTL takes the maximum or minimum, as the HM says.
- **E. DVDNT and DVDNTL are one register.** HM 10.2.2 says a DVDNT write sets DVDNTL
  too, and that the 32 ÷ 32 quotient goes to DVDNT. Here a read of either gives the
  last quotient.
- **F. A zero divisor's overflow sign** follows the dividend's sign, so a positive
  dividend gives the maximum.
- **G. SBYCR's reset value.** HM table 14.2 gives H'60, but the bit diagram in HM
  14.2.1 gives H'00, with bit 5 reserved and reading 0. Here it is H'00, with bit 5
  reading 0.
- **H. The refresh counter's clear.** HM 7.2.6 says RTCNT is cleared when it matches
  RTCOR. Here the count that would reach RTCOR sets CMF and gives 0 instead, so
  RTCNT runs from 0 to RTCOR - 1. Similarly, with CCLRA the FRT counts from 0 to
  OCRA: OCFA sets as FRC reaches OCRA, and the next count is 0.
- **I. Two-way mode's replacement.** HM 8.5.4 says only that ways 3 and 2 are used,
  in that order, after a purge. Here LRU bit 0 picks: way 2 when it is 1, else way 3.
  Those are the two ways' rows of table 8.4 with the other ways' bits left out.
- **J. LRU values outside table 8.4.** 32 of the 64 values match no row; the 24 that
  updates can reach from 0 each match exactly one. HM 8.4.5 tells software to write
  only 0. Here an unmatched value replaces way 3.
- **K. What leaves the LRU alone.** HM 8.4.5 updates it on a cache-area read hit,
  write hit and fill. Here a cache-through write, and TAS.B's read, leave it alone.
- **L. Unused bits and addresses.** The address array's unused bits read 0. A read
  of the purge area gives 0 and purges nothing. A28-A12 are ignored in the data
  array area, so it repeats every 4 KB.
- **M. When a fill writes the tag.** HM 8.4.5 writes the tag and valid bit as the
  fill starts. Here they are written with its last longword. Only a reset in the
  middle of a fill tells the two apart, and the HM says to purge after one.
- **N. Round robin after reset.** The manual disagrees with itself. HM 9.3.3 says
  channel 0 has the higher priority after reset. DMAOR's PR description (HM 9.2.7)
  says the first transfer after a reset goes to channel 1, and figure 9.5 starts that
  way. Here channel 1 goes first, as if channel 0 had just run.
- **O. A 16-byte unit's destination.** HM 9.2.4 says SAR moves by 16 whatever SM
  says, and DM's table gives +16 and -16, but not how the four writes of one unit use
  DAR. Here they go to DAR, DAR + 4, DAR + 8 and
  DAR + 12, unless DM is fixed, when all four go to DAR. DAR then moves by 16 for
  an incrementing or decrementing DM.
- **P. Stopping in the middle.** HM 9.3.8 says a DE or DME of 0, NMIF or AE stops
  the transfer, but not where. Here the unit in progress finishes first, so a
  16-byte unit is never cut short.
