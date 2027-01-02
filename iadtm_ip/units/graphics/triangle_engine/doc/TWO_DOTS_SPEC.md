# Triangle engine: more in the same time

Author: Kyle D. Gilsdorf. **Status (2027-01-02): P1 is in RTL and being tested; it isn't in any bitstream yet. P2 is a proposal: only the model counts it.**

An addition to the [triangle engine](TRIANGLE_ENGINE_SPEC.md). Like the [hidden dots](HIDDEN_DOTS_SPEC.md), it would change no picture and no register, only how long a line takes.

## 1. Where a line's time went before P1

At 640 x 480 a line has 3,200 clocks. A triangle on it takes a clock for each of its dots, or for four that are hidden, and at least 11 clocks. In Charon's busiest lines there are up to 173 triangles, most of them narrow.
So two things hold the engine back, not one:

- **Dots,** one a clock.
- **The start of a triangle.** Its six planes go through two multipliers one after the other (`triangle_engine_walk.sv`), and the next triangle's start waits until they are through: 11 clocks, 9 without a texture.

## 2. What would change

| | Change | What it takes |
| --- | --- | --- |
| **P1** | The next triangle's start begins while the last one's is still on its way: **6 clocks at least** instead of 11, one for each plane | A second set of registers for the planes' values at the first dot. No multiplier and no block RAM more (*estimate*) |
| **P2** | **Two dots a clock:** columns 2n and 2n + 1, if both are in the triangle | Two dividers' rows, two texel look-ups, the line's memories in an even and an odd half, two mixers. Block RAM is the scarce part: 111 of 140 are in use |

## 3. What it gains

*Model*, without waiting for texels. Busiest line of those looked at, and an average line, of 3,200 clocks. The same views as `greek_game_host behind`, `city` and `dawn`, every 24th line (the rides: every 8th):

| Scene | | As it is | P1 | P2 | **Both** |
| --- | --- | ---: | ---: | ---: | ---: |
| The road | busiest | 1,689 | 1,620 | 1,087 | **945** |
| | average | 473 | 451 | 311 | **286** |
| The city behind the walkway | busiest | 2,705 | 2,248 | 2,268 | **1,644** |
| | average | 1,753 | 1,455 | 1,406 | **1,075** |
| First ride over the Styx | busiest | 2,325 | 1,750 | 2,082 | **1,439** |
| | average | 1,456 | 1,288 | 1,298 | **1,146** |
| Second ride | busiest | 1,991 | 1,444 | 1,771 | **1,179** |
| | average | 1,080 | 921 | 964 | **819** |

- Each alone gains little where triangles are narrow. **Together the busiest lines take 38 to 44% less.**
- The road has wide triangles: there P2 does nearly all of it. On the rides P1 does more than P2.
- If two dots may not need two different rows of 64 texels, at most 50 clocks are lost. So one look-up of a row for both will do.
- Looking 8 dots ahead instead of 4 gains 24 to 75 clocks more. Not worth it now.

`greek_game_host <art.bin> paces <b, c, 0 or 1>` counts this.

## 4. P1 in RTL

[triangle_engine_walk](../hdl/triangle_engine_walk.sv) sends the planes of one triangle after another through the two multipliers, each with a tag that says whose it is. Two places hold the values of triangles whose dots haven't begun.

*Simulation* (`triangle_engine_tb`, texels at once), busiest line before and after, of 6,400 clocks (320 x 240 doubled):

| Scene | Before | With P1 |
| --- | ---: | ---: |
| The elevator ride | 2,896 | **2,394** |
| A second one | 2,698 | **2,200** |
| The title's pill | 537 | **446** |
| The corridor | 698 | **653** |

Three runs with random pictures agree with the model dot by dot. A line takes at most 37 clocks more than the model counts in the one that was looked at in detail, at most 32 in the scenes.

*Vivado 2024.2*, the engine alone on the xc7z020-1 at 100 MHz, placed and routed:

| | Before | With P1 |
| --- | ---: | ---: |
| LUTs | 7,139 | 7,320 |
| Registers | 6,458 | 7,102 |
| DSPs | 21 | 21 |
| To spare | 0.492 ns | 0.255 ns |

The slowest path is in the line's memory, not in what is new.

In *Greek* on the ZedBoard, all of it at 100 MHz, everything in time:

| | Before | With P1 |
| --- | ---: | ---: |
| LUTs | 26,529 | 26,670 |
| Block RAM tiles | 111 | 111 |
| DSPs | 66 | 66 |
| To spare | 0.047 ns | 0.157 ns |

The 0.047 ns took a search through Vivado's placements (CHANGELOG 9.79), the 0.157 ns is its usual one. The slowest path is in the SH-2. What is to spare changes from one placement to the next, so the larger figure is no merit of P1.

Nine faults planted in `triangle_engine_walk` are all found. One of them, a start that waits for the one before, draws every picture right and was only slower: both benches now fail if a line takes over 40 clocks more than the model counts.

## 5. Open

- **P1 on the ZedBoard.**
- **Waiting for texels** isn't in these figures. An engine that draws faster asks for rows faster, and waiting then weighs more. This has to be counted before P2 is decided.
- **Timing of P2:** first alone in Vivado, then in Greek.
- What P2 takes in block RAM.
- What to spend the gain on: more triangles behind the city and the rides, or smooth textures (`FEAT-104`).

Order proposed: P1 first, since it is the smaller change and helps where the lines are fullest; then P2.
