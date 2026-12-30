# Greek

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../ISSUES.md). Greek has no row there yet.

A console of our own, not a copy of an existing one: an SH-2
([`hit_sh2`](../../cpu/hit_sh2/README.md)) and our
[sprite engine](../../graphics/sprite_engine/README.md), which draws up to 256 scaled, turned and
see-through sprites at 640 x 480. "Greek" is a working name: it has not been checked against
trademarks or other consoles.

**Documents:** [doc/GREEK_HARDWARE.md](doc/GREEK_HARDWARE.md) has the address map and how the RTL
works; [doc/GREEK_GATES.md](doc/GREEK_GATES.md) the gates, and what is still to be decided.

## Status

| | |
| --- | --- |
| **Works** | A C program in the boot ROM makes textures, a palette and a new sprite list for each picture, and the sprites move. In simulation every pixel of three pictures is right, and the picture has been seen on the ZedBoard |
| **Fit** | On the ZedBoard's XC7Z020: 16,533 LUTs (31%), 52 block RAM tiles (37%), 37 DSPs (17%); 100 MHz met by 0.663 ns, the SH-2 at 33.3 MHz (2026-12-30). Greek alone (`make fit`): 16,762 LUTs, met by 0.265 ns |
| **Missing** | DDR, sound, controllers, games from a card |
| **Boards** | [ZedBoard](../../../../iadtm_fpga/xilinx/zedboard_xc7z020/greek/README.md): Hardware Verified for the demo (2026-12-30) |

## Quick Start

```bash
make questa_all      # runs the demo, checks every pixel (about a minute)
make verilator_all   # the same in Verilator (seconds, once built)
make sw              # builds sw/greek_demo.c again; needs /NAS/tools/sh-elf
make fit             # Vivado 2024.2: size and speed on the XC7Z020
```

To see the pictures, after `make verilator_all`: `./obj_dir_greek/Vgreek_tb +PICTURE=/tmp/greek`
writes `/tmp/greek0.ppm` to `/tmp/greek2.ppm`.

## Modules

| File | What it is |
| --- | --- |
| `hdl/greek.sv` | The console: everything below, the SH-2 and the sprite engine |
| `hdl/greek_bus.sv` | The SH-2's address map, the boot ROM, the bridge to the engine's registers |
| `hdl/greek_ram.sv` | 128 KB of work RAM on chip, for the SH-2 and the engine at once |
| `hdl/greek_video.sv` | The 640 x 480 raster |
| `sw/greek.h` | The hardware for C programs |
| `sw/greek_crt0.S`, `sw/greek.ld` | A program's start and memory layout |
| `sw/greek_demo.c`, `.hex` | The demo, and its committed image |
| `sw/art/*.py` | Art for the first game, below |
| `hvl/greek_tb.sv` | The bench |

## The first game's art

A top-down shooter after the end of the world, in 16-colour pixel art, all of it our own. It is a
draft, and it runs on a PC only: none of it is in Greek's program yet.

```bash
python3 sw/art/greek_scene.py build/scene     # a fight that plays by itself: open scene.html
python3 sw/art/greek_people.py build/people   # every character's movements, as GIFs
```

`greek_people.py` poses six characters as figures of rods and balls and draws them for eight
directions; `greek_art.py` has the scenery, fire and ground. The scene is a list of sprites for each
picture, of kinds that the sprite engine has: up to 109 at once, about 510 KB of textures at 4 bits
a texel. That is more than the 128 KB of work RAM. They need Python 3 with NumPy and Pillow.

## Checks

`greek_tb` works out each pixel by its own rule and compares it with the console's output. It also
checks the length of lines and frames, that no dot comes too late and that no bus cycle goes where
nothing is: 1,376,810 checks, 0 failures in Questa 2021.1 and in Verilator 5.052 (2026-12-30).

It covers five descriptors a list with no turning, filter, windows or collisions; the sprite
engine's own benches cover those.
