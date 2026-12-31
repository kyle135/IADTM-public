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
works; [doc/GREEK_GATES.md](doc/GREEK_GATES.md) the gates, and what is still to be decided.

## Status

| | |
| --- | --- |
| **DDR** | Plays a recorded fight with textures from DDR: right to the pixel in simulation, and seen on the ZedBoard (2026-12-30) |
| **Sound** | The program plays a tune and the fight's effects. In simulation it writes what it should to the sample engine, which is right to the bit; heard by the author on the ZedBoard (2026-12-30), LD1 and LD2 off |
| **Works** | A C program in the boot ROM makes textures, a palette and a new sprite list for each picture, and the sprites move. In simulation every pixel of three pictures is right, and the picture has been seen on the ZedBoard |
| **Fit** | On the ZedBoard's XC7Z020: 18,449 LUTs (35%), 52 block RAM tiles (37%), 40 DSPs (18%); 100 MHz met by 0.590 ns, the SH-2 at 33.3 MHz (2026-12-30). Greek alone (`make fit`), before the DDR: 16,762 LUTs, met by 0.265 ns |
| **Missing** | Games from a card |
| **Boards** | [ZedBoard](../../../../iadtm_fpga/xilinx/zedboard_xc7z020/greek/README.md): Hardware Verified for the demo (2026-12-30) |

## Quick Start

```bash
make questa_all      # three benches (about 20 minutes, most of it the scenes)
make verilator_all   # the same in Verilator (seconds, once built)
make scene           # the recorded fight for the DDR; needs Python 3 with NumPy and Pillow
make level1          # level 1, the hospital, at 640 x 480; the same needs
make sound           # level 1's sound as build/level1_sound.wav, as the sample engine plays it
make sw              # builds the two programs again; needs /NAS/tools/sh-elf
make fit             # Vivado 2024.2: size and speed on the XC7Z020
```

To see the pictures, after `make verilator_all`: `./obj_dir_greek/Vgreek_tb +PICTURE=/tmp/greek`
writes `/tmp/greek0.ppm` to `/tmp/greek2.ppm`.

## Modules

| File | What it is |
| --- | --- |
| `hdl/greek.sv` | The console: everything below, the SH-2, the sprite engine and the sample engine |
| `hdl/greek_bus.sv` | The SH-2's address map, the boot ROM, the bridge to both engines' registers |
| `hdl/greek_ram.sv` | 128 KB of work RAM on chip, for the SH-2 and the engine at once |
| `hdl/greek_ddr.sv` | The way to the DDR, for the SH-2 and both engines at once |
| `hdl/greek_video.sv` | The 640 x 480 raster, or 240 lines shown twice |
| `sw/greek.h` | The hardware for C programs |
| `sw/greek_crt0.S`, `sw/greek.ld` | A program's start and memory layout |
| `sw/greek_demo.c`, `.hex` | The demo, and its committed image |
| `sw/greek_scene.c`, `.hex` | Plays the recorded fight from DDR |
| `sw/greek_sound.h` | Plays the tune and the effects; `sw/greek_sound_host.c` runs it on a PC |
| `sw/art/*.py` | Art for the first game, below |
| `hvl/greek_tb.sv` | The demo's bench |
| `hvl/greek_scene_tb.sv`, `greek_ddr_tb.sv` | The fight from DDR, and `greek_ddr` alone, with `greek_ddr_model.sv` |

## The first game's art

A top-down shooter after the end of the world, in 16-colour pixel art, all of it our own. It is a
draft. Greek plays the fight as a recording (`sw/greek_scene.c`); the rules of the game itself run
on a PC only.

```bash
python3 sw/art/greek_scene.py build/scene     # a fight that plays by itself: open scene.html
python3 sw/art/greek_people.py build/people   # every character's movements, as GIFs
```

[doc/GREEK_GAME.md](doc/GREEK_GAME.md) has the makers, the points and what is open. `greek_people.py`
poses eight characters as figures of rods and balls and draws them for eight directions; `greek_cars.py`
has the vehicles, `greek_drops.py` the weapons and upgrades; `greek_art.py` the scenery, fire and ground. The scene is a list of sprites for each
picture, of kinds that the sprite engine has: up to 152 at once, and a zoom of 1 to 1.5 for each picture,
which the engine does with its steps `A` and `D`. `greek_scene_image.py` packs it for the DDR, at 8 bits a texel:
3.1 MB with the recording. `make scene640` makes the same fight at 640 x 480 (7.6 MB): figures drawn anew at twice the size,
the rest doubled and smoothed. A line then has 3,200 clocks instead of 6,400, so some smoke and glow is left out where it is busiest. They need Python 3 with NumPy and Pillow.

`make level1` makes the first level, a hospital where the survivor wakes up: `greek_hospital.py` has its map and story, and the rules are
those of the street. It is a recording too: 33,740 pictures at 640 x 480, at most 200 sprites at once, in 41.9 million of the 67.1 million
bytes of Greek's DDR. The recording says where each sprite is in the world, and the SH-2 works out the zoom, the slant and what the screen's
edge leaves of it, as a game would. The packer stores each image once, an image and its mirror image once, and a run of sprites that was
there before only as a pointer to it. On a busy line it cuts away the lines of the floor that are all behind walls and doors, which changes no dot of the picture.

`greek_sound.py` makes all instruments and effects from arithmetic (2.8 MB as samples) and has the tune. Each picture says how much the
music is bent; the SH-2 plays the notes itself, once a picture.

## Checks

`greek_tb` works out each pixel by its own rule and compares it with the console's output. It also
checks the length of lines and frames, that no dot comes too late and that no bus cycle goes where
nothing is: 1,376,811 checks, 0 failures in Questa 2021.1 and in Verilator 5.052 (2026-12-30).

`greek_scene_tb` does the same for eight pictures of the fight at both sizes and twenty-six of level 1, some while it zooms, against
`sw/art/greek_scene_image.py`'s own calculation: 22,156,618 checks. `greek_ddr_tb` has random traffic for
`greek_ddr`, all three readers, in both halves of the DDR: 324,162 checks in Questa, 322,644 in Verilator. Each write of the program to the sample engine has to be the one that the
same program makes on a PC. Both have 0 failures in both simulators (2026-12-30).

`greek_tb` covers five descriptors a list with no turning, filter, windows or collisions; the sprite
engine's own benches cover those.

`make game` makes level 1 to be **played**: `sw/greek_game.c`, a program that runs from the DDR. The boot ROM (`greek_scene.c`) starts it when
it finds one there instead of a recording. `sw/art/greek_game_image.py` draws every pose of everyone in advance and writes down the
map. The same C runs on a PC (`sw/greek_game_host.c`), where `make game_soak` tries the rules and plays for a long time; `greek_game_tb` checks that the SH-2
makes the same pictures and the same sound, dot for dot. [GREEK_GAME.md](doc/GREEK_GAME.md#playing-it) says which rules are in it.
