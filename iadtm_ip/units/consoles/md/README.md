# Sega Mega Drive / Genesis FPGA Target

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../ISSUES.md) (`FEAT-047`).

**Status:** Gate 6 done (2026-12-06): `md` boots self-written cartridges with the 68000
at MCLK/7, reads 3- and 6-button pads, runs the Z80 at MCLK/15 with its RAM, the bank
window into 68000 space, BUSREQ/RESET and the YM2612's timers, and has the VDP's ports,
registers, FIFO, VRAM, CRAM and VSRAM, H32/H40 raster timing with access slots, its
V-, H- and Z80 interrupts, and planes A and B, the window, every scroll mode, sprites
with their limits, masking and flags, and shadow/highlight drawn to RGB. Twelve benches
pass. Gate 7 (DMA) is next.

**Platform:** ZedBoard (`XC7Z020`), with cartridge ROM in the PS DDR through the shared
`zedboard_ps7_hp0` port the PS1 and SNES images use. See the [ZedBoard
README](../../../../iadtm_fpga/xilinx/zedboard_xc7z020/README.md).

This document defines a staged architecture for a Mega Drive / Genesis console core,
top module `md`, built from existing IADTM IP first: `mot_68000` and `zil_z80` from the
Neo Geo, the YM2610 FM engine (`ng_fm`) as the base of the YM2612, and the SN76489
(`sms_psg`) from the SMS. The one large new block is the VDP (315-5313).

## Goals

1. Build a simulation-verified `md` core that runs self-written test ROMs, then
   homebrew, then user-supplied cartridge images.
2. Reuse [`mot_68000`](../../cpu/mot_68000/README.md),
   [`zil_z80`](../../cpu/zil_z80/README.md), [`ng_fm`](../ng/README.md) and
   [`sms_psg`](../sms/README.md) rather than writing new CPUs or sound chips.
3. Keep one master clock domain (53.693175 MHz NTSC), with clock enables for every
   slower clock, so the 68000, Z80, VDP and YM2612 keep the real console's ratios.
4. Decompose work into gates so software-visible behavior can be validated early.
5. Commit no commercial game image. No BIOS is needed: the core models a console
   without TMSS (an early model 1), which boots the cartridge directly.

**In scope:** NTSC timing (262 lines, H32 and H40, V28), standard cartridges up to
4 MB, battery SRAM at `$200000`, 3- and 6-button pads, H and V interrupts, all three
VDP DMA kinds, interlace mode 2, shadow/highlight.

**Deferred:** PAL timing and V30 (the master clock, line count and version register
change; planned as a follow-on to Gate 9), TMSS, the SMS Mode 4 compatibility mode,
the SSF2 mapper (`$A130F3-$A130FF`, cartridges over 4 MB), EEPROM saves, the
serial/extension port, the Sega CD and the 32X.

## Reuse Inventory

