# Greek: plan for a 3D engine

Author: Kyle D. Gilsdorf. **Status (2026-12-31): T1 and T2 are confirmed, and step 1 has been agreed. So are step 2 and 1,024 triangles. The [engine](../../../graphics/triangle_engine/README.md) draws triangles with textures, and it is in Greek, behind the sprites. Step 3 is closed: the pill runs on the ZedBoard, and LD1 and LD2 stay off (reported by the author). So does step 4, with a pill half of glass. So do step 5, a corridor with textures, and step 6, Charon's lift rides.**

A second drawing engine for Greek, beside the [sprite engine](../../../graphics/sprite_engine/README.md): it draws
triangles in space, and its picture goes behind the sprites, or in front of them where a triangle says so. The characters stay
2D sprites; the 3D is for what is around them.

Figures marked *measured* were taken in simulation of Greek or from its ZedBoard build. All others are *estimates*.

## What it is for

- A lift ride with the burning city turning outside.
- A giant pill, tumbling, as a title or a boss.
- Corridors and stairwells to fly through between two levels.
- Later perhaps a level with a 3D floor and walls, and sprites walking in it.

It is not for a whole game in 3D with 3D characters. That would need more of everything below.

## Decisions

| # | Question | Proposal | Why |
| --- | --- | --- | --- |
| **T1** | Frame buffer, or line by line | **Confirmed: line by line**, as the sprite engine | No frame buffer, no writes to the DDR, and both engines stay in step. The Nintendo DS works in a similar way. The price: a limit to what fits on one line |
| **T2** | Size of the 3D picture | **Confirmed: 320 x 240, each dot shown 2 x 2,** with sprites at 640 x 480 in front; 640 x 480 as a mode | A line then has 6,400 clocks for 320 dots, not 3,200 for 640: four times the layers. Large dots suit the look |
| **T3** | Who does the geometry | **The SH-2,** at first | Measured below: it is fast enough. A unit for it can come later without a change to the rest |
| **T4** | Which triangle is in front | **A depth buffer of one line,** 16 bits a dot | The program need not sort, and triangles may cut through each other |
| **T5** | Textures | **Correct in perspective,** not bent as on the PS1 | Costs about 10 multipliers, of which 178 are free. Large walls and floors look wrong without it: in the model's `affine` corridor the walls bend badly |
| **T6** | What comes first | Flat colour, then shaded, then textured | Each step can be seen on the board |

T1 and T2 shape everything else. The others can still change after the first step.

## How it fits into Greek

```text
              APB                       colour, priority
 SH-2 ---- greek_bus ---- triangle_engine ------------+
                 |             |                      | background (BG_IN)
                 |             | textures             v
                 +------------ | ---------- sprite_engine ---- greek_video
                               |                 |
                            greek_ddr -----------+
```

The sprite engine already takes in a background dot by dot, each dot with a priority (its parameter `BG_IN`). So sprites can be behind a 3D pillar and in front of a 3D wall. One limit comes
with that: a see-through sprite shows the 3D behind it, but not another sprite that has a different priority.

`greek_ddr` gets a third engine that reads. Triangles do not go through the DDR: the SH-2 writes them into the engine's own
memory, which takes 3 of its clocks a word, where the DDR takes 10 to 20.

## How it draws

1. **The program** turns and projects the corners, then writes corners (place, 1/depth, colour or texture place) and
   triangles (three corner numbers, texture, priority). There are two sets: one is shown while the next is written. If the program needs
   longer than a picture, the last one is shown again, and the sprites go on at full speed.
2. **Setup,** once a triangle: leaves out those that face away or are off the screen, and works out how depth, colour and texture change from
   dot to dot. It needs a divider.
3. **Find,** once a line: which triangles are on it.
4. **Draw,** a dot a clock: from the left edge to the right, against the depth buffer of the line. Texels come through a cache, as in the sprite engine.
5. **Show:** the finished line goes to the sprite engine while the next is drawn.

