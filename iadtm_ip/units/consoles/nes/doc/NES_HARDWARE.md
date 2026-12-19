# NES — Hardware Description

How the `nes` RTL works: what each block is, how it is clocked, how the blocks talk to
each other, and why they are built the way they are. The original console comes in
only where it explains a design choice.

For status and commands see the [README](../README.md); for the gate definitions see
[NES_GATES.md](NES_GATES.md).

## Contents

1. [The Big Picture](#1-the-big-picture)
2. [Clocks and Reset](#2-clocks-and-reset)
3. [The CPU](#3-the-cpu)
4. [The CPU Bus: `nes_cpu_map`](#4-the-cpu-bus-nes_cpu_map)
5. [Work RAM: `nes_cpu_ram`](#5-work-ram-nes_cpu_ram)
6. [The Picture Side, Split in Three](#6-the-picture-side-split-in-three)
7. [PPU Registers: `nes_ppu_regs`](#7-ppu-registers-nes_ppu_regs)
8. [Raster Timing: `nes_2c02_timing`](#8-raster-timing-nes_2c02_timing)
9. [The Hardware Renderer: `nes_vga_bg_test`](#9-the-hardware-renderer-nes_vga_bg_test)
10. [The Reference Renderer (Simulation)](#10-the-reference-renderer-simulation)
11. [Sound: `nes_apu`](#11-sound-nes_apu)
12. [DMA: `nes_oam_dma` and `nes_dmc_dma`](#12-dma-nes_oam_dma-and-nes_dmc_dma)
13. [Controllers: `nes_joypad`](#13-controllers-nes_joypad)
14. [The Cartridge: `nes_cart` and the Mappers](#14-the-cartridge-nes_cart-and-the-mappers)
15. [Build-Time Options](#15-build-time-options)
16. [Known Limits](#16-known-limits)

---

## 1. The Big Picture

The original NES has two main chips: the **2A03** (a 6502 CPU with the sound unit and
DMA on the same die) and the **2C02** picture processor. Each has its own bus. The CPU
sees work RAM, the picture processor's eight registers, the sound and controller
registers, and the cartridge's program ROM (PRG). The picture processor sees the
cartridge's pattern memory (CHR) and 2 KB of video RAM for the background maps. The
cartridge sits on both buses, which is how a **mapper** chip on the cartridge can bank
memory on either side.

The RTL keeps that split, with two clock domains:

```
                      i_clk (50 MHz board clock)
                              |
                         divide by 2
                              |
             w_sys_clk (25 MHz) ---------------------------+
             |                                             |
     phase accumulator -> PPU dot tick (5.37 MHz average)  |
             |                                             |
     every 3rd tick -> w_cpu_clk (1.79 MHz)                |
             |                                             |
   CPU SIDE (w_cpu_clk)                   PICTURE SIDE (w_sys_clk)
   +--------------------------------+     +-------------------------------+
   | mos_6502                       |     | nes_2c02_timing               |
   | nes_cpu_map                    |     |   dot, scanline, vblank, A12  |
   |   nes_cpu_ram   (2 KB)         |     | nes_vga_bg_test               |
   |   nes_ppu_regs  ($2000-$2007) -+---->|   palette, nametables, OAM,   |
   |   nes_apu       ($4000-$4017)  |     |   CHR, sprite logic, VGA out  |
   |   nes_oam_dma, nes_dmc_dma     |<----+   sprite 0 hit, overflow      |
   |   nes_joypad x 2               |     +-------------------------------+
   |   nes_cart -> nes_mapperN      |
   +--------------------------------+
```

The hierarchy, as instantiated:

```
nes
├── nes_2c02_timing
├── mos_6502                      (iadtm_ip/units/cpu/mos_6502)
├── nes_cpu_map
│   ├── nes_cart
│   │   └── nes_mapper0 | 1 | 2 | 3 | 4 | 5 | 7  (one, chosen at elaboration)
│   │       └── nes_prg_banks
│   ├── nes_cpu_ram
│   ├── nes_ppu_regs
│   ├── nes_oam_dma
│   ├── nes_dmc_dma
│   ├── nes_joypad (player 1)
│   ├── nes_joypad (player 2)
│   └── nes_apu
└── nes_vga_bg_test
```

`nes_2c02_reference` (with `nes_2c02_background`, `nes_2c02_sprite_eval` and
`nes_2c02_framebuffer`) is a second, separate renderer used only in simulation as a
reference. It is not inside `nes` (section 10).

### Top-level ports

| Port | Direction | Meaning |
| --- | --- | --- |
| `i_clk` | in | 50 MHz board clock |
| `i_rst_n` | in | Reset, active low |
| `i_btn1_*_n`, `i_btn2_*_n` | in | The eight buttons of each pad, active low |
| `o_vga_hsync`, `o_vga_vsync` | out | VGA syncs |
| `o_vga_r`, `o_vga_g`, `o_vga_b` | out | 8 bits per colour |
| `o_audio_level` | out | The APU mix, 0-255, on the CPU clock |
| `o_beep` | out | 1 when the mix is 32 or more (a crude one-bit output) |
| `o_ext_prg_adr`, `i_ext_prg_rdat` | out / in | PRG ROM outside the core (`NES_EXTERNAL_PRG` only) |
| `o_fb_we`, `o_fb_x`, `o_fb_y`, `o_fb_idx` | out | One pixel per write, as a palette index (`NES_FRAME_BUFFER` only) |

The board top (for example `nes_zedboard_top`) supplies the clock, drives the pads
from buttons, turns `o_audio_level` into codec samples, and either uses the VGA
outputs directly or captures the frame-buffer stream.

## 2. Clocks and Reset

### The system clock

`nes` divides `i_clk` by two to make `w_sys_clk`, 25 MHz. That is the VGA pixel clock
for 640 x 480, so the renderer runs on it directly, and so does the raster timing.

### The PPU dot tick

The real 2C02 draws one dot per 5,369,318 Hz cycle (NTSC). 25 MHz is not a whole
multiple of that, so `nes` uses a **phase accumulator**. On every system clock it adds
5,369,318 to a 25-bit register. When the sum reaches 25,000,000 it subtracts
25,000,000 and asserts `w_ppu_tick` for that clock:

```
tick = (phase + 5_369_318 >= 25_000_000)
phase <= tick ? phase + 5_369_318 - 25_000_000 : phase + 5_369_318
```

That gives about 0.215 ticks per system clock, so a tick comes every 4 or 5 clocks,
never two in a row, and the long-run average is exactly the NTSC dot rate. Every block
that advances "one dot" does it on a clock where `w_ppu_tick` is high. The dot is a
clock enable, not a clock.

### The CPU clock

The 2A03 runs one CPU cycle per three dots. A two-bit counter (`r_ppu_dot_phase`)
counts ticks 0, 1, 2, 0, ... On the tick where it wraps, `r_cpu_clk_pre` goes high for
one dot, so the waveform is high for one dot and low for two. One CPU cycle is three
dots, about 14 system clocks, and the average rate is 1.79 MHz.

`w_cpu_clk` is a real clock, generated in logic. Everything on the CPU side runs on
it: the 6502, the address decode, work RAM, the APU, the DMA engines, the joypads and
the mapper.

**Why it changes on the falling edge.** The raster timing changes vblank, dot and A12
on the system clock's rising edge. If the CPU clock also rose on that edge, CPU-side
flops would sample those signals at the instant they change. Simulators then disagree
(one takes the new value, another the old one), and on an FPGA it is a hold race.
So `r_cpu_clk` copies `r_cpu_clk_pre` on the **falling** edge of `w_sys_clk`, half a
system clock later. A CPU edge then never coincides with a picture-side change: the
CPU side samples PPU signals that settled half a clock earlier, and the picture side
picks up CPU outputs on its next rising edge.

A board build must constrain `w_cpu_clk` as a generated clock (the ZedBoard XDC
defines it from the system clock's edges) and check the paths between the two domains.

### Crossing between the domains

The two sides exchange levels, not pulses:

- **Picture to CPU:** vblank, sprite 0 hit, sprite overflow, the scanline number and
  the A12 level are steady for many system clocks around each CPU edge, so the CPU
  side reads them directly.
- **CPU to picture:** PPU register values (control, mask, scroll, address, OAM data)
  are registers on the CPU clock. A write strobe stays high for a whole CPU cycle
  (about 14 system clocks), and the renderer writes the same address and data on each
  of them, so the write lands whichever clock it is seen on.

Three signals need more care because the original chips sample them partway through
a CPU cycle:

| Signal | What `nes` does |
| --- | --- |
| Rendering enable | A `$2001` write reaches the 2C02 during the CPU's second half-cycle, before the register updates. `nes` feeds the raster timing the new value from the last dot of the write cycle, one dot early, so the odd-frame dot skip lands on the right dot. |
| Vblank start and end | `r_ppu_vbl_first_dot` and `r_ppu_vblend_first_dot` record whether vblank began or ended on the first dot of a CPU cycle. `nes_ppu_regs` uses them to decide whether a `$2002` read or `$2000` write in that cycle beat the flag change (section 7). |
| A12 for the MMC3 | A12 is sampled once per CPU cycle, after the cycle's second dot, and held (`r_ppu_a12_cyc`). That point is calibrated to the MMC3 timing test ROMs. |

### Reset

`i_rst_n` resets the clock divider. A two-stage synchronizer makes `w_sys_rst_n`: it
asserts **asynchronously** the moment `i_rst_n` falls (the divider has stopped, so a
synchronous clear would never be seen) and releases after two system clocks. The CPU
side leaves reset only after three CPU clock edges (`r_cpu_rst_cnt`), so the 6502
always sees a clean clock first.

## 3. The CPU

The CPU is the repository's [`mos_6502`](../../../cpu/mos_6502/README.md): a
multi-cycle 6502 that does one bus transaction per clock, like the real part. Its own
README is a full teaching guide to its internals. `nes` builds it with:

| Parameter | Value | Why |
| --- | --- | --- |
| `DECIMAL_ENABLE` | 0 | The 2A03 keeps the D flag, but ADC and SBC always work in binary |
| `UNDOCUMENTED` | 1 (default) | Games and test ROMs use the NMOS unofficial opcodes (`LAX`, `SLO` and others) |
| `RW_DURING_STALL` | 0 (default) | Only DMA stalls this CPU, and DMA takes the bus itself |

| CPU port | Connected to |
| --- | --- |
| `i_clk` | `w_cpu_clk` |
| `o_adr`, `o_dat`, `o_rd_wr_n` | `nes_cpu_map` |
| `i_dat` | `nes_cpu_map`'s read mux, combinational |
| `i_ready_n` | Low while OAM or DMC DMA owns the bus |
| `i_nmi_n` | `nes_ppu_regs` (vblank NMI) |
| `i_irq_n` | APU frame and DMC IRQs ANDed with the mapper IRQ |

The core takes read data on the clock edge that ends the cycle in which it drove the
address. Everything it reads must therefore answer within one CPU cycle, about 14
system clocks. That rule shapes work RAM (section 5) and PRG ROM (section 14).

The cycle-by-cycle bus behaviour (dummy reads, the extra cycles of read-modify-write
instructions, interrupt polling, interrupt hijacking) matches the NMOS 6502, because
mappers and the PPU can see every bus access.

## 4. The CPU Bus: `nes_cpu_map`

`nes_cpu_map` is the CPU's interconnect. The 6502 drives only an address, a direction
and write data; this module decides what answers.

### Address decode

| Address | Answers | Notes |
| --- | --- | --- |
| `$0000-$1FFF` | `nes_cpu_ram` | 2 KB, mirrored four times (address bits 10-0) |
| `$2000-$3FFF` | `nes_ppu_regs` | Eight registers, mirrored every 8 bytes (bits 2-0) |
| `$4000-$4013`, `$4015`, `$4017` (write) | `nes_apu` | Channel registers, enables, frame counter |
| `$4014` (write) | `nes_oam_dma` | Starts a sprite DMA from page `$XX00` |
| `$4015` (read) | `nes_apu` | Channel and IRQ status |
| `$4016` (write) | Joypad strobe | Bit 0 drives both pads' strobe |
| `$4016`, `$4017` (read) | `nes_joypad` | Serial bit in bit 0, open bus in bits 7-1 |
| `$4020-$FFFF` | `nes_cart` | PRG RAM at `$6000-$7FFF`, PRG ROM at `$8000-$FFFF`; MMC5 also decodes `$5000-$5FFF` |

### The read mux and open bus

Reads go through a fixed-priority mux. If nothing claims the address, the CPU reads
**open bus**: `r_open_bus` holds the last value seen on the data bus (the last write
data or the last read data). That reproduces the real console, where an undriven bus
keeps its previous value in the line capacitance. The joypad ports use it too: only
bit 0 is driven, and bits 7-1 are open bus.

### Bus ownership during DMA

When a DMA engine runs, it takes the bus:

- `o_cpu_rdy_n` goes low, so the 6502 stalls.
- The bus address becomes the DMA's (`w_bus_adr`), so the cartridge and work RAM
  answer the DMA, not the CPU.
- The CPU's own read and write strobes are masked.
- During OAM DMA the OAM write port is driven by the DMA instead of `$2004`.

`r_cpu_cycle_odd` toggles every CPU cycle. Both DMA engines use it, because on the
real 2A03 a DMA can only read on a "get" cycle and write on a "put" cycle.

### Interrupts

- **NMI** comes from `nes_ppu_regs`: PPUCTRL bit 7 AND the vblank flag, with timing
  corrections (section 7).
- **IRQ** is the AND of the APU's line (frame counter and DMC) and the mapper's line
  (MMC3 or MMC5). Both are active-low and level-sensitive, as on the real bus.

## 5. Work RAM: `nes_cpu_ram`

The 2A03's 2 KB of work RAM is asynchronous SRAM: data comes back in the same cycle the
address is driven. FPGA block RAM is synchronous: it needs a clock edge between the
address and the data.

`nes_cpu_ram` uses the CPU clock's **falling** edge for both reads and writes. The CPU
drives a new address just after the rising edge; the RAM samples it half a cycle later,
on the falling edge; the data is ready before the next rising edge, where the CPU takes
it. A read therefore completes in one CPU cycle, as the CPU expects, while the array
stays a real block RAM (M9K on Cyclone IV, RAMB on Xilinx). The address goes straight
from the bus, unregistered.

## 6. The Picture Side, Split in Three

The real 2C02 is one chip. The RTL splits it into three blocks, because what the CPU
must see exactly and what a VGA monitor needs are not the same thing:

| Block | Clock | Job |
| --- | --- | --- |
| `nes_ppu_regs` | CPU | What software sees: the eight registers, their latches and side effects, the vblank flag, NMI |
| `nes_2c02_timing` | System clock + dot tick | The NTSC raster: which dot and scanline the 2C02 is on, vblank, rendering windows, address-bus A12 |
| `nes_vga_bg_test` | System clock (25 MHz) | Video memory and the picture: palette, nametables, OAM, CHR, background and sprites, drawn on VGA timing |

The CPU-visible timing (vblank, NMI, the MMC3's A12 clock) comes from
`nes_2c02_timing` and is exact to the dot. The picture comes from `nes_vga_bg_test`,
which draws on VGA timing. A program therefore sees a correctly timed 2C02, while the
monitor sees a standard 640 x 480 picture with the NES image scaled 2x. Without
`NES_FRAME_BUFFER` the cost is that anything the renderer reports back, sprite 0 hit and
sprite overflow, is timed by the VGA scan rather than the 2C02's dots (section 16). With
it (the ZedBoard build) the renderer's raster is locked to the 2C02's scanlines, sprite 0
hit is reported on its dot, and overflow comes from `nes_2c02_sprite_eval` (below).

## 7. PPU Registers: `nes_ppu_regs`

`nes_ppu_regs` holds the register state software reads and writes. It does not draw.
It emits the register values and write pulses, and the renderer does the memory work.

| Register | Address | What the block does |
| --- | --- | --- |
| PPUCTRL | `$2000` | Stores it: nametable select, increment (1 or 32), sprite and background pattern tables, 8x16 sprites, NMI enable |
| PPUMASK | `$2001` | Stores it: show background and sprites, left-column clipping, greyscale, colour emphasis |
| PPUSTATUS | `$2002` | Reads vblank (bit 7), sprite 0 hit (6), overflow (5), open bus in 4-0; a read clears vblank and the write toggle |
| OAMADDR | `$2003` | OAM address |
| OAMDATA | `$2004` | Writes OAM and increments; reads return the byte at OAMADDR |
| PPUSCROLL | `$2005` | Two writes: X, then Y (one shared write toggle with `$2006`) |
| PPUADDR | `$2006` | Two writes: high byte, then low byte; the bus address (and A12) changes only on the second write, as on the 2C02 |
| PPUDATA | `$2007` | Write: one-cycle `o_ppu_dat_wr` pulse with the current address and data. Read: buffered (below). Either way the address then steps by 1 or 32, or while rendering by a coarse X and a Y step together (below) |

The block keeps its own 256-byte copy of OAM (`r_oam_mem`) for `$2004` reads; the
renderer keeps the copy it draws from.

**Buffered reads.** On the 2C02, reading `$2007` from pattern or nametable memory
returns the byte fetched by the *previous* read, and the new byte goes into a buffer.
Palette reads come back at once, and the buffer gets the nametable byte "underneath"
the palette address. `nes_ppu_regs` keeps that buffer; the renderer supplies both the
addressed byte (`i_ppu_dat_in`) and the underlay byte (`i_ppu_dat_underlay`).

**v and t.** The block holds the 2C02's two 15-bit scroll registers, laid out as
`yyy NN YYYYY XXXXX` (fine Y, nametable, coarse Y, coarse X). `$2000`, `$2005` and
`$2006` write t; the second `$2006` write copies t to v. v is the address `$2007` uses,
and while rendering it is also the scroll counter the 2C02's dots step: `nes.sv` gathers
what the three dots of each CPU cycle do (`i_ppu_scroll_ev`) and `nes_ppu_regs` applies
it at the CPU edge.

| Dots, while rendering | What happens to v |
| --- | --- |
| Every eighth of 8-256, then 328 and 336 | Coarse X steps, into the other horizontal nametable after 31 |
| 256 | Y steps: fine Y, then coarse Y, into the other vertical nametable after row 29 |
| 257 | The horizontal bits come from t |
| 280-304 of the pre-render line | The vertical bits come from t |

A `$2007` access while rendering steps coarse X and Y together, whatever PPUCTRL bit 2
says, but not a counter that a dot steps in the same cycle. v keeps its value when
rendering ends, so in vertical blanking its bit 12 is what A12 (the MMC3's clock) shows.

**The vblank flag** (PPUSTATUS bit 7):

- It sets at scanline 241, dot 1. A `$2002` read whose cycle starts on exactly that
  dot reads 0, and the flag then stays clear for the whole frame. A read that starts
  later in that cycle also reads 0, but the flag stays set.
- It clears at the pre-render line, dot 1.
- It clears at the end of every `$2002` read.

**NMI** is PPUCTRL bit 7 AND the vblank flag. The 6502 samples NMI partway through its
cycle, while the flag changes on an exact dot, so the line is corrected for where in
the CPU cycle each change falls:

- A set on a cycle's first dot is seen in that same cycle, unless a `$2000` write in
  that cycle clears bit 7.
- After a set in the last two dots of the previous cycle, a `$2002` read or a `$2000`
  write clearing bit 7 in this cycle gets in before the CPU samples, so no NMI.
- A `$2000` write setting bit 7 while the flag is set raises NMI from the write point,
  unless vblank ended on this cycle's first dot, before the write.

These rules come straight from blargg's `ppu_vbl_nmi` test ROMs.

## 8. Raster Timing: `nes_2c02_timing`

This block is the 2C02's schedule. It advances one dot per `i_ppu_tick`:

| Quantity | Value |
| --- | --- |
| Dots per scanline | 341 (0-340) |
| Scanlines per frame | 262 (0-261) |
| Visible | Scanlines 0-239, dots 1-256 (pixels 0-255) |
| Vblank | Scanline 241, dot 1, to the pre-render line |
| Pre-render line | 261 |
| Odd-frame skip | With rendering on, odd frames skip pre-render dot 340 |
| Background fetches | Dots 1-256 and 321-336 |
| Sprite fetches | Dots 257-320 |
| CPU cycles per frame | 29,780.5 on average (89,341.5 dots / 3) |

**Address-bus A12.** The MMC3 counts scanlines by watching PPU address bit 12. While
rendering, each 8-dot fetch group puts the nametable and attribute addresses on the
bus (A12 = 0) for four dots, then the two pattern bytes (A12 = the pattern table
chosen by PPUCTRL). With backgrounds on `$0000` and sprites on `$1000`, A12 rises once
per scanline at dot 257, and that is what the MMC3 counts. When not rendering, the bus
holds the VRAM address, so `$2006` writes and `$2007` increments drive A12
(`i_bus_a12`). The output is registered so the CPU-clock mapper sees a clean level.

In 8x16 sprite mode each sprite picks its own table from tile bit 0. The block assumes
`$1000` for sprite fetches there, which is right for unused slots but not for in-range
sprites on `$0000`.

## 9. The Hardware Renderer: `nes_vga_bg_test`

This block draws the picture for a VGA monitor and holds all the picture-side memory.
Despite its name, it renders backgrounds, sprites, palettes and the MMC5's extensions.

### VGA timing

| | Visible | Front porch | Sync | Back porch | Total |
| --- | --- | --- | --- | --- | --- |
| Horizontal (pixels) | 640 | 16 (4 with `NES_FRAME_BUFFER`) | 96 | 48 | 800 (788) |
| Vertical (lines) | 480 | 10 | 2 | 33 (8 with `NES_FRAME_BUFFER`) | 525 (500) |

At 25 MHz that is the standard 640 x 480 at about 60 Hz. The NES image (256 x 240) is
drawn twice as wide and twice as tall, 512 x 480, centred with a 64-pixel border on
each side. Each NES pixel is two VGA pixels on two lines.

### Picture memory

| Storage | Size | Contents |
| --- | --- | --- |
| `r_pal` | 32 bytes | Palette RAM (background and sprite palettes; `$3F10/$14/$18/$1C` mirror `$3F00/$04/$08/$0C`) |
| `r_nametable` | 2 KB (4 KB for four-screen carts) | The console's video RAM: nametables and attribute tables |
| `r_oam` | 256 bytes | Sprite memory: 64 sprites x 4 bytes (Y, tile, attributes, X) |
| `r_chr` or `r_chr_lo` / `r_chr_hi` | 8 KB per bank | Pattern tables (CHR ROM contents, or CHR RAM) |
| `r_exram` | 1 KB | MMC5 ExRAM (MMC5 builds only) |

**Mirroring.** The console has only 2 KB of nametable RAM for four logical 1 KB
nametables. The cartridge's mirroring choice (horizontal, vertical, one-screen, or the
MMC5's quadrant map) decides which physical page each logical one uses. The renderer
resolves the page the same way on every path (the current tile, the next tile and CPU
`$2007` accesses), so a write through one mirror is read back through its partner.

**Pattern memory with `NES_SYNC_CHR`.** A tile row's low and high bit-planes are 8
bytes apart in CHR. With `NES_SYNC_CHR` the renderer stores the two planes in separate
dual-port memories (`r_chr_lo` for address bit 3 = 0, `r_chr_hi` for bit 3 = 1), each
read at the address with bit 3 removed. One read then returns both planes of a row.
Port A fetches the current tile (and the sprite fetch in horizontal blanking); port B
fetches the next tile, serves CPU `$2007` accesses outside the NES window and whenever
the background is off (`$2001` bit 3 clear: its next-tile bytes are not shown), and
takes CHR RAM writes. With `NES_FRAME_BUFFER` the window covers every visible scanline,
rendering on or off, so before 2026-12-18 a `$2007` read of CHR there returned the
renderer's prefetch byte. The reads are registered, so the per-pixel signals that
combine with them are delayed one clock (`r_d_*`) to stay aligned. A cartridge with CHR
ROM gets only as much storage as its ROM needs; the planes load with `$readmemh` from
`NES_CHR_LO_HEX_FILE` and `NES_CHR_HI_HEX_FILE` (`nes_chr_lo.hex`, `nes_chr_hi.hex`:
the ZedBoard flow writes them, and `nes_ines_to_cart.py --absolute-paths`, Gate X's
flow, writes them beside its headers). Without `NES_SYNC_CHR`, CHR is a single
asynchronously read array.

### Background

For each NES pixel the renderer forms, from the scroll registers and the source
coordinate:

1. The nametable byte: which tile is at this coarse X and Y.
2. The attribute byte: which of four palettes this 16 x 16-pixel area uses (2 bits).
3. The two pattern bytes for the tile's row (the background pattern table from
   PPUCTRL bit 4), and the bit selected by fine X.

The two pattern bits and two attribute bits make a 4-bit palette address. Pattern
bits 00 are transparent and show the backdrop colour (`$3F00`), as does a hidden or
clipped background. The renderer reads the next tile's pattern along with the current
one's, so the fine-X scroll can cross tiles; the attribute comes from whichever of the two
the pixel is in. (Until 2026-12-19 the backdrop was black whatever `$3F00` held, a pixel
of the next tile had the current tile's attribute, and each line's first pixel used the
line before's scroll.)

### Sprites

Sprite work happens in **horizontal blanking**, after the NES window closes on each
line, for the next line:

1. **Evaluation (64 clocks):** scan the 64 OAM entries and copy the first eight whose
   Y range covers the next line into secondary OAM (`r_sec_tile`, `r_sec_attr`,
   `r_sec_x`, `r_sec_row`, plus `r_sec_spr0` for sprite 0). A ninth match sets the
   overflow flag.
2. **Fetch (8 clocks):** read each slot's two pattern bytes, with vertical flip already
   applied to the row, and 8x8 or 8x16 addressing.

While drawing, each slot whose X range covers the pixel offers a pixel (with horizontal
flip). The lowest-numbered non-transparent slot wins, as on the 2C02. Its priority bit
then decides between it and an opaque background pixel.

**Sprite 0 hit** sets when an opaque pixel of OAM sprite 0 overlaps an opaque
background pixel, except at x = 255, in a clipped left column, or with either layer
hidden. It latches and clears at the pre-render line, as does overflow. With
`NES_FRAME_BUFFER` both are timed to the 2C02's dots instead (next section).

### Colour

The final 6-bit palette value goes through a 64-entry table of 24-bit RGB that
approximates the 2C02's NTSC colours. **Greyscale** (PPUMASK bit 0) masks the index
with `$30`, leaving the four greys of column 0. **Emphasis** (PPUMASK bits 5-7)
attenuates the two channels that are not emphasised.

### The frame-buffer stream and the line lock

With `NES_FRAME_BUFFER` the renderer also emits each NES pixel once, as
(x, y, palette index), on `o_fb_*`. A board top writes that into its own frame buffer
and scans it out at any resolution (the ZedBoard build does, with its
`nes_frame_buffer`), so the renderer's own raster no longer has to be a monitor's. It is
locked to the 2C02 instead (`LINE_LOCK`):

- Each NES scanline is drawn on two raster lines (788 clocks each: the front porch is
  4 pixels), which start when `nes.sv` pulses `i_line_go` at dot `LOCK_DOT` (290) of the
  scanline before it, or `i_frame_go` at dot 290 of the pre-render line for scanline 0.
  Each odd visible line, and the frame's last (of 500), waits at the end of its front
  porch for the next pulse, so the spacing from hsync to the picture is unchanged.
- Pixel x of scanline y is then drawn about 7 + 0.57x dots before the 2C02's dot x + 1
  (7 dots for x = 0, about 150 for x = 255).
  The first sprite 0 hit drawn in a frame (on the first of the two lines) is held with
  its x and y and reported when the 2C02 reaches scanline y, dot x + 1, as the 2C02 does.
  It clears at the pre-render line's dot 1.
- Sprite overflow comes from `nes_2c02_sprite_eval`, which scans its own copy of OAM on
  the 2C02's dots (dots 65-256, two per entry), the hardware's diagonal scan after the
  eighth sprite included, and clears at the pre-render line's dot 1.
- Each scanline starts from the 2C02's own v, taken with the go pulse (`r_v_lock`): after
  the copies from t (dot 257, and vertically dots 280-304 of the pre-render line) and
  before the first tile's fetch (dot 321). So `$2005` and `$2006` writes between
  scanlines, `$2007` accesses while rendering, and rendering switched off and on scroll
  the picture as on the 2C02, from the next scanline. Without `NES_FRAME_BUFFER` the
  raster keeps its own copy of v, which sees only `$2000` and `$2005`.

Because the picture is drawn ahead of the 2C02, a register write while a scanline is
drawn (a mid-line palette or PPUMASK change) reaches the picture a few pixels later than
on the 2C02, fine X is taken at about dot 335 of the scanline before, and a change of v
within a scanline shows from the next one. The status flags the CPU reads are not affected.

## 10. The Reference Renderer (Simulation)

`nes_2c02_reference` is a second picture path built to follow the 2C02 dot by dot, at
the native 256 x 240. It is used in benches to check rendering behaviour, not in a board
image.

| Module | Job |
| --- | --- |
| `nes_2c02_timing` | The same raster schedule |
| `nes_2c02_background` | Background and sprite pixels, one per visible dot |
| `nes_2c02_sprite_eval` | Secondary OAM clear and evaluation on the 2C02's dots, including the hardware's overflow bug and OAM decay |
| `nes_2c02_framebuffer` | 256 x 240 store of 9-bit colour (emphasis + palette index), converted to RGB on read |

`nes_2c02_background` is pipelined so that every memory reads synchronously and maps to
block RAM. A pixel takes two clocks: nametable in the first, pattern in the second, so
outputs trail the dot by two clocks. Sprites are prepared a line ahead: the OAM scan
starts at dot 65 and the pattern fetch at dot 257, and the set takes effect at dot 0.
The pattern store is two single-write, single-read memories (one per plane); the sprite
fetch borrows the background's read ports from dot 257, when the background pixels
being read are off screen.

## 11. Sound: `nes_apu`

The APU is on the CPU clock and counts CPU cycles, as the 2A03's does.

### Channels

| Channel | Registers | What it is |
| --- | --- | --- |
| Pulse 1 | `$4000-$4003` | Square wave, 4 duty cycles, envelope or constant volume, sweep, length counter |
| Pulse 2 | `$4004-$4007` | Same, except that pulse 1's sweep subtracts one more when negating (ones' complement against two's) |
| Triangle | `$4008-$400B` | 32-step triangle, linear counter and length counter, no volume control |
| Noise | `$400C-$400F` | 15-bit LFSR in long or short mode, 16 periods, envelope, length counter |
| DMC | `$4010-$4013` | 1-bit delta samples read from CPU memory by DMA, 16 rates, loop, IRQ; `$4011` sets the output level directly |
| Status | `$4015` | Write: channel enables. Read: length counters nonzero, frame IRQ, DMC IRQ (the read clears the frame IRQ) |
| Frame counter | `$4017` | 4-step or 5-step sequence, IRQ inhibit |

Every timer counts CPU cycles at the 2A03's cadence. A pulse channel is muted when its
period is below 8 or its sweep target would pass `$7FF`.

### Frame counter

It clocks envelopes and the triangle's linear counter on "quarter frames", and length
counters and sweeps on "half frames":

| Mode | Quarter-frame clocks (CPU cycles) | Half-frame clocks | Period | IRQ |
| --- | --- | --- | --- | --- |
| 4-step | 7457, 14913, 22371, 29829 | 14913, 29829 | 29830 | Set at 29828-29830, unless inhibited |
| 5-step | 7457, 14913, 22371, 37281 | 14913, 37281 | 37282 | Never |

A `$4017` write takes effect 3 or 4 cycles later, depending on CPU cycle parity, and in
5-step mode immediately clocks a quarter and half frame. Reset behaves as if `$4017`
were rewritten with its last value.

### Mixer

The 2A03 mixes its channels through a non-linear resistor network. The RTL does it with
two lookup tables computed at elaboration (so they are ROMs, and no division is
synthesised):

```
pulse_out = pulse_table[pulse1 + pulse2]                       (31 entries)
tnd_out   = tnd_table[3 * triangle + 2 * noise + dmc]           (203 entries)
mix       = pulse_out + tnd_out + expansion audio   -> saturates at 255
```

The result is `o_audio_level`, 8 bits, updated on the CPU clock. `i_exp_audio` is the
cartridge expansion-audio hook (zero today). The board turns the level into codec
samples; the ZedBoard subtracts its average (a DC blocker) and sends 16-bit samples to
the ADAU1761.

## 12. DMA: `nes_oam_dma` and `nes_dmc_dma`

The 2A03 has two DMA engines that take the CPU bus. Both halt the 6502 through
`i_ready_n` and must respect get (read) and put (write) cycles.

### OAM DMA

A write to `$4014` copies page `$XX00-$XXFF` into OAM:

1. One halt cycle while the CPU finishes.
2. One alignment cycle if the next cycle is not a get cycle.
3. 256 pairs: read `$XXnn` on a get cycle, write it to OAM on the next put cycle.

That is 513 or 514 CPU cycles. The byte is latched in the get cycle, since work RAM and
PRG both answer in the same cycle.

### DMC DMA

The APU asks for a sample byte (`o_dmc_dma_req`, `o_dmc_dma_adr`) in two cases
(nesdev "DMA"):

- a load, when `$4015` enables the DMC while its buffer is empty (`o_dmc_dma_load`): the
  request is held for two cycles, and the halt is tried on the first get cycle after;
- a reload, when the output unit empties the buffer: the halt is tried on a put cycle.

The 6502 honours RDY only on a read, so `nes_dmc_dma` decides the halt in the cycle it
takes, from the CPU's R/W pin (the core runs with `RW_DURING_STALL`, so the pin does not
depend on RDY). A try on a write cycle fails and the next cycle tries again, whatever its
parity. Then come a dummy cycle, an alignment cycle only if the dummy was a get, and
the get that reads the sample: 3 cycles for a load, 4 for a reload. In the halt, dummy
and alignment cycles the halted CPU's address stays on the bus as a read with its side
effects: a `$2007` read increments v again on each, a `$2002` read clears vblank, and a
`$4016` read is a longer run of reads for the controller (see below). Only the get cycle
drives the sample address; if the CPU is reading `$4000`-`$401F`, the 2A03's registers
decode `$4000` plus the sample address's low five bits in it. A DMC request while OAM
DMA runs waits until OAM DMA ends (on the 2A03 the DMC steals cycles from it).

## 13. Controllers: `nes_joypad`

Each pad is a parallel-in, serial-out shift register, as in the real controller's 4021
chip:

1. Writing 1 then 0 to `$4016` bit 0 (the strobe) loads the eight buttons on the falling
   edge. While the strobe is high, reads keep returning A.
2. Each read of `$4016` (pad 1) or `$4017` (pad 2) returns the next button in bit 0, in
   this order: A, B, Select, Start, Up, Down, Left, Right.
3. After eight reads the register returns 1s.

The 2A03 holds a port's /OE low through consecutive reads of it, so a pad is clocked once
per run of reads, not per read (`nes_cpu_map` pulses `i_rd_pulse` on the first read of a
run). A DMC DMA that halts a `$4016` read makes such a run, then its get cycle ends it, and
the CPU's own read is a second run: one button is lost (`dma_4016_read`). Bits 7-1 of a
`$4016`/`$4017` read are open bus, the last byte on the CPU's bus (`$40` after `LDA $4016`).

`nes` inverts the active-low button inputs, so the pads see 1 = pressed.

## 14. The Cartridge: `nes_cart` and the Mappers

### One image per game

A real cartridge is a circuit board; here it is generated RTL. `sw/nes_tools/nes_ines_to_cart.py`
reads an iNES ROM and writes:

| File | Contents |
| --- | --- |
| `hdl/nes_cart_data.svh` | Mapper number, PRG and CHR sizes, mirroring, battery, trainer, four-screen, MMC3 revision |
| `hdl/nes_prg_data.hex` | PRG ROM image for `$readmemh` |
| `hdl/nes_chr_rom_*.svh` | CHR ROM contents for the pattern memories |
| `hdl/nes_prg_ram_data.hex` | Initial PRG RAM (trainer or battery save), if any |

`nes_cart` selects **one** mapper module at elaboration from `NES_CART_MAPPER_NUM`, so a
bitstream holds one game. Loading another means rebuilding, except in the ZedBoard's
`NES_RUNTIME_CART` build, which builds every mapper and loads the game from the SD card
(Hardware Verified 2026-12-16 with `Super Mario Bros. 3`).

### What `nes_cart` owns

- **PRG ROM** at `$8000-$FFFF`, through the mapper's banking, stored in
  `nes_prg_banks`: a flat array read combinationally (zero latency), because the CPU
  takes PRG data in the cycle it drives the address. With `NES_EXTERNAL_PRG` the ROM is
  outside the core (section 15).
- **PRG RAM** at `$6000-$7FFF`, 8 KB, initialised from a trainer (`$7000-$71FF`) or a
  battery save. Benches can save it and load it again to check persistence.
- **Mapper state for the picture side:** CHR bank numbers, CHR modes, mirroring and the
  MMC5 state bus, wired to the renderer.
- **The mapper IRQ** (MMC3 and MMC5).

### Mappers

| iNES | Name | PRG | CHR | Other |
| --- | --- | --- | --- | --- |
| 0 | NROM | 16 or 32 KB, fixed (16 KB mirrored) | 8 KB fixed | |
| 1 | MMC1 | 32 KB or 16 + 16 KB, four modes | Two 4 KB banks, or one 8 KB bank (CHR bank 0 without its low bit, PPU A12 picking the half; CHR bank 1 ignored), for background and sprites alike | 5-write serial port; a write with bit 7 set resets it; a write on the cycle after another is ignored (a read-modify-write's second); mirroring control |
| 2 | UxROM | 16 KB switchable at `$8000`, last bank fixed at `$C000` | 8 KB (usually RAM) | Bus conflicts |
| 3 | CNROM | Fixed | 8 KB switchable (both pattern tables; PPU A12 picks the half) | Bus conflicts |
| 4 | MMC3 | Four 8 KB windows, two modes | Two 2 KB + four 1 KB, two modes | Scanline IRQ from A12; revision A or B counter |
| 5 | MMC5 | Modes 0-3 (32 KB to 4 x 8 KB), ROM or RAM per window | Separate sprite and background bank sets, `$5130` upper bits | Quadrant nametable map, fill mode, 1 KB ExRAM, extended attributes, scanline IRQ, 8 x 8 multiplier |
| 7 | AxROM | 32 KB switchable | 8 KB RAM | One-screen mirroring select, bus conflicts |
| 9 | MMC2 | 8 KB switchable at `$8000`, the last three 8 KB banks fixed | Two 4 KB banks for each pattern table, one at a time, chosen by a latch | The PPU's fetches of tiles `$FD` and `$FE` set the latches (below); mirroring control |

**Bus conflicts.** On discrete-logic boards (UxROM, CNROM, AxROM) the ROM drives the
data bus during a bank write, so the written value is ANDed with the ROM byte at that
address. The RTL does the same.

**The MMC3's IRQ counter** clocks on an A12 rise that follows at least a few CPU cycles
of A12 low (a filter that ignores the sprite-fetch wiggles inside one scanline). On a
clock it reloads from the latch if it is 0 or a `$C001` reload is pending, otherwise it
counts down. Reaching 0 with IRQs enabled pulls `/IRQ` low. Revision B (Sharp MMC3B/C,
the default) also sets the IRQ when a reload gives 0; revision A (NEC MMC3A) does so only
when `$C001` asked for the reload. The line is driven from the A12 rise itself, so the
CPU can see the IRQ in the same cycle.

**The MMC5's scanline IRQ.** The core has no PPU bus for the MMC5 to snoop, so a
"scanline" is a new 2C02 scanline 0-239 with rendering on, taken from
`nes_2c02_timing`. Not built: the vertical split, MMC5 expansion audio, and the rule
that ExRAM accepts writes only while rendering.

**The MMC2's latches** (`Punch-Out!!`). Each pattern table has two 4 KB banks and a latch
that says which is in use. Fetching tile `$FD` or `$FE` sets the table's latch, after the
tile itself has come from the old bank, so the bank changes within a scanline. Table `$0000`
answers to one address for each tile (`$0FD8`, `$0FE8`: the tile's top row), table `$1000`
to any row. `nes_mapper9` holds the bank registers and passes them on a bus
(`nes_mmc2.svh`); the latches are in the renderer (`MMC2_LATCH` in `nes_vga_bg_test`),
which steps them in the 2C02's order: a scanline's eight sprite slots, then its 34
background tiles. Three things differ from a 2C02's fetches and are allowed for:

- The renderer reads a tile and the next one together, so it also keeps the latches as they
  will be after the current tile, and takes the next tile's bank from those.
- It draws each scanline on two raster lines and fetches the sprites again in between, so
  it puts the latches back to what they were before those sprites.
- With `NES_FRAME_BUFFER` the raster waits for the 2C02 in the middle of the sprite
  fetches; the latches step only when it moves.

Unused sprite slots fetch tile `$FF`, which sets nothing, except that with 8x16 sprites they
fetch `$FE` on every other eight scanlines and set latch 1, as on the 2C02. Not modelled:
the fetches of the pre-render line and `$2007` reads of CHR, which can also set a latch on
the real chip. Reference: the nesdev wiki's MMC2 page. MAME 0.242 differs from it: it
switches before it draws the switching tile, and on any row of a sprite.

## 15. Build-Time Options

| Macro | Effect |
| --- | --- |
| `NES_EXTERNAL_PRG` | PRG ROM leaves the core: `nes_prg_banks` drives the banked byte address on `o_ext_prg_adr` (20 bits) and returns `i_ext_prg_rdat`, carried up through every level by `nes_ext_prg.svh`. The data must be valid within one CPU cycle, about 14 system clocks; the ZedBoard's block RAM answers in 2 |
| `NES_SYNC_CHR` | Pattern memory as two synchronous dual-port plane memories (block RAM) instead of one asynchronous array |
| `NES_FRAME_BUFFER` | Adds the `o_fb_*` pixel stream, shortens the VGA frame to 500 lines of 788 clocks and locks it to the 2C02 (sprite 0 hit and overflow on the 2C02's dots; section 9) |

The ZedBoard build uses all three.

## 16. Known Limits

- **Sprite 0 hit and overflow timing** without `NES_FRAME_BUFFER` (the QMTECH build)
  comes from the VGA-scan renderer, not the 2C02's dots, so it is approximate. Gate X
  runs the ZedBoard's configuration (`NES_FRAME_BUFFER`), where it is exact. Before that
  it was behind most of the public test ROM failures
  (`VER-032`).
- **8x16 sprites** fetch from table `$1000` in the A12 model (section 8).
- **`$2007` while rendering** moves v as the 2C02 does, but the byte it reads or writes is
  the one at v; on the 2C02 it is whatever the PPU is fetching at that moment.
- **One game per bitstream**, except the ZedBoard's `NES_RUNTIME_CART` build.
- **Not built:** PAL timing, the MMC5 vertical split and expansion audio, and mappers
  other than 0, 1, 2, 3, 4, 5, 7 and 9.
