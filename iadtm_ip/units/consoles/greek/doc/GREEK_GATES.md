# Greek: Gate Definitions

Each gate names its scope and what must be true for it to close. Gates 1 to 3 have been worked on. The
later gates are a **proposal**; their order and content are the author's to decide.

| Gate | Scope | Closes when | Status |
| --- | --- | --- | --- |
| 1 | SH-2, sprite engine, on-chip memory, 640 x 480 raster | A C program moves sprites and every pixel of several pictures is right, in Questa and Verilator | Criteria met 2026-12-30 |
| 2 | First board, still without DDR: the ZedBoard | Timing is met and the demo is seen on a display | Criteria met 2026-12-30 |
| 3 | DDR for lists, textures and programs | The demo runs from DDR with real textures and no dot is late under load | Textures and a recorded scene come from DDR in simulation and on the ZedBoard (seen 2026-12-30, LD1 and LD2 off). Open: lists are still in work RAM, the boot ROM starts a program in the DDR (level 1, 2026-12-31) |
| 4 | Controllers | A program follows the pads | Two pads are at H'2002000 and level 1 can be played with them: in simulation the SH-2's pictures are those of the PC (2026-12-31). A USB controller works on the ZedBoard (the author, 2026-12-31) |
| 5 | Sound | A program plays music and effects | Criteria met 2026-12-30: right in simulation, and heard on the ZedBoard |
| 6 | Programs from a card | A game starts from the card | Proposed |
| 7 | A 3D engine behind the sprites | A turning shape in 3D is seen behind a sprite on the ZedBoard, and every dot is right in simulation | Proposed: [plan](GREEK_3D_PLAN.md) |

## Gate 1

**Built.** `greek`, `greek_bus`, `greek_ram`, `greek_video`; a C start-up, header and demo.

**Checked.** `greek_tb`: 1,376,810 checks, 0 failures in Questa 2021.1 and Verilator 5.052
(2026-12-30). Three pictures of four sprites: 32-bit colour scaled by 4, 8-bit palette colour, one
opaque and one see-through box.

**Not checked.** A list with many sprites from this RAM. The other interrupts.

## Gate 2

**Built.** [`greek_zedboard_top`](../../../../../iadtm_fpga/xilinx/zedboard_xc7z020/greek/README.md): Greek with its picture on the VGA port and its state on the lights.

**Timing.** Met by 0.663 ns at 100 MHz, the SH-2 at 33.3 MHz. The first try, with the SH-2 at 50 MHz, missed by 7.3 ns:
with its cache the CPU needs about 27 ns (since 2027-01-01 it runs at 50 MHz: [Clocks](GREEK_HARDWARE.md#clocks)). The bus then got registers on both sides of the SH-2, the RAM one towards
the sprite engine, and the engine's colour stage lost an adder.

**Checked.** The top in Verilator against the console's own output. On the board, loaded over JTAG: the author saw the
demo's picture on a VGA monitor, with LD1 (a dot too late) and LD2 (a bus cycle to nowhere) off.

**Not checked.** How long it runs without a fault. HDMI: it isn't driven.

## Gate 3

**Built.** `greek_ddr`, the way to 32 MB of DDR (64 MB since 8.88) for the SH-2 and the engine; 240 lines shown twice;
`sw/greek_scene.c`, which plays the fight of `sw/charon/art/charon_scene.py` from DDR. It is a recording: the SH-2
works out where each sprite is on the screen and builds each list, but the fight's rules ran on a PC.

**Checked** (2026-12-30, Questa 2021.1 and Verilator 5.052, 0 failures). `greek_scene_tb`: 19,383,945 checks,
every pixel of eight pictures in four places of the scene, at 320 x 240 and at 640 x 480: while it zooms, the Hydra, the busiest line at 640 x 480, and the end where it starts again.
The same for twenty places of level 1, the hospital, at 640 x 480: tinted, slanted and stretched, with sprites that have a size of their own, and with windows.
`greek_ddr_tb`: 285,000 checks with random traffic from both sides; it finds each of three faults planted in
`greek_ddr`. The DDR model answers after 25 clocks and up to 48 more.

**Timing.** The ZedBoard's image meets 100 MHz by 0.493 ns.

**Not checked.** The other 2,072 pictures in the RTL. Programs and lists from DDR.

## Decided

| What | Decision |
| --- | --- |
| CPU | `hit_sh2` (2026-12-30) |
| Name | Greek, as a working name (2026-12-30) |
| Pictures | `sprite_engine` |
| First board | The ZedBoard (2026-12-30) |

## Open

| What | Notes |
| --- | --- |
| Next board | The sprite engine's specification names the QMTECH XC7K325T, which our Vivado 2024.2 has no device files for |
| Number of SH-2s | One so far. `hit_sh2` can also be a slave, as in the 32X and Saturn |
| Sound | Kyle chose a new sample engine, the sound twin of the sprite engine (2026-12-30): [sample_engine](../../../audio/sample_engine/README.md). The hospital gets waiting-room music that goes wrong |
| Byte order of textures | Words, as Gate 1 has it, or bytes: [Byte order](GREEK_HARDWARE.md#byte-order) |
| Where games come from | SD card is likely, as in the other consoles |
| Theme and games | Charon, a top-down shooter after the end of the world; its art and its [rules](../sw/charon/doc/CHARON.md) are a draft |
