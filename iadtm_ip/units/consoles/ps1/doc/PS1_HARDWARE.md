# PlayStation — Hardware Description

How the `ps1` RTL works: what each block is, how it is connected, and the exact rules each
one follows. The original console comes in only where it explains a design choice. The
rules come from psx-spx and, where psx-spx is silent, DuckStation's source (read for its
behaviour only); each section says which.

For status and commands see the [README](../README.md); for the gates and the checks that
prove each rule see [PS1_GATES.md](PS1_GATES.md).

## Contents

1. [The Big Picture](#1-the-big-picture)
2. [Clocks](#2-clocks)
3. [The System Bus and Memory Map](#3-the-system-bus-and-memory-map)
4. [The CPU: `ps1_cpu`](#4-the-cpu-ps1_cpu)
5. [Exceptions and Interrupts](#5-exceptions-and-interrupts)
6. [Peripheral Registers](#6-peripheral-registers)
7. [Root Counters: `ps1_timers`](#7-root-counters-ps1_timers)
8. [The GTE: `ps1_cpu_coprocessor_2`](#8-the-gte-ps1_cpu_coprocessor_2)
9. [The GPU: `ps1_gpu`](#9-the-gpu-ps1_gpu)
10. [The SPU: `ps1_spu`](#10-the-spu-ps1_spu)
11. [DMA: `ps1_dma`](#11-dma-ps1_dma)
12. [Memories in External DDR: `ps1_ddr`](#12-memories-in-external-ddr-ps1_ddr)
13. [The MDEC: `ps1_mdec`](#13-the-mdec-ps1_mdec)
14. [Not Built Yet](#14-not-built-yet)

---

## 1. The Big Picture

The PlayStation is built around a MIPS R3000A CPU at 33.8688 MHz with two coprocessors on
the same die (COP0 for exceptions and memory control, COP2 the **GTE** for 3D geometry),
2 MB of main RAM, a 512 KB BIOS ROM and a 1 KB scratchpad. Around it sit the **GPU** (a 2D
rasteriser with 1 MB of its own VRAM), the **SPU** (24 ADPCM voices with 512 KB of sound
RAM and reverb), a seven-channel **DMA** controller, three root counters, an interrupt
controller, the controller and memory-card ports, and the CD-ROM drive.

The RTL has one module per chip, all on one shared bus in `ps1.sv`:

```
ps1
├── ps1_cpu                    mips32_1 (iadtm_ip/units/cpu/mips32_1), R3000A mode; scratchpad; I-cache
│   └── ps1_cpu_coprocessor_2  the GTE
├── ps1_ram                    2 MB main RAM          (or outside, EXT_MEM)
├── ps1_bios                   512 KB BIOS ROM        (or outside, EXT_MEM)
├── ps1_irq                    I_STAT, I_MASK
├── ps1_timers                 root counters 0-2
├── ps1_dma                    DMA channels 0-6
├── ps1_gpu                    GP0/GP1, drawing, video timing
│   ├── ps1_vram               1 MB VRAM
│   └── ps1_gpu_scanout        640 x 480 VGA output
├── ps1_spu                    24 voices, reverb, capture
│   └── ps1_spu_ram            512 KB sound RAM       (or outside, EXT_MEM)
├── ps1_cdrom                  CD-ROM drive; its disc image comes from outside
└── ps1_io                     controller ports (SIO1 a stub)
```

`ps1_ddr` sits outside `ps1` on a board that keeps the memories in DDR (section 12).

## 2. Clocks

The real console derives the CPU clock (33.8688 MHz), the GPU's dot clock and the SPU's
44.1 kHz from one master clock through separate dividers. The RTL runs every block on one
clock, `i_clk`, and derives the rest by counting:

- **The GPU's video timing** adds a fixed step to a remainder each cycle to make GPU ticks
  at the right average rate (section 9).
- **The SPU** makes one stereo sample every 768 clocks: 44.1 kHz at 33.8688 MHz.
- **The VGA scan-out** is the one exception: it runs on its own pixel clock, `i_vclk`
  (25 or 25.175 MHz), reading VRAM through a second port.

On the ZedBoard the whole console runs at 33.854 MHz.

## 3. The System Bus and Memory Map

`ps1_cpu` is the bus master, except while `ps1_dma` owns the bus: then the DMA's main RAM
accesses take the CPU's place, and the CPU's access waits, unseen by the slaves. Each slave
drives its read data and acknowledge only while selected. Every access is acknowledged; a
slave can hold the acknowledge low to add wait states.

| Physical address | Slave |
| --- | --- |
| `0x0000_0000-0x007F_FFFF` | `ps1_ram`: 2 MB, mirrored four times |
| `0x1F80_0000-0x1F80_03FF` | Scratchpad, 1 KB: inside `ps1_cpu`, never on the bus |
| `0x1F80_1040-0x1F80_105F` | `ps1_io`: controller and serial ports |
| `0x1F80_1070-0x1F80_1077` | `ps1_irq`: I_STAT, I_MASK |
| `0x1F80_1080-0x1F80_10FF` | `ps1_dma` |
| `0x1F80_1100-0x1F80_112F` | `ps1_timers` |
| `0x1F80_1800-0x1F80_1803` | `ps1_cdrom` |
| `0x1F80_1810`, `0x1F80_1814` | `ps1_gpu`: GP0 / GPUREAD, GP1 / GPUSTAT |
| `0x1F80_1820`, `0x1F80_1824` | `ps1_mdec`: MDEC0 (command and data), MDEC1 (control and status) |
| `0x1F80_1C00-0x1F80_1FFF` | `ps1_spu` |
| `0x1FC0_0000-0x1FC7_FFFF` | `ps1_bios`: 512 KB |
| `0xFFFE_0130` | Cache-control register (kseg2, inside the CPU) |
| anything else | Open-bus responder: acknowledged a cycle later, reads `0xFFFFFFFF`, writes dropped |

The CPU's virtual addresses reach these through the MIPS segments: kuseg and kseg0
(cached for instructions) and kseg1 (uncached) all map the same 512 MB of physical space,
with no TLB. The CPU resets at virtual `0xBFC00000`, physical `0x1FC00000`: the BIOS.

`ps1_ram` is word-addressed storage with byte-lane writes and a one-cycle acknowledge.
`ps1_bios` is a read-only image loaded by `$readmemh` from `BIOS_FILE`. The open-bus
responder exists because the BIOS writes its POST codes to an address nothing decodes;
without it the CPU would wait forever.

| Parameter | Meaning |
| --- | --- |
| `BIOS_FILE` | BIOS image for `$readmemh` |
| `EXT_MEM` | Main RAM, BIOS and sound RAM outside the core (section 12) |
| `EXT_VRAM` | VRAM outside the core (section 12) |
| `VRAM_ROWS` | VRAM rows (512, or fewer for a small board) |

## 4. The CPU: `ps1_cpu`

`ps1_cpu` is the repository's [`mips32_1`](../../../cpu/mips32_1/README.md) in its R3000A
mode (`R3000A = 1`, FEAT-051; see the core's
[R3000A map](../../../cpu/mips32_1/doc/MIPS32_1_4KEC_R3000A_MAP.md)), with what the CW33300
has around its R3000A: the 4 KB instruction cache (`ICACHE_KB`: a board may make it, and the data
cache below, up to 32 KB; an isolated invalidate then clears every line with the same low eight index bits,
so the BIOS's 4 KB flush still empties it), the cache-control register at
`0xFFFE0130` and the 1 KB scratchpad at physical `0x1F800000`. A bridge turns the core's
two AHB-Lite masters (fetch and data) into one-word accesses with byte enables on the PS1
bus, the data side first. Until December 8, 2026 `ps1_cpu` wrapped the vendored aoR3000
core instead, with seven PS1 options; the R3000A mode covers what those options did.

The bridge runs one bus access at a time, in order, and since December 19, 2026 (ZedBoard
rev 1.24) keeps the core waiting less:

- **Stores are posted.** The core goes on as soon as the bus engine takes a store; the next
  access waits until it is done, so a read after a store sees it.
- **Reads start in their address phase**, and the scratchpad and the cache-control register
  answer a cycle sooner.
- **Line fills read ahead.** When a cacheable fetch is answered and the bus is free, the
  rest of the cache line is read into a buffer of one doubleword. Since December 20, 2026
  (ZedBoard rev 1.26) one access brings two words where the memory gives both
  (`i_bus_pair`, main RAM and BIOS in `ps1_ddr`), so a line takes two bus accesses, not four;
  other memories still give one. A store or another fetch drops the buffer; loads leave it. In
  simulation straight-line code that misses the instruction cache went from 4.06 to 3.31
  clocks an instruction, and with loads and stores mixed in from 5.01 to 3.85. The core
  itself takes at best two clocks a word.

Clocks in simulation on the DDR memory model, a loop of 32 of each (the loop's own
instructions add about 0.3 to each figure), before and after these changes:

| Operation | Before | After |
|---|---|---|
| Store to main RAM | 6.7 | 4.2 |
| Load from main RAM, `ps1_ddr` cache hit | 6.6 | 5.5 |
| Scratchpad load / store | 6.5 / 6.5 | 4.5 / 3.5 |
| An instruction that misses the instruction cache | 5.8 | 4.1 |

### Data cache

The PS1 has no data cache. `ps1_cpu` has one (`DCACHE = 1`, since ZedBoard rev 1.25),
because main RAM in the board's DDR answers more slowly than the PS1's and a profile of
`Silent Hill`'s first street had more than half of the CPU's time in loads. It holds 1024
words of main RAM, one word a line, tagged with physical address bits 20:12, so every
segment and mirror finds the same word:

- **Loads.** A word held is returned in the first cycle of the data phase, and the bus
  access already started is cancelled. Any other RAM load fills its line.
- **Stores** go to RAM as before (write through). A store updates the word if it is held; a
  whole word takes the line over either way.
- **The DMA.** Each DMA write to RAM clears the line at its index (`i_snoop_*`). `dcache`
  reads, stores to and reads back words the DMA writes; it and `dma` fail with that input
  tied off.
- **After reset** the tags are cleared, 1024 cycles in which loads go to the bus.

The scratchpad now answers in one data-phase cycle without the bus engine, and is one block
RAM instead of four; the cache takes the blocks that freed. Clocks on the DDR memory model,
measured as in the table above (rev 1.24, rev 1.25): a RAM load held by the cache 5.3, 3.3; a
scratchpad load 4.3, 3.3; a RAM load from a new line 19.6, 19.8. Three clocks is the least a
load takes in `mips32_1`.

What the R3000A mode changes in `mips32_1`, and why the PS1 needs it:

| Behavior | `mips32_1` default build | R3000A mode |
|---|---|---|
| The instruction after a load, MFC0, MFC2 or CFC2 reads the old value | interlocks: reads the loaded value | load delay slot; a load to the same register in the slot cancels the first, and LWL/LWR there merge with the value still in flight (`load_delay`, the random programs) |
| No TLB | MIPS32 MMU | kuseg, kseg0 and kseg1 map to the low 512 MB, kseg2 is untranslated, user mode cannot reach `0x80000000` and up (`memory_map`) |
| COP0 | MIPS32 (4KEc) | the R3000's: SR, Cause, EPC, BadVAddr, PRId 2, `RFE`, cache isolation (`SR.IsC`) |
| Instruction set | MIPS32 | MIPS I; the MIPS32 additions are reserved instructions, COP1 and COP3 raise Coprocessor Unusable |
| An SWL or SWR that covers three bytes | two AHB-Lite beats | one bus store: `WRITE_STROBES = 1` gives the data master byte strobes, which the bridge uses as byte enables |
| An uncached fetch | refills the four-word line | reads only the word fetched, as the R3000A does (the BIOS runs uncached; `timers` sizes its spin loops for this) |

The core has no data cache in either build; `ps1_cpu` adds one for main RAM
(see [Data cache](#data-cache)). A later MULT, DIV, MTHI or MTLO wins over an
operation still running, as in DuckStation (MIPS I leaves it undefined): the core holds a
divide in execute until it ends, so later writes land after it (`hilo_overlap`).

Known differences that remain: the scratchpad also answers through kseg1, which on the
PS1 goes to the bus (the core hands over physical addresses, so the bridge cannot tell
kseg1 from kseg0).

### Instruction cache

The PS1's only cache holds instructions fetched through kuseg and kseg0 while bit 11 of
the cache-control register is set (it is clear at reset); code changed in memory keeps
running from the cache until its lines are invalidated. `ps1_cpu` builds it with the
PS1's shape: 256 lines of four words, tagged with physical address bits 31:12. The core
asks its line port for a whole line when a cacheable fetch misses the core's own one-line
buffer; a hit answers the next cycle, and a miss makes the core read the line over its
fetch master, which fills the cache line.

The BIOS flushes the cache by setting `SR.IsC` and the register's tag-test bit (2) and
storing to every line's address: each such store invalidates its line and changes no
memory. The core reports such a store (`o_isc_store`) instead of putting it on the bus, and
`ps1_cpu` clears the line it selects, including one being filled. A write to the register
takes effect while the store is still in execute, even with `SR.IsC` set (`icache`).

Differences that remain: a miss fills the whole line, where the PS1 fills from the word
missed to the end of the line (the reference model fills only the words fetched), so the
model can predict a stale hit on a word the RTL has refreshed; with `SR.IsC` set and tag
test clear, a store writes the cache's data on the PS1 (DuckStation) and nothing in
`ps1_cpu`; loads with `SR.IsC` set read memory; the register's scratchpad-enable bits are
ignored; and the core's line buffer holds one line outside the cache (a store into it, or
an isolated store, clears it).

## 5. Exceptions and Interrupts

COP0 has the R3000A's exception registers (SR, CAUSE, EPC, BadVAddr), PRId 2, and the MFC0
delay slot. Hardware interrupts trap through the general exception vector and return with
`RFE`. `SYSCALL` (which the BIOS uses for its A, B and C function tables), `BREAK`,
reserved instruction, coprocessor unusable, overflow and address errors all trap, in and
out of delay slots, in user mode, and with `SR.BEV` clear.

**An interrupt at a GTE command.** On a PS1 the command still runs when an interrupt is
taken at it, with EPC pointing at the command. The BIOS knows: its handler reads the
instruction at EPC and returns past it when its top byte is `4Ah` or `4Bh`. A CPU that
kills the command, as ours did until 2026-12-18, loses it, and the program goes on with
the last command's results. In `Silent Hill` one polygon's first word then held the wrong
command, the GPU took the rest of the packet for commands of its own (fills over the
textures), and in the end waited for words that never came. Our CPU now takes the
interrupt at the instruction after the command: the command runs once and the BIOS finds
nothing to skip. `sw/cpu/gte_irq.S` and the random GTE programs test it with the BIOS's
kind of handler.

**The interrupt controller** (`ps1_irq`, `I_STAT` and `I_MASK` at `0x1F801070`) latches each
source's rising edge in `I_STAT`, clears a bit on a written 0, and drives the CPU's
interrupt line with `I_STAT` AND `I_MASK`. It commits an access on its first cycle.

| `I_STAT` bit | Source |
| --- | --- |
| 0 | VBLANK (GPU) |
| 1 | GPU (GP0 1Fh) |
| 2 | CD-ROM |
| 3 | DMA |
| 4-6 | Root counters 0-2 |
| 7 | Controller and memory card |
| 9 | SPU |
| 10 | Lightpen (no source, tied low) |

The R3000A mode's COP0 (`coprocessor_0_r3000a.sv`) follows DuckStation:

| Behavior | R3000A mode |
|---|---|
| PRId | `0x00000002` (`R3000A_PRID`, set by `ps1_cpu`) |
| MFC0 | has a delay slot, like a load |
| MTC0 to SR | through the mask `0xF27FFF3F` |
| MTC0 to Cause | only IP0/IP1 |
| BadVAddr on AdEL/AdES | loaded with the data address or PC |
| Cause.IP0/IP1 at exception entry | kept |
| Cause.BD and EPC in a delay slot | after any branch or jump, taken or not |
| Vector | `0xBFC00180` with `SR.BEV` set, else `0x80000080` |

Known differences that remain: only BadVAddr, SR, Cause, EPC and PRId (r8, r12-r15)
exist, and the R3000A debug registers (r3, r5-r7, r9, r11) read 0; the REGIMM encodings
other than BLTZ, BGEZ, BLTZAL and BGEZAL, and MULT/DIV-class encodings with nonzero unused
fields, are reserved instructions, where the R3000A ignores those bits; the core takes an
interrupt only on an instruction in execute that is no load, store or divide, so it can
come a few instructions late (the trace replays the RTL's points and reports the lag); after
an MTC0 to SR or an `RFE`, the next instruction still sees the old user mode and
coprocessor-usable bits; an isolated store's alignment check is skipped; and nothing
raises bus errors (IBE, DBE), since `ps1.sv`'s open-bus responder acknowledges every
access.

## 6. Peripheral Registers

Every peripheral acknowledges each access a cycle later (the same registered
acknowledgement as `ps1_ram`), and outputs not yet modeled hold inactive levels:
interrupts, DMA requests, video and audio low; the controller ports' command, clock
and attention lines and SIO1's transmit line high (idle); the SD card deselected with
its clock low.

**The controller ports** (`ps1_io`, `JOY_*` at `0x1F801040`-`0x1F80104F`) are the PS1's SIO0.
A byte written to `JOY_DATA` goes out LSB first at `JOY_BAUD` x factor clocks a bit (0088h =
250 kHz). Command data changes at the falling clock edge, and the answer is taken at the rising
one. Received bytes go to an 8-byte FIFO. `JOY_CTRL` selects port 1 or 2 (attention low), and
enables the interrupts: transmit, receive after 1-8 bytes, and `/ACK`. Not modeled: character
lengths other than 8, parity and an inverted clock. SIO1 (`0x1F801050`-`0x1F80105F`) is still a
stub that reads 0 and drops writes.

`ps1_digital_pad` is the other end: a digital pad (ID 5A41h) for a port, with its buttons given
as a vector. It answers `01 42 00 00 00` with `FF 41 5A` and the two button bytes (0 = pressed),
and pulls `/ACK` low 7 us after every byte but the last, for 3 us. It ignores any other first byte
(81h addresses the memory card).

`ps1_memory_card` is a card on the same port, whose data and `/ACK` lines are the AND of the
pad's and the card's: 128 KB in block RAM, 1024 sectors of 128 bytes, answering as psx-spx
describes an original Sony card. It takes the read (52h), write (57h) and ID (53h) commands,
pulls `/ACK` low 14 us after each byte but the last, and makes a read wait 0.9 ms more before
its data (`READ_DELAY`; 0 for a quick card). The flag byte's bit 3 is set from power-up or insertion until a
write succeeds, which is how games notice another card. A written sector waits in a buffer and
goes to the memory only if its sum and number are right: a bad sum ends in 4Eh, a sector above
3FFh in FFh, and a write cut short changes nothing. VERIFY: what a Sony card keeps of a bad
write, and flag bit 2 (a write error), always 0 here. A second port lets a board load and save
the contents: `o_wr` is high while a sector is copied into the memory, `o_wr_sector` names it, and
a console reset does not cut the copy short. The memory starts as zeros, an unformatted card. The
XC7K325T image keeps it on the SD card
([how](../../../../../iadtm_fpga/xilinx/qmtech_xc7k325t/ps1/README.md#the-memory-card)).

`ps1_cpu` issues word-aligned addresses with byte enables, so `ps1_spu`, `ps1_cdrom`
and `ps1_io` take the word address, the byte enables and the whole data bus and pick
their registers by lane:

- **SPU** (`0x1F801C00`-`0x1F801FFF`): the voices of Gate 6 (see
  [SPU voices](#spu-voices)). Lanes 0-1 are the halfword at +0 and lanes 2-3 the one
  at +2, so a word access reaches two registers, as on the PS1. SPUSTAT (`0x1F801DAE`)
  is read only and reads SPUCNT's bits 5-0 (psx-spx: the current mode, applied "a bit
  delayed"; here at once) and the capture half in bit 11.
- **CD-ROM** (`0x1F801800`-`0x1F801803`): see [The CD-ROM drive](#the-cd-rom-drive). A
  read is of the register of its lowest lane, and a wider one repeats that register: a
  halfword from `.1802` takes two data bytes. In a write each enabled lane is an access
  to that offset's register, all with the bank from before the access.

### The CD-ROM drive

`ps1_cdrom` is the drive and its controller, after psx-spx's "CDROM Drive".

**The disc** is an image behind a small port: `o_img_req` asks for the 512-byte header
(`o_img_hdr`) or the 2352 raw bytes of sector `o_img_lba`, and they come back one byte at a
time with `i_img_valid`. LBA 0 is 00:02:00. What holds the image is the board's business: an
SD card reader on the ZedBoard, `ps1_cd_disc_model` in simulation.
`sw/tools/ps1_cd_image.py` builds an image from a CUE sheet and its BIN files:

| Byte | Contents (little-endian) |
| --- | --- |
| 0 | `IADTMPS1` |
| 10, 12 | Last track number; lead-out LBA |
| 16 | 5: the blocks of 512 bytes a sector takes |
| 20 | `SCEA`, `SCEE` or `SCEI`, what GetID answers; zeros for an unlicensed disc |
| 32 + 4 (t - 1) | Track t: start LBA (bits 0-18), pregap frames (19-30), data track (31) |
| 512 + 2560 s | Sector s: 2352 raw bytes, then zeros |

`i_img_present` falling means the door was opened: the header is read again when it returns.

**Commands.**

| Code | Commands |
| --- | --- |
| 01h-09h | GetStat, SetLoc, Play, Forward, Backward, ReadN, MotorOn, Stop, Pause |
| 0Ah-0Fh | Init, Mute, Demute, SetFilter, SetMode, GetParam |
| 10h-16h | GetLocL, GetLocP, SetSession, GetTN, GetTD, SeekL, SeekP |
| 19h | Test 04h, 05h, 20h and 22h-25h: the licence counters, date, region and chips |
| 1Ah, 1Bh, 1Ch, 1Eh | GetID, ReadS, Reset, ReadTOC |

Anything else answers INT5 with 40h. A command runs `ACK_CLKS` (50,401) after its write, and
not while an interrupt is unacknowledged. One interrupt stands at a time, and the next comes
at least `INT_GAP_CLKS` (2000) after the acknowledge, in this order: door opened, command,
second response, sector, audio report, end of the disc.

**Reading.** A sector arrives every 451,584 clocks, or half that at double speed. Four
sector slots (588 words each) hold the one the CPU is reading, the one of the last INT1, the
newest one still waiting for its INT1 and the one arriving. A CPU that falls behind loses
the older waiting sector, never part of one. Data leaves by register `.1802` or by DMA
channel 3: 2048 bytes a sector, or 2340 with mode bit 5.

**Audio.** Play puts out one stereo sample every 768 clocks, the SPU's own frame, so none is
repeated or lost. It passes the four volume registers on its way to the SPU's CD input. The
tick runs all the time and Play does not restart it, which keeps its phase to the SPU fixed.

**XA-ADPCM.** With mode bit 6, a real-time audio sector (mode 2, submode bits 2 and 6) of a
data track goes to the decoder instead of the CPU; with bit 3 too, only one of Setfilter's
file and channel does. The sector stays in its slot as the next to play. Each 44.1 kHz tick
plays one output, and the decoder then works out the next. At 37,800 Hz it takes in six
samples every seventh output and runs them through psx-spx's seven zigzag tables. At 18,900 Hz
it takes in a sample when a phase, stepping by 3, passes 7. Each sample is two reads of the
sector buffer, a block header and a data word, and a 4- or 8-bit ADPCM step. Then 29 taps
a channel, from rings of the last 32 samples, make the output. The decoder covers mono and
stereo, both rates and both sample sizes. Between sectors, or with none, the output stops.
HSTS bit 2 (ADPBUSY) is set while it plays. The volumes, ADPCTL's mute (bit 0) and Mute
apply to it as to CD audio. `sw/tools/ps1_xa_ref.py` is the model: `cdrom_smoke` writes
every output to a log, and the model must give the same ones
([Gate 8](PS1_GATES.md#gate-8)).

**Differences from the real drive.**

- XA-ADPCM rounds as psx-spx writes it, `(old * f0 + older * f1 + 32) >> 6`, and sums the
  29 products before its `>> 15` (VERIFY; psx-spx divides each product by 8000h, and
  DuckStation shifts each filter product by 6 and adds no 32).
- The 18,900 Hz resampler is not in psx-spx (VERIFY). Its 25 taps a phase are psx-spx's
  37,800 Hz tables read backwards from an offset. Another emulator uses the same values
  (taken from Mednafen), except one tap of phase 5, which is -2 there and -1 here.
- The decoder is cleared (history, rings, phases) by seeks, Init and Reset, and not by Pause
  or Stop (VERIFY; psx-spx is not sure either). The six-step counter starts at 0, not at
  psx-spx's random power-up value. A newer sector replaces one still waiting to play.
  Without the filter every real-time audio sector plays. DuckStation instead keeps to the
  first file and channel it meets and skips channel FFh. Emphasis is ignored.
- XA-ADPCM sectors waiting or playing take sector slots. If no slot is free, the drive waits
  to fetch the next sector, where the real one would overwrite a slot.
- GetQ (1Dh, `FEAT-040`) answers from the image's table of contents, after a seek to the
  lead-in: INT3, then INT2 with the point's subchannel Q (ADR/control, 00, the point,
  00 00 00, 00, the point's minutes, seconds and frames; A0h gives the first track and
  the disc type, A1h the last track, A2h the lead-out) and the low byte of the audio peak.
  The lead-in's own running time (bytes 3-5) is not in the image, so it reads 00 00 00.
  A point not on the disc, or an ADR other than 1, gives INT5 after psx-spx's 6 seconds;
  the drive then also starts playing track 1, which is not modelled. DuckStation has no
  GetQ.
- VideoCD (1Fh) and the sound map are not implemented.
- Seek times are this core's own: 2,000,000 clocks, 64 more a sector of distance, and a
  second more from a stopped motor. psx-spx gives none.
- Unlicensed discs can be read. GetID still answers INT5 for them.
- Forward and Backward step 8 sectors.

## 7. Root Counters: `ps1_timers`

`hdl/ps1_timers.sv` holds the three 16-bit root counters at `0x1F801100 + 0x10*n`:
the count (+0), the mode (+4) and the target (+8), each in the low halfword (the upper
halfword and +0xC read 0). Timer 0 counts the system clock or the GPU's dot clock and
synchronizes to hblank, timer 1 counts the system clock or hblanks and synchronizes to
vblank, and timer 2 counts the system clock or a free-running system clock / 8. They
raise I_STAT bits 4-6. The rules follow psx-spx, and DuckStation (`timers.cpp`, read for
its behavior only) where psx-spx is silent; the module header states them edge by edge:

- A write to the count, or to the mode (which zeroes the count, sets bit 10 and
  re-arms one-shot mode), holds the new value for two cycles (psx-spx).
- Reaching the target with ZRET set: the count reads the target for one cycle, then
  0 for two, so the period is target + 2 (psx-spx's example: 0, 0, 1, 0, 0, 1 for
  target 1; DuckStation does the same). Wrapping past FFFFh shows 0 for one cycle.
- The FFFFh event comes with the step to 0. A target of 0 is reached by a mode write
  and by each wrap; ZRET does not apply to targets 0 and FFFFh (DuckStation).
- Pulse mode drops bit 10 for one cycle per interrupt; toggle mode inverts it, so
  I_STAT, which latches rising edges, sees every second event. One-shot mode allows
  one interrupt per mode write. Reading the mode clears bits 11 and 12.
- Sync modes for timers 0 and 1 as DuckStation has them: 0 pauses while the gate is
  high, 1 zeroes the count as it falls, 2 zeroes it as it rises and counts only while
  it is high, 3 counts only while it is high and clears bit 0 (free run) as it falls.
  Timer 2 stops in modes 0 and 3.
- External clocks count rising edges; holds are counted in system clock cycles for
  every source (DuckStation applies none to the dot clock, hblank or the /8 clock,
  and never shows the target with them).

A byte or halfword write merges into the low halfword; a write that enables only the upper
lanes is dropped. An access commits on its first cycle, so a read returns the state before
that edge; `ps1_irq` commits its accesses the same way. The GPU's video timing drives the
dot clock, hblank and vblank (see [Display control and video
timing](#display-control-and-video-timing)).

## 8. The GTE: `ps1_cpu_coprocessor_2`

The GTE (Geometry Transformation Engine) is COP2: a fixed-point vector unit that rotates,
translates and projects vertices and lights and colours them. The core's CP2 port
(`COP2_ENABLE = 1`) sends the CPU's COP2 transfers to it while `SR.CU2` is set.

### GTE registers

`ps1_cpu_coprocessor_2` holds the GTE's 32 data and 32 control registers with the transfer
rules psx-spx and DuckStation give: VZ0-2, IR0-3, RT33, L33, LB3, H, DQA, ZSF3 and ZSF4
are stored sign-extended from 16 bits (H, though unsigned, reads back sign-extended, as on
the hardware); OTZ and SZ0-3 zero-extended; a write to SXYP pushes the SXY FIFO and a read
returns SXY2; a write to IRGB sets IR1-3 to its 5-bit fields times 0x80, and IRGB and ORGB
read IR1-3 / 0x80 saturated to 0-31; LZCR reads LZCS's count of leading sign bits; ORGB
and LZCR ignore writes; FLAG keeps bits 30:12 and reads bit 31 as the OR of bits 30:23 and
18:13. Reads are combinational, so an MFC2 returns its register in the cycle it asks.
The core's CP2 port sends the CPU's COP2 transfers there while `SR.CU2` is set; MFC2 and
CFC2 have a load delay slot.

GTE registers' reset values are undefined;
here they reset to 0, and LZCR then reads 32, where DuckStation reads 0 until LZCS is
written, so programs write LZCS first.

### GTE commands

`ps1_cpu_coprocessor_2` runs all 22 GTE commands, following psx-spx:

- geometry: RTPS and RTPT (rotation, translation and perspective, with the hardware's
  UNR division over four steps, one multiply each, inside the command's cycles, and
  depth cueing), NCLIP, AVSZ3, AVSZ4, SQR, OP, and MVMVA with every
  matrix (including psx-spx's garbage matrix for mx=3), vector and translation,
  including the bugged far-colour translation (cv=2);
- colour and lighting: NCS, NCT, NCCS, NCCT, NCDS, NCDT, CC, CDP, DCPL, DPCS, DPCT,
  INTPL, GPF and GPL.

A command clears FLAG and keeps the GTE busy for the hardware's cycle count (RTPS 15, RTPT
23, NCDT 44, ...) while it computes. RTPS and RTPT take three steps per vertex: the matrix
rows, the division, then screen X/Y and depth. The other commands run one step per cycle
from a short sequence of psx-spx's shared steps: light matrix times V0-2; colour matrix
times IR plus BK; colour times IR (`<< 4`); the depth cue toward FC in two halves, the
first saturating IR with lm=0; or GPF/GPL. A colour command then pushes MAC >> 4,
saturated to 0-255, with RGBC's CODE byte onto the colour FIFO. NCT, NCCT, NCDT and DPCT
repeat their sequence for three vertices, and DPCT reads the FIFO's RGB0 afresh each time.
The core holds a COP2 instruction in execute while the GTE is busy.

Where psx-spx leaves room, the reference interpreter and the RTL make the same choices,
following DuckStation's `src/core/gte.cpp`:

- every MAC1-3 accumulation step is checked against 44 bits (FLAG 30-25) and wrapped to
  44 bits; MAC0 results against 32 bits; shifts are arithmetic;
- RTPS flags IR3 from MAC3 >> 12 with lm=0 but stores it with lm; SX2, SY2, IR0 and
  OTZ saturate the full product before truncation; RTPT does depth cueing for its last
  vertex only;
- a FIFO colour is MAC >> 4, where psx-spx says MAC / 16: the two differ only for a MAC
  of -15 to -1, which `>> 4` flags as saturated;
- MVMVA with cv=2 checks FC << 12 plus each row's first product against 44 bits and
  sets IR's saturation flag from it (with lm=0), then writes MAC and IR from the other
  two products alone. psx-spx gives that result but says only that some flags behave
  "as if the full operation would have been executed".

These are unconfirmed until a conformance ROM runs (Gate 4's last item).

## 9. The GPU: `ps1_gpu`

The GPU takes commands through two ports: **GP0** (`0x1F801810`) for drawing and VRAM
transfers, and **GP1** (`0x1F801814`) for display control. GPUREAD and GPUSTAT are their
read sides. It draws into a 1 MB VRAM of 1024 x 512 16-bit pixels, and shows a rectangle of
it as the picture.

### Display control and video timing

The GPU's control side follows psx-spx and DuckStation's `gpu.cpp`. The
registers follow psx-spx and DuckStation's `gpu.cpp` (read for its behavior only) for
a v2 GPU:

- GP0 E1h-E6h set the rendering attributes: E1h bits 0-10 reach GPUSTAT 0-10 and bit
  11 GPUSTAT 15 (bits 12-13, the texture flips, are kept for drawing), E6h bits 0-1
  GPUSTAT 11-12. GP0 1Fh raises the GPU interrupt (GPUSTAT 24, I_STAT bit 1).
- GP1 00h resets the registers (GPUSTAT 14802000h, display ranges 200h-C00h and
  10h-100h) but not the video timing, GPUREAD or 09h's VRAM-size bit; 02h
  acknowledges the interrupt; 03h-09h set the display enable, DMA direction, display
  start, horizontal and vertical ranges, display mode and VRAM size; 10h-1Fh latch GPU
  info into GPUREAD by bits 0-3 (2-5: the E2h-E5h values, 7: version 2, 8: 0; other
  indexes keep the latch). Other GP1 commands do nothing (DuckStation found 40h-FFh are
  not mirrors).
- GPUSTAT 26 (ready for a command) and 28 (ready for DMA) follow the command FIFO and the
  executor; 27 is set while VRAM-to-CPU data waits in GPUREAD; 25 is the DMA request by
  direction (1 for FIFO and CPU-to-GP0).
  Bit 13 is the interlace field, or 1 with interlace off (psx-spx's v2 rule; a v0 GPU
  reads 0). Bit 31 is 0 in vblank, the field in 480i, and otherwise the parity of the
  VRAM row on display (display start Y + line - Y1).

The video timing runs on the system clock: each cycle adds 715909 (NTSC) or 709379
(PAL) to a remainder over 451584, giving one or two GPU ticks, which is 53.693175 or
53.203425 MHz over 33.8688 MHz. A scanline is 3413 (NTSC) or 3406 (PAL) ticks and a
frame 263 or 314 lines, one fewer in the odd interlaced field (psx-spx gives 262.5 and
312.5 per field; which field is short follows DuckStation). hblank covers ticks 0-487
and 3288 (NTSC) or 3300 (PAL) on, DuckStation's fixed positions (psx-spx gives none).
vblank starts on reaching GP1(07h)'s Y2 and ends on reaching Y1 (the start wins if they
are equal), so a Y2 past the frame stops vblank interrupts, as psx-spx notes. The dot
clock is the video clock / 10, 8, 5, 4 or 7 for 256, 320, 512, 640 and 368 pixels; a
GP1(08h) write restarts the dot. Three choices are this design's own: the timing runs
from power-up at line 16 (the first displayed line, outside vblank), so no VBLANK
interrupt is latched at reset; GP1(00h) leaves the timing running (DuckStation restarts
the frame); and the dot divider runs freely rather than restarting each line.

The GPU drives VBLANK (I_STAT bit 0 latches vblank's rise) and the timers' hblank, vblank
and dot clock.

### VRAM and transfers

`hdl/ps1_vram.sv` is the 1 MB VRAM, 1024 x 512 16-bit pixels with one write port and one
synchronous read port, in its own module so a board can move it to external memory
(on chip it would add 256 RAMB36 to the 2 MB main RAM's 512, more than the `xcku035`
has, so the unit's default synthesis leaves both outside). GP0 words go through a 16-word FIFO (a word that finds it full
is dropped) to an executor that takes one word, or writes one pixel, per cycle:

- The opcodes 80h-9Fh, A0h-BFh and C0h-DFh are the three transfers below, whatever their
  low five bits.
- **02h fill**: x rounded down and the width up to 16 pixels, the height as given (0 fills
  nothing), the 24-bit colour cut to 15 bits with the mask bit clear; the drawing area
  and mask settings do not apply (DuckStation's rules).
- **A0h CPU-to-VRAM**: x, y, and the size (width 1-1024 and height 1-512, from the
  parameters minus one masked to 10 and 9 bits, plus one), then two pixels a word; with
  an odd pixel count the last word's second pixel is dropped.
- **C0h VRAM-to-CPU**: each GPUREAD read returns the next two pixels in raster order,
  waiting (no acknowledgement) until they are fetched; with an odd count the last
  word's second pixel is the next in raster order. GPUSTAT bit 27 is set until the
  last word is read.
- **80h VRAM-to-VRAM**: source, destination, size; two cycles a pixel, in raster order.

A0h and 80h set bit 15 when E6h bit 0 is set. E6h bit 1 (leave masked pixels alone)
applies to drawing only, not to these transfers.
Rectangles wrap around VRAM. GPUSTAT bit 26 is idle (FIFO empty, nothing running), 28
ready for DMA (not filling, copying or sending, FIFO not full), and 25 by DMA direction
(FIFO: not full; CPU-to-GP0: bit 28; GPUREAD: bit 27). GP1 01h and 00h empty the FIFO
and stop the command. These cycle counts are this design's, not the PS1's: a real
fill, for one, runs at about two pixels per GPU clock. The reference interpreter
models the FIFO, the executor and VRAM at the same cycles, so every GPUSTAT and
GPUREAD value read is checked exactly. Drawing commands (20h-7Fh) are still one-word
no-ops, so their parameter words would be taken as commands.

### Flat rectangles

GP0 60h-7Bh without the texture bit draw a rectangle in one colour: variable size
(width bits 0-9, height bits 16-24 of the third word; 0 draws nothing), 1 x 1, 8 x 8 or
16 x 16. The vertex plus the E5h draw offset is truncated to 11 signed bits, as
DuckStation does, and the rectangle is clipped to the drawing area, E3h to E4h
inclusive. Each pixel is read, then written: not at all if E6h bit 1 is set and the
pixel has bit 15, otherwise the colour (24-bit cut to 15) or, with command bit 1, the
colour blended over the pixel by E1h bits 5-6 (B/2 + F/2, B + F, B - F, B + F/4 on each
5-bit channel, clamped to 0-31), with bit 15 from E6h bit 0. Rectangles are never
dithered. This design takes two cycles a pixel, or one when the pixel already there does
not matter (opaque, with E6h bit 1 clear), which it then does not read.

### Flat triangles

GP0 20h-23h draw a flat triangle and 28h-2Bh a flat quad, split into (v0, v1, v2) and
(v2, v1, v3) as DuckStation splits it (the order only matters for shading). Each vertex is its 11-bit signed x and y plus the E5h offset. A triangle
1024 or more pixels wide or 512 or more high is dropped, as is one of zero area; a
quad's halves are dropped separately. The coverage is DuckStation's: rows from the top
vertex's y up to, but not including, the bottom one's, and on each row the pixels from
ceil(left edge crossing) up to, but not including, ceil(right edge crossing). DuckStation
reaches that through 32.32 fixed-point edge steps with a small bias; since every
crossing is a fraction k/dy with dy at most 511, its rounding (under 2^-20 of a pixel)
never moves a pixel, so the RTL walks each edge exactly, an integer and a remainder over
dy from one small division per edge. Each row's span is clipped to the drawing area
and drawn like a rectangle row: read, then write, with the mask check, semi-transparency
and the mask bit. Flat polygons are not dithered (DuckStation dithers only shaded or
texture-blended ones). Not yet applied: vertices beyond the 11-bit range after the
offset (DuckStation wraps them). Cycle cost, this design's own: a cycle to prepare each
triangle, six to set up its edges (each edge's division takes two cycles, quotient bits
11-6 then 5-0, so no path is too long for 33.87 MHz on an XC7Z020), then per row a
cycle, two per pixel drawn (one if opaque, as for rectangles) and a cycle to step.

### The field on display (480-line interlace)

In 480-line interlace with E1h bit 10 clear, fills, rectangles, polygons and lines leave
out the rows of the field on display; transfers and copies (A0h, C0h, 80h) do not. The
field is the one the scan-out shows or, in vblank, the next one. A hidden row costs a fill
or a rectangle one cycle. `make gpu_wait_smoke` checks it against a reference that draws
every row (`+FIELDS`).

A game that draws one 480-line buffer depends on this and on its speed. `Silent Hill`'s
title asks for a frame every vblank, so successive frames fill in the two fields in turn.
A GPU that needs two vblanks meets the same field each time: the other is never cleared,
and its semi-transparent fog adds up to white. ZedBoard rev 1.21 did this: the title's GPU
work took 20.8 ms of the 16.7 available (the CPU's took 4.0), measured over JTAG.

### Gouraud shading

GP0 30h-33h and 38h-3Bh draw a triangle or quad with a colour at each vertex: the
command word carries vertex 0's, and each later vertex's colour word comes before its
position. Coverage is the flat rule. The colour follows DuckStation's rasterizer:

- The origin vertex is picked by x before the vertices are sorted by y: v1 if
  v1.x <= v0.x and v2.x > v1.x, v2 if v1.x <= v0.x and v2.x <= v1.x or if v2.x < v0.x,
  otherwise v0. The quad's second half keeps DuckStation's (v2, v1, v3) order, which
  decides this choice when two vertices tie.
- With det = (x1-x0)(y2-y1) - (x2-x1)(y1-y0) over the sorted vertices, each 8-bit
  channel's steps are dC/dx = (NX * 4096 / det, truncated toward zero) << 12 and
  dC/dy = (NY * 4096 / det) << 12, mod 2^32, with NX = (C1-C0)(y2-y1) - (C2-C1)(y1-y0)
  and NY = (x1-x0)(C2-C1) - (x2-x1)(C1-C0).
- At pixel (x, y) the channel is the top byte of C_tl * 2^24 + 2^23 + dC/dx (x - x_tl)
  + dC/dy (y - y_tl), mod 2^32. With E1h bit 9 set, the dither offset for (x & 3, y & 3)
  from the 4 x 4 matrix (-4 0 -3 1 / 2 -2 3 -1 / -3 1 -4 0 / 3 -1 2 -2, rows by y) is
  added before the value is shifted down 3 bits and clamped to 0-31; without it the
  value is just shifted.

The RTL divides the six steps on one restoring divider (four bits a cycle: 10 cycles each, 60 per triangle,
this design's figure), sets each span's first colour with a multiply, and adds dC/dx per
pixel.

### Textured rectangles

GP0 64h-7Fh draw a textured rectangle: the command word's colour, the vertex, the UV
word (U in bits 0-7, V in 8-15, the CLUT in 16-31) and, for the variable size, the
size word. The rules are DuckStation's:

- The texture page is E1h's: x base bits 0-3 x 64, y base bit 4 x 256, colour mode
  bits 7-8 (0 4-bit CLUT, 1 8-bit CLUT, 2 and 3 15-bit direct). The CLUT is at x =
  bits 0-5 x 16, y = bits 6-14 of its word.
- At each pixel U = U0 + (x - x0) mod 256, or minus with E1h bit 12; V likewise with
  bit 13. Clipping does not move the texture. The E2h window then gives
  u' = (u & ~(mask x 8)) | ((offset & mask) x 8), and v' likewise.
- 4-bit texels are nibble u & 3 of the word at (page x + u/4, page y + v), 8-bit ones
  byte u & 1 of (page x + u/2, ...), each looked up in the CLUT; 15-bit texels are the
  word at ((page x + u) mod 1024, ...).
- A texel of 0000h is not drawn. Semi-transparency (command bit 1, E1h's mode) applies
  only to texels with bit 15 set. Unless the raw bit (command bit 0) is set, each
  channel is (texel x colour) >> 7, clamped to 31. Bit 15 is the texel's, ORed with
  E6h bit 0. Rectangles are never dithered.
- The CLUT goes through a 256-entry cache, reloaded (16 or 256 entries, a cycle each)
  only when the CLUT word changes or an 8-bit texture finds a 4-bit load, and emptied
  by GP0 01h and GP1 00h/01h; so a CLUT changed in VRAM under the same word is not seen
  until then. DuckStation does this, and psx-spx describes a CLUT cache too. A rectangle's
  own CLUT word decides the reload. Before ZedBoard rev 1.23 the one before it did, so a
  sprite with a new CLUT after two or more with one CLUT took the old colours: the `N` of
  `OPTION` on `Silent Hill`'s title, the first letter after six background tiles, was a
  dark block. `texrect.S` checks it.

Each pixel takes three cycles, or two when its texel is in the word the pixel before it
used (a word holds four 4-bit or two 8-bit texels): fetch the texel word; fetch the destination
(only to blend or for E6h bit 1) while the CLUT
entry is read; write. A program can overrun the 16-word FIFO behind a long command (words
are then dropped), so software should wait for idle after long commands.

### Textured polygons

GP0 24h-27h, 2Ch-2Fh (flat) and 34h-37h, 3Ch-3Fh (shaded) draw a textured triangle or
quad: each corner's vertex is followed by a UV word (U in bits 0-7, V in 8-15), so a
shaded textured quad takes 11 parameter words. Coverage, the quad split and the
shading are as for untextured polygons. The rules are DuckStation's:

- The first UV word's upper half is the CLUT word; the second's is the texture page,
  written into E1h bits 0-8 and 11 (DuckStation's `POLYGON_TEXPAGE_MASK`), so it also
  shows in GPUSTAT. E1h bits 9-10 and the flips (12-13) are left alone. The page is
  taken as its word arrives, and a CLUT reload, if the cache misses, runs before the
  first triangle.
- U and V are interpolated exactly as the colours are: dT/dx and dT/dy from the same
  determinant, and the coordinate at a pixel is the top byte of T_tl * 2^24 + 2^23 +
  dT/dx (x - x_tl) + dT/dy (y - y_tl), mod 2^32. The flips do not apply to polygons;
  the E2h window does.
- Texels are fetched and looked up as for rectangles. Unless raw, each channel is
  ((texel x colour) >> 4, plus the dither offset when E1h bit 9 is set) >> 3,
  clamped to 0-31 (DuckStation's dither table indexed by the modulated value); with
  no dither this is the rectangles' (texel x colour) >> 7. The colour is the
  command's, or on a shaded polygon the interpolated one. Raw polygons are never
  dithered or modulated. A 0000h texel is not drawn, and semi-transparency (its mode
  from the page word) applies only to texels with bit 15.

The RTL divides only what a polygon needs on its restoring divider, 10 cycles each: U and
V (4 divisions), R, G and B (6), or all five (10), so untextured shaded polygons keep
their 60 cycles. Each span's first U and V are set with the colour's multiply and stepped
by dT/dx per pixel; each pixel takes the textured rectangles' two or three cycles.

### Lines

GP0 40h-5Fh draw a line: the command word's colour, vertex 0, and vertex 1 (with its
colour word before it if shaded, 50h-5Fh). A polyline (48h-4Fh, 58h-5Fh) goes on a
vertex at a time, each segment from the last vertex to the new one, until a word with
(word & F000F000h) = 50005000h where a vertex (for a shaded polyline, its colour word)
would start; DuckStation tests it from the third vertex on. The rules are DuckStation's
`DrawLine`:

- Each end is its vertex plus the E5h offset, not truncated. A segment with |dx| >=
  1024 or |dy| >= 512 is not drawn (a polyline goes on to the next one).
- k = max(|dx|, |dy|), and k + 1 pixels are stepped. When x0 >= x1 and k > 0 the ends
  swap, vertical lines included, so they are drawn from the lower vertex up.
- x and y step by ((d << 32) + (k - 1)) / k for d > 0, ((d << 32) - (k - 1)) / k for
  d < 0 (truncated toward zero), from x0 + 1/2 - 1024/2^32 and y0 + 1/2, less
  1024/2^32 when dy < 0. Colours step by (d << 12) / k, truncated, with no such
  adjustment, from c0 + 1/2 (12 fraction bits). A flat line's colour is the command's.
- A pixel is at the integer parts of x and y (11 bits) and is drawn when inside the
  drawing area, with the rectangles' mask and semi-transparency rules. Lines are
  dithered whenever E1h bit 9 is set, flat or shaded (DuckStation sets the line
  command's dither flag from the draw mode alone; flat polygons are never dithered).

The RTL sets each segment up in a cycle, divides x and y (and R, G, B if shaded) on a
44-bit restoring divider (46 cycles each, this design's figure), then steps one pixel a
cycle and draws each pixel inside the area as a 1 x 1 rectangle (two more cycles). While a
polyline waits for its next vertex the GPU is not busy, so GPUSTAT's ready bits let the
CPU send it.

### VGA scan-out

`hdl/ps1_gpu_scanout.sv` shows the display area on a VGA monitor rather than making the
PS1's NTSC or PAL signal: 640 x 480 at 60 Hz (800 x 525 clocks, both syncs active low)
on its own clock, `ps1_gpu`'s `i_vclk` (25 MHz or 25.175 MHz). It reads VRAM through a
second port of `ps1_vram`, on that clock.

- The width comes from GP1(08h): 256, 320, 368, 512 or 640. Widths up to 368 are shown
  at two VGA pixels a VRAM pixel, the others at one. The picture is centred and cut to
  640. 240-line modes repeat each line; 480-line interlace shows 480 rows one to one when
  the game draws both fields (E1h bit 10 set). With it clear, each frame shows one field,
  row 2k on lines 2k and 2k + 1 or row 2k + 1 on lines 2k + 1 and 2k + 2, as drawing may be
  under way in the other.
- Only the lines between GP1(07h)'s Y1 and Y2 show (up to 240), centred, with black above
  and below. `Silent Hill` uses 224 lines and keeps its two frame buffers one below the
  other, so without this the last 16 rows on the screen were the other buffer's first.
- Pixel (display x + column, display y + row) from GP1(05h), wrapping at 1024 x 512. Each
  5-bit channel goes out as 8 bits (c << 3 | c >> 2).
- 24-bit colour mode (GP1(08h) bit 4), which films use: pixel n of a line is the bytes
  R, G, B at byte 3n from the display start, so it spans two halfwords. In the modes up
  to 368 wide a VRAM pixel lasts two VGA clocks, one VRAM read for each halfword, and
  the picture comes out one VGA pixel later than a 15-bit one. The 512 and 640 wide modes
  have one clock a pixel, too few for the 1.5 reads a 24-bit pixel needs: they still show
  15-bit pixels. `make scanout_smoke` checks both depths against a VRAM model.
- With `LBUF = 1` (set by `ps1_gpu`'s `EXT_VRAM`) the scan-out reads `ps1_vram_ddr`'s line
  buffer instead, which gives two halfwords a read (x on `i_vdat`, x + 1 on `i_vdat2`):
  every width then shows 24-bit colour, one read a pixel, at the 15-bit picture's place.
  In the first clock of each VGA line `o_lreq_*` gives the row the line after next shows,
  its first halfword and its halfwords (0 when that line has no picture), so the line
  buffer can read it ahead (section 12).
- Black outside the picture, in blanking, and while GP1(03h) has the display off.
- The display registers cross from the GPU clock through two flip-flops. The scan-out
  takes a new set once a frame, just before line 0 is read ahead: about 1.3 ms after its
  last visible line.
- **Late swaps.** `Silent Hill`'s title screen and demos usually set a new display start
  about 0.3 ms after the vblank, but now and then (3 of 132 and 2 of 339 swaps measured on
  the ZedBoard) 1.7-2 ms after it, and begin to clear the old buffer about 1 ms later.
  Waiting for the next frame would show that clearing. So a new start is also taken at any
  line before the picture's first, and inside the picture when only the row changes, by a
  multiple of 4 rows (the line buffer has four slots, by the row's low two bits); it then
  shows 3 or 4 lines later. Any other change waits for the next frame.
- **Frame lock.** A game swaps its two frame buffers in the PS1's vblank and at once draws
  into the one that was showing, so the monitor has to be in its vblank then too. A PS1
  NTSC frame (59.79 Hz) is 525.9 VGA lines long. The scan-out makes each frame 525 or 526
  lines (524 at times in 480-line interlace; 522 or 528 while the two are far apart) so
  that the PS1's vblank starts at VGA line 480 or 481. From any start the lock takes at most
  about 3 seconds. In PAL modes (50 Hz) frames are always 525 lines, and a swap can tear.

`ps1_gpu`'s `VRAM_ROWS` parameter (default 512) gives `ps1_vram` fewer rows for a board
that cannot hold 1 MB on chip; rows then wrap. The ZedBoard PS1 build ([record](../../../../../iadtm_fpga/xilinx/qmtech_xc7k325t/ps1/doc/PS1_ZEDBOARD.md))
used 256 rows up to rev 1.16. (A GPU-only ZedBoard demo that played a command ROM with no CPU was
removed on 2026-12-16; it is in git history up to CHANGELOG 4.48.)

With `EXT_VRAM = 1` (`FEAT-091`, [plan](PS1_VRAM_512_PLAN.md)) VRAM is outside the GPU.
Port A comes out as `o_vram_we`, `o_vram_waddr`, `o_vram_wdat`, `o_vram_re`,
`o_vram_raddr` and `i_vram_rdat`, and the scan-out's port as `o_scan_vaddr` and
`i_scan_vdat`, on `i_vclk`. `i_vram_wait` holds the drawing engine:
- a request is taken in a cycle when the wait is low;
- a taken read's data come in the first later cycle when the wait is low, and stay until
  the next taken read's data replace them;
- the memory may raise the wait only with a request, or after a taken read.

While it is high the engine's registers, FIFO pops and CLUT cache hold; GP0 pushes, GP1,
GPUSTAT and the video timing go on. Two more outputs save waits: `o_vram_w4` makes a write
one of four pixels of the same colour (x to x + 3, x a multiple of 4), so fills and opaque
flat rectangles and polygons take a cycle per four pixels, and `o_vram_pf`, with a read,
hints at the line of 16 pixels read next (the next one, or one or two rows down). The
scan-out then reads through a line buffer
(`i_scan_vdat2`, `o_scan_lreq_*`). `make gpu_wait_smoke` draws random streams on a GPU
with on-chip VRAM, on one whose VRAM turns requests away and delays reads at random, and
on one with VRAM in `ps1_vram_ddr` on the AXI model (section 12), and compares their VRAM,
GPUREAD and GPUSTAT.

## 10. The SPU: `ps1_spu`

### SPU voices

`hdl/ps1_spu.sv` follows DuckStation's SPU (`src/core/spu.cpp`) for the voices and the
mix, with the 4-point Gaussian table from psx-spx (`hdl/ps1_spu_gauss.hex`, embedded in
the RTL; every group of four entries sums to 7F7Fh-7F81h as psx-spx says). Sound RAM
is `hdl/ps1_spu_ram.sv`, its own module so a board can put it in external memory.

- **Frames.** One stereo sample every 768 clocks. A frame starts at the edge that ends
  cycle 767 of each period (counted from 0 out of reset; in the trace's edge numbering,
  which starts at 1, edges 768, 1536 and so on), after any register access committed
  at that edge. A sequencer computes it in a few hundred clocks (about 20 a sounding
  voice); register accesses wait for it, so the CPU only ever sees whole frames and
  the reference model can compute a frame in one step. `o_aud_valid` pulses with the
  sample when it is done.
- **Voices**, 0 to 23 in turn; an off voice is skipped and gives the next voice's
  pitch modulation 0. After a key on, four silent frames: the first clears the
  voice's ENDX bit, the first three check the first block's loop-start flag. Then
  ADPCM: shift above 12 as 9, filters 0-4 (5-15 as 0), each term `>> 6` separately,
  clamped to 16 bits; loop start sets the repeat address (unless +0Eh was written
  since the key on), loop end sets ENDX and jumps to it, and without repeat turns the
  voice off (not a noise voice). Samples are decoded as the pitch counter reaches them,
  at most four a frame, not a block at a time as DuckStation does; the result is the
  same unless sound RAM changes under a playing block. Interpolation sums the four
  products `>> 14`, then `>> 1`. The sample (or the noise level) times the ADSR
  volume `>> 15`, then times each side's volume `>> 15`.
- **Envelopes.** ADSR and swept volumes use DuckStation's envelope: step 7 - (rate &
  3), shifted by 11 - rate / 4 below rate 44, the counter increment 8000h shifted by
  rate / 4 - 11 from rate 48; exponential decrease scales the step by the level,
  exponential increase above 6000h slows by 4 (or 2 for rates 40-43). Attack to
  7FFFh, decay to (sustain level + 1) x 800h, sustain until key off, release to 0 and
  off. Pitch modulation multiplies the step by (the previous voice's volume + 8000h)
  `>> 15`; the step is at most 3FFFh.
- **Mix.** The voices' sum is zeroed unless SPUCNT bit 14 is set; noise (psx-spx's
  16-bit generator, period 20000h >> shift, steps of 4-7) steps once a frame after
  the voices; CD audio is added when SPUCNT bit 0 is set; the sum is clamped, scaled
  by the main volume and truncated. Then the main volumes' envelopes tick, the capture
  buffers are written (CD left and right, voices 1 and 3) and the position steps by
  2; key off and key on, latched from 1D88h-1D8Eh, are applied when the new position
  has bit 1 clear.
- **Registers.** Voices' ADSR volume and repeat address, KON, KOFF, ENDX, SPUSTAT, the
  current main volume and the voices' current volumes read their live values; every
  other halfword reads back what was last written. A write acts on the bytes written
  with the other byte as 0, while the stored halfword keeps the unwritten byte.
  1DA6h sets the transfer address (x 8) and each 1DA8h write stores a halfword there
  and steps it by 2. A CPU read of 1DA8h gives FFFFh and moves nothing: psx-spx knows
  no way to read sound RAM without DMA, and DuckStation answers FFFFh. SPUSTAT bit 7 is
  SPUCNT bit 5. Clearing SPUCNT bit 15 turns every voice off.
- **The transfer FIFO** (`FEAT-040`; DuckStation's, where psx-spx is silent). DMA channel 4
  goes through a FIFO of 32 halfwords, which moves one halfword to or from sound RAM
  every 16 clocks (the first 16 clocks after it was idle; not while a frame is being
  computed), stepping the transfer address. In transfer mode 2 a DMA write goes in at
  once while there is room; the write data drain in any mode, so data left when the mode
  goes back to Stop still reach sound RAM. In mode 3 it fills from the transfer address;
  a DMA read takes its head; leaving mode 3 empties it. SPUSTAT bit 8 (and DMA4's write
  request) is mode 2 with the FIFO empty, bit 9 (the read request) mode 3 with it full,
  and bit 10 (busy) is set while write data drain or a mode 3 fill is not yet full, as
  psx-spx's note that bits 9 and 7 come late describes. A 1DA8h write waits for the
  FIFO's write data, and a write of 1DA4h-1DAAh waits while a fill is between reading
  sound RAM and taking the halfword in. (DuckStation drops a DMA write that finds the
  FIFO full and pads a read that finds it empty; here they wait.) The trace benches
  log each move as an `F` record, at which the reference model applies it.
- **Not done:** external audio. An off voice
  never runs, so it reads no sound RAM and raises no interrupt (on the PS1 every voice
  reads all the time).

### Reverb and the interrupt

Reverb follows psx-spx's formula and its order of buffer accesses. psx-spx leaves
some points open, and for those `ps1_spu` and the reference model share these choices:
- **Input.** The EON voices' left and right contributions (zero while SPUCNT bit 14
  mutes the voices), plus CD audio when SPUCNT bits 0 and 2 are both set, clamped.
- **Rate.** One side a frame: left on even frames, right on odd ones, each at 22.05
  kHz. The buffer address steps by a halfword after the right side, and goes back to
  the start (ESA x 8) at the top of sound RAM. Writing ESA sets it.
- **Resampling.** psx-spx's 39-tap filter. Down to 22.05 kHz: the side's last 39
  inputs, `>> 15`. Up to 44.1 kHz: on the side's own frame, its outputs through the
  even taps, `>> 14`; on the other frame, its output of nine samples ago (the centre
  tap, 4000h).
- **Addresses.** The buffer address plus the register x 4 halfwords, wrapped into the
  buffer by one subtraction; "- 2" is one halfword back, wrapping below the start.
- **Arithmetic.** Every product is `>> 15`; values written to the buffer are clamped.
  With SPUCNT bit 7 clear, writes become reads and nothing is stored; the output still
  comes from what is read.
- **Mix.** Each side's output times its output volume (1D84h, 1D86h) is added before
  the clamp and the main volume.
- **Not done.** vIIR = -8000h is not treated specially (psx-spx says the stored value
  comes out negated).

The interrupt (IRQ9):
- **Hit.** Any sound RAM access in the 8-byte unit at 1DA4h while SPUCNT bits 15 and
  6 are set: the voices' header and data reads, capture writes (only while RAM_CTRL
  bits 3-2 are not both 0, as psx-spx says), reverb reads and writes, 1DA8h writes, and
  DMA writes and reads.
- **When.** A hit during a frame raises the flag at the next frame's start, so the
  reference model can still compute a frame in one step. A transfer raises it at once.
- **Flag.** SPUSTAT bit 6 and `o_irq`; clearing SPUCNT bit 6 clears it.

Reverb adds about 90 clocks to each frame: 14 buffer accesses and 41 filter taps.
Behind `ps1_ddr`, each buffer access is a DDR transaction outside the ADPCM cache, so
reverb with many voices may overrun a frame (`o_late`).

## 11. DMA: `ps1_dma`

`hdl/ps1_dma.sv` follows psx-spx's DMA chapter. Its registers are at
`0x1F801080`-`0x1F8010FF`: MADR, BCR and CHCR for each of the seven channels, DPCR
(reset `07654321h`) and DICR. CHCR keeps only the bits psx-spx lists (`71770703h`;
channel 6 keeps bits 24, 28 and 30 and reads bit 1 as 1). DICR's flags are
write-1-to-clear, and bit 31 is bit 15 or (bit 23 and any flag). F8h and FCh read
psx-spx's constants.

- **Running.** A channel runs while CHCR bit 24 and its DPCR enable are set, and is
  ready when it can move data: its DREQ or CHCR bit 28 is set, it is continuing a
  chopped transfer whose CPU window is over, or it ends at once. The controller takes
  the bus from the CPU between two of the CPU's accesses, runs one segment (a SyncMode
  0 transfer or chopping window, a SyncMode 1 block, a list node) and gives the bus
  back, so the CPU gets at least one access between segments and runs freely while no
  channel is ready. Of the ready channels, the lowest DPCR priority runs first, and
  among equal priorities the higher channel number. `ps1.sv` muxes the system bus:
  while `ps1_dma` owns it, the slaves see its main RAM accesses and the CPU's access
  waits unseen.
- **Sync modes.**
  - SyncMode 0: BCR[15:0] words after DREQ or CHCR bit 28; MADR and BCR stay as they
    are. With chopping (CHCR bit 8) it moves 1 << CHCR[18:16] words at a time and
    leaves the bus for 1 << CHCR[22:20] cycles after each window; MADR follows the
    transfer and BCR[15:0] counts down to 0 (psx-spx). A chopped transfer goes on
    after its CPU window without DREQ or bit 28.
  - SyncMode 1: BCR[31:16] blocks of BCR[15:0] words, each after DREQ; MADR and the
    block count follow the transfer.
  - SyncMode 2: the GPU's linked list. A header at MADR gives the word count (bits
    31-24) and the next node (bits 23-0), until a next node with bit 23 set; MADR
    ends holding that marker.
  - Bit 28 is cleared when a transfer begins and bit 24 when it ends. Steps are +4 or
    -4 (CHCR bit 1), always +4 in a list. Addresses wrap at 2 MB.
- **Channel 6** writes, downward from MADR, the address of the word below each entry,
  and `00FFFFFFh` into the last.
- **End of a transfer.** A channel sets its DICR flag if its enable and DICR bit 23
  are set. With its DICR bit 0-6 set (the slice interrupt mode) it also sets the flag
  after each SyncMode 1 block and each list node. IRQ3 latches the rise of bit 31.
- **Devices.**
  - GPU (`ps1_gpu`'s new DMA port): DREQ is GPUSTAT 25. A word goes into the GP0
    FIFO when it has room; GPUREAD is taken when no VRAM word is being fetched.
  - SPU: DREQ is the transfer mode in SPUCNT. Each word is two halfwords, low first,
    through the transfer address.
  - CD-ROM: DREQ is sector data left to read; each word is the next four bytes.
  - MDEC (`ps1_mdec`): channel 0 writes its input FIFO while it has room, channel 1
    reads its output FIFO while it holds a word. Their DREQs are MDEC status bits 28 and
    27, which ask for a block only when all 32 words fit or are there (section 13).
  - Channel 5 has no device: it never raises DREQ, drops writes and reads 0.
- **Timing.** Each RAM access takes a request cycle and then waits for the
  acknowledgement, like the CPU's; with `ps1_ram` a word costs four or five cycles
  rather than the PS1's one. Behind `ps1_ddr` every word is a DDR transaction.
- **Not done.**
  - The bus error flag is never set.
  - On the PS1 the CPU also keeps running during a segment while it touches only its
    cache, scratchpad and coprocessors; here its next bus access waits, and the
    instruction cache's misses are bus accesses too.
  - CHCR bit 29 (pause) and DPCR's CPU priority are stored only; chopping in SyncModes
    1 and 2 is ignored.

## 12. Memories in External DDR: `ps1_ddr`

A board without room for the memories on chip builds `ps1` with `EXT_MEM = 1`: the
CPU's main RAM and BIOS accesses leave the top on `o_mem_*` (any latency; the CPU waits
for `i_mem_ack`; a read also returns its doubleword's upper word on `i_mem_rdat_hi`), and `ps1_spu`'s sound RAM on `o_sram_*`, a port that holds each
request until `i_sram_rdy`. The SPU's sequencer waits for its RAM and a 1DA8h write is
acknowledged only once taken, so a slow RAM stretches a frame without changing a sample;
a frame still running when the next is due is lost and sets `o_spu_late`. `VRAM_ROWS`
passes to `ps1_gpu`.

`hdl/ps1_ddr.sv` serves both from one AXI3 master (64 bits), such as the Zynq's
`S_AXI_HP0` (`iadtm_fpga/xilinx/zedboard_xc7z020/hdl/zedboard_ps7_hp0.sv`): main RAM at
`0100_0000h`, the BIOS at `0120_0000h` and sound RAM at `0140_0000h`, one transaction at
a time, the SPU first. Main RAM and the BIOS have been made fast enough for films
(`FEAT-087`, [PS1_FILM_SPEED_PLAN.md](PS1_FILM_SPEED_PLAN.md)), since an access to the PS DDR
over HP0 takes 16-17 clocks:

- **Writes** go into a buffer of two 32-byte lines with byte strobes and are acknowledged
  the next cycle. A line goes to the DDR as one burst over the beats it has written when
  the writer moves to another line, when it is full, after 32 idle cycles, or when a
  read needs it.
- **Reads** go through a direct-mapped cache of 256 lines of 32 bytes (8 KB,
  `MC_LINES`) for main RAM and the BIOS. A hit is acknowledged the next cycle. A miss
  sends its line from the buffer first, then fills the line with one four-beat burst
  and answers when its word arrives. Writes update a line the cache holds, so it never
  holds stale data.
- **`ps1_perf`** (the board's `make perf_read`) counts accesses by kind with their clocks,
  the DMA by channel, the CPU's waits, the MDEC's busy time, the AXI transactions and the
  cache's hits and fills, read over the PS's EMIO GPIO.

Sound RAM goes through a
direct-mapped cache of 256 lines of 16 bytes (one ADPCM block each), filled with a
two-beat burst; a hit is taken at once, writes go through to the DDR. The cached data is
four halfword-lane memories with one write port each, so synthesis puts them in
distributed RAM (as one 16-bit array with a four-halfword fill it was 45,000 LUTs). A non-OKAY
response or a timeout (the DDR not set up) sets `o_err`.

**Reset.** The DDR port (the PS's HP ports) is not reset with the PL: a burst cut short
leaves it out of step, its remaining beats answering the next read or a write waiting for
data that never comes. So in `ps1_ddr` and `ps1_vram_ddr` a reset takes effect only once
the transaction in flight has finished (or timed out), with `o_busy` high from the
reset's first cycle and no new work taken; a pulse shorter than that is remembered.
Main RAM writes still in the buffer are dropped. A board that shares the port's write
channels must leave them with `ps1_ddr` until `o_busy` falls, as `ps1_qk7_top` does
before its SD loader starts. `make ddr_smoke` and `make vram_ddr_smoke` reset the modules
in every state of every kind of transaction, on a memory model that is not reset.

The whole PS1 ran this way on the ZedBoard at 33.854 MHz
([record](../../../../../iadtm_fpga/xilinx/qmtech_xc7k325t/ps1/doc/PS1_ZEDBOARD.md)), and since 2026-12-27 its board is the
[XC7K325T](../../../../../iadtm_fpga/xilinx/qmtech_xc7k325t/ps1/README.md) (simulated so far). On the ZedBoard at first: its memories in the PS DDR, VRAM cut to 256
rows, a demo program as the BIOS that draws and plays a tune through the ADAU1761 at
44.08 kHz. It meets timing, passes its simulation, and on the board shows
the picture and plays the tune. With the user's BIOS and `Silent Hill` it boots and plays
the opening film at its full 15 frames a second (2026-12-17): during the film 84.5% of
reads hit the cache, and main RAM takes about 40% of the clocks.

### VRAM in DDR: `ps1_vram_ddr`

`hdl/ps1_vram_ddr.sv` (`FEAT-091`, [PS1_VRAM_512_PLAN.md](PS1_VRAM_512_PLAN.md) steps 2
and 3) holds a GPU's whole 1 MB of VRAM (`ps1_gpu` with `EXT_VRAM = 1`) in a DDR behind a
second AXI3 master, pixel (x, y) at `0180_0000h + 2048 y + 2 x`. `ps1` brings the GPU's
VRAM ports out with `EXT_VRAM = 1`; the ZedBoard build puts `ps1_vram_ddr` on the PS's
HP1 (step 4), built with timing met in rev 1.18 but not yet run on the board.

- **The cache.** A direct-mapped cache of `CACHE_ROWS` x 1024 pixels (256 rows, 512 KB:
  the block RAM VRAM's 256 rows used before; the ZedBoard has 128 rows, 256 KB, from rev 1.27), lines of 16 pixels indexed by {y[7:0],
  x[9:4]}, so its tag is y[8]. The tags are in distributed RAM and read at once, so a
  request is judged in its own cycle: a read that hits is taken and its data come the
  next cycle; a read that misses is not taken (the wait) until its line is filled, with
  one four-beat burst. No request is taken while a line that was asked for fills, since
  the fill owns the banks (a GPU reset by GP1 00h or 01h may drop the read that missed).
- **Reading ahead** (ZedBoard rev 1.23). The line a taken read hints at (`i_pf`) is looked
  up when the read port is free, in a cycle no request is taken, and filled if neither the
  cache nor the write buffer holds it. The GPU goes on meanwhile, except for requests to
  that cache line and the cycles in which a beat arrives. A wrong hint costs only the fill.
- **Writes** are write-through without write-allocate: into a buffer of four 32-byte
  lines with a mask, and into the cache when it holds the line. A buffer line goes to
  the DDR as one burst over the beats it has written when the GPU moves to another line,
  when it is full, after 32 idle cycles, or when a fill needs it; a fill always waits for
  the buffer to send its line, so the DDR is current. A write waits only while its line
  is being sent or every buffer line holds another line.
- **The scan-out** reads the DDR, never the cache. Each span the scan-out asks for (the
  row of the line after next) is queued, four deep, and read in aligned 16-beat bursts
  into a line buffer of four rows (slot y[1:0], 2 block RAM tiles) that the scan-out reads
  on its own clock, two halfwords a read. Scan-out bursts go first on the port. A row not
  complete when its line starts shows black for that whole line and is counted
  (`o_underruns`, and `o_underrun` for an LED). A row has two VGA lines (about 2,150
  PS1 clocks) to arrive, four in the 240-line modes.
- **Reads and writes are two engines** (one transaction at a time before rev 1.23, as in
  `ps1_ddr`). One read is in flight at a time: a scan-out burst, then a line fill, then a
  line read ahead. Buffer lines go out one after another, the one a fill needs first,
  without waiting for their responses. A line stays in the buffer until its response, and
  is not filled before it, so a read never overtakes a write.
- **After reset** the tags are cleared and the 1 MB is written with zeros (`CLEAR`, about
  a million cycles on the AXI model), with `o_busy` high: the PS1 stays in reset.

`make vram_ddr_smoke` checks the GPU port alone on `ps1_axi_mem_model` (random delays,
the DDR starting as random bytes) against a reference memory: opaque and blended spans,
texture rows, CLUTs, scattered pixels, a write and at once a read of the same pixel, rows
y and y + 256 on one cache line. Every read's data must match, and so must the DDR once
the buffer has sent everything; also with a cache of 128 rows and two buffer lines. Eight
planted bugs fail it (a write that does not update a cached line, a fill that does not
wait for the buffer, a write merged into a line as it is chosen to be sent or while it
is sent, the tag ignored, every strobe set, the read data not held, a burst from beat 0).
`make scanout_smoke` checks the scan-out through the line buffer in every width, depth
and line count, while a GPU-like stream keeps the port busy every cycle: no line may be
late with random delays, nor with every handshake at 12 cycles (a burst's data 24 cycles
after it is asked for; the board's HP0 takes 16-17 for a whole access) and beats one a
cycle. With beats every second cycle at the longest waits, only 640 x 480 24-bit (16
bursts a line) falls behind. A port made too slow on purpose must give late lines, each
black from end to end. Five planted bugs fail it (x + 1 not read, a late line shown as
it arrives, two slots for four, the last chunk dropped, a 24-bit span cut short); a sixth
(taking a completed span whose slot has since been asked for again) cannot happen with a
four-deep queue and four slots, so that check is only a defence.

## 13. The MDEC: `ps1_mdec`

The MDEC decodes the pictures of films. The CPU undoes the film's Huffman coding into
run-length halfwords; the MDEC turns those into pixels: run-length decode, dequantisation,
the inverse DCT and colour conversion, 16 x 16 pixels (a macroblock) at a time. Games feed
it by DMA channel 0 and take the pixels by channel 1, then send them to VRAM by channel 2.
`hdl/ps1_mdec.sv` matches `sw/tools/ps1_mdec_ref.py` word for word; the model follows
psx-spx and marks each rounding psx-spx leaves open (VERIFY V1 of
[PS1_MDEC_PLAN.md](PS1_MDEC_PLAN.md)).

- **MDEC0** (`1F801820h`): a write is a command or a parameter word; a read takes the
  next output word. **MDEC1** (`1F801824h`): bit 31 written resets it (status
  `80040000h`; the tables stay), bits 30 and 29 turn on the two DMA requests; a read is
  the status (output empty, input full, busy, both requests, the command's bits 28-25,
  the block being decoded, the parameter words still owed minus 1).
- **Commands.** 1 decodes (bits 28-27 depth: 4-, 8-, 24- or 15-bit; 26 signed; 25 bit 15
  of 15-bit pixels; 15-0 the parameter words). 2 sets the quantisation tables (16 or 32
  words). 3 sets the scale table (32 words). The others take no parameters.
- **Inside.** A 64-word input FIFO (each word marked as a command or a parameter when it
  is written), one halfword decoded a clock through a three-clock dequantisation pipe,
  an IDCT with 8 multipliers (a block in about 130 clocks), colour into a 16 x 16 buffer,
  and a 64-word output FIFO. A colour macroblock takes about 1,350 clocks; a film needs
  under 3,700.
- **DMA.** Channel 0 and 1 hold the bus for a whole block of 32 words, so the MDEC asks
  for one only when it can finish it at once: DREQ0 when 32 words fit in the input FIFO,
  DREQ1 when 32 words are in the output FIFO (or, once idle, the rest). Otherwise DMA0
  could wait on a full input FIFO while the decoder waits on a full output FIFO, and
  DMA1 would never get the bus to empty it.
- **Checks.** `make mdec_smoke` runs the block alone on the model's vectors with random
  DMA and CPU access; `make mdec_system` runs `sw/cpu/mdec_dma.S` in the whole console:
  two decodes by DMA0 and DMA1 checked in RAM, then the picture through DMA2 to VRAM and
  back.
- **On the board**: `Silent Hill`'s opening film plays in colour, shown through the
  scan-out's 24-bit mode. On 2026-12-16 it ran at about 4 frames a second. Since
  2026-12-17 it runs at its full 15 (`FEAT-087`): main RAM's write buffer and read cache
  (section 12), and a DMA that moves a word every 3 cycles inside a block. The MDEC is
  busy about 40% of the time.
- **Not checked yet.** Real hardware's rounding (V1), and what games expect of the
  status and the requests (V4, V5).

## 14. Not Built Yet

- **XA-ADPCM on the board.** The drive decodes it in simulation
  ([The CD-ROM drive](#the-cd-rom-drive)). No build or board run has played it yet.
- **Memory cards on the board**: the XC7K325T image has one, kept on the SD card, in simulation
  only (Gate 7). Port 2 has none, and the ZedBoard image has none.
- **SIO1** is a stub (Gate 7).
- **A GTE conformance ROM** has not been run (Gate 4).
- **The instruction cache** differs from the PS1's in size and line length (section 4).
