# Sprite engine: design specification

`FEAT-057` ([GitHub #33](https://github.com/kyle135/IADTM-public/issues/33)). Author: Kyle D. Gilsdorf.
**Status (2026-12-31): the line-buffer design with smooth scaling in hardware is confirmed (D1, D2),
and so are the levels of alpha (D11). The other choices stand as proposed. The [reference
model](#14-verification) is written and passes its hand cases. The RTL has [all its steps](#15-build-order), all that
the engine draws: sprites of any size, turn or slant, sharp or smooth, opaque, see-through or added
to what is behind them, cut off by a window or meshed, with textures of every format, which may repeat; it reports
which groups of them touch, and puts them before or behind a picture from another unit. Every dot and every collision equals
the model's in simulation, at every memory delay tried, and it draws the games of Greek on the ZedBoard, where its clocks agree with the budget.** See
[section 2](#2-decisions).

This specifies a sprite engine for our own designs. It takes its ideas from the sprite hardware of
the nine consoles in this repository, read in their RTL at commit `fac8858`. It does not replace any
console's own sprite logic, and it copies no console's timing.

Figures marked *estimate* are not measured. Figures marked *model* come from
[`sprite_engine_budget.py`](../scripts/sprite_engine_budget.py), a model of the pipeline below and of
its arithmetic; no RTL stands behind them. Figures marked *RTL* were measured in simulation or by Yosys, those marked
*measured* on the ZedBoard.

1. [What it does](#1-what-it-does)
2. [Decisions](#2-decisions)
3. [What the consoles teach](#3-what-the-consoles-teach)
4. [Architecture](#4-architecture)
5. [The sprite list](#5-the-sprite-list)
6. [Which dots are drawn](#6-which-dots-are-drawn)
7. [Colour, blending and priority](#7-colour-blending-and-priority)
8. [Registers](#8-registers)
9. [Interfaces](#9-interfaces)
10. [Memory, clocks and budget](#10-memory-clocks-and-budget)
11. [At the limits](#11-at-the-limits)
12. [Size and boards](#12-size-and-boards)
13. [The old README's open questions](#13-the-old-readmes-open-questions)
14. [Verification](#14-verification)
15. [Build order](#15-build-order)
16. [Not checked](#16-not-checked)
17. [Found in the consoles while reading](#17-found-in-the-consoles-while-reading)

---

## 1. What it does

- **640 x 480 at 60 Hz**, or 320 x 240 with every line shown twice.
- **256 sprites a frame, 128 on a line** (parameters), each up to 1024 x 1024 dots.
- **Any size, turn or slant for each sprite**, with its own step in X and Y; both flips.
- **Smooth or sharp scaling**, chosen for each sprite; smooth sprites can have soft edges.
- **Textures of 4, 8, 16 or 32 bits a dot** in external memory; 1,024 palette colours on chip.
- **See-through and additive sprites**, a tint, shadows, clip windows, collision groups.
- **Backgrounds are sprites too:** a full-screen picture is one large sprite at the end of the list.
  A picture from another unit can also come in and is mixed by priority.
- **No frame buffer.** Each line is made just before it is shown.

It doesn't draw polygons, lines or sprites with four free corners, and it has no tile maps.

## 2. Decisions

**Confirmed** rows were decided by the author on 2026-12-29. D3 was put to the author with them and was
not changed. The others follow the proposal unless changed.

| # | Decision | Proposed choice | Why |
| --- | --- | --- | --- |
| **D1** | **Line buffer or frame buffer** | **Confirmed: line buffer**, as in the NES to the Neo Geo, with the free scaling and command list of the PS1 and Saturn | Blending has to read what is already there. In a line buffer that is one clock on chip; our VDP1 does it in DDR and takes 5.8 clocks a dot instead of 1. The cost: no four-corner sprites, and a limit on dots per line |
| **D2** | **Scaling: nearest texel or a filter** | **Confirmed: a filter in hardware**, the weighted mean of the four nearest texels, switched on for each sprite. The first proposal was nearest texel only | Enlarged and turned sprites look smooth, and shrinking to half size needs no copies. It costs few clocks ([section 10](#10-memory-clocks-and-budget)), 15 to 27 DSPs (*estimate*) and 3 block RAMs. No console here filters a sprite, so pixel art can stay sharp |
| D3 | Buses | **APB for registers, AXI for memory**, in place of the README's Wishbone B3 | Every DDR console here uses AXI ports of 64 bits, and `apb_register_bank` is ready to use. No board image here uses Wishbone |
| D4 | First target | 640 x 480 with a 100 MHz core clock on the QMTECH XC7K325T; the ZedBoard has the same kind of port | The Kintex-7 has the most room, and is taking over from the ZedBoard. 100 MHz is an *estimate* until a build |
| D5 | Drawing order | First sprite in the list is in front, and lines are drawn front to back | If a line runs out of time, what is missing is at the back. The SNES draws back to front and loses its front sprites |
| D6 | Turning | Four step values for each sprite, computed by software; no angle in hardware | One multiplier a sprite, as in the SNES's Mode 7. The CORDIC the README planned would do once a frame what software does in a few lines |
| D7 | The list | 64 bytes a sprite in external memory, linked, copied on chip in each vertical blank | TurboGrafx-16's copy, Mega Drive's links, Saturn's jump, call and return |
| D8 | Texture layout | Rows or 32-byte blocks, chosen for each sprite | Rows are simple to draw into. In blocks, turning costs almost nothing ([section 10](#10-memory-clocks-and-budget)) |
| D9 | Colour order | 24-bit colour is `{R, G, B}` in bits 23:0, so blue is in the lowest byte | The byte order the README has, with a fourth byte for alpha |
| D10 | Coding | `i_clk`, synchronous `i_rst_n`; the stub's ports go | [`CODING_STANDARDS.md`](../../../../doc/CODING_STANDARDS.md); the stub's 8-bit X cannot cross the screen |
| **D11** | **Levels of a texel's alpha** | **Confirmed: 256 for `ARGB8888`.** The first proposal was 16 for every format. A palette entry keeps its 16, and `ALPHA` too | In the model's pictures 16 levels leave rings in large soft shadows and lights (scene `8_alpha_levels` has both). It costs 8 more DSPs (*RTL*), since red and blue share one |

## 3. What the consoles teach

Two families, and one console with no sprite hardware at all.

| Console | How it draws | On a line | Where the sprite dots go |
| --- | --- | --- | --- |
| NES | 8 slots compared with every dot | 8 sprites | None: slots |
| SMS | 8 slots compared with every dot | 8 sprites | None: slots |
| TurboGrafx-16 | Line buffer | 16 cells of 16 dots | 2 lines x 9 bits |
| Mega Drive | Line buffer | 20 sprites, 40 cells of 8 | 1 line x 7 bits, 320 occupied flags |
| SNES | Line buffer | 32 sprites, 34 tiles of 8 | 1 line x 9 bits |
| Neo Geo | Line buffer; the screen is nothing but sprites and a text layer | 96 strips of 16 dots | 2 lines x 12 bits |
| 32X | Software draws into a frame buffer | No sprites | 2 x 128 KB |
| PS1 | Commands draw into a frame buffer | No limit | 1 MB VRAM |
| Saturn VDP1 | Commands draw into a frame buffer | No limit | 2 x 256 KB |

### Taken, and from where

| Idea | From (RTL) | In the engine |
| --- | --- | --- |
| Find a line's sprites before it is drawn | All six consoles that work by lines; alongside the drawing and two lines ahead in [`ng_sprite.sv`](../../../consoles/ng/hdl/ng_sprite.sv) | [Section 4](#4-architecture) |
| Copy the sprite table on chip in vertical blank, so software can work on the next | `S_SATB` in [`tg16_vdc_render.sv`](../../../consoles/tg16/hdl/tg16_vdc_render.sv) | The list loader |
| A linked list, so order doesn't depend on place in memory | [`md_vdp.sv`](../../../consoles/md/hdl/md_vdp.sv), and the PS1's DMA lists | `LINK` |
| Skip, jump, call and return; one origin for a group | [`ss_vdp1_cmd.sv`](../../../consoles/ss/hdl/ss_vdp1_cmd.sv) | `JUMP`, `ORIGIN` |
| Large objects from many sprites that move together | "Sticky" chains in `ng_sprite.sv` | `ORIGIN` does this for any shape |
| Backgrounds made of sprites | Neo Geo | A large sprite, last in the list |
| Two line buffers, cleared as they are shown | `tg16_vdc_render.sv`, `ng_sprite.sv` | Line buffer |
| A step in X and Y per dot, from a 2 x 2 matrix, with one shared multiplier | Mode 7 in [`snes_ppu_render.sv`](../../../consoles/snes/hdl/snes_ppu_render.sv) | `A`, `B`, `C`, `D` for each sprite |
| Even scaling: dot i of N takes texel floor((2i + 1)W / 2N) | [`ss_vdp1_pick.sv`](../../../consoles/ss/hdl/ss_vdp1_pick.sv) | The same rule, by a fixed-point step |
| Flips applied after scaling, so the same places are kept | `ng_sprite.sv` | The same |
| A repeating texture | Texture window in [`ps1_gpu.sv`](../../../consoles/ps1/hdl/ps1_gpu.sv), Mode 7 | `WRAP` |
| Half, additive and quarter-additive blending | `ps1_gpu.sv`, SNES colour math, VDP1, VDP2's ratios | `ALPHA` and `ADD` |
| Tint where 80h leaves the colour as it is | `ps1_gpu.sv` | `TINT` |
| Colours that act on what is beneath: shadow and highlight | Colours 62 and 63 in `md_vdp.sv` | An alpha and an additive bit in every palette entry |
| Priority of a sprite against other planes, the sprite winning a tie | [`ss_vdp2_scroll.sv`](../../../consoles/ss/hdl/ss_vdp2_scroll.sv) | `PRI`, at the mixer |
| Sprite order first, then priority against the background | NES, TurboGrafx-16, SNES | The same |
| Two video chips chained | SuperGrafx, [`tg16_vpc.sv`](../../../consoles/tg16/hdl/tg16_vpc.sv) | One engine's output can be another's background |
| Collision by marking occupied dots | The 512-dot map in `tg16_vdc_render.sv`, `md_vdp.sv` | Four groups, every pair reported |
| Windows, inside or outside | SNES, VDP1's user clipping | Four windows |
| A mesh of every second dot | [`ss_vdp1_plot.sv`](../../../consoles/ss/hdl/ss_vdp1_plot.sv) | `MESH` |
| Animation that runs by itself | Auto-animation in `ng_sprite.sv` | `ANIM` fields |
| Ask memory for texels before the dot needs them | The hint in [`ps1_vram_ddr.sv`](../../../consoles/ps1/hdl/ps1_vram_ddr.sv); three overlapped stages in `ng_sprite.sv` | The dot FIFO |
| Keep a whole tile when one of its rows is read | The Neo Geo's C ROM cache on the ZedBoard | Texture blocks |
| An interrupt at a chosen line, instead of waiting for sprite 0 | Mega Drive, TurboGrafx-16 | `LINE_IRQ` |

The smooth filter is not from a console: all of them take the nearest texel.

### Left out, and why

| Idea | From | Why |
| --- | --- | --- |
| Sprites with four free corners, polygons, lines | VDP1, PS1 | They need a frame buffer (D1). Turning, slanting and scaling need only the matrix |
| Gouraud shading | VDP1, PS1 | For lit polygons. `TINT` gives one shade a sprite |
| Subtractive blending | PS1, SNES | Front to back, the colour to subtract from isn't known yet. A black see-through sprite darkens |
| VDP1's hole-filling dots | VDP1 | They come from drawing along slanted lines, and see-through dots get blended twice. Here each screen dot is worked out once |
| Shrink tables | Neo Geo | The step gives any size, larger as well as smaller |
| End codes, high-speed shrink, run-length lines | VDP1, 32X | They save memory reads that the cache saves here |
| Fixed cell sizes and planar patterns | NES to Neo Geo | They fit small video memories. A packed texel is read in one go |
| Line table, mosaic, sprite-shaped window | 32X, SNES, VDP2 | Possible [later](#15-build-order); nothing in the list stands in the way |
| Quirks games rely on: overflow scan, X = 0 masking, stale table cache | NES, Mega Drive | They stay in the consoles, where they are right |

## 4. Architecture

```text
 external memory                      sprite_engine (i_clk, 100 MHz)
 ───────────────   ┌──────────────────────────────────────────────────────────────────┐
  sprite list ───> │ LIST: walks the links in vertical blank ──> TABLE (on chip)      │
                   │                                               │                  │
                   │ FIND: which sprites are on line L + 2 <───────┤                  │
                   │   └─> line lists (2)                          │                  │
                   │ SETUP: U, V, steps for line L + 1 <───────────┘                  │
                   │   └─> WALK: one dot a clock ──> tags ──> dot FIFO ─┐             │
  textures ──────> │                      misses ──> AXI ──> CACHE <─────┘             │
                   │                                            │                     │
  palette (APB) ─> │ COLOUR: 4 texels, palette, filter, tint <──┘                     │
                   │   └─> COMPOSE: line buffer A or B (read, blend, write)           │
  background ────> │ SHOW: line L from the other buffer, cleared ──> MIX ──> dots out │
                   └──────────────────────────────────────────────────────────────────┘
```

Three lines are in work at once: line L is shown, L + 1 is drawn, and the sprites of L + 2 are found.
Finding takes one clock a sprite and runs beside the drawing, so it costs no drawing time.

Each stage is one module, named as `axim_xbar` names its parts:

| Module | Does | Reuses |
| --- | --- | --- |
| `sprite_engine` | Top: ports and wiring | |
| `sprite_engine_regs` | Registers, interrupts, writes to the palette and the line table | [`apb_register_bank`](../../../apb/apb_register_bank/README.md) |
| `sprite_engine_list` | Walks the list, adds origins, picks animation frames, fills the table | |
| `sprite_engine_find` | Holds the table and the line table; tests Y and X of every entry, writes the line lists | `true_dual_port_memory` (table), `simple_dual_port_memory` (line lists, line table) |
| `sprite_engine_walk` | Setup, the dot-by-dot step, and the address of each dot's texel | |
| `sprite_engine_cache` | Tags, dot FIFO, AXI reads, texture data, and the four lines kept for the filter | `simple_dual_port_memory` (tags, data). The FIFO is its own: `fifo_synchronous` has an asynchronous reset, and a late line empties this one at once |
| `sprite_engine_color` | Four texels to colours, the palette, colour times alpha, the filter, tint | `simple_dual_port_memory` (the palette, four copies) |
| `sprite_engine_line` | Line buffers, reading them to be shown, blending, and which groups meet in a dot | `simple_dual_port_memory` |
| `sprite_engine_mix` | What is behind the sprites: `BACKDROP`, or with `BG_IN` the incoming background and its priority | |

**Why a line buffer.** A 640 x 480 picture of 16 bits needs 150 block RAM tiles and two need 300; the
ZedBoard has 140 in all. So frame buffers would be in DDR, and every see-through dot would have to
read them there. [`SS_GATE6.md`](../../../consoles/ss/doc/SS_GATE6.md) measured that in simulation at
the board's latency: a 320 x 224 polygon takes 72,700 clocks, and 412,500 when half see-through. A
pair of line buffers takes three block RAMs, and the dot already there is one clock away.

**What that costs.** A frame buffer spreads a crowded moment over the whole frame. Here each line
must be done in its own time, so a row of many large sprites is the worst case.

## 5. The sprite list

Descriptors of 64 bytes, on 64-byte boundaries, 32-bit little-endian words. `LIST_ADR` gives the
first. The loader reads them in vertical blank and stores the ones to draw, in order, in the table on
chip: skips, jumps, origins and animation are settled there, and drawing never sees them.

| Word | Name | Bits |
| --- | --- | --- |
| 0 | `CTRL` | Below |
| 1 | `LINK` | 31:6 address for a jump or call |
| 2 | `XY` | 31:16 Y, 15:0 X of the box's upper left dot, signed; for an origin, the origin |
| 3 | `BOX` | 31 `WAVE`: the box follows the line table ([section 6](#6-which-dots-are-drawn)); 25:16 height - 1, 9:0 width - 1, on the screen; the rest 0 |
| 4 | `TEX_ADR` | 31:3 texture address (31:5 in blocks); for `SOLID`, not used |
| 5 | `TEX_SIZE` | 25:16 height - 1, 9:0 width - 1, in texels |
| 6 | `TEX_ROW` | 21:16 palette bank of 16 colours, 15:0 bytes from one row (or row of blocks) to the next, a multiple of 8 (32) |
| 7 | `COLOR` | 31:29 `MIX`, how far the colour goes to `TINT`: 0 not at all, `TINT` multiplies; 1 to 6 so many eighths of the way; 7 all of it. 28:24 `ALPHA`, 0 clear to 16 opaque; 23:0 `TINT`, with `MIX` 0 80h a channel leaves the colour as it is |
| 8, 9 | `A`, `B` | U's step for a dot to the right, and for a line down; signed 16.16 |
| 10, 11 | `C`, `D` | V's step for a dot to the right, and for a line down; signed 16.16 |
| 12, 13 | `U0`, `V0` | Texture place of the box's upper left dot; signed 16.16 |
| 14 | `ANIM_STEP` | 31:3 bytes from one animation frame to the next |
| 15 | `ANIM` | 10:8 log2 of the number of frames (0 to 4), 3:0 log2 of the screen frames each lasts; the rest 0 |

`CTRL`:

| Bits | Name | Meaning |
| --- | --- | --- |
| 1:0 | `TYPE` | 0 sprite, 1 origin: `XY` is added to the sprites after it, 2 end of the list, 3 not allowed |
| 2 | `SKIP` | Not drawn, and an origin isn't taken; its jump still counts |
| 4:3 | `JUMP` | Next: 0 the next 64 bytes, 1 `LINK`, 2 call `LINK`, 3 return (one level, as our VDP1: a call inside a call replaces the return address, a return outside one goes on to the next 64 bytes) |
| 5, 6 | `HFLIP`, `VFLIP` | Mirror the texture |
| 7 | `AFFINE` | 1: words 8 to 13 count. 0: they are ignored, and the texture is shown one texel a dot (`A` = `D` = 1, `B` = `C` = 0, `U0` = `V0` = 0.5) |
| 10:8 | `FORMAT` | 0 `IDX4`, 1 `IDX8`, 2 `ARGB1555`, 3 `ARGB8888`, 4 `SOLID` (white, no texture; `TINT` 80h is full white). `TEX_SIZE` still counts, so a `SOLID` sprite can be turned |
| 11 | `BLOCK` | The texture is stored in blocks |
| 12 | `WRAP` | The texture repeats; its sizes must be powers of two (the texel's place is ANDed with the size less one) |
| 13 | `KEY_OFF` | Index 0 is drawn, not clear |
| 14 | `ADD` | Added to what is beneath, instead of covering it |
| 15 | `MESH` | Only dots with x + y even |
| 18:16 | `PRI` | Priority against the incoming background |
| 21:19 | `COLL` | 1 to 4 collision group, otherwise none |
| 23:22 | `WIN` | Clip window 0 to 3 |
| 24 | `WIN_EN` | Use it |
| 25 | `WIN_OUT` | Draw outside it instead of inside |
| 26 | `SMOOTH` | Filter the texture |
| 27 | `EDGE` | With `SMOOTH`: 1 repeats the texture's edge texels outwards, for backgrounds and tiles that meet; 0 takes what is beyond them as clear, for soft edges |
| 31:28 | | 0 |

**An origin replaces the one before**, and starts at (0, 0) for each list. A call to a list of parts
after an origin draws the same object in many places. Sums past 16 bits stop at the largest value.

**Bits that don't count** are ignored, not checked: the low ones of an address or a row length, and bits
31:22 of `A` to `D`. An `ALPHA` above 16 counts as 16, and more than 4 in `ANIM`'s 10:8 as 4. The
animation frame is `FRAME` shifted down by bits 3:0, modulo the number of frames.

**Textures.** Texel 0 is in the lowest bits of its byte or word. A block is 32 bytes, one cache line,
and holds 8 x 8 texels of 4 bits, 8 x 4 of 8, 4 x 4 of 16 or 4 x 2 of 32, row by row.

**Scaling** a texture W wide onto N dots, for each axis on its own: `A = (W << 16) / N`
to the nearest, `U0 = A / 2`. Turning by an angle t at scale s, about the middle of the texture and the box:

```text
 A = cos t / s     B = sin t / s      U0 = TW / 2 - (A (BW - 1) + B (BH - 1)) / 2
 C = -sin t / s    D = cos t / s      V0 = TH / 2 - (C (BW - 1) + D (BH - 1)) / 2
 box: BW = s (TW |cos t| + TH |sin t|),  BH = s (TW |sin t| + TH |cos t|), rounded up
```

A soft edge reaches half a texel past the texture. To show all of it, add s to BW and BH.

## 6. Which dots are drawn

For a sprite whose box starts at (X, Y), the screen dot (x, y) is drawn when all of these hold:

1. It is on the screen and in the box. With dx = x - X and dy = y - Y: 0 <= dx < width, 0 <= dy < height.
2. It is inside the window, or outside it with `WIN_OUT`; the window's border counts as inside.
3. With `MESH`, x + y is even.
4. Its texel is in the texture. U = U0 + A dx + B dy and V = V0 + C dx + D dy, exactly in 16.16 with
   34-bit sums; the texel is (U >> 16, V >> 16), rounding down. With `WRAP` its low bits are taken;
   otherwise a texel outside 0 to TW - 1 or 0 to TH - 1 is not drawn. Then `HFLIP` takes TW - 1 - u
   and `VFLIP` TH - 1 - v.
5. Its texel isn't clear ([section 7](#7-colour-blending-and-priority)).

**With `SMOOTH`** a dot takes four texels. With U' = U - 0.5 and V' = V - 0.5, and u and v those rounded
down, they are (u, v), (u + 1, v), (u, v + 1) and (u + 1, v + 1). The next 8 bits of U' and V' say where
the dot falls between them: fx and fy. A neighbour whose fx or fy is 0 has no weight and is not read, so
at size 1 upright the picture is the same as without. `WRAP` and the flips act on each texel by itself.
In place of rule 4: with `EDGE`, the dot is drawn where the nearest texel is in the texture, and texels
beyond the edge repeat it; without, texels beyond the edge are clear, and rule 5 decides.

**With `WAVE`** the box's X is another on each line: the descriptor's plus the line table's entry for the screen line y, from
-1,024 to 1,023 dots. Everything about the sprite on that line goes by the moved X, its texture too, and whether it is on the
line at all. The windows and `MESH` stay where they are. The entry is read when the search for the line begins, while the line two above it begins to be shown,
and is kept with that line's list: a write after that counts from the next picture on. It costs no clocks.

**For a scene:** what follows the line table should be wider than the screen by the largest shift on either side, or the backdrop is
seen at the edges. Water that ripples is a sine that moves down the table, a shaken picture is one number in all of it, and
a road that bends is one that grows with the distance.

**In the RTL** one multiplier works out the four products of a line's first dot, one after the other, while
the sprite is set up, and from dot to dot A and C are added. It keeps the low 33 bits of the sums: U0, A dx and
B dy are at most 2^31 each, so a sum that needs the 34th bit is at least 2^32 from zero, and what is left of
it is still outside every texture. For a smooth sprite 0.5 is taken off both before the first dot, so that u, v, fx
and fy can be read off; the nearest texel is the second of a pair where the fraction is a half or more. A sharp dot
goes through the filter too, with fx and fy 0. With `WRAP`, `EDGE` changes nothing.

*Windows and mesh in the RTL.* When a line begins, the walk takes over the four windows' columns and works out which of
the windows the line goes through. A dot that rule 2 or 3 hides goes on like one outside its texture: it has no texel,
so memory isn't read for it and it raises no `BUS_ERR`, but it takes its clock.

**For a scene:** the part of a box that a window hides costs as many clocks as the part that is seen, above and below
the window too, so a box should be no larger than its window needs. A picture behind a frame needs no window at all:
the frame in front, drawn outside the window, cuts off everything behind it, as in scene `14_cabin`. All meshes leave
out the same dots, whatever their sprites' places: of two meshed sprites the one in front hides the other wholly where
both are opaque.

Every screen dot is worked out once for each sprite, so there are no holes and no dot is blended
twice, whatever the turn. `A` to `D` may be from -32 to just under 32.

**Accuracy** (*model*): against the exact rule for sizes 8 to 256 onto 1 to 640 dots, a 16.16 step
takes the neighbouring texel at 0.45% of the dots and is never further off. With the 8 fraction bits
of Mode 7 it would be 20%, and up to two texels.

## 7. Colour, blending and priority

**1. The texel** gives a colour c and an alpha a of 0 to 256:

| Format | Colour | Alpha |
| --- | --- | --- |
| `IDX4`, `IDX8` | Palette entry: bank x 16 + index (modulo 1,024) | The entry's own, times 16; index 0 is clear unless `KEY_OFF` (with `IDX8` only 0, not 16, 32 and so on) |
| `ARGB1555` | 5 bits a channel, widened by repeating the top 3 | Bit 15: 0 clear, 1 opaque (256) |
| `ARGB8888` | 8 bits a channel, not multiplied by alpha | A8 + (A8 >> 7), so 255 is opaque |
| `SOLID` | White | 256 |

A palette entry is `{2'b0, ADD, ALPHA[4:0], R, G, B}`. An alpha above 16 counts as 16. A black entry
with alpha 8 is the Mega Drive's shadow, and a grey one with `ADD` comes near its highlight.

**2. Filter.** The four texels have the weights w = (256 - fx)(256 - fy), fx (256 - fy), (256 - fx) fy
and fx fy, 65,536 together. Without `SMOOTH` one texel has it all.

```text
 P = (sum of w * c * a + 32768) >> 16      each channel, 0 to 65,280: colour times alpha
 S = (sum of w * a     + 32768) >> 16      0 to 256: alpha
 V = as S, without the palette entries that have ADD: how much it covers
```

The palette is looked up before the filter, since a mean of two indices means nothing. The colours are
weighted by their alpha, so a clear texel thins its neighbour out but never tints it: no dark rims.

**3. Tint**, each channel, with L the eighths of the way that `MIX` stands for (0 to 6, and 8 for 7):

```text
 L = 0:  Q = min(255 * S, (P * TINT + 64) >> 7)
 L > 0:  Q = min(255 * S, (16 * (P * (8 - L) + S * TINT * L) + 64) >> 7)
```

So with `MIX` the colour goes from its own in a straight line to `TINT`, and is `TINT` itself at 7, whatever the texture has.
Clear texels stay clear, a soft edge stays soft, and `ALPHA` and `ADD` act afterwards as ever.

*In the RTL* both are one sum, P times a gain plus S times a flat part, and the two factors are made from `TINT` and `MIX`
while the filter is at work. So `MIX` costs no clock.

**4. Compose, front to back.** Each dot of the line buffer holds a colour C and how much of the dot is
already covered, K, from 0 to 256; both start at 0. With `t = 256 - K`:

```text
 C = min(255, C + ((Q * ALPHA * t + 524288) >> 20))
 K = K + ((V * ALPHA * t + 2048) >> 12)            not with the descriptor's ADD
```

So the first opaque dot settles the matter, and later ones add nothing. A dot whose S is 0 is clear
and changes nothing at all.

*In the RTL* each texel's colour is multiplied by its alpha first, which is at most 65,280 and so exact in 16 bits. Then
the filter goes across the upper and the lower row and then down, `256 a + (b - a) f` each time with every bit kept,
which is the sum of the four weights exactly; P, S and V go through it side by side. A sprite's `ADD` makes V 0.
Reading a dot of the line buffer, blending and writing it back takes four clocks, as many as are left between two
sprites: Q and V are multiplied by `ALPHA` in the clock that works out t, and by t in the next. A dot that is only added
leaves K at 0, so a bit of its own says that something was drawn there, for `PRI` to count.

**For a scene:** light that lies on something comes before it in the list, as it is in front. `ADD` makes nothing darker,
and where many lights meet the sum stops at 255. White texels take their colour from `TINT` at 80h a channel and less;
more changes nothing, since white is the most there is. What is see-through, added, hidden or outside a texture takes
its clocks like any other dot, and large soft lights are mostly such dots: scene `13_glow` first took more than a line
has, until its lights had closer boxes.

**5. Mix.** With background colour B: `out = min(255, C + ((B * (256 - K) + 128) >> 8))`.

| To get | Set |
| --- | --- |
| PS1 mode 0, B/2 + F/2 | `ALPHA` 8 |
| PS1 mode 1, B + F | `ADD`, `ALPHA` 16 |
| PS1 mode 3, B + F/4 | `ADD`, `ALPHA` 4 |
| A shadow in the sprite's shape | `TINT` 0, `ALPHA` 8 |
| A figure that is hit, all white | `MIX` 7, `TINT` FFFFFFh; or 4 for half of the way |
| Mist, the further away the thicker | `MIX` by the distance, `TINT` the mist's colour |
| A fade of the whole screen | A `SOLID` sprite first in the list, its `ALPHA` changing |

**Accuracy** (*model*, 40,000 random dots each, steps 2 to 5 together): against exact arithmetic the
result was about 2 steps of 255 away at most with one or two layers, and about 4 with eight. An even
opaque colour comes out exactly, wherever the dot falls between texels. K has nine bits for this reason;
a trial with five was up to 9 steps away with two layers.

**Priority.** Between sprites only the list's order counts. A line-buffer dot also keeps the `PRI` of
the first sprite drawn there. At the mixer the sprites show if that is at least the background dot's
priority; otherwise the background dot does. A sprite with another `PRI` beneath a see-through dot is
not drawn at that dot, since the background would belong between the two. That holds without an incoming
background too, and at a soft edge as much as in a see-through sprite, so smooth sprites that overlap should have
one `PRI`. A sprite with `ALPHA` 0 shows
nothing and takes no part in this. When the backgrounds are
sprites themselves, all have one `PRI` and none of this matters.

*In the RTL* the priority is compared where a dot of the line buffer and one of the background meet, in front of the mix's
first register. If the background is in front the dot goes on with C and K 0, so that step 5 gives B exactly. A
place where no sprite was drawn has C and K 0 anyway, so there `PRI` needs no look.

**For a scene:** give every plane of the background and every group of sprites between two planes a number of its own, from back
to front, as in scene `16_ruins`: water 1, submarine 2, columns 3, robot 4, grass 5. The background is one picture
with one colour and one priority a dot: a source with several planes picks the one that is in front at each dot, and what
its other planes have there is lost, so a sprite between two planes hides the lower one or is hidden by the upper one, but isn't
seen through the upper one. Light added by a sprite and see-through sprites act on the background as on a sprite.
Where a see-through sprite lies over one of another `PRI`, that one vanishes, and the background is seen instead.
The background takes no drawing time and no memory reads of the engine's; as a sprite over the whole screen it
would take 644 clocks of every line, and its reads.

**Collision.** Each dot has four flags, one a group. A drawn dot of group g is noted with every group
already flagged there, its own included, and then sets its own flag. Dots hidden behind others count,
as on the Mega Drive, and so do those that priority or `ALPHA` 0 keeps from being seen: a sprite with
`ALPHA` 0 is an invisible box to collide with. With `SMOOTH` only the nearest texel decides whether a dot counts, so
soft edges don't change a collision. The ten possible pairs are in `COLLISION` for the last whole frame.
A dot whose S is 0 is clear here too: where the nearest texel is nearly clear itself, and most of the weight is on
clear ones, it doesn't count.

*In the RTL* a sprite's `COLL` goes through the pipeline with its dots, and the four flags are in the line buffer beside
the colour. They are read, compared and written with it, so a collision costs no clock and no block RAM. A dot
that isn't drawn, for its `ALPHA` is 0 or another `PRI` is in front, writes the place back as it was with its own flag added.
What the pairs of a line are is known when its last dot has been written, so `COLLISION` and `COLL` are exact at `FRAME`.

**For a scene:** `COLLISION` says which groups met somewhere in the frame, not which sprites or where. With ten fish in
one group, software still has to find the one that was touched, by comparing boxes, but only in a frame in which the
hardware says that there is one. Two sprites of one group that overlap set that group's own pair, and so do the parts of one figure.
`FRAME` comes when the last line has been drawn, one line before it has been shown, and the next list is read once it has. So the
very next frame can answer a collision only if the list is ready within about a line's time (32 us); otherwise the one after does.
A line that is late counts only the dots that were drawn, so there a collision can be missed. Dots that a window or `MESH` hides,
that are off the screen or that have no texel touch nothing. An invisible box takes its clocks like any other sprite;
as `SOLID` it needs no memory. Scene `15_treasure` does all this: two boxes overlap there by far without a touch.

## 8. Registers

On APB, 32 bits, zero wait states. The first eight words are `apb_register_bank`'s own. Words not in the
table up to 0x78 read 0, and past it an access is answered with `PSLVERR`. After reset `SCREEN` is
640 x 480 and the other registers are 0.

| Offset | Name | Access | Bits |
| --- | --- | --- | --- |
| 0x00 | `ID` | RO | 0x53450002: "SE", version 2. Version 1 had no `MIX`, no `WAVE` and no line table |
| 0x04 | `CAP` | RO | 31:24 `CACHE_KB`, 23:16 `MAX_SPRITES` / 8, 15:8 `LINE_SPRITES` / 8, 7:0 `LINE_WIDTH` / 8 |
| 0x08 | `IRQ_STATUS` | W1C | Below |
| 0x0C | `IRQ_ENABLE` | RW | |
| 0x10 | `IRQ_RAW` | RO | |
| 0x20 | `CTRL` | RW | 0 enable, 1 show each line twice. Not enabled, no list is loaded and only the background is shown |
| 0x24 | `LIST_ADR` | RW | 31:6 first descriptor |
| 0x28 | `SCREEN` | RW | 25:16 height - 1, 9:0 width - 1 |
| 0x2C | `BACKDROP` | RW | 23:0 colour where nothing is drawn and no background comes in |
| 0x30 | `LINE_IRQ` | RW | 9:0 line that raises `LINE` |
| 0x34 | `COLLISION` | RO | 9:0 pairs 11, 12, 13, 14, 22, 23, 24, 33, 34, 44, bit 0 first |
| 0x38 | `FRAME` | RO | Frames since reset, enabled or not; drives the animation. Counts at `i_frame_go`, before the list is loaded, so the first list has 1 |
| 0x40-0x5C | `WINn_MIN`, `WINn_MAX` | RW | Four windows, two words each: 25:16 Y, 9:0 X, both ends included |
| 0x60 | `STAT_LIST` | RO | 31:16 most sprites kept for a line, 15:0 sprites loaded; last frame |
| 0x64 | `STAT_LINE` | RO | 31:16 the busiest line, the first of several, 15:0 its clocks, at most 65,535; last frame. They are counted from the clock after `i_line_go` to the one in which its last dot is written, so a line without sprites takes 1 |
| 0x68 | `STAT_LOST` | RO | 31:16 lines with too many sprites, 15:0 lines not finished; last frame |
| 0x6C | `PAL_ADR` | RW | 9:0 palette entry for the next write |
| 0x70 | `PAL_DAT` | WO | Writes the entry and goes on to the next, whichever of its bytes are written |
| 0x74 | `WAVE_ADR` | RW | 9:0 screen line for the next write to the line table |
| 0x78 | `WAVE_DAT` | WO | 10:0 the line's shift to the right, signed, for sprites with `WAVE`; then goes on to the next line, whichever bytes are written. The table isn't cleared by reset |

Interrupts: 0 `LIST` loading has ended, with or without an error, and the list's memory is free,
1 `LINE` the line of `LINE_IRQ` begins to be shown, 2 `FRAME` the last line has been drawn, 3 `OVER` too
many sprites on a line, 4 `LATE` a line was not finished, 5 `COLL` with `FRAME`, when `COLLISION` isn't 0,
6 `LIST_ERR`, 7 `BUS_ERR`. `COLLISION` and the `STAT` registers change with `FRAME`.

**When a write counts.** `CTRL`, `LIST_ADR` and `SCREEN` at the start of vertical blank. Windows and
`BACKDROP` at the start of each line drawn, so a `LINE` interrupt can change them part-way down: when
line n begins to be shown, n + 1 is being drawn, so a change counts from line n + 2.
The palette at once: write it in vertical blank, or use a bank that isn't on screen.
The line table at the search for a line, which begins with the `i_line_go` of the line two above it; a write takes two clocks to get there.

**`BUS_ERR` from a texture** is raised by each dot whose texel couldn't be read, when the dot would be
drawn, not by the read itself. So a line of the cache that came with an error raises it again on every line
that uses it, and a read for a dot that a late line drops doesn't raise it.

**A frame from software's side:** build a list in spare memory, write `LIST_ADR`, wait for `LIST`,
then reuse the old list's memory. Without a new address the same list is loaded again each frame, so
animation goes on by itself.

## 9. Interfaces

| Group | Signals | Notes |
| --- | --- | --- |
| Clock, reset | `i_clk`, `i_rst_n` | One clock for everything here |
| Registers | APB4 slave, 12-bit address | `apb_register_bank`'s ports; `o_irq` |
| Memory | AXI read master, 64 bits, 32-bit address | `AR` and `R` only. Aligned INCR bursts of 4 beats (textures) and 8 (list), one ID, up to 8 on their way (textures; 1 for the list). List and textures are never on their way together: the loader waits for the last texture. Fits AXI3 and AXI4 |
| Raster | `i_frame_go`, `i_line_go`, `i_line` (signed) | From the video timing, brought into `i_clk`; pulses of one clock, never both at once. `i_frame_go`: the picture has ended. `i_line_go`: show line `i_line`, draw the next, find the one after. It starts at line -2. Lines are at least `MAX_SPRITES` + 5 clocks apart, for finding, and four more than the dots that are sent, for showing. With `CTRL` bit 1 a line's dots are sent twice; the display holds each dot for two pixel clocks |
| Background | `i_bg_on`, `i_bg_valid`, `o_bg_ready`, `i_bg_rgb`, `i_bg_pri` | Only with parameter `BG_IN` = 1; otherwise `BACKDROP`, and the ports do nothing. Below |
| Picture | `o_pix_valid`, `i_pix_ready`, `o_pix_rgb`, `o_pix_last` | A line's dots, taken at the display's pace; the first is there five clocks after `i_line_go`, if a background that comes in is ready. `o_pix_last` comes with a line's last dot, both times when it is sent twice. A dot stays until it is taken, or until the next `i_line_go` or `i_frame_go`. An asynchronous FIFO outside takes them to the pixel clock |

Parameters: `MAX_SPRITES` 256, `LINE_SPRITES` 128, `LINE_WIDTH` 640 (at most 1024), `CACHE_KB` 16
(a power of two), `DOT_FIFO` 64 (a power of two), `BG_IN` 0.

**`i_bg_on` = 0** has `BACKDROP` behind the sprites, whatever their `PRI`, as if `BG_IN` were 0, and no dot of the background is taken. It may change with `i_frame_go` only: in the clock after it, as a register does.

**A background's source** follows the same raster as the engine:

- After `i_line_go` with `i_line` = n its next dot is the first of line n, then come `SCREEN`'s width of dots, one for each
  clock in which `i_bg_valid` and `o_bg_ready` are both 1. For lines -2 and -1 none is taken.
- **What it has left of a line at `i_line_go` or `i_frame_go` it drops.** The engine does the same with the dots it has taken. So a
  line that the display or the source didn't finish spoils only itself, unless wiping its buffer leaves the drawing of the next
  one too little time ([section 11](#11-at-the-limits)). A source that goes on where it was would be out
  of step from there on: a plain FIFO has to be emptied there.
- It may offer a dot before it is asked for or wait for `o_bg_ready`, and it may leave gaps: the picture waits.
  `o_bg_ready` depends on `i_pix_ready` in the same clock, never on `i_bg_valid`.
- It has the time from `i_line_go` to the display's first dot to begin, so a unit that makes its lines when they are
  shown needs a head start, as this engine has by drawing a line ahead.
- With `CTRL` bit 1 each line is taken twice, dot for dot. The second time may be another line of the source's,
  so a background can have 480 lines behind 240 of sprites.
- Lines have to be at least four clocks further apart than the dots sent, as without a background.
- With `CTRL` bit 0 off the background still comes through, unchanged.

**One engine behind another** needs nothing between them: the first one's picture port goes to the second one's
background port, with `i_bg_pri` tied to 0, and both get the same raster and the same `SCREEN` and `CTRL` bit 1. Then
all of the second one's sprites are in front, and each engine has its own 3,200 clocks a line. The picture port has no
priority of its own, so the sprites of the two can't be woven into each other by `PRI`.

## 10. Memory, clocks and budget

At 25 MHz, a line of 640 x 480 is 800 pixel clocks, 32 us: **3,200 clocks at 100 MHz.** Showing each
line twice gives 6,400.

**The texture cache** is 16 KB: 512 lines of 32 bytes, one place for each address. The walker checks
the tag of every dot and asks memory for the misses at once, while the dots wait in a FIFO of 64.
Data is written into the cache only when its own dot leaves the FIFO, so an entry can't be
replaced while an earlier dot still needs it, and every read asked for has its place kept (256 bytes).
Memory delay then costs time once a line, not once a sprite, as long as eight reads and 64 dots reach far
enough ahead. They don't in the first row of 32-bit blocks, where every fourth dot needs a new line: there
each group of eight reads waits for memory. The tags are cleared at the start of each vertical blank, one a
clock, so textures may change until the first line is drawn; a line that comes sooner waits for the clearing.

**A sprite costs its visible dots plus 4 clocks**, and at least 8, its setup. The 4 clocks keep dots of two
sprites from meeting where they are blended, so they are left where dots *leave* the FIFO. The first version of
this section left them in the walk; but dots close up in the FIFO, and there a sprite's first dot could have
come right behind the last one's. The walk itself leaves one clock.

The *RTL* and the *model* agree to the clock. The bench works out every line of sprites, upright or turned, by the
same rules as `sprite_engine_budget.py`, reads included when memory answers after a fixed time, and the RTL takes
exactly that. From the walk to the line buffer a dot takes 22 clocks (columns and rows, addresses, the lines that are
new, tag, FIFO, line, texels, palette, times alpha, filter, tint, blending), which each line pays once. It was 11 before
the filter and 21 before a texel's alpha, so every line of step 5 takes 11 clocks more now, whatever is in it.

**A smooth dot** can need four cache lines, and the cache gives one a clock. So the four lines used last
are kept in registers of 32 bytes, from sprite to sprite, and all texels come from there. A dot costs one clock for each
line that isn't among them, at least one. The next dot mostly needs the same lines, so the filter needs no second
cache. Such a clock is a *step*: the FIFO of 64 holds steps, and a sprite's dots close up in it as before.

A line's place among the four follows from the lowest bit of its row (of blocks) and of its address, for the texels of
a dot are neighbours. Where a texture repeats they aren't: from the last texel to the first both bits can be the same,
as with rows of 64 bytes that don't begin at a multiple of 32, or a size that isn't a power of two. There the right or
lower texel takes the place that the left or upper one doesn't, which can cost a clock where the texture ends.

Clocks for the busiest line (*model*, and the *RTL* takes exactly these), by how long memory takes to a
read's first beat:

| Scene on one line | 247 ns (ZedBoard, measured) | 300 ns (Kintex-7, simulated) | 385 ns | Reads at most |
| --- | ---: | ---: | ---: | ---: |
| 80 sprites of 32 x 32, 8 bits | 2,942 | 2,947 | 2,956 | 80 MB/s |
| 96 sprites of 16 x 16, 4 bits (a full Neo Geo line) | 1,982 | 1,987 | 1,996 | 96 MB/s |
| 128 sprites of 8 x 8, 4 bits | 1,598 | 1,603 | 1,612 | 128 MB/s |
| Full background and 64 of 32 x 32, all 8 bits | 3,010 | 3,015 | 3,024 | 84 MB/s |
| The same, all 16 bits | 3,010 | 3,015 | 3,024 | 168 MB/s |
| Full background and 32 of 32 x 32, all 32 bits | 1,858 | 1,863 | 1,872 | 208 MB/s |
| Three full backgrounds and 24 of 32 x 32, 8 bits | 2,858 | 2,863 | 2,872 | 84 MB/s |
| The same, textures in blocks | 2,858 | 2,863 | 2,872 | 336 MB/s |

All fit in 3,200. A line has room for about **4 screens' width of sprite dots**. The Kintex-7's
port gave 855 to 905 MB/s in simulation with two ports at 57 MHz, so bandwidth isn't the limit.
The model has the memory port to itself; a CPU or a console on the same DDR will slow it.

**Turned sprites** (*model*, and the *RTL* takes exactly these; eight of 64 x 64, clocks a dot, the worst line
and the mean):

| Format | Turn | In rows | In blocks |
| --- | --- | --- | --- |
| 8 bits | 0 | 1.19 / 1.19 | 1.19 / 1.18 |
| 8 bits | 45 degrees | 2.21 / 1.56 | 1.20 / 1.15 |
| 8 bits | 90 degrees | 4.87 / 3.15 | 1.31 / 1.21 |
| 16 bits | 90 degrees | 4.87 / 2.75 | 1.31 / 1.22 |
| 32 bits | 90 degrees | 4.87 / 4.06 | 2.50 / 1.99 |

These went up by 2 to 12% with step 4, and with steps 6 and 7 by the 11 clocks a line. A read takes about eight clocks besides memory's own delay (the queue, its
address, four beats, the way into the cache), and its place is taken until its dot has left the FIFO. That counts
where all eight places are in use, and the first version of the model had only half of it.

`make budget_check` holds the RTL against the script line by line, in these scenes and in those of the next table,
the smooth ones in rows as well: 88 scenes, 7,840 lines, no clock of difference. Turning costs the setup nothing, since the four
products fit into the eight clocks that reading a descriptor takes. All that a turned sprite costs more are its
empty corners and its reads.

**Smooth sprites** (*model*, and the *RTL* takes exactly these; the same eight in blocks, clocks a dot, the worst line
and the mean):

| Format | Size and turn | Nearest | Smooth |
| --- | --- | --- | --- |
| 8 bits | 2, upright | 1.10 / 1.09 | 1.16 / 1.10 |
| 8 bits | 2, 45 degrees | 1.07 / 1.06 | 1.14 / 1.07 |
| 8 bits | 1, 45 degrees | 1.20 / 1.15 | 1.44 / 1.20 |
| 8 bits | 1/2, upright | 1.44 / 1.40 | 1.44 / 1.40 |
| 8 bits | 1/2, 45 degrees | 1.65 / 1.37 | 2.04 / 1.50 |
| 16 bits | 1, 45 degrees | 1.48 / 1.18 | 2.02 / 1.30 |
| 32 bits | 1, 45 degrees | 1.89 / 1.39 | 2.55 / 1.67 |
| 32 bits | 1/2, 45 degrees | 3.37 / 2.11 | 4.62 / 2.66 |

A smooth 320 x 240 background at double size with 32 smooth sprites, 32 x 32 at double size, takes
3,018 of a line's 3,200 clocks, all of 8 bits. The case to avoid is many 32-bit sprites, turned and shrunk.

So sprites that turn belong in blocks. A turned box also has empty corners, and its dots there
cost a clock each: at 45 degrees half the box.

**On the ZedBoard** (*measured*, 2026-12-31) the engine's own `STAT_LINE` was held against the script in 101 scenes: those of
the first table, the turned and the scaled ones of the other two, and five of boxes in one colour. Each was on for 32 pictures.

- Boxes without a texture read nothing: all five took exactly the clocks of the script, 675 to 2,335, in every picture.
- The 96 with textures depend on the memory, whose delay changes from read to read. One delay was fitted for all of them:
  with 23 clocks to a read's first beat the script is 1.2% off on average and 3.5% at most. The largest differences, in percent, are in
  short lines, where they are about 12 clocks. About two of the 23 are Greek's own path to the memory (*RTL*).
- The fullest, a background and 64 sprites of 32 x 32, took 3,027 of 3,200 clocks at most. No line in any scene was late.

So the first column of the first table, for 25 clocks, holds for Greek as well. The triangle engine drew nothing meanwhile, and the SH-2
did little; the next table has both at work. `make budget_board` in
[Greek's ZedBoard directory](../../../../../iadtm_fpga/xilinx/zedboard_xc7z020/greek/README.md) does it again.

**With all engines on the same memory** (*measured*, 2027-01-01): Charon's measuring version, `make measure_board`, plays five places twice in
the same way, with the 3D and without it, and shows each picture twice, the SH-2 at work and at rest. `STAT_LINE` of the same 301 pictures each:

| Place | Sprites alone: mean, most | SH-2 at work | Triangle engine | Both |
| --- | ---: | ---: | ---: | ---: |
| The road, early | 2,310, 2,795 | +0.0, +21 | -0.1, +20 | +0.2, +18 |
| The road, late | 2,404, 2,816 | +0.3, +17 | +8.4, +42 | +8.9, +42 |
| The road's boss | 2,457, 2,800 | +0.0, +17 | +2.2, +45 | +2.5, +32 |
| The burning Styx | 1,103, 1,663 | -0.0, +21 | +0.2, +21 | +0.1, +21 |
| A lift ride (the 3D is on in 290) | 397, 1,406 | -0.0, +16 | -0.1, +15 | +0.2, +17 |

The last three columns are the difference from the same picture with the sprites alone, on average and at most. About 20 clocks either way are the memory's own
changes. Where a line takes 2,400 clocks and more there is no difference on average: the reads asked for ahead hide the wait. The busiest line
of all, the hospital and the play after the tour included, took 2,827 of 3,200, and none was late.

**Loading the list:** one descriptor is read at a time. With 30 clocks to a read's first beat a sprite
takes 45 clocks (*RTL*), 5 of them for the animation frame, and one that isn't drawn 40. So 256 sprites
take 0.12 ms, and 1,024 descriptors at most 0.46 ms. Vertical blank is 45 lines, 1.44 ms.

**Finding** takes the number of sprites loaded and 4 clocks more (*RTL*).

## 11. At the limits

| When | What happens |
| --- | --- |
| More than `LINE_SPRITES` on a line | The first ones in the list are kept, `OVER` is raised, the line is counted. Sprites wholly off the screen or their line don't count, as they do on the Neo Geo |
| A line isn't drawn in time | The rest of its sprites, the ones at the back, are left out; `LATE` is raised, the line counted, once even if its search was late too. A dot that is written in the clock of the next `i_line_go` still counts. The next line starts on time |
| Reads still on their way then | They are waited for and go into the cache, and no dot is drawn from them. The next line is walked meanwhile, and its dots leave the FIFO after that |
| The list is longer than `MAX_SPRITES` | Loading stops there, `LIST_ERR` |
| A list that never ends | Loading stops after 4 x `MAX_SPRITES` descriptors, `LIST_ERR` |
| `TYPE` 3 or a format above 4 | `TYPE` 3 ends the list; the format makes the sprite clear. Both raise `LIST_ERR` |
| The list isn't loaded by line -2, or when a new frame begins | What is loaded is shown, or the new list is loaded; `LIST_ERR`. The descriptor being read is waited for, but not used, and `LIST` comes after it |
| The next line begins before a line's sprites are found | Those found so far are kept; `LATE`, the line counted as not finished |
| A read is answered with an error | Its 32 bytes of texels are clear for as long as they stay in the cache, and a dot that needs one raises `BUS_ERR`; in the list, loading stops |
| The display takes dots too slowly | What it hasn't taken of a line when the next one begins is lost: the raster never waits, and the next line comes from its first dot. The lost line is still in its buffer, so that is wiped before the line to be drawn next goes into it, a clock a dot |
| The background comes too slowly | The picture waits for it. What is missing of a line when the next one begins is lost, as with a slow display, and that line's buffer is wiped in the same way: the drawing of the next line starts up to a line's dots in clocks later, and may be late for it. No interrupt says so |
| A frame begins before the last one is over | What was being shown or drawn is dropped, without an interrupt; both buffers are wiped, a clock a dot |
| Size 0 | Can't be written: sizes are stored less one |
| `SCREEN` wider than `LINE_WIDTH` | The width is `LINE_WIDTH` |
| A window that ends before it starts | Nothing is inside it |

## 12. Size and boards

All *estimates*, for the parameters above. For comparison, our VDP1 is 3,887 LUTs, 2 block RAMs and
2 DSPs, synthesised alone.

| Part | LUTs | Block RAM (36 Kb) | DSPs |
| --- | ---: | ---: | ---: |
| Registers, list, find | 1,200-1,700; **1,343** (*RTL*) | 4.5 (table, line lists); **4** (*RTL*) | 0 |
| Setup, walk, cache, AXI, and picking the four texels | 1,900-2,900 without the picking; **3,531** (*RTL*, with the windows) | 4 (texture data); **4.5** (*RTL*, with the tags) | 2; **3** (*RTL*) |
| Texels, palette, filter | 1,200-1,800 with the picking; **853** (*RTL*, with the tint) | 4 (the palette, four times); **4** (*RTL*) | 15-27; **23** (*RTL*) |
| Tint, compose, collision, mix | 1,200-1,600; **369**, or **406** with `BG_IN` (*RTL*) | 3 (line buffers); **3** (*RTL*) | 10; **13** (*RTL*) |
| **Total** | **5,500-8,000**; **6,096**, or **6,133** with `BG_IN` (*RTL*) | **about 16**; **15.5** (*RTL*) | **27-39**; **39** (*RTL*) |

The *RTL* figures are from Yosys for the 7 series, each module alone: registers 789 LUTs and 556
flip-flops, list 397 and 243, find 157 and 93 (48 of its LUTs as memory for the line lists), walk 916 and
1,296, cache 2,615 and 2,415 (376 of its LUTs as memory for the FIFO and the reads), colour 853 and 576, line buffers
319 and 252, mix 50 and 68: 6,096 LUTs and 5,499 flip-flops. With `BG_IN` mix takes 87 and 116, so all of it 6,133 and 5,547. (That
is with `-nowidelut` for mix alone: without it this Yosys copies the comparison of the priorities into each of the 33 bits that
it clears, 185 LUTs.) List and find are as step 3 measured them. Collisions took 83 LUTs and 88
flip-flops, more than half of them in the line buffers, and no block RAM or DSP: with them it was 6,091 and 5,488, before them 6,008 and 5,400. Windows and mesh took 107 LUTs and 100 flip-flops, all in the walk, and no block RAM or DSP: before
them it was 5,901 and 5,300. Step 6, counted the same way, was 5,833 LUTs, 5,034 flip-flops, 14.5 block RAMs and 26 DSPs, so blending took few LUTs, one block RAM and 13
DSPs: 8 for colour times alpha, 5 for S and V in the filter, 4 for `ALPHA`, less 3 that a better written filter saves and
one where red and blue of the backdrop share theirs. Step 6 had doubled what step 5 took, and two thirds of that is in the cache: the four
kept lines are 1,028 flip-flops, and each of the four texels has a way of its own to all of them, about 1,200 LUTs
together (*estimate*). No latches. Of the 39 DSPs ten have no factor above nine bits, those of green and of S and V among them, and
can be LUTs instead.

The estimate for the filter was 1,500 to 2,000 of those LUTs, 1,000 flip-flops, 3 block RAMs and 15 to 27
DSPs. With 256 levels of alpha (D11), colour times alpha is 8 x 9 bits for each of four texels and three
channels. Red and blue of a texel share a DSP, 16 bits apart, so that takes 8 and not 12.

| Board | Share of the chip | Fit |
| --- | --- | --- |
| [QMTECH XC7K325T](../../../../../iadtm_fpga/xilinx/qmtech_xc7k325t/README.md) | 3-4% of the LUTs, 4% of the block RAM, 3-5% of the DSPs | **First target.** `qk7_ddr3_hp` takes this master as it is; DVI out |
| [ZedBoard](../../../../../iadtm_fpga/xilinx/zedboard_xc7z020/README.md) | 10-15%, 11%, 12-18% | The same kind of port, its latency measured. 12-bit VGA |
| [QMTECH EP4CGX150](../../../../../iadtm_fpga/altera/cyclone_iv/qmtech_ep4cgx150/README.md) | Logic fits | Later: 16-bit SDRAM, and its controller needs an AXI front. 320 x 240 is the sensible mode |

A line-buffer dot is 41 bits: C 24, K 9, `PRI` 3, collision 4, and one that says something was drawn.
Each buffer needs one read and one write a clock, whether it is being drawn or shown and cleared.
That takes one and a half block RAMs a buffer.

## 13. The old README's open questions

[EARLIER_DESIGN.md](EARLIER_DESIGN.md), the unit's README until 2026-12-31, describes an earlier design: 16 sprites, Wishbone, a frame buffer, a
Spartan-3 and a chain of four scalers. This proposal keeps its aims (true colour, separate X and Y
scale, alpha, turning, flips, an interrupt a frame) and replaces its structure.

| Question | Proposed answer |
| --- | --- |
| **FIR weights C1, C2, C3** (`FEAT-057`) | **No fixed weights in hardware:** the filter weighs two texels on each axis by where the dot falls between them. For smaller copies of a picture made beforehand, **1, 2, 1**, sum 4: at half size a pattern of single dots should turn into even grey, and of the README's two candidates and the C model's weights only this one does that. With 1, 1, 1 or 1, 4, 1 a third of the pattern is left |
| **Scale up in X and down in Y at once** (`FEAT-057`) | **Yes.** `A` and `D` are separate, and no stage has to come before another |
| **The missing horizontal down-scaler** (`FEAT-057`) | **Not needed.** A step above 1 passes over texels, and at half size the filter gives the mean of 2 x 2. Below half size, use a half-size copy, so that fine detail doesn't flicker |
| Largest sprite, 255? | 1,024 x 1,024 |
| `SP_INDEX` past 15 | No index: the list is in memory |
| Scale values 0 and 9 to 255 | No codes: a step from -32 to 32, negative ones mirror |
| Priority between the 16 sprites | The order of the list |
| Alpha, turning, flips: "not yet supported" | In [steps 4 to 7](#15-build-order) |
| Buffer swap, bus thresholds, RS-232, SRAM timing | They belong to the old system around the engine, and go |

**The C model** [`bmp_scaler.c`](../hvl/c_model/bmp_scaler.c) is where the half-size copies could come from. Compiled
and run on small pictures, it has three faults to correct first:

- Red and blue are swapped in what it writes: `RED` is 0 and `BLUE` 2, but a BMP starts with blue.
- A vertical scale of -1 writes no rows, only a header; its usage text calls -1 a plain copy.
- Scaling up treats the bottom edge differently from the top.

## 14. Verification

As the newest gates here do it: a model written from this document, never from the RTL, and every dot
compared.

- **Reference model**, in C++ as the author chose (2026-12-29), in [`hvl/c_model`](../hvl/c_model): list walk,
  dots, colour, blending, collision, registers. One core with two front ends: a program that needs no
  simulator, and [`sprite_engine_model_pkg.sv`](../hvl/sprite_engine_model_pkg.sv), which a SystemVerilog
  bench calls over DPI. Checked by hand cases first: every example in this document, each blend, each edge.
  How to run both is in the [unit README](../README.md#reference-model).
- **Bench so far** (steps 2 to 7): [`sprite_engine_tb.sv`](../hvl/sprite_engine_tb.sv), with the memory of
  the next item. Random lists, register traffic and rasters go to the RTL and the model; every register read,
  interrupt, table entry and line list is compared, and every dot of every frame; and for collisions the pairs of each line
and the four flags of each dot in the line buffer. Two lists in three are made of likely things, as follows; the others have
anything in their descriptors. Textures
  are random bits in every format, in rows and blocks, with flips, odd row lengths, sizes smaller than the box,
  animation, addresses that go over the end of memory, and 32-byte lines that can't be read; between frames some of
  them change. Half of the sprites are `AFFINE`: a texture onto the box, about the middle at any angle, size and
  slant, or any steps at all, -32 and just under 32 among them, that lead some dot of the box to a texel or just
  past the edge; one in eight repeats, and a fifth of those have a size that isn't a power of two. Half of all
  sprites are smooth, and half of those have `EDGE`. Half have an `ALPHA` under 16 and a third `ADD`; so have palette
  entries, and texels have any alpha, often one next to clear, half or opaque. Most of a frame's sprites have one `PRI`,
  so that several are seen through each other. A quarter has `MESH` and a quarter a window, inside or outside; the windows are
  anywhere, and software moves them in the middle of the picture. From half of a frame's sprites to one in sixty are in a
  collision group, so that in some frames every two groups meet and in others hardly any. By hand come seven layers over the whole screen, the top one with every
  `ALPHA` with and without `ADD`, among them layers so thin that the filter brings their alpha to 0, layers whose sum
  reaches 255, and two `PRI`s where the first dot only adds;
  each window over a white box, inside and outside, with and without `MESH`: the screen itself, single dots, a row, a
  column, off the screen, ending before it starts, and another for each line, written while the line before is drawn or in the
  last clock before the next; for these the bench has a rule of its own, whatever the model says; texels that can't be read
  just under a window's edge;
  pairs of boxes that share one dot, lie side by side or meet off the screen, in every two groups; up to six boxes with `ALPHA` 0,
  other `PRI`s, windows and meshes, or behind one that hides them all; a texture at any angle, sharp or smooth, against an invisible
  box over the whole screen, at times with single texels so nearly clear that the filter brings some of their dots to nothing, or with a row that can't be read;
  frames that end early in between; and a line cut short about the first dot in which two groups meet. For these too the
  bench has a rule of its own;
  every format at eight angles over each side of the screen, sharp, smooth and with `EDGE`; sprites at full size, whose
  smooth picture has to be their sharp one dot for dot, whatever the model says; textures that end in the middle of
  the picture where they repeat, up to 1,024 wide and high; smooth sprites with 32 bytes that can't be read, which may
  hold no more than one neighbour of one dot; rows as far apart as the cache is large, and the
  largest box at the ends of the range, with sums that 32 bits would mistake for others. Memory answers at once,
  after 20 to 60 clocks, after 60 to 300, or always after the same time. The display takes dots at its own pace or
  stops. To cut a line short the bench picks a dot, tells the model, and begins the next line in the clock that
  writes it. `sprite_engine_small_tb` is the same with 16 sprites, 8 on a line and 64 dots, 2 KB of cache and 16
  dots in the FIFO, so that the limits are met often.
- **With a background:** `sprite_engine_bg_tb` is the small one again with `BG_IN`, and all of the above goes on over a background
  whose dots have any colour, and any priority or one about that of the frame's sprites. Its source gives them at
  once, with gaps, or only when it is asked; on one line in fifteen it stops part of the way. While no dot is valid there is
  anything on its wires. The number of dots taken is held against the number shown in every clock. By hand, and by a rule of
  the bench's own: every `PRI` against every priority, for boxes that are opaque, see-through or added, with a box of the same or
  of another `PRI` beneath them, or with none; lines shown twice with another background the second time; the
  engine switched off; the background switched off, in one frame in four; and the clocks to a line's first and last dot. Without `BG_IN` the benches offer a
  background all the same, and the RTL must not take it.
- **Two engines:** [`sprite_engine_two_tb.sv`](../hvl/sprite_engine_two_tb.sv) has one behind the other, port to port, with a model
  each: scene `2_turned` over `10_reef`, dot for dot between the two and behind the second. The display stops on some lines, and
  both are together again on the next. The first version of this bench let it stop on the reef's busiest lines as well,
  and there wiping the buffer made the next line late, as [section 11](#11-at-the-limits) says.
- **Whole scenes:** [`sprite_engine_scene_tb.sv`](../hvl/sprite_engine_scene_tb.sv) runs a scene file as on a
  board, 3,200 clocks a line and a dot every fourth, compares every dot and writes the RTL's picture. In
  `10_reef`, a coral reef of 106 sprites with textures of every format, the busiest line takes 2,793, 2,873 and
  3,017 of its 3,200 clocks with 25, 30 and 39 to a read's first beat. In `11_loop`, a submarine that loops the
  loop, 88 sprites, nearly all scaled, turned or slanted, over water that repeats, it takes 2,822, 2,914 and 3,090.
  `12_smooth` has the same sprites twice, sharp and smooth, all of them cut-outs: 70 sprites, and 2,234, 2,244 and
  2,262 clocks. `13_glow`, the deep sea at night, has every way of blending: neon, a beam and jellyfish that are added or
  see-through, 131 sprites, and 2,882, 2,974 and 3,174 clocks. `14_cabin`, inside the submarine, has all four windows,
  one of them the hole in the hull, and three meshes: 79 sprites, and 2,954, 2,999 and 3,090 clocks. `15_treasure` takes two
  frames: after the first the bench reads `COLLISION` from the RTL and changes the list for it as a game would, so that what lights
  up in the picture is the RTL's answer; 96 sprites, and 1,745, 1,787 and 1,893 clocks. `16_ruins`, a temple under water, has its
  water, columns and sea grass come in as a background of three planes, with sprites before, between and behind them: 32
  sprites, and 1,543, 1,699 and 2,012 clocks. The model's own
  eight scenes are the same from the RTL too.
- **Bench:** the RTL in Verilator 5.052 with an AXI memory that answers after 20 to 60 clocks at
  random, holds back at random, and is shared at times. Whole frames compared with the model.
- **Scenes:** hand-made ones with a purpose (each format, flip, layout, window edge, box partly
  off each side, 0, 45 and 90 degrees, steps at both ends of the range; smooth sprites
  beside clear texels, at every edge with and without `EDGE`, and at size 1, where they must equal sharp
  ones), then random ones.
- **Limits:** every row of [section 11](#11-at-the-limits), checked on the RTL (2026-12-31). Late lines depend on memory
  timing, so there the bench checks that what is shown is the model's picture of the sprites that were drawn. The random frames meet
  all of these; each also has a test by hand, or a count at the end of the run that it came up:

  | Row | Where in `sprite_engine_tb.sv` |
  | --- | --- |
  | More than `LINE_SPRITES` | `limits_by_hand`: the first ones are kept, in the clock that ends the search too. Random lists: who doesn't count |
  | Not drawn in time | `late_by_hand`, and lines cut at a chosen dot, or in the clock that writes their last |
  | Reads still on their way | `late_reads_by_hand`: cut at every dot, then the same by a new frame |
  | Longer than `MAX_SPRITES`; never ends | Random lists, small bench, and the model's hand cases |
  | `TYPE` 3, a format above 4 | The same |
  | Not loaded by line -2 or a new frame | `stops_by_hand`: in every clock. `limits_by_hand`: a frame without a list, or without time for one, while another list is loaded |
  | Next line before the search ends | `clocks_by_hand`; `limits_by_hand`: in each clock about its end |
  | Read answered with an error | `errors_by_hand`, `late_reads_by_hand`, random frames |
  | Slow display, slow background | One line in fifteen stops part of the way, in `sprite_engine_bg_tb` for either reason; in every clock the bench watches that a wipe is needed and no longer than a line |
  | A frame begins early | One frame in twelve, `late_reads_by_hand`; `limits_by_hand`: in each clock about a search's end |
  | Size 0 | Nothing to check |
  | `SCREEN` wider than `LINE_WIDTH` | Random settings, small bench |
  | A window that ends before it starts | `windows_by_hand` |
- **Speed:** clocks a line against `sprite_engine_budget.py`; a large difference in either
  direction is a fault in one of them. The bench works out each line's clocks from its sprites,
  and the RTL takes exactly those; eight upright scenes of the budget give its numbers to the
  clock, and 88 turned, scaled and smooth ones the script's own number for every line (`make budget_check`).
- **Planted faults:** at least 40 in copies of the RTL, all caught or explained. For step 2: 71, all caught. For step
  3: 87, 85 caught and two explained. For step 4: 96 planted, 91 caught. One showed spare
  logic, now gone. Three draw as opaque what only step 7 can draw, a sprite or a palette entry with `ADD` and a texel
  that is partly see-through; the bench gives the RTL none. The last lets a dot without a texel count when the tag of
  the dot after it is looked up, which can't happen until sprites turn; step 5's bench catches it. Eleven of the 91
  slipped through at first, so the bench now also cuts a line short at every dot while reads are on their way,
  begins a frame there, and draws before the tags are cleared. For step 5: 66 planted in the walk and the cache, all
  caught. Seven slipped through at first, since the bench had clipped nearly every U0 and V0 it made up; then two,
  since no V went out by 2^32 and no dot drove the line of the dot before it out of the cache. The bench now has all
  of these. More seeds then showed two rare mistakes of the bench, from step 4: it timed a line without textures
  after one that was cut short, though its dots wait for that one's reads, and it expected `BUS_ERR` from a dot that
  the end of a frame had kept from being drawn. For step 6: 91 planted in the walk, the cache, the filter and the line
  buffers. 88 are caught, and three showed spare logic, now gone: `EDGE` needs no check for `SMOOTH` or `WRAP`, and a
  clear dot may write its `PRI`. Two slipped through at first, an address compared without its highest bit and
  `BUS_ERR` from a dot that a new frame drops, and `BUS_ERR` missing for a neighbour alone was caught only now and
  then. The bench has these now. The bench found
  two faults of the RTL's first version: it didn't look at `PRI` where a soft edge lets another sprite through, and at
  the end of a repeating texture of 1,024 texels a sum went round in 10 bits. The picture didn't show the second, since
  that texture was clear; the line's clocks did. More seeds showed a mistake of the bench from step 4: it didn't go
  round at the end of memory when it worked out a line's clocks. For step 7's blending: 91 planted in
  the walk, the filter and the line buffers, 89 caught. Two change nothing: a dot of another `PRI` beneath one that is
  covered whole, to which nothing is added any more, and a `PRI` left behind in a place that is cleared, where the bit
  that says something was drawn is 0. The first will count once there is an incoming background. No fault slipped
  through at first, and none was found in the RTL, the model or this document. For windows and mesh: 48 planted in the
  walk and the registers, all caught. At first four slipped through, a window's columns or rows compared without
  their highest bit, since no window began past 511; the bench now has such windows. More seeds showed a mistake of the bench from step 3: in one
  run in fifteen the frames by hand after the stopped lists began with a display that took only some of each line's dots, so
  most of them weren't compared. The new rule for windows found it, and the bench now checks that the display takes all.
  For collisions: 80 planted in the walk, the filter, the line buffers and the registers, all caught. At first two slipped through: a dot
  that the filter brings to nothing though its nearest texel isn't quite clear, and the pairs of a dot that a late line drops, taken
  one clock too soon. Two more were caught only now and then: a neighbour that can't be read, and pairs left over from a
  frame that ended early. The bench has all four by hand now. None was found in the RTL, the model or this document.
  For the background: 60 planted in the mixer, the line buffers and the wiring, in the engine with `BG_IN` and in the one without. Two that
  slipped through showed spare logic, now gone: the mixer looked at whether a sprite had been drawn, which C and K say already.
  Of the other 58, 57 are caught and one changes nothing. None was found in the RTL, the model or this document.
  Two of fourteen other seeds showed a mistake of the bench in the collisions' step: it looked at the last line's groups with the
  width of the frame that came next, when the test had set that one clock before.
  For `MIX` and the line table: 36 planted in the colours, the search, the walk and the registers, all caught. By hand come every
  `MIX` over clear, half and opaque texels, and boxes shifted to just on and just off either side of the screen, for both of which the bench has a rule of its
  own. More seeds showed one more mistake of the bench: when a frame ends early its last line is still being drawn for a while, with what software sets for the
  next frame, and the bench compared that line's clocks and groups. It no longer does.
  For the limits, row by row: 48 planted in the list loader, the search, the cache, the line buffers and the registers. 42 were caught at
  once. Five slipped through all three random benches: `LATE` for a search that ends in the very clock of the next line, `LATE` beside `OVER`
  there, a search that a new frame doesn't stop, and a list that begins though its frame has none, or after its line -2. The bench
  now has `limits_by_hand` for them, and the RTL passes it unchanged. The last changes nothing: a wipe that the next line cuts short
  needn't be remembered, since lines are further apart than a wipe is long ([section 9](#9-interfaces)). None was found in the RTL, the model or this document.
- **Synthesis:** Yosys for size and latches, Vivado for timing, once step 8 is through.

## 15. Build order

Each step ends with its own bench passing, the earlier ones still passing, and the documents updated.

| Step | Adds | Closes when |
| --- | --- | --- |
| 1 | The reference model, its hand cases, and a tool that turns BMP pictures and a scene file into textures and a list | The hand cases pass (2026-12-29: 274 checks), and the author has seen pictures from the model |
| 2 | Registers, list loader, find | Random lists give the model's table and line lists, with links, calls, skips, origins and all list errors (2026-12-29: 2,150 frames in two sizes, every one equal) |
| 3 | Line buffers, show, `SOLID` sprites, opaque only | Frames of coloured boxes match: the first picture (2026-12-29: 6.3 million dots in two sizes and a whole scene, every one equal) |
| 4 | Textures: cache, AXI, all formats, rows and blocks, flips, palette | Upright sprites match at every memory speed, and the clocks agree with the budget (2026-12-29: 7.8 million dots in two sizes and two whole scenes, every one equal, and every line's clocks) |
| 5 | Scaling and turning, `WRAP` | Scaled and turned scenes match (2026-12-29: 9.5 million dots in two sizes and three whole scenes, every one equal, and every line's clocks) |
| 6 | The filter: four texels a dot, the kept lines, `EDGE`; and from step 7 the blending of opaque sprites front to back, K and `PRI` in the line buffer and the mix with `BACKDROP`, since a soft edge covers a dot in part | Smooth scenes match, and at size 1 upright they equal the sharp ones (2026-12-29: 8.8 million dots in two sizes and four whole scenes, every one equal, and every line's clocks) |
| 7 | Alpha of a sprite and of a texel, `ADD` of a sprite and of a palette entry; then windows, mesh, a background and priority against it, collision | Every blend and effect matches (blending, 2026-12-30: 13.4 million dots in two sizes and eleven whole scenes, every one equal, and every line's clocks; windows and mesh, 2026-12-30: 15.6 million dots in two sizes and fourteen whole scenes, the same; collision, 2026-12-30: 21.9 million dots in two sizes and fifteen whole scenes, the same, with every line's pairs and every dot's flags; the background, 2026-12-30: 35.3 million dots in two sizes, with and without a background, in sixteen whole scenes and in two engines at once, the same) |
| 8 | The limits, counters and errors; planted faults; random scenes in quantity | [Section 11](#11-at-the-limits) is checked row by row (2026-12-31: 48 faults planted for it, 47 caught and one without effect; the table is in [section 14](#14-verification)) |
| 9 | Synthesis, timing, and a demo on a board: moving, turning, smooth and see-through sprites | It runs on the board, and `STAT_LINE` agrees with the budget (2026-12-31: it draws Charon in Greek on the ZedBoard, and `STAT_LINE` agrees in 101 scenes, [section 10](#10-memory-clocks-and-budget)) |

After step 7 came `MIX` and the line table with `WAVE` (2026-12-31), the small effects.

Later, if wanted: two dots a clock through even and odd line-buffer
halves as in `ng_sprite.sv`, tile maps, mosaic, and ending a line early once every dot is covered.

## 16. Not checked

- **The reference model** has run in Verilator 5.020 and 5.052 and in Questa 2021.1. It has no clocks:
  `STAT_LINE` reads 0, and which lines are late is told to it.
- **The RTL** has run in the same three.
- **A background from a real source.** The benches' source and a second sprite engine have been behind it, but no tile plane,
  camera or console yet.
- **100 MHz.** Vivado 2024.2 meets it for the ZedBoard's part, the engine alone and without `BG_IN`, by 0.478 ns (2026-12-30), since the
  line buffer's dot is held before the mix multiplies. A design around it, `BG_IN` and the Kintex-7 are open. Slow paths are picking a texel's 32 bits out of the four
  kept lines, one level of the filter in a clock, 25 x 9 bits and an addition, and the products of the blending. With
  `BG_IN` there is one from `i_pix_ready` through `o_bg_ready` into the source, longer with each engine in a chain.
- **The Kintex-7's memory.** Its 300 ns rests on an assumed delay inside AMD's controller, and the
  board has not run. The table in [section 10](#10-memory-clocks-and-budget) shows that 385 ns changes little.
- **Sharing the memory** with a console, or with a program that reads much more than Charon does. With Charon, its SH-2 and the triangle engine it is measured, [section 10](#10-memory-clocks-and-budget).
- **Single dots on a board.** They were compared in simulation; on the ZedBoard the picture has only been looked at.
- **Sizes** in [section 12](#12-size-and-boards) are estimates by part, not synthesis.
- **The consoles** were read as RTL. Several were written from documents or other models rather than
  measured hardware (their own documents say which), so section 3 describes our versions of them.

## 17. Found in the consoles while reading

By reading only, not simulated, and neither touches this engine:

- **TurboGrafx-16, `tg16_vdc_render.sv`:** its header says a 17th cell on a line sets `o_overflow`.
  Once exactly 16 cells are kept, `r_ev_stop` ends the search, so the flag is set only when a sprite
  two cells wide arrives with 15 kept. No bench checks the flag.
- **Master System, `sms_vdp_render.sv`:** the sprite slots change at the end of the first clock of a
  new line, the clock that already asks for slot 2's first pattern byte. So slot 2 gets that byte for the old
  line's sprite on the first of the two VGA lines, and the right one on the second.
