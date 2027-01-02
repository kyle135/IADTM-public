# Greek

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../ISSUES.md). Greek has no row there yet.

A console of our own, not a copy of an existing one: an SH-2
([`hit_sh2`](../../cpu/hit_sh2/README.md)) and our
[sprite engine](../../graphics/sprite_engine/README.md), which draws up to 256 scaled, turned and
see-through sprites at 640 x 480, and our [sample engine](../../audio/sample_engine/README.md), which
plays 16 sounds at once in stereo. "Greek" is a working name: it has not been checked against
trademarks or other consoles.

**Documents:** [doc/GREEK_HARDWARE.md](doc/GREEK_HARDWARE.md) has the address map and how the RTL
works; [doc/GREEK_3D_PLAN.md](doc/GREEK_3D_PLAN.md) the 3D engine, step by step; [doc/GREEK_ETHERNET_PLAN.md](doc/GREEK_ETHERNET_PLAN.md) loading
over Ethernet; [doc/GREEK_GATES.md](doc/GREEK_GATES.md) the gates, and what is still to be decided.

## Status

| | |
| --- | --- |
| **DDR** | Plays a recorded fight with textures from DDR: right to the pixel in simulation, and seen on the ZedBoard (2026-12-30) |
| **Sound** | The program plays a tune and the fight's effects. In simulation it writes what it should to the sample engine, which is right to the bit; heard by the author on the ZedBoard (2026-12-30), LD1 and LD2 off |
| **Works** | A C program in the boot ROM makes textures, a palette and a new sprite list for each picture, and the sprites move. In simulation every pixel of three pictures is right, and the picture has been seen on the ZedBoard |
| **Fit** | On the ZedBoard's XC7Z020: 26,529 LUTs (50%), 111 block RAM tiles (79%), 66 DSPs (30%); 100 MHz met by 0.047 ns, the SH-2 at 50 MHz with SHAD and SHLD (2027-01-02, not on the board yet; what is there has 26,259 LUTs and 0.380 ns). Greek alone (`make fit`), before the DDR: 16,762 LUTs, met by 0.265 ns |
| **Missing** | Games from a card |
| **Boards** | [ZedBoard](../../../../iadtm_fpga/xilinx/zedboard_xc7z020/greek/README.md): Hardware Verified for the demo (2026-12-30) |

## Quick Start

```bash
make questa_all      # three benches (about 20 minutes, most of it the scenes)
make verilator_all   # the same in Verilator (seconds, once built)
make scene           # the recorded fight for the DDR; needs Python 3 with NumPy and Pillow
make level1          # level 1, the hospital, at 640 x 480; the same needs
make game            # the game Charon, for the DDR; needs /NAS/tools/sh-elf too. SHIFTS=1: for a bitstream whose SH-2 has SHAD and SHLD only, and faster
make measure         # Charon as it measures how busy the engines are: build/measure/measure.bin for the DDR; the same needs
make pill            # the pill: build/pill/pill.bin for the DDR; the same needs as make game
make corridor        # a corridor with textures: build/corridor/corridor.bin for the DDR; the same needs
make salesman        # the hero of Charon on show: build/salesman/salesman.bin for the DDR; the same needs
make budget          # scenes that count the sprite engine's clocks: build/budget/budget.bin for the DDR; needs /NAS/tools/sh-elf
make sound           # level 1's sound as build/level1_sound.wav, as the sample engine plays it
make sw              # builds the two programs again; needs /NAS/tools/sh-elf
make fit             # Vivado 2024.2: size and speed on the XC7Z020
```

To see the pictures, after `make verilator_all`: `./obj_dir_greek/Vgreek_tb +PICTURE=/tmp/greek`
writes `/tmp/greek0.ppm` to `/tmp/greek2.ppm`.

## Modules