| Genesis part | Existing IP | Remaining work |
| --- | --- | --- |
| 68000 at MCLK/7 (7.67 MHz) | `iadtm_ip/units/cpu/mot_68000/hdl/mot_68000.sv` | None since Gate 0: `i_ce` runs it from the master clock (see [Clocking](#clocking)). |
| Z80 at MCLK/15 (3.58 MHz) | `iadtm_ip/units/cpu/zil_z80/hdl/z80.sv` | It has `i_ce`, as `ng` and `sms` use it. `/BUSRQ` needed a fix (rev 1.4, Gate 3): no system had driven it before. |
| YM2612 (OPN2) | `ng/hdl/ng_fm.sv`, timers in `ng/hdl/ng_ym2610.sv`, `make fm_ref_check` against ymfm | Six channels instead of four, the channel 6 DAC (`$2A`/`$2B`), the multiplexed 9-bit output and its distortion, no SSG or ADPCM. |
| SN76489 PSG (in the VDP) | `sms/hdl/sms_psg.sv` | Clocked at MCLK/15; mixed with the FM output. |
| Z80 sound-CPU pattern | `ng/hdl/ng_zmc.sv`, `ng_gate3_tb` | A different map, the serial bank register and the 68000 bus window. |
| Memories | `simple_dual_port_memory`, `true_dual_port_memory` | |
| Board video | ZedBoard TG16 and SNES line-doubled VGA | 320 x 224 doubled to 640 x 448 inside 640 x 480. |
| Board audio | ZedBoard TG16/SNES/PS1 ADAU1761 path | |
| Cartridge loading | ZedBoard SNES PmodSD loader into the PS DDR | |
| Test ROM toolchains | `mot_68000`'s vasm, SDCC's `sdasz80`, `ng/sw/ihx2hex.py` | |

## New Modules

| Module | Purpose | Gate | Size |
| --- | --- | --- | --- |
| `md` | System board: CPUs, clock enables, work RAM, device ports | 1 | S |
| `md_clkgen` | Enables from the master clock: the 68000's two bus states per MCLK/7 (3 and 4 clocks apart), Z80 and PSG /15, FM /7, pixel /10 (H32) or /8 (H40, /10 during horizontal sync, so both modes have 3,420-clock lines) | 1 | S |
| `md_cpu_map` | 68000 decode, mirroring, `/DTACK`, read mux, interrupt acknowledge | 1 | S |
| `md_io` | Version register, the three controller ports (data and control), 3- and 6-button pad protocol on TH | 2 | S |
| `md_irq` | Interrupt flags, enables and the `/IPL` encoder (the VDP's interrupt side; `md_vdp` drives it from Gate 4) | 2 | S |
| `md_zbus` | Z80 decode, 8 KiB RAM, the bank register, the `$8000-$FFFF` window into 68000 space, BUSREQ/RESET from the 68000 side, and bus arbitration both ways | 3 | M |
| `md_vdp` | The 315-5313: ports, registers, FIFO, memories, timing, interrupts, HV counter (Gate 4); planes A and B, the window, scroll modes, priority, backdrop and RGB (Gate 5); sprites, the SAT cache, limits, masking, collision and overflow, shadow/highlight (Gate 6). One module: the renderer shares its registers and VRAM's second port | 4-6 | L |
| `md_vdp_dma` | 68000-to-VDP DMA (taking the 68000 bus), VRAM fill, VRAM copy; access-slot timing | 7 | L |
| `md_ym2612` | OPN2: register port and timers (Gate 3); FM from `ng_fm`, DAC and output stage (Gate 8) | 3, 8 | M |
| `md_cart` | ROM request port, SRAM and its `$A130F1` enable | 9 | S |

## Clocking

One 53.693175 MHz master clock (MCLK) drives everything; slower parts run on clock
enables. `mot_68000`'s `i_clk` is one bus state, half a CPU clock, so the 68000 at MCLK/7
takes `i_ce` twice every 7 master clocks, 3 and 4 apart, the uneven phases of the real
chip's clock. `zil_z80` takes one enable per T-state, every 15 master clocks.

Every `mot_68000` register loads only when `i_ce` is high, so its register-to-register
paths take a 3-cycle multicycle constraint. They need it: the core fails 53.69 MHz on the
XC7Z020 as a single-cycle design (-8.29 ns, about 37 MHz) and meets it with the
constraint (+28.96 ns); see the [`mot_68000` README](../../cpu/mot_68000/README.md#clock-enable).

## Memory Maps

### 68000

| Address | Device |
| --- | --- |
| `$000000-$3FFFFF` | Cartridge ROM (SRAM at `$200000` when enabled) |
| `$400000-$7FFFFF` | Expansion (Sega CD); no device, open bus |
| `$A00000-$A0FFFF` | Z80 space, when the 68000 holds BUSREQ |
| `$A10000-$A1001F` | I/O: version `$A10001`, data `$A10003/5/7`, control `$A10009/B/D`, serial registers |
| `$A11000` | Memory mode (no effect on a cartridge console) |
| `$A11100` | Z80 BUSREQ (write) and bus-granted status (read) |
| `$A11200` | Z80 RESET |
| `$A130F1` | SRAM enable and write protect |
| `$C00000-$C0001F` | VDP: data `$C00000/2`, control `$C00004/6`, HV counter `$C00008`, PSG `$C00011` |
| `$E00000-$FFFFFF` | 64 KiB work RAM, mirrored |

Interrupts: external level 2, H-interrupt level 4, V-interrupt level 6, autovectored.

### Z80

| Address | Device |
| --- | --- |
| `$0000-$1FFF` | 8 KiB RAM, mirrored at `$2000-$3FFF` |
| `$4000-$4003` | YM2612 |
| `$6000` | Bank register: each write shifts bit 0 into a 9-bit register giving A15-A23 |
| `$7F00-$7F1F` | VDP (PSG at `$7F11`) |
| `$8000-$FFFF` | 32 KiB window into 68000 space; each access holds the 68000 off the bus |

The Z80 takes the VDP's V-interrupt on `/INT` (mode 1, `$38`).

## VDP Scope

- **Memories:** 64 KiB VRAM, 64 words of 9-bit CRAM, 40 words of 10-bit VSRAM, 24
  registers.
- **Ports:** two-word command protocol on the control port (code and address, the
  pending-write latch), register writes, a 4-entry write FIFO, and a read prefetch.
  Status bits: FIFO empty and full, V-interrupt pending, sprite overflow and collision,
  odd frame, V-blank, H-blank, DMA busy, PAL.
- **Timing:** H32 and H40, 262 lines, V28, interlace modes 1 and 2, the H-interrupt
  counter, V-interrupt, the HV counter and its latch. Access slots per line decide how
  fast the FIFO drains and DMA runs, so model them from Gate 4 on rather than adding them
  in Gate 7.
- **Layers:** planes A and B (32/64/128-cell sizes), the window, full-screen, 16-pixel
  column and per-line horizontal scroll, full and 16-pixel column vertical scroll,
  tile priority, backdrop.
- **Sprites:** the linked sprite list, 80 sprites a frame in H40 (64 in H32), 20 on a
  line in H40 (16 in H32), 320 sprite pixels a line in H40 (256 in H32), the sprite
  masking rule (x = 0), collision and overflow flags.
- **Colour:** shadow/highlight, 9-bit CRAM through the ladder levels to RGB.
- **DMA:** 68000-to-VRAM/CRAM/VSRAM (the VDP takes the bus with `/BR`), VRAM fill, and
  VRAM copy.

## Staged Design Gates

| Gate | Work | Relative size | Status |
| --- | --- | --- | --- |
| 0 | Prerequisites: `mot_68000` clock enable | M | **Done** (2026-12-06) |
| 1 | Skeleton, clocks, 68000 memory map | S | **Done** (2026-12-06) |
| 2 | I/O, pads, interrupts | S | **Done** (2026-12-06) |
| 3 | Z80 subsystem without sound | M | **Done** (2026-12-06) |
| 4 | VDP ports, registers, memories, raster timing | M | **Done** (2026-12-06) |
| 5 | VDP planes, window, scroll, video output | L | **Done** (2026-12-06) |
| 6 | Sprites, priority, shadow/highlight | L | **Done** (2026-12-06) |
| 7 | VDP DMA and access-slot timing | L | Not started |
| 8 | YM2612 and PSG sound | M | Not started |
| 9 | Cartridge SRAM and compatibility against a reference | M | Not started |
| 10 | ZedBoard image | L | Not started |

The sizes are rough judgments relative to one another, not time estimates. Gates 3 and 4
can run in parallel once Gate 2 is done, and Gate 8 can start after Gate 3.

## Gate Definitions

Define Gate 0 as the prerequisites gate. Add a clock-enable input to `mot_68000` so it
runs at MCLK/7 inside the 53.69 MHz domain, with `i_ce` tied high reproducing today's
behavior exactly. Success criteria: `make regression` in `mot_68000` passes with the
enable tied high and with it pulsing at /7, `make gate13`'s 1,606 cycle cases measure the
same counts in enabled clocks, and the `ng` benches still pass.

Gate 0 results (2026-12-06): `i_ce` gates all 26 sequential blocks of the core. `make regression`
passes with it tied high, every bus-state count unchanged. `make ce_check`, now part of
`make regression`, reruns the sw/ suite (MCL68 included) and the 1,606 Gate 13 cases at
`CE_PERIOD=7` (enables 3 and 4 clocks apart), and every count matches. A register with
its enable removed fails it. With the core's enable tied high, 19 of the 20 `ng` benches
pass (`ng_tb` and Gates 2, 4, 5 and 7 among them); `ng_gate3_tb` was not run, because
the host had no SDCC to assemble its Z80 program, and the others ran with the idle Z80
image (`di; halt`) written by hand.
Vivado places and routes the core on the XC7Z020 at 53.693 MHz with 28.96 ns of slack
under a 3-cycle multicycle constraint.

Define Gate 1 as the skeleton gate: `md`, `md_clkgen` and `md_cpu_map`, with work RAM and
a behavioral ROM model (as `ng_rom_model`), the Makefile, filelist and `verilator_all`.
Success criteria: a self-written ROM reaches its pass PC from the reset vector, reads and
writes work RAM by byte and word, and every region above is checked for decode, mirroring
and `/DTACK` timing.

Gate 1 results (2026-12-06): `make verilator_all` runs three benches, and all pass.

- `md_clkgen_tb` checks the enables out of reset and over 2,100 master clocks: 600
  68000 bus states 3 and 4 clocks apart, 300 FM, 140 Z80 and 140 PSG enables, their
  alignment, and a reset mid-run.
- `md_cpu_map_tb` drives `md_cpu_map` with bus cycles timed as the 68000's, on its
  enables. It covers 4,481 cycles: every 64 KiB page at 12 offsets, both sides of 36
  region edges, the mirrors, ready delays of 0 to 9 bus states for each region, and
  interrupt acknowledge (`/VPA`, no `/DTACK`). It checks each cycle against a reference
  decoder (`hvl/md_map_ref.svh`).
- `md_tb` runs `sw/md_gate1.s` on the whole board. The ROM checks work RAM by word,
  byte and long word (stack and MOVEM), its mirrors, the cartridge, every device region,
  unmapped space, and a sweep of cartridge and device ready delays. It reaches its pass PC
  after 1,055 bus cycles (41,766 master clocks). The bench checks every one of those
  cycles against the reference decoder as well. It checks that `/AS` stays low for 5 + 2 ×
  waits bus states, where a ready delay of d bus states (d > 2) costs (d − 1) / 2 waits.
  It also checks that the 68000's bus never moves after a master clock without an enable.

Breaking the map shows the benches catch faults. Unmapped reads returning `$FFFE` fail
`map_decode` and the ROM's test 11. A `/DTACK` that ignores its ready input fails
`map_ready`.

Decode choices for later gates to revisit:

- **Unmapped space** reads `$FFFF` and ignores writes. Real hardware returns open bus or
  locks up on some addresses, and Gate 9 compatibility work may need either.
- **`$A11000-$A112FF`** decodes the memory-mode, BUSREQ and RESET registers on A9-A8,
  each mirrored through its 256 bytes. Everything else in `$A11300-$A12FFF` is unmapped.
- **The VDP** answers only at `$C00000-$C0001F`. The real chip's mirrors through
  `$DFFFFF` (with A5-A7 low) are left for Gate 4.
- **Interrupt acknowledge** always autovectors through `/VPA`.

Define Gate 2 as the I/O gate: the version register (NTSC, no expansion unit), the
controller data and control registers, the 3-button pad, the 6-button pad with its TH
pulse counter and timeout, and the 68000 interrupt priority encoder with stand-in H and V
requests. Success criteria: register-level directed tests and a ROM reading both pad
types.

Gate 2 results (2026-12-06): `md_io` and `md_irq` are in `md`. `md` serves the I/O region
itself, with no wait, and `md_cpu_map` is unchanged. Until Gate 4, the V and H requests and
the three enables are ports of `md`. Three new benches pass, and so do the three from
Gate 1:

- `md_io_tb` checks every register's reset value and byte-lane writes, and data-port
  reads mixing outputs and pins on all three ports. It checks the 3-button pad for every
  button and random sets. For the 6-button pad it checks the eight reads of the TH
  sequence, the restart on the fifth fall, and the timeout (with a 300-clock timeout for
  speed). It also checks ports with no pad and the TH interrupt, which fires only on a
  falling input with its enable set.
- `md_irq_tb` checks every combination of flags and enables. It checks that a flag set
  while its source is disabled interrupts when enabled, that each acknowledge clears
  only its own level, and 20,000 random clocks against a reference model.
- `md_gate2_tb` runs `sw/md_gate2.s` with a 3-button pad on port 1 and a 6-button pad on
  port 2, both set from the program through a bench port.
  - The program reads the version (`$A0`), 20 button sets on the 3-button pad, and the
    full TH sequence for 12 sets on the 6-button pad, waiting out the real 1.5 ms timeout
    between them. It reads ports with no pad, and takes the interrupts: V under the mask,
    V before H, H masked at level 4, a V flag latched while disabled, and the TH
    interrupt from a light-gun stand-in on port 2.
  - The bench checks that every acknowledge cycle names the level on `/IPL`, ends on
    `/VPA`, and comes in the expected order (6, 6, 4, 4, 6, 2). It also checks that every
    I/O cycle runs with no wait and never reaches the device port.
  - The run takes 2.0 million master clocks.

The I/O changed the Gate 1 ROM's test 7, which now reads the real registers instead of
the stand-in's tags.

Breaking the encoder or the pad shows the benches catch faults:
- An acknowledge of level 4 that clears level 6 fails `irq_ack` and `g2_iack`.
- Putting H above V fails `irq_priority` and `g2_iack`. The program's own log can't see
  this, because V preempts the H handler before it logs.
- A 6-button pad that never shows MODE, X, Y and Z fails `io_pad6` and the program's test 3.

Choices for later gates to revisit:

- **Pad latency.** The pins follow TH at once, and the 6-button phase one master clock
  later. A real pad takes on the order of a microsecond, so a game that reads too soon
  after moving TH sees the old value on the console. Gate 9 may need that delay.
- **Serial registers** are storage only: no serial link, and RxData and the status bits
  read 0.
- **The version register** is a parameter, `VERSION` = `$A0` (export, NTSC, no expansion
  unit, no TMSS). A Japanese console is `$20`.
- **The TH interrupt** fires on any port whose TH is an input with control bit 7 set. On
  the console it goes through the VDP's IE2, as here.

Define Gate 3 as the Z80 gate: `md_zbus`, its RAM, BUSREQ and RESET from the 68000, the
bank register, the 68000 window with bus arbitration, and a YM2612 register file with
working timers (`ng_ym2610`'s). Success criteria: a 68000 and Z80 round-trip ROM, the Z80
reading 68000 ROM through every tested bank, and the 68000's stall measured during those
accesses.

Gate 3 results (2026-12-06): `zil_z80`, `md_zbus` and `md_ym2612` are in `md`, which now
serves Z80 space (`$A00000`) and the Z80 control registers (`$A11000-$A112FF`) itself;
the device port carries only the VDP and the TIME region. For a window access `md_zbus`
becomes a 68000 bus master: it raises `/BR`, waits for `/BG` with the 68000 off the bus
and its `/AS` high, asserts `/BGACK`, runs one byte cycle (function code 5, `/UDS` for an
even address, `/LDS` for an odd one), and holds the Z80 on `/WAIT` until `/DTACK`. `md`
muxes the map's bus inputs between the two masters. Two new benches pass, and so do the
six from Gates 1 and 2:

- `md_ym2612_tb` checks the timers with the clock enable at MCLK/7 as on the board: for
  timer A at N = 1023, 1020, 1000 and 768 and timer B at N = 255 and 252, the first flag
  within one count of its period and every later period exact (1,008 master clocks a
  count for A, 16,128 for B). It also checks the enables, the flag resets, stopping, the
  status at all four addresses, and that part II writes miss the timers.
- `md_gate3_tb` runs `sw/md_gate3.s`, which loads `sw/md_gate3_z80.asm` into Z80 RAM and
  drives it through a mailbox.
  - The programs check the control registers out of reset, Z80 RAM from the 68000, the
    Z80 reading through the window for 17 banks (each bank bit alone, the top of the
    cartridge, two alternating patterns, work RAM, I/O, the VDP and Z80 space) against
    the 68000's own reads, the Z80 writing work RAM and the PSG, the Z80 running both
    YM2612 timers, the 68000 running timer A through Z80 space, a round trip through
    Z80 RAM, and a Z80 reset in mid-run.
  - The bench checks that every window access becomes exactly one 68000 cycle at the
    address its own bank model predicts, with the right direction, byte strobe and data;
    that the Z80 makes no memory cycle while it gives `/BUSAK`; and the timer periods.
  - It measures the stall. Each window access holds the 68000 off its bus for 33 to 64
    master clocks (47.1 on average), and the Z80 on `/WAIT` for 30 to 60 (43.1). The
    spread is where the request lands in the 68000's bus cycle.

Gate 3 found a fault in `zil_z80`: a `/BUSRQ` arriving in the middle of a bus cycle cut
the cycle short and issued its strobes again after the release, so the write-only bank
register shifted twice and the Z80 ran off into the window. The core now grants BUSAK
only at the end of a bus cycle (`zil_z80` rev 1.4, with a new mid-cycle test in
`z80_tb`). The Mega Drive is the first system to drive `/BUSRQ`.

`md_zbus` returns read data from the address alone, not gated by `/MREQ` and `/RD`:
`zil_z80` drops the strobes of a fetch after T2 but samples the data at the clock
enable that ends it (as `ng_zmc` does).

The Gate 1 ROM changed: test 6 now checks the real Z80 RAM, YM2612, bank register and an
unmapped Z80 address; test 8 checks BUSREQ and RESET; test 12 uses the TIME region in
place of Z80 space for the device-port stand-in; and the pattern check moved to
`$001000`, since the image grew past `$000800`.

The Z80 program is assembled by `sw/z80asm.py`, a small two-pass Z80 assembler for the
subset these test programs use, since the host has no SDCC (`sdasz80`) or other Z80
assembler.

Breaking the window shows the benches catch faults:
- Shifting the bank register the wrong way fails `g3_window` (the bank against the
  bench's model).
- Swapping `/UDS` and `/LDS` fails `g3_window` (the strobes), and the program hangs in
  test 4.
- Granting `/BUSAK` without waiting for the end of the bus cycle fails `z80_tb`'s
  mid-cycle test, but not `md_gate3_tb`: none of its BUSREQs lands on a cycle where a
  repeat shows. The bank-write failure that found the fault came from an earlier
  version of the programs.

Choices for later gates to revisit:

- **The window reaches everything:** work RAM, I/O, the VDP and Z80 space itself, as the
  bench exercises. On the console a Z80 access to Z80 space through the window, or to
  work RAM, locks up or misbehaves; here it just works. Gate 9 may need the lock-up for
  compatibility, but no known game depends on it.
- **The YM2612 is never busy:** status bit 7 reads 0. Gate 8 adds the busy time.
- **Z80 RAM is dual-port,** so the 68000 can read and write it without holding BUSREQ;
  on the console that corrupts the Z80's access or the 68000's. Games are expected to
  take the bus first, so this only hides game bugs.
- **BUSREQ status:** D8 reads 0 when the bus is granted, that is BUSREQ is set and the
  Z80 gives `/BUSAK` or is held in reset. Other bits read open bus on the console; here
  they read 0.

Define Gate 4 as the VDP register gate: the ports, command protocol, FIFO, VRAM, CRAM and
VSRAM, the 24 registers, H32/H40 line timing with access slots, the H-interrupt counter,
V-interrupt (to the 68000 and the Z80) and the HV counter. Success criteria: directed
tests for each register and memory, and line, frame and interrupt timing measured in
master clocks for H32 and H40.

Gate 4 results (2026-12-06): `md_vdp` is in `md`, which now serves the VDP region
itself. `md_vdp` drives `md_irq`'s V and H requests and enables, the Z80's `/INT`, and
takes md_io's TH interrupt as its HV latch strobe; the device port keeps only `/TIME`.
`md` gains pixel-enable, sync, display-enable and line-mode outputs for Gate 5, and the
PSG write port for Gate 8. The module's header gives the model in full:

- **Ports:** the two-word command protocol as Genesis Plus GX models it (a register
  write also loads CD1-CD0 and A13-A0; the pending flag clears on a status read or a
  data access), a 4-entry write FIFO the 68000 waits on only when full, and a read
  prefetch a data read waits on (after the FIFO drains).
- **Memories:** 64 KiB VRAM in block RAM (port B free for the renderer), 64 9-bit CRAM
  colours and 40 11-bit VSRAM entries in registers.
- **Raster:** the real H counter jumps ($127 to $1D2 in H32, $16C to $1C9 in H40) and V
  counter jump ($0EA to $1E5); MCLK/10 pixels in H32, MCLK/8 in H40 with 30 at MCLK/10
  in sync, so every line is 3,420 MCLK and every frame 896,040 (262 lines).
- **Access slots:** one per two pixels; external slots a line 16 (H32) and 18 (H40)
  active, 167 and 205 blanked, the counts the console's DMA rates give. A VRAM word takes
  two slots (the VRAM port is byte-wide), a CRAM or VSRAM word one. The positions within
  the line are this model's; Gate 7 refines them against the DMA timing.
- **Interrupts:** V-interrupt at line 224, the Z80's `/INT` low for that line, the
  H-interrupt counter decremented off lines 0-224 and reloaded off the others.

Two new benches pass, and so do the eight from Gates 1-3:

- `md_vdp_tb` drives `md_vdp` through `md_cpu_map`'s handshake. It checks every register,
  the command protocol, VRAM (increments 2, 1, $80 and 0, odd addresses, the wrap, byte
  writes, the 8-bit read, then all 64 KiB against a model), CRAM and VSRAM, and the read
  wait. With the FIFO kept full it counts pops a line: 16 and 18 CRAM words active (8
  and 9 VRAM), 167 and 205 blanked (84 and 103 VRAM). Against tables written in the
  bench it checks the H sequence of a line, every pixel's width, 3,420 MCLK lines, the V
  sequence, 896,040 MCLK frames, the blanking flags' edges, the slot counts of every
  line, the V-interrupt's position, the Z80 `/INT`'s width, the H-interrupt lines for
  register 10 = 0, 3, 150 and 255 (225, 56, 1 and 0 a frame), the HV counter and latch,
  both interlace modes, the line-mode switch and the PSG port.
- `md_gate4_tb` runs `sw/md_gate4.s`, which checks VRAM, CRAM and VSRAM through the
  ports, fills the FIFO on an active line and sees FULL then EMPTY, takes V-interrupts,
  counts H-interrupts a frame (7 in H40 with register 10 = 31, 2 in H32 with 99), loads
  `sw/md_gate4_z80.asm` and counts the Z80's interrupts (three in three frames), has the
  Z80 read the V counter and status through the window, and writes the PSG from both
  CPUs. The bench measures at md's pins: 2,076 H32 and 1,653 H40 lines of 3,420 MCLK and
  12 frames of 896,040 MCLK. It checks that every acknowledge follows a request (14 V,
  29 H), that the Z80 acknowledges each `/INT` once, that a data write waits only with
  the FIFO full (the longest wait 318 MCLK), and 4,457 HV reads against the counters.
  The run takes 12.8 million master clocks.

The internal VDP changed the earlier benches. The Gate 1 ROM's test 10 now checks the
real ports, and md_tb lets VDP data-port cycles wait. The Gate 2 ROM takes its V- and
H-interrupts from the VDP (register 10 = 150 for one H-interrupt a frame), with the
same acknowledge order, 6, 6, 4, 4, 6, 2; its bench port keeps only the light gun.

The Gate 4 Z80 program found that a Z80 handler which enables interrupts again within
the line retakes `/INT` (it is level-sensitive and low for 228 Z80 clocks), as on the
console; the program's handler waits the line out.

Breaking the VDP shows the benches catch faults:
- Dropping one H40 external slot fails `vdp_slots` and `vdp_fifo` (17 words a line).
- Stopping the H-interrupt counter at line 223 fails `vdp_hint` (224 a frame).
- Writing VRAM at odd addresses unswapped fails `vdp_vram` and the Gate 4 ROM's test 3.
- A FIFO that never fills (the 68000 never waits) fails `vdp_vram` and test 6.

Choices for later gates to revisit:

- **Slot positions** are a model: the counts a line are the console's, the places are
  not, and the line before the display (where the console fetches line 0's sprites) is
  blanked here. Gate 7 refines them.
- **Interlace** changes the V counter's form and toggles the odd flag, but each field
  stays 262 lines; the console adds a line to alternate fields.
- **Reads** give 0 where the console gives the FIFO's next word (CRAM and VSRAM spare
  bits, the 8-bit read's high byte) and the status's top six bits are always 001101.
- **Not modelled:** Mode 4, PAL and V30, 128 KiB VRAM, the debug register, DMA (Gate 7;
  a command with CD5 set runs as a port access) and the sprite flags (Gate 6, done).

Define Gate 5 as the plane gate: planes A and B, the window, every scroll mode, tile
priority, the backdrop, and RGB with syncs. Success criteria: self-written ROMs draw test
screens in H32 and H40, and the frames match a Python model of the VDP pixel for pixel.

Gate 5 results (2026-12-06): `md_vdp` draws planes A and B and the window, and `md`
gains RGB outputs (`o_r`, `o_g`, `o_b`, 4 bits each, twice the CRAM value so Gate 6's
shadow and highlight levels fit); `o_de` is now the picture area (lines 0-223, the
width) whether or not the display is enabled. The module's header gives the model in
full:

- **When a line is drawn:** a tile engine on VRAM's second port draws line y into two
  line buffers (A, holding plane A or the window, and B) from the V step to y, about
  760 MCLK before the line's first pixel, from register and VSRAM values taken at that
  step. That is the instant Genesis Plus GX draws a line at, so a raster change made in
  the H-interrupt that comes with the step shows from the next line. Drawing takes at
  most 1,164 MCLK of the 3,420 a line, in column order, staying ahead of the display.
- **Planes:** for each 16-pixel column (-1 to 15 or 19), plane B's two tiles, plane A's
  two (skipping window pixels) and the window's two where the column is window. Full,
  per-cell, per-line and the prohibited mode-01 H scroll; full and 2-cell V scroll,
  with the column left of the plane's first taking VSRAM 38 AND 39 in H40 (0 in H32);
  plane sizes and the prohibited settings by Genesis Plus GX's tables; the window on
  any side, and the window bug (plane A's partial column after a left window takes the
  next column's name entry).
- **Output:** each pixel is composed as it is shown (A high, B high, A low, B low, the
  backdrop) and looked up in CRAM then, so CRAM writes show from the next pixel; the
  left column blank and a disabled display show the backdrop.

Bench and test screens:
- `sw/md_gate5_gen.py` (self-written) makes five screens from a seeded generator, with
  random tiles (a quarter of their pixels transparent), name entries with every
  priority, palette and flip, colours, scroll tables and VSRAM. It writes them as an
  include for `sw/md_gate5.s` and draws each frame with its own reference, which works
  pixel by pixel from the header's rules and shares no code with the RTL's tile engine;
  a reference read of VRAM no screen wrote is an error.
- The screens: H32 64x32 with full scroll; H40 64x64 with per-line H scroll, 2-cell V
  scroll and the left column blank; H40 128x32 with per-cell H scroll and a left window
  (the window bug); H32 32x64 with mode-01 H scroll, 2-cell V scroll, a right window
  and window lines from 160; H40 with the prohibited width $02, window lines 0-23, and
  a raster split: the H-interrupt after line 110 changes plane A's table, the backdrop,
  the H scroll table, the plane size (to $21, the prohibited row mask) and VSRAM 0 for
  line 112 on, and the one after line 221 turns the display off for line 223.
- `md_gate5_tb` runs the ROM, captures `md`'s RGB pins for the frame after each screen
  asks, and compares all 57,344 (H32) or 71,680 (H40) pixels with the reference: all
  five frames match. It also checks that every pixel shown was drawn for its own line
  (1.3 million pixels) and that the raster screen's split writes reach the VDP before
  the V step they are for. It runs 17.8 million MCLK.

Breaking the renderer shows the bench catches faults (each fails `g5_frames` unless
noted):
- No window bug: frame 2. The left column's V scroll forced to 0: frame 1.
- B's high priority over A's: frame 0. The backdrop read live, not at the V step:
  frame 4 at line 111.
- Row mask $3FF for $2FF: frame 4 from line 112. A 64-byte row stride for the
  prohibited width: frame 4 from line 0.
- Drawing a line from its first pixel instead of the V step: `g5_ahead`.

Choices for later gates to revisit:

- **Fetch timing** is not the console's: the console fetches each column just before
  it shows and reads VSRAM as it goes, so a mid-line VSRAM write reaches the later
  columns; here registers and VSRAM are taken once at the V step, VRAM is read up to
  about 1,200 MCLK ahead, and CRAM at the pixel. Gate 7's slot refinement and real
  raster-effect ROMs (Gate 9) decide whether to move closer.
- **Prohibited settings** (H scroll mode 01, plane width $02, row mask $2FF, and the
  left column's V scroll) follow Genesis Plus GX's tables as this project understands
  them, not a check on hardware.
- **Not modelled:** interlace mode 2's double-height tiles (drawn as normal), the
  palette-select bit (register 0 bit 2), the border colour outside the picture (RGB is
  0 there), and a change of H32/H40 between the V step and the line.

Define Gate 6 as the sprite gate: the sprite list walk, per-line and per-frame limits,
masking, collision and overflow, priority against the planes, and shadow/highlight.
Success criteria: directed frames for each feature, including over-limit lines, matching
the model.

Gate 6 results (2026-12-06): `md_vdp` draws sprites and shadow/highlight, and its
status shows the sprite overflow and collision flags. The module's header gives the
model in full; it follows Genesis Plus GX's:

- **One engine, three jobs a line:** from the V step to line y, the line's sprites
  into a sprite line buffer, then its planes (as in Gate 5), then line y + 1's sprite
  list. Sprites go first so the planes, drawn column by column, still stay ahead of
  the display; the worst line (40 sprite cells, a window, an 80-entry walk) needs about
  2,100 of the 3,420 MCLK, and the longest line in the tests took 1,545.
- **The list:** the links from entry 0, at most 80 entries in H40 (64 in H32), ending at
  link 0 or a link past the last; the first 20 (16) sprites on the line, a further one
  setting the overflow flag. Y, size and link come from the SAT cache, which only VRAM
  writes into the table as it stands at the time update; name and X come from VRAM.
- **The draw:** list order, the first opaque pixel at an x keeps it (a later one there
  sets the collision flag); the X = 0 mask after a sprite at another X or after a line
  that reached the dot limit; the dot limit of 40 (32) cells, counting sprites not
  drawn, cutting the sprite that reaches it.
- **Compose:** sprite high, A high, B high, sprite low, A low, B low, backdrop. With
  shadow/highlight, the planes are shadowed unless A or B has priority there, colour 63
  shadows and colour 62 highlights what is under it, colour 14 of palettes 0-2 stays
  normal, and other sprite pixels are normal when high priority or over an unshadowed
  pixel. The levels are c, 2c and c + 7.
- **A fix the bench found:** a status read cleared the sprite flags at its strobe, but
  the 68000 takes the data at the end of the cycle, so it always read them clear; the
  status now shows them as they were at the strobe until the cycle ends.

Bench and test screens:
- `sw/md_gate6_gen.py` (self-written) makes five screens, imports `md_gate5_gen`'s plane
  reference, and draws the sprites with its own: it builds each line's list and draws it
  line by line in list order, sharing no code with the RTL's state machine. It also
  works out the flags each frame sets.
- The screens: H40 with 50 sprites of every size, flip, palette and priority, off every
  edge; H32 with 18 sprites on one line, the dot limit (a sprite cut, then the X = 0 mask
  on the next line), the mask after a sprite at another X and its absence when first, a
  chain ending at a link past entry 63, and no collision; H40 shadow/highlight; H40 with
  the SAT moved after it was written, a link loop only the walk and line limits end, and
  the worst-case line; H32 shadow/highlight with a right window and the left column
  blank.
- `md_gate6_tb` compares all five frames with the reference (they match), checks that
  the line's sprites and planes were drawn before each pixel shows (989,000 pixels), and
  that the 68000's status reads see each flag set on some screen and clear on another;
  the ROM fails if the flags over a frame differ from the generator's. It runs 13.3
  million MCLK.

Breaking the sprite engine shows the bench catches faults (each fails `g6_frames`):
- No X = 0 mask after a dot-limited line: frame 1 at line 108.
- A later sprite pixel replacing an earlier one: frame 0.
- The SAT cache taking writes outside the table: frame 3.
- A 21st (17th) sprite on a line: frame 1 at line 40.
- No cut at the dot limit: frame 1 at line 100 (the first try missed it, as the cut
  cell was off the screen; the cut sprite is now placed at the left).
- Colour 14 of palettes 0-2 shadowed like other colours: frame 2.
- Vflip by XOR (wrong for 24-pixel sprites): frame 0.

Choices for later gates to revisit:

- **The walk limit** ends the link loop on screen 3, but no test tells 80 entries from
  81.
- **Timing:** the list for line t is built during line t - 1 from VRAM and the cache
  as they are then, and the sprites' patterns are read as line t is drawn; the console
  reads them in its own slots. The overflow flag is set by the sprite count only, not
  by the dot limit, and collisions count on-screen pixels only.
- **Not modelled:** interlace mode 2's sprites (Y has 10 bits there), and the
  display-disabled line not updating the list (here it is built either way).

Define Gate 7 as the DMA gate: 68000-to-VDP DMA holding the 68000 off the bus, VRAM fill
and VRAM copy, with FIFO and DMA rates set by the access slots, active and blanked.
Success criteria: transfers checked word for word, and transfer lengths and 68000 stall
times measured against the slot model.

Define Gate 8 as the sound gate: `md_ym2612` from `ng_fm` (six channels, the DAC, the
output stage) and `sms_psg`, mixed to one signed stereo output. Success criteria: directed
tests, then the FM compared sample for sample with ymfm's YM2612 engine through a variant
of `make fm_ref_check`.

Define Gate 9 as the compatibility gate: `md_cart` with SRAM, then public homebrew and
test ROMs, then user-supplied images. Success criteria: frame hashes and audio match a
reference emulator over a fixed input script, and every commercial title tested is
recorded in a results table with its known failures. Check the reference emulator's
license before building it into a harness.

Define Gate 10 as the board gate: `iadtm_fpga/xilinx/zedboard_xc7z020/md`, cartridge ROM
loaded from the PmodSD into the PS DDR, VGA, ADAU1761 audio, and pads on the buttons and
switches. Success criteria: timing closure at 53.69 MHz, then a ROM running on the board.

## Board Notes (ZedBoard)

- **Block RAM:** VRAM (64 KiB), work RAM (64 KiB), Z80 RAM (8 KiB), CRAM, VSRAM and the
  line buffers come to about 36 of the 140 RAMB36. Small homebrew ROMs could also go in
  block RAM, as the TG16's HuCards do; cartridges up to 4 MB need the PS DDR.
- **Clock:** the master clock is 53.693175 MHz from an MMCM on the 100 MHz `GCLK`; Gate
  10 records the frequency the MMCM actually gives.
- **68000 timing:** the core needs a 3-cycle multicycle constraint on its
  register-to-register paths (see [Clocking](#clocking)), scoped to its registers.
  `i_ce` itself reaches every register in the core and must meet one cycle; Vivado
  will replicate its driver.
- **DDR latency:** the 68000 sees cartridge ROM through `/DTACK`, so the PS DDR's
  latency appears as wait states unless the cartridge port has a cache or prefetch, as
  `ps1_ddr` does for the SPU. A real cartridge answers with no wait states.

## Risks

1. **VDP timing fidelity** decides compatibility more than anything else: DMA bandwidth,
   FIFO stalls, and register writes in the middle of a line.
2. **The DDR cartridge path** must look like zero-wait ROM to the 68000 (see Board
   Notes).

## Files

| Path | Contents |
| --- | --- |
| `hdl/md.sv` | System board: clock enables, `mot_68000`, `md_cpu_map`, work RAM, `md_io`, `md_irq`, `zil_z80`, `md_zbus`, `md_ym2612`, `md_vdp`, the `/TIME` port |
| `hdl/md_clkgen.sv` | Clock enables from the master clock |
| `hdl/md_cpu_map.sv` | 68000 decode, mirrors, `/DTACK`, `/VPA`, read mux |
| `hdl/md_io.sv` | Version, controller and serial registers; 3- and 6-button pads; TH interrupt |
| `hdl/md_irq.sv` | V, H and external interrupt flags and the `/IPL` encoder |
| `hdl/md_zbus.sv` | Z80 decode and RAM, bank register and window (a 68000 bus master), BUSREQ and RESET |
| `hdl/md_ym2612.sv` | YM2612 register port and timers |
| `hdl/md_vdp.sv` | VDP: ports, registers, FIFO, prefetch, VRAM, CRAM, VSRAM, raster timing and access slots, interrupts, HV counter, planes, window and RGB |
| `hvl/md_tb.sv` | Gate 1 system bench: runs a cartridge image (`+ROM=<hex>`) and checks every bus cycle |
| `hvl/md_gate2_tb.sv` | Gate 2 system bench: pads, interrupts and acknowledge cycles |
| `hvl/md_gate3_tb.sv` | Gate 3 system bench: the Z80, the window and its stall, BUSREQ, YM2612 timers |
| `hvl/md_gate4_tb.sv` | Gate 4 system bench: the raster at md's pins, interrupts, VDP bus cycles, PSG |
| `hvl/md_gate5_tb.sv` | Gate 5 system bench: frames at md's RGB pins against the reference, the tile engine ahead of the display, raster splits |
| `hvl/md_gate6_tb.sv` | Gate 6 system bench: sprite frames against the reference, sprites and planes drawn before they show, the status's sprite flags |
| `hvl/md_vdp_tb.sv` | `md_vdp` bench: registers, memories, FIFO and slots, raster timing, interrupts |
| `hvl/md_ym2612_tb.sv` | `md_ym2612` timer bench |
| `hvl/md_io_tb.sv` | `md_io` bench |
| `hvl/md_irq_tb.sv` | `md_irq` bench |
| `hvl/md_cpu_map_tb.sv` | `md_cpu_map` bench |
| `hvl/md_clkgen_tb.sv` | `md_clkgen` bench |
| `hvl/md_map_ref.svh` | Reference decoder shared by the two map benches |
| `hvl/md_rom_model.sv` | Behavioral cartridge: the image, then a pattern word at every address up to 4 MiB |
| `sw/md_gate1.s` | Gate 1 test cartridge (vasm) |
| `sw/md_gate2.s` | Gate 2 test cartridge (vasm) |
| `sw/md_gate3.s` | Gate 3 test cartridge (vasm); includes the Z80 program |
| `sw/md_gate3_z80.asm` | Gate 3 Z80 program |
| `sw/md_gate4.s` | Gate 4 test cartridge (vasm); includes the Z80 program |
| `sw/md_gate4_z80.asm` | Gate 4 Z80 program |
| `sw/md_gate5.s` | Gate 5 test cartridge (vasm); includes the generator's screens |
| `sw/md_gate5_gen.py` | Gate 5 screens and reference frames (`sw/out/md_gate5_data.inc`, `md_gate5_frame<n>.hex`, and a PNG of each to look at) |
| `sw/md_gate6.s` | Gate 6 test cartridge (vasm); includes the generator's screens and checks the sprite flags |
| `sw/md_gate6_gen.py` | Gate 6 screens, reference frames and flags (`sw/out/md_gate6_data.inc`, `md_gate6_frame<n>.hex` and PNGs) |
| `sw/z80asm.py` | Two-pass Z80 assembler for the test programs: `z80asm.py src.asm out.bin [listing]` |
| `inc/md_filelist.mk` | Sources and bench tops |

## Quick Start

```sh
cd iadtm_ip/units/consoles/md
make verilator_all       # assemble the test ROMs, build and run the twelve benches
make verilator_all MD_TOPS=md_cpu_map   # one bench
make clean
```

The `mot_68000` build uses one C++ job (`VERILATOR_BUILD_JOBS=1`); a clean run of all
twelve takes about six and a half minutes.
