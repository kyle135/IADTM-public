# Neo Geo FPGA Target

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../ISSUES.md) (`FEAT-038`).

**Platform:** QMTECH Cyclone IV GX `EP4CGX150DF27I7` through a target-local Quartus 18.0
flow, after simulation is complete. See the [board
README](../../../../iadtm_fpga/altera/cyclone_iv/qmtech_ep4cgx150/README.md).

This document defines a staged top-level architecture for a Neo Geo AES console target,
top module `ng`, using existing IADTM IP first and then adding the Neo Geo memory map,
I/O, LSPC video, cartridge bus and YM2610 sound. Gates 1-5 are in place: the 68000
boots a self-written system ROM on `ng`, through `ng_clkgen` and the full CPU memory map
in `ng_cpu_map`, with work RAM and behavioral ROM models; `ng_io` gives it the joypads,
status registers and system latches, `ng_irq` its three interrupt levels, and
`ng_watchdog` resets the system when software stops kicking it. The Z80 runs its own
program from the M ROM through `ng_zmc`'s bank windows, talks to the 68000 through the
command and reply latches, and takes timer interrupts from `ng_ym2610`, which has the
YM2610's registers and timers but no sound yet. `ng_lspc` gives the 68000 the LSPC
registers, 68 KiB of VRAM, the raster counter and the V-blank and timer interrupts,
and `ng_palette` the two palette banks. `ng_fix` draws the fix layer from the S ROM and
`ng_vout` turns it into RGB with syncs, so `ng` shows a text screen. In Gate 8, under
way, `ng_ssg` gives the YM2610 its SSG (three tone channels, noise and the envelope)
`ng_adpcma` its six ADPCM-A channels, played from the V ROM, `ng_adpcmb` its
variable-rate ADPCM-B channel, and `ng_fm` its four FM channels of four operators.
Every later device is a port of `ng` that a bench stands in for.

## Goals

1. Build a simulation-verified `ng` core that boots the open-source ngdevkit BIOS and runs
   its examples.
2. Reuse [`mot_68000`](../../cpu/mot_68000/README.md),
   [`zil_z80`](../../cpu/zil_z80/README.md), and the existing memory, SDRAM and VGA IP.
3. Keep one master clock domain, with clock enables for everything slower.
4. Decompose work into gates so software-visible behavior can be validated early.
5. Commit no commercial BIOS or game image.

**In scope:** AES behavior, standard cartridges (P, S, M, C and V ROMs) and P ROM banking.

**Deferred:** MVS-only hardware (backup RAM, RTC, coin and cabinet I/O, multi-slot),
memory cards, Neo Geo CD, and encrypted or protected cartridges (NEO-CMC, NEO-SMA,
NEO-PVC).

## Quick Start

Run the benches. This assembles the 68000 programs `sw/ng_gate1.s`, `sw/ng_gate2.s`
`sw/ng_gate3.s`, `sw/ng_gate4.s`, `sw/ng_gate5.s` and `sw/ng_gate7.s` with the `mot_68000` vasm, and the Z80 programs
`sw/ng_gate3_z80.s` and `sw/ng_idle_z80.s` with SDCC's `sdasz80`, into `sw/out/`. It
then builds and runs all 20 benches, with Questa (`make questa_all`, the default) or
Verilator (`make verilator_all`): the system benches `ng_tb`
(Gate 1), `ng_gate2_tb`, `ng_gate3_tb`, `ng_gate4_tb`, `ng_gate5_tb` and `ng_gate7_tb`, and the unit
benches `ng_clkgen_tb`, `ng_cpu_map_tb`, `ng_io_tb`, `ng_irq_tb`, `ng_watchdog_tb`,
`ng_zmc_tb`, `ng_ym2610_tb`, `ng_ssg_tb`, `ng_adpcma_tb`, `ng_adpcmb_tb`, `ng_fm_tb`,
`ng_snd_mix_tb`, `ng_lspc_tb` and `ng_palette_tb`. Builds use one C++ job unless `VERILATOR_BUILD_JOBS`
says otherwise; the first 17 took 531 s from clean on 2026-11-24, and `ng_fm_tb` adds
about 22 s of simulation; on 2026-12-06 a rebuild of all 19 after a bench change
took 237 s. `make questa_all` (Questa 2021.1) compiles once and runs the 20 benches in
371 s from clean on 2026-12-06, the longest `ng_gate4_tb` at 62 s. With `tools.mk`'s
`-voptargs=+acc`, Questa 2021.1 can give X and Z bits for a size cast applied straight to
`$urandom` or `$urandom_range` (`8'($urandom)`) inside a task or as an argument, so the
benches cast a wrapper, `urand()`, or use `$urandom_range` uncast.
`sw/ng_gate5_gen.py`, `sw/ng_ssg_gen.py`, `sw/ng_adpcma_gen.py`, `sw/ng_adpcmb_gen.py`,
`sw/ng_fm_gen.py` and `sw/ng_snd_mix_gen.py` write the Gate 5 pictures and data and the
SSG, ADPCM-A, ADPCM-B, FM and mix references into `sw/out/` first.

`make fm_ref_check YMFM=<dir>` compares `ng_fm` with
[ymfm](https://github.com/aaronsgiles/ymfm) (BSD-3-Clause, not stored here; `<dir>` is
a copy of its repository): for each seed in `FM_SEEDS` (default 1 2 3) it writes a new
script with `sw/ng_fm_gen.py`, plays it on ymfm's OPNA engine through
`sw/ng_fm_ref.cpp`, checks that the Python model's samples equal ymfm's, and runs
`ng_fm_tb` against ymfm's samples. It compiles and runs that third-party source.

`make bios_boot_check NGDEVKIT=<dir>` boots ngdevkit's open BIOS, `nullbios` (LGPL-3.0,
not stored here; `<dir>` is an ngdevkit tree with `nullbios/rom/aes-bios.bin` built, see
Software Setup), in `ng_boot_tb` with `sw/ng_boot_cart.s` as the cartridge, in Questa.
It byte-swaps the image into `sw/out/nullbios/`, which git ignores. It took 30 s on
2026-12-06. It is not one of the 22 benches, as it needs the outside image.

`make examples_check NGDEVKIT=<dir> NGEX=<dir>` boots two ngdevkit examples through
`nullbios` in `ng_cart_tb` (Questa): `01-helloworld` and `02-sprite`, built in `<dir>`, an
ngdevkit-examples tree (see Software Setup). `make cart_check NGDEVKIT=<dir>
CART=<prefix>` does the same for any cartridge whose ROM files ngdevkit's layout names
(`<prefix>-p1.p1`, `-s1.s1`, `-m1.m1`, `-c1.c1`, `-c2.c2`, `-v1.v1`, and `-p2.p2` if there
is one); `CART_ARGS` adds the bench's plusargs. Each run converts the images into
`sw/out/cart/<name>/` and writes there every frame from reset as `frame_<n>.ppm`, the
sound as `frame_snd.txt` and the Z80's YM2610 writes as `frame_ym.txt`. Each example
took about a minute on 2026-12-06.

`make mame_check NGDEVKIT=<dir> CART=<prefix> MAME=<mame>` (Gate 9) runs a cartridge in
`ng_cart_tb` and in MAME 0.242's `aes` driver with the same BIOS and input script
(`FRAMES`, default 12; P1's buttons `JOY`, hex, held from the end of frame `JOY_FRAME`),
and requires ng's frames to equal MAME's and its sound to follow MAME's (see the Gate 9
decisions). An example of 12 frames took 3-4 minutes on 2026-12-07, one of 40 about 10.

```bash
cd iadtm_ip/units/consoles/ng
make questa_all                             # all 22 benches in Questa; each prints PASS
make verilator_all                          # the same 22 benches in Verilator
make sw                                     # only assemble the test ROMs
make fm_ref_check YMFM=<ymfm checkout>      # ng_fm against ymfm, three seeds
make bios_boot_check NGDEVKIT=<ngdevkit>    # nullbios boots a test cartridge (Questa)
make examples_check NGDEVKIT=<ngdevkit> NGEX=<ngdevkit-examples>  # two examples (Questa)
make mame_check NGDEVKIT=<ngdevkit> CART=<rom prefix> MAME=<mame> [JOY=10 JOY_FRAME=4 FRAMES=40]
./obj_dir_ng/Vng_tb +SROM=<words.hex> +PROM=<words.hex> +MROM=<bytes.hex>  # other images
```

These commands check the Gate 0 prerequisites:

```bash
cd iadtm_ip/units/cpu/zil_z80
make isa_check                              # documented instruction families, CE_DIV 1 and 6
make zex_check ZEX_IMAGE=<path/to/zexdoc.com>  # third-party exerciser; slow

cd ../mot_68000
make regression                             # must pass before Gate 1 starts
```

## Reuse Inventory

### Existing IP we can use now

- CPU:
  - `iadtm_ip/units/cpu/mot_68000/hdl/mot_68000.sv`
  - `iadtm_ip/units/cpu/zil_z80/hdl/z80.sv`
- Memory primitives:
  - `iadtm_ip/units/memory/simple_dual_port_memory/hdl/simple_dual_port_memory.sv`
  - `iadtm_ip/units/memory/true_dual_port_memory/hdl/true_dual_port_memory.sv`
- External memory:
  - `iadtm_ip/units/peripheral/sdram/hdl/sdram_256m16_controller.sv`
  - `iadtm_ip/units/peripheral/sdram/hdl/sdram_512m16_controller.sv`
- Video output path:
  - `iadtm_ip/units/display/vga/hdl/vga_syn_counters.sv`

### Implemented Neo Geo-specific modules

| File | Module | Purpose | Gate |
| --- | --- | --- | --- |
| `hdl/ng.sv` | `ng` | System board: `mot_68000` on the master clock, clock enables, map, 64 KiB work RAM (`simple_dual_port_memory`); ROM and later-device ports | 1 |
| `hdl/ng_clkgen.sv` | `ng_clkgen` | One mod-12 phase counter giving the YM (/3), pixel (/4) and Z80 (/6) enables | 1 |
| `hdl/ng_cpu_map.sv` | `ng_cpu_map` | Region decode and mirroring, `/DTACK` wait states, read mux, IACK `/VPA`, vector latch | 1 |
| `hdl/ng_io.sv` | `ng_io` | Joypads, `REG_STATUS_A`/`B`, `REG_POUTPUT`, `REG_CRDBANK`, the Z80 command strobe and reply, the watchdog kick, and the eight-bit system latch | 2 |
| `hdl/ng_irq.sv` | `ng_irq` | Pending flags for levels 1-3, the priority encoder onto `/IPL`, `REG_IRQACK` | 2 |
| `hdl/ng_watchdog.sv` | `ng_watchdog` | Kick counter; a 32-clock system reset after `PERIOD` clocks without a kick | 2 |
| `hdl/ng_zmc.sv` | `ng_zmc` | Z80 memory decode, the four NEO-ZMC bank windows, the I/O ports, the command and reply latches and the NMI gate | 3 |
| `hdl/ng_ym2610.sv` | `ng_ym2610` | YM2610 port A and B register files, status, timers A and B and `/IRQ`; since Gate 8 the SSG, ADPCM-A, ADPCM-B and FM inside it | 3 |
| `hdl/ng_lspc.sv` | `ng_lspc` | LSPC registers, 64 KiB slow and 4 KiB fast VRAM, raster counters in both line modes, timer, V-blank, auto-animation; a slow VRAM read port (Gate 5) and a fast one (Gate 6) | 4, 6 |
| `hdl/ng_palette.sv` | `ng_palette` | Two palette banks of 4096 colors: a 68000 port with byte lanes and a video read port | 4 |
| `hdl/ng_fix.sv` | `ng_fix` | Fix layer: the map from VRAM `$7000-$74FF` and its tiles from the S ROM, one pixel per pixel clock; one S ROM request a tile row, answered within 29 clocks (Gate 7); the slow VRAM port in one clock of 32, `ng_sprite` in the rest (Gate 6) | 5, 6, 7 |
| `hdl/ng_sprite.sv` | `ng_sprite` | Sprites: the line lists, chaining, vertical shrink by the LO formula, horizontal shrink, wrap, flips, auto-animation, two line buffers; one C ROM request a sprite row, answered within 12 clocks | 6 |
| `hdl/ng_ssg.sv` | `ng_ssg` | YM2610 SSG: three tone channels, 17-bit noise, the 32-step envelope with all 16 shapes, the mixer and a 1.5 dB volume table | 8 |
| `hdl/ng_adpcma.sv` | `ng_adpcma` | YM2610 ADPCM-A: six channels of 4-bit ADPCM from the V ROM at 18.5 kHz, key on and off, levels, pan, end flags | 8 |
| `hdl/ng_adpcmb.sv` | `ng_adpcmb` | YM2610 ADPCM-B: one channel of delta-T ADPCM from its own ROM port at a Delta-N rate, repeat, level, pan, end flag | 8 |
| `hdl/ng_fm.sv`, `hdl/ng_fm_tables.svh` | `ng_fm` | YM2610 FM: four channels of four operators, eight algorithms, feedback, the envelope generator with SSG-EG, the LFO, multi-frequency and CSM; one operator at a time, 154 master clocks a sample. The log-sine and exponent tables are generated from their formulas | 8 |
| `hdl/ng_snd_mix.sv` | `ng_snd_mix` | The board's mix: FM, ADPCM-A and ADPCM-B clamped to 16 bits as on the chip, then the SSG averaged to the FM rate, to signed 16-bit stereo at 55.5 kHz | 8 |
| `hdl/ng_cart.sv` | `ng_cart` | Cartridge side of the 68000 bus: the P ROM bank latch (`$2FFFF0-$2FFFFF`, D2-D0) and a request and acknowledge P ROM port that holds `/DTACK` until the word arrives | 7 |
| `hdl/ng_vout.sv` | `ng_vout` | Backdrop, sprite (Gate 6) and fix pixels through the palette to 8-bit RGB, shadow, syncs and active picture | 5, 6 |
| `hvl/ng_rom_model.sv` | `ng_rom_model` | Behavioral ROM of 16-bit words or bytes (the M ROM, since Gate 3): `$readmemh` image over a pattern, registered read | 1 |
| `hvl/ng_map_ref.svh` | (include) | Reference decode of the memory map table, shared by the benches | 1 |
| `hvl/ng_clkgen_tb.sv` | `ng_clkgen_tb` | Enable rates, spacing, width, phase alignment, reset | 1 |
| `hvl/ng_cpu_map_tb.sv` | `ng_cpu_map_tb` | State-by-state bus cycles over the whole 16 MiB space against the reference | 1 |
| `hvl/ng_tb.sv` | `ng_tb` | System bench: the 68000 runs `sw/ng_gate1.s`; every bus cycle is checked | 1 |
| `hvl/ng_io_tb.sv`, `hvl/ng_irq_tb.sv`, `hvl/ng_watchdog_tb.sv` | | Unit benches against reference models, every clock | 2 |
| `hvl/ng_gate2_tb.sv` | `ng_gate2_tb` | System bench: the 68000 runs `sw/ng_gate2.s` with a 20,000-clock watchdog; I/O, interrupts and the watchdog modeled from the bus | 2 |
| `sw/ng_gate1.s` | | Self-written system ROM: boot, work RAM, every region, every wait setting | 1 |
| `sw/ng_gate2.s` | | Self-written system ROM: I/O registers, interrupt levels, priority, mask, acknowledge and nesting, the watchdog kicked and then firing | 2 |
| `hvl/ng_zmc_tb.sv`, `hvl/ng_ym2610_tb.sv` | | Unit benches: `ng_zmc` against a reference model every clock, its M ROM answering after a random 1-8 clocks (since Gate 7); `ng_ym2610`'s timer periods against the formula | 3 |
| `hvl/ng_gate3_tb.sv` | `ng_gate3_tb` | System bench: both CPUs run their Gate 3 programs; both buses checked against a model of `ng_zmc` | 3 |
| `sw/ng_gate3.s`, `sw/ng_gate3_z80.s` | | Self-written system ROM and M ROM: the Z80's boot checks (RAM, every bank window, YM2610 read-back), round trips, timer IRQs at `$38`, the NMI gate | 3 |
| `sw/ng_idle_z80.s` | | M ROM of the Gate 1 and 2 benches: the Z80 disables interrupts and halts | 3 |
| `sw/ihx2hex.py` | | Intel HEX from `sdldz80` to `$readmemh` bytes | 3 |
| `hvl/ng_lspc_tb.sv`, `hvl/ng_palette_tb.sv` | | Unit benches: the raster of both line modes against the bench's own pixel count, VRAM and the timer against models; the palette banks and both ports | 4 |
| `hvl/ng_gate4_tb.sv` | `ng_gate4_tb` | System bench: VRAM and palette models from the 68000's bus, the raster and interrupts timed in master clocks | 4 |
| `sw/ng_gate4.s` | | Self-written system ROM: VRAM by modulo, the line counter over a frame, V-blank and timer interrupts, auto-animation, palette banks | 4 |
| `hvl/ng_gate5_tb.sv` | `ng_gate5_tb` | System bench: two frames captured from the video outputs and compared pixel for pixel; the syncs checked frame by frame | 5 |
| `hvl/ng_sprite_tb.sv`, `hvl/ng_spr_ref.svh` | `ng_sprite_tb` | Unit bench: the raster, both VRAMs and the C ROM around `ng_sprite`, every active pixel of 12 frames against a reference written from MAME's sprite code (the include, shared with `ng_gate6_tb`) | 6 |
| `hvl/ng_gate6_tb.sv` | `ng_gate6_tb` | System bench: every active pixel's palette index against the fix and sprite references, from the VRAM read out of `ng_lspc` | 6 |
| `sw/ng_gate6.s` | | Self-written system ROM: 128 sprites of random control blocks and a band of fix tiles, then frames with auto-animation running and stopped | 6 |
| `hvl/ng_gate7_tb.sv` | `ng_gate7_tb` | System bench: a 16 MiB P ROM computed from the address, answering each request after 1-16 clocks with ROMWAIT and PWAIT on; requests, banked addresses, `/DTACK` and data checked every cycle | 7 |
| `sw/ng_gate7.s` | | Self-written system ROM: the window after reset, every bank, byte and word latch writes, ignored writes, long, MOVEM and byte reads, the fixed MiB | 7 |
| `hvl/ng_boot_tb.sv` | `ng_boot_tb` | System bench for `make bios_boot_check`: an outside BIOS image (`+SROM`) boots the cartridge (`+PROM`), answered after 1-4 clocks; the reset fetch, the vector switch, the USER calls, the VBlank interrupts and every P ROM read checked | 7 |
| `hvl/ng_cart_tb.sv` | `ng_cart_tb` | System bench for `make cart_check` and `examples_check`: an outside BIOS boots a real cartridge's ROMs, every port answered at random latencies within its budget; every pixel after the hand-off against the fix and sprite references, the frames written out, and P1's buttons held for an input check; since Gate 9 also P2 ROMs, `REG_STATUS_A`, the sound and the Z80's YM2610 writes written out, and `+WATCH` to time a program against MAME | 7, 9 |
| `sw/ng_boot_cart.s` | | Self-written cartridge P ROM: vectors, header and USER; checks SystemInit and Game entry, takes three VBlank interrupts through SYSTEM_IO, and checks FIX_CLEAR and LSP_1ST in VRAM | 7 |
| `hvl/ng_ssg_tb.sv`, `sw/ng_ssg_gen.py` | | SSG unit bench, and the generator of its register-write script and of every expected sample, from its own model | 8 |
| `hvl/ng_adpcma_tb.sv`, `sw/ng_adpcma_gen.py` | | ADPCM-A unit bench, and the generator of its V ROM, register-write script and every expected sample, from its own model | 8 |
| `hvl/ng_adpcmb_tb.sv`, `sw/ng_adpcmb_gen.py` | | ADPCM-B unit bench, and the generator of its ROM, register-write script and every expected sample, from its own model | 8 |
| `hvl/ng_fm_tb.sv`, `sw/ng_fm_gen.py` | | FM unit bench, and the generator of its event script and every expected sample, from its own model | 8 |
| `hvl/ng_snd_mix_tb.sv`, `sw/ng_snd_mix_gen.py` | | Mix unit bench, and the generator of its source events and every expected sample, from its own model | 8 |
| `sw/ng_fm_ref.cpp`, `sw/ng_fm_tables.py` | | `make fm_ref_check`'s harness, which plays the FM script on ymfm; the generator of `hdl/ng_fm_tables.svh` | 8 |
| `sw/ng_gate5.s`, `sw/ng_gate5_gen.py` | | Self-written system ROM that loads a text screen; the generator of its tables, the S ROM (a 5 x 7 font and pattern tiles) and the expected pictures, with its own fix layer decoder | 5 |
| `inc/ng_filelist.mk`, `Makefile` | | File list (with the `mot_68000` and memory sources) and the unit flow | 1 |

