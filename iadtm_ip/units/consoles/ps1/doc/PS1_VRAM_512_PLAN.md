# PS1 on the ZedBoard: all 512 VRAM rows

`FEAT-091` ([GitHub #259](https://github.com/kyle135/IADTM-public/issues/259)), part of Gate 10 of
[`PS1_GATES.md`](PS1_GATES.md#gate-10). This plan gives the ZedBoard build the PS1's whole
1 MB of VRAM (1024 x 512 pixels) by moving VRAM into the PS DDR, behind an on-chip cache.

## Why now

With films at full speed ([PS1_FILM_SPEED_PLAN.md](PS1_FILM_SPEED_PLAN.md)), the 256 VRAM
rows are what most visibly separates the ZedBoard from a PS1:
- the BIOS's 480-line screens (the Sony logo) wrap their lower half to the top;
- `Silent Hill`'s 3D scenes are doubled and blocked out, because the game keeps frame
  buffers and textures in rows 256-511 and they land on rows 0-255;
- the title screen has not been seen clean.

A game may use any of the 512 rows, so nothing short of all of them is right.

## Why VRAM has to leave the chip

1 MB is 8 Mbit; the XC7Z020 has 140 block RAM tiles, 4.9 Mbit in all, and the build
uses 137.5 of them (VRAM's 256 rows take 128). Distributed RAM cannot make up the rest
(it would need far more LUTs than the chip has). The ZedBoard has no DDR on the PL side:
the only large memory is the PS's DDR, reached over an AXI port, as main RAM, the BIOS
and sound RAM already are (`ps1_ddr`). So VRAM goes there too.

The cost is latency. An HP port read takes 16-17 PS1 clocks (measured, step 1 of the
film plan), and the GPU today expects every VRAM read the next cycle. The design below
keeps most reads at one cycle with a cache, makes the GPU wait for the rest, and gives
the scan-out its own path that never waits.

## How the GPU uses VRAM

`ps1_vram` has two ports. Port A is the GPU's: one pixel a cycle, a write or a read
whose data comes the next cycle. Port B is the scan-out's, on the VGA clock, read every
cycle.

| Use | Port | Reads | Writes |
|---|---|---|---|
| Drawing: polygons, rectangles, lines, fills | A | The destination pixel when blending or when E6h bit 1 checks the mask bit | Every pixel drawn |
| Textures | A | Texels (4-, 8- or 15-bit), and the CLUT (up to 256 entries) when it changes | |
| A0h (CPU to VRAM), 80h (VRAM copy), C0h (VRAM to CPU) | A | 80h and C0h | A0h and 80h |
| Scan-out | B | The display area, 60 times a second: up to 640 x 480, 24-bit (1.5 halfwords a pixel) | |

Only the GPU writes VRAM; the CPU and the DMA reach it only through GP0 commands.

## The design

```
                         PS1 clock (33.854 MHz)                       |  VGA clock
 ps1_gpu --port A--> ps1_vram_ddr                                     |
   (waits on           * cache: 512 KB of block RAM, 16-pixel lines   |
    o_wait)            * write-through, combined into 32-byte bursts  |
                       * line fills: one 4-beat burst                 |
                       * scan-out lines: read two lines ahead ----------> line buffer
                       * one AXI3 master                              |   (4 rows, dual clock)
                                 |                                    |      |
                                 v                                    |  ps1_gpu_scanout
                    S_AXI_HP1 -> PS DDR, VRAM at 0180_0000h (1 MB)    |
```

- **VRAM in DDR**, at `0180_0000h`-`018F_FFFFh`, above sound RAM. Pixel (x, y) is the
  halfword at `0180_0000h + 2048 y + 2 x`, so a row is contiguous and a 16-pixel line is
  one 32-byte burst.
- **Its own HP port.** `ps1_ddr` keeps HP0 for main RAM, the BIOS and sound RAM; VRAM
  gets HP1. The DDR controller arbitrates between the ports, so neither waits behind
  the other's transaction, and `ps1_ddr` is unchanged. The PS7 primitive is shared by
  the SNES, Neo Geo and Saturn tops through `zedboard_ps7_hp0`; the PS1 gets a new
  wrapper with HP0 and HP1 rather than a change to that one (D1).
- **A cache in the freed block RAM.** The 128 tiles that hold 256 rows today hold a
  512 KB direct-mapped cache instead: 32,768 lines of 16 pixels, indexed by {y[7:0],
  x[9:4]}, so a line's tag is y[8] alone (D2). The GPU port is 16 bits wide; the fill
  port is 64 bits, one beat a cycle (the second port, which the scan-out no longer
  needs). A read hit answers the next cycle, as `ps1_vram` does today.
- **Write-through, no write-allocate.** Every GPU write goes to DDR through a write
  buffer of 32-byte lines with byte strobes, as `ps1_ddr`'s does (step 2 of the film
  plan), and updates the cache if it holds the line. Opaque drawing, the bulk of the
  writes, therefore never fills a line. DDR is always current, which the scan-out needs:
  it reads DDR, not the cache.
- **The GPU waits.** A read miss raises `o_wait` in the cycle its data was due. The
  GPU's drawing engine holds every register until `o_wait` falls; the line is filled
  (after the write buffer has sent it, if it holds it), and the read is answered. A
  write waits only when the write buffer is full. GP0's FIFO, GP1, GPUSTAT and the video
  timing go on while the engine waits.
- **The scan-out reads ahead.** At the start of each VGA line the scan-out asks for the
  display pixels of the line after next (up to 960 halfwords, 240 beats, in 16-beat
  bursts), which the engine reads from DDR into a dual-clock line buffer of four rows;
  the scan-out reads the buffer on the VGA clock (D8; the first sketch read one line
  ahead into two).
  Scan-out reads go first on the port. A line not in by its first pixel is an underrun,
  counted and shown black, never waited for. The buffer also gives the 512- and
  640-wide 24-bit modes the 1.5 reads a pixel they lack today.
- **Cleared at start.** DDR keeps whatever the last bitstream left. A PS1's VRAM is
  not cleared at power-up either, but `ps1_vram` starts at 0 and the benches rely on
  it; the engine writes zeros over the 1 MB after reset (about 4 ms at a beat a clock)
  and holds the PS1 in reset meanwhile, as `ps1_ddr` does while it clears its tags.
- **Other boards are unchanged.** `ps1` keeps `ps1_vram` on chip by default; the
  ZedBoard build sets a new parameter (`EXT_VRAM = 1`) that brings `ps1_vram_ddr`'s
  ports out of the top, as `EXT_MEM` does for main RAM.

### Bandwidth

At 33.854 MHz the HP port moves at most 8 bytes a clock (270 MB/s). What VRAM needs,
in bytes a clock:

| Traffic | Worst case | Usual |
|---|---|---|
| Scan-out, 640 x 480 at 60 Hz, 24-bit | 1.6 | 0.3-0.6 (320 x 240, 15- or 24-bit) |
| Drawing writes, one pixel a clock | 2.0 | well under, the engine is often idle |
| Cache fills | depends on the hit rate (V2) | |

With several reads in flight and 16-beat scan-out bursts the port can carry this at
the PS1's clock, so the engine needs no clock of its own (V1). If it cannot, the AXI
side moves to a faster clock with a clock crossing; the HP port takes any PL clock.

### Fit

| | Today (rev 1.16) | After |
|---|---|---|
| Block RAM tiles | 137.5 (VRAM 128) | about 139.5: cache data 128, line buffer 2, the rest as today; tags in distributed RAM (32,768 x 2 bits) |
| LUTs | 44,236 (83%) | about 47,000-48,000: the engine, the write buffer, tags, AXI |

If the build does not fit or meet timing, the cache drops to 256 KB (64 tiles), which
the parameter allows (V2).

## The steps

Each step leaves `make sim` passing, and the board working as before, until step 4
switches the board over.

### Step 1: the GPU waits for VRAM

- `ps1_gpu` gains `i_vram_wait`: while it is high the drawing engine's registers hold,
  and its VRAM request stays on the port. On chip it is tied low, so nothing changes.
- A test wrapper around `ps1_vram` raises the wait at random after reads and writes.
- New bench `ps1_gpu_wait_tb` (`make gpu_wait_smoke`, in `make sim`): two GPUs run the
  same GP0 and GP1 streams, one with random waits and one without. Their VRAM and every
  GPUREAD word must be equal. The streams come from the GPU programs of the trace suites
  (rectangles, triangles, textures, lines, fills, A0h, 80h, C0h) and random ones.
- All suites pass (`system_trace`'s GPU programs see no wait). Board build: timing, since
  the GPU's triangle setup is the slowest path and the wait adds an enable to it.

**Done (CHANGELOG 5.04).** `ps1_gpu` has a new parameter, `EXT_VRAM`. With 1, port A
and the scan-out's port leave the GPU (`o_vram_*`, `o_scan_vaddr`, `i_scan_vdat`) and
`i_vram_wait` holds the drawing engine. With 0 (every build today) `ps1_vram` stays
inside and the wait is not used, so the on-chip logic is unchanged and no board build
was needed; the enable's timing is checked in step 4, the first build with
`EXT_VRAM = 1`. The contract (D5) is in the GPU's header:
- a request is taken in a cycle when the wait is low;
- a taken read's data are on `i_vram_rdat` in the first later cycle when the wait is
  low, and stay there until the next taken read's data replace them;
- the memory may raise the wait only in a cycle with a request, or after a taken read.

The second rule lets step 2's cache raise the wait in the cycle after a read, when its
block RAM tag says the read missed. While the wait is high the drawing engine's
registers, its FIFO pops and the CLUT cache hold; GP0 pushes, GP1, GPUSTAT and the
video timing go on.

`ps1_gpu_wait_tb` builds its own streams rather than taking the trace programs' words.
Each starts by writing random texels and CLUTs to x 512-1023 of rows 0-63 and 256-319,
then draws 2,000 random primitives of every kind: E1h-E6h, fills, A0h, C0h, 80h, flat,
shaded and textured rectangles, triangles and quads, lines and polylines, 01h and 1Fh,
GP1 00h-10h. Its `ps1_vram_wait_model` turns away a quarter of the requests and delays
40% of the reads by 1-24 cycles. Results, seeds 1-3: VRAM, the GPUREAD words and the
idle GPUSTAT words match, and every state that reads or writes VRAM waited.

Mutants:
- without the hold on the raster step, or on the FIFO pops, the bench fails: the GPU
  loses its place in the stream and the bench times out;
- without the hold on the CLUT cache's writes it still passes. A wrong entry is written
  while the GPU waits, then rewritten with the right one when the wait ends, as the
  entry's index also holds. The hold stays, so the cache never holds a wrong entry.

### Step 2: VRAM in DDR, in simulation

- New `hdl/ps1_vram_ddr.sv`: the cache, the write buffer, line fills and the clearing
  after reset, on one AXI3 master; the scan-out side comes in step 3.
- New `hvl/ps1_vram_ddr_tb.sv` (`make vram_ddr_smoke`), on `ps1_axi_mem_model` with random
  delays, against a reference memory: GPU-like reads and writes (spans, texture rows,
  scattered pixels, a read just after a write of the same pixel, rows y and y + 256 on
  the same cache line). Every read must match, and so must the DDR at the end.
  Mutations should fail it: a write that does not update a cached line, and a fill that
  does not wait for the write buffer.
- `ps1_gpu_wait_tb` gains a third GPU on `ps1_vram_ddr` and the AXI model.

**Done (CHANGELOG 5.12).** `hdl/ps1_vram_ddr.sv` as designed above, with the choices
D6 and D7: the tags are read at once, so a read that misses waits in its own cycle; one
AXI transaction is in flight at a time, as in `ps1_ddr`, and no request is taken while a
line fills (a GPU reset by GP1 00h or 01h may drop the read that missed, and the fill
owns the banks). The write buffer has four lines (`WB_LINES`). `make vram_ddr_smoke`
(in `make sim`): seeds 1-3 with 4,000 streams each, about 105,000 requests, 7,500 fills,
430-460 of them after the buffer sent their line, and 450-520 reads of rows y then
y + 256; then a cache of 128 rows with two buffer lines. The DDR starts as random bytes
and must be zero after the clear. Eight planted bugs fail it, the plan's two among them
(a write that does not update a cached line; a fill that does not wait for the buffer),
and also a write merged into a line as it is chosen to be sent, or while it is sent, the
tag ignored, every strobe set, the read data not held, a burst from beat 0.
`ps1_gpu_wait_tb`'s third GPU, on `ps1_vram_ddr` and the AXI model with its scan-out
reading ahead, draws the same VRAM as the GPU with VRAM on chip (seed 1: 0 of 524,288
pixels differ, 26,210 fills, 22,954 scan-out bursts). The benches' streams now really
change with the seed (`+verilator+seed`): until now `gpu_wait_smoke`'s three seeds drew
one stream, with only the wait model's choices changing.

### Step 3: the scan-out from DDR

- The line buffer and the read-ahead in `ps1_vram_ddr`; `ps1_gpu_scanout` reads the
  buffer in place of port B, and shows 24-bit colour in the 512- and 640-wide modes.
- `make scanout_smoke` runs on the AXI model as well, with every mode's lines compared
  with VRAM, and must see no underrun at the model's worst delays while a GPU stream
  draws.
- An underrun counter and a sticky flag for a board's LED.

**Done (CHANGELOG 5.12).** `ps1_gpu_scanout` gains `LBUF` (set by `EXT_VRAM`): it reads
two halfwords at once (`i_vdat2`), so every width shows 24-bit colour with one read a
pixel, at the 15-bit picture's place, and in the first clock of each line it gives the
row and span of the line after next (`o_lreq_*`). `ps1_vram_ddr` queues the spans (four
deep) and reads them, before any other transaction, into four rows of line buffer (D8).
A row not in when its line starts is black for that whole line and counted
(`o_underruns`, `o_underrun`). `ps1_axi_mem_model` gains a bound for the waits between a
burst's beats (`BEAT_WAIT`) and run-time bounds (`+AXI_MAX_WAIT`, `+AXI_BEAT_WAIT`,
`+AXI_WORST` for every wait at its bound); the other benches see no change. New
`hvl/ps1_scanout_ddr_tb.sv`, in `make scanout_smoke`: every width, 15- and 24-bit, 240
and 480 lines (20 modes), nine whole VGA lines each, at display starts that wrap, while a
GPU-like stream keeps port A busy every cycle with reads (checked) and writes. No line is
late with random delays (up to 12 cycles a handshake, 1 between beats), nor with every
handshake at 12 cycles and beats one a cycle (D9). With beats every second cycle at the
longest waits, only 640 x 480 24-bit (16 bursts a line) falls behind; a port made too
slow on purpose gives 1,920 late lines, each checked one black from end to end. Five
planted bugs fail it; a sixth, taking a completed span whose slot has since been asked
for again, cannot happen with a four-deep queue and four slots, so that check is a
defence only.

### Step 4: the ZedBoard

- A new PS7 wrapper with HP0 and HP1; `ps1_zedboard_top` with `EXT_VRAM = 1` and
  `VRAM_ROWS = 512`; the board's HP model and bench with the second port.
- Counters in `ps1_perf`: VRAM read hits and fills, the clocks the GPU waits, scan-out
  underruns; `make perf_read` prints them.
- Build and timing. On the board:
  - the BIOS's screens whole (the Sony logo not wrapped);
  - `Silent Hill`'s 3D scenes and its title screen clean;
  - the film still at 15 frames a second (counters), with no underruns;
  - the cube demo and the CD demo as before.

**RTL and benches done (CHANGELOG 5.13), built in rev 1.18 (CHANGELOG 5.22); the board run
remains.** The build meets timing (setup slack 0.331 ns, hold 0.020 ns) with 48,268 LUTs,
139.5 of 140 block RAM tiles and 13,292 of 13,300 slices. It took three changes to fit:
- the cache's banks had one write address for fills and one for the GPU, which Vivado built
  from 97,000 LUTs; one address chosen before the RAM gives the planned 128 RAMB36;
- the tags are single-port LUT RAM (512 LUTs, not 2,048), since every request waits while
  the address is not the request's line;
- outside this module, `ps1_ddr`'s write buffer is in registers and the SD loader's file
  table is smaller.

The step's parts:
- `ps1` gains `EXT_VRAM`, bringing the GPU's port A and its scan-out (read-ahead
  included) out of the top. The new `iadtm_fpga/.../ps1/hdl/ps1_zedboard_ps7.sv` is the
  PS7 with HP0 and HP1 (D1), with a bench model of two AXI memories
  (`hvl/ps1_zedboard_ps7_model.sv`). `ps1_zedboard_top` has `EXT_VRAM = 1` by default:
  512 rows, `ps1_vram_ddr` on HP1, the PS1 held in reset until both `ps1_ddr` and
  `ps1_vram_ddr` have cleared, the scan-out side's reset released on the VGA clock. LD4
  also shows `ps1_vram_ddr`'s AXI errors, LD5 a late scan-out line. `EXT_VRAM = 0` builds
  the old way.
- `ps1_perf` counters 30-35: VRAM reads taken (all hits) and line fills, the clocks the
  GPU's request waited, late scan-out lines (a toggle from the VGA clock), HP1's AXI
  reads and writes; `make perf_read` prints them. `make perf_smoke` checks all 36.
- The XDC's three clocks were already asynchronous groups; its comment now lists the new
  crossings, each a two-flip-flop toggle with fields held around it.
- The board bench (`make sim`): passes; the cube demo's frame is the same as the on-chip
  build's, pixel for pixel; HP1's address handshakes match the bench's tally and no
  scan-out line is late. In its 600,000-clock window the GPU took 138,570 VRAM reads and
  6,360 line fills (95.6% hits), and waited for VRAM 311,097 clocks (52%) on the AXI model
  (up to 12 cycles a handshake; the board measured 16-17 a whole access): V3 asks whether
  that matters to a game. `make cd_sim` passes, its frame also the same as before.
- Found on the way: `make cd_sim` failed since the counters' check was added (rev 1.12),
  as the CD demo's window has no CPU data accesses; the bench takes `+ANY_CLASSES` for it.

### Step 4 on the board

Rev 1.18, 2026-12-18. The cube demo: no late line, VRAM's hit rate 94.5-94.7%, the GPU waiting about 33% of the time.
`Silent Hill`'s film: about 15 frames a second, no late lines, main RAM 3.5-6.4 clocks a read. This supports V1 and V4 for
the film. The title screen's faults were not in the VRAM path (`PS1_HARDWARE.md`, section 5 and "VGA scan-out") and are
fixed in rev 1.19, whose board run is to settle V1-V3 in the 3D scenes.

### A smaller cache, to give the CPU bigger ones (simulated 2026-12-20)

Rev 1.26 uses 139.5 of the 140 block RAM tiles, 128 of them for this cache. Three scenes of
`Silent Hill` were frozen on the board with their VRAM and run on in simulation with
`ps1_vram_ddr` on its own AXI memory (`make cpu_cycles_build`, `ps1_state_run.py --vram`). Each
figure is one warmed-up frame (the title: three); the cache sizes come from a trial copy whose
size is chosen at run time, clock for clock the same as the RTL at 256 rows in the street, and within 0.03% at 128.

| Cache rows | Tiles freed | GPU drawing time: street | Fight in the demo | Title | Frame time |
|---|---|---|---|---|---|
| 256 | 0 | 913k clocks a frame | 1,096k | 365k | |
| 192 | 32 | 0% | +1% | +2% | within 0.2% |
| 128 | 64 | +1% | +1% | +4% | within 0.2% |
| 64 | 96 | +6% | +5% | +4% | within 0.2% |
| 32 | 112 | +35% | +34% | +4% | within 0.2% |

The CPU sets the pace, so the GPU's extra time does not show; the title keeps 60 frames a second and
no scan-out line is late. With the trial CPU caches (direct-mapped, the line sizes of today):

| Video rows | Instruction cache | Data cache | Street: frames a second | Frame time | Fight in the demo |
|---|---|---|---|---|---|
| 256 | 4 KB | 4 KB | 22.4 | | 12.0 |
| 256 | 16 KB | 4 KB | 25.1 | -11% | 15.0 |
| 128 | 16 KB | 16 KB | 25.5 | -12% | 15.0 |
| 128 | 32 KB | 32 KB | 27.5 | -18% | 15.0 |
| 128 | 64 KB | 64 KB | 29.6 | -24% | 15.0 |

The demo waits for the vertical blank: its frames go from five to four of them. This supports 128 rows for V2 on
this game; another game, and the board, are still to be tried. Not yet known is the fit: rev 1.26 uses every
slice, and bigger caches need wider tags, address multiplexing and valid bits (one a line today, in
flip-flops), besides meeting timing. The BIOS flushes 4 KB of instruction cache, so a bigger
one must clear every line with the same low index bits. `CYC_VROWS=128` builds the bench with the RTL itself at 128 rows.

### Step 5: done

- Update the board README, Gate 10, `PS1_HARDWARE.md` (the GPU and section 12) and the
  issue index; close `FEAT-091`; record the CHANGELOG row.

## Decisions

| ID | Decision | Why |
|---|---|---|
| D1 | VRAM on its own HP port (HP1), through a new PS7 wrapper for the PS1 | The DDR controller then interleaves VRAM with main RAM, `ps1_ddr` stays as it is, and the other consoles' wrapper is untouched. Sharing HP0 would put the scan-out's reads behind CPU misses in `ps1_ddr`'s one-transaction queue |
| D2 | A 512 KB direct-mapped cache, 16-pixel lines, index {y[7:0], x[9:4]} | It reuses the 128 tiles VRAM has today. Only rows y and y + 256 share a line; textures and CLUTs (usually at x 512 or more) and the frame being drawn (x below 640) mostly do not meet |
| D3 | Write-through without write-allocate | DDR stays current for the scan-out and for fills; opaque drawing costs no reads |
| D4 | The scan-out never waits | A late line shows black for one line and is counted, rather than shifting the picture |
| D5 | The GPU honours the wait only with `EXT_VRAM = 1`; a read's data come in the first cycle without the wait | On-chip builds keep today's logic and timing. A cache can find a miss in the cycle after the read, from its block RAM tag, and hold the GPU there |
| D6 | The tags in distributed RAM, read at once: a read that misses is not taken, rather than taken and its data late | The plan's fit already puts the tags in distributed RAM (32,768 x 2 bits), and judging a request in its own cycle keeps the read data register simple: it changes only on a taken hit |
| D7 | One AXI transaction at a time, the scan-out's bursts first | As `ps1_ddr` does, and the AXI model accepts one read and one write at a time; a fill always follows the write of its line, so the DDR is current. Several reads in flight wait for the board's counters (V1) |
| D8 | The scan-out asks for the line after next, into four rows of line buffer, the spans queued four deep | One line ahead into two rows gave a row about 1,076 PS1 clocks; a 640-wide 24-bit row is 16 bursts. Four rows (still 2 tiles: four 1024 x 16 banks) give two VGA lines, four in the 240-line modes |
| D9 | The scan-out bench's worst case: every handshake waits 12 cycles (a burst's data 24 cycles after it is asked for) and beats come one a cycle | The board's HP0 takes 16-17 clocks for a whole access and streams a burst once it starts. With beats every second cycle at the longest waits only 640 x 480 24-bit falls behind |

## Decisions marked VERIFY

| ID | Decision | How to settle it |
|---|---|---|
| V1 | The HP port at the PS1 clock carries the scan-out, the drawing and the fills, one transaction at a time (D7) | No underrun on the board in the BIOS, the film and the 3D scenes (step 4 counters); if not, several reads in flight, or a faster AXI clock |
| V2 | 512 KB is enough cache (or 256 KB, if the build needs the tiles) | The hit rate and the GPU's waiting clocks from the counters in the 3D scenes |
| V3 | A GPU that sometimes waits breaks no game. Games poll GPUSTAT and wait for vertical blank, but a slower GPU could drop frames | `Silent Hill`'s 3D scenes and the BIOS; the GPU's busy share against the frame |
| V4 | VRAM traffic on HP1 does not slow main RAM on HP0 | The film's main RAM clocks a read against rev 1.16 (4.19-5.25) |
| V5 | Clearing the 1 MB after reset (about 4 ms) does not upset the board's start-up | The BIOS boots as before |
