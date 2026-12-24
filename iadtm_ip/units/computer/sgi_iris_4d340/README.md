# SGI IRIS 4D/340 (PowerSeries, IP7)

**Status:** Planning; Gate 0 mostly done, Gates 1 and 2 under way. No RTL or bench exists yet; the work is tracked as
[`FEAT-045`](../../../../ISSUES.md).

The goal is to run the SGI 4D/340's own boot PROM, then IRIX 3.3-4.0.5, on a
four-core MIPS complex on the QMTECH EP4CGX150
([GX150 README](../../../../iadtm_fpga/altera/cyclone_iv/qmtech_ep4cgx150/README.md)).
The real machine has four 33 MHz R3000/R3010 processors on IP7 CPU boards, MC2 memory
boards and an IO3 I/O board on the SGI sync bus and VME.

## Reference Material

| What | Where | Notes |
| --- | --- | --- |
| CPU PROM | `IP15_4D420/` at [vdheijden-messerli.net/sgistuff/nekochan/prom](https://www.vdheijden-messerli.net/sgistuff/nekochan/prom/) | Owners report that IP5, IP7, IP9 and IP15 boards use the same CPU PROM. v4.x boots from CD-ROM; v3.x does not. Rev -008 or later is reported to be needed for 8 CPUs. Not stored in this repository. |
| IO PROM | Not located | Must match the CPU PROM's version. An IO3B dump (`Version 4.0.1 PROM IP5 OPT Aug 28, 1992`) is mentioned in [irixnet thread 318](https://forums.irixnet.org/thread-318.html). |
| Manuals | [bitsavers.org/pdf/sgi/iris4d](https://bitsavers.org/pdf/sgi/iris4d/) | Bitsavers' `bits/SGI/iris/` holds only 68k IRIS 1000-3000 software, not 4D PROMs. |
| Nearest emulator | MAME [`src/mame/sgi/ip4.cpp`](https://github.com/mamedev/mame/blob/master/src/mame/sgi/ip4.cpp) | Professional IRIS 4D/50 and 4D/70 (IP4), an R3000 VME machine that boots IRIX 3.x. No emulator runs an IP7. This repository models the IP4 too: [`sgi_iris_4d70`](../sgi_iris_4d70/README.md) (`FEAT-088`) reaches its `>>` prompt, and its `ip4sim.py` uses this unit's `tools/ip7sim.py` as the CPU, so changes to `ip7sim.py` affect both. |
| Operating system | Not in this repository | IRIX 3.3-4.0.5 for IP7; media must be sourced separately. |

## Gaps

### CPU

The PROM and IRIX expect a big-endian R3000 with an R3010 FPU.

| Need | `mips32_1x4` today | `mips32_1`'s [R3000A mode](../../cpu/mips32_1/README.md#67-r3000a-mode) today |
| --- | --- | --- |
| Big-endian | `BIG_ENDIAN` parameter | `BIG_ENDIAN` parameter |
| R3000 exception model (KU/IE stack, `RFE`) | MIPS32 Release 1 (EXL/ERL, `ERET`) | Yes |
| 64-entry R3000 TLB, Context | 16 MIPS32 EntryLo0/1 pairs | Yes, with `TLB_ENABLE = 1` (off on the PS1, which uses the fixed map) |
| Caches, isolate and swap (Status.IsC/SwC), CM and PE | No | Yes, with `R3K_CACHES = 1` and `r3000_caches` with `ISOLATE_UNCACHED = 0` (64 KB I, 32 KB D; no snooping) |
| Bus errors (IBE, DBE) | No | Yes |
| R3000 PRId | `0x0049_0101` | `R3000A_PRID` parameter (default `0x0000_0230`) |
| R3010 FPU, double precision | Single precision `coprocessor_1` | Single and double precision with `FPU_ENABLE = 1` (off on the PS1) |
| Four cores | Yes, with IPIs and run control | `mips32_1x4` wraps the default build only |

The R3000A mode (`FEAT-051`, built for the PS1) is a start on the R3000 path; how far to
take it (four cores, and caches that snoop) is the first design decision. The other
candidate, the vendored `aor3000` core, was removed on 2026-12-08 when the PS1 moved to
`mips32_1`; it is in git history up to commit `04bad81a`.

### System board

- IP7 control registers, the sync bus (multiprocessor interrupts and locks) and the
  MC2 memory layout the PROM probes.
- IO3: the SCN2681 DUARTs (the PROM console is DUART 0 at `0x1FA0_0000`, mapped to the
  board's CH340), then two SCSI channels (WD33C93 expected) with a disk image on
  microSD, Ethernet and VME for IRIX. See [doc/prom_analysis.md](doc/prom_analysis.md).

## Plan

These gates run in order, from the source material to IRIX running multiuser on all
four cores. Each gate has a goal, exit criteria that a bench or a board run can check,
and the gates it depends on. As with the [PS1 gates](../../consoles/ps1/README.md#gates),
don't skip ahead: a PROM that seems to boot on hardware that is only roughly right
fails again at a later gate.

Where a gate says a part is "expected", the part has not been confirmed for the IO3 or
IP7 yet; Gate 1 confirms it or names the real part.

| Gate | Name | Milestone | Depends on |
| --- | --- | --- | --- |
| 0 | Source material | PROMs and IRIX media in hand, identified | - |
| 1 | PROM analysis | Hardware map of everything the PROM touches | 0 |
| 2 | Reference model | A software model prints the PROM banner | 1 |
| 3 | Core and fit decision | CPU core chosen, logic budget on the GX150 | 1 |
| 4 | Big-endian | The core runs big-endian MIPS-I code | 3 |
| 5 | R3000 CP0 and TLB | Exceptions, `RFE` and the TLB match the model | 2, 4 |
| 6 | R3000 caches | Cache isolate, swap and sizing work as the PROM expects | 5 |
| 7 | R3010 FPU | Single and double precision match the model | 5 |
| 8 | Bus errors and memory | Probing, MC2 layout and memory tests pass | 5 |
| 9 | System top level | `sgi_iris_4d340` lints with every block | 8 |
| 10 | PROM console | PROM banner on the IO3 serial port, in simulation | 6, 9 |
| 11 | Timers, interrupts, NVRAM | `>>` prompt, `printenv`, `hinv`, in simulation | 10 |
| 12 | Multiprocessor | Every core passes the PROM's start-up, IPIs and locks work | 11 |
| 13 | GX150 board | `>>` prompt on the board's UART | 7, 12 |
| 14 | SCSI | PROM lists and reads a disk and CD-ROM image on microSD | 13 |
| 15 | Standalone boot | `sash` and `fx` run from the disk image | 14 |
| 16 | IRIX install | Miniroot loads; IRIX installed onto the disk image | 15 |
| 17 | IRIX single processor | Multiuser on the serial console with one CPU | 16 |
| 18 | IRIX SMP | Multiuser with four CPUs, under stress | 17 |
| 19 | Ethernet | IRIX on the network | 17 |
| 20 | Graphics (optional) | A graphics console | 18 |
| 21 | Sign-off | Regression entries and long-run stability | 18, 19 |

### Gate 0 - Source material

Goal: have the firmware and software this work runs, and know exactly what it is.

- [x] Download the CPU PROM (`IP15_4D420/`); record each file, size, SHA-256 and
      version string in [`doc/sources.md`](doc/sources.md) (rev -008, Version 4.0, 1991).
- [ ] Find an IO board PROM whose version matches the CPU PROM (IO3B
      `Version 4.0.1 PROM IP5 OPT`, or an IO2/IO3 PROM of the same version). **Now
      the blocker:** the command monitor, the System Maintenance Menu and `>>` are in
      this image; the CPU PROM loads it into memory after its diagnostics. The only
      known dump is a members-only attachment on the irixnet forum
      ([sources](doc/sources.md#io-board-prom)); a 4.0.1 (-010) CPU PROM would match it.
- [x] Convert each image to a flat big-endian binary if needed, and confirm how the
      EPROM chips interleave: the `.bin` is already the CPU's flat view, and matches
      the real board's `dump` in `ip15-capture.txt` word for word.
- [ ] Obtain IRIX 4.0.x for IP7 (or 3.3.x if only a v3 PROM matches); record what each
      volume is.
- [x] The images stay outside the repository; benches and board builds take their paths
      as parameters (`disprom.py` and `ip7sim.py` take the PROM path as an argument).

Depends on: nothing.

### Gate 1 - PROM analysis

Goal: know every piece of hardware the PROM touches, in the order it touches it.

- [x] A disassembly of the CPU PROM at `0xBFC0_0000` as big-endian MIPS-I
      (`tools/disprom.py`, Capstone; a Ghidra project is still useful for the rest).
- [ ] [`doc/prom_analysis.md`](doc/prom_analysis.md#hardware-map) lists every I/O address
      the PROM reads or writes, with the register's purpose, the value the PROM expects
      back, and the code that uses it. Done for everything the power-on diagnostics
      touch; SCSI, NVRAM and the IO PROM fetch are still to decode.
- [x] The reset path is written down: power-on self tests, how the PROM finds its CPU
      number, how one CPU is chosen to boot the others, and what the others wait on
      ([multiprocessor start-up](doc/prom_analysis.md#multiprocessor-start-up)).
- [ ] Identify every peripheral: serial (SCN2681 DUARTs, confirmed), timers (8254, confirmed),
      NVRAM and real-time clock, SCSI (WD33C93 expected), Ethernet, VME bridge, sync bus
      and front-panel LEDs or status display.
- [x] Record how the PROM sizes memory and the caches, and which exceptions (bus error,
      cache parity) it expects during probing: reads of absent addresses must not trap
      ([probing](doc/prom_analysis.md#probing-absent-hardware)); the cache rules are in
      [what the model had to get right](doc/prom_analysis.md#what-the-model-had-to-get-right).
- [ ] Record the PROM console's selection rule (graphics or serial, NVRAM `console`),
      and what it does when no graphics board answers. Known: CPU 0 prints on DUART 0;
      with no graphics board the PROM times out on it and keeps the serial console.
- [ ] Map the NVRAM layout: environment variables, checksum and defaults.

Depends on: Gate 0.

### Gate 2 - Reference model

Goal: a software model of the 4D/340 that runs the PROM, to give the RTL an
instruction-by-instruction reference. No emulator runs an IP7.

- [x] A big-endian R3000/R3010 interpreter (C or Python, under `sw/` or `tools/`)
      with the R3000 CP0, TLB and cache isolation; MAME's `ip4` driver is a cross-check.
      `tools/ip7sim.py` (Python, about 400,000 instructions a second; the R3010 rounds
      to nearest only).
- [ ] Models of the Gate 1 devices, to the level the PROM uses them. Done: LEDs,
      DUART 0 and 2, 8254 timers and their interrupts, the SBC, mode registers, I/O
      map RAM, tagged R3000 caches; every power-on diagnostic passes and the PROM
      reaches `Loading Monitor` ([progress](doc/prom_analysis.md#how-far-the-prom-runs-in-the-model)).
      Still missing: SCSI, NVRAM and clock, and the IO PROM fetch.
- [ ] The model prints the PROM banner and reaches `>>`; `hinv` lists one CPU, then four.
      Banner and diagnostics done; `>>` needs the IO board PROM.
- [ ] The model writes an instruction, register-write and store trace in the format the
      RTL benches compare against (as the PS1's `ps1_mips_ref.py` does).

Depends on: Gate 1.

### Gate 3 - Core and fit decision

Goal: choose the CPU core and confirm the system fits the EP4CGX150.

- [ ] Scope the R3000 work in `mips32_1` beyond its R3000A mode (TLB, R3010,
      big-endian, four cores), against restoring `aor3000` from git history: work for
      Gates 4-7, coherence, and the existing benches each keeps.
- [ ] Estimate logic elements and M9K blocks for four cores with R3010 FPUs, the IO3
      devices and the sync bus against the GX150's 149,760 LEs (today's image uses
      113,892).
- [ ] Decide where the PROM lives: on-chip M9K, or copied from the Pmod SF3 NOR into
      SDRAM by a loader and then write-protected.
- [ ] Record the decision and its reasons here.

Depends on: Gate 1.

### Gate 4 - Big-endian

Goal: the chosen core runs big-endian code.

- [ ] A build parameter selects big-endian byte lanes for loads, stores,
      LWL/LWR/SWL/SWR and instruction fetch; Config.BE (if kept) reads 1.
- [ ] The CPU benches pass in both byte orders; a `-EB` build of the existing
      CPU test programs passes.
- [ ] Bus and peripheral byte lanes are defined for big-endian (the SDRAM and APB
      paths, and the order of the PROM's EPROM lanes).

Depends on: Gate 3.

### Gate 5 - R3000 CP0 and TLB

Goal: the core's system coprocessor is an R3000's.

- [ ] Status with the KUc/IEc, KUp/IEp, KUo/IEo stack, BEV, CU, IsC, SwC, PE, CM, TS;
      exceptions push the stack and `RFE` pops it.
- [ ] Cause, EPC, BadVAddr and Context as on the R3000; the R3000 exception vectors
      (UTLB miss at `0x8000_0000`, general at `0x8000_0080`, and the BEV ones).
- [ ] A 64-entry TLB with R3000 EntryHi/EntryLo (PID, N, D, V, G), Index and Random
      (8-63), `TLBR`, `TLBWI`, `TLBWR`, `TLBP`.
- [ ] PRId reads an R3000's value (the one the PROM checks; Gate 1).
- [ ] MIPS32-only instructions the R3000 lacks raise Reserved Instruction in this mode,
      or the mode is shown not to need them.
- [ ] Every exception, TLB and interrupt program's trace matches the Gate 2 model.

Depends on: Gates 2 and 4.

### Gate 6 - R3000 caches

Goal: cache control works as the PROM and IRIX use it.

- [ ] Status.IsC isolates the data cache: loads and stores reach only the cache, and
      the PROM's invalidate and parity loops work.
- [ ] Status.SwC swaps the instruction and data caches so the instruction cache can be
      written and invalidated.
- [ ] The PROM's cache-size probe reports a size that IRIX accepts (the real IP7 caches
      are larger than the 4 KB `icache_4kb`/`dcache_4kb`; record what IRIX needs).
- [ ] Cache parity reports no errors.

Depends on: Gate 5.

### Gate 7 - R3010 FPU

Goal: an FPU that IRIX and its programs can use.

- [ ] Single and double precision add, subtract, multiply, divide, abs, negate, move,
      the conversions and compares; 32 single or 16 double registers (MIPS-I even/odd
      pairs).
- [ ] FCSR rounding modes, sticky flags, enables and the unimplemented-operation trap
      IRIX emulates in software; the R3010's implementation and revision register.
- [ ] Results match a reference (SoftFloat or the Gate 2 model) on directed and
      random vectors.
- [ ] Fits the Gate 3 budget, with timing met by a multi-cycle unit as `coprocessor_1` does.

Depends on: Gate 5.

### Gate 8 - Bus errors and memory

Goal: memory looks like MC2 boards to the PROM.

- [ ] An access to an unmapped address raises a bus error (IBE/DBE) at the right
      instruction, so the PROM's board and memory probes see what is missing.
- [ ] The MC2 configuration and status registers the PROM reads; memory sized to the
      board's 96 MB as a layout the PROM and IRIX accept.
- [ ] Parity or ECC status registers report no errors; the PROM's memory tests pass.

Depends on: Gate 5.

### Gate 9 - System top level

Goal: one top level with every block.

- [ ] `hdl/sgi_iris_4d340.sv` instantiates the CPU complex, PROM, memory, the IP7
      control registers, the sync bus and each IO3 device at the Gate 1 addresses, with
      stubs where a device is not built yet.
- [ ] `verilator --lint-only` is clean; `NO_HDL.md` and `NO_HVL.md` are replaced by
      `hdl/` and `hvl/`; the `Makefile` gains `verilator_all`.
- [ ] Undecoded addresses raise bus errors (Gate 8).

Depends on: Gate 8.

### Gate 10 - PROM console

Goal: the PROM's banner in simulation.

- [ ] The IO3 serial controller (SCN2681 DUART 0 at `0x1FA0_0000`) runs the registers
      and modes the PROM uses, including channel A local loopback, with its transmit
      decoded by the bench.
- [ ] First milestone: the banner needs only PROM fetch, `0x1F00_0000` (CPU number 0,
      board type IP7), the LEDs at `0x1F20_0001`, the DUART and the write-buffer flush
      read at `0x1C00_0000`; no RAM, TLB or cache
      ([reset path](doc/prom_analysis.md#reset-path-to-the-banner)).
- [ ] The PROM runs from reset through its self tests to its banner, one CPU, with its
      trace matching the Gate 2 model.

Depends on: Gates 6 and 9.

### Gate 11 - Timers, interrupts and NVRAM

Goal: an interactive PROM monitor in simulation.

- [ ] The interval timers, the IP7/IO3 interrupt routing to the CPU's six lines, and
      the real-time clock.
- [ ] NVRAM with a valid checksum; `printenv` and `setenv` round-trip.
- [ ] The bench types commands into the serial port: `>>` appears, `hinv` lists the
      hardware, `help` works.

Depends on: Gate 10.

### Gate 12 - Multiprocessor

Goal: all four CPUs as the PROM and IRIX expect them.

- [ ] Each CPU reads its own number where the PROM looks; the boot CPU is chosen and
      the others wait as on the real machine.
- [ ] The sync bus: inter-processor interrupts, the hardware locks or semaphores and
      any broadcast the PROM and IRIX use (LL/SC does not exist on the R3000).
- [ ] Caches stay coherent between CPUs under the Gate 6 cache control.
- [ ] `hinv` lists four CPUs; a four-CPU bench passes the PROM's start-up.

Depends on: Gate 11.

### Gate 13 - GX150 board

Goal: the PROM monitor on real hardware.

- [ ] A Quartus project under `iadtm_fpga/altera/cyclone_iv/qmtech_ep4cgx150/` builds
      `sgi_iris_4d340`, meets timing at every corner and fits.
- [ ] The PROM image is placed by the Gate 3 method.
- [ ] On the board: banner, `>>`, `hinv` with four CPUs and NVRAM kept across a reset,
      three runs out of three, matching simulation.

Depends on: Gates 7 and 12.

### Gate 14 - SCSI

Goal: disk and CD-ROM from microSD.

- [ ] The SCSI controller (WD33C93 expected) with its DMA, as the PROM and IRIX drivers
      use them; DMA writes invalidate the CPUs' caches (today `mips32_1x4` does not
      snoop DMA).
- [ ] SCSI target logic or firmware that serves a disk image and a CD-ROM image from
      `apb_sdcard` (`HW-006` must be closed first).
- [ ] The PROM lists both devices and reads blocks that match the images, in simulation
      and on the board.

Depends on: Gate 13.

### Gate 15 - Standalone boot

Goal: SGI's standalone programs run.

- [ ] A host tool builds a disk image with an SGI volume header (partitions, `sash`).
- [ ] The PROM boots `sash` from the disk image and from the CD-ROM image.
- [ ] `fx` runs and labels the disk image.

Depends on: Gate 14.

### Gate 16 - IRIX install

Goal: IRIX installed on the disk image.

- [ ] The miniroot loads into swap and starts the installer.
- [ ] `inst` installs the base system from the CD-ROM image onto the disk image.

Depends on: Gate 15.

### Gate 17 - IRIX single processor

Goal: IRIX runs on one CPU.

- [ ] The kernel boots to multiuser on the serial console with one CPU enabled.
- [ ] The clock keeps time; the FPU passes a floating-point test program; a long build
      or test run completes.

Depends on: Gate 16.

### Gate 18 - IRIX SMP

Goal: IRIX on all four CPUs.

- [ ] Multiuser with four CPUs; `mpadmin` and `hinv` list all four.
- [ ] Parallel work spreads across the CPUs; a multi-hour stress run finishes with no
      panic.

Depends on: Gate 17.

### Gate 19 - Ethernet

Goal: IRIX on the network.

- [ ] The IO3 Ethernet controller as the IRIX driver uses it, on a PHY reachable from the
      GX150 headers.
- [ ] `ping`, `telnet` or `rcp` work; NFS mounts a host directory.

Depends on: Gate 17.

### Gate 20 - Graphics (optional)

Goal: a graphics console. IRIX drives the real GTX/VGX VME graphics, so this either
models one of those boards or stays out of scope; the serial console is enough for
every other gate.

- [ ] Decide whether to do it; if so, choose the board to model and the display output.

Depends on: Gate 18.

### Gate 21 - Sign-off

Goal: the system stays working.

- [ ] Every bench is in the regression (`verilator_all` or `regression_targets.txt`).
- [ ] The board passes a 24-hour IRIX SMP run.
- [ ] `FEAT-045` closes, with its results recorded in this README's history and the
      changelog.

Depends on: Gates 18 and 19.

## Layout

- `hdl/` - board-independent system RTL; top-level module `sgi_iris_4d340`
  (not yet created; `NO_HDL.md` marks its absence)
- `hvl/` - benches (not yet created; `NO_HVL.md` marks its absence)
- `inc/sgi_iris_4d340_filelist.mk` - source lists for board projects
- `doc/` - [source material](doc/sources.md) and [PROM analysis](doc/prom_analysis.md)
- `tools/` - `disprom.py` (PROM disassembler and I/O map), `cmpdump.py` (checks a
  monitor `dump` capture against an image), `ip7sim.py` (the reference model) and
  `iosummary.py` (summarizes its I/O log)

The PROM images and IRIX media stay out of the repository; benches will take their
paths as parameters, as the PS1's `BIOS_FILE` does.

## Revision History

| Rev | Date | Commit | Summary |
| --- | --- | --- | --- |
| 0.1 | 2026-11-24 | `4bc0baca` | Created (`FEAT-045`): plan of 22 gates; the rev -008 CPU PROM identified, disassembled (`tools/disprom.py`) and run in a reference model (`tools/ip7sim.py`) through every power-on diagnostic to `Loading Monitor`; hardware map, start-up handshake and the model's findings in [`doc/prom_analysis.md`](doc/prom_analysis.md); the IO board PROM, which holds the command monitor, is the blocker ([`doc/sources.md`](doc/sources.md)). |
| 0.2 | 2026-12-16 | `fbe3ea99` | Reference table: the IP4 model in `sgi_iris_4d70` (`FEAT-088`) shares `tools/ip7sim.py`. |
| 0.3 | 2026-12-16 | `e0e0275b` | `tools/ip7sim.py`: with the cache isolated (`SR.IsC`), kseg1 loads and stores now go to the data cache too, as in MAME's R2000/R3000 core; the IP4 PROM's disk boot depends on it. The IP7 PROM was not on the host that made the change, so the IP7 run in [`doc/prom_analysis.md`](doc/prom_analysis.md#how-far-the-prom-runs-in-the-model) has not been repeated with it. |
| 0.4 | 2026-12-21 | `edd7011` | CPU gap table brought up to date: `mips32_1` has a big-endian option, and its R3000A mode has caches with isolate and swap, SR.CM and SR.PE, and bus errors (simulation only). |
| 0.5 | 2026-12-24 | `a0c9cb7a` | `tools/ip7sim.py`, corrected by the 4D/70's trace check: Cause.BD in the delay slot of a branch not taken, BadVAddr on `LWL`/`LWR`, `SWL`/`SWR` as stores alone (a fault is a store's), Coprocessor Unusable for `LWC2`/`LWC3`/`SWC2`/`SWC3`, and `MTC0` leaves Index.P. The IP7 PROM was not on the host, so it has not been run on them. |
| 0.6 | 2026-12-24 | `8e25fac7` | `ip7sim.py`: a 1 written to SR.PE clears it (it was stored). The IP7 PROM has not been run again since. |
| 0.7 | 2026-12-24 | `c8015995` | The IP7 PROM run again: it failed its cache test since revision 0.3, and passes with `ip7sim.py`'s new `ISOLATE_UNCACHED` (off here, on for the 4D/70). Its output is the November run's, byte for byte. |
| 0.8 | 2026-12-24 | `a8b07eb1` | `r3000_caches` has the model's `ISOLATE_UNCACHED` as a parameter; this machine needs 0. |