### Remaining Neo Geo-specific modules

| Module | Replaces | Gate |
| --- | --- | --- |
| (none) | Every module of the plan exists since Gate 6: the line buffers (NEO-B1) are inside `ng_sprite`, and each ROM's port is in the module that reads it. Gate 10 adds the board's: the SDRAM arbiter, a ROM loader and the scan doubler | 10 |

## Proposed Top Module

- Module name: `ng`
- File: `hdl/ng.sv`
- Board interface: pin-level wrappers live under `iadtm_fpga`, as `consoles/CATEGORY.md`
  requires.

High-level dataflow:

```mermaid
flowchart LR
    CLK[24.167829 MHz master clock] --> DIV[ng_clkgen enables]
    DIV --> CPU[mot_68000]
    DIV --> Z80[z80]
    DIV --> LSPC[ng_lspc]
    DIV --> YM[ng_ym2610]

    CPU --> MAP[ng_cpu_map]
    MAP --> WRAM[64 KiB work RAM]
    MAP --> IO[ng_io]
    MAP --> LSPC
    MAP --> PAL[ng_palette]
    MAP --> CART[ng_cart]
    IO --> IRQ[ng_irq]
    LSPC --> IRQ
    IRQ --> CPU

    IO <--> ZMC[ng_zmc]
    Z80 --> ZMC
    ZMC --> ZRAM[2 KiB Z80 RAM]
    ZMC --> CART
    ZMC --> YM
    YM --> CART

    LSPC --> VRAM[68 KiB VRAM]
    LSPC --> FIX[ng_fix]
    LSPC --> SPR[ng_sprite]
    FIX --> CART
    SPR --> CART
    FIX --> VOUT[ng_vout]
    SPR --> VOUT
    VOUT --> PAL
    PAL --> VIDEO[RGB and sync]
    YM --> AUDIO[Stereo samples]
```

## Clocking Strategy

Everything runs in one master clock domain, with clock enables and no crossings between
the CPUs and video.

| Signal | Rate | Derivation |
| --- | --- | --- |
| Master clock | 24.167829 MHz on AES, 24 MHz on MVS | Crystal; a parameter in `ng_clkgen` |
| 68000 `i_clk` | Master clock | `mot_68000` divides by 2 itself, giving a 12 MHz CPU clock |
| YM2610 enable | 8 MHz | Master / 3 |
| Pixel enable | 6 MHz | Master / 4 |
| Z80 `i_ce` | 4 MHz | Master / 6 |

Video timing is 384 x 264 total and 320 x 224 active, giving 59.60 Hz on AES and 59.19 Hz
on MVS (derived from the clocks above). PAL uses 312 lines. The 15.6 kHz video needs a
scan doubler for VGA at Gate 10.

## Neo Geo CPU Memory Map Contract

Implement this contract in `ng_cpu_map.sv`. Values throughout this document come from the
[NeoGeo Development Wiki](https://wiki.neogeodev.org/).

| Region | Function | Wait states |
| --- | --- | --- |
| `$000000-$0FFFFF` | P ROM fixed bank and vectors; `REG_SWPBIOS` selects BIOS vectors | 0 or 1 (ROMWAIT) |
| `$100000-$1FFFFF` | Work RAM and mirror; `$10F300` up is reserved for the system ROM | 0 |
| `$200000-$2FFFFF` | P ROM window; writes select the bank | 0 to 3 (PWAIT) |
| `$300000-$39FFFF` | Joypads, DIP switches, sound latch, status, outputs | 0 |
| `$3A0000-$3A001F` | System latches: shadow, vectors, fix and palette bank | 0 |
| `$3C0000-$3C000F` | LSPC: VRAM address, data and modulo, mode, timer, IRQ acknowledge | 0 |
| `$400000-$7FFFFF` | Banked palette RAM and mirror | 0 |
| `$800000-$BFFFFF` | Memory card (deferred) | 2 |
| `$C00000-$CFFFFF` | System ROM and mirror | 0 |

### Gate 1 decode decisions

`ng_cpu_map` implements the table above as written. Where the table is silent, it does
this; each is checked by both benches:

- **Unmapped space** (`$3A0020-$3BFFFF`, `$3C0010-$3FFFFF`, `$D00000-$FFFFFF`) answers
  `/DTACK` with no wait, reads `$FFFF` and ignores writes. `/BERR` is never asserted. The
  table gives no mirrors for the system latches or the LSPC, so none are decoded; the
  hardware's wider mirrors, if Gates 2 and 4 need them, change only `ng_cpu_map`.
- **Mirrors** fold on device size: work RAM on A15-A1 (64 KiB), palette on A12-A1 (one
  8 KiB bank; the bank latch is Gate 4), system ROM on A16-A1 (128 KiB). I/O devices get
  A19-A1 and decode their own registers at Gate 2.
- **`REG_SWPBIOS` / `REG_SWPROM`.** The vector latch is in `ng_cpu_map`, since it
  changes the decode. Reset sets it, so the 68000 takes its reset vectors from the system
  ROM. A write to `$3A0003` sets it and `$3A0013` clears it, with either byte lane. While
  it is set, `$000000-$00007F` reads the system ROM with the system ROM's 0 wait states,
  not ROMWAIT. The other system latches stay with `ng_io`.
- **ROMWAIT and PWAIT** are input pins of `ng` (1 bit, 2 bits), as the cartridge drives
  them. ROMWAIT applies to reads and writes of `$000000-$0FFFFF` outside the BIOS vectors.
- **P ROM window.** Until `ng_cart` (Gate 7), `$200000-$2FFFFF` read P ROM bytes
  `$100000-$1FFFFF`, and a write gave the `o_pbank_wr` strobe and nothing else. Since
  Gate 7 the window is banked (see the Gate 7 decisions); after reset it still shows
  `$100000-$1FFFFF`.
- **`$10F300` up** is a software convention for the system ROM. The hardware treats it as
  ordinary RAM, and so does `ng`.
- **Wait states.** One `i_clk` is one bus state, so `/DTACK` asserts after `/AS` has been
  low for 2 + 2 x waits states, and the CPU samples it at the end of S4 plus one whole CPU
  clock per wait. With the real 68000, `/AS` is low for 5 + 2 x waits bus states.
- **Interrupt acknowledge** (FC = 111) gets `/VPA`, for the autovectors Gate 2 uses.

### Gate 2 I/O registers and decisions

`ng_io` answers the IO and SYS selects of `ng_cpu_map`. It models an AES; the MVS-only
registers are deferred, as the goals say. Each register is mirrored through its whole
range, as MAME maps it.

| Range | Read (D15-D8, D7-D0) | Write |
| --- | --- | --- |
| `$300000-$31FFFF` | `REG_P1CNT`, `$FF` | D7-D0: `REG_DIPSW`, kicks the watchdog |
| `$320000-$33FFFF` | `REG_SOUND` (Z80 reply), `REG_STATUS_A` | D15-D8: `REG_SOUND`, a command to the Z80 |
| `$340000-$35FFFF` | `REG_P2CNT`, `$FF` | ignored |
| `$360000-$37FFFF` | `$FFFF` | ignored |
| `$380000-$39FFFF` | `REG_STATUS_B`, `$FF` | D7-D0, register on A6-A4: 0 `REG_POUTPUT`, 1 `REG_CRDBANK`, 2-7 MVS only (ignored); mirrored every `$80` |
| `$3A0000-$3A001F` | `$FFFF` | system latch: A4 into bit A3-A1 |

Where the sources leave a choice, `ng_io` does this:

- **Byte lanes.** The I/O registers act only on their own half of the bus: a write of
  the even byte at `$300000` does not kick the watchdog, and a write of the odd byte at
  `$320001` sends no command. The system latch takes a write on either lane, as the
  vector latch has since Gate 1. `REG_IRQACK` takes D2-D0 from any write, because the
  LSPC ignores the data strobes and a 68000 byte write drives its byte on both halves.
- **AES reads.** The AES has no DIP switches, so `REG_DIPSW` reads `$FF`.
  `REG_STATUS_B` is {0 (AES), 1 (card write protect), 1, 1 (`/CD2`, `/CD1`: no card),
  P2 select, P2 start, P1 select, P1 start}; memory cards are deferred.
  `REG_STATUS_A` and the Z80 reply are inputs of `ng`, since `ng_zmc` (Gate 3) and the
  board decide them. Write-only registers read `$FFFF`, like unmapped space.
- **System latch.** The board's 74HC259: reset clears all eight bits (bit 1 is the
  vector latch, so 0 gives the BIOS vectors, as in Gate 1). The bits, A4 = 0 / A4 = 1:
  0 `REG_NOSHADOW`/`REG_SHADOW`, 1 `REG_SWPBIOS`/`REG_SWPROM`, 2
  `REG_CRDUNLOCK1`/`REG_CRDLOCK1`, 3 `REG_CRDLOCK2`/`REG_CRDUNLOCK2`, 4
  `REG_CRDREGSEL`/`REG_CRDNORMAL`, 5 `REG_BRDFIX`/`REG_CRTFIX`, 6
  `REG_SRAMLOCK`/`REG_SRAMUNLOCK`, 7 `REG_PALBANK1`/`REG_PALBANK0`. `ng` puts them on
  `o_sys_latch` for the gates that use them (shadow and palette bank at Gate 4, the fix
  ROM at Gate 7). `ng_cpu_map` keeps the copy of bit 1 that switches the decode.
- **Watchdog period.** The wiki marks it unverified, so `ng_watchdog` uses the eight
  frames MAME uses: 8 x 384 x 264 pixels at master / 4, 3,244,032 master clocks, or
  134.2 ms on the AES (`WDOG_PERIOD` parameter of `ng`). When it expires it holds the
  system reset low for 32 clocks. The system reset resets the 68000, the map, `ng_io`
  and `ng_irq`; work RAM keeps its contents, and `ng_clkgen` keeps its phase.

### 68000 interrupts

`ng_irq` keeps one pending flag per level and drives `/IPL` with the highest. A flag
stays set until software acknowledges it; the 68000's acknowledge cycle clears nothing.
Since Gate 4 `ng_lspc` raises V-blank and the timer; `ng`'s `i_irq_vblank` and
`i_irq_timer` inputs add requests to the LSPC's (a board ties them low; the Gate 2 bench
drives them).

