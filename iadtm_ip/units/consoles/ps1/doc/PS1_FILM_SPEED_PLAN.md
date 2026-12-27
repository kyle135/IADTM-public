# PS1 on the ZedBoard: films at full speed

`FEAT-087` ([GitHub #256](https://github.com/kyle135/IADTM-public/issues/256)), part of Gate 10 of
[`PS1_GATES.md`](PS1_GATES.md#gate-10). This plan makes the ZedBoard's main RAM fast
enough for films to play at the PS1's frame rate.

## Why now

With the MDEC done ([PS1_MDEC_PLAN.md](PS1_MDEC_PLAN.md)), `Silent Hill`'s opening film
plays on the ZedBoard, in colour, but slowly. On 2026-12-16 a webcam recording at 21.1
frames a second saw the picture change every 4.9 frames: **about 4.3 frames a second**.
Most PS1 films run at 15. The film keeps its length, so the game is dropping frames to
keep up with the disc, which goes on at its own speed.

The MDEC is not the limit. In simulation it decodes a colour macroblock in about 1,350
clocks, or about 2,200 with its DMA, so a 320 x 240 frame (300 macroblocks) takes about
20 ms of a frame's 67 ms.

## Where the time goes

At 15 frames a second a frame has **2.26 million clocks** (33.854 MHz / 15). At 4.3 frames
a second the board spends about 7.9 million. The frame's work:

| Work | By | Main RAM traffic per 320 x 240 frame (24-bit) |
|---|---|---|
| Sectors from the disc into RAM | DMA3 | About 10 sectors, about 5,000 words written |
| Huffman decode into run-length codes | The CPU (the game's library) | Reads the bitstream and look-up tables; writes the codes (tens of thousands of halfwords) |
| Codes into the MDEC | DMA0 | Reads them back, about 10,000-20,000 words |
| Pixels out of the MDEC | DMA1 | **57,600 words written** (300 x 192) |
| Pixels up to VRAM | DMA2 | **57,600 words read** |

Every one of those words is a separate DDR transaction. `ps1_ddr` has one AXI
transaction in flight at a time, and each main RAM access is one 8-byte beat. The HP0
port's latency, measured on this board by the Saturn's probe
([SS_ZEDBOARD.md](../../../../../iadtm_fpga/xilinx/qmtech_xc7k325t/ss/doc/SS_ZEDBOARD.md#the-hp0-latency-probe)),
is about 247 ns for a read and 140 ns for a write. At the PS1's clock, with the handshakes
on either side, that is roughly:

| Access | Clocks now (estimate) | A real PS1 |
|---|---|---|
| CPU read of main RAM | About 12 | About 5 |
| CPU write of main RAM | About 8 (it waits for the write's response) | About 1 (a four-entry write buffer) |
| DMA word, device to RAM (DMA1) | About 11 | About 1 |
| DMA word, RAM to device (DMA2) | About 14 | About 1 |
| Instruction cache line fill (4 words) | About 48 (four single reads) | About 8 |

So DMA1 and DMA2 alone would take about 57,600 x (11 + 14) = **1.44 million clocks a
frame**: 64% of the 15-frames-a-second budget before the CPU has done any Huffman
decoding. The CPU's part is unknown: it depends on how many of its loads and stores go to
main RAM rather than the scratchpad, and how often its instruction cache misses. Both
halves have to get faster; step 1 measures how much each needs.

## How to make it faster

The fix belongs in `ps1_ddr`, between the PS1 and the DDR. Everything that touches main
RAM (CPU loads, stores and fetches, every DMA channel) goes through its main RAM port,
and nothing else in the fabric writes that part of the DDR (the SD card feeds the CD-ROM
drive directly; xsdb writes the BIOS before reset). A cache there is coherent with no
snooping: it sees every write.

1. **Posted, combined writes.** Acknowledge a write at once and keep it in a write
   buffer; send it to the DDR in the background. Writes to the same 32-byte line merge
   into one four-beat burst with byte strobes. DMA1's 57,600 words become 7,200 bursts,
   and CPU stores stop waiting for the DDR, as they don't on a PS1 (whose write buffer
   this resembles).
2. **A read cache with line fills.** A direct-mapped cache of 32-byte lines, filled by
   one four-beat burst. Sequential readers (DMA2, DMA0, the Huffman bitstream, the
   instruction cache's fills) then pay for one DDR transaction every eight words, and
   repeated reads (look-up tables, code in uncached BIOS calls) hit.
3. **Then the DMA's own overhead,** if it is still large: `ps1_dma` spends about three
   states per word besides the RAM access. With RAM answering in a clock or two, that
   becomes the limit for DMA1 and DMA2.

What it would gain, if the estimates hold:

| Access | Now | With 1 and 2 (estimate) |
|---|---|---|
| CPU read, hit | About 12 | 2-3 |
| CPU read, miss (line fill) | About 12 | About 14, then the rest of the line hits |
| CPU write | About 8 | 2 (until the buffer is full) |
| DMA2 word | About 14 | About 5 (one burst per 8 words) |
| DMA1 word | About 11 | About 4 |
| DMA1 + DMA2 per frame | 1.44 million | About 0.52 million (23% of the budget) |

### Fit

The block RAM is full (137.5 of 140 tiles; VRAM takes 128). The cache must live in
distributed RAM (LUTs), which has room: 40,971 of 53,200 LUTs (77%) are used. An 8 KB
cache is about 1,000 LUTs as RAM64M cells, plus its tags (256 lines). The write buffer
is two lines of registers. Budget: about 3,000 LUTs, leaving room for XA-ADPCM.

If VRAM later moves to the DDR (the "512 VRAM rows" plan), its 128 block RAMs free up and
the cache can grow. That work also adds the scan-out's and the GPU's traffic to the DDR,
which may need a second HP port; it is not part of this plan.

## The steps

Each step ends with its own bench passing, everything in `make sim` still passing (the
`ddr_trace` suite runs the trace programs through `ps1_ddr` and a modelled DDR, so it
checks every change here), and, from step 2 on, a board measurement of the film.

### Step 1: measure (done 2026-12-16)

- Performance counters (built as their own module, `ps1_perf`, on the board top; the
  plan first put them in `ps1_ddr`), read on the board through the PS's EMIO GPIO with
  xsdb (`mrd`), as the Saturn's HP0 probe does; the PS1 top does not use the EMIO port
  yet. Over a window (one second, started and read by xsdb):
  - clocks;
  - main RAM reads and writes, split into CPU fetches, CPU data and DMA (the DMA owns
    the bus, `w_dma_own`);
  - clocks spent waiting for main RAM, for each of those;
  - sound RAM transactions and the clocks the main RAM port waited behind them;
  - MDEC busy clocks.
- `make perf_read` prints them, and the share of the window each takes.
- A bench checks the counters against a known program on the DDR model.
- Measure during `Silent Hill`'s film, and once with the cube demo for comparison.

Check: the counters add up (no clock counted twice), and the split shows how much of the
film's frame time is DMA waiting, CPU waiting and the CPU running. If neither waiting
share is large, the slow part is the CPU itself, and the plan stops here to be rethought.

**What was built.** `hdl/ps1_perf.sv`: 28 counters of 32 bits, started (cleared) and
stopped by EMIO GPIO 8 and picked by EMIO 7-0, each answer carrying the pick it is for.
The PS1 hands it its view of the bus (`ps1.o_perf`: the CPU's access is a fetch, the DMA
owns the bus and on which channel, the CPU has an access, the MDEC is busy), and
`ps1_ddr` says when a sound RAM transaction is in flight. `sw/ps1_perf.tcl` (board directory)
and `make perf_read SECS=<s> WINDOWS=<n>` in the board directory read them. `make
perf_smoke` checks every counter against a tally the bench keeps from random traffic;
the board bench (`make sim` in the board directory) runs a frame's window of the cube
demo through the GPIO model and checks the clocks, the AXI transactions and the
acknowledgements against its own count, and that the classes and channels add up.
Rev 1.12 build: setup slack 1.647 ns, hold 0.035 ns; 41,405 LUTs.

**What the board showed.** The user's BIOS and `Silent Hill`, 80 windows of 2 s from
programming; the webcam showed the film from about 56 s to 165 s (windows 29-80, 104 s,
the MDEC busy in every one). Averages over the film:

| Main RAM accesses | A second | Clocks each | Share of all clocks |
|---|---|---|---|
| CPU fetches | 376,000 | 16.2 | 18.0% |
| CPU data reads | 312,000 | 16.5 | 15.2% |
| CPU data writes | 174,000 | 13.0 | 6.7% |
| DMA reads | 389,000 | 16.3 | 18.7% |
| DMA writes | 373,000 | 12.8 | 14.1% |
| All | | | **72.7%** |

- The DMA owns the bus 39.8% of the time: DMA1 (MDEC out) 15.9%, DMA2 (GPU) 19.5%,
  DMA0 (MDEC in) 2.9%, DMA3 (CD) 1.6%. The CPU wants the bus for 39.6% of that 39.8%.
- With the DMA off the bus, the CPU is on it 40.1% of the time, and its main RAM
  accesses alone are 39.9%. So the CPU spends about 80% of the film waiting for main
  RAM, its own accesses or the DMA's; it runs from its caches and the scratchpad for
  only about a fifth.
- A sound RAM transaction is in flight 11.2% of the time, and a main RAM access waits
  behind one for 8.7%.
- The MDEC is busy 53% of the time; its busy flag includes the time it waits for DMA1
  to take its output, so this does not show how fast it could go.
- The BIOS's shell and the game's loading screens spend 35-40% of their clocks on CPU
  data reads of main RAM: the CPU polling a variable while it waits. Those shares are
  not work; the film's are.
- The cube demo (BIOS code, uncached): 73% of the clocks are fetches of 17.2 clocks
  each, 17.6% sound RAM in flight.

**What it means.** Memory, not the CPU, is what makes the film slow (V1). An access
costs more than the plan estimated (V2): 16.3 clocks a read, not 12, and 12.8-13.0 a
write, not 8. A DMA word costs 13-16 clocks against about 1 on a PS1, and the DMA
moves about 760,000 words a second, about 177,000 a film frame at 4.3 frames a second
(about 1.5 times the table's estimate). Every class is worth speeding up: writes (20.8%)
go to step 2's posted, combined writes, and the reads (51.9%, most of them streams:
the GPU's DMA, the CPU's fetches) to step 3's cache. The sound RAM's 8.7% is a candidate
for later (its transactions could be split, or the main port given a turn between
them).

### Step 2: posted, combined writes (done 2026-12-16)

- In `ps1_ddr`, a write buffer of two 32-byte lines with byte strobes. A main RAM write
  is acknowledged the cycle after it is taken, unless both lines are full.
- A line goes to the DDR (one INCR burst of four beats, strobes per byte) when the writer
  moves to a third line, when a read needs it, or after an idle time.
- A read of a line in the buffer first sends that line, then reads. (Forwarding from the
  buffer is a later improvement if step 1's numbers call for it.)
- Sound RAM keeps its priority: the SPU goes first whenever both wait.
- Bench: random reads and writes from two masters (as the CPU and the DMA take turns),
  all sizes and strobes, against a reference memory, on the DDR model with random
  latency and the board's numbers; plus the existing `ddr_trace`, `system_trace` and
  `mdec_system`.
- Board: measure the film again.

**What was built.** `ps1_ddr`'s write buffer as above, with two refinements:
- a line is sent when it is not the line last written, when it is full, or after
  `WB_IDLE` (32) cycles without a write; the burst covers only the beats it has written;
- a write to the line being sent waits for its response, so an address is never in both
  lines.

Main RAM reads are unchanged, and the SPU still goes first.

`ps1_axi_mem_model` now takes write bursts. It also had a bug: `$urandom(seed)` with a
fixed seed reseeds Verilator's generator on every call, so every "random" delay was the
same constant and every bench using the model ran with one fixed latency. It now keeps
its own `$random(seed)` sequence. New `hvl/ps1_ddr_tb.sv` (`make ddr_smoke`, in `make
sim`):
- a CPU-like and a DMA-like master take turns on the main port (streams up and down;
  sub-word accesses in a few hot lines; reads anywhere; BIOS reads), while an SPU agent
  reads and writes sound RAM;
- every read must match a reference memory, and at the end the whole of main RAM in the
  model must equal it byte for byte;
- three seeds with random delays and one with none. Mutations fail: a read that does not
  send its line first, and a merge that drops the line's earlier strobes.

`ddr_trace` (45/45, now with truly random delays), `system_trace` and the board bench
pass. Rev 1.13 build: setup slack 0.227 ns (the GPU's triangle setup, as before), hold
0.030 ns; 42,647 LUTs.

**What the board showed.** `Silent Hill`'s film, windows 29-80 of the same recording as
step 1:

| Main RAM accesses | A second (step 1) | Clocks each (step 1) | Share (step 1) |
|---|---|---|---|
| CPU fetches | 441,000 (376,000) | 16.9 (16.2) | 22.0% (18.0%) |
| CPU data reads | 373,000 (312,000) | 17.3 (16.5) | 19.1% (15.2%) |
| CPU data writes | 206,000 (174,000) | **2.45** (13.0) | **1.5%** (6.7%) |
| DMA reads | 463,000 (389,000) | 16.3 (16.3) | 22.2% (18.7%) |
| DMA writes | 442,000 (373,000) | **2.02** (12.8) | **2.6%** (14.1%) |

- Every kind of access goes 17-19% more often, so the film does about 18% more work a
  second: from 4.3 frames a second, **about 5.1** (an estimate from the counters; the
  webcam could not count the film's frames in the panning scenes).
- Writes now take 4.1% of the clocks, against 20.8%. AXI write transactions fell from
  899,000 to 539,000 a second (sound RAM's included).
- Reads take 63% of the clocks, and a read costs slightly more than before (16.3-17.3
  clocks), since a line may go out ahead of it. That is step 3's work.

### Step 3: the read cache

- In `ps1_ddr`, a direct-mapped cache of 32-byte lines in distributed RAM (8 KB to start,
  a parameter), for main RAM and the BIOS. A miss fills the line with one burst; the
  missed word is given as soon as its beat arrives.
- Writes update a line the cache holds (and go to the write buffer as before), so the
  cache never holds stale data. Reset clears the tags, as the sound RAM cache's are.
- Bench: as step 2, with reads concentrated on a few lines and a few streams to exercise
  hits, misses and replacement; and a write by one master followed by a read of the same
  word by the other.
- Board: measure the film again.

**Done (2026-12-17).** In
`ps1_ddr` (parameter `MC_LINES`, 8 = 256 lines, 8 KB):
- The key is {BIOS, byte address}, so main RAM and the BIOS share the cache. Tags (valid
  and the key above the line) and data (eight byte lanes, each 1,024 bytes) are in
  distributed RAM; reset clears the tags along with the sound RAM cache's.
- A hit is taken in the cycle it is seen and acknowledged the next with its word: 2 clocks
  an access, as a posted write. Hits are taken whatever the AXI side is doing, even
  during another line's fill.
- A miss waits for the AXI side, has the write buffer send its line first if it holds
  it, and reads the line as one INCR burst of four beats from its start. The missed word
  is acknowledged when its beat arrives; the rest of the line comes in behind it. Writes
  wait while a fill is under way, so the fill never meets a write to its line and the
  two never share a lane's write port.
- A write updates the line if the cache holds it, as well as going to the buffer.
- Counters 28 and 29 of `ps1_perf` count hits and fills (V5); `make perf_read` prints the
  hit rate.

`ps1_ddr_tb` (`make ddr_smoke`) adds the hot lines' rivals for the same cache line, the
BIOS at the same offset (only the key's BIOS bit tells them apart), a hot BIOS region,
and streams read back after a stream wrote or read them. It checks that every main RAM
or BIOS AXI read is a line fill and that hits and fills add up to the reads. It runs as
before, plus a build with a 4-line cache. Five mutations fail, as they should: a write
that does not update the cache, a miss that does not send its line first, writes
allowed during a fill, a fill that does not invalidate its line first, and a key without
the BIOS bit. The PS1 suites (`ddr_trace` 45/45, `system_trace` 55/55, `cpu_trace`
69/69 and the rest) and the board bench pass. In the board bench the cube demo's reads
hit 99.9% of the time, and a fetch takes 2.04 clocks, against 16-17. Rev 1.14 build:
setup slack 0.654 ns, hold 0.076 ns; 44,581 LUTs (1,934 more; 4,148 as memory), block
RAM unchanged.

**What the board showed.** `Silent Hill`'s film under the BIOS, 2-second windows from 47
to 182 s after programming (66 windows; the film is 137.8 s long, V4):

| Main RAM accesses | A second (step 2) | Clocks each (step 2) | Share (step 2) |
|---|---|---|---|
| CPU fetches | 675,000 (441,000) | **4.19** (16.9) | 8.4% (22.0%) |
| CPU data reads | 795,000 (373,000) | **5.25** (17.3) | 12.3% (19.1%) |
| CPU data writes | 378,000 (206,000) | 2.38 (2.45) | 2.7% (1.5%) |
| DMA reads | 807,000 (463,000) | **3.86** (16.3) | 9.2% (22.2%) |
| DMA writes | 764,000 (442,000) | 2.02 (2.02) | 4.6% (2.6%) |

- 84.5% of reads hit the cache (V5: 8 KB is enough; most misses are the DMA's and the
  Huffman decoder's streams, which a bigger cache would not catch). Main RAM now takes
  37% of the clocks, against 67.5% after step 2.
- **Frames.** A 320 x 208 frame is 49,920 words out of the MDEC by DMA1, and a window
  in which the game keeps up holds exactly 30 of them plus the disc's sectors (1,632,256
  DMA writes in 2 s, seen in many windows). From the DMA writes, the film now decodes
  **14.0 frames a second** on average (11.2 in the slowest window, 15 in many); by the
  same measure step 1 decoded 6.1 and step 2 7.5. (The webcam's 4.3 at step 1 counted
  the frames shown; it is the measure for step 5.)
- The picture is right throughout (webcam stills), the film runs its full 137.8 s, and
  the BIOS and the game behave as before (V3, so far).
- What is left: the DMA owns the bus 28.3% of the time but its RAM accesses take only
  13.8%, and the CPU waits for it 27.6% of the time. A DMA word takes about 6 clocks
  where the bus could take one every 3: step 4.

### Step 4: the DMA's per-word overhead (only if needed)

- If step 3's measurement still shows DMA1 or DMA2 above about a quarter of the frame,
  cut `ps1_dma`'s states per word: issue the next RAM access while the device takes the
  current word, in SyncMode 1 blocks.
- The trace suites record each DMA word's timing; they must still match.

**Done (2026-12-17).** Step 3's measurement showed the DMA owning the bus 28.3% of the
time while its RAM accesses took 13.8%, with the CPU waiting for it 27.6% of the time.
`ps1_dma` spent about 6 cycles a word: `S_WORD`, the device or RAM state, the RAM
request and its wait, then `S_ADV`. Now, inside a segment, the state that finishes a
word does `S_ADV`'s and `S_WORD`'s work itself:
- RAM to a device: when the device takes the word, the next RAM read starts.
- A device to RAM: when RAM acknowledges the write, the next device word is taken.

A word whose RAM access is a cache hit or a posted write now takes 3 cycles: request,
acknowledgement, and the bus's spare cycle. DMA3 keeps its old pace: it takes the
CD-ROM's data word without waiting for it to be ready, and the drive needs those cycles
to ready the next one. The first build without that exception failed
`ps1_cdrom_system_tb` (check 13, the sector's bytes). DMA6 has no device and is
unchanged. The DMA's own register behaviour is unchanged.

`make sim` passes: `system_trace` 55/55 and `ddr_trace` 45/45 (the reference model
replays the RTL's DMA timing), `cdrom_system`, `mdec_system`. The board bench passes.
Rev 1.15 build: setup slack 1.279 ns, hold 0.025 ns; 44,236 LUTs.

**What the board showed.** The same film, 67 windows:

| | Step 3 | Step 4 |
|---|---|---|
| DMA owns the bus | 28.3% | **21.5%** |
| The CPU waits for the DMA | 27.6% | **20.6%** |
| DMA reads, writes a second | 807,000, 764,000 | 860,000, 813,000 |
| Frames decoded a second (mean, slowest window) | 14.0, 11.2 | **14.9, 14.1** |

In 19 of the 67 windows the DMA writes are exactly 30 frames and their sectors
(1,632,256), and nearly all the rest are within 0.3% of that. The slowest window holds
28.3 frames, which is where a window's edges fall against the frames. The film keeps up
with the disc from start to end. The picture is right (webcam stills).

### Step 5: done

**Done (2026-12-17).** The film runs at its full 15 frames a second:
- **Counters** (step 4): 14.9 frames a second decoded on average, at least 14.1 in every
  2-second window, and in 19 of 67 windows exactly 30 frames.
- **Webcam.** At the camera's default 20 frames a second its exposure blends one film
  frame into the next, so no two camera frames match. At 320 x 240 the camera runs at
  29.5 frames a second, and the difference between one camera frame and the next then
  alternates small, large, small, large. 161 of the 180 gaps between changes (run of 450
  frames, 15.3 s, at about 100 s into the film) are exactly 2 camera frames, a new
  picture every 68 ms: 14.7 a second, as fine as this camera can resolve a 15-frame
  film. On 2026-12-16 the picture changed every 4.9 frames at 21 a second. A plain count
  over the whole run gives 13.8 because the film has still moments (fades, the title
  text) in which consecutive frames are the same.

The board README, Gate 10, [PS1_HARDWARE.md](PS1_HARDWARE.md) sections 12 and 13 and the
issue index are updated, and `FEAT-087` is closed. Still open from this plan: V3 for the
demos and the game's 3D scenes (the BIOS and the film behave).

- The film on the board at 15 frames a second (or the game's own rate, if it is not
  15), measured with the webcam as on 2026-12-16.
- Update the board README, Gate 10, `PS1_HARDWARE.md` (sections 12 and 13), and the issue
  index; close `FEAT-087`; record the CHANGELOG row.

## Decisions marked VERIFY

| ID | Decision | How to settle it |
|---|---|---|
| V1 | That memory, not the CPU itself, is what makes films slow | **Settled by step 1 (2026-12-16):** main RAM accesses take 72.7% of the film's clocks, and the CPU waits for main RAM about 80% of the time |
| V2 | The per-access costs in the tables above (estimates from the Saturn's HP0 numbers and `ps1_ddr`'s states) | **Settled by step 1 (2026-12-16):** worse than estimated, 16.2-16.5 clocks a read and 12.8-13.0 a write, for the CPU and the DMA alike |
| V3 | That main RAM faster than a PS1's (a cache hit in 2-3 clocks, against about 5) breaks no game. Games time themselves by vertical blank and the root counters, but busy-wait loops would run faster | Watch the BIOS, the demos and `Silent Hill` after step 3; if something depends on it, add a minimum read time (a parameter). **So far (2026-12-17):** the BIOS boots and `Silent Hill`'s film plays as before; still to watch: the demos and the game's 3D scenes |
| V4 | The game's real frame rate (15 is the common rate; some films run at 30) | **Settled (2026-12-17):** every film on the disc is 320 x 208 at 10 sectors a frame, so 15 frames a second at double speed (from the STR headers in the disc image); the opening film is 2,067 frames, 137.8 s |
| V5 | 8 KB is enough cache | **Settled by step 3 (2026-12-17):** 84.5% of the film's reads hit; the misses are mostly streams |
