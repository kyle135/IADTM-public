# PS1 MDEC: full-motion video

`FEAT-085`, part of Gate 10 of [`PS1_GATES.md`](PS1_GATES.md#gate-10). This plan adds the MDEC, the
PS1's motion decoder, so that games can play their films.

## Why now

On 2026-12-16 the user's SCPH-5501 BIOS booted on the ZedBoard, and so did `Silent Hill`
from an SD card:

1. The Sony logo appeared and the startup chime played.
2. The BIOS's licence check passed, and the PlayStation logo appeared.
3. The game's own code ran and drew its warning screen.

The game then fades to a grey screen and stays there. Its next screen is the Konami logo,
and that logo is a film, as is the opening that follows it. The core has no MDEC, so the
game waits for decoded pictures that never arrive. Most commercial games play a film
before their title screen, so the MDEC is the next block between the core and Gate 10.

The CD-ROM drive is not the problem. In simulation the real BIOS's commands (Test 20h,
GetStat, GetID) got the answers a PS1 gives, and on the board the game loaded from the
card.

## What the MDEC does

A PS1 film (an STR file) is a stream of CD sectors: video sectors carry compressed
frames, and XA audio sectors interleaved with them carry the sound. Decoding a frame is
split three ways:

| Stage | Done by | Work |
|---|---|---|
| Huffman (variable-length) decode | The CPU, in the game's library code | Bitstream to run-length codes, one halfword each |
| Run-length decode, dequantise, inverse DCT, colour conversion | **The MDEC** | Run-length codes to RGB pixels, one 16 x 16 macroblock at a time |
| Upload to VRAM | DMA channel 2 to the GPU | Macroblocks as 16-pixel-wide columns of the frame |

The CPU writes the run-length codes to main RAM. DMA channel 0 (MDECin) feeds them to the
MDEC, and DMA channel 1 (MDECout) takes the pixels back to main RAM.

### Registers (psx-spx, "MDEC I/O Ports")

| Address | Write | Read |
|---|---|---|
| `1F801820h` (MDEC0) | Command or parameter word | Decoded data (and the response) |
| `1F801824h` (MDEC1) | Control: bit 31 resets the MDEC; bit 30 enables the data-in request (DMA0); bit 29 enables the data-out request (DMA1) | Status (below) |

Status: bit 31 data-out FIFO empty; 30 data-in FIFO full; 29 command busy; 28 data-in
request; 27 data-out request; 26-25 output depth; 24 signed; 23 bit 15 set; 18-16 the
current block; 15-0 the parameter words still to come, minus 1.

### Commands (bits 31-29 of the command word)

| Command | Meaning | Parameters |
|---|---|---|
| 1 | Decode macroblocks. Bits 28-27 the output depth (0 4-bit, 1 8-bit, 2 24-bit, 3 15-bit), bit 26 signed output, bit 25 set bit 15 of each 15-bit pixel | Bits 15-0: how many words of run-length codes follow |
| 2 | Set the quantisation tables. Bit 0: luminance and colour (else luminance only) | 16 or 32 words: 64 bytes each |
| 3 | Set the IDCT scale table | 32 words: 64 signed halfwords |
| 0, 4-7 | No function | None |

### The decode, per macroblock

1. **Run-length decode.** A colour macroblock is six 8 x 8 blocks in the order Cr, Cb,
   Y1, Y2, Y3, Y4. A monochrome stream (4-bit and 8-bit output) has Y blocks only. Each
   block starts with a halfword holding the quantisation scale (bits 15-10) and the DC
   value (bits 9-0, signed). Each following halfword holds a run of zeros (bits 15-10)
   and an AC value (bits 9-0, signed). `FE00h` ends the block.
2. **Dequantise** each value with the table entry for its position and the block's
   scale, then place it in zigzag order.
3. **Inverse DCT:** two passes of 8 x 8 multiply-accumulate against the scale table set
   by command 3. That's 1,024 multiplications per block.
4. **Colour:** Cr and Cb are 8 x 8 for the whole 16 x 16 macroblock. Each pixel gets
   R = Y + 1.402 Cr, G = Y - 0.344 Cb - 0.714 Cr, B = Y + 1.772 Cb, clamped, then made
   unsigned unless bit 26 asked for signed output.