A line that isn't finished in time is shown as far as it got, and a flag says so.

## What it can draw

**The SH-2** (*measured*: a test program on Greek in simulation, Verilator, 2026-12-31; variables in work RAM, division by the
SH-2's own unit; without clipping, lighting or anything else that a game does):

| Work | Clocks of 100 MHz |
| --- | ---: |
| Turn and project a corner, and hand it over | 590 |
| Hand over a triangle, two words | 50 |
| 512 corners and 1,000 triangles | 352,000 |
| A whole picture has | 1,680,000 |
| Level 1 as it is now uses at most, in the seven test scenes | 999,000 |

So **about 500 corners and 1,000 triangles at 60 pictures a second fit beside the game as it is**, with 0.3 million clocks to spare. Triangles
that reach behind the viewer have to be cut, which costs extra.

**The engine** (*estimates*): 512 triangles to begin with, 1,024 as the goal. A triangle costs its dots and about 12 clocks on each
line that it touches.

| Mode | Clocks a line | Whole layers of the screen | Or, on one line, triangles 20 dots wide |
| --- | ---: | ---: | ---: |
| 320 x 240, doubled | 6,400 | about 19 | 200 |
| 640 x 480 | 3,200 | almost 5 | 100 |

**The DDR** (*estimate*): textures of 8 bits at 320 x 240, three layers deep, take 14 MB/s if the cache does well. The sprite engine's
busiest lines take about 80 to 200 MB/s of the 800 that the port can do at most.

**The model's scenes** (*counted* by the C++ model, with the same 12 clocks; waiting for textures is not in it):

| Scene | Triangles, at most | Busiest line, of 6,400 clocks |
| --- | ---: | ---: |
| A pill | 356 | 850 |
| A lift ride with the city | 609 | 3,949 |
| A corridor | 138 | 892 |

With 40 clocks for each row of a texture that has to be fetched, and drawing at a stop meanwhile, the lift ride's worst line would take 6,923: too many. So the
[specification](../../../graphics/triangle_engine/doc/TRIANGLE_ENGINE_SPEC.md) has the engine draw on while up to eight are on their way.

## Size

The ZedBoard's XC7Z020 with Greek in it (*measured*, the build of 2026-12-31), and what the 3D engine might take (*estimate*):

| | LUTs | Block RAM | DSPs |
| --- | ---: | ---: | ---: |
| The part has | 53,200 | 140 | 220 |
| Greek without it | 20,220 | 52 | 42 |
| Greek with the engine, step 4 | 22,987 | 86 | 52 |
| Greek with the engine and textures, step 5 | 25,023 | 103 | 52 |
| 3D engine, flat and shaded | 4,000 to 6,000 | 15 to 25 | 10 to 15 |
| More for textures | 2,500 to 4,000 | 5 to 8 | 10 to 15 |
| **All together** | **27,000 to 30,000** | **72 to 85** | **62 to 72** |

The specification has since counted the memory: **about 49 block RAMs** for 1,024 triangles, not 20 to 33, so about 101 of 140 all together. It came to 103.

## Steps

Each ends with something to look at, and each waits for the author's word before the next one.

| Step | What | Closes when |
| --- | --- | --- |
| 0 | This plan | T1 and T2 are decided (2026-12-31) |
| 1 | Specification, and a model in C++ that draws pictures on the PC | The author has seen a pill and a lift ride as pictures, before any hardware. The pill is approved; the lift now hangs on the hospital's front and goes to a door on each floor, as the author asked (2026-12-31). Closed with the [specification](../../../graphics/triangle_engine/doc/TRIANGLE_ENGINE_SPEC.md) and 1,024 triangles (2026-12-31) |
| 2 | The engine with flat triangles and depth, alone | Every dot is the model's, with random triangles, in Questa and Verilator. It is (2026-12-31), and shaded colours and added light are in it already; alone it meets 100 MHz with 0.70 ns to spare |
| 3 | Into Greek, behind the sprites | A turning pill behind a sprite, on the ZedBoard: 100 MHz met, LD1 and LD2 off. It is (2026-12-31): 0.132 ns to spare, every dot right in simulation; LD1 and LD2 off as reported by the author |
| 4 | Shaded colours; light (added) and see-through triangles | As step 2, then on the board. The first two came with step 2; see-through ones, in eighths, are built, and the pill's glass half is loaded on the ZedBoard (2026-12-31); 100 MHz met with 0.041 ns to spare. It runs there, and LD1 and LD2 stay off (reported by the author, 2026-12-31) |
| 5 | Textures | As step 2, then a textured corridor on the board. Every dot is the model's, alone and in Greek with sprites that read the DDR at the same time (2026-12-31); 100 MHz met with 0.171 ns to spare; `sw/corridor` runs on the ZedBoard, LD1 and LD2 off (reported by the author, 2026-12-31) |
| 6 | In the game: the lift ride | The author likes it. All three rides are in [Charon](../sw/charon/doc/CHARON.md#playing-it) and loaded on the ZedBoard (2026-12-31), with step 5's bitstream: 60 pictures a second, every dot the models' in simulation. LD1 and LD2 stay off, and the author loves it (2026-12-31) |
| Next | A [geometry unit](../../../graphics/triangle_engine/doc/GEOMETRY_UNIT_SPEC.md), so that 3D fits beside a fight | In RTL, the same as its model, and in Greek's bitstream with 0.326 ns to spare (2026-12-31). The lift rides use it: the SH-2 takes a third of the time it did, and on the ZedBoard they run smoothly, LD1 and LD2 off (reported by the author, 2026-12-31). A 3D backdrop behind the road level's 2D fight is [built](../sw/charon/doc/CHARON.md#level-2-the-road), at 640 x 480: all five blocks run smoothly on the ZedBoard, LD1 and LD2 off (reported by the author, 2027-01-01). [Hidden dots](../../../graphics/triangle_engine/doc/HIDDEN_DOTS_SPEC.md) are passed over since 2027-01-01, 0.310 ns to spare; on the ZedBoard the title's pill and the road look as before and the lift ride is smooth, LD1 and LD2 off (reported by the author, 2027-01-01) |
| Later | Fog, smooth textures | Only if a scene needs it |

## Risks

| Risk | What to do |
| --- | --- |
| **Timing.** Greek met 100 MHz by only 0.195 ns without the engine, by 0.132 ns with it and by 0.041 ns since step 4 (*measured*), and a fuller part is harder. The slowest path then was only wire, from `greek_bus`'s address register to the work RAM's 32 block RAMs, so that RAM has a copy of the register since step 5: 0.171 ns. A pass over the slowest paths brought 0.340 ns; what is left is in the SH-2, and changes with the placement | Registers at the engine's edges; build the engine alone at 100 MHz in step 2, with at least 0.5 ns to spare; step 3 comes early for this reason |
| **Too much on one line,** such as a far-away city with hundreds of tiny triangles | Mode 320 x 240; far things as a flat picture; the flag, and a count that the PC program prints beforehand |
| **Setup takes too long** for 1,024 triangles | It has a whole picture's time, about 1,600 clocks for each |
| **The sprite engine gets its texels later** with a third reader | The sprite engine goes first; the sound before both. Checked in step 5 with 21 large sprites in front of a textured corridor: no line and no dot too late (*simulation*) |
| **The two looks don't match:** smooth 3D behind pixel art | Large dots, few colours, no smoothing. Judged in step 1, while it is still cheap |

## Not looked into yet

- What cutting at the front of the view costs by itself. `sw/corridor` does it for up to 80 shapes of four corners, all of its work with up to 21 sprites in 519,000 clocks a picture (*measured* in simulation).
- The tool that turns a 3D model into Greek's data. A small one in Python, with shapes made in code, is enough for the pill and the city.
- Other boards. The ZedBoard is the only one that Greek runs on.
