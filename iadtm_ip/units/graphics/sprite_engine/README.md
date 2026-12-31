# Sprite Engine

Real-time sprite rendering and scaling engine for FPGA, targeting vga display output over a Wishbone bus.

**Maturity:** **Stub** as a whole: it draws sprites of any size, turn or slant, sharp or smooth, opaque, see-through
or glowing, cut off by windows or meshed, before or behind a picture from another unit, and reports which groups of them touch,
but it hasn't run on a board (`FEAT-057`).
Of the nine build steps, seven are done in simulation (2026-12-30): registers, list loader, the search
for each line's sprites, the line buffers, textures, scaling and turning, the smooth filter with soft edges, alpha and `ADD` of
sprites, texels and palette entries, the four clip windows and `MESH`, collisions between four groups, and an incoming background
with a priority for each dot. Since then also `MIX`, which takes a sprite part or all of the way to one flat colour, and a line table by which
sprites with `WAVE` are shifted on each line. Open are the limits checked row by row (8), and a demo on a board (9), for which the engine alone meets 100 MHz in the ZedBoard's part.

**New design:** [`doc/SPRITE_ENGINE_SPEC.md`](doc/SPRITE_ENGINE_SPEC.md) (2026-12-29) specifies a
new engine from the sprite hardware of the repository's consoles and answers those decisions. The author
chose its line buffer with smooth scaling in hardware the same day. Its [reference model](#reference-model)
is written, and its [RTL](#rtl) begun. After these two sections, this README still describes the earlier
design, which was never built.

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

Run with g++ 13.3 and Verilator 5.020 (2026-12-30); not yet with Verilator 5.052, Questa or xsim.

> Items marked **`[PLACEHOLDER]`** require verification or completion.

> Items marked **`⚠️`** flag known issues in the original documentation or source.

---

## Table of Contents

1. [Overview](#overview)

2. [System Architecture](#system-architecture)

3. [Memory Map](#memory-map)

4. [Sprite Engine Detail](#sprite-engine-detail)

5. [Rendering Pipeline](#rendering-pipeline)

6. [Scaling](#scaling)

7. [Buffer Swapping \& Frame Synchronization](#buffer-swapping--frame-synchronization)

8. [Wishbone Bus](#wishbone-bus)

9. [System Controller](#system-controller)

10. [Memory Controller](#memory-controller)

11. [FPGA Synthesis](#fpga-synthesis)

12. [Known Issues \& Inconsistencies](#known-issues--inconsistencies)

13. [Missing Features](#missing-features)

14. [Project Setup](#project-setup)

---

## Overview

The Sprite Engine is a small embedded system designed for real-time video and image manipulation. It supports scaling, rendering, and displaying sprites (images) on a vga display.

### Data Flow

```
User (Serial Terminal)
        │  RS232 commands
        ↓
System Controller ───────────────────────────────────┐
        │  Wishbone Bus transactions                  │
        ↓                                             │
Wishbone Arbitration Logic                           │
   ┌────┴────┬──────────────┬──────────────┐         │
   ↓         ↓              ↓              ↓         │
vga Ctrl   CPU (IRQ)   Sprite Engine   SRAM Ctrl ←──┘
   │                       │  (renders)      │
   │                       └────────────────→│
   │ (display)                               │
   └─────────────────────────────────────────┘
                    SRAM (frame buffers)
```

1. The end user sends 8-byte RS232 commands to the System Controller.

2. The System Controller translates these into Wishbone bus transactions.

3. Sprites are loaded via uart into the Sprite Buffer (SRAM).

4. The Sprite Engine is programmed with sprite location, scale, and rendering parameters.

5. Writing `1` to `SE_CTRL.START` triggers the Rendering Engine.

6. The Rendering Engine fetches, scales, and writes sprites into the render buffer.

7. On completion, an interrupt fires and the CPU swaps the display/render buffers.

8. The vga Controller streams the display buffer to the screen continuously.

---

## System Architecture

```mermaid

graph TD

    subgraph BUS0["SRAM Bus 0"]

        SC0[SRAM Controller BUS 0]

    end

    subgraph BUS1["SRAM Bus 1"]

        SC1[SRAM Controller BUS 1]

    end

    VGASW[vga / Wishbone BUS Switch]

    ARB[Wishbone Arbitration Logic]

    vga[vga Controller]

    CPU[CPU Interrupt Handler]

    SE[Sprite Engine]

    SC2[SRAM Controller Sprite Buffer]

    RS232[RS232 / uart]

    SYSCON[System Controller]

    SC0 <--> VGASW

    SC1 <--> VGASW

    VGASW <--> vga

    vga <--> ARB

    CPU <--> ARB

    SE <--> ARB

    ARB <--> SC2

    RS232 <--> SYSCON

    SYSCON <--> ARB

```

### Components

| Component | Description |
|-----------|-------------|
| vga Controller | Drives display at 640×480, 320×240, or 80×90 |
| CPU (Interrupt Handler) | Handles SE and vga interrupts; manages buffer swapping |
| System Controller | Accepts RS232 commands; masters them onto Wishbone |
| Memory Controller | Synchronous interface to Toshiba SRAM |
| Sprite Engine | Fetches, scales, and writes sprite pixels |
| Wishbone Arbiter | Round-robin bus access with `BUS_IN_USE_THRESHOLD` |

---

## Memory Map

### System Memory Map

| Name                  | Start Address | End Address  | Size  |
|-----------------------|---------------|--------------|-------|
| Render/Display Buffer | 0x0000_0000   | 0x001F_FFFF  | 2 MB  |
| vga Controller        | 0x0100_0000   | 0x010F_FFFF  | 1 MB  |
| Sprite Engine         | 0x0200_0000   | 0x020F_FFFF  | 1 MB  |
| Sprite Buffer         | 0x0300_0000   | 0x031F_FFFF  | 2 MB  |

> **[PLACEHOLDER]** Confirm whether the Render/Display Buffer region (2 MB) is split

> into two equal halves for double-buffering, and document the exact Buffer A / Buffer B

> base addresses used when writing `VGA_VBARa` and `VGA_VBARb`.

### Sprite Engine registers

| Register   | Address      | Width   | Access | Description                          |
|------------|--------------|---------|--------|--------------------------------------|
| SE_CTRL    | 0x0200_0000H | 32 bits | R/W    | Sprite Engine Control                |
| SE_SP_INDX | 0x0200_0004H | 32 bits | R/W    | Sprite Engine Index                  |
| SE_TF_0    | 0x0200_0008H | 32 bits | R/W    | Sprite Table Field 0 — Size          |
| SE_TF_1    | 0x0200_000CH | 32 bits | R/W    | Sprite Table Field 1 — Flags \& Scale |
| SE_TF_2    | 0x0200_0010H | 32 bits | R/W    | Sprite Table Field 2 — Source Addr   |
| SE_TF_3    | 0x0200_0014H | 32 bits | R/W    | Sprite Table Field 3 — Dest Addr     |
| SE_FRM     | 0x0200_0018H | 32 bits | R/W    | Frame Location (render buffer base)  |
| SE_FRM_SZ  | 0x0200_001CH | 32 bits | R/W    | Frame Size                           |
| SE_FRM_CLR | 0x0200_0020H | 32 bits | R/W    | Background Frame Color               |

> **Note:** The original documentation contained a copy-paste error in the SE_TF_1 table

> header (showed `SE_SP_INDX` instead of `SE_TF_1`) and listed SE_FRM at `0x0200_0014H`

> (conflicting with SE_TF_3). Both are corrected in the tables above.

#### SE_CTRL Fields

| Field       | Bits | Access | Description                                                        |
|-------------|------|--------|--------------------------------------------------------------------|
| Reserved    | 31:2 | N/A    | Reserved — no defined functionality                                |
| SE_INT_STAT | 1    | R/W    | Interrupt status — set when current frame render completes         |
| START       | 0    | WO     | Write `1` to start rendering; auto-resets to `0` one clock later  |

#### SE_SP_INDX Fields

| Field    | Bits | Access | Description                            |
|----------|------|--------|----------------------------------------|
| Reserved | 31:4 | N/A    | Reserved                               |
| SP_INDEX | 3:0  | R/W    | Index into the 16-element Sprite Block |

> **[PLACEHOLDER]** Document hardware behavior when SP_INDEX wraps from 15 to 0, and

> whether out-of-range values (written via the upper bits) are clamped or ignored.

#### SE_TF_0 Fields — Sprite Size

| Field    | Bits  | Access | Description                          |
|----------|-------|--------|--------------------------------------|
| V_SIZE   | 31:24 | R/W    | Vertical size of the sprite          |
| H_SIZE   | 23:16 | R/W    | Horizontal size of the sprite        |
| ALPHA    | 15:8  | R/W    | Alpha value *(not yet supported)*    |
| ANGLE    | 7:0   | R/W    | Rotation angle *(not yet supported)* |

> **Note:** The original documentation listed a Reserved field at bits `31:4` in SE_TF_0, which

> conflicted with V_SIZE at `31:24`. The Reserved field has been removed from the table

> above; bits `31:24` belong to V_SIZE and bits `23:16` to H_SIZE with no overlap.

> With each field 8 bits wide, the maximum sprite dimension is **255 pixels**.

> **[PLACEHOLDER]** Confirm the 255-pixel maximum dimension against the RTL and

> document any hardware clamping behavior.

#### SE_TF_1 Fields — Sprite Flags \& Scale

| Field        | Bit   | Access | Description                                 |
|--------------|-------|--------|---------------------------------------------|
| Reserved     | 31:21 | N/A    | Reserved                                    |
| SPRITE_VALID | 20    | R/W    | `1` = sprite active; `0` = skip this slot   |
| FLIP_VERTI   | 19    | R/W    | Flip vertically *(not yet supported)*       |
| FLIP_HORIZ   | 18    | R/W    | Flip horizontally *(not yet supported)*     |
| X_SCALE_DIR  | 17    | R/W    | `1` = horizontal up-scale, `0` = down-scale |
| X_SCALE      | 16:9  | R/W    | Horizontal scale factor (valid: 1—8)        |
| Y_SCALE_DIR  | 8     | R/W    | `1` = vertical up-scale, `0` = down-scale   |
| Y_SCALE      | 7:0   | R/W    | Vertical scale factor (valid: 1—8)          |

> **[PLACEHOLDER]** X_SCALE is 8 bits wide but only values 1—8 are meaningful.

> Document whether values 0 and 9—255 are clamped, treated as invalid, or cause

> undefined hardware behavior.

#### SE_TF_2 / SE_TF_3

| Register | Field     | Bits | Access | Description                       |
|----------|-----------|------|--------|-----------------------------------|
| SE_TF_2  | FRAME_SRC | 31:0 | R/W    | Source sprite memory address      |
| SE_TF_3  | FRAME_DST | 31:0 | R/W    | Destination render buffer address |

#### SE_FRM_SZ Fields

| Field        | Bits  | Access | Description                           |
|--------------|-------|--------|---------------------------------------|
| FRAME_SIZE_X | 31:16 | R/W    | Horizontal size of the render buffer  |
| FRAME_SIZE_Y | 15:0  | R/W    | Vertical size of the render buffer    |

#### SE_FRM_CLR Fields — Background Color

| Field        | Bits  | Access | Description          |
|--------------|-------|--------|----------------------|
| Reserved     | 31:24 | N/A    | Reserved             |
| BACKGROUND_R | 23:16 | R/W    | Background red hue   |
| BACKGROUND_G | 15:8  | R/W    | Background green hue |
| BACKGROUND_B | 7:0   | R/W    | Background blue hue  |

---

## Sprite Engine Detail

### Sprite Block

An array of **16 sprite elements**, each described by 4 register fields (SE_TF_0 through SE_TF_3). Sprites are selected and programmed by writing the index to `SE_SP_INDX` then writing to the SE_TF_x registers.

```
Sprite Block (16 entries)
┌────┬──────────────┬──────────────┬──────────────┬──────────────┐
│ #  │ TF_0         │ TF_1         │ TF_2         │ TF_3         │
│    │ (size/alpha) │ (flags/scale)│ (src addr)   │ (dst addr)   │
├────┼──────────────┼──────────────┼──────────────┼──────────────┤
│  0 │              │              │              │              │
│  1 │              │              │              │              │
│ .. │    ...       │    ...       │    ...       │    ...       │
│ 15 │              │              │              │              │
└────┴──────────────┴──────────────┴──────────────┴──────────────┘
```

### Sprite Format

Sprites use **24-bit color depth** stored interleaved per pixel in **BGR byte order**

(matching standard BMP file format). No color palette is used.

```
Memory layout for a row of 4 pixels:
Offset: 0    1    2    3    4    5    6    7    8    9    10   11
Data:  [B1] [G1] [R1] [B2] [G2] [R2] [B3] [G3] [R3] [B4] [G4] [R4]
        └── pixel 1 ──┘ └── pixel 2 ──┘ └── pixel 3 ──┘ └── pixel 4 ──┘
```

> **Note:** The original documentation illustrated the pixel layout as R, G, B.

> This was incorrect — both the BMP file format and the C-model source code use

> **Blue-first (BGR)** byte order. The memory layout above reflects the correct order.

> **Note (C-model bug — fixed):** The original C-model `write_bmp_header()` used

> `54 + (3 × W × H)` for file size, ignoring BMP 4-byte row padding. All row

> read/write functions now compute `row_stride = (W × 3 + 3) \& \~3` and emit/skip

> the correct number of padding bytes.

---

## Rendering Pipeline

```mermaid

flowchart LR

    MEM[(Sprite Buffer\\nSRAM)]

    FETCH[Sprite\\nFetcher]

    HU[Horizontal\\nUp Scaler]

    VU[Vertical\\nUp Scaler]

    HD[Horizontal\\nDown Scaler]

    VD[Vertical\\nDown Scaler]

    WB[Pixel\\nWrite-Back]

    OUT[(Render Buffer\\nSRAM)]

    MEM -->|fetch| FETCH

    FETCH -->|stall/data| HU

    HU -->|stall/data| VU

    VU -->|stall/data| HD

    HD -->|stall/data| VD

    VD -->|stall/data| WB

    WB -->|write| OUT

```

Each pipeline stage shares the same stall/data interface, allowing stages to be independently bypassed when not needed. The Sprite Fetcher also handles horizontal and vertical flipping (when implemented) before data enters the scale stages.

> **Design constraint:** Up Scaler stages appear *before* Down Scaler stages in the

> pipeline. As a result, each sprite must use either up-scaling **or** down-scaling

> per axis — not both in the same render pass. `X_SCALE_DIR` and `Y_SCALE_DIR` may

> be set to different directions (e.g., X up + Y down) and the pipeline will handle

> them independently since the H and V stages are separate.

>

> **[PLACEHOLDER]** Confirm the mixed X-up + Y-down case against the RTL and add a

> test case to the validation plan.

---

## CPU State Machine

The CPU (Interrupt Handler) is a simple FSM managing two interrupt scenarios:

```mermaid

stateDiagram-v2

    [*] --> IDLE

    IDLE --> CLR_LINE_FIFO : vga Line-FIFO underrun IRQ

    CLR_LINE_FIFO --> CLR_LINE_FIFO_DONE

    CLR_LINE_FIFO_DONE --> IDLE

    IDLE --> WAIT_FOR_VGA_DONE : Sprite Engine render complete IRQ

    WAIT_FOR_VGA_DONE --> SWITCH_BUFFERS : vga done fetching current frame

    SWITCH_BUFFERS --> CLR_SE_INT

    CLR_SE_INT --> CLR_SE_INT_DONE

    CLR_SE_INT_DONE --> RESTART_SE

    RESTART_SE --> IDLE

```

**Scenario 1 — Line FIFO Underrun (fatal):** The vga Controller failed to fill its

line FIFO fast enough. This state exists only to measure minimum bus bandwidth and

does not occur in normal operation.

**Scenario 2 — Frame Sync:** Triggered when the Sprite Engine completes a frame.

The CPU waits for vga to finish reading the current buffer, then atomically swaps

the display and render buffer pointers before restarting the Sprite Engine.

---

## Scaling

### FIR Filter Formula

All four scale stages share the same 3-tap FIR interpolation formula:

```
Interpolated Pixel = (i[n-1] × C1  +  i[n] × C2  +  i[n+1] × C3)
                     ─────────────────────────────────────────────
                                    C1 + C2 + C3
Where:
  i        = current row (vertical) or current line (horizontal)
  n        = index of the center TAP pixel
  C1, C2   = coefficients for the outer and center samples
  GAIN     = C1 + C2 + C3
```

> ⚠️ **FIR coefficients C1, C2, C3 are unknown:** In the original C-model source files,

> C1, C2, and C3 were defined as placeholder values (`.x.x`) due to illegible OCR from

> the scanned document. The current `bmp_scaler.c` substitutes `C1=C2=C3=1` (unweighted

> average), which **does not match the hardware FIR filter**. The hardware was designed

> to give the center tap (C2) the most weight.

>

> **[PLACEHOLDER]** Replace with actual hardware coefficient values:

> ```c

> #define C1  ( /* TODO */ )   // Weight for preceding sample

> #define C2  ( /* TODO */ )   // Weight for center sample (highest)

> #define C3  ( /* TODO */ )   // Weight for following sample

> ```

> Common choices: `{1,2,1}` (gain=4) or `{1,4,1}` (gain=6).

### Down Scaling (1/2× to 1/8×)

Each output pixel is computed from a 3-tap window centered on the selected input pixel.

Intermediate pixels are dropped between output samples.

```
Input:   p0   p1   p2   p3   p4   p5   p6   p7   p8
              ↓              ↓              ↓
1/2×:        out0           out1           out2
         FIR(p0,p1,p2)  FIR(p2,p3,p4)  FIR(p4,p5,p6)
              ↓                    ↓
1/3×:        out0                 out1
         FIR(p0,p1,p2)       FIR(p3,p4,p5)
```

**Vertical down-scaling** follows the same pattern across rows. The first output row

is produced after receiving input row 1. Subsequent output rows are produced every

`scale_factor` input rows:

| Input Row | 1/2× | 1/3× | 1/4× | 1/5× |
|-----------|------|------|------|------|
| 0         | seed | seed | seed | seed |
| 1         | **0**| **0**| **0**| **0**|
| 2         | —    | —    | —    | —    |
| 3         | **1**| **1**| —    | —    |
| 4         | —    | —    | **1**| —    |
| 5         | **2**| —    | —    | **1**|
| 6         | —    | **2**| —    | —    |

### Up Scaling (1× to 8×)

A state machine generates up to 7 interpolated pixels between each triplet of input

pixels (x=prev, y=center, z=next). The `scale_chart[scale_factor-1][state]` table

drives which combination is emitted at each step:

```
Input:    ──── x ──────────────────── y ──────────────────── z ────
                        ↓                   ↓
                  (window advances)   (window advances)
2× output:   FIR(x,y,z)    y
3× output:   FIR(x,y,z)    y    FIR(y,z,next)
4× output:   y    FIR(x,y,z)    FIR(y,z,next)    z
```

> **[PLACEHOLDER]** add a worked numerical example showing a 3-pixel input up-scaled

> to 2× and 4× with actual pixel values, for use in validating the C-model against

> expected hardware output.

---

## Buffer Swapping \& Frame Synchronization

```mermaid

sequenceDiagram

    participant SE as Sprite Engine

    participant CPU as CPU IRQ Handler

    participant vga as vga Controller

    participant SRAM as SRAM

    SE->>SRAM: Render frame N into Buffer A

    SE->>CPU: IRQ: render complete

    CPU->>vga: Poll: done reading Buffer B?

    vga-->>CPU: Yes, frame N-1 display complete

    CPU->>vga: Write VGA_VBARa → Buffer A (display)

    CPU->>SE: Write SE_FRM → Buffer B (render)

    CPU->>SE: Write SE_CTRL.START = 1

    SE->>SRAM: Render frame N+1 into Buffer B

    vga->>SRAM: Read and display Buffer A (frame N)

```

> **[PLACEHOLDER]** Document the exact Wishbone register writes used for the buffer

> swap (specific VGA_VBARa / VGA_VBARb values), and the vga status register bit the

> CPU polls to confirm the current frame readout is complete.

---

## Wishbone Bus

All components comply with the **WISHBONE B3 Shared Bus Interconnection** standard.

```
  Master                        Slave
┌──────────┐                  ┌──────────┐
│ ADDR_O ──┤──────────────────├→ ADDR_I │
│ DAT_O  ──┤──────────────────├→ DAT_I  │
│ WE_O   ──┤──────────────────├→ WE_I   │
│ STB_O  ──┤──────────────────├→ STB_I  │
│ CYC_O  ──┤──────────────────├→ CYC_I  │
│ ACK_I  ←─┤──────────────────├── ACK_O │
│ DAT_I  ←─┤──────────────────├── DAT_O │
└──────────┘                  └──────────┘
                ↕
           Arbiter routes
           all M→S signals
```

### Key Signals

| Signal   | Width | Description                              |
|----------|-------|------------------------------------------|
| CLK_I    | 1     | System clock                             |
| RST_I    | 1     | Synchronous reset                        |
| DAT_I/O  | 64    | 64-bit data bus                          |
| ADDR_O   | 32    | Output address from master               |
| STB_O/I  | 1     | Strobe — valid address and data present  |
| ACK_O/I  | 1     | Acknowledge — data latched or ready      |
| WE_O     | 1     | `1` = write, `0` = read                  |
| SEL_O    | 4     | Byte-lane select (32-bit lane)           |
| CYC_O/I  | 1     | Bus cycle in progress                    |
| LOCK_O   | 1     | Cycle cannot be interrupted              |
| ERR_I    | 1     | Error signal (unused — always 0)         |
| RTY_I    | 1     | Retry signal (unused — always 0)         |

> **[PLACEHOLDER]** Document the actual value of `BUS_IN_USE_THRESHOLD` used in

> synthesis, and provide a bandwidth analysis confirming the vga Controller always

> receives sufficient bus time to avoid line FIFO underruns at each supported

> resolution and clock speed.

---

## System Controller

Accepts 8-byte serial packets over RS232 and drives them as Wishbone write transactions:

```
Byte:   0       1       2       3       4       5       6       7
     [A 31:24][A 23:16][A 15:8][A 7:0][D 31:24][D 23:16][D 15:8][D 7:0]
      └───────────── Address ───────────┘└──────────── Data ─────────────┘
```

The RS232 core (NS16550A-compatible) operates in **FIFO-only mode** at a fixed baud rate requiring no software configuration after reset.

> **[PLACEHOLDER]** Document the fixed post-reset baud rate and the divisor register

> value used. Formula: `baud = F_clk / (16 × divisor)`.

---

## Memory Controller

Synchronous state-machine interface to Toshiba **TC55VBM416AFTN55** SRAM.

Timing figures are shown for both the 50 MHz design target and the \~27 MHz achieved clock:

| Operation | Bus Width | Clocks | Time @ 50 MHz (target) | Time @ 27 MHz (actual) |
|-----------|-----------|--------|------------------------|------------------------|
| Write     | 16 bits   | 12     | 240 ns                 | \~444 ns                |
| Read      | 16 bits   | 10     | 220 ns                 | \~370 ns                |

> **[PLACEHOLDER]** Verify that the SRAM chip's rated access time is met at the \~370—444 ns

> actual durations and document the result.

---

## FPGA Synthesis

**Target:** Xilinx Spartan-3 `xc3s1000-5fg320`  

**Tool:** Xilinx ISE 8.1i  

**Simulation:** ModelSim SE 6.1 (Linux)

### Device Utilization

| Metric                       | Used    | Available | Utilization |
|------------------------------|---------|-----------|-------------|
| Slice Flip Flops             | 2,099   | 15,360    | 13%         |
| 4-input LUTs                 | 7,153   | 15,360    | 46%         |
| Occupied Slices              | 6,709   | 7,680     | **87%**     |
| Bonded IOBs                  | 153     | 221       | 69%         |
| Block RAMs                   | 7       | 24        | 29%         |
| Total equivalent gate count  | 897,223 | —         | —           |

### Timing

| Constraint              | Requested | Achieved  | Slack     | Status  |
|-------------------------|-----------|-----------|-----------|---------|
| Core clock (TS_clk)     | 20.0 ns   | 36.4 ns   | −16.4 ns  | ❌ FAIL |
| SRAM_2 IO[6] offset     | 20.0 ns   | 21.4 ns   | −1.4 ns   | ❌ FAIL |
| SRAM_3 IO[12] offset    | 20.0 ns   | 20.3 ns   | −0.3 ns   | ❌ FAIL |
| Unconstrained max clock | —         | \~27 MHz   | —         | —      |

> **[PLACEHOLDER]** Document each of the 3 failing critical paths by name, their

> location in the RTL, and the proposed resolution (false-path annotation,

> multi-cycle path constraint, or RTL restructuring).

---

## Known Issues \& Inconsistencies

All issues are also flagged inline above with ⚠️. This table provides a consolidated reference.

### Documentation Errors (corrected in this README)

| # | Location | Original Error | Fix Applied |
|---|----------|---------------|-------------|
| 1 | SE_TF_1 register table | Header showed `SE_SP_INDX` instead of `SE_TF_1` | Corrected in register table |
| 2 | SE_FRM register address | Listed as `0x0200_0014H`, conflicting with SE_TF_3 | Corrected to `0x0200_0018H` |
| 3 | SE_TF_0 Reserved field | `Reserved` at bits `31:4` overlapped `V_SIZE` at `31:24` | Removed overlapping Reserved row |
| 4 | Sprite Format pixel order | Documented as RGB | Corrected to BGR throughout |
| 10 | Memory Controller, timing | Timing figures only stated at unachieved 50 MHz target | Added actual \~27 MHz timing column |

### Open Issues Requiring Author Action

| # | File(s) / Area | Issue |
|---|----------------|-------|
| 5 | All C-models | FIR coefficients C1/C2/C3 are OCR placeholders; `bmp_scaler.c` uses `1,1,1` — does not match hardware weighted filter |
| 6 | All C-models, `write_bmp_header()` | File size = `54 + 3×W×H` ignored BMP 4-byte row padding; corrupted output when `(W×3) mod 4 ≠ 0` | **Fixed** — all row read/write functions now use `row_stride = (W×3 + 3) \& \~3` |
| 7 | All C-models | `dummy_byte` initial value garbled by OCR; functionally overwritten on first read but should be confirmed |
| 8 | Rendering Pipeline | Mixed X-up + Y-down per sprite needs RTL verification; added as design constraint note |
| 9 | Missing C-Model | `horizontal_down_scaler.c` was never written; RTL exists but the algorithm has no C-model verification |

---

## Missing Features

Features defined in the register map or discussed in the document but **not yet implemented**:

| Feature | Register Field | Notes |
|---------|---------------|-------|
| Horizontal flip | SE_TF_1.FLIP_HORIZ [18] | Register defined; RTL handles in Sprite Fetcher but marked unsupported |
| Vertical flip | SE_TF_1.FLIP_VERTI [19] | Register defined; RTL handles in Sprite Fetcher but marked unsupported |
| Alpha transparency | SE_TF_0.ALPHA [15:8] | Register defined; blending engine architecture designed but not built |
| Sprite rotation | SE_TF_0.ANGLE [7:0] | Register defined; CORDIC algorithm designed but not built |
| Horizontal Down Scaler C-Model | — | RTL exists; no C-model or algorithm documentation provided |
| Screen Render Engine | VGA_VBARa/b | Double-buffer infrastructure exists; Z-ordered sprite compositing not implemented |

> **[PLACEHOLDER]** For each unimplemented feature, assign an implementation priority

> (P1 / P2 / P3), an estimated gate cost impact, and a target milestone.

---

## Project Setup

All project files assume the base path `C:\\sprite_engine`.

> **[PLACEHOLDER]** If porting to Linux or macOS, document updated path conventions

> and provide a Makefile or CMake configuration.

### Directory Structure

```
C:\sprite_engine\
├── RTL\
│   ├── RTL.ise                  ← Xilinx ISE synthesis project
│   ├── sprite_engine.mpf        ← ModelSim simulation project
│   ├── fpga_top.v               ← Top-level
│   ├── CPU\cpu_top.v
│   ├── SRAM\sram.v
│   ├── RAMS\                    ← Line buffer RAMs
│   ├── SYSCON\                  ← uart / System Controller
│   ├── vga\                     ← vga Controller
│   └── SE\                      ← Sprite Engine pipeline RTL
└── sprites\                     ← Input BMP files (24bpp uncompressed)
```

### Simulation

```bash

# ModelSim SE 6.1 (Linux)

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../ISSUES.md).

vsim -do "do RTL/sprite_engine.mpf"

```

Compatible with: ModelSim SE 6.1, Veratakwin, VCS.

### Synthesis

Open `C:\\sprite_engine\\RTL\\RTL.ise` in **Xilinx ISE 8.1i**.  

Target: `xc3s1000-5fg320` (Spartan-3).

### C-Models

```bash

gcc -Wall -Wextra -o bmp_scaler bmp_scaler.c

# Usage:

./bmp_scaler <input.bmp> <h_scale> <v_scale>

# Scale arguments:

#   Positive (2—8)  : up-scale by that factor

#   Negative (-2..-8): down-scale by that factor

#   1 or -1         : passthrough (copy only)

# Examples:

./bmp_scaler sprite.bmp  2  2    # 2× up both axes

./bmp_scaler sprite.bmp -2 -2   # 2× down both axes

./bmp_scaler sprite.bmp  3 -2   # 3× H up, 2× V down

```

> ⚠️ **Reminder:** `bmp_scaler.c` uses `C1=C2=C3=1` (unweighted average). Update the

> FIR coefficients to match the hardware before using it as a verification reference.

### Supported vga Resolutions

| Resolution | Notes                                  |
|------------|----------------------------------------|
| 640×480    | Standard vga                           |
| 320×240    | Quarter vga                            |
| 80×90      | Minimal test mode                      |

> **[PLACEHOLDER]** Document the pixel clock frequency and horizontal/vertical timing

> parameters (front porch, sync pulse width, back porch) for each resolution.

> Confirm whether these are loaded from `VGA_HTIM` / `VGA_VTIM` registers at runtime

> or hard-coded in the RTL.