5. **Output** in the requested depth: 24-bit (three bytes a pixel, packed into words),
   15-bit (with bit 15 from command bit 25), or 4-bit and 8-bit for monochrome.

The exact rounding at each stage (2 and 3 especially) decides whether the output is
bit-exact. See V1 below.

## Fit on the ZedBoard

| Resource | The PS1 now (rev 1.9) | What the MDEC needs |
|---|---|---|
| LUTs | 33,900 of 53,200 (64%) | A few thousand |
| DSPs | 141 of 220 | 4 to 8 for the IDCT (see throughput) |
| Block RAM | 137.5 of 140 tiles | None: the tables (256 bytes), one macroblock's coefficients (384 halfwords) and the output FIFO fit in distributed RAM |
| Clock | 33.854 MHz, setup slack 1.071 ns | Pipelined multiplies; the IDCT must not become the worst path |

**Throughput.** A 320 x 240 film frame is 300 macroblocks. At 30 frames a second that is
9,000 macroblocks a second, or about 3,700 PS1 clocks per macroblock (about 620 per
block). With 8 multipliers, an IDCT takes 128 clocks a block. Even with 4 it takes 256,
well inside the budget. Step 2 built the one with 8 (see its results).

**The CPU may be the bottleneck.** The Huffman decode runs on the CPU. In the ZedBoard
build every CPU data access goes to the DDR one at a time, and only instructions are
cached. Films may run slowly even with a fast MDEC. Step 4 measures it. A fix (a data
cache for main RAM, or prefetch) would be its own issue.

## The steps

Each step ends with its own bench passing, every earlier check still passing (`make sim`
in the unit), and the docs updated.

### Step 1: a reference model and test streams

- `sw/tools/ps1_mdec_ref.py`: the decode as psx-spx describes it. It takes the
  quantisation and scale tables and a run-length stream, and gives the output words for
  any depth, signed or not, with or without bit 15.
- `sw/tools/ps1_mdec_enc.py`: makes run-length streams from pictures and from random
  coefficients, including edge cases: a block that is only `FE00h`, runs reaching
  position 63, scale 0, the most negative values, and an odd number of halfwords
  (padding).
- The repository holds no game data. The tests use pictures we generate, and the
  standard tables a game's library sends. Before relying on those tables, check that
  copying them raises no copyright issue; if in doubt, generate our own.

Check: the model's output for a smooth picture looks like the picture (a visual check
saved as PNG), and the model passes its own round-trip tests.

**Done 2026-12-16.** `make mdec_model` (part of `make sim`) runs
`ps1_mdec_ref.py selftest`. It checks:

- the zigzag order, against psx-spx's first row;
- the standard scale table, computed as c(u)/2 cos((2x+1)u pi/16) x 10000h rounded down,
  against psx-spx's 5A82h row and the 7D8Ah-8275h row;
- that a DC-only block decodes flat, and that the encoder's DCT and the model's IDCT
  invert each other to within 2;
- round trips of a drawn picture: colour (24-bit) at 31.1 dB, monochrome (8-bit) at 53.4 dB.
  Colour is lower because Cr and Cb are shared by 2 x 2 pixels;
- seven edge-case blocks at both depths: DC then FE00h, one AC, a run to position 63,
  every position, q = 0, the most negative values, and padding before a block;
- that `vectors` gives the same words for the same seed.

`ps1_mdec_ref.py vectors OUTDIR --seed N` writes `mdec_in.hex` (command and parameter
words for MDEC0) and `mdec_out.hex` (the words MDEC0 gives). That covers both quantisation
commands, the standard and a random scale table, no-function commands, and every depth with
signed, unsigned and bit 15. Seed 1 is 2,367 words in and 5,200 out.

Choices the model makes where psx-spx has no exact answer (all part of V1):

- AC dequantisation `(value * qt[k] * q + 4) >> 3` and each IDCT pass `(sum + 0FFFh) >> 13`,
  with arithmetic shifts where psx-spx writes divisions.
- The IDCT uses the scale table's upper 13 bits (`>> 3`), as psx-spx says the hardware does.
- Colour conversion with 12 fractional bits: 1.402, -0.3437, -0.7143 and 1.772 rounded to
  5743, -1408, -2926 and 7258, each product rounded, then clamped to -128..127.
