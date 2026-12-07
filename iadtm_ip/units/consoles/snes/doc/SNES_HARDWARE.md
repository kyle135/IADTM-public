# Super Nintendo — Hardware Description

How the SNES RTL works: what each block is, how it is clocked, how the blocks talk to
each other, and why they are built the way they are. The original console comes in
only where it explains a design choice.

For status and commands see the [README](../README.md); for the gate definitions see
[SNES_GATES.md](SNES_GATES.md).

## Contents

1. [The Big Picture](#1-the-big-picture)
2. [One Clock: the Master Clock](#2-one-clock-the-master-clock)
3. [The CPU](#3-the-cpu)
4. [The System Bus: `snes`](#4-the-system-bus-snes)
5. [Bus Cycle Timing: `snes_clkdiv`](#5-bus-cycle-timing-snes_clkdiv)
6. [On-Chip I/O: `snes_cpu_io`](#6-on-chip-io-snes_cpu_io)
7. [DMA and HDMA: `snes_dma`](#7-dma-and-hdma-snes_dma)
8. [The B-Bus and `snes_bbus`](#8-the-b-bus-and-snes_bbus)
9. [The PPU: `snes_ppu` and `snes_ppu_render`](#9-the-ppu-snes_ppu-and-snes_ppu_render)
10. [The APU: `snes_apu` and `snes_dsp`](#10-the-apu-snes_apu-and-snes_dsp)
11. [Controllers: `snes_joypad` and `snes_joy_pins`](#11-controllers-snes_joypad-and-snes_joy_pins)
12. [The Cartridge: `snes_cart_map`](#12-the-cartridge-snes_cart_map)
13. [Outputs: `snes_vga_out` and `snes_audio_sdm`](#13-outputs-snes_vga_out-and-snes_audio_sdm)
14. [The Board Wrapper: `snes_board`](#14-the-board-wrapper-snes_board)
15. [Known Limits](#15-known-limits)

---

## 1. The Big Picture

The SNES has three processors and two buses:

- The **5A22** CPU: a 65C816 core plus on-chip DMA, multiply/divide, timers and joypad
  reading. It masters the **A-bus**, a 24-bit address bus for work RAM and the
  cartridge.
- The **PPU** (two chips on the real board), which draws the picture from its own video
  memories.
- The **APU**: a separate SPC700 CPU with its own 64 KB RAM and the S-DSP sound chip,
  talking to the main CPU through four byte-wide ports.

The PPU and the APU sit on the **B-bus**, an 8-bit address bus (`$2100-$21FF` in the
CPU's map). DMA can move data between the A-bus and the B-bus at one byte per eight
master clocks, which is how games fill video memory quickly.

The RTL keeps that structure. The `snes` module is the CPU side: the 5A22 and work RAM,
with the cartridge and B-bus brought out as ports. The PPU and the APU attach to those
ports outside it. `snes_board` puts the whole machine together for a board:

```
snes_board  (21.477 MHz master clock)
├── snes                         the CPU side
│   ├── ricoh_5a22               65C816 core (iadtm_ip/units/cpu/ricoh_5a22)
│   ├── snes_cpu_io              on-chip registers $4016/$4017, $4200-$421F
│   │   ├── snes_clkdiv          bus cycle lengths, dot tick, CPU RDY
│   │   ├── snes_muldiv          multiply / divide
│   │   ├── snes_timing          H/V counters, NMI, IRQ timer
│   │   └── snes_joypad          joypad ports and auto-read
│   ├── snes_dma                 8 DMA / HDMA channels
│   ├── snes_bbus                APU ports, H/V counter latch
│   └── 128 KB work RAM, the $2180 WRAM port
├── snes_ppu                     on the B-bus
│   ├── snes_ppu_render
│   │   └── snes_ppu_linebuf     line buffers
│   └── VRAM, CGRAM, OAM
├── snes_apu                     on the APU ports
│   ├── sony_spc700              (iadtm_ip/units/cpu/sony_spc700)
│   ├── snes_dsp                 eight voices, echo
│   └── 64 KB RAM, boot ROM, timers
├── snes_cart_map                LoROM / HiROM decode
├── snes_vga_out                 line doubler to VGA
├── snes_audio_sdm (x 2)         1-bit audio
└── snes_joy_pins                controller connector
```

## 2. One Clock: the Master Clock

The real SNES derives everything from a 21.477 MHz crystal (six times the NTSC colour
carrier). The RTL runs **everything on that one clock**, `i_clk`, and slows each part
down with clock enables rather than separate clocks. There are no clock-domain
crossings inside the console.

| Part | Rate | How |
| --- | --- | --- |
| CPU bus cycles | 6, 8 or 12 master clocks each | `snes_clkdiv` raises the CPU's RDY on the last clock of each cycle |
| PPU dots | 4 master clocks (6 for two long dots) | `snes_clkdiv`'s dot tick: 1364 clocks per 340-dot line |
| SPC700 | 1.024 MHz | Phase accumulator in `snes_apu` |
| S-DSP | One phase per SPC700 cycle, a sample every 32 (32 kHz) | `snes_apu` gives each cycle's first clocks to the DSP |
| VGA | 682 master clocks per line (31.49 kHz) | `snes_vga_out` shows each SNES line twice |

On the ZedBoard an MMCM makes 21.4773 MHz from 100 MHz (x 47.25 / 5 / 44). The QMTECH
board also uses a clock at twice the rate, edge-aligned, for its SDRAM controller.

## 3. The CPU

The CPU core is the repository's [`ricoh_5a22`](../../../cpu/ricoh_5a22/README.md): a
65C816 with 8- and 16-bit registers, a 24-bit address, and emulation and native modes.
Its README covers the core (its Gates 0-9). Everything the real 5A22 chip adds around
the 65C816 is in this unit.

The core advances one bus cycle each time its **RDY** input is high on a master clock.
`snes_clkdiv` holds RDY low for the right number of clocks for each cycle, and DMA holds
it low while it owns the buses (section 7).

The core's read data is registered one clock before RDY. That buys timing margin but
means a cartridge must have its byte ready within a fixed time of the address changing;
`CART_LAT` (section 12) tells the system how long.

## 4. The System Bus: `snes`

### Address decode

The 24-bit address is a bank (bits 23-16) and an offset. Banks `$00-$3F` and `$80-$BF`
are "system" banks, with work RAM, registers and cartridge all present:

| Banks | Offset | Goes to |
| --- | --- | --- |
| `$00-$3F`, `$80-$BF` | `$0000-$1FFF` | Work RAM, first 8 KB (mirror of `$7E:0000`) |
| | `$2100-$21FF` | B-bus: PPU, APU ports, WRAM port, H/V latch |
| | `$4016-$4017`, `$4200-$421F` | On-chip I/O (`snes_cpu_io`) |
| | `$420B-$420C`, `$4300-$437F` | DMA (`snes_dma`) |
| | `$6000-$FFFF` | Cartridge |
| `$7E-$7F` | all | Work RAM, 128 KB |
| `$40-$7D`, `$C0-$FF` | all | Cartridge |

Work RAM is 128 KB of synchronous block RAM (1 Mbit of M9K on the Cyclone IV).

### The WRAM port

`$2180-$2183` is a port into work RAM through the B-bus: `$2181-$2183` set a 17-bit
address and `$2180` reads or writes a byte, stepping the address. It exists so DMA can
copy cartridge data into work RAM (A-bus to B-bus). The port is inside `snes`, so those
accesses never reach the external B-bus.

### External ports

| Ports | Meaning |
| --- | --- |
| `o_cart_adr`, `i_cart_dat`, `i_cart_rdy`, write strobes | The cartridge (A-bus). `i_cart_rdy` low makes the CPU or DMA wait |
| `o_bbus_adr`, data, `o_bbus_rd_stb`, `o_bbus_wr_stb` | The external B-bus, with one strobe per access for devices whose reads have side effects |
| `o_apu_to`, `i_apu_from`, `o_apu_wr` | The four APU ports in each direction |
| `o_h`, `o_v`, `o_vblank`, `o_hblank` | The 5A22's timing, for the PPU |

## 5. Bus Cycle Timing: `snes_clkdiv`

The 5A22 does not run at a fixed speed. Each bus cycle takes **6, 8 or 12 master clocks**
depending on the address:

| Address | Master clocks |
| --- | --- |
| `$00-$3F`/`$80-$BF`: `$2000-$3FFF`, `$4200-$5FFF` | 6 (fast) |
| `$00-$3F`/`$80-$BF`: `$4000-$41FF` | 12 (extra slow: the old joypad ports) |
| `$00-$3F`/`$80-$BF`: `$0000-$1FFF`, `$6000-$7FFF`, `$8000-$FFFF` | 8 (slow) |
| `$40-$7F` | 8 |
| `$C0-$FF` | 8 |
| `$80-$BF`: `$8000-$FFFF` and `$C0-$FF`, with `$420D` bit 0 set | 6 ("FastROM") |
| Internal cycles (no valid address) | 6 |

`snes_clkdiv` counts master clocks and raises RDY on the last one of each cycle.

It also makes the **PPU dot tick**: one dot every 4 master clocks, except dots 323 and
327, which take 6. That gives 1364 master clocks per 340-dot line, as on the real chip.

**Waiting for a slow cartridge.** `i_wait` stretches only the cycle's last clock: RDY
stays low and the count holds until the cartridge is ready. Cycles that don't wait keep
their exact length.

## 6. On-Chip I/O: `snes_cpu_io`

`snes_cpu_io` decodes the 5A22's own registers and instantiates the four blocks that own
them. Reads and writes strobe once, on the last master clock of the CPU cycle, so a
register with a read side effect sees exactly one read.

### Multiply and divide: `snes_muldiv`

| Register | Use |
| --- | --- |
| `$4202`, `$4203` | Multiplicand, multiplier: the `$4203` write starts an unsigned 8 x 8 multiply |
| `$4204`, `$4205`, `$4206` | Dividend, divisor: the `$4206` write starts an unsigned 16 / 8 divide |
| `$4214-$4215` | Quotient |
| `$4216-$4217` | Product, or the remainder after a divide |

A multiply is 8 shift-add steps and a divide 16 restoring shift-subtract steps, one per
CPU cycle. A divide by zero gives quotient `$FFFF` and the dividend as remainder.

### Timing, NMI and IRQ: `snes_timing`

H counts dots 0-339 and V counts lines (262 for NTSC, 312 for PAL). Vertical blanking
starts at line 225 (240 with overscan).

| Register | Use |
| --- | --- |
| `$4200` NMITIMEN | NMI enable (bit 7), IRQ mode (bits 5-4: off, H, V, H+V), joypad auto-read (bit 0) |
| `$4207-$420A` | HTIME and VTIME, 9 bits each |
| `$4210` RDNMI | NMI flag (bit 7, cleared by the read) and CPU version |
| `$4211` TIMEUP | IRQ flag (cleared by the read) |
| `$4212` HVBJOY | V-blank, H-blank, auto-read busy |

The NMI flag sets at dot 1 of the first V-blank line. `/NMI` is that flag ANDed with the
enable, so enabling NMI during V-blank with the flag set raises an edge, as on the real
chip.

### Clock divider: `snes_clkdiv`

Section 5. `$420D` (MEMSEL) bit 0 turns on FastROM.

### Joypads: `snes_joypad`

Section 11.

## 7. DMA and HDMA: `snes_dma`

The 5A22 has eight DMA channels, each with its own registers at `$43x0-$43xA`:

| Register | Use |
| --- | --- |
| `$43x0` DMAP | Direction (A to B or B to A), HDMA indirect, A-bus step (+1, -1, fixed), transfer mode |
| `$43x1` BBAD | The B-bus register, `$21xx` |
| `$43x2-$43x4` | A-bus address and bank |
| `$43x5-$43x6` | Byte count (0 = 65,536), or the HDMA indirect address |
| `$43x7` | HDMA indirect bank |
| `$43x8-$43x9` | HDMA table address |
| `$43xA` | HDMA line counter (bit 7 = repeat) |

The **transfer mode** sets the B-bus offsets the bytes cycle through, so a channel can
write a register pair such as VRAM's low and high data ports:

| Mode | B-bus offsets |
| --- | --- |
| 0 | 0 |
| 1 | 0, 1 |
| 2, 6 | 0, 0 |
| 3, 7 | 0, 0, 1, 1 |
| 4 | 0, 1, 2, 3 |
| 5 | 0, 1, 0, 1 |

**General DMA** (`$420B`) runs the enabled channels in order, lowest first, until each
count runs out. **HDMA** (`$420C`) runs at the start of H-blank on every visible line,
from a table in memory (direct, or indirect through a pointer), so a game can change PPU
registers line by line for effects such as wavy backgrounds and perspective floors. It
initialises at line 0 and can interrupt a general DMA between bytes.

**One byte per 8 master clocks:** the source is read in clocks 0-5, latched in clock 4,
and written to the destination in clock 6.

**Taking the bus.** While the engine is busy (`o_busy`), `snes` switches its A-bus and
B-bus to the DMA's addresses and `snes_cpu_io` holds the CPU: it freezes the cycle
counter and holds RDY low. The CPU's address stays where it was, and the interrupted
cycle restarts cleanly afterwards. A read that ends just as DMA lets go is held one more
clock, so the CPU never latches the last DMA byte by mistake (that bug crashed the CPU
under HDMA before it was fixed).

## 8. The B-Bus and `snes_bbus`

Everything at `$2100-$21FF` is on the B-bus. `snes` keeps a few B-bus devices to itself
(`snes_bbus` and the WRAM port) and sends the rest to the external PPU:

| Address | Device | Behaviour |
| --- | --- | --- |
| `$2100-$2136`, `$2138-$213B`, `$213E` | `snes_ppu` (external) | Section 9 |
| `$2137` | `snes_bbus` | A read latches the H and V counters |
| `$213C`, `$213D` | `snes_bbus` | The latched H and V: low byte, then bit 8 on the second read |
| `$213F` | `snes_bbus` | Field, latch flag, PPU version 3; the read clears the flag and the toggles |
| `$2140-$217F` | `snes_bbus` | APU ports 0-3, mirrored every 4 |
| `$2180-$2183` | `snes` | WRAM port |

**The APU ports** are two separate sets of latches: a CPU write goes to the APU
(`o_apu_to`), and a CPU read returns what the APU last wrote (`i_apu_from`). The two
directions never see each other's bytes, as on the real hardware.

## 9. The PPU: `snes_ppu` and `snes_ppu_render`

### Registers and memories: `snes_ppu`

| Memory | Size | Access |
| --- | --- | --- |
| VRAM | 32 K words (64 KB) | `$2115-$2119`, read `$2139/$213A` |
| CGRAM (palette) | 256 x 15 bits | `$2121/$2122`, read `$213B` |
| OAM (sprites) | 256 words + 32 bytes | `$2102-$2104`, read `$2138` |

- **VRAM port:** VMAIN chooses whether the address steps after the low or high byte, the
  step (1, 32 or 128 words) and one of three address remaps (for bitmap-style layouts).
  Reads go through a prefetch latch, so the first two reads after setting the address
  return the same word, as on the real PPU.
- **Write windows:** VRAM and OAM writes land only in V-blank or forced blank; CGRAM
  writes also in H-blank. A blocked write still moves the address.
- **Mode 7 multiply:** `$211B/$211C` and `$2134-$2136` give the signed product that games
  also use as a fast multiplier.
- **Open bus:** reads of write-only registers return the PPU's open-bus latch.
- Every byte written to `$2100-$2133` is kept and passed to the renderer.

### The renderer: `snes_ppu_render`

The renderer draws **one line at a time, into line buffers**, rather than pixel by pixel
in step with the beam:

1. At H = 8 of line V, after H-blank HDMA has finished, it latches every register for the
   whole line.
2. It draws display line V: the backgrounds into tile-wide line buffers (one VRAM word
   per clock), then the sprites into a pixel line buffer.
3. One pass over the 256 columns applies mosaic, windows, priority, the palette and colour
   math into a final buffer.
4. During line V + 1 (H = 22-277) it outputs that buffer.

So a register write in H-blank takes effect on the next line, whole, and a write in the
middle of a line waits for the next one. CGRAM writes that arrive during the column pass
wait in a FIFO.

What it draws:

| Feature | Coverage |
| --- | --- |
| Background modes | 0-7, including Mode 7 rotation and scaling with EXTBG |
| Tiles | 8x8 and 16x16; 2, 4 and 8 bits per pixel; offset-per-tile (modes 2, 4, 6) |
| Hi-res | 512-wide output in modes 5 and 6 and pseudo-hires |
| Interlace | Modes 5 and 6 draw alternate rows by field; sprites can be half height |
| Sprites | All sizes, the 32-sprites and 34-tiles-per-line limits, priority rotation, the `$213E` time and range overflow flags |
| Effects | Mosaic, two windows with logic, direct colour, colour math (add, subtract, half), master brightness |

**The time budget.** A line has 1,332 clocks for drawing. If the sprites are still
drawing at H = 274, the rest are dropped so the column pass can finish, and `o_overrun`
sticks. Only sprite layouts built to waste time hit it; the crowded test scenes need
about 1,290 clocks.

**Output** is a pixel stream (`o_pix_valid`, `o_x`, `o_y`, `o_main`, and `o_sub` for the
extra half-pixel in 512-wide modes), with no sync. `snes_vga_out` turns it into VGA.

## 10. The APU: `snes_apu` and `snes_dsp`

### The sound computer: `snes_apu`

The APU is a complete computer of its own:

| Part | Details |
| --- | --- |
| CPU | [`sony_spc700`](../../../cpu/sony_spc700/README.md) at 1.024 MHz, from a phase accumulator on the master clock |
| RAM | 64 KB, shared with the DSP |
| Boot ROM | `$FFC0-$FFFF`, 64 bytes |
| Registers | `$00F0-$00FF` (below) |

| Register | Use |
| --- | --- |
| `$F1` | Timer enables, clear the input ports, map the boot ROM |
| `$F2/$F3` | DSP register address and data |
| `$F4-$F7` | The four ports: reads return what the main CPU wrote; writes go to the main CPU |
| `$FA-$FC` | Timer targets (0 = 256). Timers 0 and 1 tick at 8 kHz, timer 2 at 64 kHz |
| `$FD-$FF` | 4-bit timer counters, cleared by a read |

**Sharing RAM.** Each SPC700 cycle is 20 or 21 master clocks. The DSP gets the RAM port
for up to 17 clocks at the start of each cycle and the SPC700 has it for the rest, so the
two never collide.

**The boot ROM** is original code, not Nintendo's IPL, but speaks the same upload
protocol, so games load their sound programs normally. It clears `$00-$EF`, writes
`$AA`/`$BB` to ports 0 and 1, waits for `$CC` on port 0, then copies blocks to the
address in ports 2 and 3, one byte per handshake, and jumps to the program when port 1
is zero. The README lists it.

### The sound chip: `snes_dsp`

The S-DSP mixes eight voices and an echo into a stereo sample every 32 SPC700 cycles
(32 kHz). It runs the real chip's **32 phases in their order**, one per SPC700 cycle.
Each phase is a short micro-sequence of up to 17 clocks around one multiplier.

| Part | What it does |
| --- | --- |
| BRR decode | Samples are stored as 9-byte blocks of 16 4-bit values with a shift and one of four prediction filters |
| Gaussian interpolation | Four-point interpolation between decoded samples, by the pitch's fractional position |
| Pitch | 14-bit rate per voice, optionally modulated by the previous voice's output |
| Envelopes | ADSR (attack, decay, sustain, release) or GAIN (direct, linear, exponential), at the chip's rates (`snes_dsp_rate`) |
| Noise | A 15-bit LFSR at a selectable rate, replacing a voice's samples |
| Echo | A delay buffer in APU RAM, an 8-tap FIR filter, feedback and its own volumes |
| Flags | ENVX, OUTX and ENDX update at the chip's steps |

The phase order and arithmetic follow the source of the `snes_spc` library, and
`make dsp_ref_check` compares the two sample by sample.

## 11. Controllers: `snes_joypad` and `snes_joy_pins`

An SNES pad is a 16-bit shift register (12 buttons and 4 ID bits).

**`snes_joypad`** implements the 5A22's side:

- **Manual reading:** a `$4016` write sets the latch line; each read of `$4016` or `$4017`
  returns one bit and pulses that port's clock.
- **Auto-read** (`$4200` bit 0): at dot 33 of the first V-blank line, the block latches
  the pads, then clocks both ports 16 times, about three lines in all, with `$4212` bit 0
  set while busy. The results land in `$4218-$421F` (pads 1-4, from D0 and D1 of each
  port). Manual access is ignored while it runs.

**`snes_joy_pins`** is the connector. The core's clocks are one-clock strobes, too short
for a pad, so each becomes a longer low pulse at the pin; the pad shifts on its rising
edge, after the core has sampled. The data line arrives at any time, so it is
synchronised and inverted (the registers read 1 for pressed). Only D0 has a pin.

## 12. The Cartridge: `snes_cart_map`

A cartridge's ROM appears in the CPU's map in one of two common layouts:

| Layout | ROM | SRAM |
| --- | --- | --- |
| **LoROM** | The upper half (`$8000-$FFFF`) of banks `$00-$7D` and `$80-$FF`, plus the lower half of `$40-$6F`/`$C0-$EF`: byte = {bank[6:0], A[14:0]} | `$70-$7D`/`$F0-$FF`: `$0000-$7FFF` |
| **HiROM** | All of banks `$40-$7D`/`$C0-$FF`, plus the upper half of `$00-$3F`/`$80-$BF`: byte = {bank[5:0], A[15:0]} | `$20-$3F`/`$A0-$BF`: `$6000-$7FFF` |

`snes_cart_map` is combinational, so the memory behind it sees the address at once. It
masks addresses to the ROM and SRAM sizes, so a smaller chip repeats through its area.
ROM goes up to 4 MB and SRAM up to 128 KB.

**`CART_LAT`** (a parameter of `snes`) is how many clocks the cartridge takes to answer
a new address. After a DMA burst the CPU is held `CART_LAT` + 1 clocks before RDY can
rise. Block RAM answers in 1 clock and the QMTECH SDRAM in up to 3, so `snes_board`
uses 3. With 4 or more, DMA latches a byte before it arrives.

## 13. Outputs: `snes_vga_out` and `snes_audio_sdm`

**Video.** An SNES line is 1,364 master clocks, exactly twice a VGA line at 682 clocks
(31.49 kHz). So `snes_vga_out` shows **each SNES line twice**, still on the master clock,
with no frame buffer and no second clock: the monitor runs at the SNES's own 60.10 Hz. A
line drawn during SNES line V arrives during V + 1 and is shown during V + 2. Each column
becomes two VGA pixels (the half-pixel and the pixel), 512 wide, which is native in the
512-wide modes.

**Audio.** `snes_audio_sdm` is a second-order delta-sigma modulator: a signed 16-bit
sample in, one bit out per master clock, for a pin with an RC low-pass filter. The input
is limited to three quarters of full scale, where a second-order loop stays stable. The
ZedBoard instead sends the DSP's 16-bit samples to its ADAU1761 codec.

## 14. The Board Wrapper: `snes_board`

`snes_board` (in the QMTECH EP4CGX150 build, also used by the ZedBoard) connects the
blocks above and supplies the cartridge:

| Source | When |
| --- | --- |
| A 32 KB LoROM in block RAM | From power-up (a demo by default) |
| SDRAM (`snes_cart_sdram`), up to 4 MB | After `snes_uart_loader` has received a ROM at 921,600 baud; the SNES is held in reset meanwhile |
| An external ROM port | `i_ext_en`: the ZedBoard's cartridge in PS DDR, through a 64 KB block-RAM cache (`snes_ddr_cart`), loaded from an SD card by `snes_sd_loader` |

SRAM (up to 128 KB) is block RAM and is lost at power-off.

## 15. Known Limits

- **Timings from documentation, not hardware:** IRQ and NMI latencies are approximate,
  and DRAM refresh (about 40 master clocks a line) and DMA start-up overhead are not
  modelled.
- **Multiply and divide** publish only at the end; real hardware shows partial results
  while busy.
- **The PPU** draws a line at a time, not in the real chip's fetch order, so mid-line
  register writes (outside HDMA) take effect on the next line. `$4201` bit 7's gate on
  the H/V latch is not built.
- **Controllers:** only D0 of each port has a pin (no multitap).
- **No hardware comparison** of the DSP or PPU output: they match references and test
  ROMs, not captures from a console.
