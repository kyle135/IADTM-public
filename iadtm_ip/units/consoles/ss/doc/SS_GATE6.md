# Saturn Gate 6: VDP1 and the sprite layer

`FEAT-082`, Gate 6 of [`SS_GATES.md`](SS_GATES.md#gate-6). Author: Kyle D. Gilsdorf.
**Status: the plan and its four decisions are confirmed (2026-12-20). Step 1, the reference model, passes its checks. No RTL yet.**

Today `ss_vdp1` has its registers and passes the CPU's accesses to its memory, but a draw
ends as it starts and nothing is drawn. Gate 6 makes it draw into its two framebuffers, and
makes VDP2 show the finished one as its sprite layer.

Sources:
- **Sega's VDP1 User's Manual (1997)**, the HTML copy at infochunk.com
  (`segahtml_en/hard/vdp1`), machine translated, with its figures. Chapter 9 of the VDP2 manual
  covers the sprite layer. Both are Sega's copyright: kept on disk for reading, never committed.
- **The BIOS:** the user's dump, for what it asks of VDP1 ([below](#what-the-us-bios-uses)).
- **No emulator or SDK source** ([the evidence rule](SS_GATES.md#what-counts-as-evidence)).

## Decisions

Confirmed by the user on 2026-12-20.

1. **Where the manual doesn't say which dots a line draws, its figures decide, then the simplest
   rule that fits them.** The text describes shapes, not the arithmetic. Four figures
   do show single dots, and they settle much of it ([below](#what-the-figures-settle)). What
   they leave open is marked VERIFY, as a working Saturn is needed to settle it. The risk is
   single dots along slanted edges, not shapes or colours.
2. **VDP1 gets its own DDR port (HP1), as the [memory plan](SS_SCOPE.md#4-memory-plan-zedboard)
   says.** Its VRAM and framebuffers stay in DDR: the two framebuffers alone would need 128 block
   RAM tiles, and 9 are free. The CPUs keep HP0, so drawing doesn't slow them.
3. **Drawing runs as fast as the memory allows, not at the console's pace.** The manual gives
   one dot a clock at 28 MHz, and about six times longer where the framebuffer is read
   back, but not the rest (table reads, edges, refresh). So this gate checks what is drawn, and
   Gate 13 when. The risk: a game that counts on a draw being cut off, or that waits
   a fixed time instead of for the end, may behave differently until then.
4. **Three display features wait for Gate 8, where VDP2 gets what they need:** the rotated
   framebuffer (TVM = 2 and 3), which reads VDP2's rotation tables; the high-resolution and
   31 kHz pictures; and shadows and the sprite window. Drawing in 8 bits a dot and on
   alternate lines (DIE) is VDP1's own work and stays here, checked in the framebuffer.

## What the figures settle

| Figure | Shows | Rule |
| --- | --- | --- |
| 6.5 | Which dots of an 8-dot row are drawn at 3/8 to 10/8 size, with and without high speed shrink | Drawing n dots from w: for n <= w, dot i takes floor((2i + 1)w / 2n); for n > w, i(w - 1)/(n - 1) to the nearest, ties down. High speed shrink applies the same rules to the w/2 even or odd dots. **All 13 rows that need a rule match** |
| 1.6 | The dot that fills the hole at each diagonal step, in all eight directions | From (x, y) to (x', y'): the filler is at (x', y) when x and y move the same way (both up or both down), and at (x, y') when they don't. It copies the new dot's colour |
| 6.9 | A 45 degree line and polyline on odd coordinates, of which a mesh draws nothing | Lines and polylines have no fillers: a filler would fall on an even dot and be drawn. Only polygons and sprites have them, as chapter 1.1 says |
| 6.8 | A rotated quad, dot by dot | Lines stepped evenly along both edges, with those fillers, give 82 of its 85 dots and no others. The three missing, (2,5), (3,4) and (4,B), lie just outside two of its edges. No even stepping gets closer ([step 1](#step-1-the-reference-model)) |

The end code figure (6.10) and the zoom point figures (6.2 and 6.3) are exact too, and become tests.

## What the US BIOS uses

From a simulation of the whole console (2026-12-20) that logged BIOS 1.01a's writes to VDP1 and
saved its VRAM every 50 V-blanks, up to V-blank 250. A draw takes no time in that design.

- **At V-blanks 47 and 115 it sets the registers:** TVMR = 0 and FBCR = 0 (16 bits a dot, a
  change every frame), PTMR = 2 (draw at each change), EWDR = 0 (erase to transparent),
  EWLR = 0, EWRR = H'50DF or H'50E0 (the whole 320 x 224 picture).
- **From V-blank 115** the command table only sets the system clipping (319, 223) and the local
  coordinates (0, 0), and ends.
- **From V-blank 171** it is written again every frame, with one polygon added: (48, 40) to (96, 56),
  CMDPMOD = H'00C0 (one colour, replace), the highlight behind the chosen language. Its colour
  changes as it goes: H'A10E at V-blank 200, H'A109 at 250, both dull reds.
- **VDP2 shows it between NBG0 and NBG1:** SPCTL = H'0020 (type 0, RGB and palette mixed) and
  PRISA = H'0005, so RGB dots have priority 5, with NBG0 at 6 and NBG1 at 4.

So **V-blank 200 is this gate's BIOS frame** too, and Gate 5's picture of it lacked the highlight.
It uses only one corner of VDP1. Sprites, slanted edges and colour calculation rest on our own scenes.

## What the design rests on

**The memory's speed.** VDP1 draws one dot in two of our 57.23 MHz clocks at the console's pace.

| Access | Form | Need |
| --- | --- | --- |
| Character data | Each drawn line reads one row of the character, at most 504 dots of 16 bits: a burst into a row buffer | One burst a line, skipped if the row is the same |
| Drawn dots | Gathered into 64-bit writes while they fall in the same one, sent without waiting for the answer | At worst, on a steep line, a write a dot |
| Dots read back (shadow, half-transparency, MSB on) | Read ahead along the line, then written | The console is six times slower here too |
| Display | A line read ahead into a line buffer, 88 beats of 64 bits for 352 dots | 88 of a line's 3,640 clocks |
| Erase | The line just shown is overwritten, as many beats again | The same |

The port carries a beat a clock at best, and a read takes about 14 clocks to start on this board
([measured](../../../../../iadtm_fpga/xilinx/qmtech_xc7k325t/ss/doc/SS_ZEDBOARD.md#the-hp0-latency-probe)
on HP0 and HP1, each alone).

**Order.** Nothing orders HP0 against HP1, so everything in VDP1's memory goes through HP1, the
CPU's accesses too. HP1 doesn't order its reads against its writes either: `ss_v1_axi` holds a read
until the writes to any of the words it reads have been answered (until step 5: to the same half, VRAM or
framebuffers). A draw started after the CPU's last write therefore sees it.

**Block RAM:** about one tile (the row buffer and the sprite line buffers), from 131 of 140 to
132. **Logic:** 29,187 LUTs today; the [budget](SS_SCOPE.md#5-fit-budget-estimate)
gives VDP1 6,000-10,000. This gate ends with fit checkpoint 2.

## The steps

Each step ends with its own bench passing, the earlier ones still passing, and the docs updated.

### Step 1: the reference model

- **`sw/tools/vdp1_ref.py`**, from the manual alone: registers, VRAM and the
  framebuffer in, the framebuffer out. Python integers, dot by dot, with no regard to how the RTL fetches.
- **The three open dots of figure 6.8** first, as every quad rests on them.
- **`vdp2_ref.py` gains the sprite layer:** the 16 sprite types, the 8 priority and 8
  ratio registers, the four colour calculation conditions, RGB and palette dots mixed.
- **Check `make vdp1_ref`:** the manual's figures and tables as tests, scenes worked out by
  hand, and planted bugs, each caught.

**Done (2026-12-20).** `make vdp1_ref` passes its 268 checks, and `make vdp2_ref` its 584, of
which 305 are the sprite layer's:

- **From the figures:** every row of 6.5; the zoom point areas (6.2, 6.3); the fillers (1.6);
  the mesh (6.8, 6.9); all 8 rows of 6.10 (a) in both directions and four colour modes; tables 5.3 and 6.4.
- **Figure 6.8:** 82 of its 85 dots and none too many, with the corners at (1, 9), (5, 3), (14, 6) and
  (8, 12). No even stepping does better: a search of 400 million combinations (each
  corner up to 2 dots away, every order, four roundings for the lines and for the edges, with and without
  fillers along the edges) never came closer than 3 dots. The figure's left edge falls at 45 degrees for
  three rows and then turns, which no straight edge does. The rule stays, as VERIFY A.
- **By hand:** the table walk, flips and turns, each colour calculation, clipping, 8 bits a dot,
  double density, erase. For VDP2, every sprite type with every priority and ratio register.
- **36 planted bugs** (24 in VDP1's model, 12 in the sprite layer) are all caught.
- **The US BIOS's own data:** its command table and VDP2 state at V-blank 200, through both
  models, show the dull red highlight behind "English", under the text and over the panel. This
  was looked at, not compared: nothing outside the models says what it should be.

### Step 2: registers, frames and memory

- **The HP1 port**, and its latency measured on the board with the existing probe.
- **Frame control:** one-cycle and manual modes, erase during the display and during V-blank, the
  change of buffers; the CPU's window onto the buffer being drawn.
- **Drawing control:** PTMR, ENDR, CEF, BEF, LOPR and COPR with their real times, and the
  draw-end interrupt. This replaces Gate 3's decision J.
- **The command walk:** jump, call, return, skip and end, with the three commands that set
  clipping and local coordinates.

**Done (2026-12-20) in simulation; only the port's latency was measured on the board.** A drawing command still draws nothing, and takes no time.

- **Modules:** `ss_v1_axi` (the AXI master), `ss_vdp1_mem` (the port shared by the display, the CPU,
  the erase and the drawing, in that order), `ss_vdp1_erase`, `ss_vdp1_cmd` (the walk), and
  `ss_vdp1` with the registers and the frame control.
- **The change of buffers** comes just before the display starts, as chapter 2.1 says, not at the
  start of V-blank. It is one line early, so that VDP2 can read its first line ahead.
- **The erase** runs at the end of the field it belongs to, one line into V-blank, as fast as the memory
  takes it. The console erases while it displays, which nobody can see from outside. If it is late,
  the draw and the CPU's accesses to that framebuffer wait for it.
- **Check `make vdp1_scenes`:** 300 random command tables and 60 erases against `vdp1_ref.py`, with other
  CPU traffic, on a DDR model that gives no order between reads and writes; and directed tests
  of table 4.3's modes, PTM, ENDR, restarts, EDSR, LOPR, COPR, END on every clock around a change, and
  the device reset with reads on their way. At three memory speeds.
- **35 planted bugs** in copies of the RTL are all caught. The first round missed three, and the bench was
  tightened; a 36th changed nothing, because the logic it broke was redundant, and that logic is gone.
- **Size:** `ss_vdp1` 359 LUTs and `ss_v1_axi` 79, synthesised alone; no block RAM. Before the drawing.
- **HP1's latency on the board (2026-12-20)** is HP0's: 13 to 27 clocks to a read's first beat, 14 on
  average, and 8 for a write, with HP0 idle. The bench's first run uses these.
- **Open:** both ports busy at once, and the whole console on the board (step 7).

### Step 3: lines, polylines and polygons

- **The line and quad steppers**, the hole filler, system and user clipping, pre-clipping, mesh;
  one colour.
- **Bench `ss_vdp1_tb` and `make vdp1_scenes`:** command lists run in the RTL, and the whole
  framebuffer compared with the model's, word for word: hand-made, then random. Memory
  answers after random times.

**Done (2026-12-20) in simulation.** Lines, polylines and polygons come out of the RTL as out of the
model, byte for byte.

- **Modules:** `ss_vdp1_draw` (the corners, the quad's edges), `ss_vdp1_line` (the dots of a line) and
  `ss_vdp1_plot` (clipping, mesh, the dot's place, the writes). Each step of an edge or line is one addition
  and one comparison an axis; there is no division.
- **Dots that can't be seen** are partly passed over: a line wholly to one side of the system clipping area is not
  stepped, and a line ends once it has left the area for good.
- **Two things came early from step 5,** as they only concern a dot's place: 8-bit framebuffers and
  double density (DIE, DIL).
- **Check `make vdp1_scenes`:** 16 drawings with a purpose (figures 6.8 and 6.9, every direction, crossed and
  flat corners, all clipping modes, the ends of the coordinate range, each framebuffer shape) and 100
  at random, the whole framebuffer compared; draws cut off by a change and by ENDR, and started in a late erase.
- **Planted bugs:** 38 of 40 are caught. The other two can't show while a command has one colour, and
  step 4 does catch them: a line not turned round by pre-clipping, and an older dot winning over a newer one.
- **Speed:** a 320 x 224 polygon takes 72,700 clocks at the board's latency, about one a dot. The
  console needs two a dot.
- **Size:** `ss_vdp1` 1,420 LUTs, synthesised alone, 8.7 ns of 17.5 to spare.

### Step 4: sprites

- **Normal, scaled** (two corners and the nine zoom points) **and distorted sprites**; flips; the
  six colour modes; transparent dots, end codes, high speed shrink.

**Done (2026-12-20) in simulation.** All three kinds of sprite come out of the RTL as out of the model, byte
for byte. Colour calculation is still left out, as in step 3.

- **Modules:** `ss_vdp1_tex` (the pattern's data, its end codes, the colour look-up table, a dot's colour) and
  `ss_vdp1_pick` (which dot or row of the pattern a drawn one takes; one division of 9 clocks when the pattern
  shrinks, none when it grows). `ss_vdp1_draw` gained the zoom points and the pattern's row.
- **Pattern data** comes through a 4 KB cache, one block RAM, emptied at every command. The row is fetched
  whole and searched for its second end code before its first dot, 8 bytes a clock.
- **Check `make vdp1_scenes`:** now 138 drawings, 38 with a purpose (every colour mode, flip, zoom point and
  end code setting, rows of every length, the largest pattern) and 100 at random, at three memory speeds; and
  sprites cut off by a change with their reads on the way. A longer run had 400 at random.
- **Planted bugs:** 47 of 49 are caught, among them the two that step 3 left. The other two change nothing
  that is drawn. Five were first missed, and scenes were added for them.
- **Speed at the board's latency,** with the whole table: a 320 x 224 sprite of 16 bits a dot 95,500 clocks, 1.3 a dot;
  32 x 32 of 4 bits 1,790, 1.7 a dot; 16 x 16 662, 2.6; 8 x 8 326, 5.1. The console draws one dot
  in 2, so a picture of many small sprites may take longer here than there. Not yet measured with a game's table.
- **Size:** `ss_vdp1` 2,574 LUTs, 1 block RAM, 2 DSPs, synthesised alone, 6.3 ns of 17.5 to spare.

### Step 5: colour calculation

- **Gouraud shading, shadow, half-luminance, half-transparency** and their allowed
  combinations, MSB on.
- **8-bit framebuffers and double-density interlace**, in the framebuffer.

**Done (2026-12-20) in simulation.** Every colour calculation and MSB on come out of the RTL as out of the
model, byte for byte. The 8-bit framebuffers and double density had already come with step 3.

- **Modules:** `ss_vdp1_ramp` (a shade stepped from one end to the other, the three parts together, with one
  division of 5 clocks). `ss_vdp1_draw` reads the four shades and steps them down the edges A-D and B-C,
  `ss_vdp1_tex` along each line beside the dot, and `ss_vdp1_plot` does the calculation.
- **The dot already there:** shadow, half-transparency and MSB on need it. `ss_vdp1_plot` then reads the
  64 bits before it writes them, and merges each dot into what it read. Gouraud shading and half-luminance
  need only the dot itself and cost about nothing.
- **Order on the port:** `ss_v1_axi` now holds a read only for writes to its own words, no longer for every
  write to the framebuffers, as the plot reads the 64 bits beside those it has just written.
- **Check `make vdp1_scenes`:** now 149 drawings, 49 with a purpose. The new ones: every calculation on
  polygons, polylines and lines drawn twice over each other, with and without mesh, over dots with and
  without their MSB; Gouraud shades that clamp at both ends, edges shorter than the steps between their
  shades, lines turned round by pre-clipping; sprites in each colour mode with each calculation; MSB on
  and calculation in each framebuffer shape and double density. The 100 random drawings take random
  calculations, MSB on and Gouraud tables too; draws are cut off with reads on their way.
- **Planted bugs:** 39 of 40 are caught, among them four in `ss_v1_axi`'s new rule. The 40th takes away a gate
  on the texture reads' grant that turns out to be redundant, as their request is already held back.
- **Speed at the board's latency:** a 320 x 224 polygon with Gouraud shading 74,700 clocks, as without;
  with half-transparency 412,500, 5.8 a dot (591,700 before the change to `ss_v1_axi`). The console draws a
  dot in 2. Each 64 bits is read and waited for in turn; reading ahead along the line is left for later.
- **Size:** `ss_vdp1` 3,793 LUTs (2,574 after step 4; the three shade ramps 1,021 of them), 1 block RAM,
  2 DSPs, synthesised alone, 6.0 ns of 17.5 to spare.

### Step 6: VDP2's sprite layer

- **The line buffers and the sprite data** into `ss_vdp2_scroll`'s priority and colour
  calculation, against `vdp2_ref.py`, with every sprite type.

**Done (2026-12-20) in simulation.** VDP2 shows VDP1's framebuffer as its sprite layer. In every
scene, each dot comes out of the RTL as out of `vdp2_ref.py`.

- **The fetch, `ss_vdp1_disp`:** at the first dot of each line VDP2 asks for the next line. VDP1
  reads its 704 bytes from the framebuffer on display (6 bursts, 88 beats of 64 bits) into one half
  of a line buffer, one block RAM, while VDP2 shows the other half. It is the first client of
  `ss_vdp1_mem`. A line takes 108 clocks beside a running draw, 218 with slow memory, of the 3,640 a
  line lasts. The erase of the buffer on display starts a line into V-blank, after its last line
  has been fetched.
- **The sprite layer in `ss_vdp2_scroll`:** the 16 sprite types of figure 9.1 and RGB dots. A dot is
  transparent when it is 0, when its priority register holds 0, or when it is the normal shadow code
  (shadows are Gate 8). The sprite goes above planes of equal priority (table 11.1). Colour
  calculation follows SPCTL's condition, including the colour's MSB, with the ratio from CCRSA-CCRSD.
  The colour offset and the colour RAM offset CRAOFB apply too.
- **Check `make vdp2_scenes`** (now step 6): about 330 of its 562 scenes have sprites. The model's
  own sprite tests are each drawn as a whole frame, every type with every priority and ratio
  register. Random scenes draw framebuffers in TVM 0, 1, 3 and 4 with transparent areas, RGB and
  palette dots, shadow codes, and random sprite registers. The bench stands in for VDP1 with a line
  buffer that answers as `ss_vdp1_disp` does.
- **Check `make vdp1_scenes`:** the fetch itself, every dot of lines in each framebuffer shape while
  a draw runs, both halves, and a line asked for while another is still coming.
- **Planted bugs:** 35 of 39 are caught. The other four cannot change a picture. Two repeat what the
  line buffer already does for 8-bit dots. One compares the back screen's priority, which is 0.
  One is about dots outside the picture.
- **Size, each synthesised alone:** `ss_vdp1` 3,887 LUTs (3,793 after step 5), 2 block RAMs (the
  line buffer is the new one), 2 DSPs, 6.0 ns of 17.5 to spare. `ss_vdp2` 2,783 LUTs (2,584 after
  Gate 5), 129.5 block RAMs as before, 1 DSP, 4.6 ns to spare (6.0 before).
- **The BIOS (`make bios_check`):** VDP1's highlight on the language screen is now in the frame at
  V-blank 200. The frame matches `vdp2_ref.py` given the state and VDP1's framebuffer on display, with
  0 of 71,680 dots different (CRC-32 F1B01B06). Against the model without sprites, 615 dots differ:
  the highlight. The bench also saves `vdp1_fb.bin` and
  `vdp1_tvm.txt`.

### Step 7: the whole console and the board

- **Programs of our own** on the SH-2, as in Gate 5: pictures against both models, and the
  frame's CRC-32 on the board.
- **The BIOS:** a frame in which it draws with VDP1, against both models' picture of its state.
- **The build:** timing met, and fit checkpoint 2 recorded in [SS_SCOPE.md](SS_SCOPE.md#fit-checkpoints).

**In simulation, built and on the board (2026-12-21 and 22).** Both checks pass, the ZedBoard image
meets timing, and the board shows the models' frames.

- **`sw/cpu/vdp1.S` (`make vdp1_frames`):** four pictures from the master, as `vdp2.S` makes
  for Gate 5. For each one, VDP1 stops drawing and the display goes off. The CPU fills VRAM, colour
  RAM and VDP1's VRAM with patterns, and the SCU's DMA copies the command tables, gouraud tables
  and look-up tables from WRAM-H into VDP1's VRAM. Then VDP1 draws at every frame change
  (PTMR = 10, FBCR = 0), erasing each field.
  1. Polygons, one gouraud-shaded, one half-transparent, one meshed and partly off the screen; a
     polyline and a line, on an RGB erase colour.
  2. Normal, scaled and distorted sprites in RGB, colour bank and look-up-table modes, user
     clipping inside and outside, local coordinates, a zoom point and flips. NBG0 lies between
     the sprites' priorities.
  3. 8 bits a dot (TVM 1): sprites in 16, 64, 128 and 256 colours, a polygon, a polyline and a
     line, with sprite type A, NBG0 between them, and colour calculation by priority.
  4. MSB on, shadow and half luminance over a gouraud-shaded sprite; end codes on and off; a
     polygon with pre-clipping off; negative local coordinates.

  `sw/tools/vdp1_frames.py` reads the program's own tables. `vdp1_ref.py` erases and draws each
  picture, and `vdp2_ref.py` shows it. Each picture keeps both manuals' rules and shows nothing
  the program leaves unfilled: random VRAM, colour RAM and framebuffer give the same picture. All
  four frames out of the whole top (`hvl/ss_scu_sys_tb.sv`) match dot for dot. Their CRC-32s are
  75E4B15A, C00A9069, B30A5D80 and 4F00505C; `make read SS_TEST=vdp1` compares the board's with
  them.
- **The BIOS (`make bios_check`):** the bench now also keeps VDP1's registers and VRAM from the
  B-bus writes, as it does VDP2's. It saves them at the frame change where the draw of the
  checked frame's buffer starts (`vdp1_state.bin`): a table with system clipping, local
  coordinates and one polygon. `vdp1_ref.py` erases and draws that state. Its framebuffer
  matches the RTL's in all 131,072 words, and `vdp2_ref.py` shows it with 0 of 71,680 dots
  different from the RTL's frame (CRC-32 F1B01B06). The frame at V-blank 200 is therefore made by
  both models from the BIOS's writes alone.
- **The build (`make bit`):** the first build missed timing by 7.8 ns (39.5 MHz). The CPU's
  access to VDP1's memory went from the SH-2 or the SCU through the C-bus, VDP1's memory
  arbiter and the clash check of `ss_v1_axi` in one clock. `ss_vdp1.sv` now holds the access in
  registers for a clock (state C_REQ) before it asks the memory: one clock more for each CPU
  access to VDP1's memory, none for drawing. `vdp1_scenes`, `vdp1_frames` and `bios_check` pass
  again with it. The second build meets timing at 57.23 MHz (setup slack 0.239 ns, hold
  0.024 ns): 33,837 LUTs (63.6%), 14,252 registers, 133 of 140 block RAM tiles, 15 DSPs. Fit
  checkpoint 2 is recorded in [SS_SCOPE.md](SS_SCOPE.md#fit-checkpoints). The image includes
  the SW6 scanlines of `zedboard_scanlines.sv`.
- **On the board (2026-12-22, run by another session while the user was away from this one):**
  the CHANGELOG 6.29 image, with `make program` and `make read` in
  `iadtm_fpga/xilinx/zedboard_xc7z020/ss`. No DDR error in any read.
  - `SS_TEST=vdp1`: the four pictures' CRC-32s are 75E4B15A, C00A9069, B30A5D80 and 4F00505C,
    the models' (4 of 4); STAT_M 1.
  - The dual test, caches on and off: SDONE 2, STAT_M 1, STAT_S 0. `scu.S`: STAT_M 1 at step 9,
    end interrupts 4 1 1 1 1.
  - The US BIOS 1.01a: unlike Gate 5's language screen, the frame is not the same every time. It
    goes through 25 CRC-32s in a cycle of exactly 96 frames, each for 2 frames, up and back
    down (1,918 frames sampled, 1,822 repeats compared, none different): most likely the BIOS
    pulses the highlight's brightness, not yet confirmed. Three of the 25 are checked against
    both models: `make bios_check` at V-blanks 200, 212 and 236 (`SS_BIOS_VB`) gives F1B01B06,
    1A874238 and 4C42B3F3, the RTL's frame equal to `vdp2_ref.py`'s picture of `vdp1_ref.py`'s
    redraw (0 of 71,680 dots and 0 of 131,072 framebuffer words different), and all three are
    among the board's 25. `make read` takes one frame, so for the BIOS it can only be compared
    with the 25 by hand; a read that looks for F1B01B06 over 96 frames is still to come.

## Decisions marked VERIFY

Only a working Saturn can settle these (the user's does not power on). Each step adds its own.

- **A. Dots on slanted edges:** rounding when a line's two directions tie, and how the two
  edges of a quad are stepped against each other, as far as figures 1.6 and 6.8 leave it open.
- **B. Gouraud interpolation:** the manual gives the end values and the sum, not the steps between
  or their rounding.
- **C. The time a draw takes** (decision 3).
- **D. Forbidden settings** do something harmless of our own. A call inside a subroutine replaces
  the return address; a return outside one goes to the next table. Commands that don't exist are passed
  over. Zoom point codes with a 0 half count as left or top; colour modes 6 and 7 as 5; colour calculation 5
  as 4. Coordinates past the 11-bit range after adding don't wrap.
- **E. The manual contradicts itself on user clipping's border.** Chapter 6.3 counts it into the
  outer drawing area. Chapter 7.2 and figure 6.7 count it into the inner one, and they are followed.
- **F. The mode 5 end code** is H'7FFF in the text and H'7FFE in table 6.2. H'7FFF is taken, as
  chapters 6.3 and 9 say so too.
- **G. Which end codes count when a line shrinks:** all those in the row up to the dot being drawn,
  also the ones the shrinking leaves out. The manual only says the line ends when the second
  is read. Enlarged with high speed shrink set, they count, as the table in 6.3 says; the text there
  says they don't.
- **H. Turning a line round by pre-clipping:** a horizontal or vertical line that starts outside the system
  clipping area and ends inside it is drawn from its other end (figure 6.6). Whether user
  clipping counts too is not said.
- **I. A transparent sprite dot** is one whose data is all 0, as VDP1's chapter 2.1 says. A palette
  dot with colour 0 but priority bits set is therefore shown.
- **J. Rows of a scaled sprite** are picked by the same rule as the dots of a row; figure 6.5 only shows a row.
- **K. MSB on with 8 bits a dot** sets bit 7 of the dot. The manual only describes it for 16 bits.
- **L. When VDP1 looks at its registers:** FBCR and the change one line before the display starts, VBE one
  line after V-blank starts. A draw whose END is read on the very clock of a change counts as ended.
- **M. When the framebuffer on display is read:** here a whole line, a line before it is shown. The
  manuals don't say when the console reads it. A CPU write to the buffer on display could therefore
  show a line later than on the console.
