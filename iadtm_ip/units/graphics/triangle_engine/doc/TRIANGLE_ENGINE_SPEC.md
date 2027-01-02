# Triangle engine: design specification

Author: Kyle D. Gilsdorf. **Status (2026-12-31): steps 2 to 5 are built: triangles of one colour, shaded, see-through or textured, depth and added light, in RTL that
draws dot for dot what the [model](../hvl/c_model/triangle_engine_model.cpp) does. It is in Greek, behind the sprites.** T1 to T6 are those of the
[plan](../../../consoles/greek/doc/GREEK_3D_PLAN.md); T1, T2 and E1 are confirmed (2026-12-31); E2 to E8 are built as proposed.

Figures marked *model* were counted by the C++ model in the scenes `pill`, `lift` and `corridor`. *Measured* means in simulation of the RTL, of Greek where it says so, or in a Vivado build. All others are *estimates*.

1. [What it does](#1-what-it-does)
2. [Decisions](#2-decisions)
3. [What the program writes](#3-what-the-program-writes)
4. [Setup, once a triangle](#4-setup-once-a-triangle)
5. [Which dots are drawn](#5-which-dots-are-drawn)
6. [Depth, texture and colour](#6-depth-texture-and-colour)
7. [Registers](#7-registers)
8. [Interfaces](#8-interfaces)
9. [Blocks](#9-blocks)
10. [Clocks](#10-clocks)
11. [At the limits](#11-at-the-limits)
12. [Size](#12-size)
13. [Verification](#13-verification)
14. [Open](#14-open)

## 1. What it does

- **Triangles in space**, 320 x 240, each dot shown 2 x 2, behind or in front of the sprites of the [sprite engine](../../sprite_engine/README.md). 640 x 480 as a mode.
- **Up to 1,024 triangles a picture** that face the viewer, from up to 2,048 corners.
- **One colour, shaded, or textured** in perspective; see-through, or added to what is behind as light; textures with holes.
- **A depth buffer of one line**, so triangles come in any order and may cut through each other. Only glass and added light have to come last.
- **No frame buffer.** Each line is made just before it is shown.

It doesn't turn or project anything, and it doesn't cut triangles at the front of the view: the program does. It has no smooth textures, no fog, and no smoothed edges.

## 2. Decisions

| # | Question | Decision | Why |
| --- | --- | --- | --- |
| E1 | How many triangles | **1,024 kept, 2,048 corners.** Confirmed | The lift ride has 610 and 1,533 (*model*), so 512 and 1,024 would not do. It costs 18 more block RAMs than 512 |
| E2 | How exact | **The widths in sections 3 to 6.** What does not fit is cut off at the top | Against the first model, with wider numbers, at most 0.3% of the dots of any scene change by more than 1 of 255 |
| E3 | Division | **One slow divider for setup, fast ones in a row for edges and textures** | Every result is exact, so the model and the RTL can be compared dot for dot. No tables of reciprocals |
| E4 | Texture cache | **8 KB, 128 rows of 64 texels, two places for each, and up to 8 reads on their way while drawing goes on** | If drawing stopped for each read, the lift ride's worst line would take 6,923 of 6,400 clocks (*model*, 40 clocks a read) |
| E5 | Textures | **8 bits a texel, 256 colours of its own**, 8 to 1,024 texels each way, powers of two | One size keeps the cache small. The city, the hospital and the pill manage with it |
| E6 | Corners stay in memory | **A program writes only the words that change** | Colour and texture place of a corner seldom change, so moving it is 2 words, not 4 |
| E7 | Clear or see-through | **Both: added light, and see-through in eighths** (step 4, 2026-12-31) | Eighths need no multipliers of the DSP kind. The program has to hand glass over far before near; for a round body that is its far side, then its near one |
| E8 | Emptying a line | **A flag for each dot,** cleared in 20 clocks, or 40 in the 640 x 480 mode. Until 2027-01-01 each line was wiped dot by dot, in 320 or 640 | 640 of 3,200 clocks were too many: [Hidden dots](HIDDEN_DOTS_SPEC.md) |

## 3. What the program writes

All of it goes into the engine's own memory, never through the DDR; only textures are there.

**A corner**, 4 words, in the window of [section 7](#7-registers):

| Word | Bits | Name | Meaning |
| --- | --- | --- | --- |
| 0 | 31:16 | `X` | Signed, in 1/16 of a dot: -2,048 to 2,047.9 |
| 0 | 15:0 | `Y` | The same, down |
| 1 | 31:16 | `W` | 65,535 x nearest / depth, unsigned, at least 1. *Nearest* is where the program cuts off, so near is large |
| 1 | 15:0 | | 0 |
| 2 | 31:16 | `U` | Across the texture, unsigned, in 1/16 of a texel |
| 2 | 15:0 | `V` | Down the texture |
| 3 | 23:0 | `RGB` | 0 to 255 each. With a texture 128 leaves it as it is, 255 is twice as bright |

Large walls near the viewer reach far off the screen: a wall of the lift ride came to 6,800 dots. **The program cuts them** at 2,000 dots from the middle
or makes them of smaller pieces.

**A triangle**, 2 words, one after the other into `TRI_A` and `TRI_B`:

| Word | Bits | Name | Meaning |
| --- | --- | --- | --- |
| A | 31 | `TEXTURE` | It has one |
| A | 30 | `ADD` | Added to what is there, as light. Compares depth, doesn't write it |
| A | 29 | `BOTH` | Seen from both sides |
| A | 28 | `HOLES` | Texel 0 isn't drawn |
| A | 24:22 | `CLEAR` | So many eighths of what is behind it are seen, 0 to 7; 0 is solid. Compares depth, doesn't write it. With `ADD` the light is weaker by as much |
| A | 27:25 | `PRI` | A sprite is in front if its own `PRI` is as large or larger |
| A | 21:11, 10:0 | `P1`, `P0` | Corners |
| B | 22 | `THROUGH` | [Fog](FOG_SPEC.md) doesn't cover it: it shines |
| B | 21:16 | `TEX` | Which of 64 textures |
| B | 10:0 | `P2` | Corner |

Seen from its front, `P0`, `P1`, `P2` go clockwise.

**A picture:** the program waits for `FREE`, writes corners, then triangles, then `COMMIT`. A triangle is worked out from its corners
as soon as it comes, so they have to be there before it, and stay as they are until `FREE`. When all are worked out, `READY` is set, and the set is shown from the next `i_frame_go` on, which sets `FREE`
again. **Sprites that stand in the 3D picture** need the same moment: the program gives the sprite engine its new list only when `READY` is set, before that `i_frame_go`.

## 4. Setup, once a triangle

With corners p, q, r = `P0`, `P1`, `P2`, all in whole numbers:

1. `area = (q.x - p.x)(r.y - p.y) - (r.x - p.x)(q.y - p.y)`, 35 bits. If it is negative and `BOTH` is set, q and r change places and its sign turns.
   If it is still not above 0, the triangle is left out.
2. Its first and last line, from the least and the greatest y over 16, kept within 0 to 479 in both modes, so that `CTRL` may change after setup. If none is left, it is left out.
3. For each quantity `a` that it needs, a plane over the screen. F is the number of bits after the point; `/` cuts off toward 0:

```text
dx = ((a1 - a0)(r.y - p.y) - (a2 - a0)(q.y - p.y)) * 2^(F + 4) / area        a0, a1, a2: at p, q, r
dy = ((a2 - a0)(q.x - p.x) - (a1 - a0)(r.x - p.x)) * 2^(F + 4) / area
at = a0 * 2^F + ((dx (8 - p.x) + dy (8 - p.y)) >> 4)                         at the middle of dot (0, 0)
```

| Quantity | F | Bits kept, with sign | Planes |
| --- | ---: | ---: | ---: |
| `W` | 18 | 35 | 1 |
| Red, green, blue | 12 | 21 | 3 |
| `U` x `W`, `V` x `W` | 4 | 37 | 2 |

`U` and `V` are not even over the screen, but `U` x `W` and `V` x `W` are; that is what makes textures right in perspective.

**Cutting off at the top is safe.** Far outside a narrow triangle a plane has huge values that don't fit, and nobody asks for them. Inside it, the value lies between those of
the corners and fits, and sums that overflow on the way come out right. Until `at` is done, `dx` and `dy` keep four bits more, for the `>> 4`.

## 5. Which dots are drawn

A dot belongs to a triangle if its middle is inside; if it is exactly on an edge, only for a left or an upper one. So two triangles that share an edge
leave no gap and draw no dot twice. For each edge, from corner a to the next one b, on line y:

```text
ex = a.y - b.y      ey = b.x - a.x
e  = ex (8 - a.x) + ey (16 y + 8 - a.y) - (0 if ex > 0, or ex = 0 and ey > 0; otherwise 1)
ex > 0:  left  = the largest of itself and  -floor(e / 16 ex)
ex < 0:  right = the smallest of itself and  floor(e / -16 ex)
ex = 0:  nothing on this line if e < 0
```

`left` begins at 0 and `right` at the last dot. If `left` is beyond `right`, there is nothing.

## 6. Depth, texture and colour

A line begins with its backdrop's colour, `PRI` 0 and depth 0. For each triangle in the order in which they were written, and each of its dots, with the
planes' values `at + dx x + dy y` at that dot:

1. **Depth:** `w` = the value of `W`, not below 0, `>> 14`: 20 bits, 4 of them after the point. The dot is drawn if `w` is greater than what the depth buffer has. So of two that are equally far away the first stays.
2. **Texel:** `u` = the value of `U` x `W`, not below 0, divided by `w` (at least 1), at most 65,535, then `>> 4`. The same for `v`. Both repeat at the texture's size. The byte at
   `address + v * width + u` picks one of 256 colours. With `HOLES`, 0 ends it here.
3. **Colour:** each of red, green and blue is the plane's value `>> 12`, kept within 0 to 255; with a texture that times the texel's `>> 7`, at most 255. Then the [fog](FOG_SPEC.md#3-what-it-does-to-a-dot), if there is any.
4. **Into the line:** each colour becomes `(own (8 - CLEAR) + there n + 4) >> 3`, at most 255; n is 8 with `ADD` and `CLEAR` without. A solid one, with neither, so replaces what is there, and depth and `PRI` with it.
   With `ADD` or `CLEAR` depth and `PRI` stay as they are.

So **glass and light come after everything solid**, and glass far before near: a solid triangle behind glass that comes later would cover it. And since their `PRI` doesn't count, neither lies over a sprite that is in front
of what is behind them.

## 7. Registers

32 bits, one APB slave of 64 KB. In Greek at H'2010000. The first registers are as in the sprite engine.

| Offset | Name | | Meaning |
| --- | --- | --- | --- |
| 0x0000 | `ID` | RO | 0x54450002: "TE", version 2, with the geometry unit |
| 0x0004 | `CAP` | RO | 31:16 corners, 15:0 triangles |
| 0x0008 | `IRQ_STATUS` | W1C | 0 `READY`, 1 `FREE`, 2 `LATE` a line wasn't finished, 3 `OVER` too many triangles, 4 `BUS_ERR`, 5 `MISUSE` written while not `FREE`, 6 `CUT_OVER` |
| 0x000C | `IRQ_ENABLE` | RW | |
| 0x0010 | `IRQ_RAW` | RO | |
| 0x0020 | `CTRL` | RW | 0 enable, 1 double: 320 x 240. Taken over at `i_frame_go`. Not enabled, `o_bg_on` is 0, so that the sprite engine shows its own `BACKDROP`; the picture has this engine's backdrop only |
| 0x0024 | `STATE` | RO | 0 `FREE`, 1 `READY`, 2 triangles wait or are worked out, 3 corners or triangles wait for the geometry unit |
| 0x0028 | `COMMIT` | WO | The set is complete |
| 0x0030 | `TRI_A` | WO | This and `TRI_B` take whole words only; corners go by the byte strobes |
| 0x0034 | `TRI_B` | WO | Hands the triangle over. 1,024 can wait for setup; while 16 wait before that, the write waits |
| 0x0040 | `TEX_NUM` | RW | 5:0 texture for the next write |
| 0x0044 | `TEX_DAT` | WO | 31:6 address, 5:3 log2 of the width less 3, 2:0 log2 of the height less 3; then the next one |
| 0x0048 | `PAL_ADR` | RW | 7:0 |
| 0x004C | `PAL_DAT` | WO | 23:0 RGB; then the next one |
| 0x0050 | `BACK_ADR` | RW | 8:0 line |
| 0x0054 | `BACK_DAT` | WO | 23:0 RGB of the backdrop on that line; then the next one |
| 0x0060 | `STAT_SET` | RO | 26:16 triangles kept, 10:0 handed over, 2,047 at most |
| 0x0064 | `STAT_LINE` | RO | 31:16 the busiest line, 15:0 its clocks; last picture |
| 0x0068 | `STAT_LATE` | RO | 15:0 lines not finished; last picture |
| 0x006C | `STAT_READS` | RO | 31:0 rows fetched for textures; last picture |
| 0x0070-0x008C, 0x1000-0x13FF, 0x4000-0x7FFF | | | Corners in space and matrices: the [geometry unit](GEOMETRY_UNIT_SPEC.md#3-registers) |
| 0x0090 | `STAT_PASSED` | RO | 31:0 [hidden dots](HIDDEN_DOTS_SPEC.md) that took no clock of their own; last picture. Few of many hidden ones: near triangles should come first |
| 0x0094 | `FOG_COLOR` | RW | 31:24 the most that [fog](FOG_SPEC.md) may hide, of 255; 23:0 its RGB. This and the next two are taken over with the set that is shown next |
| 0x0098 | `FOG_FROM` | RW | 15:0 `W` at which it begins; 0: no fog |
| 0x009C | `FOG_STEP` | RW | 15:0 how fast it grows |
| 0x8000-0xFFFF | `CORNER` | WO | 2,048 corners of 4 words |

Textures, palette and backdrop have one set only: a change shows at once, so it belongs right after `i_frame_go`. The same goes for the texels in memory: the engine forgets all rows at `i_frame_go`, and keeps those that it reads after it.

## 8. Interfaces

| Group | Signals | Notes |
| --- | --- | --- |
| Clock, reset | `i_clk`, `i_rst_n` | 100 MHz, one clock for everything; reset is synchronous |
| Registers | APB4 slave, 16-bit address, `o_irq` | `o_pready` low while `TRI_B` or `RUN` waits |
| Memory | AXI read master, 64 bits | Aligned INCR bursts of 8 beats, one row of 64 texels; one ID, up to 8 on their way; `o_rready` is always 1 |
| Raster | `i_frame_go`, `i_line_go`, `i_line` | The display's lines, from -2, as the sprite engine's when that one doesn't show its lines twice. In Greek a line is 3,200 clocks |
| Picture | `o_bg_on`, `o_bg_valid`, `i_bg_ready`, `o_bg_rgb`, `o_bg_pri` | To the sprite engine's [background](../../sprite_engine/doc/SPRITE_ENGINE_SPEC.md#9-interfaces), with `BG_IN` = 1, by its rules: what is left of a line at `i_line_go` is dropped |

**Double:** engine line k is shown on screen lines 2k and 2k + 1, each dot sent twice. It is drawn from `i_line_go` with `i_line` = 2k - 2 on, for two screen lines: 6,400 clocks.
Line 0 is drawn during lines -2 and -1, which the raster already has. In the 640 x 480 mode line n is drawn during n - 1.

## 9. Blocks

```text
 APB --> registers --> corners --> setup --> planes, 2 sets --> find --> edges --> walk --> texture --> line, 2 --> background
                       triangles     |                               |                   | ^        depth
                                  divider                         divider               v |
                                                                                      cache <--> AXI
```

| Block | What it does |
| --- | --- |
| `triangle_engine_regs` | APB, the queue of triangles, the tables |
| `triangle_engine_geometry`, `triangle_engine_gate` | The [geometry unit](GEOMETRY_UNIT_SPEC.md#8-blocks-and-size): turns corners, and decides which triangles go on |
| `triangle_engine_setup` | Section 4, with one divider of a bit a clock |
| `triangle_engine_find` | Goes through all triangles of the set for each line, one a clock, and queues those on it |
| `triangle_engine_edges` | Section 5: a divider of 10 steps in a row, which takes an edge a clock, so a triangle every 3 |
| `triangle_engine_walk` | The planes' values at the first dot, [one triangle's after another's](TWO_DOTS_SPEC.md#4-p1-in-rtl), then a dot a clock, or [four that are hidden](HIDDEN_DOTS_SPEC.md#4-hidden-dots-four-at-a-time) |
| `triangle_engine_texture` | Steps 2 and 3 of section 6. Two dividers in a row, 12 steps each, since the quotient's 4 lowest bits are not needed; then the cache, whose queue holds up to 64 dots while rows are on their way. A row goes straight into its place, so a miss waits while a dot in the queue still needs what is there; finding that out takes each miss a clock of its own. It also keeps two dots of one column four clocks apart |
| `triangle_engine_fog` | [Fog](FOG_SPEC.md): how much, from the dot's depth while its texel is looked up, and the mix, three clocks |
| `triangle_engine_line` | Steps 1, 3 and 4 of section 6. Two lines of colour and `PRI`, one shown while the other is drawn, the depth, and a [flag for each dot](HIDDEN_DOTS_SPEC.md#3-a-line-that-neednt-be-wiped) that says whether it has been drawn. A dot takes four clocks from being read to being written, and `triangle_engine_texture` leaves just as many between two of the same column, so the next sees it |

Depth is compared three times: in front of the walk, so that four hidden dots can be passed over at once; before the division, so that hidden dots fetch nothing; and when the dot is drawn, which is the one that counts.

## 10. Clocks

**The SH-2.** *Measured* before: 590 clocks to turn, project and hand over a corner, 50 a triangle. The lift ride has 885 different points in space, 1,533 corners (some differ only in
colour or texture place) and 740 triangles (*model*):
about 560,000 of a picture's 1,680,000 clocks, and more for the extra corners and for cutting. It fits a scene of its own. *Measured* in Charon's lift rides, up to 399 shapes of 937 points and up to 733 triangles kept: 1,325,000 to 1,490,000 clocks a picture with all else that the game does, since each point is turned once, in 32 bits, and
only places and `W` are written again (E6); 3,400,000 when each corner was worked out by itself in 64 bits. Beside a full fight, which takes up to 1,030,000 (*measured*), it would be too tight. With the [geometry unit](GEOMETRY_UNIT_SPEC.md) the same rides take 455,000 to 524,000 (*measured*, four places).

**Setup.** A plane's numerator has 57 bits for `W`, 43 for a colour and 59 for `U` x `W`, so the 12 divisions take 608 clocks, and with the rest about 650. 1,024 triangles: 670,000 clocks. It
works while the SH-2 is still at the next ones.

**The RTL of step 2,** without textures, *measured* when each line was still wiped: that takes 320 clocks, and a triangle on it takes its dots and 3.

| Picture | Handed over, kept | Set ready after | Busiest line of 6,400 |
| --- | ---: | ---: | ---: |
| `pill`, 20 | 768, 352 | 155,067 | 660 |
| `lift`, 8 | 693, 531 | 167,719 | 2,823 |
| `lift`, 100 | 732, 602 | 187,177 | 2,922 |
| `corridor`, 40 | 202, 118 | 46,045 | 837 |

The bench hands triangles over as fast as the engine takes them; those that are turned away cost setup little.

**The RTL with textures,** *measured* in the same pictures. The memory answers a read after 0, 40, 100 or 200 clocks; Greek's DDR model takes 25 to 33, now and then 40 more:

| Picture | Rows fetched | Busiest line of 6,400, at 0 | 40 | 100 | 200 |
| --- | ---: | ---: | ---: | ---: | ---: |
| `pill`, 20 | 661 | 537 | 537 | 606 | 1,006 |
| `lift`, 8 | 4,761 | 2,546 | 2,698 | 3,534 | 5,132 |
| `lift`, 100 | 6,453 | 2,567 | 2,896 | 3,647 | 6,075 |
| `corridor`, 40 | 893 | 618 | 698 | 1,040 | 1,740 |

With wiping it was 686, 3,058, 3,219 and 982 at 40.

So reading ahead does what it is for: at 40 clocks waiting costs the lift ride 13%, and at 200 it still finishes in time, but only just. A triangle costs its dots, and at least 11 clocks if it has a texture, 9 if it hasn't.

**In Greek** the corridor of `sw/corridor`, with up to 21 sprites that read the DDR at the same time, takes at most 1,428 of 6,400 clocks a line at 320 x 240 and 2,164 of 3,200 at 640 x 480,
and fetches up to 10,945 rows a picture, 42 MB/s (*measured* in simulation).

**A line with textures,** 6,400 clocks, as the model counted it beforehand. A triangle takes its dots and 12 clocks:

| Scene | Triangles kept | Corners | Busiest line | If it stopped for each read | Textures |
| --- | ---: | ---: | ---: | ---: | ---: |
| `pill` | 356 | 605 | 850 | 1,381 | 3.0 MB/s |
| `lift` | 610 | 1,533 | 3,949 | **6,923** | 29 MB/s |
| `corridor` | 138 | 224 | 892 | 1,512 | 4.7 MB/s |

All *model*; a read is taken as 40 clocks.

## 11. At the limits

| What | Then |
| --- | --- |
| A line isn't finished in time | It is shown as far as it got, later triangles missing; `LATE`. If not even its flags were cleared, the rest is from an older line. Reads on their way are waited for and not drawn, and the next line begins |
| The set isn't ready at `i_frame_go` | The last one is shown again |
| More than 1,024 triangles kept | The rest is left out; `OVER` |
| A corner number of one never written | What the memory has: a wrong triangle, nothing worse |
| A read comes with an error | Its texels are 0; `BUS_ERR` |
| Written while not `FREE` | Ignored; `MISUSE` |
| `W` = 0 | Never drawn, since depth begins at 0 |

## 12. Size

| Memory | Bits | Block RAMs of 36 Kbit |
| --- | --- | ---: |
| Planes: 628 bits a triangle, 1,024, two sets | 2,048 x 648 | 36 |
| Corners | 2,048 x 104 | 6 |
| First and last line of each triangle | 2,048 x 18 | 1 |
| Cache, with tags | 1,024 x 64, and tags | 2.5 |
| Lines, depth, palette, backdrop | | 3 |
| The [geometry unit](GEOMETRY_UNIT_SPEC.md#8-blocks-and-size)'s | | 5.5 |
| **All** | | **about 54** |

**Alone** in Vivado 2024.2, xc7z020-1, 100 MHz, between registers (*measured*):

| | LUTs | Registers | Block RAMs | DSPs | To spare |
| --- | ---: | ---: | ---: | ---: | ---: |
| Step 2, no textures | 2,377 | 2,659 | 34 | 10 | 0.70 ns |
| Step 5, everything | 4,751 | 4,867 | 51 | 10 | 0.31 ns |
| With the geometry unit | 6,315 | 5,661 | 56.5 | 17 | 0.29 ns |
| With [flags and the look ahead](HIDDEN_DOTS_SPEC.md) | 6,960 | 6,001 | 58.5 | 17 | 0.45 ns |
| With [fog](FOG_SPEC.md) | 7,139 | 6,458 | 58.5 | 21 | 0.49 ns |
| With [starts of 6 clocks](TWO_DOTS_SPEC.md#4-p1-in-rtl) | 7,320 | 7,102 | 58.5 | 21 | 0.26 ns |

The slowest path is in `triangle_engine_line`: what is in the line, weighed and added to the dot. The 512 LUTs of memory in it are the queues and the tags.

**The block RAMs are more than the plan's 20 to 33.** With 512 triangles they would be about 31, and the lift ride would have to lose some of its city.

## 13. Verification

- **The model first.** It is driven by the same register writes as the RTL.
- **Hand cases** for the model: two triangles that share an edge, one of a single dot, one narrower than a dot, corners at the ends of every range, equal depth, `HOLES`, a texture that repeats.
- **RTL against model, every dot,** in Questa and Verilator: random triangles of all kinds, the three scenes, and memory that answers after 0 to 1,200 clocks, with gaps, and now and then with an error; textures anywhere in 4 GB, and pairs of them one address bit apart. Lines that are late are compared as far as they got.
- **Setup by itself:** each plane, bit for bit, with random corners of the whole range.
- **Alone in Vivado** for the ZedBoard's part: 100 MHz, before it goes into Greek.
- **Planted faults:** of 16 in the way of a texture the random bench finds 15. The last, a quotient kept to 65,535, changes nothing inside a triangle.

Build steps 2 to 6 are the plan's. Setup and the planes' memory are laid out for textures from the start, so that step 5 doesn't have to change what step 2 proved.

## 14. Open

- How long a read from the ZedBoard's DDR takes with three engines. What lines take there is measured: [Hidden dots, section 6](HIDDEN_DOTS_SPEC.md#6-what-it-gains), at most 2,726 of 3,200 clocks behind Charon's road and 3,569 of 6,400 in its lift ride, before hidden dots were passed over.
