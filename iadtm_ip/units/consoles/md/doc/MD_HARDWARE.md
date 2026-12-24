# Mega Drive / Genesis — Hardware Description

How the `md` RTL works: what each block is, how it is clocked, how the blocks talk to
each other, and why they are built the way they are. The original console comes in
only where it explains a design choice. The core is complete through Gate 9; a board
image is still to come (see [MD_GATES.md](MD_GATES.md)).

For status and commands see the [README](../README.md).

## Contents

1. [The Big Picture](#1-the-big-picture)
2. [One Master Clock and Its Enables: `md_clkgen`](#2-one-master-clock-and-its-enables-md_clkgen)
3. [The 68000 and Its Bus: `md_cpu_map`](#3-the-68000-and-its-bus-md_cpu_map)
4. [Controllers: `md_io`](#4-controllers-md_io)
5. [Interrupts: `md_irq`](#5-interrupts-md_irq)
6. [The Z80 Side: `md_zbus`](#6-the-z80-side-md_zbus)
7. [The VDP: `md_vdp`](#7-the-vdp-md_vdp)
8. [Sound: `md_ym2612`, `md_psg`, `md_snd_mix`](#8-sound-md_ym2612-md_psg-md_snd_mix)
9. [The Cartridge: `md_cart`](#9-the-cartridge-md_cart)
10. [Top-Level Ports](#10-top-level-ports)
11. [Known Limits](#11-known-limits)

---

## 1. The Big Picture

The Mega Drive has two CPUs and one big custom chip:

- A **68000** at 7.67 MHz runs the game, with 64 KB of work RAM and the cartridge.
- A **Z80** at 3.58 MHz, with its own 8 KB RAM, usually runs the sound driver. It reaches
  the **YM2612** FM chip directly, and the 68000's address space through a banked window.
- The **VDP** (Sega 315-5313) draws two scrolling tile planes, a window and 80 sprites
  from its own 64 KB VRAM. The SN76489 sound chip (the Master System's) is inside it.

The RTL reuses existing cores: [`mot_68000`](../../../cpu/mot_68000/README.md),
[`zil_z80`](../../../cpu/zil_z80/README.md), and the Neo Geo's YM2610 FM engine (`ng_fm`)
as the base of the YM2612. The VDP and the PSG are new.

```
md                                  (53.693175 MHz master clock)
├── md_clkgen                       clock enables
├── mot_68000                       68000 at MCLK/7
├── md_cpu_map                      68000 decode, /DTACK, /VPA
├── 64 KiB work RAM
├── md_io                           version, controller ports, pads, TH interrupt
├── md_irq                          interrupt flags and the /IPL encoder
├── zil_z80                         Z80 at MCLK/15
├── md_zbus                         Z80 decode and RAM, bank register, 68000 window
├── md_vdp                          VDP: ports, memories, timing, planes, sprites
├── md_ym2612                       YM2612: register port, busy bit, timers
│   └── md_fm                       six FM channels, DAC, output stage
├── md_psg                          the PSG inside the VDP
└── md_snd_mix                      YM2612 and PSG to one stereo output
```

The cartridge and the `/TIME` region are ports of `md`, and `md_cart` plugs into both. The core has no BIOS and no TMSS,
like an early model 1, so the 68000 boots straight from the cartridge.

## 2. One Master Clock and Its Enables: `md_clkgen`

The real console derives everything from a 53.693175 MHz crystal (15 times the NTSC
colour carrier). The RTL uses that one clock for everything and slows each part with a
clock enable, so the parts keep the real ratios:

| Enable | Rate | Pattern |
| --- | --- | --- |
| `o_ce_68k` | Two per 7 master clocks | 3 and 4 clocks apart: the uneven halves of the real 68000 clock |
| `o_ce_z80` | MCLK/15 (3.58 MHz) | One per Z80 T-state |
| `o_ce_psg` | MCLK/15 | |
| `o_ce_fm` | MCLK/7 (7.67 MHz) | |
| Pixel | MCLK/10 in H32; MCLK/8 in H40, with 30 pixels at /10 during horizontal sync | So both modes have 3,420-clock lines |

**Why the 68000 takes two enables.** `mot_68000`'s clock input is one *bus state*, half a
CPU clock, so a 68000 at MCLK/7 needs an enable twice every 7 master clocks. Every
register in the core loads only when the enable is high, so its register-to-register
paths can take a 3-cycle multicycle constraint. They need it: the core manages about
37 MHz single-cycle on the XC7Z020, and meets 53.69 MHz with the constraint (28.96 ns of
slack).

## 3. The 68000 and Its Bus: `md_cpu_map`

### Memory map

| Address | Device |
| --- | --- |
| `$000000-$3FFFFF` | Cartridge: ROM, with battery RAM usually at `$200000` ([section 9](#9-the-cartridge-md_cart)) |
| `$400000-$7FFFFF` | Expansion (Sega CD): nothing, reads `$FFFF` |
| `$A00000-$A0FFFF` | Z80 space (RAM, YM2612, bank register, VDP) |
| `$A10000-$A1001F` | I/O: version, controller data and control, serial registers |
| `$A11000` | Memory mode (no effect on a cartridge console) |
| `$A11100` | Z80 BUSREQ (write), bus granted (read, bit 8) |
| `$A11200` | Z80 RESET |
| `$A130F1` | Battery RAM map and write protect, in `md_cart` |
| `$C00000-$C0001F` | VDP: data `$C00000/2`, control `$C00004/6`, HV counter `$C00008`, PSG `$C00011` |
| `$E00000-$FFFFFF` | 64 KiB work RAM, mirrored |

Unmapped space reads `$FFFF` and ignores writes.

TAS's write never reaches work RAM, on the console and here: the instruction sets its flags
from the byte and leaves it unchanged. MAME does the same, and some games rely on it. MAME
ignores TAS's write everywhere; here the other regions still take it.

### The expansion port

An adapter in the cartridge slot (the [32X](../../s32x/README.md)) can take two more ranges:
`$800000-$9FFFFF` while `i_exp_mem_en` is high and `$A15100-$A153FF` while `i_exp_reg_en` is.
With both tied low, as in the Mega Drive's own build, they stay unmapped.

- A read is `o_exp_rd` high with `o_exp_adr` until `i_exp_ready`, for the 68000, the Z80's
  window and the VDP's DMA alike.
- A write is one `o_exp_wr` pulse when `i_exp_ready` is high, with `o_dev_be` and `o_dev_dat`.
  The cycle waits for it, so the ready input means "the write can be taken now".

The adapter sits between `md` and the cartridge, so it answers the vector area and `$A130EC`
itself, on the cartridge and `/TIME` ports.

### The handshake

The 68000 starts a cycle by asserting `/AS` and the data strobes `/UDS` and `/LDS`, and
waits for `/DTACK`. `md_cpu_map` decodes the address, asserts the selected device's
strobe, and drives `/DTACK` when the device's ready input says its data is there. A
cycle with no wait states takes four 68000 clocks (eight bus states, with `/AS` low for
five of them); each wait state adds one clock. Only the VDP
inserts waits (a full write FIFO, or a data read before its prefetch is ready), and the
cartridge if `i_cart_ready` is low, or an adapter if `i_exp_ready` is.

**Interrupt acknowledge** cycles (function code 7) are answered with `/VPA`, so the
68000 uses its autovectors.

### Three bus masters

The Z80's window into 68000 space (section 6) makes `md_zbus` a second 68000-bus master.
While it holds the bus, `md` routes `md_zbus`'s address and strobes into `md_cpu_map`
instead of the 68000's, and the bus monitor outputs follow whichever master has it.

The VDP is the third, for DMA ([section 7](#dma)). It goes first when both want the bus,
and a Z80 window access waits until the transfer ends. DMA reads are not 68000 cycles:
`md_cpu_map` answers them from the cartridge, the expansion port or work RAM, with `/AS` high.

## 4. Controllers: `md_io`

| Address | Register |
| --- | --- |
| `$A10001` | Version: `$A0` (export, NTSC, no expansion unit, no TMSS); `VERSION` sets it |
| `$A10003/5/7` | Data, ports 1-3 |
| `$A10009/B/D` | Control, ports 1-3: which data bits are outputs; bit 7 enables the TH interrupt |
| `$A1000F-$A1001F` | Serial registers: storage only |

### The 3-button pad

The pad has a select line, **TH**, driven by the console. The data register reads:

| TH | Bits 5-0 |
| --- | --- |
| 1 | C, B, Right, Left, Down, Up |
| 0 | Start, A, 0, 0, Down, Up |

### The 6-button pad

A 6-button pad counts TH falls: phase 0 out of reset or after a timeout, then 1-4 after
each fall, and a fall in phase 4 goes back to phase 1. It answers as a 3-button pad except:

| Phase | TH = 1 | TH = 0 |
| --- | --- | --- |
| 3 | C, B, Mode, X, Y, Z | Start, A, 0, 0, 0, 0 (the sign that a 6-button pad is there) |
| 4 | | Start, A, 1, 1, 1, 1 |

TH steady for 1.5 ms (`PAD_TIMEOUT`) returns it to phase 0. A port with no controller
reads its pins high.

### The TH interrupt

A port whose TH is an input, with control bit 7 set, raises the external interrupt
(level 2) when TH falls. It is how a light gun reports, and it also strobes the VDP's HV
counter latch.

## 5. Interrupts: `md_irq`

The 68000 has three interrupt pins, `/IPL2-0`, that encode a level 1-7. `md_irq` holds a
flag and an enable for each source and drives the highest pending level:

| Level | Source | Enable |
| --- | --- | --- |
| 6 | VDP V-interrupt (line 224) | VDP register 1 bit 5 |
| 4 | VDP H-interrupt (the line counter) | VDP register 0 bit 4 |
| 2 | External (TH) | VDP register 11 bit 3 |

A flag set while its source is disabled stays set and interrupts once enabled. The
acknowledge cycle clears only its own level.

## 6. The Z80 Side: `md_zbus`

### The Z80's map

| Address | Device |
| --- | --- |
| `$0000-$1FFF` | 8 KiB RAM, mirrored at `$2000-$3FFF` |
| `$4000-$4003` | YM2612 |
| `$6000` | Bank register |
| `$7F00-$7F1F` | VDP (PSG at `$7F11`) |
| `$8000-$FFFF` | 32 KiB window into 68000 space |

The Z80 takes the VDP's V-interrupt on `/INT` (interrupt mode 1, `$0038`). `/INT` is low
for one line (228 Z80 clocks) and level-sensitive, so a handler that re-enables
interrupts within the line takes it again, as on the console.

### The bank register and the window

Each write to `$6000` shifts bit 0 into a 9-bit register, which supplies 68000 address
bits 23-15 for the window. Nine writes set a bank.

For a window access `md_zbus` **becomes a 68000 bus master**:

1. It raises `/BR` (bus request) and holds the Z80 on `/WAIT`.
2. It waits for `/BG` (bus grant) with the 68000 off the bus and `/AS` high.
3. It asserts `/BGACK`, runs one byte cycle (function code 5, `/UDS` for an even address,
   `/LDS` for an odd one), and waits for `/DTACK`.
4. It releases the bus and the Z80.

Each access holds the 68000 off its bus for 34-64 master clocks (50 on average), and the
Z80 on `/WAIT` for 30-60, depending on where the request lands in the 68000's cycle. (47 on
average until `mot_68000` rev 1.39, which takes its bus back 1.5 clocks after `/BGACK` is
released, as the 68000 manual has it, and not at once.) MAME charges the 68000 nothing for
these accesses, so `make timing_check` shows `md` behind it while the Z80 reads the ROM.

### BUSREQ and RESET from the 68000

The 68000 can stop the Z80 to reach its RAM or the YM2612:

- Writing 1 to `$A11100` requests the Z80's bus (`/BUSRQ`). The Z80 finishes its current
  bus cycle and gives `/BUSAK`; `$A11100` bit 8 then reads 0 (granted). The Z80 also counts
  as granted while held in reset.
- Writing 0 to `$A11200` holds the Z80 in reset.

The Mega Drive was the first system here to drive the Z80's `/BUSRQ`. It found a fault in
`zil_z80` (a request in the middle of a bus cycle cut the cycle short and repeated its
strobes); the core now grants only at the end of a bus cycle.

Z80 RAM is dual-port, so the 68000 can reach it without holding BUSREQ. (On the console
that corrupts one side's access; games take the bus first.)

## 7. The VDP: `md_vdp`

The VDP is one module: the renderer shares its registers and VRAM's second port.

### Memories

| Memory | Size | Implementation |
| --- | --- | --- |
| VRAM | 64 KiB | Block RAM; port A for the CPU side, port B for the renderer |
| CRAM | 64 colours of 9 bits | Registers |
| VSRAM | 40 entries of 11 bits | Registers |
| Registers | 24 | |

### The ports

| Address | Use |
| --- | --- |
| `$C00000/2` | Data |
| `$C00004/6` | Control: commands (write), status (read) |
| `$C00008` | HV counter |
| `$C00011` | PSG (to `md_psg`) |

**Commands** are two words written to the control port: a code (VRAM, CRAM or VSRAM; read
or write) and a 16-bit address, following Genesis Plus GX's model. A word with bits 15-14
= `10` is a register write instead. A register write also loads the low code bits and
address; the pending-second-word flag clears on a status read or a data access.

**The write FIFO** holds 4 entries. The 68000 waits only when it is full. Entries leave
through the **access slots** (below), so how fast it drains depends on where the beam is.

**Reads** go through a prefetch: a data read waits for the FIFO to drain and the prefetch
to load.

**Status** (control port read): FIFO empty and full, V-interrupt pending, sprite overflow
and collision, odd frame, V-blank, H-blank, DMA busy. A status read shows the sprite flags
as they were at its strobe, then clears them.

### Raster timing

| | H32 | H40 |
| --- | --- | --- |
| Pixels per line | 256 | 320 |
| Pixel clock | MCLK/10 | MCLK/8 (30 pixels at /10 in sync) |
| Master clocks per line | 3,420 | 3,420 |
| Lines per frame | 262 | 262 |
| Visible lines | 224 (V28) | 224 |

Every frame is 896,040 master clocks. The H counter jumps as on the real chip (`$127` to
`$1D2` in H32, `$16C` to `$1C9` in H40), and the V counter from `$0EA` to `$1E5`. The HV
counter at `$C00008` reads them, or a latched copy when the TH interrupt strobes it.

**Interrupts:** the V-interrupt at line 224; the H-interrupt counter (register 10)
decrements on lines 0-224 and reloads on the others, interrupting when it passes zero.

### Access slots

The VDP's VRAM port is shared between rendering and the CPU. The CPU and DMA get
**access slots**, one per two pixels, only in certain places:

| | Active line | Blanked line |
| --- | --- | --- |
| H32 | 16 slots | 166 slots |
| H40 | 18 slots | 204 slots |

A VRAM word takes two slots (the port is byte-wide) and a CRAM or VSRAM word one. The
counts are Genesis Plus GX's, and so are the active slots' master-clock positions (one, in
horizontal sync, is 6 clocks later). On a blanked line one slot every 64 pixels goes to
refreshing the VRAM, and all the others are free.

### DMA

A command with CD5 set, while register 1 bit 4 is set, starts a DMA. Registers 19-20 hold
the length and 21-23 the source and the kind:

| Kind | Register 23 | Moves | Slots per unit |
| --- | --- | --- | --- |
| 68000 bus | bit 7 = 0 | Words from the cartridge or work RAM to VRAM, CRAM or VSRAM | VRAM 2, CRAM and VSRAM 1 |
| Fill | `10` | One byte (VRAM) or word (CRAM, VSRAM), over and over | 1 |
| Copy | `11` | VRAM bytes to VRAM | 2 |

**A 68000-bus transfer** stops the 68000:

1. The VDP raises `/BR` and holds the command's write cycle until the 68000 answers with
   `/BG`. So the 68000 runs nothing between the command and the transfer. Software relies
   on that: the next write may be a register the transfer must not see yet.
2. The VDP takes the bus, and reads a word whenever the write FIFO has room. The FIFO
   drains at the slots, so the slots set the pace.
3. After the last word goes into the FIFO the VDP gives the bus back, with up to 4 words
   still to write.

| Words per line | H32 active | H40 active | H32 blanked | H40 blanked |
| --- | --- | --- | --- | --- |
| To VRAM | 8 | 9 | 83 | 102 |
| To CRAM or VSRAM | 16 | 18 | 161 | 198 |

That is why games save their DMA for the vertical blank. CRAM and VSRAM transfers lose one
more slot after each refresh slot.

**Why DMA reads are not 68000 cycles.** The fastest transfer needs a word every 16 master
clocks, and a 68000 cycle takes 28. So the VDP leaves `/AS` high and gives `md_cpu_map` its
address and a read level; each read takes 8 clocks, or until the cartridge is ready, and
10 from one to the next.

**A fill** starts at the first data write after its command, which is written as usual.
Then the high byte of that word goes to VRAM at each address with bit 0 inverted (the
byte-wide port's order). A CRAM or VSRAM fill writes the word the FIFO's next entry
happens to hold, which is the one from four writes earlier. The 68000 keeps running
during fills and copies, and polls the status's DMA bit. Its own data writes go first.

### Drawing a line

A tile engine on VRAM port B draws line y **during the line before**, from the V step
(about 760 master clocks before the line's first pixel), using register and VSRAM values
taken at that step. That is when Genesis Plus GX draws a line, so a raster change made in
the H-interrupt shows from the next line. The colours, the backdrop register and the
display bit are the exception: they act at once (see
[Composing a pixel](#composing-a-pixel)). Each line, the engine does three jobs:

1. **Line y's sprites** into a sprite line buffer.
2. **Line y's planes,** column by column, into two line buffers (A, holding plane A or
   the window, and B).
3. **Line y + 1's sprite list.**

The worst line (40 sprite cells, a window, an 80-entry list) needs about 2,100 of the
3,420 clocks.

### Planes and the window

- **Planes A and B:** 32, 64 or 128 cells wide and tall. For each 16-pixel column, plane
  B's two tiles, then plane A's (skipping window pixels).
- **Horizontal scroll:** full screen, per 8-line cell, or per line (from a table in VRAM).
- **Vertical scroll:** full screen, or per 16-pixel column (from VSRAM).
- **The window** replaces plane A on any side of a split, and reproduces the hardware's
  window bug (plane A's partial column after a left window takes the next column's
  name entry).
- Prohibited settings follow Genesis Plus GX's tables.

### Sprites

The sprite table is a **linked list** starting at entry 0: each entry gives Y, size (1-4
cells each way), a link to the next entry, a name (tile, palette, priority, flips) and X.

| Limit | H32 | H40 |
| --- | --- | --- |
| Entries walked per frame | 64 | 80 |
| Sprites per line | 16 | 20 (a further one sets the overflow flag) |
| Sprite pixels per line | 256 (32 cells) | 320 (40 cells): the sprite that reaches it is cut |

- Y, size and link come from a **SAT cache** inside the VDP, written only by VRAM writes
  into the table as it stands at the time; name and X come from VRAM.
- Sprites draw in list order; the first opaque pixel at an x keeps it, and a later one
  there sets the **collision** flag.
- **Masking:** a sprite at X = 0, after a sprite at another X on the line or after a line
  that reached the pixel limit, hides the rest of the line's sprites.

### Composing a pixel

Each pixel is composed as it is shown, and looked up in CRAM then (so a CRAM write shows
from the next pixel). Priority, highest first:

```
sprite high > A high > B high > sprite low > A low > B low > backdrop
```

**Shadow/highlight** (register 12 bit 3): the planes are shadowed (half brightness) unless
A or B has priority there; sprite colour 63 shadows what is under it and colour 62
highlights it; colour 14 of palettes 0-2 stays normal. The three levels of a 3-bit channel
c are c (shadow), 2c (normal) and c + 7 (highlight), so RGB comes out as 4 bits per
channel.

The left column blank (register 0 bit 5) and a disabled display (register 1 bit 6) show the
backdrop (register 7). The display bit and the backdrop are read at each pixel, like CRAM,
so a game can turn the display on in the horizontal blank just before the first line it
wants.

`o_bd` is high with a pixel whose colour is the backdrop's, at any of the three levels. A
shadow or highlight sprite over the backdrop leaves it high. The 32X's picture shows there.

## 8. Sound: `md_ym2612`, `md_psg`, `md_snd_mix`

Two chips make the sound. The YM2612 gives six FM channels in stereo, one of which can
play samples instead; the PSG adds three square waves and noise, in mono.

### The YM2612's port, busy bit and timers: `md_ym2612`

The chip has two register sets, part I (channels 1-3 and everything global) and part II
(channels 4-6), but **one address register**. Whichever address port was written last
chooses the part, and either data port then reaches a channel register. The global
registers, below `$30`, take data through port 1 only.

A data write sets status bit 7, **busy**, for 192 FM clocks. The core accepts writes at any
time, so busy only keeps software to the console's pace.

| Timer | Period per count | Range |
| --- | --- | --- |
| A | 1,008 master clocks (one sample) | 10 bits |
| B | 16,128 master clocks | 8 bits |

Each timer sets a status flag when it overflows; the flags and busy read at all four
addresses.

### FM, DAC and output stage: `md_fm`

One engine computes all six channels in turn, one operator every 9 master clocks: 236 of
the 1,008 clocks in a sample. Its envelopes, phases, LFO, SSG-EG and operators are
`ng_fm`'s, and its sine and exponent tables are the same file. The differences are the
channel map (six channels; channel 3 has the multi-frequency and CSM modes) and the output:

1. Each operator is cut to 9 bits before it is added, and the sum is limited to 9 bits.
   This coarse DAC is much of the model 1's character.
2. With `$2B` bit 7 set, channel 6 plays the DAC value (`$2A`, and a ninth bit in `$2C`).
   Its operators run on underneath.
3. The DAC steps at zero: +4 from zero up, -3 below, on every channel and side, even a
   silent one. Quiet sounds come out louder than they should, as on the console, and
   silence sits at +504.
4. The six channels are averaged. The console sends them to the pin in turn, and its
   filter averages them.

### The PSG: `md_psg`

An SN76489 as Sega built it into the VDP, writable by both CPUs at `$C00011`. A step is 240
master clocks. Three details differ from the discrete chip: a tone period of 0 counts as 1,
the noise register is 16 bits long with taps at bits 0 and 3, and it starts from `$8000`.

### The mix: `md_snd_mix`

Every 1,008 master clocks (53.3 kHz) it adds the YM2612's sample and the **average** of the
PSG over those clocks, and limits the sum to 16 bits. An average, not a snapshot, because
PSG tones reach 112 kHz and would alias. Its sample counter runs on while the Z80's reset
line stops the YM2612, so the PSG is not interrupted.

A PSG channel at full volume swings 2,800, about a quarter of an FM channel: the balance
Genesis Plus GX tuned to a model 1.

## 9. The Cartridge: `md_cart`

`md`'s cartridge port is the cartridge slot: whatever answers there is the cartridge.
`md_cart` is one with ROM and battery RAM. The ROM itself is a memory outside it (a model in
the benches, DDR on the ZedBoard), and the RAM is 64 KiB of block RAM inside it.

```
md ── cartridge port ──┐            ┌── ROM port ── ROM memory (bench, DDR)
                       ├─ md_cart ──┤
md ── /TIME writes ────┘            └── battery port ── save file (SD card)
                           64 KiB RAM
```

### Finding the RAM: the header

Nothing on the bus says where a cartridge's RAM is, but the ROM's header does. So before the
68000 runs, `md_cart` reads six words of it, then raises `o_ready`; the board holds `md` in
reset until then.

| Address | Holds |
| --- | --- |
| `$1B0` | `RA` if there is battery memory |
| `$1B2` | Which bytes it has: `$F8` odd, `$F0` even, `$E0` both |
| `$1B3` | `$20` for RAM, `$40` for a serial EEPROM |
| `$1B4`, `$1B8` | First and last address |

Many cartridges use an 8-bit RAM chip on the odd bytes. A byte the RAM lacks reads `$FF`.

**Serial EEPROM.** One wiring is built, the one in *NBA Jam Tournament Edition* (32X), whose
header gives `$40` and the two bytes of one word (`$200000`-`$200001`). The game's own 68000
code (`$1192`-`$13F4` in its ROM) shows the wiring. SCL is D0 written to the even byte, and SDA
is D0 written to the odd byte. The odd byte reads back as the SDA line. The part on the other
end speaks I2C as a 24Cxx does: a device byte `1010 bbbR` (`bbb`, address bits 10-8), a
one-byte address, pages of 4 bytes, and ACK polling after each write. `md_cart` keeps its
2 KiB in the battery RAM in byte order, so its save file is the EEPROM. The part is never
busy, and a write's ACK comes at once. Headers that give `$40` with one address (the Sega
wiring, both lines in one byte) still get no EEPROM: no game in hand shows which bits they use.

### RAM over ROM: `$A130F1`

Cartridges up to 2 MiB put the RAM at `$200000`, after the ROM. In a larger one the two
overlap, and the cartridge has a register to choose:

| Bit | 1 means |
| --- | --- |
| 0 | The RAM is mapped, hiding the ROM under it |
| 1 | The RAM can't be written |

At reset the RAM is mapped only if it starts past the end of the ROM, so a cartridge without
the register works too. The register is decoded for every cartridge, whether the real one
had it or not.

### Saves: the battery port

The RAM's second port belongs to the board. It loads the save before it releases `md`, and
reads the RAM back when `o_bat_dirty` says the game has written it. The RAM survives a
reset. A save is the 64 KiB as they lie, word address A15-A1, even byte first.

### Timing

The RAM answers in one clock and never waits. ROM reads go straight through: `md_cart` adds
only logic, and passes on the memory's ready signal, which stretches the 68000's cycle.

## 10. Top-Level Ports

| Port | Meaning |
| --- | --- |
| `i_clk`, `i_rst_n` | Master clock; reset (work RAM keeps its contents) |
| `o_ce_68k`, `o_ce_fm`, `o_ce_z80`, `o_ce_psg` | The clock enables, for the board |
| `o_cart_rd`, `o_cart_wr`, `o_cart_adr`, `i_cart_dat`, `i_cart_ready` | Cartridge: word address, data by the end of the cycle's S6 state (8 master clocks for a DMA read), or wait |
| `o_dev_*`, `i_time_dat` | The `/TIME` region (`$A13000`), for cartridge hardware |
| `i_exp_mem_en`, `i_exp_reg_en`, `o_exp_*`, `i_exp_dat`, `i_exp_ready` | [Expansion port](#the-expansion-port); tie the enables low without an adapter |
| `o_pix_ce`, `o_hsync_n`, `o_vsync_n`, `o_de`, `o_h40`, `o_r`, `o_g`, `o_b`, `o_bd` | Video: pixel enable, syncs, picture area, line mode, 4-bit RGB, backdrop showing |
| `o_snd_tick`, `o_snd_l`, `o_snd_r` | Sound: a signed 16-bit stereo sample every 1,008 master clocks, with a DC offset |
| `o_psg_wr`, `o_psg_dat` | PSG writes, for benches |
| `i_pad1_type`, `i_pad1`, `i_pad2_type`, `i_pad2`, `i_th` | Pads: none, 3- or 6-button; buttons (high = pressed); a device on TH |
| `o_mon_*` | 68000 bus monitor, for benches |

| Parameter | Default |
| --- | --- |
| `MASTER_HZ` | 53,693,175 |
| `VERSION` | `$A0` |
| `PAD_TIMEOUT` | 80,540 master clocks (1.5 ms) |

## 11. Known Limits

- **Not built yet:** the board image (Gate 10).
- **The 68000 runs a few percent slow in code full of jumps.** `mot_68000` reads up to two
  words further ahead than the real chip and throws them away at a jump, and is 1-2 clocks
  over in `RTS` and jumps through a register (its Gate 14). `make timing_check` measures
  2-4% on short loops.
- **Cartridge sizes** that are not a power of two must be padded by the loader. No ROM bank
  switching, so nothing over 4 MiB.
- **VDP fetch timing** is not the console's: registers and VSRAM are taken once per line
  at the V step, so mid-line VSRAM writes don't reach later columns. (The backdrop and the
  display bit are live.) Access slot positions
  come from Genesis Plus GX, not from a console.
- **DMA:** a register write does not stop a running fill or copy, and a copy with CD4
  clear ends without copying (the console locks up).
- **Interlace mode 2's** double-height tiles and 10-bit sprite Y are not built; each field
  stays 262 lines.
- **Simplifications that hide game bugs:** the Z80 window reaches everything (on the
  console some targets lock up); Z80 RAM is dual-port; unmapped reads return `$FFFF`.
- **Sound** is checked against ymfm, not a console. MAME mixes the PSG about 4 dB louder
  against the YM2612 than this core does. The DC offset and the model 1's
  low-pass filter are left to the board's audio output. A write during busy always works,
  and the YM2612's test registers do nothing.
- **Pads** answer TH at once (a real pad takes about a microsecond).
- **Deferred:** PAL and V30, TMSS, Mode 4, the SSF2 mapper, EEPROMs other than NBA Jam TE's, Sega CD.
