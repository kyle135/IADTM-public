# Geometry unit: design specification

Author: Kyle D. Gilsdorf. **Status (2026-12-31): in RTL, the same as its model bit for bit in Questa and Verilator, and alone in Vivado at 100 MHz. In Greek's bitstream, and Charon's lift rides use it on the ZedBoard. The author has approved the road's pictures and the decisions G1 to G5.**

A new first stage of the [triangle engine](TRIANGLE_ENGINE_SPEC.md): it turns, moves and projects corners, which the SH-2 does today. The program writes a corner's place in space once, and for each picture
one matrix for each thing that moves.

*Measured* comes from simulation of the RTL or from Vivado. *Model* marks figures counted by the [model](../hvl/c_model/triangle_engine_geometry.cpp) in the scene `road`. All others are *estimates*.

1. [Decisions](#1-decisions)
2. [What the program does](#2-what-the-program-does)
3. [Registers](#3-registers)
4. [A corner](#4-a-corner)
5. [A triangle](#5-a-triangle)
6. [Cutting](#6-cutting)
7. [Rules for programs](#7-rules-for-programs)
8. [Blocks and size](#8-blocks-and-size)
9. [What the road takes](#9-what-the-road-takes)
10. [Verification](#10-verification)
11. [Open](#11-open)

## 1. Decisions

| # | Question | Decision | Why |
| --- | --- | --- | --- |
| G1 | Points or corners | **Every corner is turned,** also where several share a point | No table from points to corners. 1,736 corners take 36,500 clocks, 2.2% of a picture |
| G2 | Matrices | **32** | The road uses 19 at most (*model*) |
| G3 | Who cuts at the nearest depth | **The SH-2.** The unit drops what is outside and hands back a list of what has to be cut | On the road that is 11 triangles at most, of 907 (*model*) |
| G4 | Light | **None.** Colours of corners stay as written | It would need a direction for each corner, 3 more block RAMs |
| G5 | Triangles waiting for setup | **1,024, not 16** | Otherwise the program would wait for setup, up to 187,000 clocks (*measured*, `lift`), before it could read the list of G3 |

## 2. What the program does

Once, as a thing appears: its corners in space (`SPACE`), their texture places and colours (`CORNER`, words 2 and 3, as before).

For each picture, after `FREE`:

1. The matrices of all that moves, the camera's movement included.
2. For each thing: `RUN`, with its corners and its matrix, then its triangles, solid ones first.
3. When `STATE` says that all of them are looked at: take the list, cut those triangles, write what is left as corners on the screen.
4. Glass and light, then step 3 again for them.
5. `COMMIT`.

Programs that write corners on the screen, as all do today, work as before: such a corner is never held back.

## 3. Registers

These came with it; the rest is as in the [triangle engine](TRIANGLE_ENGINE_SPEC.md#7-registers). `ID` becomes 0x54450002.

| Offset | Name | | Meaning |
| --- | --- | --- | --- |
| 0x0024 | `STATE` | RO | New: 3 corners or triangles still wait for this unit |
| 0x0008 | `IRQ_STATUS` | W1C | New: 6 `CUT_OVER`, the list was full and a triangle was lost |
| 0x0070 | `FOCAL` | RW | 31:16 across, 15:0 down: dots at depth 1 for 1 across, in 1/16 |
| 0x0074 | `MIDDLE` | RW | 31:16 across, 15:0 down: where straight ahead is, signed, in 1/16 dot |
| 0x0078 | `NEAREST` | RW | 15:0 the nearest depth, in 1/256 unit; at least 1 |
| 0x007C | `RUN` | WO | 31:27 matrix, 21:11 last corner, 10:0 first. While 16 wait, the write waits |
| 0x0080 | `CUT_STAT` | RO | 6:0 triangles on the list |
| 0x0084 | `CUT_A` | RO | `TRI_A` of the first |
| 0x0088 | `CUT_B` | RO | Its `TRI_B`; reading it takes the triangle off the list |
| 0x008C | `STAT_GEO` | RO | 26:16 triangles outside, 10:0 to be cut; of the set being written, as `STAT_SET` |
| 0x1000-0x13FF | `MATRIX` | WO | 32 of 8 words |
| 0x4000-0x7FFF | `SPACE` | WO | 2,048 corners of 2 words: {x, y}, {z, 0}, each signed, 16 bits |

A unit is what the program likes; the road has 256 to a metre, so a thing may reach 128 m from its own middle.

**A matrix,** `m` with 14 bits after the point (so up to just under 2, for things that grow), `t` with 8, in units:

| Word | 0 | 1 | 2 | 3 | 4 | 5 | 6 | 7 |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| 31:16 | m00 | m02 | m11 | m20 | m22 | tx | ty | tz |
| 15:0 | m01 | m10 | m12 | m21 | 0 | | | |

## 4. A corner

The camera looks along +z; x is to the right, y up. `>>` rounds down.

1. **Turn.** `v[i] = ((m[i][0] x + m[i][1] y + m[i][2] z) >> 6) + t[i]`, 32 bits, 8 after the point.
2. **What it is outside of,** five bits. Each is a half of space, exact, and right also behind the viewer:

   | Bit | | Set if |
   | --- | --- | --- |
   | 0 | Too near | `vz < NEAREST` |
   | 1 | Left | `fx vx + mx vz < 0` |
   | 2 | Right | `fx vx + (mx - 16 width) vz >= 0` |
   | 3 | Above | `my vz - fy vy < 0` |
   | 4 | Below | `(my - 16 height) vz - fy vy >= 0` |

   Width and height are 320 and 240 if `CTRL` has *double* set at that moment, otherwise 640 and 480.
3. **`CUT`,** bit 5: it has no place on the screen. If `vz < NEAREST`, `|vx| >= 8 vz` or `|vy| >= 8 vz`, or if X or Y below doesn't fit into 16 bits. Then nothing is written to `CORNER`.
4. **Project.** s is the place of the highest 1 in `vz`, less 16; `>> s` with a negative s is `<< -s`:

```text
q  = 2^33 / (vz >> s), at most 131,071              the only division, 17 bits
rx = ((vx >> s) q) >> 17        ry = ((vy >> s) q) >> 17
X  = mx + ((rx fx + 32768) >> 16)
Y  = my - ((ry fy + 32768) >> 16)
W  = (NEAREST q) >> (17 + s), 1 to 65,535
```

Against floating point, 13,541 random corners on the screen were at most 0.62 of 1/16 dot and 1 of `W` off (*model*).

## 5. A triangle

`TRI_B` hands it to this unit, in order with `RUN`, so it waits until its corners are done. The six bits of its corners decide:

| Case | Then |
| --- | --- |
| All three have one of bits 4:0 in common | Dropped: it can't be seen |
| Otherwise, one has `CUT` | On the list, 64 long. If that is full it is lost: `CUT_OVER` |
| Otherwise | On to setup |

Writing word 0 or 1 of a `CORNER` clears its six bits.

## 6. Cutting

The program has the corners and the matrix, so it turns the three again and cuts: at `NEAREST`, then at 4 across and 4 up for 1 of depth. What is left has 3 to 8 corners, written after all those in use.
[triangle_engine_cutter.cpp](../hvl/c_model/triangle_engine_cutter.cpp) does it in whole numbers as the SH-2 would.

**Each edge is cut from its inside to its outside.** Two triangles with a common edge then cut it at the same place, and no gap shows.

## 7. Rules for programs

- **`RUN`, `MATRIX` and `SPACE` are ignored while the engine isn't `FREE`,** as `CORNER` is; `MISUSE` tells.
- `FOCAL`, `MIDDLE`, `NEAREST` and *double* in `CTRL` stay as they are until `STATE` bit 3 is 0.
- **Solid triangles that were cut have to be handed over before glass and light** (steps 3 and 4 above); a solid one that comes after glass would cover it.
- Matrices and corners stay as they are from `RUN` to `FREE`.
- Things with different matrices that touch, such as two pieces of a road, **overlap by a few units**. Their common edge is rounded twice and can differ by 1/16 dot.
- **Shapes with hard edges share few corners:** the road has about two for each triangle. With all its small things as far as one can see it would need 2,303 (*counted*), more than the 2,048
  there are, so pieces more than 64 m away have no lamps, crates, barrels or wrecks.

## 8. Blocks and size

```text
 APB --> queue --> turn --> project --> CORNER --> setup, as before
           |        ^          |                     ^
         SPACE    MATRIX    six bits --> gate --> queue of 1,024
                                          |
                                          +--> list for the program
```

| Memory | Bits | Block RAMs of 36 Kbit |
| --- | --- | ---: |
| `SPACE` | 2,048 x 48 | 3 |
| Six bits a corner | 2,048 x 6 | 0.5 |
| Queue for setup | 1,024 x 64 | 2 |
| Matrices, list, queue of commands | | in LUTs |
| **All** | | **5.5** |

Greek has 103 of 140 now (*measured*), so about 109. That is a little more than the 4 to 5 first thought, because of G5.

| Block | What it does |
| --- | --- |
| [triangle_engine_geometry](../hdl/triangle_engine_geometry.sv) | Section 4. Three corners at once: one is turned (10 clocks), one divided and compared (21), one projected and written (9). **A corner takes 21 clocks** when there are many |
| [triangle_engine_gate](../hdl/triangle_engine_gate.sv) | Section 5, the list and the queue. A triangle takes 6 clocks |

Two things need no hardware, though section 4 names them. The quotient's first bit is always 1, and a depth of a power of two gives 17 of them, which is the limit of 131,071. And `W` can't be more than 65,535,
because `NEAREST` is at most the depth.

**Alone** in Vivado 2024.2, xc7z020-1, 100 MHz (*measured*):

| | LUTs | Registers | Block RAMs | DSPs | To spare |
| --- | ---: | ---: | ---: | ---: | ---: |
| The two blocks | 1,397 | 991 | 5.5 | 7 | 1.6 ns |
| The whole engine with them | 6,315 | 5,661 | 56.5 | 17 | 0.29 ns; 0.54 in a build before |

The engine's slowest path is an older one, in `triangle_engine_line`; what it has left depends on the placement.

## 9. What the road takes

`make road_pictures`: 180 pictures. First from above, as the game is seen; then the camera comes down and follows an ambulance, with wheels that turn, crates that tumble and fires. *Model:*

| | At most | Limit |
| --- | ---: | ---: |
| Corners in the engine | 1,764 | 2,048 |
| Corners turned | 1,736, about 36,500 clocks | |
| Triangles handed over | 907 | |
| Dropped as outside | 507 | |
| To be cut | 11, into 21 | 64 |
| Kept by setup | 433 | 1,024 |
| Busiest line, clocks, without waiting for textures | 2,282 | 6,400 |
| Textures | 5.3 MB/s | |

**The same scene in floating point** through the triangle engine alone differs by more than 16 of 255 in 0.21% of the dots, 1.05% in the worst picture: single dots along edges and in textures.

**What the SH-2 still does,** a rough *estimate* for the worst picture:

| | Clocks |
| --- | ---: |
| 907 triangles at 50 (*measured* before) | 45,000 |
| 19 matrices at about 700 | 13,000 |
| 11 triangles to cut, at 6,500 each or less | up to 72,000 |
| **All** | **up to about 130,000 of 1,680,000** |

6,500 is what `sw/corridor` takes for *everything* it does, divided by its 80 shapes, so cutting alone should take less. Turning 1,736 corners on the SH-2 at 590 each would be 1,020,000.
A full fight takes up to 1,030,000 (*measured*), so by this estimate a road and a fight fit into one picture. Only Greek can show that.

## 10. Verification

- **The model's cases,** `make geometry_test`: 200,047 checks. By hand: places, `W`, turning, moving, every edge of the picture, the gate, the full list, old-style corners. Random: 200,000 corners against floating point.
- **Planted faults:** 12 in the model, all found; two of them only after cases were added for them.
- **The RTL against the model:** every corner's six bits and words, every triangle's fate, the list as the program reads it, every plane and every dot. Half of the random sets use the unit: things as a game has them,
  some so near that they have to be cut, and then the program's part is played too; numbers of the whole range; corners exactly on the edges and one step beside them; more to be cut than the list holds; the program writing
  while the unit does. Six seeds pass in Verilator, 999 million checks, and three in Questa, 501 million.
- **The road through the RTL:** four of its pictures, dot for dot (`make rtl_pictures` saves them). The fullest: 1,700 corners, 889 triangles, 6 to be cut. The program waits 1,154 clocks for the two lists; the set is ready
  154,575 clocks after its first `RUN`, most of them setup's; busiest line 1,836 of 6,400 (*measured*), with a memory that answers after 40.
- **Planted faults in the RTL:** 24, all found, in the turning, the dividing, the gate and the registers. Three were missed at first: for one a case was added, for one the bench now commits without waiting and looks at the moment of `READY`, and the third showed a limit that no corner can reach, which is gone.

## 11. Open

- The author approved the road's pictures and G1 to G5 (2026-12-31).
- **In Greek** the unit is in the bitstream, 0.326 ns to spare, hold 0.009 ns: 26,825 LUTs (50%), 17,172 registers, 109 of 140 block RAMs, 62 DSPs (*Vivado*). [Charon's lift rides](../../../consoles/greek/sw/charon/charon_ride.h) are the first to use it: two matrices, 1,253 to 1,555 corners, and the SH-2 takes 455,000 to 524,000 clocks a picture instead of 1,381,000 to 1,542,000 (*measured*, four places). On the ZedBoard the rides run smoothly with that bitstream, LD1 and LD2 off (reported by the author, 2026-12-31); the clocks were not measured there.
- What a cut costs on the SH-2, *measured*.
- Far things appear all at once at 128 m, and small ones at 64 m. Fog would hide it.