| File | What it is |
| --- | --- |
| `hdl/greek.sv` | The console: everything below, the SH-2, the sprite, triangle and sample engines |
| `hdl/greek_bus.sv` | The SH-2's address map, the boot ROM, the bridge to the engines' registers |
| `hdl/greek_ram.sv` | 128 KB of work RAM on chip, for the SH-2 and the engine at once |
| `hdl/greek_ddr.sv` | The way to the DDR, for the SH-2 and all three engines at once |
| `hdl/greek_video.sv` | The 640 x 480 raster, or 240 lines shown twice |
| `sw/greek.h` | The hardware for C programs |
| `sw/greek_crt0.S`, `sw/greek.ld` | A program's start and memory layout |
| `sw/greek_demo.c`, `.hex` | The demo, and its committed image |
| `sw/greek_scene.c`, `.hex` | Plays the recorded fight from DDR |
| `sw/greek_sound.h` | Plays the tune and the effects; `sw/charon/charon_sound_host.c` runs it on a PC |
| `sw/greek_game_crt0.S`, `sw/greek_game.ld`, `sw/greek_game_bin.py` | The same for a game that runs from the DDR |
| `sw/charon/` | The first game, [Charon](sw/charon/README.md) |
| `sw/pill/` | A pill, half of glass, that turns behind a figure, with smaller ones in front of it and behind, and two searchlights: both engines at once. Its 3D is `sw/greek_pill.h`, which is also Charon's title |
| `sw/corridor/` | A walk along a corridor of the hospital, with textures; the staff comes towards us as sprites |
| `sw/budget/` | The scenes of the sprite engine's clock budget, which write down `STAT_LINE`, and the script that holds the results against the budget |
| `sw/engines_host.c` | Runs either of the two, or `sw/charon/salesman.c`, on a PC with the engines' models |
| `hvl/greek_pill_tb.sv` | The bench of all three |
| `hvl/greek_tb.sv` | The demo's bench |
| `hvl/greek_bus_tb.sv` | `greek_bus` with its memories, asked as the SH-2 asks |
| `hvl/greek_scene_tb.sv`, `greek_ddr_tb.sv` | The fight from DDR, and `greek_ddr` alone, with `greek_ddr_model.sv` |

## Games

Each game has a folder of its own in `sw`, with its art and its documents; what any game needs is in `sw` itself.

| Game | What it is |
| --- | --- |
| [Charon](sw/charon/README.md) | A top-down shooter after the end of the world; its first level can be played |

## Checks

`greek_tb` works out each pixel by its own rule and compares it with the console's output. It also
checks the length of lines and frames, that no dot comes too late and that no bus cycle goes where
nothing is: 1,376,811 checks, 0 failures in Questa 2021.1 and in Verilator 5.052 (2026-12-30).

`greek_scene_tb` does the same for eight pictures of the fight at both sizes and twenty-six of level 1, some while it zooms, against
`sw/charon/art/charon_scene_image.py`'s own calculation: 22,156,618 checks. `greek_ddr_tb` has random traffic for
`greek_ddr`, all four that use it, in both halves of the DDR: 522,400 checks in Questa, 509,561 in Verilator, with the SH-2's lines (2027-01-01); it finds seven of seven faults planted in the triangle engine's part. Each write of the program to the sample engine has to be the one that the
same program makes on a PC. Both have 0 failures in both simulators (2026-12-30).

`greek_bus_tb` asks `greek_bus` for words, lines, writes and registers at random, with the SH-2 at a half, a third and a fifth of the
clock. It checks each word, that all writes before it are made when a register's cycle begins, that what goes to the triangle engine without being waited for arrives, and the clocks that
[Greek's hardware](doc/GREEK_HARDWARE.md#address-map) gives: 196,220 checks in Questa 2021.1, 196,210 in Verilator 5.052, 0 failures (2027-01-01). It found seven of seven faults planted in `greek_bus`, and five of five in what CHANGELOG 9.54 changed.

`greek_tb` covers five descriptors a list with no turning, filter, windows or collisions; the sprite
engine's own benches cover those.

`greek_pill_tb` compares 24 pictures of the pill with those that the reference models of the sprite and the triangle engine make of the same program on a PC (`make pill_places`): the 3D at 320 x 240 and
640 x 480, the sprites' lines once and twice, the pill of glass and solid, and the 3D switched off. 1,230,727 checks in each of eight cases, 0 failures in Verilator 5.052 and in Questa 2021.1 (2026-12-31); it finds five of six faults planted in
the wiring, and the sprite engine's `sprite_engine_bg_tb` the sixth. Six more cases, 18 pictures, are the corridor's (`make corridor_places`): both sizes, five times the staff, and looking back.
All 14 have 0 failures in both simulators (2026-12-31). The last six, 18 pictures, are the hero of Charon on show (`make salesman_places`): sprites with a
palette in front of a wall, drawn once and twice as large, and no triangles. All 20 have 0 failures in Verilator 5.052
and Questa 2021.1 (2026-12-31); at most 12,800 of 1,680,000 clocks a picture for the program.

`greek_game_tb` has Greek play [Charon](sw/charon/README.md) and compares pictures and sound, dot for dot, with the same program on a PC.
