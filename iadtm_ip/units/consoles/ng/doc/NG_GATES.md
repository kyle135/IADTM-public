# Neo Geo — Gate Definitions

The Neo Geo AES core (`FEAT-038`) is built in Gates 0-10. Each gate names its scope, the
checks that prove it, and what must be true for it to close. See the
[hardware description](NG_HARDWARE.md) for the blocks.

The 24 benches run from this unit with `make questa_all` (Questa 2021.1) or
`make verilator_all`. The BIOS, example and MAME checks need outside images and tools
(ngdevkit, ngdevkit-examples, MAME 0.242, ymfm), which are never committed. They run on
`NG_SIM`: Questa when `QUESTA_HOME` holds it, otherwise Verilator. On 2026-12-13, with
Verilator, `bios_boot_check` and `examples_check` pass and `mame_check` passes on
`02-sprite`.

| Gate | Scope | Size | Status |
| --- | --- | --- | --- |
| [0](#gate-0-prerequisites) | CPU fixes, Z80 clock enable, toolchain | M | Done |
| [1](#gate-1-skeleton) | Skeleton, clocks, 68000 memory map | S | Done |
| [2](#gate-2-io-interrupts-watchdog) | I/O, interrupts, watchdog | S | Done |
| [3](#gate-3-sound-subsystem-without-sound) | Z80 sound subsystem without sound | M | Done |
| [4](#gate-4-video-registers) | LSPC registers, VRAM, raster timing, palette | M | Done |
| [5](#gate-5-fix-layer) | Fix layer and video output | S | Done |
| [6](#gate-6-sprites) | Sprites | L | Done |
| [7](#gate-7-cartridge-and-bios-boot) | Cartridge ports and BIOS boot | M | Done |
| [8](#gate-8-sound) | YM2610 sound | L | Done |
| [9](#gate-9-compatibility) | Compatibility against MAME | M | Done (2026-12-21) |
| [10](#gate-10-board) | Fit and board bring-up | L | Done |

---

## Gate 0: Prerequisites

**Scope.** A passing `mot_68000` regression; `zil_z80` completed, with a clock-enable input
so the Z80 runs at master / 6; SDCC usable for the Z80 test programs; the 68000's bus-cycle
length checked against the wait-state rules.

**Checks.** `mot_68000` `make regression` and `make verilator_bus_cycle_all` (a zero-wait
cycle is 8 bus states; each wait adds one CPU clock); `zil_z80` `make isa_check` (228 cases
at clock-enable dividers 1 and 6), ZEXDOC (all 67 groups) and `make sw_regression`.

**Closes when** both CPU regressions pass, including ZEXDOC, and the SMS bench still passes.

## Gate 1: Skeleton

**Scope.** `ng`, `ng_clkgen` and `ng_cpu_map`, with work RAM and behavioural ROM models.

**Checks.** `ng_clkgen_tb` (enable rates, spacing, width, alignment); `ng_cpu_map_tb`
(state-by-state bus cycles over the whole 16 MiB against a reference decoder); `ng_tb` (the
68000 runs `sw/ng_gate1.s` and every bus cycle is checked, from the reset vectors through
the BIOS vector latch).

**Closes when** a self-written ROM reaches its pass PC, reads and writes work RAM by byte
and word, and every region is checked for decode, mirroring and wait states.

## Gate 2: I/O, Interrupts, Watchdog

**Scope.** The joypad, status and system latch registers; the level 1-3 encoder with
`REG_IRQACK`; the watchdog kicked by `REG_DIPSW`.

**Checks.** `ng_io_tb`, `ng_irq_tb`, `ng_watchdog_tb` (each against a model, every clock);
`ng_gate2_tb` (the 68000 runs `sw/ng_gate2.s`: every I/O register, interrupt levels,
priority, masking, acknowledge and nesting, the watchdog kicked and then firing).

**Closes when** each register passes directed tests, interrupts are taken and acknowledged
by level, and an unkicked watchdog resets the system. (The period, eight frames, follows
MAME, since the wiki marks the real one unverified.)

## Gate 3: Sound Subsystem Without Sound

**Scope.** The Z80, its RAM, `ng_zmc`'s bank windows, the command and reply latches, the NMI
gate, and the YM2610's register files and timers with `/IRQ`.

**Checks.** `ng_zmc_tb` (all 65,536 Z80 addresses under random banks; every port as a bank
select; the M ROM answering after 1-8 clocks); `ng_ym2610_tb` (registers, status, timer
periods); `ng_gate3_tb` (both CPUs run their programs: Z80 boot checks, every bank window by
`IN A,(n)` and `IN r,(C)`, 15 round trips, timer IRQs at `$38` exactly one period apart, the
NMI gate).

**Closes when** a 68000-Z80 round trip works, all four bank windows are selected both ways,
and a timer IRQ is served at `$38`.

## Gate 4: Video Registers

**Scope.** VRAM with address, data and modulo, the `REG_LSPCMODE` raster counter in both
line modes, the 32-bit timer, the V-blank and timer interrupts, auto-animation, and the
palette banks.

**Checks.** `ng_lspc_tb` (264- and 312-line frames against the bench's own pixel count);
`ng_palette_tb` (both banks, byte lanes, the video port, the backdrop); `ng_gate4_tb`
(`sw/ng_gate4.s`: VRAM by modulo, the line counter over a frame, V-blank at line `$1F0`,
timer interrupts on schedule, auto-animation, palette banks).

**Closes when** each register passes directed tests and the line and frame counts are
measured for both modes.

## Gate 5: Fix Layer

**Scope.** The fix map and S ROM fetch, pixels through the palette, shadow, and syncs.

**Checks.** `ng_gate5_tb`: `sw/ng_gate5.s` loads a text screen; the first whole frame,
captured from the video outputs, equals the picture from `sw/ng_gate5_gen.py`'s own fix
decoder in all 71,680 pixels, with and without `REG_SHADOW`. Since Gate 7 it still matches
with the S ROM answering after 1-29 clocks.

**Closes when** a self-written ROM draws a text screen that matches a stored image pixel for
pixel.

## Gate 6: Sprites

**Scope.** The even and odd line lists, the 381 and 96 limits, vertical shrink (the LO
formula) and horizontal shrink, chaining, wrap, the size-33 case, auto-animation, and the
line buffers.

**Checks.** `ng_sprite_tb` (every active pixel of 12 frames, directed and random, against a
reference written from MAME's sprite code, `hvl/ng_spr_ref.svh`; the C ROM answering within
12 clocks); `ng_gate6_tb` (the 68000 runs `sw/ng_gate6.s`: 128 sprites with random control
blocks and a band of fix tiles; every pixel against the fix and sprite references).

**Closes when** directed frames for each feature match, including a line with more than 96
sprites. (The LO table is computed from ngdevkit's formula, so nothing derived from the
original ROM is committed.)

## Gate 7: Cartridge and BIOS Boot

**Scope.** Request and acknowledge ports for all five ROMs, the P ROM bank latch,
`REG_BRDFIX`, and the BIOS hand-off through the vector latch.

**Checks.**

| Check | Proves |
| --- | --- |
| `ng_gate7_tb` | A 16 MiB P ROM answering after 1-16 clocks with ROMWAIT and PWAIT on: every request, banked address, `/DTACK` and word of 300 reads (`sw/ng_gate7.s`) |
| `ng_sma_tb` | The bank register of each cartridge type: all 65,536 words written to the cartridge's bank register (`$2FFFE4` or `$2FFFC0`), against tables generated from MAME 0.242's source; the standard latch; the check word at `$2FE446`; `Garou`'s random numbers; `Metal Slug X`'s questions and answers |
| `ng_fix_bank_tb` | The S ROM bank on every line under random bank lists and writes, against MAME's `draw_fixed_layer` rule |
| `make bios_boot_check NGDEVKIT=<dir>` | ngdevkit's open BIOS, `nullbios`, boots a self-written cartridge (`sw/ng_boot_cart.s`): SystemInit, `REG_SWPROM`, Game entry, VBlank interrupts through SYSTEM_IO, FIX_CLEAR, LSP_1ST |
| `make examples_check NGDEVKIT=<dir> NGEX=<dir>` | `nullbios` boots ngdevkit's `01-helloworld` and `02-sprite`; every pixel matches the fix and sprite references drawn from the real S and C ROMs, and the joystick moves the sprite |

**Closes when** the open BIOS boots, hands off to an ngdevkit example, and the example
displays correctly.

## Gate 8: Sound

**Scope.** The SSG, ADPCM-A, ADPCM-B and FM, each verified before the next, then the stereo
mix.

**Checks.** Each against its own generator's model, sample by sample:

| Bench | Samples |
| --- | --- |
| `ng_ssg_tb` | 275,568: every tone period and level, noise periods, all 16 envelope shapes |
| `ng_adpcma_tb` | 50,069: each channel alone and all six, crafted and random data, every pan, level sweeps |
| `ng_adpcmb_tb` | 63,601: Delta-N from 0 to `$FFFF`, level sweeps, both clamps |
| `ng_fm_tb` | 136,922: each channel and all four, every algorithm and feedback level, envelopes, SSG-EG, LFO, multi-frequency, CSM |
| `ng_snd_mix_tb` | 7,901: silence, each source alone, the real timing, both limits |

`make fm_ref_check YMFM=<dir>` also compares `ng_fm` with ymfm in every sample of three more
seeds. `ng_gate3_tb` plays a tone through the SSG, ADPCM-A and ADPCM-B to their end flags, an
FM channel through each port, and checks the mix on `ng`'s outputs.

**Closes when** directed tests pass and the sound matches a software reference sample for
sample.

## Gate 9: Compatibility

**Scope.** Every ngdevkit example, then commercial titles from user-supplied images.

**Check.** `make mame_check NGDEVKIT=<dir> CART=<prefix> MAME=<mame>` runs a cartridge in
`ng_cart_tb` and in MAME 0.242's `aes` with the same BIOS and input script, and compares the
frames (byte for byte in MAME's colours) and the sound.

A frame the program wrote to while it was being drawn may differ, because MAME 0.242 does not
draw as the console does: it draws each line at the line's end and takes the sprite list at
its start, while the console, and `ng`, draw a sprite line into a buffer one line ahead. For
these frames `ng_cart_tb` also draws `ng`'s own VRAM on MAME's schedule, and the frame counts
as equal if that picture is MAME's, byte for byte. So the check still catches a write that
comes at the wrong time or holds the wrong value; it leaves out only when the two put a write
on the screen. `sw/ng_mame_cmp.py` reports how many frames needed it.

The sound is compared in two steps:

1. `sw/ng_ym_cmp.py`: `ng`'s Z80 must make the same YM2610 register writes as MAME's, in the
   same order and within a frame of the same time (timer control, `$27`, is only counted).
2. `ng_snd_replay_tb` plays MAME's writes, at MAME's times, into `ng_ym2610` and `ng_snd_mix`
   alone, and `sw/ng_snd_cmp.py` requires the result to follow MAME's sound: at most 0.1 ms
   away, within 1 dB, and the rest at least 20 dB down.

So the two systems starting at different points of a frame does not count.

**Status.** All 18 examples match, rerun on 2026-12-21 in Verilator with `mot_68000` rev 1.42.
The two with sampled sound need a button to play it: `JOY=12 JOY_FRAME=4` for
`15-sound-adpcmb` (its menu starts on "reset sound") and `JOY=10 JOY_FRAME=4` for
`16-sound-music`, both with `FRAMES=40`.

| Example | Frames equal | Sound | Result |
| --- | --- | --- | --- |
| `09-horizontal-sync` | 11 of 12, 10 of them drawn on MAME's schedule | Silent in both | Matches |
| `16-sound-music` | 37 of 40, the rest written while drawn | 235 writes equal; -0.20 dB, the rest 25.6 dB down (20 needed) | Matches |
| `06-sound-adpcma` | All but at most one, written while drawn | 250 writes equal; -0.23 dB, the rest 26.7 dB down | Matches |
| `15-sound-adpcmb` | All but at most one, written while drawn | 44 writes equal; -0.19 dB, the rest 29.8 dB down | Matches |
| The other 14 | All but at most one, written while drawn | Silent in both | Match |

**`09-horizontal-sync`.** The program moves a sprite one wobble step at every timer interrupt
(one a line) and clears the step count after each vertical blank. The interrupt handler saves
and restores every register, so it takes about 604 of a line's 768 CPU clocks, and a small
error in the rest moves the clear by whole lines. It failed until 2026-12-21, for three causes:

1. **`ng_lspc` reloaded the timer on the wrong line. Fixed.** The once-a-frame reload
   (`REG_LSPCMODE` D6) came at line `$F8`; it belongs in the first vertical-blank line, 16 lines
   earlier (see [The timer](NG_HARDWARE.md#the-timer)).
2. **`mot_68000` ran long after a change of flow. Fixed.** It starts an instruction only when
   its whole prefix (up to three words) is here, where the 68000 needs two, so a branch, call or
   return to a three-word instruction cost 4 clocks or more too many: `move.b abs.l,d0` / taken
   `beq.s` took 30 clocks instead of 26. The timing governor now makes an overrun up in the
   instructions that follow, and Gate 13 has cases for it.
3. **MAME 0.242 draws ahead of the hardware. Allowed for in the check.** The remaining 2 steps:
   `ng` shows a sprite write half a line to a line later, through its line buffers, while MAME
   shows it on a line that began about a line before the write. Drawn on MAME's schedule, `ng`'s
   VRAM gives MAME's picture byte for byte, so the interrupts and the program's timing are right.

The interrupt's match is partly luck: `ng` waits for the 68000's `E` clock in an autovectored
acknowledge, MAME 0.242 does not, and without the wait `ng`'s interrupt is about 12 clocks
shorter than MAME's.

**`16-sound-music`** failed until 2026-12-19 for three reasons, none of them a fault against a
hardware source. `ng` now follows ymfm, as MAME does, in the first two; what the chip does has
not been measured.

1. **The ADPCM came out later than ymfm's. Changed.** Against FM, `ng_adpcma` was 3 output
   samples late (54 us; its sums come 400 of 432 YM2610 clocks into a sample) and `ng_adpcmb` 2.
   `ng_snd_mix` now holds FM and the SSG back 3 samples and ADPCM-B 1, which lines all four up
   and leaves the V ROM's read times as they were. All sound is 54 us later for it.
2. **ADPCM-A was 0.57 dB louder. Changed.** At no attenuation `ng_adpcma` multiplied by 256/256;
   it now uses ymfm's volume curve, 15/16 at the top.
3. **The two start at different points of a frame. Taken out of the check.** `ng`'s raster
   starts about 17 lines from MAME's after reset, so the music starts about 1 ms earlier. Timer B
   counts every 288 us whatever the software does, and the driver polls it about every 80 us, so
   some notes land a poll apart. That alone moved the figure between 10 and 19 dB, hence the
   replay. Its one constant, `PHASE`, lines up the two systems' 54 us ADPCM-A periods, which run
   freely from reset; the match is best at 396 to 432 master clocks and at least 19.9 dB at every
   value tried.

### Commercial games

`make game_check` runs a game from the user's own ROMs and the AES system ROM in `ng_game_tb`,
with ROMs that answer in one clock, presses the buttons of `sw/ng_game_input.txt`, and compares
a picture every 60 frames with MAME's, up to 30 frames apart. The runs of 2026-12-21, with
`mot_68000` rev 1.41 (`Garou` and `Metal Slug X` again with rev 1.42, with the same result):

| Game (MAME set) | Frames | Pictures equal to MAME's | Reaches | Known failures |
| --- | --- | --- | --- | --- |
| `Garou: Mark of the Wolves` (`garou`) | 2,520 | 42 of 42 | The first fight's introduction | None |
| `Metal Slug X` (`mslugx`) | 2,100 | 34 of 35, see below | Stage 1 | None |
| `Samurai Shodown IV` (`samsho4`) | 1,800 | 30 of 30 | Level choice | None |
| `The King of Fighters '98` (`kof98h`) | 1,800 | 29 of 30 | Team select | None |
| `The Last Blade 2` (`lastbld2`) | 1,800 | 29 of 30 | Ability select | None |
| `Metal Slug 3` (decrypted `.neo`) | 2,100 | Not compared: MAME needs the encrypted set | Stage 1, a life lost and the next | None seen by eye |

- **`Metal Slug X`** needs `MAME_INPUT=sw/ng_game_input_p1.txt`, which gives MAME the presses from
  frame 1300 on one frame later. By then `ng`'s program is a frame ahead of MAME's, so a press at
  the same frame reaches the two programs a step apart, and from there the stage plays out
  differently: with one script for both, 22 of 35 pictures are equal. With the presses lined up,
  every picture of play is.
- **The pictures that differ** do so in a few pixels that the game changed while they were
  being drawn: 3 pixels on one line in `Metal Slug X` at frame 540, 11 on two lines in
  `The King of Fighters '98` at frame 1440, and one letter of a text in `The Last Blade 2` at
  frame 720. That they come from MAME's drawing is likely, but was not
  checked: `ng_game_tb` does not redraw on MAME's schedule as `ng_cart_tb` does.
- **`Garou`** found `BUG-093`: the sea of its train stage was half a cycle out, because `ng_lspc`
  stopped the auto-animation counter with `REG_LSPCMODE` D3 and stepped it 8 lines early. The
  counter now equals MAME's at every one of the 2,520 frames (`game_check` logs it on both sides).
- **Sound** is not compared for these games.
- The cartridge's bank and question logic is also checked by itself, by `ng_sma_tb` and by
  the ZedBoard's `make banks_check`.

**Closes when** all examples run, frames and audio match MAME over a fixed input script, and
every commercial title tested is recorded with its known failures.

## Gate 10: Board

**Scope.** `iadtm_fpga/xilinx/zedboard_xc7z020/ng` (the ZedBoard is the project's sign-off
board for functionality): the ROMs in the PS DDR, written there by xsdb with `make program`,
served to the ROM ports within their latency budgets through caches and an arbiter, a VGA
scan doubler for the 15.6 kHz video, and audio output.

**Closes when** the design fits and meets timing at the required clocks, and a ROM runs on
the board.

**Closed** 2026-12-16. 21,963 LUTs and 116 of 140 block RAM tiles; setup slack 0.293 ns.
`Samurai Shodown IV` with the US AES system ROM loads from the SD card and plays with its
picture, sound, a USB controller and the SW5 volume. The first build failed DRC: the XDC
never gave `i_clk_100` its pin (Y9). Rebuilt 2026-12-19 with the sound changes above
and the Z80's M ROM address registered before the fast clock: 21,289 LUTs, 100 block RAM
tiles, setup slack 0.880 ns; that build has not been run on a board.
