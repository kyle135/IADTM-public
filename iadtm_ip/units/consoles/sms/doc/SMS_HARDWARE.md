# Sega Master System — Hardware Description

How the `sms` RTL works: what each block is, how it is clocked, how the blocks talk to
each other, and why they are built the way they are. The original console comes in
only where it explains a design choice.

For status and commands see the [README](../README.md); for the bring-up phases and
checks see [SMS_GATES.md](SMS_GATES.md).

## Contents

1. [The Big Picture](#1-the-big-picture)
2. [Clocks and Reset](#2-clocks-and-reset)
3. [The CPU](#3-the-cpu)
4. [The CPU Bus: `sms_cpu_map`](#4-the-cpu-bus-sms_cpu_map)
5. [The Sega Mapper and the Cartridge](#5-the-sega-mapper-and-the-cartridge)
6. [VDP Registers: `sms_vdp_regs`](#6-vdp-registers-sms_vdp_regs)
7. [The Renderer: `sms_vdp_render`](#7-the-renderer-sms_vdp_render)
8. [Interrupts](#8-interrupts)
9. [Sound: `sms_psg`](#9-sound-sms_psg)
10. [Controllers](#10-controllers)
11. [Build-Time Options](#11-build-time-options)
12. [Known Limits](#12-known-limits)

---

## 1. The Big Picture

The Master System is a small machine: a Z80A CPU, 8 KB of work RAM, and one custom
chip, the **VDP** (Video Display Processor, a Sega design descended from the TI
TMS9918A) with 16 KB of its own video RAM. The SN76489 sound chip sits inside the VDP
package. The cartridge holds ROM and a **Sega mapper** that banks it into the Z80's
64 KB address space.

The Z80 has two buses: a 64 KB memory space and a 256-port I/O space. On the Master
System, memory is ROM and RAM, and **everything else is on I/O ports**: the VDP, the
sound chip and the controllers. Video RAM is not in the CPU's address space at all;
the CPU reaches it only through the VDP's data port.

The RTL has two clock domains, the pixel clock and a divided CPU clock:

```
                  i_clk (25 MHz pixel clock)
                         |
            +------------+-------------------+
            |                                |
     divide by CPU_DIV                       |
            |                                |
   r_cpu_clk (3.571 MHz)                     |
            |                                |
  CPU SIDE (r_cpu_clk)               PIXEL SIDE (i_clk)
  +---------------------------+      +--------------------------------+
  | z80                       |      | vga_syn_counters (640 x 480)   |
  | sms_cpu_map               |      | sms_vdp_render                 |
  |   Sega mapper, 8 KB WRAM  |      |   16 KB VRAM, 32-byte CRAM     |
  |   I/O decode              |      |   background, sprites,         |
  | sms_vdp_regs  ($BE/$BF) --+----->|   line interrupt               |
  | sms_psg       ($7F)       |<-----+   vsync, sprite flags          |
  +---------------------------+      +--------------------------------+
```

The hierarchy:

```
sms
├── z80                    (iadtm_ip/units/cpu/zil_z80)
├── sms_cpu_map
│   └── sms_wram           (8 KB)
├── sms_joypad             (pads to ports $DC and $DD)
├── sms_psg
├── sms_vdp_regs
├── sms_vdp_render         (sms_vdp_render_ise: a 1-bit stub for the Basys 2's ISE flow)
│   ├── sms_vram           (16 KB, true dual-port)
│   └── sms_ram_dp         (CRAM, dual-port)
└── vga_syn_counters       (iadtm_ip/units/display/vga)
```

### Top-level ports

| Port | Direction | Meaning |
| --- | --- | --- |
| `i_clk` | in | Pixel clock: one clock per 640 x 480 pixel (25 MHz) |
| `i_rst_n` | in | Reset, active low |
| `o_vga_hsync`, `o_vga_vsync` | out | VGA syncs |
| `o_vga_r`, `o_vga_g`, `o_vga_b` | out | 5, 6 and 5 bits |
| `o_beep` | out | One-bit PWM audio |
| `o_leds`, `o_dig`, `o_seg` | out | Debug: heartbeat, MREQ, low address nibble |
| `i_ckey` | in | Two board keys (pad 1 up and down without `SMS_EXTERNAL_PAD`) |
| `o_sd_*`, `i_sd_miso` | out / in | MicroSD SPI, held idle (no loader uses it) |
| `o_ext_rom_adr`, `i_ext_rom_rdat` | out / in | Cartridge ROM outside the core (`SMS_EXTERNAL_ROM`) |
| `i_pad1`, `i_pad2`, `i_pause_n` | in | The two pads, pressed = 1, and the Pause button (`SMS_EXTERNAL_PAD`) |

| Parameter | Default | Meaning |
| --- | --- | --- |
| `ROM_DEPTH`, `ROM_ADDR_BITS` | 524288, 19 | Internal ROM size (512 KB) |
| `CPU_DIV` | 14 | `i_clk` cycles per CPU cycle. Set 7 for a 25 MHz pixel clock |

## 2. Clocks and Reset

### The pixel clock

`i_clk` clocks the VGA counters and the renderer, one clock per pixel of a standard
640 x 480 frame (800 x 525 clocks, about 59.5 Hz at 25 MHz).

### The CPU clock

The real Z80A runs at 3.579545 MHz (the NTSC colour carrier). `sms` divides `i_clk` by
`CPU_DIV` with a counter, making a square wave `r_cpu_clk`, low for the first half of
the count and high for the second. With `i_clk` = 25 MHz and `CPU_DIV` = 7 that is
3.571 MHz, 0.2% slow.

`r_cpu_clk` is a generated clock. The Z80, the address decode, work RAM, the VDP
register block and the sound chip run on it. The Z80's own clock enable is tied high,
because the clock is already divided.

The default `CPU_DIV` of 14 is for a 50 MHz `i_clk`. VGA timing needs 25 MHz, so a
board must use 7.

### Crossing between the domains

- **CPU to pixel:** VRAM and CRAM writes and the VDP register values come from
  `sms_vdp_regs` on the CPU clock. A CPU clock is 7 pixel clocks long, so the renderer
  sees each write's address, data and strobe as steady levels.
- **Pixel to CPU:** vertical sync and the sprite overflow and collision flags are
  levels that change at most once per line, so `sms_vdp_regs` samples them directly,
  and detects the vsync edge itself.

### Reset

`i_rst_n` resets the divider asynchronously. A two-flop bridge asserts the CPU-side
reset at once and releases it on the CPU clock, so the Z80 never leaves reset in the
middle of a clock.

## 3. The CPU

The CPU is the repository's [`zil_z80`](../../../cpu/zil_z80/README.md) (module `z80`),
a Z80 with the real chip's bus cycles: an M1 opcode fetch with refresh, memory reads and
writes, and I/O cycles with their extra wait state.

| CPU input | Driven by |
| --- | --- |
| `i_ce` | 1 (the clock is already divided) |
| `i_int_n` | VDP frame interrupt AND line interrupt (section 8) |
| `i_nmi_n` | The Pause button with `SMS_EXTERNAL_PAD`, otherwise inactive |
| `i_wait_n`, `i_busrq_n` | Inactive |

The Z80's strobes (`MREQ`, `IORQ`, `RD`, `WR`, `M1`, `RFSH`) go to `sms_cpu_map`.

## 4. The CPU Bus: `sms_cpu_map`

`sms_cpu_map` turns the Z80's active-low strobes into local enables:

```
memory read  = MREQ & RD      memory write = MREQ & WR
I/O read     = IORQ & RD      I/O write    = IORQ & WR
```

### Memory map

| Address | Contents |
| --- | --- |
| `$0000-$03FF` | ROM page 0, always (keeps the reset and interrupt vectors in place) |
| `$0400-$3FFF` | Slot 0: the rest of the 16 KB page in `$FFFD` |
| `$4000-$7FFF` | Slot 1: the 16 KB page in `$FFFE` |
| `$8000-$BFFF` | Slot 2: the 16 KB page in `$FFFF` |
| `$C000-$DFFF` | 8 KB work RAM (`sms_wram`) |
| `$E000-$FFF7` | Work RAM mirror (address bit 13 dropped) |
| `$FFF8-$FFFB` | Fall through to slot 2 ROM |
| `$FFFC-$FFFF` | Mapper registers, written and read back (the RAM mirror stops at `$FFF7` so they are not shadowed) |

### I/O ports

| Port | Read | Write |
| --- | --- | --- |
| `$7F` | | PSG |
| `$BE` | VDP data (VRAM byte) | VDP data (VRAM or CRAM byte) |
| `$BF` | VDP status | VDP command |
| `$DC` | Pad 1 (and pad 2 up/down) | |
| `$DD` | Pad 2 | |
| anything else | `$FF` | ignored |

Each port is decoded on all eight address bits. (The real console decodes only a few
bits, so each port has many mirrors; software that uses a mirror will not reach it
here.)

**One strobe per I/O cycle.** A Z80 I/O cycle holds IORQ low for several clocks. The
map edge-detects the I/O read and write enables, so each I/O instruction makes exactly
one one-clock pulse. A VDP data write therefore writes one byte and steps the address
once, not once per clock.

### Read mux

Memory reads come from work RAM, a mapper register or cartridge ROM; I/O reads from the
VDP or the pads; anything unclaimed reads `$FF`.

## 5. The Sega Mapper and the Cartridge

A Master System cartridge can hold up to 512 KB, eight times the Z80's address space.
The Sega mapper divides ROM into 16 KB **pages** and lets software choose which page
appears in each of three slots, by writing the page number to `$FFFD`, `$FFFE` or
`$FFFF`.

`sms_cpu_map` computes the physical ROM byte as:

```
physical = (page << 14) | (address & $3FFF)     page = low 5 bits of the slot register
```

The first 1 KB bypasses the mapper and always reads page 0, so a page switch can never
move the reset vector. Five page bits reach 32 x 16 KB = 512 KB. An address beyond
`ROM_DEPTH` reads `$FF`.

**Where the ROM lives.** By default it is an array in the core, loaded by `$readmemh`
from a file made by `sw/sms_tools/sms_rom_to_hex.py`. With `SMS_EXTERNAL_ROM` the
mapped byte address leaves the core on `o_ext_rom_adr` and the byte comes back on
`i_ext_rom_rdat`, so a board can keep the ROM in its own memory and load a new game
without a new bitstream.

**`$FFFC`** (the cartridge RAM control register) is stored and read back, but there is
no cartridge RAM behind it.

## 6. VDP Registers: `sms_vdp_regs`

The CPU talks to the VDP through two ports. `sms_vdp_regs` holds everything the CPU can
see: the register file, the address register and the status flags.

### The command protocol

Every command is **two bytes written to `$BF`**. The first byte is latched; bits 7-6 of
the second byte choose the operation:

| Bits 7-6 | Operation | Byte 1 | Byte 2, bits 5-0 |
| --- | --- | --- | --- |
| `00` | Set the VRAM address for reading | A7-A0 | A13-A8 |
| `01` | Set the VRAM address for writing | A7-A0 | A13-A8 |
| `10` | Write a VDP register | Data | Register number (bits 3-0) |
| `11` | Set the CRAM address for writing | A4-A0 | |

After an address command, bytes move through `$BE` and the address steps by one after
each access. Any access to `$BE` re-arms the sequencer to expect a first command byte.

### Registers

| Register | Use in this RTL |
| --- | --- |
| R0 | Vertical scroll inhibit (bit 7), horizontal scroll inhibit (6), left column blank (5), line interrupt enable IE1 (4), sprite shift (3) |
| R1 | Frame interrupt enable IE (bit 5), 8x16 sprites (1) |
| R2 | Name table base, bits 3-1 (normally `$FF`: `$3800`) |
| R5 | Sprite attribute table base, bits 6-1 (normally `$FF`: `$3F00`) |
| R6 | Sprite pattern page, bit 2 (`$0000` or `$2000`) |
| R7 | Border colour (sprite palette entry 0-15) |
| R8 | Horizontal scroll |
| R9 | Vertical scroll |
| R10 | Line interrupt counter reload value |

R3 and R4 are stored but unused, as in Mode 4.

### Reads

- **`$BE`** returns a VRAM byte, then steps the address.
- **`$BF`** returns the status byte, then clears it: bit 7 frame interrupt (vblank seen),
  bit 6 sprite overflow, bit 5 sprite collision.

**Reads are atomic.** The map raises the read pulse a clock after IORQ and RD go low,
but the Z80 takes the byte only at the end of the I/O cycle. So on the pulse the block
latches the byte it will return and does the side effect (clearing status, stepping the
address) in the same clock. The port then shows the latched byte until the Z80 takes
it. Reading the live flags instead would hand the CPU an already-cleared status byte.

## 7. The Renderer: `sms_vdp_render`

The renderer holds video memory and draws the picture for a VGA monitor.

### Screen geometry

The Master System screen is 256 x 192 pixels, a grid of 32 x 24 tiles of 8 x 8. The
renderer doubles it to 512 x 384 and centres it at (64, 48) in the 640 x 480 frame.
Each SMS pixel covers two pixels on two VGA lines. Outside that window the screen shows
the border colour (R7).

### Memories

| Memory | Size | Ports |
| --- | --- | --- |
| VRAM (`sms_vram`) | 16 KB | True dual-port. Port A: CPU writes and reads. Port B: renderer fetches. Registered reads (data one clock after the address) |
| CRAM (`sms_ram_dp`) | 32 bytes | CPU writes on one port, the renderer reads palette entries on the other |
| SAT shadow | 64 x Y, X, tile | Registers that copy CPU writes to the sprite attribute table, so sprite evaluation does not compete for VRAM reads |

VRAM layout, with the usual register settings:

| Address | Contents |
| --- | --- |
| `$0000-$37FF` | Tile patterns: 32 bytes each, up to 448 tiles |
| `$3800-$3EFF` | Name table: 32 x 28 entries of 2 bytes (24 rows visible, 4 for scrolling) |
| `$3F00-$3FFF` | Sprite attribute table: 64 Y bytes, then 64 (X, tile) pairs |

### Tiles

A tile row is **4 bytes**, one per bit-plane, so a pixel's colour index is 4 bits,
one from each plane. A name table entry is 16 bits:

| Bits | Meaning |
| --- | --- |
| 8-0 | Tile number (0-511) |
| 9 | Horizontal flip |
| 10 | Vertical flip |
| 11 | Palette: background (0) or sprite (1) half of CRAM |
| 12 | Priority over sprites (not built, section 12) |
| 15-13 | Free for software |

### Background fetch

A tile spans 16 VGA pixels (8 SMS pixels doubled). In each 16-pixel span the renderer's
VRAM port B runs a six-step sequence, indexed by the low four bits of the horizontal
counter:

1. Name table low byte (tile number bits 7-0)
2. Name table high byte (tile bit 8, flips, palette, priority)
3. Pattern plane 0
4. Pattern plane 1
5. Pattern plane 2
6. Pattern plane 3

The remaining ten steps of the span are free. A registered selector keeps each returned
byte matched to the step that asked for it, since VRAM data arrives a clock late.

### Scrolling

- **Horizontal (R8):** pixel x reads background column (x + R8) mod 256. R8 is latched
  once per SMS line, so a mid-line write affects the next line, as on the real VDP.
  With **HSI** (R0 bit 6) the top 16 lines do not scroll.
- **Vertical (R9):** pixel y reads background row (y + R9) mod 224 (the 28-row map). R9
  is latched once per frame, in vertical blanking. With **VSI** (R0 bit 7) the right 8
  tile columns (x 192-255) do not scroll.

### Sprites

The Master System has 64 sprites and draws at most eight per line.

1. **Evaluation**, in the horizontal blanking before each SMS line: one SAT entry per
   clock for 64 clocks, from the SAT shadow. Each entry whose range covers the line
   (from Y + 1, 8 or 16 lines tall) is staged, up to eight. A Y of `$D0` ends the list.
   A ninth match sets the **overflow** flag. On the new line the staged slots become the
   line cache (`r_spr_*`). A SAT write during evaluation takes effect a line later, as
   on the real VDP.
2. **Pattern preload**, in the left border before the SMS window: all eight slots' four
   plane bytes are read from VRAM through port B (slots 2-7 during clocks 0-23, slots
   0-1 during 32-39).
3. **Drawing:** each slot whose X range covers the pixel decodes its colour index in
   parallel. The lowest-numbered non-transparent slot wins. Sprites always use the
   sprite (upper) half of CRAM. If two sprite pixels are opaque at the same place, the
   **collision** flag sets.

**Sprite shift** (R0 bit 3) moves every sprite 8 pixels left, so sprites can slide off
the left edge. The X comparisons are done in 9 bits, so a sprite near the right edge
clips instead of wrapping to the left. **Left column blank** (R0 bit 5) paints the left
8 pixels with the border colour, which hides the scroll seam.

### Colour

A CRAM byte is `xxBBGGRR`: 2 bits per channel, 64 colours. Each 2-bit level is expanded
to 8 bits through a slightly perceptual curve rather than plain replication. The board
takes the top 5, 6 and 5 bits.

### Line interrupt

The VDP can interrupt after a chosen line, for raster effects such as split scrolling.
The renderer keeps a down-counter:

- On each SMS line of the active display, plus the one line right after it, the counter
  decrements; if it is already zero, it reloads from R10 instead and fires a line
  interrupt.
- On every other line (the rest of the border and vertical blanking) it reloads from R10.

That produces the documented behaviour: R10 = 0 interrupts on every line, and a new R10
takes effect only after the next interrupt. The output is gated by IE1 (R0 bit 4).

## 8. Interrupts

The Z80's `INT` line is the AND of two active-low sources:

| Source | Raised | Enabled by | Cleared by |
| --- | --- | --- | --- |
| Frame interrupt (`sms_vdp_regs`) | Start of the VGA vertical sync pulse (VGA line 490, below the SMS window) | IE (R1 bit 5) | Reading `$BF` |
| Line interrupt (`sms_vdp_render`) | The line counter at zero on a counted line | IE1 (R0 bit 4) | One-clock pulse |

The frame interrupt comes from the VGA frame, so the game runs locked to the monitor's
59.5 Hz refresh and the picture never tears. Games normally run Z80 interrupt mode 1,
which jumps to `$0038`.

`NMI` comes from the Pause button (with `SMS_EXTERNAL_PAD`).

## 9. Sound: `sms_psg`

`sms_psg` is an SN76489: three square-wave tone channels and one noise channel, each
with a 4-bit attenuator. The CPU writes it at port `$7F`.

### Write protocol

- **Latch byte** (bit 7 = 1): bits 6-5 the channel, bit 4 the type (0 = tone or noise
  control, 1 = volume), bits 3-0 data.
- **Data byte** (bit 7 = 0): bits 5-0 are the upper six bits of the latched tone
  channel's 10-bit period.

### Generators

- **Tone:** a 10-bit down-counter reloads from the period and toggles the output each
  time it reaches zero.
- **Noise:** a 16-bit LFSR shifting right. White noise feeds back bit 0 XOR bit 3 (the
  Master System's taps); periodic noise just rotates. Its clock is a fixed divider
  (three rates) or tone channel 3's output, chosen by NF1-NF0.
- **Volume:** 4-bit attenuation, 0 = loudest, 15 = silent, about 2 dB per step.

### Output

The four channels are weighted by volume into a 6-bit sum, which a free-running 6-bit
PWM counter turns into the one-bit `o_beep`.

The counters run on the CPU clock with no prescaler. The real chip divides its clock by
16 first, so the RTL's notes come out 16 times too high (section 12).

## 10. Controllers

An SMS pad is six switches on a DE-9 with no logic in it. `sms_joypad` packs the two
pads into the bytes the Z80 reads, 0 for a pressed switch as on the real ports. It has no
clock and no state. Each pad comes in with pressed = 1: bits 0-5 up, down, left, right,
button 1, button 2.

| Port | Bits 0-3 | Bits 4-5 | Bits 6-7 |
| --- | --- | --- | --- |
| `$DC` | Pad 1 up, down, left, right | Pad 1 buttons 1, 2 | Pad 2 up, down |
| `$DD` | Pad 2 left, right, buttons 1, 2 | Reset button, unused: read 1 | TH-A, TH-B: read 1 (no light gun) |

`sms` feeds it:

- With `SMS_EXTERNAL_PAD`, from `i_pad1` and `i_pad2`; `i_pause_n` drives NMI (Pause is on
  the console, not a pad, so it does not pass through `sms_joypad`).
- Otherwise the two board keys are pad 1 up and down, and pad 2 is idle.

`hvl/sms_joypad_tb.sv` checks every bit of both ports for all 4,096 combinations of the
twelve switches.

## 11. Build-Time Options

| Macro | Effect |
| --- | --- |
| `SMS_EXTERNAL_ROM` | Cartridge ROM outside the core, through `o_ext_rom_adr` / `i_ext_rom_rdat` |
| `SMS_EXTERNAL_PAD` | Pads and Pause from `i_pad1`, `i_pad2` and `i_pause_n` |
| `SMS_FULL_RENDER` | Under `XILINX_ISE`, use the Mode 4 renderer instead of the Basys 2's 1-bit stub |

A board build would normally use all three.

## 12. Known Limits

- **VGA timing, not the VDP's.** The frame is 525 VGA lines at 59.5 Hz, not 262 lines at
  59.92 Hz, and the line counter counts SMS lines inside it. Software that times itself
  by counting CPU cycles per line or frame will drift.
- **No V and H counters.** Reads of `$7E` and `$7F` return `$FF`.
- **Background priority over sprites** (name table bit 12) is not built: an opaque
  sprite always wins.
- **The display enable bit** (R1 bit 6) and **sprite zoom** (R1 bit 0) are not built.
- **PSG pitch** is 16 times too high (no prescaler).
- **No cartridge RAM** behind `$FFFC`.
- **Full I/O port decode**: no port mirrors.
- **No BIOS, no FM unit (YM2413).**
- **No reset button or light gun**: `$DD` bits 4-7 read 1.
