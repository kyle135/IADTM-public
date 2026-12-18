# TurboGrafx-16 / PC Engine — Hardware Description

How the `tg16` RTL works: what each block is, how it is clocked, how the blocks talk to
each other, and why they are built the way they are. The original console comes in
only where it explains a design choice.

For status and commands see the [README](../README.md); for the gate definitions see
[TG16_GATES.md](TG16_GATES.md).

## Contents

1. [The Big Picture](#1-the-big-picture)
2. [One Clock and Memories on the Falling Edge](#2-one-clock-and-memories-on-the-falling-edge)
3. [The CPU and PSG: `huc6280`](#3-the-cpu-and-psg-huc6280)
4. [The System Bus: `tg16_system`](#4-the-system-bus-tg16_system)
5. [The VDC: `tg16_vdc`](#5-the-vdc-tg16_vdc)
6. [The Renderer: `tg16_vdc_render`](#6-the-renderer-tg16_vdc_render)
7. [The VCE: `tg16_vce`](#7-the-vce-tg16_vce)
8. [Video Timing and the VGA Picture](#8-video-timing-and-the-vga-picture)
9. [The Pad: `tg16_controller_port`](#9-the-pad-tg16_controller_port)
10. [The Cartridge](#10-the-cartridge)
11. [The TurboDuo (`CD_ENA`)](#11-the-turboduo-cd_ena)
12. [Sound Output](#12-sound-output)
13. [Parameters](#13-parameters)
14. [Known Limits](#14-known-limits)

---

## 1. The Big Picture

The PC Engine (TurboGrafx-16 in North America) is built from three Hudson / NEC chips:

- The **HuC6280** CPU: a 65C02 core with an MMU that maps its 64 KB logical space into
  2 MB, plus a six-channel wavetable sound generator (PSG), a timer and an I/O port, all
  on one die.
- The **HuC6270** VDC (video display controller): backgrounds and sprites from its own
  64 KB of VRAM.
- The **HuC6260** VCE (video colour encoder): the palette and the dot clock.

Games come on a credit-card-sized **HuCard** holding ROM. The CD-ROM² add-on (built
into the TurboDuo) adds a CD drive, RAM and ADPCM sound.

The RTL is one module per chip, all on one clock:

```
tg16                              (21.477 MHz master clock)
├── tg16_system
│   ├── huc6280                   CPU, MMU, PSG, timer, I/O port (iadtm_ip/units/cpu/huc_6280)
│   ├── boot ROM or HuCard ROM    block RAM (or the external cartridge bus)
│   ├── 8 KB work RAM
│   └── Super RAM, CD RAM, backup RAM   (CD_ENA)
├── tg16_vdc                      HuC6270: registers, 64 KB VRAM, DMA, timing
│   └── tg16_vdc_render           line renderer, SAT, line buffers
├── tg16_vce                      HuC6260: palette, dot clock, RGB
├── tg16_controller_port          pad multiplexer
└── tg16_cd                       CD interface (CD_ENA)
    ├── tg16_cd_drive             CD-ROM drive (SCSI target)
    └── tg16_cd_adpcm             ADPCM unit
```

### Top-level ports

| Port | Direction | Meaning |
| --- | --- | --- |
| `i_clk`, `i_rst_n` | in | 21.477 MHz master clock; reset synchronous to it |
| `o_vga_hsync`, `o_vga_vsync`, `o_vga_de`, RGB | out | Line-doubled VGA, 8 bits per colour |
| `o_audio_left`, `o_audio_right` | out | Signed 16-bit stereo |
| `i_pad`, `i_pad6`, `i_pad6_ena` | in | Buttons (pressed = 1); buttons III-VI and the six-button switch |
| `i_cart_we`, `i_cart_wadr`, `i_cart_wdat` | in | Write the HuCard ROM while reset is held (a loader) |
| `o_cart_*`, `i_cart_rdat`, `i_cart_ready` | out / in | External cartridge bus (`EXTERNAL_CART_ENA`) |
| CD image port, `o_cd_*` | out / in | Disc image source and separate CD audio and ADPCM outputs (`CD_ENA`) |

## 2. One Clock and Memories on the Falling Edge

The real console runs everything from a 21.477 MHz master clock (six times the colour
carrier). So does the RTL: one clock, `i_clk`, for the CPU, the VDC, the VCE and the CD
unit. The board supplies it; `tg16` has no PLL. On the ZedBoard an MMCM makes it from
100 MHz.

### CPU speed

The HuC6280 runs at 7.16 MHz (high speed) or 1.79 MHz (low speed), chosen by software
with the `CSH` and `CSL` instructions. `tg16_system` counts master clocks in a 12-step
phase and enables the CPU on:

- step 0 only, in low speed: 21.477 / 12 = 1.79 MHz;
- steps 0, 3, 6 and 9, in high speed: 21.477 / 3 = 7.16 MHz.

The enable also waits for `i_ready` and, on an external cartridge cycle, for
`i_cart_ready`.

### Memories on the falling edge

The CPU takes read data at the end of the clock it is enabled on. Block RAM needs a clock
edge between address and data. `tg16_system` clocks its memories (boot ROM, HuCard ROM,
work RAM, the TurboDuo RAMs) on the **falling** edge of `i_clk`: the address is ready
after the rising edge, the RAM samples it half a clock later, and the data is there by
the next rising edge. A read takes one clock while the memories stay block RAM.

## 3. The CPU and PSG: `huc6280`

The CPU is the repository's [`huc_6280`](../../../cpu/huc_6280/README.md), whose README
covers its internals. What the console uses:

| Part | Use in the console |
| --- | --- |
| 65C02 core | Plus the HuC6280's additions: the `T` flag, block transfers, `TAM`/`TMA`, `ST0-ST2` (direct VDC writes), `CSH`/`CSL` |
| MMU | Eight MPR registers each map an 8 KB logical page to one of 256 physical 8 KB banks, giving a 21-bit physical address |
| PSG | Six wavetable channels at `$FF:$0800` (below) |
| Timer | `$FF:$0C00`, raises the timer interrupt |
| I/O port | `$FF:$1000`: the pad's nibble in, SEL and CLR out |
| Interrupts | IRQ1 from the VDC, IRQ2 from the CD unit, the timer |

### The PSG

Each of the six channels plays a 32-sample, 5-bit **waveform** that software loads, at a
12-bit frequency, with 5-bit volume and separate left and right balance. A channel can
instead output a value written directly (**DDA** mode, for sampled sound). Channels 5 and
6 can be **noise** generators, and channel 2 can frequency-modulate channel 1 (the
**LFO**). The PSG mixes the channels into signed 16-bit stereo samples, `o_audio_left`
and `o_audio_right` (about +/-24,575 at full volume).

## 4. The System Bus: `tg16_system`

### Physical memory map (21 bits, 256 banks of 8 KB)

| Banks | Contents |
| --- | --- |
| `$00-$7F` | HuCard ROM (`CARTRIDGE_ENA = 1`) |
| `$00` | An 8 KB boot ROM instead (`CARTRIDGE_ENA = 0`) |
| `$40-$43` | Arcade Card ports 0-3 (`AC_ENA`; over the HuCard): every address is the port's data |
| `$68-$7F` | Super RAM, 192 KB (`CD_ENA`; over the HuCard) |
| `$80-$87` | CD RAM, 64 KB (`CD_ENA`) |
| `$F7` | Backup RAM, 2 KB (`CD_ENA`) |
| `$F8-$FB` | 8 KB work RAM, mirrored four times (`SGX_ENA`: 32 KB, one bank each) |
| `$FF` | I/O page (below) |
| anything else | Open bus: reads `$FF` |

### The I/O page (bank `$FF`)

| Address | Device |
| --- | --- |
| `$0000-$03FF` | VDC (`SGX_ENA` in SuperGrafx mode: every 32 bytes, VDC 1 at `$00-$07`, the HuC6202 at `$08-$0F`, VDC 2 at `$10-$17`, `$FF` at `$18-$1F`) |
| `$0400-$07FF` | VCE |
| `$0800` | PSG |
| `$0C00` | Timer |
| `$1000` | I/O port (pad) |
| `$1800-$1BFF` | CD interface (`CD_ENA`), but for `$1A00-$1AFF` |
| `$1A00-$1AFF` | Arcade Card registers (`AC_ENA`) |

The VDC and VCE are reached through a small video bus: `tg16_system` gives them the low
address bits, the data and one access strobe per CPU cycle (`o_video_acc`), so a write
lands once even though the CPU's address stays on the bus for several master clocks.

### The I/O port

| Bit | Read |
| --- | --- |
| 7 | 1: no CD-ROM attached (0 with `CD_ENA`) |
| 6 | 0: a TurboGrafx, not a PC Engine |
| 5-4 | 1 |
| 3-0 | The pad's selected nibble |

Writes drive bit 0 (SEL) and bit 1 (CLR) to the pad.

## 5. The VDC: `tg16_vdc`

### CPU interface

The VDC is reached through four addresses (A1-A0):

| A1-A0 | Write | Read |
| --- | --- | --- |
| 0 | Register select | Status |
| 1 | (unused) | |
| 2 | Data, low byte | Data, low byte |
| 3 | Data, high byte | Data, high byte |

The high-byte write is the one that acts: it completes a 16-bit register write.

### Registers

| Register | Name | Use |
| --- | --- | --- |
| `$00` | MAWR | VRAM write address |
| `$01` | MARR | VRAM read address (writing it reads VRAM into the read latch) |
| `$02` | VWR / VRR | VRAM data: a write stores and steps MAWR; a read returns the latch, steps MARR and reads ahead |
| `$05` | CR | Interrupt enables (bits 3-0), sprite and background enable, VRAM address step (bits 12-11: 1, 32, 64 or 128) |
| `$06` | RCR | Raster compare line |
| `$07`, `$08` | BXR, BYR | Background scroll |
| `$09` | MWR | Background map size (32/64/128 x 32/64 tiles) |
| `$0A`, `$0B` | HSR, HDR | Horizontal sync and start; display width |
| `$0C`, `$0D`, `$0E` | VPR, VDW, VCR | Vertical sync and start; display height; end |
| `$0F` | DCR | DMA control: interrupt enables, SATB DMA repeat |
| `$10-$12` | SOUR, DESR, LENR | VRAM-to-VRAM DMA: source, destination, length (writing LENR starts it) |
| `$13` | DVSSR | Sprite table (SATB) DMA source: copied into the internal SAT at the next vertical blank |

### Status and IRQ1

| Bit | Flag |
| --- | --- |
| 0 | Sprite 0 collision |
| 1 | Sprite overflow |
| 2 | Raster compare |
| 3 | SATB DMA done |
| 4 | VRAM DMA done |
| 5 | Vertical blank |
| 6 | Busy (DMA running) |

A flag sets only when its interrupt is enabled (CR, DCR). IRQ1 is their OR, and reading
status clears them.

### VRAM

64 KB as 32 K 16-bit words, in a true dual-port memory: port A for the CPU's data port
and DMA, port B for the renderer.

### Raster counter

The raster counter is 64 on the first display line and counts on through vertical blank
to the next frame's first display line. The raster compare interrupt is raised **one
line before** the matching line is composed, so the CPU has a full line to change BXR,
BYR or CR before they are latched.

BYR: the background row counter loads from BYR at the start of the frame and on every
BYR write, and steps before each line, so the first line after a write shows row
BYR + 1, as on the chip.

## 6. The Renderer: `tg16_vdc_render`

The renderer composes **one line ahead** into line buffers, then shows it:

```
line t-1:  compose line t into buffer half A      show line t-1 from half B
line t:    compose line t+1 into half B           show line t from half A
```

There are two buffers, background and sprite, each 512 entries with two halves.

### Composing a line (about 900 of the 1,364 clocks), on VRAM port B

1. **Sprite evaluation:** the 64 entries of the internal SAT are checked against the
   line, one per clock. Up to 16 sprite cells (16 pixels wide each) are kept, in SAT
   order; a 17th sets the **overflow** flag.
2. **Background:** for each tile, the BAT entry (4-bit palette, 12-bit tile number) at
   row x width + column, then the tile's row: planes 0 and 1 at tile x 16 + row, planes 2
   and 3 eight words later. Eight clocks per tile, with the next tile fetched meanwhile.
3. **Sprite cells,** last kept first, so a lower SAT index overwrites a higher one. Each
   cell row is four words (one per plane) at cell x 64 + 16 x plane + row. Sixteen clocks
   per cell.

### Sprites

A SAT entry is four words:

| Word | Contents |
| --- | --- |
| 0 | Y (raster-relative, as on the chip) |
| 1 | X (screen X + 32) |
| 2 | Pattern (bits 10-1) |
| 3 | Palette (3-0), in front of the background (7), two cells wide (8), horizontal flip (11), height 16/32/64 (13-12), vertical flip (15) |

**Sprite 0 collision:** SAT entry 0's cells are drawn last. If one of their opaque pixels
lands on an opaque pixel of another sprite on the same line, status bit 0 sets (with
CR bit 0) and raises IRQ1. The other sprites' opaque pixels are marked in a 512-bit map
cleared each line.

**SATB DMA** copies 256 words from VRAM into the internal SAT during vertical blank,
through the renderer's VRAM port.

### Pixel priority

A pixel's palette index is:

- background: palette x 16 + colour, with colour 0 meaning index 0 (the backdrop);
- sprite: `$100` + palette x 16 + colour.

A sprite pixel shows if it is in front, or if the background pixel is colour 0. Outside
the display window the overscan colour (index `$100`) shows.

## 7. The VCE: `tg16_vce`

The VCE holds **512 colours of 9 bits** (3 bits each of green, red and blue):
`$000-$0FF` are the 16 background palettes, `$100-$1FF` the 16 sprite palettes, and
`$100` doubles as the overscan colour.

| A2-A0 | Register |
| --- | --- |
| 0 | Control: bits 1-0 the dot clock (/4, /3 or /2 of the master clock: 5.37, 7.16 or 10.74 MHz), passed to the VDC |
| 2, 3 | Colour table address, low and high |
| 4, 5 | Colour data, low and high: the low write is held until the high write stores the colour and steps the address; a high read also steps it |

The pixel path looks up the renderer's 9-bit index and widens each 3-bit channel to 8
bits, two clocks later (black outside the picture).

## 8. Video Timing and the VGA Picture

**One TG16 line is 1,364 master clocks,** exactly two VGA lines of 682 (31.5 kHz). So the
picture is line-doubled straight from the master clock, with no frame buffer and no
second clock:

| | Value |
| --- | --- |
| TG16 lines per frame | 263 (526 VGA lines, 59.9 Hz) |
| Hsync | Low for clocks 0-81 of each 682-clock VGA line |
| Picture | Clocks 123-634 (512 clocks) and VGA lines 0-479 |
| Vsync | Low on VGA lines 490-491 |
| TG16 line t | VGA lines 2t and 2t + 1 |

**The display window** is placed as the chip places it:

- width (HDR + 1) x 8 dots at the VCE's dot clock, so a dot is 2, 1.5 or 1 VGA clocks;
- height VDW + 1 lines;
- first line VSW + VDS + 3 lines after vertical sync (VPR), first dot (HSW + HDS + 2) x 8
  dots after horizontal sync (HSR).

The VCE ends the frame after 263 lines, so VCR and HDE have no visible effect. The VGA
picture shows the 240 lines from 20 after vertical sync, starting 192 master clocks after
horizontal sync (`V_REF`, `H_REF`). The power-on register values (VPR `$0F02`, HSR
`$0202`, 256 dots at /4) fill it exactly. A window placed elsewhere is cut at the picture's
edge, as a TV's overscan would cut it.

## 9. The Pad: `tg16_controller_port`

The PC Engine pad sends four buttons at a time through the I/O port:

- **SEL** (I/O bit 0) = 1 selects Up, Right, Down, Left; SEL = 0 selects I, II, Select,
  Run.
- **CLR** (I/O bit 1) = 1 makes all four read as pressed, as on the real pad.

With `i_pad6_ena` it is a **six-button pad**: each CLR pulse switches between two banks.
In the second bank SEL = 1 reads 0000 (all directions pressed, which a real pad cannot do,
the sign games look for) and SEL = 0 reads III, IV, V, VI.

## 10. The Cartridge

**HuCard ROM** lives in block RAM, filled from `CARTRIDGE_HEX` at configuration or written
through `i_cart_we` while reset is held. Its size is a power of two up to 1 MB (mirrored
over banks `$00-$7F`), or 384 KB, which is mapped as the real 3 Mbit HuCard: banks
`$00-$3F` hold the first 256 KB, and `$40-$7F` the last 128 KB twice.

**The external cartridge bus** (`EXTERNAL_CART_ENA`) moves the HuCard (and with `CD_ENA`
the Super RAM and CD RAM) outside the core. The CPU holds the address through its cycle
and waits while `i_cart_ready` is low. `o_cart_ena` marks the clock in which the CPU would
end the cycle; it ends it only if `i_cart_ready` is high then, so a write happens exactly
once. The ZedBoard TurboDuo build puts this bus in the PS DDR behind a cache.

## 11. The TurboDuo (`CD_ENA`)

With `CD_ENA` the HuCard ROM holds the **Super System Card 3.0** BIOS (256 KB) and the
CD-ROM² unit is added.

### Memories

| Memory | Size | Banks |
| --- | --- | --- |
| Super RAM | 192 KB | `$68-$7F`, over the HuCard |
| CD RAM | 64 KB | `$80-$87` |
| Backup RAM | 2 KB | `$F7`, `$0000-$07FF`: unlocked by writing `$1807` with bit 7 set; locked by reading `$1803` and at reset. Locked, or past 2 KB, it reads `$FF` and ignores writes |
| ADPCM RAM | 64 KB | Inside `tg16_cd_adpcm`, reached through its ports |

Super RAM and CD RAM share one 256 KB block RAM (or the external bus).

### The CD interface: `tg16_cd`

The interface at `$FF:$1800` is the host side of a SCSI bus. By A3-A0:

| A3-A0 | Read | Write |
| --- | --- | --- |
| 0 | SCSI status: BSY, REQ, MSG, C/D, I/O | Pulse SEL |
| 1 | Data | Data |
| 2 | ACK (bit 7), interrupt enables | |
| 3 | Interrupt status: data ready, transfer done, subchannel, ADPCM end and half; bit 1 toggles on each read, which also locks backup RAM | |
| 4 | | SCSI RST (bit 1) |
| 5, 6 | CD audio sample | |
| 7 | Subchannel FIFO | Bit 7 unlocks backup RAM |
| 8 | Data with automatic ACK | ADPCM address low |
| A-F | ADPCM buffer, DMA control, status, command, rate; the fader | |

`$18C0-$18C3` read `$00 $AA $55 $03`, the Super System Card's signature. IRQ2 is
(enables AND status AND `$7C`) not zero.

### The drive: `tg16_cd_drive`

A SCSI target, after Mednafen's `scsicd.cpp`:

- **Bus phases** by levels: SEL in bus free starts the command phase; a byte moves with
  REQ up, both REQ and ACK up end it, both down let the next start. Then status (0 good,
  1 check condition) and message 0.
- **Commands:** `$00` test unit ready, `$03` request sense, `$08` read(6), `$D8`/`$D9`
  audio start and end (by LBA, MSF or track; play, pause, loop or interrupt), `$DA` pause,
  `$DD` subchannel Q, `$DE` table of contents.
- **Data:** a 2048-byte sector FIFO at the drive's 126,000 bytes per second. Status bit 6
  (data ready) rises as each sector arrives and drops when the FIFO runs dry; bit 5 (done)
  comes with the status phase.
- **CD audio:** a two-sector buffer played at one stereo sample every 487 clocks
  (44,101 Hz), so a sector of 588 samples is 1/75 s.

**The disc** is an image made by `sw/tg16_cd_image.py GAME.cue OUT.img` from raw
2352-byte BIN tracks: a 512-byte header (`IADTMPCE`, track count, lead-out, each track's
start and control byte), then each sector padded to 2560 bytes (five 512-byte SD blocks).
The drive asks its image port for the header and then one sector at a time, and takes the
bytes in order with a valid strobe. A data read asks for the next sector when the FIFO is
empty and a sector-time (`SECTOR_CLKS`) has passed since the last request, and the timer
runs from the request, so a slower source such as an SD card costs no speed as long as
each sector arrives within a sector-time. In simulation `hvl/tg16_cd_disc_model.sv` answers; on the ZedBoard,
`tg16_sd_disc` reads a PmodSD.

### ADPCM: `tg16_cd_adpcm`

After Mednafen's `pcecd.cpp`: 64 KB of ADPCM RAM with an address register, read and write
pointers, a length counter (half at 32,768, end past 0), DMA from the drive (each data
byte stored as it is read through `$1808`), and an MSM5205 decoder playing 4-bit ADPCM at
32 kHz / (16 - rate), high nibble first. Its 12-bit output goes to the mix.

### The Arcade Card: `tg16_arcade` (`AC_ENA`)

`FEAT-050`. 2 MB of RAM that the CPU reaches only through four ports. Each port has a
24-bit base, a 16-bit offset, a 16-bit increment and a control byte, at `$1Ax2-$1Ax9`
(x = 0-3). A read or write of the port's data (`$1Ax0` or `$1Ax1`, or any address in
bank `$40 + x`) reaches the RAM byte at base + offset (control bit 1; bit 3 makes the
offset signed), taking the low 21 bits. When the CPU ends that cycle, with auto-increment
on (bit 0), the increment (signed with bit 2) is added to the base (bit 4) or to the
offset. Writing `$1AxA` adds the offset to the base; with control bits 6:5 at 01 or 10,
so does a write of the offset's low or high byte. `$1AE0-$1AE3` is a 32-bit register that
a write to `$1AE4` shifts and a write to `$1AE5` rotates, by a signed 4-bit count (left
when positive). `$1AFE` reads `$10` and `$1AFF` `$51`, the value the System Card looks
for. Every other address reads `$FF`, and reset clears every register.

The registers change only when a cycle ends, so the RAM address holds through the cycle.
The RAM is a block RAM in the unit benches (`tg16_system`, `AC_ENA` without
`EXTERNAL_CART_ENA`). With `EXTERNAL_CART_ENA` it goes on the external bus with
`o_cart_ac` high and its byte on `o_cart_adr`, and the ZedBoard keeps it in the PS DDR.

No NEC or Hudson manual for the card is at hand. The register table comes from the
"Otaku no PCE" crib sheet (as given on ChibiAkumas' HuC6280 page) and from Bonknuts'
description of the card, and neither states every rule. The choices they leave open are
listed under the Arcade Card phases in [TG16_GATES.md](TG16_GATES.md#arcade-card-phases-0-3).

### The SuperGrafx: `tg16_vpc` (`SGX_ENA`)

`FEAT-050`. A second `tg16_vdc`, with its own 64 KB of VRAM, runs from the same clock and
reset as the first, so its timing matches the first's exactly. The HuC6202 (`tg16_vpc`)
mixes the two VDCs' pixels into the one the VCE gets. Work RAM is 32 KB. `i_sgx` is the
console's switch: at PC Engine (0) the video page is VDC 1's alone, mirrored as on a PC
Engine, and only VDC 1 is shown.

In SuperGrafx mode, `$0008` and `$0009` hold a nibble for each of four screen regions:
both windows, window 2 only, window 1 only, neither. Each nibble has a priority mode
(bits 3:2) and one enable per VDC (bits 1:0). `$000A-$000D` are the two windows' 10-bit
widths, counted from the start of the line (VDC 1's horizontal sync), and a width below
`$40` is no window. `$000E` bit 0 sends the CPU's ST0/ST1/ST2 to VDC 2. For that the
HuC6280 marks those writes on a new output, `o_st`. `$08-$0D` read back what was written
(the width high bytes only bits 1:0), and `$0E` and `$0F` read 0. At reset both priority
registers are `$11` and there are no windows, so VDC 1 is shown alone.

Each VDC hands over a pixel it has already resolved: a sprite, a background pixel,
colour 0, or `$100` outside its display window. The HuC6202 sees only that, as on the
real console, so in a region it puts VDC 1 in front (modes 00 and 11). Mode 01 puts VDC
1's sprites behind VDC 2's background, and mode 10 puts VDC 2's sprites in front of VDC
1's background. Where nothing is opaque it shows `$100` if a shown VDC is outside its
display window, and colour 0 otherwise. The mixer is combinational between the VDCs'
registered pixels and the VCE, so the picture's timing does not change. IRQ1 is either
VDC's.

The source is Charles MacDonald's "NEC SuperGrafx hardware notes", text and no code, and
preliminary by its own account. Its open points and the choices made here are listed
under the SuperGrafx phases in [TG16_GATES.md](TG16_GATES.md#supergrafx-phases-0-4).

## 12. Sound Output

| Configuration | `o_audio_left` / `o_audio_right` |
| --- | --- |
| HuCard | The PSG's signed stereo samples |
| `CD_ENA` | (PSG + CD audio + 8 x ADPCM) / 2, saturated; `o_cd_left`, `o_cd_right` and `o_cd_adpcm` give the parts |

The fader (`$180F`) fades CD audio or ADPCM from full to silent over 6 s (2.5 s with
bit 2). The ZedBoard sends the samples to its ADAU1761 codec (at 44.1 kHz from the codec's
PLL in the TurboDuo build, so CD audio needs no resampling).

## 13. Parameters

| Parameter | Meaning |
| --- | --- |
| `CARTRIDGE_ENA` | A HuCard at banks `$00-$7F` (1) or an 8 KB boot ROM at `$00` (0) |
| `CARTRIDGE_HEX`, `CART_BYTES` | HuCard contents and size (power of two to 1 MB, or 393216) |
| `ROM_HEX` | The boot ROM's contents |
| `CD_ENA` | Build a TurboDuo |
| `EXTERNAL_CART_ENA` | Put the HuCard (and the CD RAMs) on the external bus |
| `AC_ENA` | With `CD_ENA`, add the Arcade Card (its RAM on the external bus with `EXTERNAL_CART_ENA`) |
| `SGX_ENA` | Build a SuperGrafx: a second VDC, the HuC6202, 32 KB of work RAM (`i_sgx` selects the mode) |
| `V_REF`, `H_REF` (VDC) | Where the VGA picture starts relative to the syncs |

## 14. Known Limits

- **No multitap.** The Arcade Card's and the SuperGrafx's open choices are listed in the
  gates (`FEAT-050`).
- **CD audio channel select and mix levels** are not checked against hardware.
- **The HuCard build** loads its HuCard from the SD card in JA (or builds one in); the
  TurboDuo build loads the System Card into DDR with xsdb.
- **The TurboDuo build** has not been run on the board yet (`FEAT-049`).
