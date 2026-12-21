# Neo Geo — Hardware Description

How the `ng` RTL works: what each block is, how it is clocked, how the blocks talk to
each other, and why they are built the way they are. The original console comes in
only where it explains a design choice. `ng` models an AES (the home console); the MVS
arcade board's extras are deferred.

For status and commands see the [README](../README.md); for the gate definitions see
[NG_GATES.md](NG_GATES.md). Register values come from the
[NeoGeo Development Wiki](https://wiki.neogeodev.org/) and MAME unless noted.

## Contents

1. [The Big Picture](#1-the-big-picture)
2. [One Master Clock: `ng_clkgen`](#2-one-master-clock-ng_clkgen)
3. [The 68000 Side: `ng_cpu_map`](#3-the-68000-side-ng_cpu_map)
4. [I/O, Interrupts and the Watchdog](#4-io-interrupts-and-the-watchdog)
5. [The Cartridge and Its Five ROM Ports](#5-the-cartridge-and-its-five-rom-ports)
6. [The Z80 Side: `ng_zmc`](#6-the-z80-side-ng_zmc)
7. [Video: `ng_lspc`, VRAM and the Raster](#7-video-ng_lspc-vram-and-the-raster)
8. [The Fix Layer: `ng_fix`](#8-the-fix-layer-ng_fix)
9. [Sprites: `ng_sprite`](#9-sprites-ng_sprite)
10. [Palette and Output: `ng_palette` and `ng_vout`](#10-palette-and-output-ng_palette-and-ng_vout)
11. [Sound: `ng_ym2610`](#11-sound-ng_ym2610)
12. [The Mix: `ng_snd_mix`](#12-the-mix-ng_snd_mix)
13. [Known Limits](#13-known-limits)

---

## 1. The Big Picture

The Neo Geo is a 68000 machine built to run arcade games:

- A **68000** at 12 MHz runs the game, with 64 KB of work RAM.
- A **Z80** at 4 MHz runs the sound driver, with 2 KB of RAM and the **YM2610** sound
  chip (FM, SSG and two kinds of ADPCM).
- The **LSPC** video chip draws a fixed text layer and up to 381 sprites, all made of
  16 x 16 tiles, with no background planes: everything on screen is sprites.
- The **cartridge** is huge for its time. It holds five separate ROMs, each on its own
  bus: P (68000 program), M (Z80 program), S (fix-layer tiles), C (sprite tiles) and V
  (ADPCM samples). The system ROM (BIOS) is on the console board.

The RTL mirrors that, with every ROM as a **request and acknowledge port** of `ng`, so a
board can serve them from SDRAM:

```
ng                                   (24.167829 MHz master clock)
├── ng_clkgen                        YM, pixel and Z80 clock enables
├── mot_68000                        (iadtm_ip/units/cpu/mot_68000)
├── ng_cpu_map                       decode, wait states, /DTACK, vector latch
├── 64 KiB work RAM
├── ng_io                            joypads, status, outputs, system latch
├── ng_irq                           three interrupt levels
├── ng_watchdog
├── ng_cart                          P ROM bank register and port
├── zil_z80                          (iadtm_ip/units/cpu/zil_z80)
├── ng_zmc                           Z80 decode, bank windows, latches, NMI; M ROM port
├── 2 KiB Z80 RAM
├── ng_ym2610                        registers and timers
│   ├── ng_ssg                       three square waves, noise, envelope
│   ├── ng_adpcma                    six ADPCM-A channels; V ROM port
│   ├── ng_adpcmb                    one ADPCM-B channel; its own ROM port
│   └── ng_fm                        four FM channels
├── ng_snd_mix                       stereo mix
├── ng_lspc                          registers, VRAM, raster, timer, auto-animation
├── ng_fix                           fix layer; S ROM port
├── ng_fix_bank                      S ROM bank of each map row
├── ng_sprite                        sprites; C ROM port
├── ng_palette                       two banks of 4,096 colours
└── ng_vout                          layers through the palette to RGB, shadow, syncs
```

## 2. One Master Clock: `ng_clkgen`

Everything runs on the 24.167829 MHz master clock (24 MHz on the MVS), with clock enables
and no clock-domain crossings. One mod-12 phase counter makes the enables:

| Part | Rate | Derivation |
| --- | --- | --- |
| 68000 | 12 MHz | `mot_68000` takes the master clock as its bus-state clock and divides by 2 itself |
| YM2610 | 8 MHz | Master / 3 |
| Pixels | 6 MHz | Master / 4 |
| Z80 | 4 MHz | Master / 6 |

The video is 384 x 264 pixels in total, 320 x 224 visible, 59.60 Hz on the AES. That is
15.6 kHz TV timing; a board needs a scan doubler for VGA (Gate 10).

## 3. The 68000 Side: `ng_cpu_map`

### Memory map

| Address | Device | Wait states |
| --- | --- | --- |
| `$000000-$0FFFFF` | P ROM, fixed first MiB, with the vectors | 0 or 1 (the cartridge's ROMWAIT pin) |
| `$100000-$1FFFFF` | 64 KiB work RAM, mirrored | 0 |
| `$200000-$2FFFFF` | P ROM bank window; writes to `$2FFFF0-$2FFFFF` select the bank (and `$2FFFE4` or `$2FFFC0` on an SMA cartridge); `Metal Slug X`'s chip is at `$2FFFE0-$2FFFEF` | 0-3 (the PWAIT pins) |
| `$300000-$39FFFF` | Joypads, sound latch, status, outputs (`ng_io`) | 0 |
| `$3A0000-$3A001F` | System latch | 0 |
| `$3C0000-$3C000F` | LSPC | 0 |
| `$400000-$7FFFFF` | Palette RAM (the current bank), mirrored | 0 |
| `$800000-$BFFFFF` | Memory card (deferred) | 2 |
| `$C00000-$CFFFFF` | System ROM (BIOS), mirrored | 0 |

Unmapped space answers with no wait, reads `$FFFF` and ignores writes.

### The vector latch

At reset the 68000 must find the BIOS's vectors, but at `$000000` sits the cartridge. The
vector latch (system latch bit 1, `REG_SWPBIOS` / `REG_SWPROM`) fixes that: while it is
set, `$000000-$00007F` reads the system ROM. Reset sets it; the BIOS clears it when it
hands over to the game. It lives in `ng_cpu_map` because it changes the decode.

### Wait states and `/DTACK`

One master clock is one 68000 bus state. `ng_cpu_map` asserts `/DTACK` once the region's
wait states have passed and, for the P ROM, the ROM port's acknowledge has arrived.
Interrupt acknowledge cycles get `/VPA`, so the 68000 uses its autovectors.

## 4. I/O, Interrupts and the Watchdog

### `ng_io`

Each register is mirrored through its whole range, as MAME maps it. Registers act only on
their own byte lane.

| Range | Read (high byte, low byte) | Write |
| --- | --- | --- |
| `$300000` | `REG_P1CNT` (player 1), `$FF` | Low byte: `REG_DIPSW`; kicks the watchdog |
| `$320000` | `REG_SOUND` (the Z80's reply), `REG_STATUS_A` | High byte: `REG_SOUND`, a command to the Z80 |
| `$340000` | `REG_P2CNT` (player 2), `$FF` | |
| `$380000` | `REG_STATUS_B` (AES, no memory card, start and select buttons), `$FF` | `REG_POUTPUT`, `REG_CRDBANK` |
| `$3A0000-$3A001F` | | System latch: A4 into bit A3-A1 |

**The system latch** (the board's 74HC259) holds eight bits, each set or cleared by a
write to its own address:

| Bit | Name | Use here |
| --- | --- | --- |
| 0 | `REG_NOSHADOW` / `REG_SHADOW` | Shadow (half-brightness) video |
| 1 | `REG_SWPBIOS` / `REG_SWPROM` | Vector source (in `ng_cpu_map`) |
| 2-4 | Memory card lock, select | Stored (cards deferred) |
| 5 | `REG_BRDFIX` / `REG_CRTFIX` | Stored; an AES always uses the cartridge's S and M ROMs |
| 6 | `REG_SRAMLOCK` / `REG_SRAMUNLOCK` | Stored (MVS backup RAM) |
| 7 | `REG_PALBANK1` / `REG_PALBANK0` | Palette bank |

### `ng_irq`

| Level | Source | Autovector | `REG_IRQACK` bit |
| --- | --- | --- | --- |
| 1 | V-blank | `$64` | D2 |
| 2 | LSPC timer | `$68` | D1 |
| 3 | Pending after reset | `$6C` | D0 |

A flag stays set until software writes `REG_IRQACK` (`$3C000C`) with its bit; the 68000's
acknowledge cycle clears nothing.

### `ng_watchdog`

A write to `REG_DIPSW` kicks it. If no kick comes for eight frames (3,244,032 master
clocks, MAME's value; the wiki marks the real period unverified), it holds the system
reset low for 32 clocks. That resets the 68000, the map, `ng_io` and `ng_irq`; work RAM
keeps its contents.

## 5. The Cartridge and Its Five ROM Ports

Each ROM has its own port on `ng`. A port sends a **request** with an address and waits
for an **acknowledge** with the data. The latency each can tolerate is a contract the
board's memory must meet:

| ROM | Port in | Unit per request | Allowed latency | If late |
| --- | --- | --- | --- | --- |
| P (68000 program) | `ng_cart` | One 16-bit word | Any: `/DTACK` waits, adding 68000 wait states | Slower 68000 |
| M (Z80 program) | `ng_zmc` | One byte | Within 4 clocks costs nothing; each Z80 clock more adds a wait | Slower Z80 |
| S (fix tiles) | `ng_fix` | One tile row, 4 bytes | 1-29 clocks | Group drawn transparent; `o_mon_fix_late` |
| C (sprite tiles) | `ng_sprite` | One sprite row, 8 bytes | 1-12 clocks | Line dropped from there; `o_mon_spr_late` |
| V (ADPCM-A samples) | `ng_adpcma` | One byte | 198 master clocks per read | Late sample; `o_mon_vrom_late` |
| V (ADPCM-B samples) | `ng_adpcmb` | One byte | 382 master clocks | Late sample |

The S and C ports return a whole row whose bytes are not adjacent in the ROM image; the
memory behind the port gathers them (a board can store the ROM in that order when it
loads it).

### The P ROM banks: `ng_cart`

A standard cartridge: a write anywhere in `$2FFFF0-$2FFFFF` loads D2-D0, so the window at
`$200000-$2FFFFF` shows P ROM MiB (bank + 1). The first MiB at `$000000` never moves.
Reset clears the latch.

`Metal Slug 3` and `Garou` cartridges with SNK's SMA chip have a second bank register
(`i_cart_type`; the standard latch still works). Six bits of the word written, scattered
differently in each of the known chips, number one of 49 window bases in steps of 64 KiB
(`Garou`: 55, in steps of 32 KiB). `$2FE446` reads `$9A37`, which the games check. In
`Garou`, `$2FFFCC` and `$2FFFF0` read a 16-bit random number, a shift register from `$2345`
that moves on with each read; MAME does not give `Metal Slug 3` one, so nor does `ng`. The
facts are MAME 0.242's.

| `i_cart_type` | Cartridge | MAME set | Bank register | Bank number, high bit first |
| --- | --- | --- | --- | --- |
| 0 | Standard, also `Metal Slug 3` without the SMA chip | `mslug3h` | | |
| 1 | `Metal Slug 3`, SMA "green" | `mslug3` | `$2FFFE4` | D9, D3, D6, D15, D12, D14 |
| 2 | `Metal Slug 3`, SMA "white" | `mslug3a` | `$2FFFE4` | D11, D12, D6, D1, D3, D15 |
| 3 | `Garou: Mark of the Wolves`, SMA "kf" | `garou` | `$2FFFC0` | D12, D14, D6, D7, D9, D5 |
| 4 | `Metal Slug X` | `mslugx` | | |

The chip also decrypts the P ROM; `ng` does not, so the image must hold it decrypted.

### `Metal Slug X`'s chip: `ng_cart`

The cartridge's banks are standard, but a chip at `$2FFFE0-$2FFFEF` answers questions, and
the game leaves its normal path when an answer bit is wrong. Each register is used through D0:

| Address | Use |
| --- | --- |
| `$2FFFE0` write | The data bit |
| `$2FFFE2` write 1 | Take the data bit |
| `$2FFFE4` write 1 | Go to the next answer bit |
| `$2FFFE6` write 1 | The question is over; the next `$2FFFE4` goes to answer bit 0 |
| `$2FFFE8` read | The answer bit |
| `$2FFFEA` write | Reset |

This was read out of the game's code. It asks one 2,048-bit question at start and checks
1,057 bits of the answer. During play the same routine, copied into about 460 places, sends one bit a
call, and checks the first 1,024 bits of each answer. After that it picks the next of its
eight questions from the raster line, so their order is not fixed.

What the chip computes is not known: the answers are not a linear recurrence of 128 bits or
fewer (Berlekamp-Massey). But to check them the game holds all eight pairs, 256 bytes of
question and 256 of answer each, at `$0DEDD2` in its P ROM. So `ng_cart` does not compute
anything: it knows a question by its last five bits, which differ in all eight, and reads
the answer from that table through the P ROM port. MAME 0.242 reads the same table, but
finds the place from the game's own counter at `$10F00A` in the work RAM, which a cartridge
cannot see. A question that is not one of the eight gets the first one's answer.

## 6. The Z80 Side: `ng_zmc`

### The Z80's memory map

| Range | Contents |
| --- | --- |
| `$0000-$7FFF` | M ROM, fixed |
| `$8000-$BFFF` | Window 3, 16 KiB, bank from port `$0B` (5 bits) |
| `$C000-$DFFF` | Window 2, 8 KiB, bank from port `$0A` (6 bits) |
| `$E000-$EFFF` | Window 1, 4 KiB, bank from port `$09` (7 bits) |
| `$F000-$F7FF` | Window 0, 2 KiB, bank from port `$08` (8 bits) |
| `$F800-$FFFF` | 2 KiB Z80 RAM |

Every window reaches the same 512 KiB of M ROM. Reset maps `$0000-$F7FF` linearly onto it.

### The Z80's I/O ports

| Port | Read | Write |
| --- | --- | --- |
| `$00` | The 68000's command; clears the pending NMI | Clears the command |
| `$04-$07` | YM2610 status 0, port A data, status 1, port B data | YM2610 address A, data A, address B, data B |
| `$x8-$xB` | Selects a window's bank from address bits 15-8 (the `IN A,(C)` trick); reads `$FF` | `$08` enables NMI, `$18` disables it |
| `$0C` | | Reply to the 68000 (read as `REG_SOUND`) |

### Talking to the 68000

The 68000 writes a command to `REG_SOUND`. That latches it for the Z80 and raises the
Z80's **NMI** (if enabled); the Z80's NMI handler reads it at port `$00` and writes its
reply to port `$0C`. A command in the same clock as the Z80's read stays pending, so none
is lost. The Z80's **IRQ** (mode 1, `$38`) comes from the YM2610's timers.

### The M ROM wait

`ng_zmc` holds the Z80's `/WAIT` low from the request until the clock after the
acknowledge. `zil_z80` samples `/WAIT` 6 master clocks after it starts the fetch, so a
memory that answers within 4 clocks costs no time. Verifying this found two faults in
`zil_z80`, both fixed there.

## 7. Video: `ng_lspc`, VRAM and the Raster

### Registers

| Address | Read | Write |
| --- | --- | --- |
| `$3C0000` | VRAM word at the address | `REG_VRAMADDR` |
| `$3C0002` | VRAM word at the address | `REG_VRAMRW`: write, then add the modulo |
| `$3C0004` | `REG_VRAMMOD` | `REG_VRAMMOD` |
| `$3C0006` | `REG_LSPCMODE`: line counter, mode, auto-animation counter | `REG_LSPCMODE`: animation speed, timer mode, animation off |
| `$3C0008`, `$3C000A` | (as `$3C0000`, `$3C0002`) | `REG_TIMERHIGH`, `REG_TIMERLOW` |
| `$3C000C` | | `REG_IRQACK` |
| `$3C000E` | | `REG_TIMERSTOP` |

### VRAM

| Range | Size | Contents |
| --- | --- | --- |
| `$0000-$6FFF` | Slow VRAM | Sprite control block 1 (SCB1): each sprite's tile list |
| `$7000-$74FF` | Slow VRAM | Fix map |
| `$8000-$81FF` | Fast VRAM, 4 KiB | SCB2: shrink |
| `$8200-$83FF` | | SCB3: Y position, sticky bit, size |
| `$8400-$85FF` | | SCB4: X position |

The CPU reaches VRAM one word at a time through the address register; each data write
adds the modulo, so software can walk columns or rows. Both VRAMs are true dual-port
memories, so drawing never delays the 68000.

### The raster

384 pixels a line on the pixel enable. The line counter runs `$F8-$1FF` (264 lines) or, in
312-line mode, `$C8-$1FF`; the visible 224 lines are `$110-$1EF`. V-blank (level 1) starts
at the first pixel of line `$1F0`.

### The timer

A 32-bit counter on the pixel clock. A reload copies in the timer value, and the event
(level 2, if enabled) comes value + 1 pixels later. `REG_LSPCMODE` chooses when it reloads:
at each event, on a `REG_TIMERLOW` write, and/or once a frame, after pixel 286 of the first
vertical-blank line (`$1F0`). The position is MAME 0.242's, 1,146 master clocks into the line;
the NeoGeo Development Wiki says the start of that line's horizontal blank, which would be
about 60 pixels later. Games use the timer for raster effects, interrupting at a chosen pixel.

### Auto-animation

A 3-bit counter advances every (speed + 1) frames, at line `$100`. Sprites can take the low
2 or 3 bits of their tile number from it, so tiles animate without the CPU. D3 of
`REG_LSPCMODE` makes sprites ignore the counter but does not stop it. Both facts are from
MAME 0.242 and NeoGeo_MiSTer's LSPC, which was made from the chip's die. Until 2026-12-21
`ng` stopped the counter with D3, and stepped it 8 lines early, at the frame start
(`BUG-093`).

## 8. The Fix Layer: `ng_fix`

The fix layer is a 40 x 32 grid of 8 x 8 tiles on top of everything, for scores and text.

- **The map** is at VRAM `$7000-$74FF`, by columns: entry (column c, row r) at
  `$7000` + 32c + r, with a 4-bit palette (first 16 palettes only) and a 12-bit tile. The
  visible 224 lines show map rows 2-29.
- **A tile** is 32 bytes, two pixels a byte (low nibble left), arranged in column pairs
  at offsets `$10`, `$18`, `$00`, `$08`. Colour 0 is transparent.
- **Fetching:** each tile is fetched in the 8 pixels before it shows: the map entry from
  the slow VRAM port (in one clock of 32), then the tile row from the S ROM port. The
  sprite engine has the slow VRAM port the rest of the time.

### S ROM banks: `ng_fix_bank`

`Metal Slug 3` and `Garou` have a 512 KiB S ROM in four banks of 4,096 tiles, chosen for each map row by a
list in VRAM (`i_fix_banked`; off, the bank is 0). Entry k is the words at `$7500` + 2k and
`$7580` + 2k. `$0200` and `$FFxx` set bank number D1-D0, and the entry covers two map rows;
any other entry covers one and changes nothing. Entry 0 starts at map row 2, the first
visible one. The S ROM bank is the number with both bits inverted. `ng_fix_bank` keeps its own
copy of the list, taken from the 68000's VRAM writes, and walks it at the start of each line,
so it needs no VRAM access slot. This is MAME's bank type 1; type 2 (`The King of Fighters
2000`, by tile) is not built.

## 9. Sprites: `ng_sprite`

The Neo Geo draws everything except text as sprites, and makes big objects and scrolling
backgrounds by **chaining** sprites side by side.

| Limit | Value |
| --- | --- |
| Sprites | 381 per frame, 96 per line |
| Sprite shape | 1 tile (16 pixels) wide, up to 32 tiles (512 pixels) tall |
| Tiles | 16 x 16, 4 bits per pixel, 20-bit tile number |
| Shrink | Down only: horizontal 16 levels, vertical 256 levels |

`ng_sprite` follows MAME's sprite code (`neosprite_base_device`) and draws what it draws.

### Line lists

During line L, the engine scans SCB3 of sprites 0-380 and builds the list for line L + 2:

- A **sticky** sprite takes its Y and size from the previous non-sticky sprite (that is
  chaining: a column of sprites moves as one).
- Size 0 is never listed; size 32 or more is on every line.
- The list stops at 96.

The even- and odd-line lists are kept inside `ng_sprite` (the real LSPC writes them back
to VRAM).

### Drawing

During line L, line L + 1 is drawn into one of two **line buffers** while line L shows from
the other. For each listed sprite the engine fetches its attributes, reads its row from the
C ROM, and draws two pixels a clock. It draws all 96 slots of every line (empty ones as
sprite 0), as the hardware does. Later slots draw on top. Each buffer pixel is 12 bits
{palette, colour}, colour 0 meaning empty, and is cleared as it is shown.

A drawn slot takes 12 clocks of attribute fetch, overlapped with its C ROM read and
drawing, so 96 slots take about 1,200 of a line's 1,536 clocks.

### Shrinking

- **Vertical:** a lookup ROM on the real board (LO) says which source line to show at each
  shrink level. `ng_sprite` has no copy of it: it computes the formula from ngdevkit's
  `zoom-rom.py`, and matches all 131,072 bytes the script writes.
- **Horizontal:** MAME's 16 masks; level h keeps h + 1 of the 16 pixels.

## 10. Palette and Output: `ng_palette` and `ng_vout`

**The palette** holds two banks of 256 palettes of 16 colours (8 KiB per bank), selected by
system latch bit 7 for the CPU and the video alike. A colour is 16 bits: 5 bits each of
red, green and blue plus a shared low bit and a "dark" bit.

**`ng_vout`** composes each visible pixel, highest first:

```
fix (opaque) > sprite (opaque) > backdrop (palette entry $FFF)
```

It looks the pixel up in the palette, turns each channel into 8 bits, and halves it with
`REG_SHADOW`. It also drives the syncs and the active-picture signal (320 x 224, pixels
30-349 of lines `$110-$1EF`). The real board's resistor network gives slightly different
levels, so the colours are an approximation.

## 11. Sound: `ng_ym2610`

The YM2610 has four kinds of sound source. `ng_ym2610` holds the register files (port A and
B), the status ports and the timers, and contains one module per source.

### Timers

| Timer | Count | Period |
| --- | --- | --- |
| A | 10 bits | 144 YM2610 clocks per count (18 us at 8 MHz) |
| B | 8 bits | 16 timer A counts per count |

Register `$27` loads, enables and resets them. `/IRQ` is low while either flag is set; it
is the Z80's interrupt.

### SSG: `ng_ssg`

The YM2149-style part: three square-wave channels, a 17-bit noise LFSR, and a 32-step
envelope with all 16 shapes, on a 2 MHz SSG clock (YM clock / 4). Levels follow a 1.5 dB
per step table.

### ADPCM-A: `ng_adpcma`

Six channels of 4-bit ADPCM from the V ROM at 18.5 kHz (one sample per 432 YM clocks): key
on and off, a total level and per-channel levels, left/right enables, start and end
addresses in 256-byte units, and end flags in status 1. The volume curve is ymfm's: 0.75 dB
steps (on average) made of a factor of 15/16 to 8/16 and a shift, so full level is 15/16, not 1.

### ADPCM-B: `ng_adpcmb`

One channel of delta-T ADPCM from its own ROM port, at a rate set by Delta-N, with repeat,
level, pan and an end flag.

### FM: `ng_fm`

Four channels of four operators each:

- eight algorithms (how the operators modulate each other), with feedback on operator 1;
- the envelope generator (attack, decay, sustain, release) with SSG-EG modes;
- the LFO (vibrato and tremolo);
- multi-frequency mode on channel 3, and CSM.

It computes **one operator at a time**, 154 master clocks per sample. The log-sine and
exponent tables are generated from their formulas, not copied from the chip. `make
fm_ref_check` compares it sample by sample with ymfm (used only as an outside test
reference).

## 12. The Mix: `ng_snd_mix`

The board mixes the chip's outputs to signed 16-bit stereo at 55.5 kHz (`o_snd_l`,
`o_snd_r`, `o_snd_tick`):

1. FM + ADPCM-A / 2 + ADPCM-B / 2, clamped to 16 bits, as ymfm does.
2. Plus the SSG, averaged over each FM sample, at MAME's weight (0.84 against FM's 0.98).
3. Clamped again.

FM and the SSG are taken 3 samples late and ADPCM-B 1 sample late, because `ng_adpcma` finishes
a sample 3 output samples after ymfm does, and `ng_adpcmb` 2. The four then line up as in ymfm,
54 us after the chip's registers were written.

The levels come from ymfm and MAME, not from a board measurement.

## 13. Known Limits

- **AES only:** MVS registers, the SM1 and SFIX board ROMs, backup RAM, DIP switches and
  memory cards are not built.
- **Compatibility** (Gate 9): the games tried are in
  [NG_GATES.md](NG_GATES.md#gate-9-compatibility).
- **The LSPC's own access slots** are not modelled; sprite list changes show 1-2 lines
  earlier than in MAME.
- **Colours** approximate the board's resistor network.
- **Cartridge hardware:** the standard P ROM latch, the SMA and S ROM banks of `Metal Slug 3`
  and `Garou` (MAME's `garou`; the earlier `garouh` numbers its banks differently), and
  `Metal Slug X`'s chip. Other SMA games, S ROM banks by tile, and the encrypted ROMs of any
  game are not supported.
