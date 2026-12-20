# Saturn Gate 5: VDP2 scroll planes

`FEAT-082`, Gate 5 of [`SS_GATES.md`](SS_GATES.md#gate-5). Author: Kyle D. Gilsdorf.
**Status (2026-12-20): the checks of all seven steps pass, in simulation and on the board. Open: the
[choices marked VERIFY](#decisions-marked-verify), which need a working Saturn.**

Gate 3 left VDP2 as a register file with its display timing: V-blank and H-blank reach
the SCU, VRAM and colour RAM read 0, and there is no picture. Gate 5 gives it the two
memories, the four normal scroll planes NBG0-NBG3, priority, the back screen and a video
output, and puts the first Saturn picture on a monitor.

Sources:
- **Sega's VDP2 User's Manual (1997)**, read from the HTML copy at infochunk.com
  (`segahtml_en/hard/vdp2`), machine translated. Chapters 2-5, 7.2, 10, 11.1, 12.1 and
  13 cover this gate. Many of its figures are images. It is Sega's copyright: kept on disk for
  reading, never committed.
- **The BIOS:** the user's dump, to see [which VDP2 features it uses](#what-the-us-bios-uses)
  and for one frame of its picture. Neither it nor the picture is committed.
- **No emulator or SDK source** ([the evidence rule](SS_GATES.md#what-counts-as-evidence)).

## Decisions

All four confirmed by the user on 2026-12-19.

1. **The VRAM cycle patterns decide which fetches happen from the start,
   not in Gate 8.** During the picture, eight registers (CYCA0L-CYCB1U) give each
   VRAM bank a list of eight slots, and each slot names one access: a plane's pattern
   name, a plane's character data, or the CPU. With a fetch engine that simply reads
   whatever it needs, a program that sets its patterns wrongly, or on purpose leaves a
   plane without slots, shows a different picture from the console's, and Gate 8 would
   have to replace the engine. One access a bank in each slot is also the smaller
   hardware. The cost is a more complex Gate 5: every test must set legal patterns.
   The same slots say when the CPU and the SCU's DMA may use VRAM during the picture,
   so a CPU access waits for its slot as the manual says.
2. **Zoom and the 24-bit RGB colours are added to this gate.** The gate
   list named neither zoom (NBG0 and NBG1, magnified, or reduced to a half or a quarter)
   nor 16.77 million colours anywhere. Both are inside the same address and fetch
   logic, so adding them later would reopen it. Vertical cell scroll, mosaic,
   special priority and windows stay in Gate 8.
3. **The board's picture goes to the VGA port first, and the Sipeed DVI
   in JD waits for Gate 11.** The MD, Neo Geo, SNES and PS1 builds all use VGA, so the
   line doubler has models to follow and the monitor is already there. VGA has 4 bits a
   colour on this board: the simulation checks all 24 bits, the monitor shows the top
   12. DVI shows all 24 but needs its own bit clock, at a line rate and pixel clock
   that a monitor may not accept.
4. **Line scroll, the ordinary colour calculation and the colour offset move here from
   Gate 8.** The BIOS's own picture uses all three ([below](#what-the-us-bios-uses)),
   and this gate closes only when the BIOS frame matches. The other choice is to switch
   them off in both the model and the RTL for that frame: the check would pass, but the
   board would show the logo without its fade and its blend. They become step 5. Vertical
   cell scroll, the line colour screen, extended colour calculation, blur and the special
   modes stay in Gate 8.

## What the design rests on

**One VRAM access a bank a dot.** The manual's access counts (tables 3.2 and 3.3) fit
only one size: a 16-colour plane needs one character access for eight dots, which is 32
bits, and a 24-bit plane needs eight. So a slot is one dot long and moves 32 bits from
each bank. Our fabric clock gives 8 or more clocks to a dot, so the block RAMs have time
to spare and the slots are there for correctness, not for speed.

**Block RAM is the scarce resource.**

| Memory | Form | Block RAM tiles |
| --- | --- | --- |
| VRAM | Four banks of 32K x 32, each 32 tiles wide one bit a tile: no output multiplexer | 128 |
| Colour RAM | 1K x 32, one port for the picture, one for the CPU | 1 |
| VGA line doubler | Two lines of 352 x 12 bits | 0.5 |
| In use today | | 1.5 |
| **Total** | of 140 | **131** |

That leaves 9 tiles for VDP1's caches, the SCSP, the CD block and the caches' planned move
out of LUTs. Logic today is 26,595 of 53,200 LUTs, and the
[budget](SS_SCOPE.md#fit-checkpoints) gives the whole VDP2 10,000-18,000.

**The limits on the planes** (chapters 4.5 and 5.2) are part of the behaviour: NBG2 and
NBG3 have only the cell format with 16 or 256 colours and whole-dot scroll; NBG0 at 24 bits
turns the other three off; deep colours or a strong reduction on NBG0 or NBG1 turn off NBG2 or
NBG3.

### What the US BIOS uses

From a simulation of the whole console (2026-12-19) that logged BIOS 1.01a's writes to VDP2.
VRAM still reads 0 in that design, so a BIOS that reads it back may behave a little
differently. At V-blanks 125 and 150, with the display on (320 x 224, colour RAM mode 0, both
VRAM halves split into banks):

| Part | Use | Gate in the first list |
| --- | --- | --- |
| NBG0, NBG1 | 512 x 256 bitmaps in 256 colours, in A0 and A1 | 5 |
| NBG2 | 2x2 cell characters in 256 colours, 1-word pattern names | 5 |
| Back screen | One colour (black), from the last word of VRAM | 5 |
| Line scroll | NBG0 and NBG1: X, Y and zoom on every line. In this frame the table (at H'60000) holds plain values: line n shows row n at normal size | 8 |
| Colour calculation | NBG1 blended by a ratio (CCCTL = H'0002, CCRNA = H'0800) | 8 |
| Colour offset | All planes, the same amount on red, green and blue: -255 at V-blank 125, -55 at 150, a fade in from black | 8 |

Its cycle patterns agree with the reading of the access counts above: each 256-colour plane
has two character slots (CYCA0L = H'44FF, CYCA1L = H'55FF), and NBG2 one pattern name slot and
two character slots (CYCB0L = H'2F66).

The fade ends by V-blank 175, and the states saved at V-blanks 175, 200 and 225 (the last)
are the same, so **V-blank 200 is the fixed frame** of step 6. In it the line scroll
table is still plain and the offset is 0; only the colour calculation changes what is seen.
VDP1's picture (the sprite layer) is Gate 6's, and is left out of both pictures.

## The steps

Each step ends with its own bench passing, the earlier ones still passing, and the docs
updated.

### Step 1: the reference model

- **`sw/tools/vdp2_ref.py`**, from the manual alone: registers, colour RAM and VRAM in,
  a picture out (PPM). It works out each dot from its coordinates, as the manual's
  formulas do, not slot by slot as the RTL will, so that the two don't share a mistake.
- **The cycle patterns** are a rule in the model: a plane is drawn only where its patterns
  give it enough reads of the bank that holds its data. It reports the rules a state
  breaks, table 3.4's slot order among them (decision A).
- **The state file** is the 512-byte register area, the 4 KB colour RAM and the 512 KB VRAM,
  plus a list of register writes with their lines, for scroll changed in mid-picture.
- **Check `make vdp2_ref`:** small scenes whose dots are worked out by hand: every
  pattern name layout (figure 4.10), page, plane and map arrangement, each bitmap size
  and colour depth, flips, wrap-around, zoom, priority ties, transparent dots, the back
  screen. Planted bugs, each caught.

**Done (2026-12-19).** `sw/tools/vdp2_ref.py`, checked by `make vdp2_ref`
(`vdp2_ref_test.py`, 279 checks, all passing):
- It already covers step 5's line scroll, colour calculation and colour offset. Features of
  later gates are reported, not drawn.
- **45 planted bugs, 44 caught.** The other one cannot change a picture (a mask on Y
  that the plane number repeats). The first run missed five more, each a missing check, now
  added.
- **The BIOS's frame:** from the state saved at V-blank 200 the model draws the US BIOS's
  language screen, legible and complete, its background blended. No expected picture went
  into that, so it supports the reading of bitmaps, 2x2 characters, palettes, priority
  and the ratio.
- **The BIOS breaks table 3.4:** NBG2's pattern name is read in T0 and its character data in
  T2 and T3, and the table does not allow T3 after T0.

### Step 2: VRAM and colour RAM, and a trial build

- **VRAM** in four banks with byte writes, for the CPU, the SCU's DMA and its DSP.
  Outside the picture, or with DISP = 0, an access goes at once; during it, it waits for a
  CPU slot (3.3).
- **Colour RAM** modes 0-2, with mode 0's copy of the first half into the second.
- **Bench `ss_vdp2_mem_tb`:** random accesses of every size against a copy kept by the
  bench, in and out of the picture, with random patterns; each wait checked against the
  slots.
- **`sw/cpu/devregs.S` and `scu.S`** also move data to and from VDP2 memory. (The SCU's DMA
  can only write to it: a DMA read from VDP2 is illegal, Gate 4's decision G.)
- **A ZedBoard build straight away.** The memories take the block RAM from 1.5 tiles
  to about 130, across the whole chip. If the SH-2s no longer meet timing around
  them, this is the cheapest place to learn it.

**In RTL (2026-12-19).** `ss_vdp2_mem` holds both memories; `ss_vdp2` works out the slots:
- **VRAM** moves 16 bits at a time: one word a clock outside the picture's reads, one a
  dot in a CPU slot during them. The picture's reads run from 24 dots before each shown line to its
  last dot, so most of H-blank is free whatever the patterns say.
- **The CPU's slots:** for a half that is not split, commands E and F; for a split
  half, E in both banks. A read for a plane that is off, or that the plane limits turn
  off, counts as E.
- **`ss_vdp2_mem_tb`** (in `verilator_all`): random traffic in 24 settings, each plane
  limit among them, against its own copy and its own slot list.
  **18 planted bugs, 17 caught**; the other changes nothing (it writes the same word twice).
- **`scu.S`** sends the pattern by DMA to VRAM and colour RAM with the picture on and one slot
  in eight free; **`devregs.S`** reads and writes both with no slot free at all.
- **The US BIOS** loads VRAM with the picture on, so its writes now wait for slots: the load is
  done by V-blank 150, where it was done by 125. At V-blank 210 all 131,072 longwords of VRAM
  hold what it wrote, and colour RAM holds its 68 longwords with mode 0's copy of them in the
  second half. VDP2's state at V-blank 200 is the one step 1 drew.
- **The ZedBoard build fits and meets timing** (run on the board with steps 3 and 4):

| | Before | With VDP2's memories |
| --- | --- | --- |
| Block RAM tiles, of 140 | 1.5 | 130.5 |
| LUTs, of 53,200 | 26,595 | 26,787 |
| Registers | 9,090 | 9,552 |
| Setup slack | +0.369 ns | +0.371 ns |
| Hold slack | +0.056 ns | +0.033 ns |

The worst path is still outside VDP2: the master SH-2 into `ss_cbus`'s busy flag. The line
doubler (step 7) adds half a tile, for 131.

### Step 3: the picture, with cell planes

- **The dot pipeline:** back screen, NBG0-NBG3 in cell format with 16 and 256 colours,
  scroll, priority, the colour RAM read, then RGB with sync and DE.
- **The fetch engine:** the slots of decision 1; 1- and 2-word pattern names with both
  supplement modes; 1x1 and 2x2 cell characters; flips; plane sizes and maps.
- **Bench `ss_vdp2_tb`:** whole frames against `vdp2_ref.py`, pixel for pixel, in 320
  and 352 x 224 and 240: the scenes of step 1, then random states with legal patterns.
  The clock enable also comes on random clocks.

**In RTL (2026-12-19), with step 4's formats**, as one engine serves both.
`ss_vdp2_scroll` is one set of hardware that takes the four VRAM banks and the four planes in
turn, a clock each, since a dot has at least 8 fabric clocks:
- **The unit is eight dots of a line**, in any format. Its pattern name is read in one
  cycle of eight slots, its character data in the next, and it is ready to show in the third,
  so **the order of the slots in a cycle never matters**: the BIOS's order, which breaks
  table 3.4, needs nothing special. The 24 dots of reading before a line are these three cycles.
- **Reductions** read two or four such units a cycle. A magnified plane skips a cycle when it is
  far enough ahead.
- **Too few reads:** a bank without all the reads a plane needs gives that plane
  nothing, as in the model.
- **A line's settings:** scroll, zoom and the back colour are taken 32 dots before its first dot.
- **`make vdp2_scenes`** (`vdp2_scenes.py`, `ss_vdp2_tb`): 190 states from step 1's hand-made checks and
  120 random ones, a third of them with registers rewritten between lines, all match the
  model dot for dot: 310 frames, 23 million dots. 32 planted bugs, 30 caught; the other two
  change nothing (a map bit that a narrow plane never uses; a character number bit beyond
  512 KB).
- **`ss_tb`** used to demand no pixels at all; it now wants one black pixel a dot clock
  while the display is off.
- **The ZedBoard build** (2026-12-19): 28,021 LUTs, 1,234 more than with the memories alone; the
  block RAM stays at 130.5 tiles; timing is met with +0.662 ns setup and +0.026 ns hold slack.
- **On the board** (2026-12-19): the dual test, `scu.S` and `devregs.S` pass, so VDP2's memories
  work from the CPU and by DMA on the hardware, and the US BIOS runs its frame loop at 59.78
  V-blanks a second with no DDR error. The picture itself was not seen: it reaches the
  VGA port in step 7.

### Step 4: bitmaps, deeper colours and zoom

- **Bitmaps** on NBG0 and NBG1 in the four sizes; 2048 colours, 32768 and 16.77 million;
  zoom with its fraction bits, up to the quarter reduction and the planes it turns off.
- **The same bench**, extended to every mode, with a table of the modes covered.

**In RTL (2026-12-19)**, in step 3's engine and bench. `make vdp2_scenes` prints how many of its
random scenes cover each colour depth, reduction, bitmap size and pattern name layout.

### Step 5: line scroll, colour calculation and colour offset

- **Line scroll** on NBG0 and NBG1: X, Y and horizontal zoom from a table, every 1, 2,
  4 or 8 lines (5.3), read before each line.
- **Colour calculation** of the top two dots, by ratio or by adding (12.1): a second
  priority result and a second colour RAM read a dot, for which the fabric clock has
  time. **Colour offset** A and B, with the result clipped to 0-255 (chapter 13).
- **The same bench and model**, extended.

**In RTL (2026-12-19)**, in `ss_vdp2_scroll`:
- **Line scroll:** the tables and the back colour are read in the free dots between the line's
  preparation, 32 dots before it, and its first fetch, 24 before.
- **Colour calculation:** the highest two dots are kept, and colour RAM is read for both in
  the same dot. The colour offset comes after it, and applies to the back screen too when
  the display is off and that screen is shown.
- **`make vdp2_scenes`** now has 218 hand-made and 120 random scenes, every mix of line scroll
  settings and intervals among them. All match the model dot for dot. 26 planted
  bugs, all caught, one of them only after adding scenes with the display off, the back
  screen shown and a colour offset.
- **The BIOS's language screen:** with `VDP2_STATE=<file>`, the state saved at V-blank 200 is drawn
  too, and the RTL's frame equals the model's. The state is the BIOS's and is not stored here.
- **A fault of step 4 put right:** the vertical zoom's product was computed inside a size
  cast, which the language evaluates at its inputs' width. Verilator kept the high
  bits; synthesis may not have. It is now widened first.
- **Size:** VDP2 synthesised alone is 2,584 LUTs (1,910 before this step) with 6.0 ns to
  spare before place and route. The ZedBoard build with it is still to come, with step 7's
  VGA output.

### Step 6: programs and the BIOS on the whole console

- **`make vdp2_frames`:** a program of our own (`sw/cpu/vdp2.S`) runs on the SH-2 and sets up
  four pictures as software does (the CPU and the SCU's DMA load VRAM, the V-blank
  interrupt switches the display on), and the frames must equal the model's.
- **`make bios_check`** saves VDP2's state at V-blank 200; the RTL's frame must equal
  the model's picture of that state. Anything in that state that belongs to a later
  gate is left out of both pictures and listed.

**In simulation (2026-12-19):**
- **`make vdp2_frames`:** all four frames equal the model's, dot for dot. `vdp2_frames.py` works out
  what VDP2 must hold from the program's own tables, not from the RTL, so a lost write
  would show. It also checks that each picture obeys the manual and shows no
  memory that the program leaves alone. `vdp2_scenes` remains the check of every mode.

| Picture | What it uses | CRC-32 of its R, G, B bytes |
| --- | --- | --- |
| 1 | NBG0 in 16 and NBG1 in 256 colours, cells, scroll, priority | A3E362F2 |
| 2 | NBG0 a 256-colour bitmap loaded by DMA, magnified, line scroll; NBG2 blended by ratio | C2B50F87 |
| 3 | 240 lines; NBG0 a 32768-colour bitmap, NBG1 added to it | E391BE42 |
| 4 | NBG0-NBG3 in 16 colours with a colour offset | 905E4362 |

- **`make bios_check`** now runs to V-blank 200 (`SS_BIOS_VB`), and `vdp2_ref.py --check` compares.
  The US BIOS's language screen equals the model's picture of its state, CRC-32 1F3E83FB.
  Its state uses nothing of a later gate. It does break table 3.4 for NBG2 (decision A
  [below](#decisions-marked-verify)).

### Step 7: the board

- **`ss_vga_doubler`:** each line is stored and shown twice, about 31.4 kHz and 60 Hz,
  in both dot clocks. A console line is 3,640 or 3,641 fabric clocks, so a VGA line is 1,820,
  and 526 lines make a frame. The vertical sync starts 8 lines earlier than before in the
  224-line modes, at line 237, to centre the picture. `make vga_sim` passes in all four modes.
- **A frame checksum:** `ss_zed_core` keeps the CRC-32 of every frame VDP2 sends, read over
  JTAG by `make read`, so the board's pictures can be compared with the model's exactly
  without a camera. `SS_TEST=vdp2` does so for step 6's four.
- **Build** (2026-12-19): timing met at 57.23 MHz, +0.991 ns setup and +0.046 ns hold slack; 29,187
  LUTs (55 %), 11,264 registers, 131 block RAM tiles, 13 DSPs.
- **Run on the board** (2026-12-19): step 6's four pictures have the model's CRC-32s, and so
  does the US BIOS's language screen (1F3E83FB, the same at frames 960, 1,194 and 1,405). The
  dual test and `scu.S` pass, with no DDR error. The checksum is taken before the line
  doubler; after it, webcam photos of the VGA monitor (2026-12-20) show the language screen steady
  and complete. Its dark green panel can't be judged from the photos, as the webcam sees
  the monitor's upper part too dark; white text shows that the green signal works. The BIOS
  had run 11.5 hours by then, 2.5 million frames, with the same checksum and no DDR error.
- **On the board**, when the user gives it: the test programs' pictures, read back or
  photographed against the model's; then the US BIOS's picture. The dual test and
  `scu.S` still pass.

## Decisions marked VERIFY

Choices the manual leaves open. Only a working Saturn can settle them (the user's does
not power on), so if a game's picture is wrong, suspect these first. Each step adds its own.

- **A. Patterns that break the rules.** The manual says only that the display is not
  correct. Here a plane is transparent where the bank that holds its pattern name or
  character data gives it fewer reads than tables 3.2 and 3.3 ask. The order of the slots
  (table 3.4) has no effect, because the BIOS itself breaks it for a plane it shows.
- **B. When a register write shows.** The manual allows scroll and zoom to change during
  H-blank. Here scroll, zoom and the back colour are taken once a line, 32 dots before
  its first dot. Every other register acts at once, so one written in mid-line changes the
  rest of that line; the model changes them only between lines.
- **C. The CPU's wait during the picture.** The manual gives the slots, and says writes
  do not wait for up to two words, but not the cost in clocks. Here the two-word buffer
  is modelled, every access is counted in 16-bit words, one to a slot, and a read waits
  for the buffer to empty; exact clocks are Gate 13's. H-blank counts as outside the
  display period but for the 24 dots before each line.
- **D. Colour RAM during the picture.** The manual names no slots for it. Here the CPU has
  its own port and never disturbs the picture.
- **E. Where V-blank-out falls.** The manual puts it a little before the first line; today
  it is at the start of line 0 ([Gate 4](SS_GATE4.md#step-2-timers-0-and-1)). It stays
  there unless the manual's timing figures settle it.
- **F. Write-only registers read back** what was written, as in Gate 4.
- **G. VRAMSZ = 1** (8 Mbit) on a console with 4 Mbit: the address's top bit is ignored.
- **H. Rounding in the colour calculation.** Both products are added and the sum divided
  by 32, rounded down. The manual gives only the ratio.
- **I. The colour RAM address offset** wraps at 2,048 entries.
- **J. Line scroll with an interval over one line** adds the Y step for each line since the
  table was read. At the quarter reduction, the lower half of the map takes NBG2's or NBG3's
  map offset as well as its map registers.
- **K. Y from the line number.** Y is the scroll plus the step times the line, with the
  registers as they stand at that line, as the manual's formula has it; a chip that adds
  the step line by line would differ when they change in mid-picture.
- **L. Command F in a split half.** The manual says a half that is not split treats F ("do not
  access") as a CPU slot, and asks for E in both banks' registers when it is split. So F gives
  the CPU nothing there. The BIOS uses such patterns once its picture is loaded.
