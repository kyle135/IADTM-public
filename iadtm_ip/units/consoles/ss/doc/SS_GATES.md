# Sega Saturn — Scope and Gate Definitions

The Saturn core (`FEAT-082`) is at Gate 0 (structure in place, 2026-12-11). This document holds what was decided
when it was scoped (2026-12-11): what the machine contains, what the repository already
has for it, where its memories go, whether it fits, the risks, and the gates from "the RTL
compiles" to "commercial discs run". [`SS_HARDWARE.md`](SS_HARDWARE.md) describes the RTL as it
stands, block by block.

Figures marked *estimate* are not measured. Replace them with build numbers as each block
lands (see [Fit checkpoints](#fit-checkpoints)).

## 1. What the machine contains

NTSC model, after Sega's Saturn hardware manuals (SCU, VDP1, VDP2, SCSP, SMPC) and
Hitachi's SH7604 hardware manual.

| Block | Original part | What it does | Repository status |
| --- | --- | --- | --- |
| Main CPUs | 2 × Hitachi SH-2 (SH7604), master and slave | 32-bit RISC, 16-bit instructions, delayed branches, 32 × 32 → 64 MAC. On chip: 4 KB 4-way cache (or 2 KB cache + 2 KB RAM), DIVU, FRT, WDT, DMAC (2 channels), INTC, BSC, SCI, UBC | **New core** (`hit_sh2`) |
| System control | SCU | Bridges the C-bus (SH-2s, WRAM-H), B-bus (VDP1, VDP2, SCSP) and A-bus (CD block, cartridge). Interrupt controller, three DMA levels (direct and indirect), timers 0 and 1 | New |
| SCU DSP | in the SCU | Fixed-point DSP for geometry: 256-word program RAM, four 64-word data RAMs, its own DMA | New |
| Sprite/polygon | VDP1 | Reads command tables from its 512 KB VRAM and draws normal, scaled and distorted sprites, polygons, polylines and lines into two 256 KB framebuffers (double-buffered). Quads are drawn as runs of lines; Gouraud shading, half-transparency, shadow, mesh, user and system clipping | New |
| Backgrounds | VDP2 | Four scroll planes (NBG0-3), two rotation planes (RBG0/RBG1) with coefficient tables, line and cell scroll, mosaic, windows, colour calculation, priority, shadow, colour offset; mixes the VDP1 framebuffer in as the sprite layer. 512 KB VRAM in four banks read in fixed cycle-pattern slots, 4 KB colour RAM. 320/352 × 224/240, 640/704 high resolution, interlace | New |
| Sound | Yamaha SCSP (YMF292) | 32 slots of PCM and FM, envelope, LFO, a 128-step effects DSP, timers, MIDI, DMA. 512 KB sound RAM, 44.1 kHz. Mixes CD audio in (EXTS) | New |
| Sound CPU | Motorola 68EC000 at 11.29 MHz | Runs the sound driver from sound RAM | **Reuse** [`mot_68000`](../../../cpu/mot_68000/README.md) |
| System manager | SMPC (Hitachi 4-bit MCU) | Reset and power sequencing, slave CPU and sound CPU on/off, the 320/352 clock change, controller polling (INTBACK), RTC, region | New, high-level (command interface, not the MCU) |
| CD subsystem | CD block: Hitachi SH-1 + its firmware ROM, YGR019 host interface, 512 KB sector buffer | 2× CD-ROM: TOC, play, seek, sector buffers with partitions and filters, an ISO 9660 file layer, CD audio, the disc authentication check | New; see [decision D2](#3-decisions) |
| Cartridge port | A-bus CS0/CS1 | 1 MB and 4 MB RAM carts, backup memory cart, a few ROM carts | Later (Gate 12) |

**Memories:** WRAM-H 1 MB, WRAM-L 1 MB, BIOS 512 KB, backup RAM 32 KB, VDP1 VRAM 512 KB,
VDP1 framebuffers 2 × 256 KB, VDP2 VRAM 512 KB, VDP2 colour RAM 4 KB, sound RAM 512 KB, CD
buffer 512 KB: **about 5.6 MB** before any cartridge (a 4 MB RAM cart adds 4 MB).

**Clocks:** the system clock is 26.8465 MHz in the 320/640-wide modes and 28.6364 MHz in
the 352/704-wide modes. The SMPC's CKCHG320/CKCHG352 commands switch between them, and
the CPUs change speed with it. The SCSP runs at 22.5792 MHz (512 × 44.1 kHz) and the 68EC000
at half that.

### SH-2 address map (master and slave, cached area)

| Address | Device |
| --- | --- |
| `0x0000_0000`-`0x0007_FFFF` | BIOS ROM |
| `0x0010_0000` | SMPC registers |
| `0x0018_0000` | Backup RAM (32 KB, odd bytes) |
| `0x0020_0000`-`0x002F_FFFF` | WRAM-L |
| `0x0100_0000` / `0x0180_0000` | MINIT / SINIT: a write raises the other CPU's FRT input capture |
| `0x0200_0000`-`0x04FF_FFFF` | A-bus CS0/CS1: cartridge |
| `0x0580_0000`-`0x058F_FFFF` | A-bus CS2: CD block |
| `0x05A0_0000` / `0x05B0_0000` | Sound RAM / SCSP registers |
| `0x05C0_0000` / `0x05C8_0000` / `0x05D0_0000` | VDP1 VRAM / framebuffer / registers |
| `0x05E0_0000` / `0x05F0_0000` / `0x05F8_0000` | VDP2 VRAM / colour RAM / registers |
| `0x05FE_0000` | SCU registers |
| `0x0600_0000`-`0x060F_FFFF` | WRAM-H (mirrored to `0x07FF_FFFF`) |

Bit 29 selects cache-through (`0x2xxx_xxxx`); `0x4xxx_xxxx` is the cache purge area,
`0x6xxx_xxxx` the address array, `0xCxxx_xxxx` the data array, `0xFFFF_FE00` up the on-chip
modules. Check every row against the SCU manual at Gate 0.

## 2. What the repository already has

| Need | Reuse | Notes |
| --- | --- | --- |
| 68EC000 sound CPU | `mot_68000` | `FEAT-054`: 317,380 of 317,500 SingleStepTests pass; the 120 left are one MOVE.W address-error case. Sound drivers rarely take address errors. The 68EC000's 16-bit bus mode is the 68000's |
| Memories in the Zynq DDR | `zedboard_ps7_hp0.sv`, `tcl/ps7_program.tcl`, the PS1's `EXT_MEM` and the TurboDuo's cached DDR cart | Same flow: xsdb `ps7_init`, then the bitstream, then the BIOS written into DDR |
| Disc on an SD card | TurboDuo `tg16_sd_disc` + `sw/tg16_cart_image.py`; PS1 Gate 8 CD-ROM on an SD card | The raw SD image with a TOC header made from CUE/BIN. Saturn discs are a Mode 1 data track plus CD-DA tracks, the same shape. `chdman` (installed) extracts CHDs |
| 44.1 kHz audio | `adau1761_out` PLL mode (TurboDuo) | The SCSP's native rate, so no resampling |
| Controller | `zedboard_usb_pad` (SNES-style USB pad in JC) | The Saturn pad has A B C X Y Z L R Start. The SNES-style pad lacks two face buttons, so C and Z need a mapping |
| Video out | The PS1/SNES ZedBoard video path (VGA, Sipeed DVI in JD) | The Saturn's dot clocks differ by mode; output through a line or frame buffer at a fixed pixel clock |
| Board status | `zedboard_oled_text` | SD, disc, CD block and DDR state, as on the TurboDuo |
| CPU verification method | The PS1's trace comparison (`ps1_mips_ref.py`: RTL vs a reference interpreter, instruction, register-write and store traces) | Build `sh2_ref.py` the same way for `hit_sh2` |
| Small soft CPU for the CD block's firmware | `mips32_1` (GCC available: `mips-linux-gnu-gcc`) | If D2 picks our own CD-block firmware |

**SH toolchain:** `sh-elf` GCC 15.3.0 with newlib in `/NAS/tools/sh-elf` (built at Gate 0 by
`/NAS/tools/src/sh-elf/build.sh`). The 68000 side can use the installed `m68k-neogeo-elf` GCC or vasm.

## 3. Decisions

Proposed at scoping. **Confirmed** rows were decided by the user on 2026-12-11; the rest are open until Gate 0.

| # | Decision | Choice | Why |
| --- | --- | --- | --- |
| D1 | Target board | **Confirmed: ZedBoard first**, with fit checkpoints; the QMTECH EP4CGX150 if the checkpoints say it won't fit. **Confirmed again after fit checkpoint 1 (2026-12-14): the ZedBoard**, with the savings and fallbacks of [section 5](#fit-checkpoints) | All the reused board pieces (DDR, SD, codec, USB pad, OLED) are on the ZedBoard. The fit is uncertain ([section 5](#5-fit-budget-estimate)) |
| D2 | CD block | **Confirmed: our own CD-block firmware**, written from the documented host command set, on a small soft CPU (`mips32_1`), with sector movement and CD audio in RTL | Low-level needs the SH-1 firmware ROM (copyrighted, not in hand) and an SH-1 core. ISO 9660 and buffer management are easier as firmware than as state machines. `hit_sh2` with an SH-1 mode would keep the low-level route open |
| D3 | SMPC | Proposed: **high-level**: the command set (MSHON, SSHON/SSHOFF, SNDON/SNDOFF, CDON/CDOFF, SYSRES, CKCHG320/352, INTBACK, SETTIME, SETSMEM, NMIREQ, RESENAB/RESDISA) in RTL | Its MCU firmware is a mask ROM. Every emulator does it this way |
| D4 | Zynq ARM | Proposed: **PL only**, as on the TurboDuo | Keeps the build one bitstream plus the DDR load. Moving the CD firmware to the ARM is the first fallback if logic runs out |
| D5 | Test content | **Confirmed:** the user has a Saturn BIOS and game discs and will supply the dumps (paths asked for when a gate needs them). No audio CD: Gate 10's CD-player check uses an audio-only image made from a game disc's CD-DA tracks. Never commit any of them | As for the PS1 and TurboDuo |
| D6 | Out of scope | PAL timing, the MPEG/Video CD card, the Saturn modem, keyboard/mouse/analog pad, the Saturn link cable | Can be added later |
| D7 | SH-2 clocking | **Confirmed (2026-12-13): one fabric clock, `i_ce` for the SH-2s**: the fabric at least twice the SH-2 clock (57.27 MHz at fit checkpoint 1), `i_ce_sys` marking the SH-2's clocks (every second fabric clock at 28.6364 MHz, a little less often at 26.8465), and `hit_sh2`'s paths constrained to two fabric clocks. The bus holds what it gives an SH-2 until an `i_ce` clock | A single-clock SH-2 makes only about 28.8 MHz (a cache hit feeds MAC in one clock), so its own clock domain would gain nothing and add crossings and a clock switch for CKCHG320/352. `make sh2_trace_ce` checks the cores with idle clocks between `i_ce` pulses ([Gate 2](#gate-2)). Checked on the board (2026-12-14): one `hit_sh2` at 57.23 MHz passes eight directed programs on the ZedBoard. `i_ce` may enable registers, but must not enter logic at the head of a two-clock path (the smoke test found one such path). **Amended (2026-12-16, Gate 3 step 4):** holding an input until an `i_ce` clock makes the SH-2 capture the right value, but its path still has one clock when it changes on the clock before. The first whole-console ZedBoard build failed that way (-8.6 ns: the SMPC's SYSRES into the slave's MAC). So every SH-2 input now changes only on `i_ce_sys` clocks: `ss_cbus` passes the bus's answer on through `r_m_ready`/`r_m_rdat`, and `ss` registers the resets, NMI, FTI, IRL and the vector answer. Their paths into an SH-2 are then two-clock too. Out of an SH-2, `ss_cbus` drives `o_req` from its registers only, so a device acts on an SH-2's outputs two clocks after they change; and `hit_sh2` accumulates a MAC a clock after its operand's MA (invisible to programs). Cost: one system clock per C-bus cycle and per input change. Timing then met on the ZedBoard (+0.052 ns) |

## 4. Memory plan (ZedBoard)

The XC7Z020 has 140 block RAM tiles (about 630 KB), and the machine has about 5.6 MB.

| Memory | Where | Why |
| --- | --- | --- |
| VDP2 VRAM 512 KB | **On chip** (128 tiles, as the PS1's VRAM) | Read every dot in fixed slots, and per pixel at random for the rotation planes. DDR latency can't do that |
| VDP2 colour RAM 4 KB | On chip | Read every pixel |
| SH-2 caches, SCU DSP RAMs, SCSP slot and DSP state | On chip (LUT RAM where it can be) | Small and read every cycle |
| WRAM-H, WRAM-L, BIOS, backup RAM | DDR (HP0) behind the SH-2 caches | The caches hide most misses. Miss latency must be measured |
| VDP1 VRAM + framebuffers 1 MB | DDR (HP1) with a texture cache and write combining | The VDP1 reads and writes the most. VDP2 reads the display framebuffer a line ahead |
| Sound RAM 512 KB | DDR (HP2) with a small cache | 32 slot reads per sample (1.4 M/s) plus the 68000 and the DSP's ring buffer |
| CD buffer 512 KB | DDR | Filled at 2× speed (300 KB/s) |

That leaves about 12 tiles beside the VDP2 VRAM, and the budget is **block RAM before
logic**. If VDP2 VRAM must move off chip, it needs a per-line prefetch for the scroll
planes, and the rotation planes would not survive it.

On the QMTECH EP4CGX150 (720 M9K, about 720 KB, and two SDR SDRAMs), the VDP2 VRAM leaves
about 208 KB on chip. One SDRAM per bus (VDP1 on one, CPU/sound/CD on the other) is close to
how the real machine splits its memories.

## 5. Fit budget (estimate)

These are *estimates* for comparison, scaled from blocks the repository has built.
Reference points: the whole PS1 is 33,959 LUTs, its GPU alone 4,769, the TurboDuo 7,517
and the SNES 12,289.

| Block | LUTs (estimate) |
| --- | --- |
| 2 × `hit_sh2` with caches and on-chip modules (**measured** at fit checkpoint 1; the estimate was 12,000-18,000) | 21,591 |
| SCU + DSP | 4,000-6,000 |
| VDP1 | 6,000-10,000 |
| VDP2 | 10,000-18,000 |
| SCSP + `mot_68000` | 8,000-12,000 |
| CD block (soft CPU + sector/audio RTL) + SMPC | 4,000-6,000 |
| DDR ports and caches, SD, video out, audio, USB, OLED | 4,000-6,000 |
| **Total** | **57,600-79,600** |

The XC7Z020 has 53,200 LUTs. **Whether it fits is the largest risk in the scope**, so
it is measured early rather than discovered at Gate 11. After checkpoint 1 even the low
end of the total is over it.

<a id="fit-checkpoints"></a>

### Fit checkpoints

Synthesise for the ZedBoard after Gates 2, 6 and 8, record the numbers here, and decide
D1 again at each one:

| Checkpoint | Contents | LUTs | Block RAM | Decision |
| --- | --- | --- | --- | --- |
| After Gate 2 (2026-12-13) | 2 × `hit_sh2`, out of context | 21,591 (40.6%) | 0 (caches in LUT RAM) | ZedBoard (the user, 2026-12-14), though the total estimate is now 57,600-79,600 LUTs: the savings below come first, then the fallbacks |
| After Gate 6 | + SCU, VDP1, VDP2 basics | — | — | — |
| After Gate 8 | + SCSP, full VDP2 | — | — | — |

Savings found at checkpoint 1: the caches in block RAM (about 1,000 LUTs a core) and a
smaller DMAC (1,564 LUTs a core now).

Fallbacks, in order: move the CD-block firmware to the Zynq ARM (D4); share one SH-2
datapath between master and slave at twice the clock; move to the QMTECH EP4CGX150; a
larger FPGA board.

## 6. Risks

| Risk | Effect | Response |
| --- | --- | --- |
| Logic or block RAM doesn't fit the XC7Z020 | No ZedBoard image | Fit checkpoints; the fallbacks above |
| DDR latency on SH-2 cache misses and VDP1 accesses | Games run slow or out of sync | Measure the HP-port latency early (Gate 3); run the fabric at 2-4× the Saturn clock; caches and write combining. Measured 2026-12-16 (Gate 3 step 4): a read 13-27 fabric clocks to its first beat (mean 14.15, 247 ns, about 6.6 SH-2 clocks), burst beats back to back, a write 8 clocks |
| Two CPUs and timing-sensitive software | Games that race the slave CPU, SCU DMA or VDP1 hang | Accept "boots and plays" before cycle accuracy; a dedicated gate for timing (13) |
| VDP2 is large and only partly documented | Missing effects | Mednafen's `ss` sources and Yabause as behavioural references; test screens built with Yaul |
| No SH-2 conformance suite known | CPU bugs found late in games | Trace comparison against our own `sh2_ref.py`, as for the PS1; search for public SH-2 test ROMs at Gate 1 |
| BIOS and discs can't be in the repository | Boot gates need the user's images | Homebrew (Yaul, MIT) for everything before Gate 12; paths outside the repository |
| SNES-style pad lacks two buttons | C and Z need a mapping | Map at Gate 9 |

Open implementations (Mednafen, Yabause, the MiSTer Saturn core) are references for
behaviour only. Do not copy their source.

## 7. Gates

Each gate lists its goal, exit criteria (ticked when met), and checks. Don't skip ahead.
Size is relative: **S** about a TurboDuo phase, **M** a few, **L** about a PS1 gate,
**XL** several.

| Gate | Goal | Size | Status |
| --- | --- | --- | --- |
| [0](#gate-0) | Structural sketch and toolchain | S | Done but one item: the map against the SCU manual (Yaul moved to Gate 1) |
| [1](#gate-1) | SH-2 instruction correctness | L | Done (2026-12-13): every instruction, branch and exception matches `sh2_ref.py`; the pipeline gives the manual's cycle counts; a Yaul-built program runs |
| [2](#gate-2) | SH-2 on-chip modules and cache | L | Done (2026-12-14): INTC, DIVU, FRT, WDT, BSC, stubs, cache, DMAC (`hit_sh2/doc/HIT_SH2_GATE2.md`); fit checkpoint 1; D7 (clocking) confirmed and run on the ZedBoard; D1 confirmed: the ZedBoard |
| [3](#gate-3) | Two CPUs on the bus; the BIOS starts | M | In progress: the plan is [`SS_GATE3.md`](SS_GATE3.md), five steps |
| [4](#gate-4) | SCU: interrupts, DMA, timers, DSP | L | Not started |
| [5](#gate-5) | VDP2 first pixel | L | Not started |
| [6](#gate-6) | VDP1 and the sprite layer: the BIOS logo | XL | Not started |
| [7](#gate-7) | SCSP and the sound CPU: the BIOS chime | XL | Not started |
| [8](#gate-8) | VDP2 complete | XL | Not started |
| [9](#gate-9) | SMPC peripherals, RTC, backup RAM | M | Not started |
| [10](#gate-10) | CD block, disc on an SD card | XL | Not started |
| [11](#gate-11) | Board image: BIOS and a homebrew disc | L | Not started |
| [12](#gate-12) | Commercial discs and the cartridge port | L | Not started |
| [13](#gate-13) | Timing accuracy | XL | Not started |

---

<a id="gate-0"></a>

## Gate 0: Structural sketch and toolchain

Goal: every block has a real port list, `ss.sv` decodes the address map, and test
programs can be built.

- [x] `sh-elf` binutils 2.44, GCC 15.3.0 (C, multilibs `m2` and `ml`) and newlib 4.0.0
      built into `/NAS/tools/sh-elf` by `/NAS/tools/src/sh-elf/build.sh` (2026-12-11);
      a C program calling `snprintf` and `atoi` links for `-m2`, and `-m2` code uses
      `DMULS.L`. newlib 4.0.0 needs `-std=gnu17` under GCC 15 (the script sets it).
      There is no SH simulator: programs run on the RTL and `sh2_ref.py`.
- [ ] ~~Yaul (libyaul) builds a test image~~ **Moved to Gate 1**, which needs a Yaul
      program anyway. Not attempted at Gate 0: it is cloned from GitHub and expects its
      own `sh2eb-elf` tool names.
- [x] `hit_sh2`, `ss_scu`, `ss_scu_dsp`, `ss_vdp1`, `ss_vdp2`, `ss_scsp`, `ss_smpc`,
      `ss_cdblock`, `ss_cbus` and `ss_map` have their port lists and compile; `mot_68000`
      is instantiated in `ss_scsp` as the sound CPU. There is no `ss_mem`: every memory
      but VDP2's leaves `ss` on a port, so the board chooses where it lives.
- [ ] `ss_map` decodes the map in [section 1](#sh-2-address-map-master-and-slave-cached-area)
      (`ss_map_tb`: 235,513 addresses against a reference written as plain ranges, all
      pass). **Open:** the map was written after Yabause's; check every window and mirror
      against the SCU manual.
- [x] `make top_lint` (Verilator 5.052 `-Wall`) reports zero errors; its one warning is
      in `mot_68000` (`mot_68000_bcd.sv`, an unused bit).
- [x] `doc/SS_HARDWARE.md` started.

<a id="gate-1"></a>

## Gate 1: SH-2 instruction correctness

Goal: `hit_sh2` (new unit under `iadtm_ip/units/cpu/`) executes the SH-2 instruction set
like the SH-1/SH-2 programming manual.

- [x] `sw/tools/sh2_ref.py`: a reference interpreter that writes instruction,
      register-write and store traces, checked against the SH-1/SH-2 Programming
      Manual and the SH7604 Hardware Manual (3.80), with interrupt replay (3.79) and
      the INTC's registers and vectors.
- [x] Every instruction in trace programs matches the reference: arithmetic, logic,
      shifts, `DIV0S`/`DIV0U`/`DIV1`, `DMULS`/`DMULU`, `MUL.L`, `MAC.W`/`MAC.L` with the
      S bit, T-bit compares, all addressing modes. `make sh2_trace` (2026-12-12):
      hit_sh2 alone (`hvl/ss_sh2_trace_tb.sv`, 0-3 random wait states per bus cycle)
      against `sh2_ref.py`, 260 of 260 programs: ten directed (`sw/cpu/*.S`, with
      their own known-answer checks) and 250 constrained-random of 2,000 instructions
      (`sw/tools/sh2_random.py`; 200 SH-2, 50 SH-1).
- [x] Delayed branches and their slots, including slot-illegal instructions
      (`branch.S`, `exceptions.S`): the slot illegal pushes the branch's target, and
      PC-relative addressing in a slot uses the target + 2.
- [x] Exceptions: reset vectors, a manual reset with NMI low (`manual_reset.S`),
      address errors (data: the instruction completes and the exception follows it or
      its branch's slot; odd and on-chip fetches; the on-chip accesses of HM table 4.6,
      `onchip_access.S`),
      illegal instructions, `TRAPA`, `RTE`, a moved VBR (`exceptions.S`); IRL
      interrupts by level with SR.I masking, with the auto vector (ICR.VECMD = 0,
      `irl_auto.S`) and the external vector fetch (VECMD = 1, `interrupts.S`); NMI
      (`nmi.S`); SLEEP woken by an interrupt (`sleep_wake.S`); none between a branch and its slot or after LDC/LDS/STC/STS (checked
      by the reference's replay).
- [x] Pipeline interlocks (load use, MAC busy) give the cycle counts in the manual.
      `hit_sh2` runs the five-stage pipeline (`hit_sh2/doc/HIT_SH2_PIPELINE.md`).
      `make sh2_timing` runs every trace program with one-clock memory: 260 of 260
      take exactly the states of `ss/sw/tools/sh2_timing.py`, a model of PM section 7
      checked against table B.1 and the manual's worked figures.
- [x] Yaul (libyaul) builds a test image with the `sh-elf` toolchain (moved from Gate 0),
      and a Yaul-built program runs to completion on the RTL. libyaul (2026-12-09
      `e509124`) builds with the `sh-elf` GCC, given C++ (`sw/yaul/README.md`).
      `make sh2_yaul`: `sw/yaul/yaul_smoke.c`, compiled with Yaul's flags and specs and
      linked with libyaul, calls its libc (`snprintf`, `strtol`, strings), CRC,
      xorshift and fix16 code (multiply, square root, sine table, matrices) and checks
      known answers. On hit_sh2 and `sh2_ref.py`: 4,683 instructions, traces equal,
      status 0, and 6,196 states, the timing model's count. Its startup is our own
      (`sw/yaul/start.S`): Yaul's (`crt0`, `__sys_init`) calls the BIOS's function
      table (Gate 3), clears VDP1 memory with the on-chip DMAC (Gate 2) and waits for
      VDP2's vertical blank (Gate 6), so it runs from those gates on.
- [x] `SH1 = 1`: the SH-2-only instructions trap as illegal (slot-illegal in a delay
      slot), and multiply and MAC take the SH-1's cycle counts; `sh2_ref.py` has the
      same switch. Keeps a low-level CD block (real SH-1 and its ROM) possible later (D2).
      `sh1_illegal.S` and 50 random SH-1 programs match, with the SH-1's 10-bit MACH
      and its MACH bit 0 on MAC.W saturation, and take the SH-1's multiplier states in
      `make sh2_timing`.

<a id="gate-2"></a>

## Gate 2: SH-2 on-chip modules and cache

Goal: the SH7604's own modules, which Saturn software uses directly. The plan, in
five steps, is [`hit_sh2/doc/HIT_SH2_GATE2.md`](../../../cpu/hit_sh2/doc/HIT_SH2_GATE2.md).

Progress (2026-12-13): step 1 done. `hit_sh2` is now the SH7604: the Gate 1 core
(`hit_sh2_core`) with its on-chip registers on a peripheral port, the INTC
(`hit_sh2_intc`: every register, module arbitration by IPRA/IPRB level and table 5.4's
order, IRL winning a tie) and the DIVU (`hit_sh2_divu`). `sh2_ref.py` models the DIVU
and checks its interrupts. `intc.S` and `divu.S` join `make sh2_trace` (262 of 262);
they leave `make sh2_timing` (260 of 260, 2 skipped), since on-chip access times are
Gate 13's.

Step 2 done (2026-12-13):
- **Modules.** `hit_sh2_frt` (the free-running timer, with input capture on FTI for
  MINIT/SINIT), `hit_sh2_wdt` (the watchdog timer), `hit_sh2_bsc` (the bus state
  controller's registers and refresh timer) and `hit_sh2_stubs` (SBYCR, the UBC and
  the SCI).
- **V records.** The trace has a record for each on-chip read. `sh2_ref.py` replays
  the RTL's value for registers that change with time, and checks the rest.
- **Programs.** `frt.S`, `wdt.S`, `bsc.S` and `stubs.S`. `make sh2_trace` passes 266
  of 266 and `make sh2_timing` 264 of 264 (2 skipped).

Step 3 done (2026-12-13):
- **The cache.** `hit_sh2_cache` sits between the core and the pins: four ways,
  write-through, the HM's pseudo-LRU, line fills with the wanted longword last, OD,
  ID, two-way mode with its 2 KB RAM, the purge and array areas, and CCR.
  `sh2_ref.py` models it (class `Cache`).
- **Programs.** `cache.S` checks 87 answers worked from the HM's tables, and 50
  random programs run with the cache on. The bench checks each line fill.
  `make sh2_trace` passes 317 of 317 and `make sh2_timing` 264 of 264 (3 skipped).
  Sixteen planted RTL bugs are each caught.

Step 4 done (2026-12-13):
- **The DMAC.** `hit_sh2_dmac`: two channels, auto request and DREQ, every unit size
  and address mode, cycle steal and burst, both priority modes, DEI, NMIF and DMA
  address errors (vector 10). It shares the pins with the CPU through an arbiter in
  `hit_sh2`. `ss.sv` ties DREQ high until Gate 3. The trace has a D record for each
  DMA write; `sh2_ref.py` models the DMAC and compares them.
- **Programs.** `dmac.S` checks 90 answers. `make sh2_trace` passes 318 of 318 and
  `make sh2_timing` 264 of 264 (4 skipped).
  Eighteen planted RTL bugs are each caught.

Step 5 done (2026-12-13):
- **Fit checkpoint 1.** `make sh2_pair_fit`: the master and slave `hit_sh2` take
  21,591 LUTs (40.6%), 6,514 flip-flops, 8 DSPs and no block RAM, and meet 57.27 MHz
  with two fabric clocks a path. Recorded in [section 5](#fit-checkpoints).
- **Clocking.** D7, confirmed: one fabric clock, `i_ce` for the SH-2s. A single-clock
  core makes only about 28.8 MHz, since a cache hit feeds MAC in one clock.
  `make sh2_trace_ce` runs the suite with idle clocks between `i_ce` pulses (318 of
  318); it found and fixed two pins sampled off `i_ce` (NMI for the DMAC, FTI).

Board smoke test (2026-12-14):
- **The test.** `make sh2_board_bit` and `make sh2_board_program`: one `hit_sh2` on
  the ZedBoard at 57.23 MHz with `i_ce` every other clock, running eight directed
  programs (`branch`, `exceptions`, `muldiv`, `onchip_access`, `divu`, `wdt`, `bsc`,
  `cache`) in turn from block RAM. The LEDs show which pass (`syn/ss_sh2_zedboard.sv`
  explains them). `make sh2_board_sim` runs the same system in Verilator.
- **The build.** 11,139 LUTs, 3,643 flip-flops, 64 block RAM tiles, 4 DSPs; WNS
  +0.354 ns.
- **A D7 bug found.** The core gated its fetch's bus request with `i_ce`, which gave
  the cache, arbiter and MAC paths one fabric clock instead of two (the first build
  missed timing by 11.2 ns). Fixed in `hit_sh2_core.sv`; the SH-2 suites pass again.
- **Result.** All eight pass, round after round, after BTNC and straight after a
  fresh configuration; `divu` alone ran thousands of times without a failure. One
  earlier reading of `divu` failing, on a build with less timing margin, never
  recurred.

- [x] Cache: 4-way, 16-byte lines, LRU; two-way + 2 KB RAM mode; cache-through,
      purge and address/data-array areas; `CCR`. (Step 3.)
- [x] DIVU (32/32 and 64/32, overflow, its interrupt), FRT (compare, overflow, input
      capture), WDT (interval mode), DMAC (both channels, auto request), INTC (vectors,
      levels, on-chip priorities), BSC registers, UBC stub, SCI stub. **Done**
      (steps 1, 2 and 4).
- [x] Each checked against the SH7604 hardware manual with self-checking benches
      (`intc.S`, `divu.S`, `frt.S`, `wdt.S`, `bsc.S`, `stubs.S`, `cache.S`, `dmac.S`).
- [x] **Fit checkpoint 1** recorded ([section 5](#fit-checkpoints)): 21,591 LUTs for the
      two `hit_sh2`.
- [x] **Board smoke test**: one `hit_sh2` passes eight directed programs on the
      ZedBoard with D7's clocking (2026-12-14).

<a id="gate-3"></a>

## Gate 3: Two CPUs on the bus; the BIOS starts

Goal: master and slave share the C-bus, the memories answer, the SMPC starts the slave,
and the BIOS runs. The plan, in five steps, is [`SS_GATE3.md`](SS_GATE3.md).

- [ ] C-bus arbitration between master, slave and the SCU's DMA.
- [ ] WRAM-H, WRAM-L, BIOS and backup RAM in a modelled DDR, through the cached path
      used on the board; HP-port miss latency measured.
- [x] MINIT/SINIT raise the other CPU's FRT input capture (step 1: `make ss_dual`).
- [x] SMPC commands except INTBACK's peripheral data (step 2: `ss_smpc_tb`, `make ss_smpc`);
      CKCHG drives `o_clk352`, which the board's clock enables follow (step 4).
- [x] CD block answers status as "no disc" (enough for the BIOS); register files for the
  SCU, VDP1, VDP2 (with its display timing) and the SCSP (step 3: `ss_cdblock_tb`,
  `make ss_devregs`).
- [ ] With the user's BIOS: the master reaches its first VDP2 register writes, and the
      slave is started.

<a id="gate-4"></a>

## Gate 4: SCU — interrupts, DMA, timers, DSP

- [ ] Interrupt controller: every source, mask, the vectors and levels given to the
      master SH-2, the A-bus interrupt acknowledge.
- [ ] DMA levels 0-2: direct and indirect, every start factor, the address-add
      settings, the bus restrictions (no B-bus to B-bus, WRAM-L limits).
- [ ] Timers 0 and 1 against the VDP2's H and V counts.
- [ ] SCU DSP: every instruction against a reference model (`scu_dsp_ref.py`), bit-exact;
      its DMA; the end interrupt.

<a id="gate-5"></a>

## Gate 5: VDP2 first pixel

- [ ] Display timing for 320/352 × 224/240, the H/V counters, HBlank/VBlank to the SCU,
      the 320/352 clock change.
- [ ] Colour RAM modes 0-2; NBG0-NBG3 in cell and bitmap modes, 1- and 2-word pattern
      names, 4/8/16-bit colour; priority; back screen.
- [ ] Frames dumped from simulation (PPM) match reference screens from Yaul test
      programs.
- [ ] With the BIOS: its background appears.

<a id="gate-6"></a>

## Gate 6: VDP1 and the sprite layer — the BIOS logo

- [ ] Command table walk: jump, call, return, skip, end; the system and user clip,
      local coordinates.
- [ ] Normal, scaled and distorted sprites; polygons, polylines, lines; every colour
      mode; Gouraud; replace, shadow, half-luminance, half-transparency; mesh; end codes;
      pre-clipping.
- [ ] Quads drawn as runs of lines, as the hardware does (the overdraw and the gaps
      match).
- [ ] Framebuffer swap and erase modes (manual, automatic, one-cycle); 8- and 16-bit
      framebuffers; the draw-end interrupt.
- [ ] VDP2's sprite layer: sprite data types, priority and colour calculation per sprite.
- [ ] With the BIOS: the Saturn logo and the system menu.
- [ ] **Fit checkpoint 2** recorded.

<a id="gate-7"></a>

## Gate 7: SCSP and the sound CPU — the BIOS chime

- [ ] `mot_68000` runs from sound RAM; SNDON/SNDOFF start and stop it.
- [ ] 32 slots: 8/16-bit PCM, loops, the envelope, LFO, FM through the slot ring, the
      mix and pan.
- [ ] DSP: the 128-step program against a reference model, its ring buffer in sound RAM.
- [ ] Timers A/B/C, interrupts to the 68000 and the SCU, the SCSP DMA.
- [ ] With the BIOS: the startup sound, recorded as WAV and compared to a reference
      recording (correlation, as for the TurboDuo's `Exile`).

<a id="gate-8"></a>

## Gate 8: VDP2 complete

- [ ] RBG0 and RBG1: rotation parameter tables, coefficient tables (per line and per
      pixel), over-area modes.
- [ ] Line and vertical cell scroll, mosaic, special priority and colour calculation,
      windows W0/W1 and the sprite window, line colour screen, shadow, colour offset.
- [ ] High resolution (640/704), exclusive modes, interlace.
- [ ] VRAM cycle-pattern registers decide which fetches happen, as on hardware.
- [ ] **Fit checkpoint 3** recorded.

<a id="gate-9"></a>

## Gate 9: SMPC peripherals, RTC, backup RAM

- [ ] INTBACK with the standard pad on ports 1 and 2 (status and peripheral data,
      continue/break); the reset button; NMI.
- [ ] RTC (SETTIME, read back through INTBACK), SMEM.
- [ ] Backup RAM kept between power cycles (on the SD card or reloaded into DDR).
- [ ] `zedboard_usb_pad` mapped to the Saturn pad, C and Z included.

<a id="gate-10"></a>

## Gate 10: CD block, disc on an SD card

- [ ] `sw/ss_disc_image.py` (from the TurboDuo's image tool): CUE/BIN to a raw SD
      image with a TOC header.
- [ ] Host interface: HIRQ and its mask, CR1-CR4, the data port, SCU DMA from it.
- [ ] CD-block firmware (per D2): status, hardware info, TOC, session, init, play,
      seek, subcode; buffers, partitions and filters; get/delete sector data; the
      file-system commands (change and read directory, file info, read file);
      authentication answered as a genuine disc.
- [ ] 1× and 2× sector pace from the SD card; CD audio into the SCSP's EXTS input.
- [ ] With the BIOS: the CD player plays an audio-only image built from a game disc's
      CD-DA tracks (D5); a homebrew disc boots.

<a id="gate-11"></a>

## Gate 11: Board image — the BIOS and a homebrew disc

- [ ] The board top for the board chosen in D1: DDR map, video out, the codec at
      44.1 kHz, PmodSD, USB pad, OLED status.
- [ ] Timing met with no critical warnings; resources recorded in the board README.
- [ ] On the board: the BIOS logo and chime, the system menu with the pad, a homebrew
      disc from the SD card. **Hardware Verified.**

<a id="gate-12"></a>

## Gate 12: Commercial discs and the cartridge port

- [ ] The user's discs boot to their title screens; a compatibility list in the README.
- [ ] Cartridge port: 1 MB and 4 MB RAM carts (in DDR), the backup memory cart.

<a id="gate-13"></a>

## Gate 13: Timing accuracy

- [ ] Bus contention between the two SH-2s, the SCU DMA and the VDPs at cycle level.
- [ ] VDP1 draw time per command (games that depend on draw-end timing).
- [ ] SH-2 cache-miss and on-chip module timing; SCSP and 68000 timing.
- [ ] Games on the compatibility list that hang or glitch for timing reasons fixed.