| Level | Source | Autovector | `REG_IRQACK` bit |
| --- | --- | --- | --- |
| 1 | V-blank | `$64` | D2 |
| 2 | LSPC timer, a 32-bit down counter on the pixel clock | `$68` | D1 |
| 3 | Pending after reset (board or watchdog) | `$6C` | D0 |

A write to `REG_IRQACK` (`$3C000C`) clears every level whose bit is 1. An event in the
same clock as the acknowledge of its own level leaves the flag set. A write to
`REG_DIPSW` kicks the watchdog.

### Z80 memory map and I/O port decode

`ng_zmc` implements this contract. The Z80 runs from the master clock at master / 6,
with no wait states while the M ROM answers within 4 clocks (see the M ROM port under
the Gate 7 decisions).

| Range | Function | M ROM byte address |
| --- | --- | --- |
| `$0000-$7FFF` | M ROM, fixed | A14-A0 |
| `$8000-$BFFF` | Window 3, 16 KiB, bank from port `$0B` (5 bits) | {bank, A13-A0} |
| `$C000-$DFFF` | Window 2, 8 KiB, bank from port `$0A` (6 bits) | {bank, A12-A0} |
| `$E000-$EFFF` | Window 1, 4 KiB, bank from port `$09` (7 bits) | {bank, A11-A0} |
| `$F000-$F7FF` | Window 0, 2 KiB, bank from port `$08` (8 bits) | {bank, A10-A0} |
| `$F800-$FFFF` | 2 KiB Z80 RAM | |

| Port (A7-A0) | Read | Write |
| --- | --- | --- |
| `$00` | The 68000's command; clears the pending NMI | Clears the command |
| `$04-$07` | YM2610 status 0, port A data, status 1, port B data | YM2610 address A, data A, address B, data B |
| `$x8-$xB` (any x) | Selects bank A15-A8 for window A1-A0; reads `$FF` | `$08` enables NMI, `$18` disables it; others ignored |
| `$0C` | `$FF` | Reply to the 68000, read from `REG_SOUND` |
| Others | `$FF` | Ignored |

The IRQ is at `$38` (IM 1), from the YM2610 timers. The NMI is at `$66`, when the 68000
sends a command. Port mirrors follow MAME's map. Where the sources leave a choice,
`ng_zmc` and `ng_ym2610` do this:

- **Bank latch widths.** NEO-ZMC keeps 8, 7, 6 and 5 bits for windows 0-3, as the wiki
  gives it, so every window reaches the same 512 KiB, and the M ROM port is 19 bits.
  Higher bank bits are dropped.
- **Reset.** The hardware leaves the banks undefined; reset here gives the banks that
  map `$0000-$F7FF` linearly onto the M ROM (window 3 bank 2, window 2 bank 6, window 1
  bank `$0E`, window 0 bank `$1E`). Reset disables NMI, clears the pending NMI, the
  command and the reply (`$00`).
- **NMI gate.** `/NMI` is low while an NMI is pending and enabled, so enabling NMI with
  one pending gives it at once. A 68000 command in the same clock as a Z80 read of port
  `$00` stays pending, so a command is never lost.
- **AES M ROM only.** The MVS system board's SM1 Z80 ROM is deferred with the MVS, so the
  Z80 always runs from the cartridge M ROM.
- **YM2610 registers (Gate 3).** Port A and B registers keep what was written; port A
  `$00-$0F` (the SSG) reads back through port `$05`, all else reads `$00`. Status 0 is
  {busy, 0, 0, 0, 0, 0, timer B flag, timer A flag}; the chip is never busy here, as a
  write takes effect at once. Status 1 (ADPCM end flags) reads `$00` until Gate 8.
- **YM2610 timers.** One timer A count is 144 YM2610 clocks (18 us at 8 MHz), from the
  wiki's 72 x (1024 - N) / 4 MHz; timer B counts once per 16 timer A counts. `$27`: D0/D1
  load (run) A/B, D2/D3 enable the flag, D4/D5 reset the flag, D7-D6 mode (stored; CSM
  needs the FM channels). A load bit going to 1 starts its counter from N; each overflow
  reloads N and sets the flag if enabled; `/IRQ` is low while either flag is set. The
  prescalers run freely, so a period started by a load is up to one count short.

### Gate 7 cartridge decisions

`ng_cart` sits between `ng_cpu_map` and the cartridge's P ROM. Its first step
(2026-12-06) is the 68000 side; the S, M and V ROM ports followed (in `ng_fix`, `ng_zmc`, `ng_adpcma` and `ng_adpcmb`), and the C ROM port came with Gate 6 (in `ng_sprite`; see Phase 3 below). Where the sources
leave a choice, it does this:

- **Bank latch.** A standard cartridge, as MAME's `write_banksel` has it: a write
  anywhere in `$2FFFF0-$2FFFFF` loads D2-D0, so `$200000-$2FFFFF` shows P ROM MiB bank
  + 1 (bytes (bank + 1) x `$100000` up); `$000000-$0FFFFF` stays on MiB 0. Reset clears
  the latch. A byte write works on either lane, as the 68000 puts its byte on both
  halves; D7-D3 are ignored. Writes elsewhere in the window do nothing (no protection
  chip). MAME falls back to bank 0 for a bank past the end of a smaller ROM; `ng_cart`
  leaves that to the memory behind the port.
- **Request and acknowledge.** `o_prom_req` pulses in the first state of each P ROM
  read cycle with the banked word address on `o_prom_adr`; the cartridge answers with
  a one-clock `i_prom_ack` and the word, at least one clock later. `ng_cpu_map` holds
  `/DTACK` until both the wait states (ROMWAIT, PWAIT) and the acknowledge are in, so
  a slow memory adds 68000 wait states. An acknowledge one clock after the request
  gives Gates 1-6's timing exactly; the system benches answer that way. Writes to the
  P ROM regions make no request. `o_prom_rd` stays as a monitor of the read cycle.
- **`REG_BRDFIX` / `REG_CRTFIX`.** On an MVS, system latch bit 5 switches between the
  board's SFIX and SM1 and the cartridge's S and M ROMs. An AES has neither: MAME's AES
  always takes the cartridge's fix tiles and Z80 program. So `ng`, an AES, stores the
  bit (on `o_sys_latch`) and nothing reads it.
- **BIOS boot (2026-12-06).** The open BIOS is ngdevkit's `nullbios`, AES build
  (`aes-bios.bin`), built outside the repository and loaded only as a bench image by
  `make bios_boot_check`, as `fm_ref_check` uses ymfm. Its words are byte-swapped, as
  BIOS dumps are; the target swaps them back. `nullbios` boots simply: it calls USER
  (`$122`) with request 0 and its own vectors, writes `REG_SWPROM` and `REG_CRTFIX`,
  unmasks the interrupts and calls USER with request 2 in demo mode. It does not check
  the cartridge header or security code, talk to the Z80, or draw a logo, so this boot
  covers less than a commercial BIOS's would. The cartridge is self-written
  (`sw/ng_boot_cart.s`), not an ngdevkit example: the examples need the S, M and C ROM
  ports and Gate 6's sprites to display, which the gate's success criterion asks for.
- **S ROM port (2026-12-06).** `ng_fix` asks for one tile row a request: `o_fixrom_req`
  with {tile, row} (15 bits) on `o_fixrom_adr`, answered by `i_fixrom_ack` with the
  row's four bytes on `i_fixrom_dat`, columns 0-1 (tile byte `$10` + row) in [7:0],
  then 2-3 (`$18`), 4-5 (`$00`) and 6-7 (`$08`). The four bytes are not adjacent in the
  ROM, and four byte reads would not fit an SDRAM's latency in the 32 master clocks a
  group of 8 pixels lasts, so the memory behind the port gathers them (Gate 10 can
  store the S ROM in that order when it loads it). The request goes out 2 clocks
  after the fetch starts and the group shows 32 clocks after it, so the ack must come
  1 to 29 clocks after the request; one request is outstanding at most. A late row is
  a broken contract: the group is drawn transparent and `o_mon_fix_late` pulses. An
  ack one clock after the request keeps Gate 5's timing. The port leaves `ng` directly
  from `ng_fix`, not through `ng_cart`, which is the 68000's side.