- Monochrome Y wraps to signed 9 bits before the clamp (psx-spx's `y_to_mono`). Colour Y
  does not wrap: psx-spx only guesses that it might.

The encoder gives each block the finest scale, from the one asked for, at which every AC
value fits in 10 bits. Our first round trip used one scale for every block, and the circle's
edges came back wrong because their values were clipped. Film encoders choose the scale per
block for the same reason.

### Step 2: `ps1_mdec.sv` and its bench

- The registers and status above, the command decoder, the parameter count, and reset
  (MDEC1 bit 31) at any point in a command.
- The input FIFO and the data-in request (status bit 28, DMA0's DREQ). The output FIFO
  and the data-out request (bit 27, DMA1's DREQ).
- Run-length decode with dequantisation and zigzag, the two-pass IDCT on DSPs, the
  colour conversion, and the four output depths.
- `hvl/ps1_mdec_tb.sv` (`make mdec_smoke`): random tables and streams from step 1. Every
  depth, signed and unsigned, and bit 15, compared word for word with the model.
  Back-pressure on both FIFOs at random. Reset mid-command. Status read at every step.

**Done 2026-12-16.** `hdl/ps1_mdec.sv` and `hvl/ps1_mdec_tb.sv`. `make mdec_smoke` (part
of `make sim`) makes vectors for seeds 1, 2 and 3 with `ps1_mdec_ref.py vectors` and runs
the bench on each. All three match the model word for word, with nothing extra.

How the MDEC is built:

- **Input FIFO**, 32 words (64 since step 3, see there). Each word is marked as a command or a parameter when it is
  written, from the count of parameters still owed. So the decoder knows where a command
  ends without counting again, and the status count (bits 15-0) is the count at the
  write side.
- **Output FIFO**, 64 words. It is read by DMA1 or by a CPU read of MDEC0.
- **Run-length decode and dequantisation**, one halfword a clock, through a three-clock
  pipe (capture; multiply; round, clamp and write the coefficient). The IDCT waits for
  the pipe to empty. The first build did it all in one clock and left 1.5 ns of slack.
- **IDCT**, 8 multipliers: each clock gives one output of a pass (eight products and
  their sum), so a pass takes 64 clocks and two passes about 130.
- **Colour**, one pixel a clock, into a 16 x 16 macroblock buffer. Then the output is
  packed: 192 words a macroblock at 24-bit, 128 at 15-bit, 16 at 8-bit, 8 at 4-bit.

Results:

| Measure | Value |
|---|---|
| Speed (bench at full rate, seed 1) | About 225 clocks a block, about 1,350 a colour macroblock. The budget is 3,700 |
| Size (Vivado out of context, xc7z020-1) | 5,882 LUTs (612 as distributed RAM), 5,224 registers, 15 DSPs, no block RAM |
| Timing at 33.854 MHz | Setup slack +8.9 ns, hold +0.064 ns. The worst path is the IDCT's sum, chained through seven DSPs |

With the PS1 at 33,900 LUTs and 141 DSPs, the MDEC brings it to about 39,800 LUTs (75%)
and 156 DSPs. Most of the MDEC's LUTs are the coefficient and colour buffers held in
registers. If step 3 needs room, they can move to distributed RAM.

The bench:

- Directed checks first: status `80040000h` after reset, `90040000h` with both requests
  on and nothing to do; a decode of three words owes 2 (status low = 0002h) and is busy;
  three words of `FE00h` padding finish it with no output and the count at FFFFh; a
  reset in the middle of a decode returns the status to `80040000h`.
- Then the vectors: each input word goes at random through DMA0 or an MDEC0 write, each
  output word at random through DMA1 or an MDEC0 read, with random pauses on both sides.
  The status is read about one clock in ten and checked against the FIFOs' ports and the
  block field (0-5).
- `+FAST` runs the vectors at full rate to measure speed. The bench was checked to fail
  on one wrong expected word and on output beyond the expected words.

Choices made here (for VERIFY V4):

- **DREQ1** (bit 27) is set when 32 words wait, or when the output is not empty and the
  MDEC is idle. So the last part of a command is not left waiting.
- **The current-block field** reads 4 while Cr and monochrome blocks decode, and after
  reset.

### Step 3: the MDEC in the console

- `ps1.sv` decodes `1F801820h`-`1F801827h` to `ps1_mdec` (today the open-bus responder
  answers them).
- `ps1_dma` channels 0 and 1 get the MDEC's requests. Today they have no device: no
  DREQ, writes dropped, reads 0. Channel 0 is RAM to device, channel 1 device to RAM,
  both SyncMode 1 (blocks), as games use them.
- `sw/cpu/mdec_dma.S` plus `make mdec_system`: a MIPS program sets the tables, decodes
  four macroblocks through DMA0 and DMA1, uploads them to VRAM through DMA2, and checks
  RAM against the model.
- The trace suites (`cpu_trace`, `system_trace`, `ddr_trace`) still match. If the
  reference interpreter needs to know about the MDEC registers, it learns them here.

**Done 2026-12-16.** `ps1.sv` decodes `1F801820h`-`1F801827h` to `ps1_mdec`, and
`ps1_dma` channels 0 and 1 drive its two FIFO ports as channel 2 drives the GPU's.
`make mdec_system` (part of `make sim`) passes:

- `sw/tools/ps1_mdec_ref.py system` writes the program's data: the tables, a 32 x 32
  picture (four macroblocks), the model's output for it at 24-bit and at 15-bit, and the
  15-bit picture as VRAM should hold it.
- `sw/cpu/mdec_dma.S` copies the streams to RAM, resets the MDEC and writes the tables by
  CPU. It decodes at 24-bit with the command written by the CPU, and at 15-bit with the
  command at the head of the DMA0 buffer (games do both). Each time DMA1 is started
  first, then DMA0, both SyncMode 1 in blocks of 20h words. Both outputs match the model
  in RAM word for word. Then DMA2 uploads the four 15-bit macroblocks to VRAM, and
  GP0 C0h reads the 32 x 32 picture back, again matching. The status register is checked
  after reset, after the tables, after each command word and after each decode.
- The program was checked to fail on one wrong expected word.
- In the console, the two decodes keep the MDEC busy for 17,468 clocks. That is about
  2,200 clocks a macroblock, set by DMA0's RAM reads, not by the decoder.

`cpu_trace`, `system_trace` and `ddr_trace` still match. No trace program touches
the MDEC or channels 0 and 1 (the channel with no device is tested on channel 5), so the
reference interpreter did not need the MDEC.

The ZedBoard build with the MDEC meets timing: setup slack +2.296 ns (+1.071 before),
hold +0.021 ns, 40,326 LUTs (75.8%, from 63.8%), 156 DSPs (from 141), block RAM
unchanged at 137.5 tiles. It has not run on the board yet (step 4).

Two changes to `ps1_mdec` came out of this step:

- **An access acts once.** `ps1_cpu` holds an access until its acknowledgement (two
  cycles), like the other slaves expect. The step 2 MDEC acted on every cycle, so one
  CPU write would have been pushed twice and one MDEC0 read would have popped two words.
  It now acts on the first cycle only (`w_commit`), and the bench's CPU accesses last
  until the acknowledgement as the CPU's do.
- **No deadlock between DMA0 and DMA1.** `ps1_dma` holds the bus for a whole block of
  32 words. If DMA0 started a block with less room than that, it could wait on a full
  input FIFO while the decoder waits on a full output FIFO, and DMA1 would never get the
  bus to empty it. The input FIFO is now 64 words, and DREQ0 asks for a block only when
  32 words fit. The bench checks DREQ0 against the FIFO's fill on every status read.

### Step 4: on the board

- Rebuild the ZedBoard PS1, check timing and resources, and update the board README.
- Run `Silent Hill` from the card. The Konami logo and the opening should show, without
  sound (that comes with XA-ADPCM, below).
- Measure the film's frame rate with the webcam against a PS1's 15 or 30 frames a
  second. If the CPU is the bottleneck, open an issue for it, not part of this plan.
- Expect the picture to still be damaged by the 256-row VRAM (next section).

**Done 2026-12-16.** On the board, with the SCPH-5501 BIOS and `Silent Hill` from the SD
card, watched through the webcam:

- **First run: the film decodes, but shows as speckle.** After the warning screen the
  shapes of the opening film appeared, moving, with dark areas clean but every bright
  area covered in pink and green speckle. Films display VRAM in 24-bit colour mode
  (GP1(08h) bit 4), and the scan-out showed that mode as 15-bit pixels. Three bytes a
  pixel read as two-byte pixels keep the picture's shape but scramble its colours. So the
  MDEC was decoding, and the display was wrong.
- **The fix: 24-bit display in `ps1_gpu_scanout`.** Pixel n of a line is the bytes at
  3n, 3n+1 and 3n+2 from the display start, two halfwords. In the modes up to 368 wide a
  VRAM pixel lasts two VGA clocks, one read for each halfword. (The 512 and 640 wide
  modes have one clock a pixel, too few for 1.5 reads a pixel; they still show 15-bit
  pixels.) `make scanout_smoke` (new, in `make sim`) checks 24-bit and 15-bit lines
  against a VRAM model, including a display start that wraps.
- **A build problem on the way.** The first build with the new scan-out failed Vivado's
  DRC REQP-1962: on three cascaded RAMB36 pairs of VRAM, address bit 15 was driven by
  different signals. `ps1_vram` now sets `cascade_height = 1`. The tile count is the
  same; Vivado picks the halves with a LUT multiplexer instead. Timing: setup slack
  +1.733 ns, hold +0.019 ns; 40,971 LUTs (77%), 156 DSPs, 137.5 block RAM tiles.
- **Second run: the film plays.** From about 70 s after programming: the opening quote,
  then the opening film in natural colour (faces, a motorcycle, a house under a purple
  sky), silent. After it the game goes on to its 3D scenes, damaged by the 256 VRAM rows
  as expected.
- **Frame rate: about 4 a second.** A webcam recording at 21.1 frames a second saw the
  picture change every 4.9 frames, about 4.3 times a second, where a PS1 shows 15. The
  film keeps its length, so the game drops frames to keep up with the disc. The MDEC
  needs about 20 ms a frame. The likely limit is the CPU's Huffman decode, with every
  data access its own DDR transaction: `FEAT-087` (GitHub #256). Fixed 2026-12-17: the
  film now plays at its full 15 ([PS1_FILM_SPEED_PLAN.md](PS1_FILM_SPEED_PLAN.md)).

### Step 5: done

- Update Gate 10 and the PS1 docs, close `FEAT-085`, and record the CHANGELOG row.

**Done 2026-12-16** (CHANGELOG 4.70). `FEAT-085` is closed. What is left goes to
`FEAT-087` (speed), XA-ADPCM and 512 VRAM rows (below), and the open VERIFY items.

## After the MDEC

Two more blocks stand between `Silent Hill` and its title screen working properly. Each
gets its own plan when this one is done:

- **XA-ADPCM** (Gate 8): the films' sound, and much of many games' music. (Done in
  simulation since CHANGELOG 5.20: see [PS1_HARDWARE.md](PS1_HARDWARE.md#the-cd-rom-drive).)
  `ps1_cdrom` dropped real-time audio sectors then. It needed Setfilter and Setmode's XA bits, the
  ADPCM decode (4-bit samples, mono or stereo, 37.8 or 18.9 kHz), and a resampler to the
  SPU's 44.1 kHz CD input.
- **VRAM at 1024 x 512:** the ZedBoard build keeps 256 rows (128 block RAMs), and rows
  wrap. That causes the doubled logos and the speckled textures seen on 2026-12-16.
  Moving VRAM to the DDR, with the GPU drawing and the scan-out reading through caches,
  frees 128 block RAMs.

## Decisions marked VERIFY

| ID | Decision | How to settle it |
|---|---|---|
| V1 | The exact rounding and clamping of dequantisation and of each IDCT pass | psx-spx gives the algorithm. Compare with an emulator's MDEC output for the same blocks, read only to check, never copied |
| V2 | How fast the MDEC has to be | Games time films by the CD's sector rate, not the MDEC. Build to the budget above, then check that a game doesn't depend on a slower MDEC |
| V3 | The byte order of 24-bit output across words, and the pixel order inside a macroblock | Settled on the board (step 4): `Silent Hill`'s film shows in natural colour, with no misplaced blocks |
| V4 | The status register's current-block field during monochrome decode, and its value after reset (psx-spx gives `80040000h`) | psx-spx; the bench checks it |
| V5 | Whether games read MDEC0 by CPU (not DMA), and what they expect then | Look at what `Silent Hill` does on the board (step 4) |
