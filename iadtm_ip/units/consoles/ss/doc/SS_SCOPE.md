# Sega Saturn — Scope, Decisions and Budgets

What was decided when the Saturn core (`FEAT-082`) was scoped on 2026-12-11, kept up to
date since: what the machine contains, what the repository reuses, the decisions, where
the memories go, whether it fits, and the risks. The gates are in
[SS_GATES.md](SS_GATES.md); how the RTL works is in [SS_HARDWARE.md](SS_HARDWARE.md).

Figures marked *estimate* are not measured; they are replaced with build numbers at each
[fit checkpoint](#fit-checkpoints).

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

From Sega's SCU User's Manual (ST-97-R5), figures 1.3 and 1.5. Every address not listed is
shaded there as "can't be accessed"; `ss_map` gives it no device, and `ss` answers such an
access at once with 0. There are no mirrors.

| Address | Device |
| --- | --- |
| `0x0000_0000`-`0x0007_FFFF` | BIOS ROM (512 KB) |
| `0x0010_0000`-`0x0010_007F` | SMPC registers |
| `0x0018_0000`-`0x0018_FFFF` | Backup RAM (32 KB, odd bytes) |
| `0x0020_0000`-`0x002F_FFFF` | WRAM-L (1 MB) |
| `0x0100_0000`-`0x0100_0003` | MINIT: a write raises the slave's FRT input capture |
| `0x0180_0000`-`0x0180_0003` | SINIT: a write raises the master's FRT input capture |
| `0x0200_0000`-`0x03FF_FFFF` | A-bus CS0: cartridge (32 MB) |
| `0x0400_0000`-`0x04FF_FFFF` | A-bus CS1: cartridge (16 MB) |
| `0x0500_0000`-`0x057F_FFFF` | A-bus dummy area |
| `0x0580_0000`-`0x058F_FFFF` | A-bus CS2: CD block |
| `0x05A0_0000`-`0x05B0_0EE3` | Sound region: sound RAM (`0x05A0_0000`-`0x05A7_FFFF` in `ss_map`) and SCSP registers (`0x05B0_0000`-`0x05B0_0EE3`) |
| `0x05C0_0000`-`0x05CB_FFFF` | VDP1 VRAM (`0x05C0_0000`-`0x05C7_FFFF` in `ss_map`) and framebuffer (`0x05C8_0000`-`0x05CB_FFFF`) |
| `0x05D0_0000`-`0x05D0_0017` | VDP1 registers |
| `0x05E0_0000`-`0x05E7_FFFF` | VDP2 VRAM (512 KB) |
| `0x05F0_0000`-`0x05F0_0FFF` | VDP2 colour RAM (4 KB) |
| `0x05F8_0000`-`0x05F8_011F` | VDP2 registers |
| `0x05FE_0000`-`0x05FE_00CF` | SCU registers |
| `0x0600_0000`-`0x060F_FFFF` | WRAM-H (1 MB) |

Bit 29 selects cache-through (`0x2xxx_xxxx`); `0x4xxx_xxxx` is the cache purge area,
`0x6xxx_xxxx` the address array, `0xCxxx_xxxx` the data array, `0xFFFF_FE00` up the on-chip
modules. The splits inside the sound and VDP1 regions are to be checked against the SCSP
and VDP1 manuals (Gates 7 and 6).

## 2. What the repository already has

| Need | Reuse | Notes |
| --- | --- | --- |
| 68EC000 sound CPU | `mot_68000` | `FEAT-054`: all 317,500 SingleStepTests pass since rev 1.44. Sound drivers rarely take address errors. The 68EC000's 16-bit bus mode is the 68000's |
| Memories in the Zynq DDR | `zedboard_ps7_hp0.sv`, `tcl/ps7_program.tcl`, the PS1's `EXT_MEM` and the TurboDuo's cached DDR cart | Same flow: xsdb `ps7_init`, then the bitstream, then the BIOS written into DDR |
| Disc on an SD card | TurboDuo `tg16_sd_disc` + `sw/tg16_cart_image.py`; PS1 Gate 8 CD-ROM on an SD card | The raw SD image with a TOC header made from CUE/BIN. Saturn discs are a Mode 1 data track plus CD-DA tracks, the same shape. `chdman` (installed) extracts CHDs |
| 44.1 kHz audio | `adau1761_out` PLL mode (TurboDuo) | The SCSP's native rate, so no resampling |
| Controller | `zedboard_usb_pad` (SNES-style USB pad in JC) | The Saturn pad has A B C X Y Z L R Start. The SNES-style pad lacks two face buttons, so C and Z need a mapping |
| Video out | The PS1/SNES ZedBoard video path (VGA, Sipeed DVI in JD) | The Saturn's dot clocks differ by mode; output through a line or frame buffer at a fixed pixel clock |
| Board status | `zedboard_oled_text` | SD, disc, CD block and DDR state, as on the TurboDuo |
| CPU verification method | The PS1's trace comparison (`ps1_mips_ref.py`: RTL vs a reference interpreter, instruction, register-write and store traces) | `sh2_ref.py`, built the same way for `hit_sh2` |
| Small soft CPU for the CD block's firmware | `mips32_1` (GCC available: `mips-linux-gnu-gcc`) | If D2 picks our own CD-block firmware |

**SH toolchain:** `sh-elf` GCC 15.3.0 with newlib in `/NAS/tools/sh-elf` (built at Gate 0 by
`/NAS/tools/src/sh-elf/build.sh`). The 68000 side can use the installed `m68k-neogeo-elf` GCC or vasm.

## 3. Decisions

Proposed at scoping. **Confirmed** rows were decided by the user on 2026-12-11; the rest are open until Gate 0.

| # | Decision | Choice | Why |
| --- | --- | --- | --- |
| D1 | Target board | **Confirmed: ZedBoard first**, with fit checkpoints; the QMTECH EP4CGX150 if the checkpoints say it won't fit. **Confirmed again after fit checkpoint 1 (2026-12-14): the ZedBoard**, with the savings and fallbacks of [section 5](#fit-checkpoints). **Confirmed again during Gate 7 (2026-12-24): the ZedBoard, with the first fallback taken (D4: the CD block's firmware on the ARM)**. **Amended later that day:** the CD block goes on the [QMTECH XC7K325T](../../../../../iadtm_fpga/xilinx/qmtech_xc7k325t/README.md) (Kintex-7, on order), which takes over from the ZedBoard; the ZedBoard carries on with the gates before the discs. **Changed (2026-12-27, the user): the Saturn moves to the XC7K325T now**, for every open gate; its ZedBoard build is removed ([record](../../../../../iadtm_fpga/xilinx/qmtech_xc7k325t/ss/doc/SS_ZEDBOARD.md)) | All the reused board pieces (DDR, SD, codec, USB pad, OLED) are on the ZedBoard. The fit is uncertain ([section 5](#5-fit-budget-estimate)) |
| D2 | CD block | **Confirmed: our own CD-block firmware**, written from the documented host command set, with sector movement and CD audio in RTL. **Amended (2026-12-24, D4):** the firmware on the Zynq's ARM; **amended back the same day (the user): the firmware runs on `mips32_1` in the FPGA**, as first planned | Low-level needs the SH-1 firmware ROM (copyrighted, not in hand) and an SH-1 core. ISO 9660 and buffer management are easier as firmware than as state machines. `hit_sh2` with an SH-1 mode would keep the low-level route open |
| D3 | SMPC | Proposed: **high-level**: the command set (MSHON, SSHON/SSHOFF, SNDON/SNDOFF, CDON/CDOFF, SYSRES, CKCHG320/352, INTBACK, SETTIME, SETSMEM, NMIREQ, RESENAB/RESDISA) in RTL | Its MCU firmware is a mask ROM. Every emulator does it this way |
| D4 | Zynq ARM | **Not used (the user, 2026-12-24): the CD block's firmware runs on `mips32_1` in the FPGA**, and the discs (Gate 10) wait for the XC7K325T board. This replaces the choice made earlier that day, the firmware on the ARM | The XC7K325T that takes over from the ZedBoard has no ARM, so firmware written for one would have to be moved. The reason for the ARM was the ZedBoard's fit at Gate 7 step 1 (83% of the LUTs, 95% of the slices, 8,861 LUTs left), which cannot take `mips32_1` (8,912 LUTs without its FPU, out of context) besides the SCSP and VDP2. On the XC7K325T the core is about 4% of the 203,800 LUTs. The host interface and the sector and CD-audio movement stay in RTL (estimated 1,000-2,000 LUTs) |
| D5 | Test content | **Confirmed:** the user has a Saturn BIOS and game discs and will supply the dumps (paths asked for when a gate needs them). No audio CD: Gate 10's CD-player check uses an audio-only image made from a game disc's CD-DA tracks. Never commit any of them | As for the PS1 and TurboDuo |
| D6 | Out of scope | PAL timing, the MPEG/Video CD card, the Saturn modem, keyboard/mouse/analog pad, the Saturn link cable | Can be added later |
| D7 | SH-2 clocking | **Confirmed (2026-12-13): one fabric clock, `i_ce` for the SH-2s**: the fabric at least twice the SH-2 clock (57.27 MHz at fit checkpoint 1), `i_ce_sys` marking the SH-2's clocks (every second fabric clock at 28.6364 MHz, a little less often at 26.8465), and `hit_sh2`'s paths constrained to two fabric clocks. The bus holds what it gives an SH-2 until an `i_ce` clock | A single-clock SH-2 makes only about 28.8 MHz (a cache hit feeds MAC in one clock), so its own clock domain would gain nothing and add crossings and a clock switch for CKCHG320/352. `make sh2_trace_ce` checks the cores with idle clocks between `i_ce` pulses ([Gate 2](SS_GATES.md#gate-2)). Checked on the board (2026-12-14): one `hit_sh2` at 57.23 MHz passes eight directed programs on the ZedBoard. `i_ce` may enable registers, but must not enter logic at the head of a two-clock path (the smoke test found one such path). **Amended (2026-12-16, Gate 3 step 4):** holding an input until an `i_ce` clock makes the SH-2 capture the right value, but its path still has one clock when it changes on the clock before. The first whole-console ZedBoard build failed that way (-8.6 ns: the SMPC's SYSRES into the slave's MAC). So every SH-2 input now changes only on `i_ce_sys` clocks: `ss_cbus` passes the bus's answer on through `r_m_ready`/`r_m_rdat`, and `ss` registers the resets, NMI, FTI, IRL and the vector answer. Their paths into an SH-2 are then two-clock too. Out of an SH-2, `ss_cbus` drives `o_req` from its registers only, so a device acts on an SH-2's outputs two clocks after they change; and `hit_sh2` accumulates a MAC a clock after its operand's MA (invisible to programs). Cost: one system clock per C-bus cycle and per input change. Timing then met on the ZedBoard (+0.052 ns) |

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
| CD block (`mips32_1` + sector/audio RTL) + SMPC | 10,200-11,200: `mips32_1` 8,912 (**measured** out of context, no FPU), the SMPC 299 (**measured** at Gate 7), the RTL 1,000-2,000. The estimate was 4,000-6,000 |
| DDR ports and caches, SD, video out, audio, USB, OLED | 4,000-6,000 |
| **Total** | **63,800-84,800** (57,600-79,600 before `mips32_1` was counted as measured) |

The XC7Z020 has 53,200 LUTs. **Whether it fits is the largest risk in the scope**, so
it is measured early rather than discovered at Gate 11. After checkpoint 1 even the low
end of the total is over it. On the XC7K325T (203,800 LUTs, 445 block RAM tiles) the total is
31-42% of the LUTs.

<a id="fit-checkpoints"></a>

### Fit checkpoints

Synthesise for the ZedBoard after Gates 2, 6 and 8, record the numbers here, and decide
D1 again at each one:

| Checkpoint | Contents | LUTs | Block RAM | Decision |
| --- | --- | --- | --- | --- |
| After Gate 2 (2026-12-13) | 2 × `hit_sh2`, out of context | 21,591 (40.6%) | 0 (caches in LUT RAM) | ZedBoard (the user, 2026-12-14), though the total estimate is now 57,600-79,600 LUTs: the savings below come first, then the fallbacks |
| After Gate 6 (2026-12-21) | + SCU, VDP1, VDP2 basics: the whole ZedBoard image, placed and routed | 33,837 (63.6%); slices 79.1%, registers 14,252 (13.4%), DSP 15 | 133 of 140 tiles (95.0%) | ZedBoard stays: timing met at 57.23 MHz. Block RAM is now the tighter limit, with 7 tiles left for the SCSP and the rest of VDP2 |
| During Gate 7 (step 1, 2026-12-23) | + `mot_68000` running from sound RAM ([SS_GATE7.md](SS_GATE7.md#step-1-the-sound-cpu)); the SCSP is still a register file | 44,339 (83.3%); slices 95.4%, registers 17,719 (16.7%), DSP 17 | 133 of 140 | Timing met at 57.23 MHz with the 68000's paths at two clocks. 8,861 LUTs and 618 slices are left for the SCSP's slots and DSP, the rest of VDP2 and the CD block. The user (2026-12-24): the ZedBoard stays, with the CD block's firmware on the ARM (D4; later that day changed to `mips32_1` on the XC7K325T). Per block (routed): the SH-2s 10,871 and 10,844, the SCSP 9,100, VDP1 3,827, the SCU 3,147, VDP2 2,463, the SMPC 299, the CD block 84 |
| After Gate 8 (checkpoint 3, 2026-12-27) | + SCSP, full VDP2: the whole XC7K325T image, a trial build for the XC7K160T | 66,548 (32.7% of the XC7K325T's); registers 33,413, DSP 38 | 267 of 445 tiles (60.0%), 128 of them the copy of VDP1's framebuffers | Timing met at 57.23 MHz (setup 0.622 ns, hold 0.008 ns). The XC7K325T stays: 178 tiles are left for the CD block |

Savings found at checkpoint 1: the caches in block RAM (about 1,000 LUTs a core) and a
smaller DMAC (1,564 LUTs a core now).

Fallbacks, in order: move the CD-block firmware to the Zynq ARM (D4; taken on 2026-12-24 and
withdrawn that day); share one SH-2 datapath between master and slave at twice the clock; move
to the QMTECH EP4CGX150; a larger FPGA board. The larger board is the XC7K325T, and the
Saturn moved to it on 2026-12-27 (D1): the budget is now 203,800 LUTs and 445 block RAM tiles.

## 6. Risks

| Risk | Effect | Response |
| --- | --- | --- |
| Logic or block RAM doesn't fit the XC7Z020 | No ZedBoard image | Fit checkpoints; the fallbacks above |
| The XC7K325T board is late, or its memory port is slow | No board checks at all since 2026-12-27 | Every gate's RTL can be simulated without a board; the port's latency is measured first there (Gate 4 of the board); the last ZedBoard build can still be made from git |
| DDR latency on SH-2 cache misses and VDP1 accesses | Games run slow or out of sync | Measure the HP-port latency early (Gate 3); run the fabric at 2-4× the Saturn clock; caches and write combining. Measured 2026-12-16 (Gate 3 step 4): a read 13-27 fabric clocks to its first beat (mean 14.15, 247 ns, about 6.6 SH-2 clocks), burst beats back to back, a write 8 clocks |
| Two CPUs and timing-sensitive software | Games that race the slave CPU, SCU DMA or VDP1 hang | Accept "boots and plays" before cycle accuracy; a dedicated gate for timing (13) |
| VDP2 is large and only partly documented | Missing effects | Sega's VDP2 manual is the only source; where it is silent, a test program of our own on the user's console settles the question, and the answer is recorded in `SS_HARDWARE.md` |
| No SH-2 conformance suite known | CPU bugs found late in games | Trace comparison against our own `sh2_ref.py`, as for the PS1; search for public SH-2 test ROMs at Gate 1 |
| BIOS and discs can't be in the repository | Boot gates need the user's images | Test programs and a test disc of our own for everything before Gate 12; the user's images are read from paths outside the repository |
| SNES-style pad lacks two buttons | C and Z need a mapping | Map at Gate 9 |

Only Sega's and Hitachi's documents and our own models and programs are used: no
emulator, SDK or other project's source is read, copied or run (see
[SS_GATES.md](SS_GATES.md#evidence)).