- **M ROM port (2026-12-06).** `ng_zmc` pulses `o_mrom_req` in the first clock of each
  Z80 M ROM read, with the byte address on `o_mrom_adr` until the read ends; the system
  answers with one `i_mrom_ack` pulse, 1 or more clocks later, the byte on
  `i_mrom_dat` in that clock. `ng_zmc` holds the Z80's `/WAIT` low from the request
  until the clock after the ack, and latches the byte. `zil_z80` drives its strobes
  from T2 and samples `/WAIT` and the opcode at the clock enable ending T2, 6 master
  clocks later, so an ack within 4 clocks costs no time (the benches' 1-clock ack keeps
  Gate 3's timing exactly), and each Z80 clock of wait gives 6 more. A slower memory
  only slows the Z80, which the YM2610's timers and the 68000 handshakes tolerate; the
  original's M ROM never waits. An ack is required: without one the Z80 waits for
  ever. Before this port `zil_z80`'s `/WAIT` was never used, and verifying it found two
  faults, both fixed in `zil_z80`: an IM 0 or IM 2 acknowledge sampled `/WAIT` at T2,
  before `/IORQ` falls, and an interrupt arriving mid-fetch cut the fetch short, even
  with `/WAIT` low (now an interrupt is taken only at T1 of a fetch).
- **V ROM ports (2026-12-06).** ADPCM-A (`o_vrom_req`) and ADPCM-B (`o_vromb_req`) each
  pulse a request with the byte address on `o_vrom_adr` / `o_vromb_adr`, held until one
  `i_vrom_ack` / `i_vromb_ack` pulse 1 or more clocks later brings the byte; one read is
  outstanding on each port at most. Their reads stay sequential, and their outputs move
  later in the sample to make room: ADPCM-A's sums come out 400 YM2610 clocks into its
  432-clock sample (was 16), which leaves each of up to six reads 198 master clocks;
  ADPCM-B's output 128 clocks into its 144 (was 8), which leaves its one read 382. The
  outputs stay evenly spaced, and only reach the mix up to one sample later, which
  cannot be heard. The memory behind the ports may serve both (the board may share the
  V ROM) as long as each read meets its budget. A sample whose reads miss the output
  time is a broken contract: `o_mon_vrom_late` pulses and the output comes when the
  reads finish. Acks one clock after the request read the same bytes as before, so the
  samples are unchanged; only `o_tick`'s place in the sample moved.
- **`nullbios` on an AES.** Its SYSTEM_IO reads and writes backup RAM (`$D00000` up)
  even in the AES build. In `ng` that is unmapped space (reads `$FFFF`, writes
  ignored), so its coin logic sees no coins and nothing breaks.
- **ngdevkit examples (2026-12-06), which complete the gate.** `make examples_check`
  boots `01-helloworld` (fix text) and `02-sprite` (a 15 x 4-tile sprite of chained
  columns, fix text in both heights, a frame counter, and the joystick moving the
  sprite) from ngdevkit-examples `0c64698`, built outside the repository, through
  `nullbios`, with every cartridge ROM on its port in `ng_cart_tb`. Both display as their
  sources say: the frames the bench writes show the text, the logo and the counter, and
  holding right moves the logo one pixel a frame. The bench's pass/fail is every pixel
  against the Gate 6 references, drawn from the real S and C ROMs (`ng_spr_ref.svh`
  takes a real image through `NG_SPR_CROM`), not a stored picture: no emulator is
  installed to make one, and comparing with MAME is Gate 9's. A line is checked only
  when the 68000 wrote no VRAM from 3 lines before it to its end, because the reference
  reads VRAM once a line while the LSPC reads a line's sprites up to 2 lines ahead and
  the fix map during the line; in `02-sprite` that skips 195 of 2,464 lines. The Z80
  reads 22 bytes of the M ROM and then waits in RAM: nullsound builds its wait loop
  there, and `nullbios` never sends it a command.

### Gate 9 compatibility decisions

`make mame_check` (2026-12-07) is the gate's test: the same cartridge, BIOS and input
script in `ng_cart_tb` and in MAME 0.242's `aes` driver (see Software Setup), frames and
sound compared. Where the comparison leaves a choice, it does this:

- **The reference.** MAME 0.242 `aes`, with `nullbios`'s `aes.zip` as the BIOS and the
  `neogeo.xml` hash file ngdevkit writes beside each example, driven by
  `sw/ng_mame_dump.lua`. `ng_cart_tb` runs with no wait states and the P ROM answering
  in one clock (`+ROMWAIT=0 +PWAIT=0 +PROM_LAT=1`), as MAME has none, and with
  `REG_STATUS_A` at `$00`, which MAME's `aes` driver reads there (`ng_cart_tb`'s default,
  `$FF`, is an MVS's idle coin inputs); `10-credits-management` prints that byte.
- **Frame numbers.** Both count frames from reset, each ending at the vertical blank
  (line `$1F0`), and ng's frame n is compared with MAME's frame n. In MAME 0.242,
  `screen:pixels()` in a `frame_done` callback gives the picture drawn during the frame
  before (at the end of frame 1 it is blank, at the end of frame 2 it shows the
  program's setup), so the script writes the pixels taken at the end of frame n as frame
  n - 1. With that, every example's frames line up with no offset.
- **Colours.** `ng_vout`'s RGB gives back each pixel's palette word exactly ({X4-X0,
  !dark} with the top bits repeated), and `sw/ng_mame_cmp.py` colours it through MAME's
  resistor network (`create_rgb_lookups` with `compute_resistor_weights`), so the
  frames are compared byte for byte in MAME's colours.
- **Frames written while drawn.** A frame during whose picture (lines `$10E-$1EF`)
  either machine wrote VRAM depends on where each write fell, and the two 68000s do not
  run in step (see the last item), so such a frame may differ; every other frame must
  be equal, and at least half of all frames must be. Most examples rewrite text or
  sprites while drawing every frame, and those frames came out equal anyway, except the
  first (the program's setup) and the ones in the last item.
- **Sound.** `sw/ng_snd_cmp.py` compares `o_snd_l`/`o_snd_r` with MAME's `-wavwrite` at
  55,556 Hz (MAME mixes in floating point and resamples, so the two are never equal
  sample for sample). Over the span either is louder than -60 dBFS, MAME's output is
  lined up at the lag that correlates best and scaled by the gain that fits best; the
  lag must be within a frame (17 ms), the gain within 1 dB (the mix levels are an open
  item, below), and what is left at least 20 dB below MAME's level. Silence in both
  passes.
- **Raster at reset.** ng starts at line `$F8`, MAME at `$1F0`, so ng's first frame is
  16 lines shorter and its vertical blanks come 1.02 ms earlier from reset. Frame
  numbers absorb it; in the sound it is part of the lag.
- **Results (2026-12-07)**, ngdevkit-examples `0c64698`. Input scripts: right held from
  frame 4 in `02-sprite`, A in `06-sound-adpcma` and `16-sound-music`, down and A
  together in `15-sound-adpcmb` (which moves the menu from "reset sound" to "beat
  normal" and plays it), all from frame 4 and for 40 frames; none in the others (12
  frames). Every example also passes `ng_cart_tb`'s own checks.

  | Example | Frames equal to MAME | Sound |
  | --- | --- | --- |
  | `01-helloworld` | 12 of 12 | silent in both |
  | `02-sprite` | 11 of 12 (frame 1 is setup) | silent in both |
  | `03-sprite-animation` | 11 of 12 (all 12 written while drawn) | silent in both |
  | `04-palette` | 11 of 12 | silent in both |
  | `05-scrolling` | 11 of 12 | silent in both |
  | `06-sound-adpcma` | 39 of 40 | ADPCM-A: MAME 0.50 ms earlier, -0.78 dB, the rest 28.7 dB below |
  | `07-attract-and-game` | 11 of 12 | silent in both |
  | `08-software-dips` | 11 of 12 | silent in both |
  | `09-horizontal-sync` | **0 of 12**: the per-line wobble is 6 lines out of phase | silent in both |
  | `10-credits-management` | 11 of 12 | silent in both |
  | `11-backup-ram` | 12 of 12 | silent in both |
  | `12-prom-1mb` | 12 of 12 | silent in both |
  | `13-prom-full-2mb` | 12 of 12 | silent in both |
  | `14-prom-bankswitch` | 11 of 12 | silent in both |
  | `15-sound-adpcmb` | 39 of 40 | ADPCM-B: MAME 0.88 ms later, -0.20 dB, the rest 25.7 dB below |
  | `16-sound-music` | 37 of 40 (frames 1-3 written while drawn) | **fails**: the same YM2610 writes, but nullsound's timing drifts, so the FM notes start up to 1 ms apart |
  | `17-hello-c++` | 11 of 12 | silent in both |
  | `18-memory-card` | 11 of 12 | silent in both |

  No commercial title has been tested: none has been supplied.
- **The two failures are CPU timing**, found by timing the same code in both machines
  (`ng_cart_tb`'s `+WATCH` against a MAME write tap, and the YM2610 write logs):
  - `mot_68000`: in ngdevkit's `ng_cls` loop, `tst.w d16(sp)` then a taken `bne.s`
    takes 4 clocks more than the MC68000 manual gives (86 clocks a loop, MAME 82; the
    bus cycles themselves are right, one idle gap is 6 clocks instead of 2). In
    `09-horizontal-sync` the code from the vertical blank to `offset = 0` then takes 14
    lines instead of MAME's 8, and every line's timer interrupt advances the wobble from
    there.
  - `zil_z80` at `ng`'s clock enable (one Z80 clock in 6 master clocks): every
    instruction between two YM2610 writes takes 2 T-states more than the Z80 manual
    (`nop` 6, `ld a,c` 6, `ret` 12, `out (n),a` 13; `call nn` 18), two idle states
    after each opcode fetch's refresh. nullsound runs about 16% slow, and its writes
    (equal in value and order, but for one a timer interrupt moves) land up to 1 ms
    from MAME's. The M ROM's latency is not the cause (`+MROM_LAT=1` changes nothing).

  Both are to be fixed in their CPU units, and `09-horizontal-sync` and
  `16-sound-music` run again.

## LSPC/VGA Integration Plan

The hardware the plan targets:

| Item | Value |
| --- | --- |
| Sprites | 381 per frame, 96 per line; 1 tile wide, up to 32 tiles high; 16 x 16 tiles at 4 bpp |
| Sprite features | Shrink only, chaining, 4- and 8-frame auto-animation, 20-bit tile number |
| Fix layer | 40 x 32 map at VRAM `$7000-$74FF`; first 16 palettes only |
| Palette | 2 banks of 256 palettes of 16 colors, 16 KiB in total |
| VRAM | 64 KiB slow, 4 KiB fast; 16-bit words |

### Phase 1 (registers and timing) - Gate 4

Done: `ng_lspc` and `ng_palette`. The LSPC decodes its registers on A3-A1 within
`$3C0000-$3C000F`, as `ng_cpu_map` maps it (MAME mirrors it through `$3DFFFF`; nothing
needs that yet).

| Address | Read | Write |
| --- | --- | --- |
| `$3C0000` | VRAM word at the address | `REG_VRAMADDR` |
| `$3C0002` | VRAM word at the address | `REG_VRAMRW`: write, then add the modulo to A14-A0 |
| `$3C0004` | `REG_VRAMMOD` | `REG_VRAMMOD` |
| `$3C0006` | `REG_LSPCMODE`: D15-D7 line, D3 mode, D2-D0 auto-animation | `REG_LSPCMODE`: D15-D8 speed, D7-D4 timer mode, D3 auto-animation stopped |
| `$3C0008` | as `$3C0000` | `REG_TIMERHIGH` |
| `$3C000A` | as `$3C0002` | `REG_TIMERLOW` |
| `$3C000C` | as `$3C0004` | `REG_IRQACK` (`ng_irq`) |
| `$3C000E` | as `$3C0006` | `REG_TIMERSTOP`: D0 |

Where the sources leave a choice, `ng_lspc` and `ng_palette` do this:

- **VRAM.** `$0000-$7FFF` is the slow VRAM and `$8000-$FFFF` the fast VRAM, mirrored
  every 2 Ki words, as MAME has it. A data write adds the modulo to A14-A0 only, so A15
  never changes and `$7FFF` + 1 is `$0000`. A read gives the word at the address and
  leaves the address alone. The LSPC ignores the data strobes, so a byte write writes
  the byte the 68000 drives on both halves. CPU access is immediate; the LSPC's access
  slots (and their wait states) come with the fetches of Gates 5 and 6.
- **Raster.** 384 pixels a line on the pixel clock. The line counter runs `$F8-$1FF`
  (264 lines, as MAME has it) or, in the 312-line mode, `$C8-$1FF`, the same `$200` -
  lines rule; the active 224 lines are `$110-$1EF`. The mode pin `i_pal` is latched at
  reset, as the LSPC latches its mode pin. V-blank (level 1) is at the first pixel of
  line `$1F0`. A frame starts at the first pixel of `$F8` (or `$C8`).
- **`REG_LSPCMODE` read bit 3** gives the mode (1: 312 lines). This is from the wiki's
  register table as remembered here; the wiki could not be reached to confirm it.
- **Timer.** A 32-bit counter on the pixel clock: a reload copies the timer value in,
  and the event comes value + 1 pixels later (68000 level 2 if D4 is set). D7 reloads at
  each event; without it the timer stops after one event. D5 reloads on a
  `REG_TIMERLOW` write, with the value just written. D6 reloads at frame start; the wiki
  places this reload in the horizontal blank of the first V-blank line and MAME at the
  vertical sync start, so the line is right and the pixel within it is a choice.
  `REG_TIMERSTOP` D0 in the 312-line mode holds the counter during the first 16 and the
  last 16 lines of the frame.
- **Auto-animation.** The 3-bit counter advances at frame start every speed + 1 frames;
  a new speed applies from the next reload of the frame count, as the wiki says. While
  D3 is set, the counter and its frame count both hold.
- **Reset** clears every register and starts the raster at the first pixel of the first
  line; the timer is stopped.
- **Palette.** `REG_PALBANK1` (latch bit 7 = 0, the reset state) selects bank 1 and
  `REG_PALBANK0` bank 0, for the 68000 and the video port alike. Writes honor the byte
  lanes. The video port reads `{bank, index}` one clock after the index; the backdrop
  is index `$FFF`. Since Gate 5 the port belongs to `ng_vout`.

### Phase 2 (fix layer) - Gate 5

Done: `ng_fix` and `ng_vout`. `ng_lspc` gained a VRAM read port (both VRAMs are now
true dual-port memories), so drawing never delays the 68000. `ng` has an S ROM port
(at Gate 7 a request and acknowledge port, one tile row a request; see the Gate 7
decisions) and the video outputs `o_vid_*`. Where the sources leave
a choice, they do this:

- **Fix map.** 40 x 32 entries at VRAM `$7000-$74FF`, by columns (column c, row r at
  `$7000` + 32 c + r), palette 0-15 in D15-D12, tile in D11-D0. The 224 active lines
  show map lines 16-239, so rows 0, 1, 30 and 31 are never seen.
- **Tile format.** 32 bytes a tile, two pixels a byte with the low nibble on the left;
  the eight row bytes of column pairs 0-1, 2-3, 4-5 and 6-7 are at offsets `$10`,
  `$18`, `$00` and `$08`. The wiki confirms pixel pairs in byte columns from the top;
  the pair order and the nibble order are from memory of MAME's decoder and want
  confirming against a real S ROM at Gate 7. 0 is transparent.
- **Fetch.** Each tile is fetched in the 8 pixels before it shows: the map entry from
  the VRAM read port, then the tile row from the S ROM (until Gate 7, four bytes one
  master clock each). The real LSPC's slot timing is not modeled.
- **Picture.** Pixels 30-349 of lines `$110-$1EF` are the 320 x 224 active picture
  (pixel 30 is x = 0). An opaque fix pixel shows its color; every other active pixel
  shows the backdrop (index `$FFF`).
- **Color.** Each channel is {X4-X1, X0, !dark}, six bits, widened to eight by repeating
  its top two bits; `$8000` is black and `$7FFF` white. REG_SHADOW halves each channel.
  The board's resistor network gives other levels, so this is an approximation.
- **Syncs** (active high): horizontal for pixels 0-28 of each line, vertical for the
  first 8 lines of each frame. These are this design's positions; the board's scan
  doubler (Gate 10) sets its own. Every video output is one pixel behind the raster.

### Phase 3 (sprites) - Gate 6

Done (2026-12-06): `ng_sprite`, with the line buffers inside it. `ng_lspc` gained a fast
VRAM read port for it; `ng_fix` keeps the slow VRAM read port only in the one clock of
32 in which it reads its map (`o_vr_req`), and `ng_sprite` has it in the others;
`ng_vout` puts sprite pixels between the backdrop and the fix layer. Where the sources
leave a choice, they do this:

- **Reference.** MAME's `neosprite_base_device` (`src/mame/snk/neogeo_spr.cpp`, read
  2026-12-06): `parse_sprites` builds a line's list and `draw_sprites` draws it.
  `ng_sprite` draws what they draw, with one difference: it draws all 96 slots of every
  line, the empty ones as sprite 0, which MAME's comment says the hardware does (MAME
  stops after the last listed sprite and one more, for speed). That shows only when
  sprite 0 is on the line, or sticky. Comparing with MAME itself running the same
  ROMs is Gate 9's.
- **Lists.** During line L the list of line L + 2 is built from SCB3 of sprites 0-380:
  a sticky sprite takes Y and size from the last that was not, size 0 is never listed,
  size 32 or more is on every line, and the list stops at 96. The even and odd lists
  are kept inside `ng_sprite`, not written back to VRAM `$8600-$86FF` as the LSPC does.
- **Drawing.** During line L, line L + 1 is drawn into one line buffer while line L
  shows from the other: chaining, the skipped X range `$140-$1F0`, the sprite line and
  its inverted half, the wrap above size 32, flips, auto-animation and the 20-bit tile
  number (MAME's `$F0000` mask) all as MAME has them. Later slots draw on top.
- **LO.** No copy of the lookup ROM: `ng_sprite` computes ngdevkit's `zoom-rom.py`
  formula. Level n holds the source lines s (0-255) whose bit-reversed s XOR `$88` is
  at most n, in increasing order, and 255 after them; the byte is {tile, row}. An
  8-step rank select gives the byte for any level and line; it equals all 131,072
  bytes the script writes, and `ng_sprite_tb` builds its own table the script's way.
- **Horizontal shrink.** MAME's 16 masks (MAME notes them as verified on hardware):
  level h keeps h + 1 of the 16 pixels.
- **C ROM port.** One request a sprite row: `o_crom_req` with {tile number, row}
  (24 bits) on `o_crom_adr`, answered by `i_crom_ack` with the row's 8 bytes on
  `i_crom_dat`: in a C ROM image with C1 on the even bytes and C2 on the odd (128 bytes
  a tile), [31:0] is bytes `$40` + 4 row to `$43` + 4 row (pixels 0-7) and [63:32] bytes
  4 row to 4 row + 3 (pixels 8-15), MAME's `draw_pixel` layout. As with the S ROM, the
  memory behind the port gathers the bytes. One request is outstanding at most, and
  the ack must come 1 to 12 clocks after it: measured, 13 still finishes 96 drawn slots
  a line with the fix layer taking the slow port in one clock of 8, and 14 does not. A
  line not finished when the next starts is dropped from there on and
  `o_mon_spr_late` pulses.
- **Timing.** The parser reads the fast VRAM in the clocks the renderer leaves it (381
  reads a line). A drawn slot takes 12 clocks of attribute fetch (a skipped one 6),
  overlapped with its C ROM read and its drawing (two pixels a clock), so 96 drawn
  slots take about 1,200 of a line's 1,536 clocks. Against MAME, which parses at the
  start of a line and draws at its end, a program that changes sprite blocks
  mid-frame sees the change 1 or 2 lines earlier; the LSPC's own slots are not
  modeled.
- **Line buffers.** Two lines of 320 pixels, each split into even and odd x so two
  pixels go in a clock: 12 bits {palette, color}, color 0 meaning no sprite. Pixels at
  x 320-511 are never shown, as in MAME, so they are not stored. Each pixel is cleared
  as it is shown.

### Phase 4 (board video) - Gate 10

VGA scan doubler on the QMTECH board.

## YM2610 Integration Plan

The chip has 4 FM, 3 SSG, 6 ADPCM-A and 1 ADPCM-B channels. `ng_ym2610` is written in this
repository. ymfm (BSD-3-Clause, checked 2026-12-01; it has a `ym2610` class) is the FM's
test reference, compiled from outside the repository; no outside FM core's source is
reused.

### Phase 1 (registers and timers) - Gate 3

Enough for sound drivers to run and the BIOS to boot, following the `snes_apu` approach of
a working subsystem without sound. Done: the register files, status ports, both timers
and `/IRQ` (see the Z80 decisions above).

### Phase 2 (sound) - Gate 8

SSG, then ADPCM-A, ADPCM-B and FM, each verified before the next, then the mix. The
SSG is done:
`ng_ssg`, inside `ng_ym2610`, takes the port A writes to `$00-$0F` and puts the sum of
its three channels on `ng`'s `o_snd_ssg`, a new sample at every SSG clock
(`o_snd_ssg_tick`). Where the sources leave a choice, it does this:

- **Clock.** The SSG clock is the YM2610 clock / 4, 2 MHz. Half a tone period is 8 x
  period SSG clocks (a full cycle 16 x period), the noise LFSR (17 bits, taps 0 and 3)
  shifts every 16 x period, the envelope steps every 8 x period, 32 steps a cycle, as on
  the YM2149. A period of 0 counts as 1.
- **Envelope.** A write of `$0D` restarts it at step 0; the four shape bits behave as
  on the AY-3-8910 and YM2149 (hold at 0, hold at the end level, reverse, or repeat).
- **Levels.** A fixed level L maps to envelope level 2 L + 1 (0 stays 0). The volume
  table is 1.5 dB a step from 8191 at 31; the chip's DAC is not linear in dB, so the
  levels are an approximation, and the sum of the three channels is unsigned, not yet
  mixed with the other channels or resampled to the FM rate.

The reference for `ng_ssg_tb` is `sw/ng_ssg_gen.py`'s own model of the behavior above,
not the chip: it checks that the RTL does what is written here.

ADPCM-A is done too: `ng_adpcma`, inside `ng_ym2610`, takes the port B writes and port A
`$1C`, reads the V ROM through `ng`'s new `o_vrom_*` port (24-bit byte address, the byte
one master clock later; a request and acknowledge port since Gate 7), puts its end flags in status 1, and gives its left and right
sums on `o_snd_adpcma_l` and `o_snd_adpcma_r` once a sample (`o_snd_adpcma_tick`, 18.5
kHz: 432 YM2610 clocks). Where the sources leave a choice, it does this:

- **Registers.** Port B `$00` keys channels on (D7 = 0) or off (D7 = 1) by D5-D0; `$01`
  is the total level TL (6 bits); `$08-$0D` are each channel's left and right enables
  (D7, D6) and level IL (5 bits); start and end addresses are 16-bit units of 256 bytes
  at `$10-$15`/`$18-$1D` and `$20-$25`/`$28-$2D`. Port A `$1C` D5-D0: a 1 clears the
  channel's end flag and masks it, a 0 unmasks it.
- **Playback.** Key on and off take effect at the next sample. Key on starts at the start
  byte, high nibble first, with the accumulator and step index at 0. Before each new byte
  a channel at the byte after its end stops and sets its flag: the end is inclusive and
  only the low 20 bits are compared, as ymfm's comments describe from game behavior.
- **Decoder.** The 49-step table from 16 to 1552, index steps -1, -1, -1, -1, 2, 5, 7, 9,
  a 12-bit accumulator that wraps; delta = (2 (n & 7) + 1) x step / 8.
- **Volume.** Attenuation (63 - TL) + (31 - IL) in 0.75 dB steps, applied to the 12-bit
  accumulator shifted left 4. This curve is this design's approximation of the chip's.
- **Timing.** The six channels take at most 20 master clocks a sample with a one-clock
  V ROM; the sums come out at a fixed point in the sample, so the outputs are evenly
  spaced: 16 YM2610 clocks in until Gate 7's V ROM port moved it to 400 (see the Gate 7
  decisions).

`sw/ng_adpcma_gen.py`'s model is, again, of the behavior above.

ADPCM-B is done as well: `ng_adpcmb`, inside `ng_ym2610`, takes port A `$10-$1C`,
reads its own ROM port (`o_vromb_*`; the board may wire it to the V ROM), puts its end
flag in status 1 D7, and gives `o_snd_adpcmb_l` and `_r` once each FM sample (144
YM2610 clocks, 55.5 kHz). Where the sources leave a choice, it does this:

- **Registers.** `$10` D7 start, D4 repeat, D0 reset (stop); `$11` D7/D6 left and right
  on; start and end in 256-byte units at `$12-$13` and `$14-$15`, the end inclusive;
  Delta-N at `$19-$1A`; level at `$1B`; `$1C` D7 masks and resets the end flag.
- **Playback.** A `$10` write acts at the next sample, which only starts or stops the
  channel. Each later sample adds Delta-N to a 16-bit position; a carry decodes the next
  nibble, high nibble first. At the byte after the end (all 24 bits compared; the
  20-bit quirk is ADPCM-A's) the end flag sets and the channel repeats from the start
  or stops. The memory and record modes of the YM2608's delta-T unit do not exist here.
- **Decoder.** The YM2608's delta-T ADPCM: a 16-bit accumulator clamped to
  -32768..32767, a step from 127 to 24576 scaled by 57, 57, 57, 57, 77, 102, 128 or
  153 / 64 after each nibble.
- **Output.** The previous and current accumulator values interpolated linearly by the
  position, times the level / 256. The interpolation follows ymfm's approach as
  remembered; it and the level scale are this design's choices.

`sw/ng_adpcmb_gen.py`'s model is of the behavior above.

FM is done: `ng_fm`, inside `ng_ym2610`, takes the FM registers of both ports and
`$27`'s mode bits and gives the sum of its four channels on `o_snd_fm_l` and `_r` once
each FM sample (`o_snd_fm_tick`, 144 YM2610 clocks, started by the timer prescaler's
count). It follows ymfm's OPN engine, which ymfm says was checked against Nuked-OPN2
and the die, and its header gives every rule; in short:

- **Channels.** The chip's channels 1, 2, 4 and 5: port A offsets 1 and 2, port B
  offsets 1 and 2; key-on codes 1, 2, 5 and 6 at port A `$28`. Channels 0 and 3 do not
  exist on the YM2610, so their registers and key-on codes do nothing.
- **Frequency latches.** One latch for `$A4-$A6` and one for `$AC-$AE`, each shared by
  every channel and both ports; a write of `$A0-$A2` (`$A8-$AA`) takes the latch with it.
  The multi-frequency registers exist only on port A.
- **Order.** Each sample: the CSM key-on, the envelope counter (a tick every third
  sample), the LFO, then per channel and operator the key state, SSG-EG, envelope,
  phase and output. Key changes are sampled every sample. ymfm samples them only after
  a register write or every 4,096 samples, which delays the key-off that ends a CSM
  key-on, so `sw/ng_fm_ref.cpp` invalidates ymfm's caches each sample to match the chip.
- **CSM.** At a timer A overflow in mode 2, channel 2's four operators are keyed on
  for that sample (CSM shares ADPCM's sample clock: `i_sample` is timer A's prescaler).
- **Output.** Each operator gives 14 bits; a channel is operator 4 plus, by algorithm,
  operators 1-3, each shifted right by 1 (at most 16,380, so ymfm's clamp at 32,767
  never acts); `o_snd_fm_l` and `_r` (18 bits) sum the channels panned there, not yet
  mixed with the other sound or clamped.
- **Tables.** The log-sine and exponent tables come from their formulas
  (`sw/ng_fm_tables.py`), which give exactly the 256 values of each table that ymfm
  lists from the chip, so nothing is copied from the chip. The detune, envelope step,
  PM shift and LFO period tables are the chip's documented behavior, as ymfm has them.
- **Timing.** One operator in 9 master clocks, 154 for a sample of 432, so `ng_fm`
  needs `i_sample` at least 155 master clocks apart; writes during a sample's
  computation reach the operators not yet computed, as on a chip whose registers are
  read as they are used.

`sw/ng_fm_gen.py`'s model is written from the same rules; `make fm_ref_check` shows
that model, and `ng_fm`, equal ymfm sample for sample.

The mix is done: `ng_snd_mix`, in `ng` beside `ng_ym2610` (the SSG leaves the real chip
as an analog pin and the board mixes it), gives `o_snd_l` and `o_snd_r`, signed 16
bits, one clock after each FM sample (`o_snd_tick`, 55.5 kHz). The per-source outputs
stay on `ng`. Per side:

```
chip = clamp16(fm + (adpcma >>> 1) + (adpcmb >>> 1))
out  = clamp16(chip + (S x 4161) >> 17)
```

where S is the sum of the SSG output at every SSG clock since the previous FM sample,
a tick in that sample's clock included: 36 of them, as 144 / 4. The levels come from
ymfm's `ym2610` and MAME's `neogeo_stereo` (both read 2026-12-06), with no code taken
from either:

- **Chip.** ymfm adds the ADPCM to the FM and clamps to 16 bits. Its FM is `ng_fm`'s
  scale; its ADPCM-B is exactly half of `ng_adpcmb`'s (level / 512 against / 256), and
  its ADPCM-A at full volume is 15/32 of the accumulator x 16 against `ng_adpcma`'s 1,
  so the >>> 1 leaves ADPCM-A 0.56 dB louder than ymfm's.
- **SSG.** ymfm averages the SSG to the FM rate and gives it as a third, mono output
  of 2/3 of its channels' sum, at 16,382 a channel: 4/3 of `ng_ssg`'s sum, whose
  channels reach 8191. MAME's Neo Geo routes that output at 0.84 and FM at 0.98, so
  the SSG is 4/3 x 6/7 = 8/7 of `ng_ssg`'s sum against FM, and S / 36 x 8/7 = 2 S /
  63, which 4161 / 2^17 gives to 0.0004%. S saturates at 2^24 - 1.
- **Gain and DC.** MAME's overall 0.98 is left out. The SSG is unsigned, so a tone
  adds a DC offset, as before the board's coupling capacitors; the DC block belongs to
  Gate 10's audio output.

`sw/ng_snd_mix_gen.py`'s model is of the rule above; `ng_gate3_tb` checks the rule
again on `ng`'s own outputs while the Z80 plays each source.

## Neo Geo Verification Status

`make verilator_all` runs 22 benches. Each prints a line per named check and ends
with PASS.

| Bench | Named checks | What they cover |
| --- | --- | --- |
| `ng_tb` | `sys_reset_vector` | The first four cycles read SSP and PC at `$000000-$000006` through the BIOS vectors; the fifth fetches the reset PC |
| | `sys_pass_pc` | The CPU fetches `PASS_PC` (`$C00100`) after the ROM's tests 1-16 ran in order |
| | `sys_wram_byte_word` | Work RAM read and written by word, even byte and odd byte; every read matches a shadow copy lane by lane |
| | `sys_decode` | Every cycle's region, device select and offset, strobes and read data; every region read and written |
| | `sys_mirror`, `sys_waits` | Cycles through each mirror copy; every cycle's `/AS` length, with ROMWAIT 0-1 and PWAIT 0-3 all run |
| | `sys_vector_swap` | `REG_SWPROM` and `REG_SWPBIOS` from software, the latch tracked every cycle |
| | `rom_*` (15) | The ROM's own tests: `wram_word`, `wram_byte`, `wram_long_stack`, `wram_mirror`, `prom_fixed`, `vector_swap`, `prom_window`, `srom_mirror`, `io_decode`, `sys_latch_decode`, `lspc_decode`, `palette_mirror`, `memcard_decode`, `unmapped`, `romwait_pwait_sweep` |
| `ng_cpu_map_tb` | `map_reset` | Vector latch set and the bus idle after reset |
| | `map_decode` | All 256 pages of 64 KiB at 12 offsets, plus byte reads and writes, against the reference decode |
| | `map_boundaries` | Both sides of every region edge |
| | `map_mirror` | Every work RAM and system ROM copy, and palette copies across `$400000-$7FFFFF` |
| | `map_waits` | `/DTACK` in exactly state 2 + 2 x waits, for every ROMWAIT, PWAIT and memory card case |
| | `map_vector_swap`, `map_iack` | Latch set and clear and what must not move it; IACK gets `/VPA` and nothing else |
| `ng_clkgen_tb` | `clk_reset`, `clk_rates`, `clk_spacing`, `clk_width`, `clk_alignment`, `clk_rereset` | 400, 300 and 200 pulses in 1200 master clocks, evenly spaced, one clock wide, all three together at phase 0 |
| `ng_gate2_tb` | `g2_io_read` | Every read of `$300000-$39FFFF` against the reference with the inputs the program set; the latches read `$FFFF` |
| | `g2_outputs`, `g2_latch` | `REG_POUTPUT`, `REG_CRDBANK`, the system latch and the vector latch against a model of the bus writes, after every cycle |
| | `g2_sound` | One command strobe per `REG_SOUND` write with D15-D8, with its byte; the program's four commands in order |
| | `g2_irq_pending`, `g2_iack` | Pending levels against a model after every cycle; each acknowledge cycle is for the highest pending level; all three levels taken |
| | `g2_watchdog` | No reset while kicked; the reset starts exactly 20,000 clocks after the last kick and lasts 32 |
| | `g2_reset_state` | After the watchdog reset: the BIOS vectors, latches and outputs clear, only level 3 pending |
| | `g2_pass_pc`, `rom_*` (13) | Tests 1-14 in order, then `PASS_PC`. The ROM's tests: `io_inputs`, `io_outputs`, `sound_command`, `system_latch`, `irq_level3_reset`, `irq_levels`, `irq_priority`, `irq_mask`, `irq_ack` (by bit and by lane), `irq_nesting` (level 2 inside a level 1 handler, not the reverse), `watchdog_kicked`, `watchdog_fires` (writes of the wrong lane or range do not kick), `after_watchdog` (work RAM kept) |
| `ng_io_tb` | `io_reset`, `io_read`, `io_mirror` | Every 32nd word of `$300000-$39FFFF` and each range edge under 64 random input sets; 1280 mirror copies |
| | `io_watchdog`, `io_sound`, `io_outputs`, `io_latch`, `io_select` | Random writes by lane against a model; all 16 latch addresses by byte and word; nothing without both select and write pulse |
| `ng_irq_tb` | `irq_reset`, `irq_level`, `irq_priority`, `irq_ack`, `irq_ack_decode`, `irq_race`, `irq_random` | Against a model every clock: each level, every combination, all 8 acknowledge values, only offset 6 acknowledges, an event beats its own acknowledge, 20,000 random clocks |
| `ng_watchdog_tb` | `wdog_reset`, `wdog_kick`, `wdog_period`, `wdog_length`, `wdog_repeat`, `wdog_default` | Against a model every clock at `PERIOD` 1000: kicked for 50 periods, fires exactly on time, 32-clock reset that ignores kicks, repeats; the default period fires after 3,244,032 clocks |

| `ng_gate3_tb` | `g3_mrom`, `g3_zram` | Every Z80 M ROM read at the address the bank model gives, with the right byte; every RAM read returns the byte last written |
| | `g3_mrom_port` | The M ROM answers each of 56,469 requests after 1-16 clocks (every latency seen, half within 4) with junk on its bus otherwise: `/WAIT` low exactly from each request to its ack, and each of the 21,233 stretched reads stretched by exactly ceil((L - 4) / 6) Z80 clocks |
| | `g3_banks`, `g3_latches` | Banks, command, reply and `/NMI` against a model of `ng_zmc` every clock; every window moved, bank `$FF` included, through port mirrors too; every `REG_SOUND` read gives the last reply |
| | `g3_nmi`, `g3_irq` | Each `/NMI` followed by a fetch at `$0066`, none while disabled; each IRQ acknowledge followed by a fetch at `$0038`; timer flags exactly 10,368 (A, N = 1000) and 13,824 (B, N = 254) master clocks apart |
| | `g3_ssg` | Since Gate 8: the Z80's SSG tone (command `$50`) comes out of `o_snd_ssg` as a square wave of 0 and 8191, every edge 8 SSG clocks apart (340 edges); silence in every other test |
| | `g3_adpcma` | Since Gate 8: the Z80 keys ADPCM-A channel 0 over V ROM `$000000-$0000FF` (command `$60`); the bench sees the 256 bytes read once each, in order, and 512 nonzero samples; the Z80 sees the end flag in status 1 and resets it through `$1C` |
| | `g3_adpcmb` | Since Gate 8: the Z80 plays ADPCM-B over its ROM `$000000-$0000FF` at Delta-N `$FFFF` (command `$70`); 256 bytes read once each, in order, 512 nonzero samples; the end flag in status 1 D7 seen and reset |
| | `g3_vrom_port` | Since Gate 7: the V ROM ports answer ADPCM-A after a random 1-198 clocks and ADPCM-B after 1-382, their budgets, with junk on the buses otherwise; all 512 reads one at a time on each port, no sample late, and tests 9 and 10 still pass |
| | `g3_fm` | Since Gate 8: the Z80 plays FM channel 1 through port A, panned right, and channel 5 through port B, panned left (command `$90`); FM samples 432 master clocks apart, 1,007 nonzero on the left and 1,038 on the right, both 0 again before the test ends; the FM output is 0 in every other test |
| | `g3_mix` | Since Gate 8: `ng_snd_mix`'s output one clock after each of 4,330 FM samples equals the mix rule, written again in the bench, applied to `ng`'s FM, ADPCM-A and ADPCM-B outputs and to exactly 36 SSG samples a window; 0 in tests 1-7, nonzero in 77, 1,536, 512 and 1,042 samples of tests 8-11 (test 8's tone lasts 76 windows) |
| | `g3_pass_pc`, `rom_*` (12) | `z80_ready` (the Z80's RAM, bank and YM2610 read-back checks), `round_trip` (8 commands), `command_clear`, `timer_a`, `timer_b`, `timer_poll`, `nmi_gate`, `ssg_tone`, `adpcma`, `adpcmb`, `fm`, `last_round_trip`, then `PASS_PC` |
| `ng_zmc_tb` | `zmc_reset`, `zmc_map`, `zmc_bank` | All 65,536 Z80 addresses under random banks; every port low byte as a bank select, with truncation; bank ports written and memory at `$xx08` read change nothing |
| | `zmc_io_read`, `zmc_strobes`, `zmc_nmi`, `zmc_latches`, `zmc_race`, `zmc_iack` | Port data; one write pulse per cycle however long the strobe; the NMI gate, latches, a command racing a port `$00` read, and IACK, against the model every clock |
| | `zmc_mrom_port` | One M ROM request in the first clock of each of 64,573 M ROM reads and none from other cycles; `/WAIT` low exactly from request to ack under random 1-8 clock latency, all 8 seen |
| `ng_ym2610_tb` | `ym_reset`, `ym_regs`, `ym_status` | All 256 port A registers, SSG read-back, ports kept apart; `/IRQ` follows the flags every clock |
| | `ym_timer_a`, `ym_timer_b`, `ym_enable`, `ym_flag_reset`, `ym_stop`, `ym_reload`, `ym_both` | Periods against the formula for N A = 1023, 1000, 513, 0 and N B = 255, 254, 250, exact from the second period; enable, reset bits, stop and restart, a new N from the next overflow, both timers at once |

| `ng_gate4_tb` | `g4_vram`, `g4_lspcmode` | Every VRAM read against a model of the address and modulo rules; every `REG_LSPCMODE` read matches the line and auto-animation counter at that moment |
| | `g4_palette` | Every palette read against a two-bank model (the video port is inside `ng` since Gate 5; `ng_palette_tb` and `ng_gate5_tb` cover it) |
| | `g4_frame`, `g4_timer`, `g4_iack` | 13 frames of 405,504 master clocks with V-blank at line `$1F0`; timer events exactly 6,144 clocks apart (every 4 lines) and 36,864 clocks after frame start (reload at frame start); each acknowledge for the highest level |
| | `g4_pass_pc`, `rom_*` (9) | `vram_modulo_1`, `vram_modulo`, `line_counter` (264 lines, in order), `vblank_auto_anim`, `timer_repeat`, `timer_frame_reload` (the interrupt at line `$110`), `auto_anim_speed`, `palette`, `timer_stop_mirrors` |
| `ng_gate5_tb` | `g5_frame_plain`, `g5_frame_shadow` | The first whole frame of each test, captured from the video outputs, equals the generator's picture in all 71,680 pixels: a text screen with pattern tiles in every palette, and the same with REG_SHADOW |
| | `g5_fix_port` | The S ROM answers each of 35,840 row requests after 1-29 clocks (every delay seen, a third at 1): both frames still equal the generator's, no request while one is outstanding, no late row |
| | `g5_sync`, `g5_pass_pc` | Every frame: 264 lines of 384 pixels, horizontal sync 29 pixels, vertical sync 8 lines, the active picture 224 lines of 320 pixels at its place after the syncs, RGB 0 outside it |
| `ng_sprite_tb` | `spr_pixels` | Every active pixel (931,840; 350,904 with a sprite under Questa, 345,243 under Verilator, whose random frames differ) of 12 frames, each set in V-blank, equals the MAME-derived reference: empty; directed frames for flips, palettes, sticky sprite 0 drawn in the empty slots, chains with every shrink, sizes up to 33 with the wrap and auto-animation at 4 and 8 steps, X wrap and the skipped range; 6 random frames |
| | `spr_slots` | On every line, one C ROM request for each slot the reference draws (229,342 requests under Questa), so skipped slots read nothing |
| | `spr_full`, `spr_port` | A frame with 96 drawn slots on every line and every C ROM read at 12 clocks, finished on time (1,204 full lines in all); one request outstanding, answered after a random 1-12 clocks (all 12 seen) with junk on the bus otherwise, the fix layer taking the slow VRAM port in a random clock of 8, and no line late |
| `ng_gate6_tb` | `g6_pixels` | The 68000 runs `sw/ng_gate6.s`: 128 sprites of random control blocks and a band of fix tiles. Every active pixel's palette index from `ng_vout` equals the fix reference where the fix is opaque, else the sprite reference, else the backdrop, from the VRAM read out of `ng_lspc`: 5 frames (3 with auto-animation running, 2 stopped), 358,400 pixels, 31,090 of them fix and 253,265 sprite |
| | `g6_late`, `g6_pass_pc` | 273,697 C ROM requests answered after 1-12 clocks and S ROM requests after 1-29, one at a time, with no line or row late; tests 1-4 in order, then PASS_PC at 6,082,995 clocks (Questa; 6,082,996 under Verilator) |
| `ng_gate7_tb` | `g7_request`, `g7_address` | With ROMWAIT = 1 and PWAIT = 2: one request in each of 300 P ROM reads, in its first state, none elsewhere and never two outstanding; every request's banked word address against a bank model from the bus, and `o_mon_pbank` equal to the model between cycles, over 15 latch writes |
| | `g7_dtack`, `g7_data`, `g7_pass_pc` | `/DTACK` only after the acknowledge and the wait states, with acknowledge delays of every value from 1 to 16 clocks; every read's word on its byte lanes; tests 1-7 (reset bank, every bank with 32 words each, byte and word latch writes, ignored writes, long and MOVEM reads, byte reads, the fixed MiB), then PASS_PC. |
| `ng_boot_tb` (`make bios_boot_check`, not in the 22) | `boot_reset`, `boot_swprom`, `boot_user` | With `nullbios` (ngdevkit `6962480b`): the first fetch past the vectors at its reset PC (`$C04300`); 8 vector-area reads from the system ROM before `REG_SWPROM` and 12 from the P ROM after, with `o_mon_bios_vec` matching; USER entered once on each side of the write |
| | `boot_vblank`, `boot_prom`, `boot_pass_pc`, `cart_*` (5) | 4 level 1 acknowledges, all after `REG_SWPROM`, each followed by the cartridge's handler, which calls SYSTEM_IO; no watchdog reset; all 102,980 P ROM reads right at delays of 1-4 clocks; the cartridge's `system_init`, `game_entry`, `vblank`, `fix_clear` (all 1,280 fix map entries) and `lsp_1st` (SCB2-SCB4 and sprite 0's tiles), then PASS_PC at 1,621,711 clocks |
| `ng_cart_tb` (`make cart_check`, `examples_check`, not in the 22) | `cart_boot`, `cart_run` | With `nullbios` and ngdevkit-examples `0c64698`: REG_SWPROM between the two USER calls, the hand-off reached; then 8 frames (`01-helloworld`) or 10 (`02-sprite`) with no watchdog reset or halt |
| | `cart_pixels` | Every pixel of the active lines after the hand-off against the fix and sprite references from `ng_lspc`'s VRAM and the cartridge's S and C ROMs: `01-helloworld` 1,957 lines (59 skipped after VRAM writes), 626,240 pixels, 13,968 fix; `02-sprite` 2,269 lines (195 skipped), 726,080 pixels, 19,009 fix and 54,860 sprite; 0 wrong (Questa) |
| | `cart_ports`, `cart_input` | Every port one request at a time at random latencies within its budget (P ROM 258,570 requests in `02-sprite`, S ROM 98,560, C ROM 77,252), no line or row late; with right held from frame 2, sprite 0's X moves by 1 in each of the 7 frames measured; expecting 2, or no button held, fails |
| `ng_cart_tb` with MAME (`make mame_check`, Gate 9) | `sw/ng_mame_cmp.py`, `sw/ng_snd_cmp.py` | All 18 ngdevkit examples (P2 ROMs and bank switching included) against MAME 0.242's `aes`: 17 have every frame not written while drawn equal to MAME's, byte for byte in MAME's colours, and the ADPCM-A and ADPCM-B examples' sound follows MAME's (within 1 dB, the rest 25-29 dB below); `09-horizontal-sync` and `16-sound-music` fail on CPU timing (see the Gate 9 decisions) |
| `ng_ssg_tb` | `ssg_samples`, `ssg_envelope`, `ssg_tick` | All 275,568 samples and envelope levels of a 546-write script equal the reference: tones on each channel at periods 0-4095 and every level, noise at periods 0-31, all 16 envelope shapes at two periods, a restart mid-cycle, random period and mixer changes while counting |
| `ng_adpcma_tb` | `adpcma_samples`, `adpcma_flags`, `adpcma_tick`, `adpcma_vrom` | All 50,069 left and right sums and end flags of a 1,113-write script equal the reference (47,217 of them nonzero): each channel alone and all six, crafted and random data, every pan, level sweeps, key off and on mid-sample, restarts, masked and reset flags, the 20-bit end compare, random traffic; at most 6 V ROM reads a sample |
| | `adpcma_port` | Since Gate 7: the V ROM answers each of 81,690 reads after a random 1-198 clocks (every latency seen, a third at 1, two samples in 16 all at 198, so six reads take 1,188 clocks), junk on its bus otherwise: every sample still equals the reference, on time; with every read at 199 clocks samples go late |
| `ng_adpcmb_tb` | `adpcmb_samples`, `adpcmb_flag`, `adpcmb_tick`, `adpcmb_rom` | All 63,601 outputs and end flags of a 1,010-write script equal the reference (32,741 nonzero, reaching both clamps): crafted and random data at Delta-N 0 to `$FFFF`, a level sweep, every pan, repeat, stop, restart, masked and reset flags, random traffic; at most one ROM read a sample |
| | `adpcmb_port` | Since Gate 7: the ROM answers each of 10,327 reads after a random 1-382 clocks (every latency seen), junk on its bus otherwise: every output still equals the reference, on time; at 383 clocks samples go late |
| `ng_fm_tb` | `fm_samples`, `fm_tick`, `fm_writes` | All 136,922 left and right outputs of a 15,862-event script equal the reference (130,848 of them nonzero): each channel alone and all four with every pan, every algorithm with every feedback level, envelope rates with every key scale, sustain levels and partial key-ons, SSG-EG in all eight modes and switched mid-note, the LFO at every rate, AMS and PMS (and AM with the LFO off), multi-frequency and CSM, the shared frequency latches, detune and multiple at their ends, and 2,500 bursts of random register traffic; a sample every 432 master clocks; every write in before its sample |
| `ng_snd_mix_tb` | `mix_samples`, `mix_tick` | All 7,901 left and right outputs of 268,279 source events equal the reference (3,264 samples with a side at a limit): silence, each source alone, `ng`'s timing with the FM tick 5 or 7 clocks after an SSG tick and in the same clock, the blocks' ranges and the ports' full ranges, both clamps on both sides, 1,500 windows of 0 to 80 SSG ticks at random gaps, and a window that saturates the SSG sum; `o_tick` one clock after each FM tick and the outputs held between. |
| `ng_lspc_tb` | `lspc_reset`, `lspc_raster`, `lspc_vblank`, `lspc_mode_read` | Two instances, 264 and 312 lines, against the bench's own pixel count every clock: 3 frames of 264 x 384 and 312 x 384 pixels, V-blank once per frame at `$1F0` |
| | `lspc_vram`, `lspc_timer`, `lspc_timer_stop`, `lspc_auto_anim` | 2,000 VRAM writes by modulo and 5,377 reads against a model; timer periods value + 1 for 1, 15, 383 and 1000; one shot, D5, D6, D4; no events in the 32 stopped lines; speeds 0 and 2 and the stop bit |
| `ng_palette_tb` | `pal_bank`, `pal_lanes`, `pal_video`, `pal_backdrop` | Both banks in full by word, 2,000 writes by lane, every index of both banks through the video port, the backdrop at `$401FFE` |

The unit benches were checked against injected faults, each of which fails them:
`ng_io_tb` and `ng_irq_tb` (acknowledge bits reversed; a watchdog kick from either lane),
`ng_zmc_tb` (windows 0 and 1 swapped; NMI enabled by any `$x8` port) and `ng_ym2610_tb`
(a 143-clock prescaler; flags set without their enable), `ng_lspc_tb` (the modulo
carried into A15; V-blank a line early; timer periods one pixel short) and
`ng_palette_tb` (byte lanes ignored) and `ng_ssg_tb` (other LFSR taps; the hold level
inverted; fixed levels 2 L; a tone prescaler of 4) and `ng_adpcma_tb` (a 24-bit end
compare; the low nibble first; other index steps; the channel level ignored) and
`ng_adpcmb_tb` (no upper step clamp; one multiplier off by one; no interpolation;
repeat ignored) and `ng_fm_tb`, which caught 11 of 12 (the attack step rounded down;
the LFO period restarting at 1; the SSG-EG hold level `$1FF`; the key code's low bit
from another FNUM; one detune entry, in only 8 samples; the multi-frequency latch
swapped; a CSM key-on that does not end; one PM shift entry; the release rate's low
bits; feedback one shift short; two multi-frequency operators swapped). The twelfth,
the silence threshold at `$37F`, changes nothing: any attenuation from `$340` up gives
0. `ng_snd_mix_tb` fails with each of four (the SSG constant 4160; the SSG left out;
no clamp before the SSG is added; the SSG tick in the FM tick's clock left out).
`ng_gate3_tb` fails with a wrong window 3 address, with a 145-clock prescaler, and
with FM's left and right swapped into `ng_snd_mix` (`g3_mix`, at test 11's first
sample); `ng_gate7_tb` with `/DTACK` not waiting for the acknowledge, the window on
MiB bank instead of bank + 1, and the latch decoded on A19-A5 (`$2FFFE0` up);
`ng_boot_tb` with `REG_SWPROM` ignored (`boot_swprom`), the VRAM modulo stuck at 1 (the
cartridge's `lsp_1st`) and the LSPC's V-blank on level 2 (an exception in `vblank`);
`ng_gate5_tb` with the column pairs swapped (24,428
pixels differ), the nibbles swapped (49,080) and the dark bit inverted (all 71,680),
and since Gate 7's S ROM port with `ng_fix` not waiting for the acknowledge, the row's
bytes in reverse order (frame pixels differ) and acknowledges up to 30 clocks late
(`g5_fix_port`: late rows). Since Gate 7's M ROM port, `ng_zmc_tb` and `ng_gate3_tb` each fail with each of five faults in the M ROM port: `/WAIT` never asserted, the bus byte passed through unlatched, a request every clock of the read instead of a pulse, the ack flag never cleared, and `/WAIT` a clock late. Since its V ROM ports, `ng_adpcma_tb` and `ng_adpcmb_tb` fail with each of seven faults: the read state not waiting for the acknowledge (A and B), the output left at its old early time (A at 16, B at 8), the output a few clocks short of the budget (A at 395, B at 127), and ADPCM-A's request held through the read instead of pulsed. `ng_sprite_tb` fails with each of 13 faults in `ng_sprite`: LO as a plain scale, horizontal flip ignored, a chained X not advanced, empty slots left undrawn, the wrap from size 32 instead of 33, auto-animation's 8-step bit ignored, two bit planes swapped, the inverted half's tile number only 4 bits flipped, skipped slots read from the C ROM (`spr_slots`), vertical flip ignored, line buffers not cleared, a list of 95, and the C ROM stage not waiting for the acknowledge. A fourteenth, size 33 instead of 32 for every line, is equivalent: size 32 already covers all 512. `ng_gate6_tb` fails with the fix and sprite priority swapped in `ng_vout` and with `ng_sprite` given the slow VRAM port in the fix layer's clock.

Prerequisite status:

| Check | Status |
| --- | --- |
| `zil_z80` `make isa_check` | 228 of 228 cases pass at CE_DIV 1 and 6 |
| `zil_z80` ZEXDOC | All 67 groups pass (2026-11-08, image at `/NAS/tools/src/zexdoc/zexdoc.com`); `BUG-033` closed |
| `zil_z80` `make sw_regression` | Passes, 4 of 4, with SDCC 4.6.0 (2026-11-08) |
| `mot_68000` `make regression` | Reported passing by the commits that fixed `VER-017` (`e9230da9`) and `BUG-034` (`2aae62b3`) |
| `mot_68000` bus-cycle length | Done 2026-11-08: `make verilator_bus_cycle_all` passes. A zero-wait cycle is 8 bus states (S0-S7), or 4 CPU clocks, and each wait state is one whole CPU clock. One `i_clk` is one bus state, so the wait-state table above holds with `/DTACK` delayed by one CPU clock per wait. `make gate13` (1606 instruction-timing cases) passes at the whole-CPU level. |

## Staged Design Gates

| Gate | Work | Relative size | Status |
| --- | --- | --- | --- |
| 0 | Prerequisites: CPU fixes, Z80 clock enable, toolchain | M | **Done** (2026-11-08) |
| 1 | Skeleton, clocks, 68000 memory map | S | **Done** (2026-11-08) |
| 2 | I/O, interrupts, watchdog | S | **Done** (2026-11-24) |
| 3 | Z80 sound subsystem without sound | M | **Done** (2026-11-24) |
| 4 | LSPC registers, VRAM, raster timing, palette | M | **Done** (2026-11-24) |
| 5 | Fix layer and video output | S | **Done** (2026-11-24) |
| 6 | Sprites | L | **Done** (2026-12-06): `ng_sprite`: line lists, chaining, shrink (the LO formula), wrap, flips, auto-animation, line buffers, and the C ROM port |
| 7 | Cartridge bus and BIOS boot | M | **Done** (2026-12-06): the P ROM bank latch and request and acknowledge ports for all five ROMs; `nullbios` boots ngdevkit's `01-helloworld` and `02-sprite`, which display correctly (`make examples_check`) |
| 8 | YM2610 sound | L | **Done** (2026-12-06): SSG, ADPCM-A and ADPCM-B (2026-11-24), FM (2026-12-01), the stereo mix (2026-12-06) |
| 9 | Compatibility against a reference | M | **In progress** (2026-12-07): `make mame_check` compares frames and sound with MAME 0.242; 16 of 18 ngdevkit examples match; `09-horizontal-sync` and `16-sound-music` wait on `mot_68000` and `zil_z80` timing fixes |
| 10 | Fit and board bring-up | L | Not started |

The sizes are rough judgments relative to one another, not time estimates. Gates 3 and 4
can run in parallel once Gate 2 is done, and Gate 8 can start after Gate 3.

## Gate Definitions

Define Gate 0 as the prerequisites gate. Restore a passing `mot_68000` regression
(`VER-017`, done in `e9230da9`). Complete `zil_z80` (`BUG-033`), which also grew a
clock-enable input wired in `sms` and `z80_tb`, so the Z80 runs at master / 6 in the single
clock domain. Make SDCC usable on the regression host.
Check the 68000 bus-cycle length against the wait-state table, which assumes 4 clocks with
no wait. Success criteria: `mot_68000` and `zil_z80` regressions pass, including `make
isa_check` and ZEXDOC, and the `sms` bench still passes.

Define Gate 1 as the skeleton gate: `ng`, `ng_clkgen` and `ng_cpu_map`, with work RAM and
behavioral ROM models, the Makefile, filelist and `verilator_all`. Success criteria: a
self-written ROM reaches its pass PC from the reset vector, reads and writes work RAM by
byte and word, and every region in the memory map above is checked for decode, mirroring
and wait states.

Define Gate 2 as the I/O gate: joypad, status and system latch registers (except
`REG_SWPBIOS`/`REG_SWPROM`, which `ng_cpu_map` has had since Gate 1), the priority
encoder for levels 1-3 with `REG_IRQACK`, and a watchdog kicked by a write to `REG_DIPSW`.
Success criteria: register-level directed tests, interrupts taken and acknowledged by
level, and a reset when the watchdog is not kicked. The watchdog period is reported as
unverified on the wiki, so choose and record a value.

Define Gate 3 as the sound subsystem gate without sound, following `snes_apu`: Z80, RAM,
`ng_zmc` banking, the command and reply latches, the NMI gate, and a YM2610 register file
with working timers and IRQ. Success criteria: a 68000 and Z80 round-trip test ROM, all
four bank windows selected by `IN A,(n)` and `IN A,(C)`, and a timer IRQ served at `$38`.

Define Gate 4 as the video-register gate: VRAM with address, data and modulo access,
`REG_LSPCMODE` raster counter, 32-bit timer on the pixel clock, V-blank and timer
interrupts, auto-animation counter, and palette RAM with banks, shadow and reference
color. Success criteria: directed tests for each register, and the line and frame counts
measured in simulation for both 264- and 312-line modes.

Define Gate 5 as the fix-layer gate: map fetch, S ROM fetch, pixel output through the
palette, and sync. Success criteria: a self-written ROM draws a text screen, and the frame
matches a stored image pixel for pixel.

Define Gate 6 as the sprite gate: the even and odd line sprite lists, the 381 and 96
limits, vertical and horizontal shrink with the LO lookup, chaining, wrap, the size-33
special case, auto-animation, and line buffers cleared to the backdrop. Success criteria:
directed frame checks for each feature, including a line with more than 96 sprites, and
matching images for the same ROMs on the reference. LO is a lookup ROM from the original
system, so confirm how it can be supplied before committing anything derived from it
(resolved: `ng_sprite` computes it from ngdevkit's formula; see Phase 3).

Define Gate 7 as the cartridge gate: request and acknowledge ports for all five ROMs, P
ROM bank latch, and `REG_BRDFIX` behavior; the `REG_SWPBIOS` latch comes from Gate 1 and is
used here for the BIOS hand-off. Success criteria: the open
BIOS boots, hands off to an ngdevkit example, and the example displays correctly.

Define Gate 8 as the sound gate: replace the Gate 3 register file with SSG, then ADPCM-A,
ADPCM-B and FM, each verified before the next, and mix to one signed stereo output.
Success criteria: directed tests, then sample-by-sample comparison with a software
reference in the manner of `make dsp_ref_check`. Using
[ymfm](https://github.com/aaronsgiles/ymfm) as that reference needs its license and YM2610
support checked first.

Define Gate 9 as the compatibility gate. Success criteria: all ngdevkit examples run,
frame hashes and audio match MAME over a fixed input script, and any commercial title
tested from a user-supplied image is recorded in a results table with its known failures.

Define Gate 10 as the board gate: `iadtm_fpga/altera/cyclone_iv/qmtech_ep4cgx150/ng`, the
SDRAM arbiter, a ROM loader, a VGA scan doubler for the 15.6 kHz video, and audio output.
Success criteria: fit and timing closure at the required clocks, then a ROM running on the
board. Physical work depends on `HW-004`, the open configuration failure on this board.

## Directory Layout

This unit (`iadtm_ip/units/consoles/ng`) will hold the board-independent core:

- `hdl/` - `ng.sv` and the modules listed under [Reuse Inventory](#reuse-inventory)
- `hvl/` - one bench per module, plus system benches, the ROM model and `ng_map_ref.svh`
- `inc/` - `ng_filelist.mk`
- `sw/` - self-written test ROMs and tools; `sw/out/` holds the generated images (git-ignored; `make sw` rebuilds them)
- `Makefile`
- `README.md`

Board wrappers will live under `iadtm_fpga/altera/cyclone_iv/qmtech_ep4cgx150/ng`.

## Software Setup

Bench ROMs need a 68000 assembler and SDCC for the Z80. Use the `vasm` wrapper at
`mot_68000/sw/bin/vasm`, which also runs on `alm8compute`; see the
[`mot_68000` README](../../cpu/mot_68000/README.md). SDCC 4.6.0 is at `/NAS/tools/sdcc/4.6.0`,
which `iadtm_ip/inc/tools.mk` puts on `PATH` (`SDCC_HOME`). Its `bin/` wraps each tool to run
through a newer glibc, since `alm8compute` has 2.28 and SDCC needs 2.33; see its `README.txt`.

**ROM images:** benches take paths through Make variables, as `snes` does with `SNES_ROM`.
Repository tests use self-written ROMs and the open-source BIOS from
[ngdevkit](https://github.com/dciabrin/ngdevkit) (LGPL-3.0), built outside the repository
and never committed.

**ngdevkit:** building `nullbios` needs ngdevkit's `m68k-neogeo-elf` toolchain, built from
[ngdevkit-toolchain](https://github.com/dciabrin/ngdevkit-toolchain) (`5479fbf`; binutils
2.44, GCC 15.3.0, newlib 4.0.0) into `/NAS/tools/ngdevkit-toolchain` on 2026-12-06. It
needs no root: GCC builds GMP, MPFR and MPC in its tree, and `make ... MAKEINFO=true`
skips the manuals when texinfo is missing. Then, with the toolchain on `PATH`:

```bash
git clone -c core.autocrlf=false https://github.com/dciabrin/ngdevkit.git
cd ngdevkit && autoreconf -i
./configure --enable-external-toolchain --disable-examples
make -C include && make -C runtime libngdevkit.a libsyscalls.a
make -C nullbios rom/aes-bios.bin           # 128 KiB, byte-swapped
```

`core.autocrlf=false` matters where git converts line endings: CRLF breaks autoconf.
`nullbios` alone needs neither ngdevkit's SDCC nor gdb; the AES has no BIOS sound ROM.

**ngdevkit examples** (`make examples_check`) need the rest of ngdevkit, installed, and
its Z80 SDCC (SDCC 4.4.0 with ngdevkit's patches, `z80-neogeo-ihx-*`), built from the
same ngdevkit-toolchain tree into the same prefix (bison, flex, g++ and boost headers;
73 s with ccache). The examples' assets need ImageMagick's `convert`; without root,
Ubuntu 22.04's packages (`imagemagick-6.q16`, `libmagickcore-6.q16-6`,
`libmagickwand-6.q16-6`, `imagemagick-6-common`, `liblqr-1-0`, `libfftw3-double3`) were
fetched with `apt-get download`, unpacked with `dpkg -x` into `/NAS/tools/imagemagick`,
and run through a `bin/convert` wrapper that sets `LD_LIBRARY_PATH` and the
`MAGICK_*_PATH` variables. ngdevkit's `tiletool.py` imports `typing.Self` (Python 3.11);
with Python 3.10 the installed copy was patched to fall back to a string when it is
missing (it only annotates). On 2026-12-06:

```bash
cd ngdevkit-toolchain && make prefix=/NAS/tools/ngdevkit-toolchain MAKEINFO=true build/ngsdcc install-ngsdcc
cd ngdevkit && ./configure --prefix=/NAS/tools/ngdevkit --enable-external-toolchain --disable-examples
make build-tools && make install-tools install-pkgconfig   # not `make`: it builds emudbg for GnGeo
git clone -c core.autocrlf=false https://github.com/dciabrin/ngdevkit-examples.git
cd ngdevkit-examples && autoreconf -i && PKG_CONFIG_PATH=/NAS/tools/ngdevkit/share/pkgconfig ./configure
make -C 01-helloworld cart && make -C 02-sprite cart    # the ROMs in build/rom; the
                                                        # GnGeo zip after them fails, unneeded
```

with `/NAS/tools/ngdevkit/bin`, `/NAS/tools/ngdevkit-toolchain/bin` and the ImageMagick
wrapper's directory on `PATH`.

**The other examples** (03-18, Gate 9) build the same way (`make -C <example> cart`), with
two more fixes on 2026-12-06. ngdevkit's `paltool.py` imports `itertools.batched` (Python
3.12); the installed copy was patched to define it from `islice` when it is missing. The
sound examples convert their samples with SoX, including MP3 input; Ubuntu 22.04's
`sox`, `libsox3`, `libsox-fmt-base`, `libsox-fmt-mp3`, `libmad0`, `libid3tag0` and
`libopencore-amr*` packages were unpacked into `/NAS/tools/sox`, with a `bin/sox` wrapper
that sets `LD_LIBRARY_PATH`. SoX finds its format plugins through a directory compiled
into `libsox.so.3`, which `LTDL_LIBRARY_PATH` did not override, so that string was
patched in the unpacked copy to `/NAS/tools/sox/plugins`, a link to the plugins (the
original is kept as `.orig`). Every example then builds, 13 and 14 with a P2 ROM.

**MAME** (`make mame_check`, Gate 9) is MAME 0.242, Ubuntu 22.04's `mame` package with
`libportaudio2`, `libportmidi0`, `libpugixml1v5`, `libsdl2-ttf-2.0-0` and `libutf8proc2`,
unpacked with `dpkg -x` into `/NAS/tools/mame` and run through `bin/mame`, a wrapper that
sets `LD_LIBRARY_PATH` and SDL's dummy video and audio drivers, so it runs without a
display. `mame_check` runs its `aes` driver with `nullbios`'s `aes.zip` as the BIOS and
the `neogeo.xml` hash file ngdevkit writes beside each example's ROMs, and drives it with
`sw/ng_mame_dump.lua`. MAME warns that `neo-epo.bin` has the wrong checksum, which is
expected, as the image is `nullbios`, not the original BIOS. Two things about MAME 0.242
the scripts work around: in a `frame_done` callback, `screen:pixels()` gives the picture
drawn during the frame before, so the script numbers it that way (see the Gate 9
decisions), and `machine:exit()` from Lua crashes MAME while it shuts down, after the
files are written, so the recipe checks for the last frame's file rather than MAME's exit
status. `-wavwrite` records the sound with `-sound none` as well.

```bash
make -C 03-sprite-animation cart              # likewise 04-18
make mame_check NGDEVKIT=<ngdevkit> CART=<examples>/02-sprite/build/rom/02_sprite \
     MAME=/NAS/tools/mame/bin/mame JOY=08 JOY_FRAME=4
```

## Verification Strategy

1. Unit-level:
   - directed register and decode tests for each module.
2. Top-level simulation:
   - self-written ROMs, then the open BIOS and ngdevkit examples.
3. Reference comparison:
   - frame hashes and audio against MAME, and a software reference for the YM2610.
4. FPGA smoke:
   - sync stability, then a ROM running on the board at Gate 10.

## Risks and Mitigations

- SDRAM bandwidth risk:
  - One 64 us line needs at most 96 x 8 bytes of sprite data and 40 x 4 bytes of fix data:
    928 bytes, or 14.5 MB/s. At about 100 ns for each 8-byte burst at 100 MHz, 96 sprites
    take about 10 us of the line. This is an estimate; only a Gate 10 simulation with
    refresh and the real latency will prove it.
  - Mitigate by putting C ROM on the 64 MiB Tang module, and P, M, S and V ROM on the 32
    MiB on-board part, so graphics fetches do not compete with the CPUs.
- ROM capacity risk:
  - MiSTer reports that about 96% of the library fits in 64 MiB, and the rest needs 128
    MiB.
- FPGA memory pressure:
  - Work RAM, VRAM, palette and Z80 RAM total 150 KiB, about 1.2 Mbit or 19% of the
    device's 6.6 Mbit of M9K. Mitigate by keeping ROMs in SDRAM.
- CPU timing risk:
  - `mot_68000` has closed timing at a 16.67 MHz CPU clock on the XC5VLX50T, but has not
    been fitted on Cyclone IV at the 12 MHz required here. `zil_z80` changed substantially
    for Gate 0, and its synthesis results predate that.
- Sound complexity risk:
  - Mitigated by booting on the Gate 3 stub and building FM last; FM is done and
    matches ymfm sample for sample.
- Board risk:
  - The board has an open configuration failure (`HW-004`), and its I/O board README lists
    no audio output, so Gate 10 must add one.

## Immediate Next Actions

1. Gate 9: fix the `mot_68000` and `zil_z80` timing that `make mame_check` found (see
   the Gate 9 decisions), each with its own regression case, then run
   `09-horizontal-sync` and `16-sound-music` again; record any commercial title a user
   supplies.
2. Gate 10: the board's SDRAM arbiter must meet every port's budget (C ROM 12 clocks,
   S ROM 29, P ROM within the wait states, V ROMs 198 and 382).

## Open Items

- The LO shrink table: resolved 2026-12-06. `ng_sprite` computes ngdevkit's
  `zoom-rom.py` formula (see Phase 3), so nothing derived from the original is
  committed.
- Sprite timing against the LSPC: `ng_sprite` builds line L + 2's list during line L
  and keeps the lists to itself instead of writing them to VRAM `$8600-$86FF`, so a
  program that changes sprite blocks mid-frame, or reads `$8600`, can see a
  difference from MAME of a line or two (see Phase 3). Gate 9 so far:
  `03-sprite-animation`, which rewrites sprites while every frame is drawn, matches
  MAME frame for frame; `09-horizontal-sync`, which moves a sprite on every line, can
  settle it once `mot_68000`'s timing is fixed (see the Gate 9 decisions).
- Sprite 0 in the empty slots follows MAME's comment on the hardware, not a board.
- The C ROM must answer within 12 clocks (13 still works, 14 does not); Gate 10's SDRAM
  arbiter has to meet that with the other ports.
- `nullbios` never sends the Z80 a command: resolved 2026-12-07. The sound examples
  (`06`, `15`, `16`) send their own, and nullsound runs all three in `ng` as in MAME.
- CPU timing against MAME (Gate 9): `mot_68000` takes 4 clocks too many over
  `tst.w d16(sp)` and a taken `bne.s`, and `zil_z80` at `ng`'s clock enable 2 T-states
  too many an instruction. They are the only differences `make mame_check` finds in the
  ngdevkit examples (see the Gate 9 decisions); both are to be fixed in their units.
- The raster at reset: `ng` starts at line `$F8`, MAME at `$1F0`. A board would settle
  which, if either, is right; no example depends on it.
- The ngdevkit BIOS: decided 2026-12-06. `nullbios` (LGPL-3.0, commit `6962480b`) is
  used as an outside bench image only, built with ngdevkit's toolchain (see Software
  Setup); nothing of it is committed.
- The FM registers are flip-flops (16 operators x 7 registers, and their state);
  Gate 10 should move the operator registers and state to block RAM, which the
  one-operator-at-a-time sequencer allows.
- The watchdog period: 3,244,032 master clocks (eight frames, as MAME has it) is a
  choice, not a measurement, until a board is timed.
- Whether reset clears the system latch on the real board; `ng_io` clears it.
- The YM2610 busy flag: `ng_ym2610` is never busy. Drivers that time their writes by
  polling it run unchanged, but the real chip's busy times are not modeled.
- `REG_LSPCMODE` read bit 3 as the 312-line mode, and the pixel at which D6 reloads the
  timer (see the Gate 4 decisions), want confirming against the wiki or a board.
- The ADPCM-B interpolation and level scale (see the Gate 8 decisions).
- The mix's levels follow ymfm and MAME's routing, not a board: the SSG's weight
  against FM, ADPCM-A 0.56 dB above ymfm's, and the DC offset an SSG tone adds (see
  the Gate 8 decisions). A board recording would settle them.
- The ADPCM-A volume curve (see the Gate 8 decisions).
- The SSG's levels and clock divider (see the Gate 8 decisions) are from the YM2149's
  documentation, not measured on a YM2610.
- The fix tile format's pair and nibble order, and the color conversion (see the Gate 5
  decisions), want confirming against a real S ROM and a board.
- The YM2610 register files are cleared by reset and held in flip-flops (4,096 of them);
  Gate 10 should move them to block RAM, or keep only the registers the channels use.
- `zil_z80` omits undocumented forms such as `IXH`/`IXL` and `SLL`, and IM 0 supports only
  an `RST` on the bus. Check whether any target software needs them.

## References

- [NeoGeo Development Wiki](https://wiki.neogeodev.org/): memory map, registers, VRAM,
  sprites, display timing, palettes, Z80 ports, interrupts, watchdog
- [ngdevkit](https://github.com/dciabrin/ngdevkit): open-source SDK and BIOS
- [NeoGeo MiSTer](https://github.com/MiSTer-devel/NeoGeo_MiSTer): an existing FPGA core,
  used here only for its library size figures
- [Chameleon 64 port notes](https://retroramblings.net/?p=1999): SDRAM scheduling
  experience

## Revision History

| Date | Commit | Gate | Summary |
|------|--------|------|---------|
| 2026-11-05 | `d211f57a` | Plan | Gates 0-10, system summary and decisions: AES first, one master clock domain, and a YM2610 written here. |
| 2026-11-07 | `d211f57a` | Plan | Moved to the section layout of the other console READMEs; Gate 0 status updated. |
| 2026-11-08 | `3ef2f900` | 0 | 68000 bus-cycle length checked against the wait-state table. |
| 2026-11-08 | `56650c17` | 0 | SDCC 4.6.0 usable on `alm8compute`; `zil_z80` `sw_regression` passes. |
| 2026-11-08 | `220c4b09` | 0 | ZEXDOC passes on `zil_z80` after three decode fixes; `BUG-033` closed, Gate 0 complete. |
| 2026-11-08 | `0b97722c` | 1 | Gate 1: `ng`, `ng_clkgen`, `ng_cpu_map`, ROM models, the `sw/ng_gate1.s` test ROM and three benches; decode decisions recorded under the memory map. |
| 2026-11-24 | `a28f61bf` | 2 | Gate 2: `ng_io`, `ng_irq` and `ng_watchdog` inside `ng`, the `sw/ng_gate2.s` test ROM, `ng_gate2_tb` and three unit benches; `ng_tb` and `sw/ng_gate1.s` read the real I/O registers; I/O decisions recorded under the memory map. Gate 0 status corrected to done. |
| 2026-11-24 | `b93932f1` | 3 | Gate 3: the Z80 inside `ng` with `ng_zmc`, its 2 KiB RAM and `ng_ym2610`'s registers and timers; an M ROM port replaces the Z80 command and reply ports; `sw/ng_gate3.s` and `sw/ng_gate3_z80.s`, `ng_gate3_tb` and two unit benches; the Gate 1 and 2 benches run `sw/ng_idle_z80.s`; Z80 decisions recorded under the memory map. |
| 2026-11-24 | `c60d420f` | 4 | Gate 4: `ng_lspc` (registers, VRAM, raster in both line modes, timer, V-blank, auto-animation) and `ng_palette` (two banks, video port) inside `ng`, replacing the LSPC and palette ports; `sw/ng_gate4.s`, `ng_gate4_tb` and two unit benches; the Gate 1 ROM checks the real LSPC and palette; LSPC decisions recorded under the LSPC plan. |
| 2026-11-24 | `3ef04747` | 5 | Gate 5: `ng_fix` (fix map and S ROM fetch) and `ng_vout` (palette colors to RGB, shadow, syncs) inside `ng`, with a VRAM read port in `ng_lspc`, an S ROM port and video outputs; `sw/ng_gate5.s`, `sw/ng_gate5_gen.py` and `ng_gate5_tb`, whose two frames match the generator's pictures pixel for pixel; fix decisions recorded under the LSPC plan. |
| 2026-11-24 | `86b04ebb` | 8 | Gate 8, first step: `ng_ssg` (three tones, noise, the 32-step envelope, the mixer) inside `ng_ym2610`, on `ng`'s new `o_snd_ssg`; `ng_ssg_tb` against `sw/ng_ssg_gen.py`'s model, every sample; a Z80 SSG tone in `ng_gate3_tb`; SSG decisions recorded under the YM2610 plan. |
| 2026-11-24 | `1be2d95b` | 8 | Gate 8, ADPCM-A: `ng_adpcma` (six channels from the V ROM, end flags in status 1) inside `ng_ym2610`, with a V ROM port and ADPCM-A outputs on `ng`; `ng_adpcma_tb` against `sw/ng_adpcma_gen.py`'s model, every sample; a Z80 ADPCM-A sample in `ng_gate3_tb`; ADPCM-A decisions recorded under the YM2610 plan. |
| 2026-11-24 | `f799f322` | 8 | Gate 8, ADPCM-B: `ng_adpcmb` (delta-T ADPCM at a Delta-N rate, repeat, end flag in status 1 D7) inside `ng_ym2610`, with its own ROM port and outputs on `ng`; `ng_adpcmb_tb` against `sw/ng_adpcmb_gen.py`'s model, every sample; a Z80 ADPCM-B sample in `ng_gate3_tb`; ADPCM-B decisions recorded under the YM2610 plan. |
| 2026-12-01 | `63ddd08f` | 8 | Gate 8, FM: `ng_fm` (four channels of four operators, algorithms, feedback, envelopes with SSG-EG, LFO, multi-frequency, CSM) inside `ng_ym2610`, on `ng`'s new `o_snd_fm_*`; formula-generated sine and exponent tables; `ng_fm_tb` against `sw/ng_fm_gen.py`'s model, every sample; `make fm_ref_check` against ymfm; a Z80 FM note through both ports in `ng_gate3_tb`; FM decisions recorded under the YM2610 plan. |
| 2026-12-06 | `dbb268e4` | 8 | Gate 8 done: `ng_snd_mix` in `ng` mixes FM, ADPCM-A and ADPCM-B (clamped to 16 bits, as ymfm does) with the SSG averaged to the FM rate (weighted by MAME's Neo Geo routing) to signed 16-bit stereo on `ng`'s new `o_snd_tick`, `o_snd_l` and `o_snd_r`; `ng_snd_mix_tb` against `sw/ng_snd_mix_gen.py`'s model, every sample; `g3_mix` in `ng_gate3_tb`; mix decisions recorded under the YM2610 plan. |
| 2026-12-06 | `dbb268e4` | 7 | Gate 7, first step: `ng_cart` in `ng` with the P ROM bank latch (`$2FFFF0-$2FFFFF`, D2-D0) and a request and acknowledge P ROM port (`o_prom_req`, `i_prom_ack`); `ng_cpu_map` holds `/DTACK` for the acknowledge; the system benches answer one clock after each request; `sw/ng_gate7.s` and `ng_gate7_tb` with random acknowledge delays; cartridge decisions, `REG_BRDFIX` on an AES and the ngdevkit findings recorded. |
| 2026-12-06 | `dbb268e4` | 7 | Questa: `make questa_all` passes all 20 benches; `ng_io_tb`, `ng_irq_tb`, `ng_lspc_tb`, `ng_palette_tb`, `ng_ym2610_tb` and `ng_zmc_tb` avoid a Questa 2021.1 `+acc` fault on size casts of `$urandom`; `ng_lspc_tb` connects the VRAM read port. |
| 2026-12-06 | `dbb268e4` | 7 | Gate 7, BIOS boot: `make bios_boot_check NGDEVKIT=<dir>` boots ngdevkit's `nullbios` (built outside, byte-swapped into `sw/out/`) in the new `ng_boot_tb` with the self-written cartridge `sw/ng_boot_cart.s`: SystemInit, `REG_SWPROM`, Game entry, VBlank through SYSTEM_IO, FIX_CLEAR and LSP_1ST; ngdevkit toolchain and build recorded under Software Setup. |
| 2026-12-06 | `940e6a27` | 7 | Gate 7, S ROM port: `ng_fix` asks for one tile row a request (`o_fixrom_req`, {tile, row}) and takes its four bytes with `i_fixrom_ack` within 29 clocks; `o_mon_fix_late` flags a late row; `ng_gate5_tb` answers after 1-29 clocks and its frames still match (`g5_fix_port`). |
| 2026-12-06 | `940e6a27` | 7 | Gate 7, M ROM port: `ng_zmc` asks for each M ROM byte (`o_mrom_req`) and holds the Z80's `/WAIT` low until `i_mrom_ack`, which costs no time within 4 clocks; `ng_gate3_tb` answers after 1-16 clocks (`g3_mrom_port`), `ng_zmc_tb` after 1-8 (`zmc_mrom_port`); `zil_z80` takes an interrupt only at T1 of a fetch, so a fetch held by `/WAIT` is never cut short. |
| 2026-12-06 | `940e6a27` | 7 | Gate 7, V ROM ports: ADPCM-A and ADPCM-B ask for each byte (`o_vrom_req`, `o_vromb_req`) and take it with an ack; their outputs move to 400 of 432 and 128 of 144 YM2610 clocks into the sample, which gives each read 198 and 382 master clocks; `o_mon_vrom_late` flags a late sample. `ng_adpcma_tb`, `ng_adpcmb_tb` (`adpcma_port`, `adpcmb_port`) and `ng_gate3_tb` (`g3_vrom_port`) answer at random latencies up to the budgets. Bench responders make one nonblocking assignment a clock to each acknowledge (a Questa 2021.1 quirk). |
| 2026-12-06 | `ed07b68b` | 6 | Gate 6: `ng_sprite` in `ng` (line lists, chaining, the LO formula, horizontal shrink, wrap, flips, auto-animation, line buffers) with a C ROM port (`o_crom_req`, {tile, row}, 8 bytes within 12 clocks) and `o_mon_spr_late`; a fast VRAM read port in `ng_lspc`, the slow one shared with `ng_fix`; sprites in `ng_vout` between the backdrop and the fix layer; `ng_sprite_tb` and `ng_gate6_tb` against a MAME-derived reference (`hvl/ng_spr_ref.svh`), every pixel; `sw/ng_gate6.s`; sprite decisions recorded under the LSPC plan. |
| 2026-12-06 | `5d0cecfe` | 7 | Gate 7 done: `make cart_check` and `examples_check` boot ngdevkit's `01-helloworld` and `02-sprite` through `nullbios` in the new `ng_cart_tb`, every ROM on its port, every pixel against the fix and sprite references from the real S and C ROMs (`NG_SPR_CROM` in `ng_spr_ref.svh`), frames written as PPM, the joystick moving the sprite; ngdevkit's Z80 SDCC, install and examples build recorded under Software Setup. |
| 2026-12-07 | `c0fcb290` | 9 | Gate 9, first step: `make mame_check` runs a cartridge in `ng_cart_tb` and in MAME 0.242's `aes` (`sw/ng_mame_dump.lua`) with the same BIOS and input script; `sw/ng_mame_cmp.py` requires every frame not written while drawn to equal MAME's in MAME's colours, `sw/ng_snd_cmp.py` the sound to follow MAME's; `ng_cart_tb` gains P2 ROMs, `+STATUS_A`, `+MIN_LINES`, `+MROM_LAT`, `+WATCH`, and writes the sound and YM2610 writes; 16 of 18 ngdevkit examples match, `09-horizontal-sync` and `16-sound-music` fail on `mot_68000` and `zil_z80` timing; building examples 03-18 and MAME recorded under Software Setup. |
