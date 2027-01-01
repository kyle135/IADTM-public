# Sprite Engine

Draws up to 256 sprites from a list in memory, line by line, without a frame buffer: 640 dots a line at 100 MHz, registers
over APB, list and textures over AXI. A sprite has any size, turn or slant, is sharp or smooth, opaque, see-through or
glowing, may be cut off by a window or meshed, and is before or behind a picture from another unit. The engine reports which
groups of sprites touch, and can shift sprites line by line or bring them to one flat colour.

**Maturity:** **Hardware Verified** inside [Greek](../../consoles/greek/README.md), our own console, on the ZedBoard, where the
game Charon is drawn with it. There its own count of a line's clocks, `STAT_LINE`, agrees with the clock budget (*measured*,
2026-12-31, [the figures](doc/SPRITE_ENGINE_SPEC.md#10-memory-clocks-and-budget)); single dots were not checked on the board. In simulation every dot equals the reference
model's, and every limit of the [specification](doc/SPRITE_ENGINE_SPEC.md#11-at-the-limits) is checked row by row (2026-12-31).
All nine build steps are done (`FEAT-057`).

- [Specification](doc/SPRITE_ENGINE_SPEC.md): what it does, the sprite list, registers, interfaces, clocks, limits, verification
- [RTL](#rtl), [Vivado project](#vivado-project) and [reference model](#reference-model)
- [The earlier design](doc/EARLIER_DESIGN.md), which this README described before and which was never built

## RTL

| File | Does |
| --- | --- |
| [`hdl/sprite_engine.sv`](hdl/sprite_engine.sv) | Top: the ports of the specification's section 9, and wiring. `BG_IN` = 1 has a background come in; [section 9](doc/SPRITE_ENGINE_SPEC.md#9-interfaces) says what its source has to do |
| [`hdl/sprite_engine_regs.sv`](hdl/sprite_engine_regs.sv) | Registers, interrupts, counts and writes to the palette and the line table, on [`apb_register_bank`](../../apb/apb_register_bank/README.md) |
| [`hdl/sprite_engine_list.sv`](hdl/sprite_engine_list.sv) | Loads the sprite list over AXI in vertical blank: links, calls, origins, animation, and every way it can end |
| [`hdl/sprite_engine_find.sv`](hdl/sprite_engine_find.sv) | The sprite table, the line table, and the search for the sprites on a line, one a clock |
| [`hdl/sprite_engine_walk.sv`](hdl/sprite_engine_walk.sv) | Sets up each sprite on a line and goes through its dots, one a clock, with the addresses of each one's texel, or of four for a smooth sprite: any size, turn or slant, flips, soft or repeated edges, and textures that repeat. The clip windows and `MESH` leave dots out here |
| [`hdl/sprite_engine_cache.sv`](hdl/sprite_engine_cache.sv) | The texture cache: 16 KB, up to eight AXI reads asked for ahead while the dots wait in a FIFO, and the four lines used last, which all texels are picked from |
| [`hdl/sprite_engine_color.sv`](hdl/sprite_engine_color.sv) | Texels to colours in all formats, with 256 levels of alpha or a palette's 16, four palettes, the filter, and the sprite's tint or, with `MIX`, its flat colour; and whether a dot counts for collisions |
| [`hdl/sprite_engine_line.sv`](hdl/sprite_engine_line.sv) | The two line buffers: one is drawn into, front to back, by each sprite's `ALPHA` and `ADD`, while the other is shown and cleared. Each dot also has a flag for each collision group |
| [`hdl/sprite_engine_mix.sv`](hdl/sprite_engine_mix.sv) | The last stage: the sprites over the backdrop, or over the incoming background or behind it, by the priority of each of its dots |
| [`hvl/sprite_engine_tb.sv`](hvl/sprite_engine_tb.sv) | The RTL against the reference model over DPI, with random lists and textures, register traffic, memory delays and a display at its own pace |
| [`hvl/sprite_engine_small_tb.sv`](hvl/sprite_engine_small_tb.sv) | The same on an engine of 16 sprites, 8 on a line, 64 dots and 2 KB of cache, where the limits come up all the time |
| [`hvl/sprite_engine_bg_tb.sv`](hvl/sprite_engine_bg_tb.sv) | The small one with a background that comes in: any colours and priorities, at any pace, and at times it stops |
| [`hvl/sprite_engine_two_tb.sv`](hvl/sprite_engine_two_tb.sv) | Two engines, the picture of the first as the background of the second, each against a model of its own |
| [`hvl/sprite_engine_scene_bg_tb.sv`](hvl/sprite_engine_scene_bg_tb.sv) | The next one for scenes with a background |
| [`hvl/sprite_engine_scene_tb.sv`](hvl/sprite_engine_scene_tb.sv) | A whole scene as on a board, every dot against the model, and the RTL's picture as a BMP file. In a scene with `when` and `unless` it changes the list after the first frame, by the `COLLISION` that it reads from the RTL |

```sh
make verilator_all                                                  # all seven benches
make rtl_pictures                                                   # build/<scene>_rtl.bmp, all sixteen scenes drawn by the RTL
make budget_check                                                   # each line's clocks in 88 turned, scaled and smooth scenes, against the budget script
obj_dir_sprite_engine/Vsprite_engine_tb +SEED=7 +FRAMES=500         # other and more frames
obj_dir_sprite_engine_two/Vsprite_engine_two_tb +PICTURE=two.bmp    # one engine's picture behind another's
```

Since `i_bg_on` came (2026-12-31) all seven pass on Verilator 5.052 and in Questa 2021.1: 22,242,787 checks, 25,384,323 and, with a background that is off in one frame of four,
25,589,029 in the three random benches on Verilator.

With `MIX` and the line table (2026-12-31) all seven pass on both again. On Verilator the three random benches pass with every seed tried, 40 runs and 1.07 billion checks: 30,561,224,
27,481,450 and 27,240,645 with the first seed. In that full-size run 5,748 sprites had `WAVE` and were moved on 47,787 of their lines, and 10,005 had a `MIX`. Before that about one seed in
twelve reported a wrong number of clocks or groups; that was a mistake of the bench ([specification](doc/SPRITE_ENGINE_SPEC.md#14-verification)), no dot was wrong.
Of 36 faults planted for the two all caught.

With the limits checked row by row (2026-12-31) all seven pass on both, with 25,523,209, 27,523,128 and 27,310,951 checks in the three random benches with the first seed.
Of 48 faults planted for the limits 42 were caught at once and five only since the bench has `limits_by_hand`; one changes nothing. No fault was found in the RTL.

Results on Verilator 5.020 (2026-12-30), before that:

| Bench | Frames | Checks | Dots compared | Went by |
| --- | ---: | ---: | ---: | --- |
| `sprite_engine_tb` | 150 | 24,230,725 | 8,524,789 | 13,856 sprites loaded; 2,201 in a collision group, 3,683 lines on which groups meet, the flags of 8,010,961 dots; 2,625 with `MESH` and 2,632 with a window in the lists, 5,077 see-through ones and 1,784 with `ADD`; 78,071 times a smooth one on a line, 96,358 times a scaled, turned or slanted one; 953,505 reads of 32 bytes; 411 lines cut short, 610 that the display didn't take in time |
| `sprite_engine_small_tb` | 2,000 | 26,718,404 | 10,930,698 | 14,150 sprites loaded; 3,792 in a collision group, 3,719 lines on which groups meet, the flags of 9,790,019 dots; 4,265 with `MESH` and 4,387 with a window in the lists, 8,067 see-through ones and 2,848 with `ADD`; 74,298 times a smooth one on a line, 96,661 times a scaled or turned one; 399,515 reads; 969 lines cut short, 7,060 not taken in time; 325 frames with texels that can't be read, 254 lists that never end |
| `sprite_engine_scene_tb` | 2 | 1,229,774 | 614,400 | Scene `15_treasure`, a dive whose second frame follows from the first one's `COLLISION`, 96 sprites: the busiest line takes 1,787 of 3,200 clocks. `make rtl_pictures` runs it and the others |
| `sprite_engine_bg_tb` | 2,000 | 25,084,165 | 10,067,988 | A background comes in: of its dots 867,975 are in front of sprites and 242,536 seen through them; 6,238 lines on which it stops part of the way. 13,865 sprites loaded; 357,504 reads |
| `sprite_engine_scene_bg_tb` | 1 | 614,888 | 307,200 | Scene `16_ruins`, a temple under water that comes in as background, 32 sprites before, between and behind its columns: 1,699 of 3,200 clocks |
| `sprite_engine_two_tb` | 1 | 892,931 | 594,686 | Scene `2_turned` over scene `10_reef`, an engine each; the display stops on 30 lines |

No dot differs from the model's, nor which groups meet on a line, nor a dot's groups in the line buffer. Two frames in three
have likely things in their descriptors and the others anything.
The first three benches also stop loading in every clock there is, cut a line short at every dot there may be while reads are on their way,
begin a frame there, and draw 18 lists sharp and then smooth at full size, which has to give the same picture, and
192 stacks of seven layers with every `ALPHA`, and 320 frames of a white box under every kind of window and 400 of things that touch or just don't, and 144 of every `PRI` against every priority of the background, for all of which the bench
goes by a rule of its own. Seventeen more runs pass as well, 177.5 million dots: sixteen with other seeds, and seven of them
of the full-size bench, five of those built with `-GBG_IN=1`.
Each line's clocks equal what the specification's rules make of its sprites, reads included where memory always takes the same time, and eight upright scenes and 88 turned,
scaled and smooth ones take exactly the clocks that `sprite_engine_budget.py` gives. Of 58 faults planted for the background in copies of the RTL 57 are caught and one changes nothing. The
[specification](doc/SPRITE_ENGINE_SPEC.md#14-verification) has those of the earlier steps.

Yosys gives 6,096 LUTs, 15.5 block RAMs and 39 DSPs for the 7 series, 37 LUTs more with `BG_IN`, each module alone, and no latches. That was before
the mix's first register was there without `BG_IN` as well.

## Vivado project

For the engine's timing at 100 MHz, the clock that the specification counts on. Vivado 2024.2, placed and routed for the
ZedBoard's part without `BG_IN` (2026-12-30):

| | Before | With the mix's first register, and an adder less in the colours |
| --- | --- | --- |
| Worst setup slack | -1.255 ns, 31 endpoints fail | **+0.478 ns**, none fail |
| Worst hold slack | +0.036 ns | +0.037 ns |
| LUTs, registers | 5,436, 5,664 | 5,383, 5,466 |
| Block RAMs, DSPs | 16, 38 | 16, 33 |

So 100 MHz is met, with little to spare: the slowest path is in `sprite_engine_color`, from the row's colours to TINT.
[Greek](../../consoles/greek/README.md), a whole console around the engine, meets it too, on the ZedBoard. Greek has `BG_IN` since 2026-12-31 and still meets it. The Kintex-7 has not been built.

```sh
make vivado_project                                # makes the project and opens it, for the ZedBoard's part
make vivado_project VIVADO_PART=xc7k325tffg676-1 \
    XILINX_VIVADO_HOME=<path to>/2026.1/Vivado     # the QMTECH Kintex-7 board's; free from Vivado 2026.1 on
```

Without `make`: in Vivado, **Tools > Run Tcl Script...** and [`syn/sprite_engine_project.tcl`](syn/sprite_engine_project.tcl).
Then **Run Implementation**; there is no bitstream to generate. Each part has its own project,
`build/vivado/<part>/sprite_engine.xpr`, and its reports are in `sprite_engine.runs/impl_1/` beside it:
`sprite_engine_fit_timing_summary_routed.rpt` and `sprite_engine_fit_utilization_placed.rpt`.

The sources come from `inc/sprite_engine_filelist.mk`; after a change to that list, run the same again and the project
follows. The top is [`syn/sprite_engine_fit.sv`](syn/sprite_engine_fit.sv), the engine between registers on
four pins, because it has more ports than the ZedBoard's part has pins. It leaves `BG_IN` at 0, so the
stage that takes a background isn't in the numbers. The clock is in [`syn/sprite_engine_fit.xdc`](syn/sprite_engine_fit.xdc).

## Reference model

A C++ model of the new design, written from the specification: registers and memory in, dots out. It runs
by itself or from a SystemVerilog bench, and both draw with the same code.

```sh
make model_test      # the hand cases, 302 checks; needs only a C++14 compiler
make pictures        # draws hvl/scenes/*.txt to build/*.bmp (python3 makes the art first)
make verilator_all   # among others the DPI bench: 78 checks in SystemVerilog, then the hand cases again
make scene_check     # every scene over DPI, and packed for $readmemh, against the program's CRC

build/sprite_engine_model draw hvl/scenes/7_scene.txt out.bmp   # one scene
build/sprite_engine_model list hvl/scenes/7_scene.txt           # the sprites the engine would load
build/sprite_engine_model pack hvl/scenes/7_scene.txt out       # out_mem.hex and out_reg.hex, and out_back.hex with a background
```

| File | Is |
| --- | --- |
| [`hvl/c_model/sprite_engine_model.cpp`](hvl/c_model/sprite_engine_model.cpp) | The model |
| [`hvl/c_model/sprite_engine_cases.cpp`](hvl/c_model/sprite_engine_cases.cpp) | Its hand cases |
| [`hvl/c_model/sprite_engine_scene.cpp`](hvl/c_model/sprite_engine_scene.cpp) | The scene tool: BMP pictures and a scene file into textures, a palette and a list, and what software would change in it after a collision. The language is described at its top |
| [`hvl/c_model/sprite_engine_main.cpp`](hvl/c_model/sprite_engine_main.cpp) | The program |
| [`hvl/c_model/sprite_engine_dpi.cpp`](hvl/c_model/sprite_engine_dpi.cpp), [`hvl/sprite_engine_model_pkg.sv`](hvl/sprite_engine_model_pkg.sv) | The DPI side; the package says how an RTL bench uses it |
| [`hvl/sprite_engine_model_tb.sv`](hvl/sprite_engine_model_tb.sv) | A bench that proves the DPI side. No RTL is in it |
| [`scripts/sprite_engine_art.py`](scripts/sprite_engine_art.py), [`sprite_engine_reef.py`](scripts/sprite_engine_reef.py), [`sprite_engine_deep.py`](scripts/sprite_engine_deep.py), [`sprite_engine_cabin.py`](scripts/sprite_engine_cabin.py), [`sprite_engine_treasure.py`](scripts/sprite_engine_treasure.py), [`sprite_engine_ruins.py`](scripts/sprite_engine_ruins.py) | Draw the art that the scenes use; the second that of `10_reef`, `11_loop` and `12_smooth`, the third most of `13_glow`, the fourth the cabin of `14_cabin`, the fifth the chest, shell and lamps of `15_treasure`, the last the three planes of `16_ruins`' background |

Runs with g++ 13.3, Verilator 5.020 and 5.052, and Questa 2021.1; not yet with xsim.
