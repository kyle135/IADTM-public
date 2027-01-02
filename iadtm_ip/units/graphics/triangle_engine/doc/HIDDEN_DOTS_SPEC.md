# Triangle engine: less time for what nobody sees

Author: Kyle D. Gilsdorf. **Status (2027-01-01): in RTL, dot for dot the same as the model in Questa and Verilator, and alone in Vivado at 100 MHz. Greek's bitstream with it meets timing with 0.310 ns to spare; on the ZedBoard the title's pill and the road look as before and the lift ride is smooth, LD1 and LD2 off (reported by the author, 2027-01-01). The author has agreed to H1 to H5.**

An addition to the [triangle engine](TRIANGLE_ENGINE_SPEC.md). It changes no picture and no register that exists, only how long a line takes.

## Contents

1. [Where a line's time goes](#1-where-a-lines-time-goes)
2. [Decisions](#2-decisions)
3. [A line that needn't be wiped](#3-a-line-that-neednt-be-wiped)
4. [Hidden dots, four at a time](#4-hidden-dots-four-at-a-time)
5. [What the program does](#5-what-the-program-does)
6. [What it gains](#6-what-it-gains)
7. [Size and timing](#7-size-and-timing)
8. [Verification](#8-verification)
9. [Open](#9-open)

## 1. Where a line's time goes

At 640 x 480 a line has 3,200 clocks. Before this they went to three things:

- **Wiping.** Before the first dot, each of the line's 640 dots gets the backdrop's colour and depth 0, one a clock: 640 clocks, a fifth of the line, even if every dot is then drawn over.
- **Dots,** one a clock, hidden or not. A hidden dot fetches no texel, but takes its clock.
- **Triangles:** at least 11 clocks each, however few dots they have on the line.

Meanwhile the engine goes through the whole set to find the line's triangles: a clock for each that is kept, 3 for each at the line's height. Wiping used to hide that; now it is what a nearly empty line takes.

Behind Charon's road (30 of the dearest views, *model*) a quarter of the dots are hidden. That is after its scenery was cut to fit; before, it was a third.

## 2. Decisions

| | Question | Decided | Why |
| --- | --- | --- | --- |
| **H1** | Wiping | A flag for each dot says whether it has been drawn on this line; only the flags are cleared, in 40 clocks | Saves 600 clocks on every line at 640 x 480, whatever the order, for no block RAM |
| **H2** | Dots looked at together | **4** | 2 gain less; 8 gain 3% more on the busiest line for twice the comparing (section 6) |
| **H3** | Who puts near things first | The program, as now | Sorting in the engine would cost more than it gains. A wrong order costs time, never a wrong dot |
| **H4** | `STAT_PASSED` | A new read-only register at 0x0090: dots passed over in the last picture | So that a program, or its author, sees whether its order is any good |
| **H5** | When off | No switch | The pictures are the same; a switch would only double the tests |

## 3. A line that needn't be wiped

Each of the two line buffers gets a flag for each dot, in 16 memories of 64 x 1 bit made of LUTs: column `x` is place `x[9:4]` of memory `x[3:0]`. All 16 are cleared together, 40 clocks for 640 dots and 20 for 320.

- **Drawing.** A dot whose flag is clear has depth 0 and the backdrop's colour, `PRI` 0, whatever the memories hold. The first write to it sets the flag and always writes the depth: its own if it is solid, 0 if it is light or glass, since those leave depth as it was.
- **Showing.** A dot whose flag is clear is shown in its line's backdrop colour, with `PRI` 0. That colour is kept in a register for each buffer.
- **Clearing** is done in the buffer that is about to be drawn, when the line begins. Triangles' starts are worked out meanwhile, and the first dot comes later than that as a rule.

The line's flags are needed until its last dot has been shown, also the second time at 320 x 240; they belong to the buffer, and change places with it.

## 4. Hidden dots, four at a time

A **group** is four dots whose columns differ in their two lowest bits only. For each triangle, from its first group on the line to its last:

1. The depths of the group's four dots are read, with their flags: four memories of 256 x 20 instead of `u_look`'s one of 1,024 x 20.
2. The plane of `W` gives the four values `w, w + dx, w + 2 dx, w + 3 dx`, each cut to 20 bits as in [section 6](TRIANGLE_ENGINE_SPEC.md#6-depth-texture-and-colour) there.
3. If each of the group's dots that belong to the triangle has `w` **not greater** than the depth that is there, the group is **passed over**: all six planes go on by four steps in one clock. Otherwise its dots are walked one by one, hidden ones among them too.

**Why it can't change a picture.** On a line a dot's depth only grows. So what is hidden when it is looked at is hidden when it would be drawn. The other way round it isn't so: a depth that is still on its way, up to about 72 clocks through the texture unit,
is not seen yet, and then the dots are walked, compared once more before they are written, and dropped there as today. That costs time, nothing else.

**Looking ahead.** It has its own copy of `W`, which is ready three clocks before the other planes at the first dot; just as long does the first group take. From then on it does a group a clock, the walk at most that, so it is never waited for. It stays at most four groups in front: what it sees gets old.
It hands on a bit for each dot, so that hidden dots in a group that is walked go no further either.

**The group in which a triangle begins** is passed over only if the triangle has its first dot too. Otherwise it is walked, since the planes can go on by one step or by four, not by two or three. That costs the busiest line 1 to 3 clocks (*model*).

**The first look** at each dot, just before the texture unit divides, stays as it was, with a copy of the depths to itself. Without it dots fetched texels that had become hidden while the walk waited for room, and with a memory that takes 200 clocks the lift ride's busiest line became slower than before (*measured*).

**A triangle still costs at least 11 clocks** (6 with P1 of [TWO_DOTS_SPEC](TWO_DOTS_SPEC.md)), also if all of it is hidden.

**A line that isn't finished** ends where it got to, as now. What counts as far as it got are the dots walked and those passed over, in the order of the list.

## 5. What the program does

- **Near things first,** among those that are solid. Glass and light still come last, and far before near.
- It needn't be exact. For a street: fronts, then roofs and sides, then what is behind them, row by row.
- What is known to be hidden is still better left out: it costs the SH-2 and setup nothing then.

## 6. What it gains

**The RTL,** *measured*: the busiest line in the 30 dearest of 10,000 views of Charon's road, 3,200 clocks a line, all dots right and no line late.

| A read takes | Before | Now |
| --- | ---: | ---: |
| 30 clocks | 2,865 | **1,911** |
| 60 clocks | 3,114 | **2,310** |

The engine's own scenes are in [section 10](TRIANGLE_ENGINE_SPEC.md#10-clocks) there.

**On the ZedBoard before this,** *measured* with Charon's measuring version (9.24) and the first of the road's five blocks, `STAT_LINE`, wiping and waiting included:

| Place | Clocks a line | On average | At most |
| --- | ---: | ---: | ---: |
| Along the houses, from as high as the camera gets, zoom 1.0 | 3,200 | 2,221 | 2,406 |
| The same, zoom 1.5 | 3,200 | 2,587 | 2,726 |
| Fights on the road | 3,200 | | 2,077 |
| Lift ride | 6,400 | | 3,569 |
| The burning Styx | 6,400 | | 1,251 |

No line was late in any of 8,914 pictures. Up to 5,310 rows of texels were fetched a picture.

**The model,** without waiting for texels. "Before" is the same count for the engine as it was. On lines where no dot waits, the RTL takes at most 34 clocks more than the model says, 48 of which its bench allows:

| Scene | Clocks a line | Before | 2 at a time | **4** | 8 | Passed over, of all dots |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Charon's road, the 30 dearest of 10,000 views | 3,200 | 2,766 | 1,843 | **1,718** | 1,666 | 24% |
| The same before its scenery was cut to fit | 3,200 | 2,959 | 1,935 | **1,762** | 1,690 | 31% |
| The [geometry unit's road](GEOMETRY_UNIT_SPEC.md), 180 pictures | 6,400 | 1,936 | 1,470 | **1,431** | 1,437 | 9% |

All three columns have the flags of section 3. Of the road's 1,048 clocks saved, 600 come from them. An average line there takes 763 instead of 1,415.

`build/triangle_engine_geometry lines <writes>` counts this for any program's writes.

## 7. Size and timing

Alone in Vivado 2024.2 for the ZedBoard's xc7z020-1, 100 MHz, *measured*:

| | LUTs | Registers | Block RAMs | DSPs | To spare |
| --- | ---: | ---: | ---: | ---: | ---: |
| The engine before | 6,315 | 5,661 | 56.5 | 17 | 0.29 ns |
| **with both changes** | 6,960 | 6,001 | 58.5 | 17 | 0.450 ns |

The choice between one step and four didn't become the slowest path. That is still in `triangle_engine_line`: the colour that is there, weighed and added to the dot's; the flag's choice between it and the backdrop is now part of it.

## 8. Verification

- **The model:** two walls in both orders, known in time and too late, by hand; 4,800 random lines of solid, light, glass and holes in both modes, 4 and 8 at a time and with five delays, each the same as without, and none slower.
- **RTL against model:** every dot shown, in both simulators, as the engine's benches did before; late lines up to the dot that they reached, those passed over included.
- **Clocks:** a line on which no dot waits takes at most 48 clocks more than the model counts; one with waits at most that, the clocks waited, and what it would take if nothing had been passed over. `STAT_PASSED` is counted again by the bench.
- **Planted faults:** of 35 in the look ahead, the flags, the backdrop and `STAT_PASSED` the random bench finds 31. Three of the others change no dot: `W` below 0 doesn't occur at a triangle's own dots as a rule; the group in which a triangle begins is walked whatever is found out about it; and hidden dots that the walk hands on end at the first look. The last, `STAT_PASSED` without a picture's very last clock, would need dots passed over just then.
- **Alone in Vivado** at 100 MHz: done.
- **In Greek:** the best of six placements has 0.310 ns to spare, hold 0.035 ns, and all six meet timing (0.065 to 0.310 ns). The slowest path is in the SH-2, not here. 27,449 LUTs, 17,513 registers, 111 of 140 block RAMs, 62 DSPs.
- **On the ZedBoard**, with Charon of CHANGELOG 9.27: the title's pill, its glass half see-through, and the road look as before, the lift ride is smooth, LD1 and LD2 stay off (reported by the author, 2027-01-01).

## 9. Open

- What its lines take on the ZedBoard: `make measure_board` of Greek's board directory.
- Whether a triangle's 11 clocks can come down too (they can, see [TWO_DOTS_SPEC](TWO_DOTS_SPEC.md)): in a busy line behind the road 40 triangles take 440 of them.
