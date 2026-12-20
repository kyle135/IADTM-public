# NES — Gate Definitions

The NES is brought up as a ladder of gates. Each gate names a piece of behaviour, the
command that checks it, and what must be true for it to close. A gate closes only when
its RTL and its checks are both complete, and a later gate includes the earlier ones.

Board-level targets run from `iadtm_fpga/altera/cyclone_iv/qmtech_ep4cgx150/nes`;
`make nes_sim_all` runs every one of them with a log each. See the
[hardware description](NES_HARDWARE.md) for the blocks these gates exercise.

| Gate | Scope | Status |
| --- | --- | --- |
| [Levels A-Q](#levels-a-q-bring-up-ladder) | Bring-up ladder | Done |
| [R](#gate-r-integrated-mmc3) | Integrated MMC3 | Done |
| [S](#gate-s-ppu-hardware-quirks) | PPU hardware quirks | Done |
| [T](#gate-t-cpu-and-bus-timing) | CPU and bus timing | Done |
| [U](#gate-u-sample-accurate-apu) | Sample-accurate APU | Done |
| [V](#gate-v-cartridge-and-persistence) | Cartridge and persistence | Done |
| [W](#gate-w-system-golden-parity) | System golden parity | Done |
| [X](#gate-x-public-conformance) | Public conformance ROMs | Done (2026-12-19): 91 of 91, locally and in CI |
| [Y](#gate-y-reproducible-ci-and-coverage) | Clean-checkout CI and coverage | Done (2026-12-19) |
| [Z](#gate-z-qualification) | Qualification on a board | Done (2026-12-20): seven games on the ZedBoard, by eye and ear; no recorded captures |

---

## Levels A-Q: Bring-Up Ladder

The first ladder took the core from a ROM that boots to a cartridge-aware system. Each
level target runs the previous level and adds its own check. Some levels are aliases
of their neighbours, kept so the ladder reads in order.

| Level | Target | Adds | What it proves |
| --- | --- | --- | --- |
| A | `nes_level_a` | `nes_sim_smoke`, `nes_sim_video`, `nes_bounce_video` | A ROM resets to its vector, fetches forward, makes its expected writes, and drives VGA (smoke ROM, colour tiles, bouncing ball) |
| A+ | `nes_level_a_plus` | `nes_ppu_regs_check` | `$2000-$2007`: control and mask writes, the scroll and address write toggle, the vblank clear on `$2002`, buffered `$2007` reads, palette reads, NMI enable |
| B | `nes_level_b` | (alias of A+) | |
| C | `nes_level_c` | `nes_joypad_check` | The joypad strobe, latch and shift; bit order; 1s after eight reads |
| C+ | `nes_level_c_plus` | `nes_oam_check` | `$2003/$2004`: OAM address and data writes, auto-increment, reads |
| D | `nes_level_d` | (alias of C+) | |
| D+, E | `nes_level_d_plus`, `nes_level_e` | `nes_sprite_check` | OAM writes place a visible sprite in the renderer's output |
| F | `nes_level_f` | `nes_color_video`, `nes_bounce_video` | The real background pipeline: CHR-backed nametable, attribute and pattern fetch |
| G | `nes_level_g` | `nes_sprite_check` | Sprite evaluation and drawing, sprite 0 hit and overflow, against the real background |
| H | `nes_level_h` | `nes_audio_check` | The APU's CPU-visible registers and its output path |
| I | `nes_level_i` | `nes_color_video` | CHR-backed cartridge data and mirroring-aware nametables |
| J | `nes_level_j` | `nes_ppu_timing_check` | Loopy scrolling: the `t`/`v` copies, coarse and fine Y increments, fine X across tiles |
| K | `nes_level_k` | `nes_sprite_check` | 8x8 and 8x16 sprites from CHR, flips, OAM and background priority, sprite 0 hit, overflow |
| L | `nes_level_l` | `nes_audio_check` | Frame-sequenced envelopes, sweeps, length and linear counters, noise modes, DMC output |
| M | `nes_level_m` | `nes_oam_dma_check`, `nes_dmc_dma_check` | OAM DMA (256 bytes, wrap, CPU stall), DMC fetches and bus stealing, DMA arbitration, open bus |
| N | `nes_level_n` | `nes_interrupt_check` | PPU NMI and APU IRQ routed separately; frame and DMC IRQ set and clear; vblank NMI edge |
| O | `nes_level_o` | `nes_compat_check` | Four repository ROMs (`hello_nes`, `color_tiles`, `bounce_ball`, the public-domain smoke ROM) each reset, fetch at least six unique addresses within 1.2 million board clocks, and produce a vsync; extra NROMs can be added with `NES_EXTRA_COMPAT_ROMS` |
| P | `nes_level_p` | `nes_trace_parity_check` | The first 64 instruction fetches of `smoke_progress.s` match a golden trace derived from the assembler listing (not from the RTL), and a long run keeps fetching, writing and drawing |
| P+ | `nes_level_p_plus` | Level E plus `nes_bounce` | Compatibility-focused regression |
| Q | `nes_level_q` | `nes_cart_check`, `nes_mapper1_check`, `nes_mapper2_check` | PRG RAM, mapper 0 PRG mirroring, MMC1 serial writes and PRG modes, UxROM bank switching |

## Gate R: Integrated MMC3

**Scope.** The MMC3 working through the whole `nes` top, not just in its unit bench:
both PRG modes, all eight CHR windows in both CHR modes, mirroring, the A12-filtered
scanline IRQ, the CPU taking the IRQ vector, and the `$E000` acknowledge.

**Check.** `make nes_mapper4_integrated_check` (board) generates a deterministic MMC3 ROM
(`sw/nes_examples/mmc3_gate_r.s`) and runs it through `nes`. `make nes_mapper4_check`
(unit) runs the mapper and renderer benches: every R0-R7 register, every PRG window in
both modes, CHR banks above 127, the IRQ latch, reload, enable, disable and pending
behaviour, and the A12 low-time filter.

**Closes when** every path from the mapper's registers to the CPU and the renderer is
proven in the integrated run.

## Gate S: PPU Hardware Quirks

**Scope.** The 2C02 behaviour games and test ROMs depend on, on the PPU's own dots:

- Secondary OAM clear and evaluation, including the hardware's overflow bug (the
  diagonal OAM scan after eight sprites)
- OAM reads during rendering, and OAM decay
- Sprite 0 hit edges: not at x = 255, not in a clipped left column, not off screen
- Left-column clipping for background and sprites
- Palette mirrors (`$3F10/$14/$18/$1C`)
- Greyscale (`AND $30`) and the three emphasis bits
- PPU open bus

**Check.** `make nes_gate_s_check` runs four benches: the register block, the native-dot
sprite evaluator, the reference renderer's pixel boundaries and palette, and a whole
frame through the reference path.

**Closes when** each behaviour has a directed check that passes.

## Gate T: CPU and Bus Timing

**Scope.** The 6502's cycle-by-cycle bus behaviour as the 2A03 has it:

- Every official opcode's cycle count, including page-crossing and branch penalties
- The dummy reads of indexed addressing across a page, and of branches
- Read-modify-write instructions writing the original value, then the result
- Interrupt acceptance at instruction boundaries, and vectoring
- OAM DMA taking 513 or 514 cycles, and DMC DMA's 3 or 4, aligned to get and put cycles
- BCD disabled (the 2A03's ADC and SBC are binary)

**Check.** `make nes_gate_t_check` runs the `mos_6502` unit, integration, 2A03 decimal,
bus-cycle and regression suites, then `nes_oam_dma_check` and `nes_dmc_dma_check`.

**Closes when** every official opcode's bus sequence matches the NMOS part and the DMA
alignment checks pass.

## Gate U: Sample-Accurate APU

**Scope.** The APU, per CPU cycle:

- The 4-step and 5-step frame sequences, their exact clock edges, and the delayed
  effect of `$4017` writes
- Each channel's timer, envelope, sweep (with the pulse mute rules), length and linear
  counters at the hardware's cadence
- DMC buffering, the overlap of fetching the next byte while playing the current one,
  looping and IRQ
- The non-linear pulse and triangle/noise/DMC mixer
- A cartridge expansion-audio input

**Check.** `make nes_gate_u_check` runs `nes_gate_u_window_check` (the APU bench's
per-cycle state plus a fixed 256-cycle window of output samples compared one by one),
`nes_audio_check`, `nes_dmc_dma_check` and `nes_interrupt_check`.

**Closes when** the per-cycle state and the sample window match the reference.

## Gate V: Cartridge and Persistence

**Scope.** Everything about the cartridge apart from the mapper's banking:

- The converter's mapper policy: supported mappers are accepted, others rejected
- Bus conflicts on discrete-logic boards (UxROM, CNROM, AxROM)
- AxROM's bank size and one-screen select
- Four-screen VRAM in both renderers
- Trainer loading at `$7000-$71FF`
- Battery-backed PRG RAM: initialisation, raw save conversion, and surviving a restart
  of the simulator

**Check.** `make nes_gate_v_check` runs `test_nes_gate_v.py` (converter policy), then
`nes_four_screen_check`, `nes_cart_persistence_check`, `nes_cart_check` and the
mapper 1, 2, 3, 7, 9 and 4 checks.

**Closes when** each case has a check that passes.

## Gate W: System Golden Parity

**Scope.** The whole system against recorded golden runs, so that any change in
behaviour is caught and pinned to the cycle where it starts.

**Check.** `make nes_gate_w_check` runs four comparisons and names each failing
subsystem:

| Comparison | Subsystem | Golden |
| --- | --- | --- |
| `nes_gate_w_state_check` | CPU, PPU, IRQ | Smoke ROM: PC and opcode trace, PPU dot and scanline, NMI and IRQ edges, whole-frame CRC32 |
| `nes_mapper4_integrated_check` | Mapper | The Gate R MMC3 ROM's event trace |
| `nes_gate_u_window_check` | Audio | The 256-cycle pulse window, sample by sample |
| `nes_gate_w_system_check` | Everything at once | `gate_w_system.s`: NMI, PPU writes, OAM DMA, the joypad, three APU channels and MMC3 scanline IRQs with mid-frame CHR switching; event trace, frame CRC32 and NMI/IRQ edge counts |

The event trace in `nes_fpga_rom_tb` logs, stamped with the CPU cycle, every CPU write
from `$2000` up, every PPU or APU/joypad read whose value changed, every change of mapper
state and every NMI or IRQ line change. `+debug_bus_from` / `+debug_bus_to` print each bus
cycle around a divergence.

**Closes when** the goldens are reproducible, all four run from one command, and a
mismatch names the first divergent cycle and its subsystem.

**After a reviewed behaviour change**, re-record the goldens with `make nes_gate_w_record`.

On 2026-12-19 two goldens changed. The smoke ROM's frame is all backdrop, which is now its
`$3F00` colour and not black. In `gate_w_system.s` the first MMC3 IRQ comes one scanline (114
CPU cycles) later: the ROM turns rendering on in the middle of a frame, so v ends that
frame with bit 12 set, A12 stays high through vertical blanking, and the pre-render
line's first fetch is no longer a rise for the counter.

## Gate X: Public Conformance

**Scope.** The public test ROMs that the NES community uses to check hardware behaviour:
blargg's CPU, PPU, APU and MMC3 suites, `instr_test`, `cpu_dummy_reads`,
`cpu_interrupts_v2`, `ppu_vbl_nmi`, `sprite_hit`, `sprite_overflow`, `oam_read`,
`oam_stress`, `nestest` (checked against its log, state by state and cycle by cycle) and
others: 91 ROMs in all (`dmc_dma_during_read4` and `read_joy3` since 2026-12-15, judged by
`screen_end`: blargg's 2011 shell never stops in a final loop).

**Check.**

- `sw/nes_tools/fetch_test_roms.py` downloads the ROMs listed in `gate_x_roms.tsv` from
  a pinned commit of the nes-test-roms mirror, each checked by SHA-256. They are not
  committed.
- `sw/nes_tools/run_gate_x.py` runs each ROM through `make nes_public_rom_check` in its
  own build directory and judges it by the ROM's own protocol: the `$6000` status byte
  and text, zero-page `$F8`, the text on screen, or `nestest.log`. With `--sim questa`
  it runs the same suite on Questa (`nes_public_rom_questa`).
- `gate_x_known_failures.tsv` names the issue behind each expected failure. The run
  fails on any change against it, in either direction.

**Closes when** the supported suite passes with recorded ROM provenance, expected
results and simulator configuration, and no failures waived by hand.

`oam_stress` passes since 2026-12-15: it runs for about 1,800 frames, and its budget is now
3600 frames (it was 300, so it always timed out).

The run builds the ZedBoard's renderer configuration (`NES_PUBLIC_DEFINES`, by default
`NES_FRAME_BUFFER NES_SYNC_CHR`): its raster is locked to the 2C02, sprite 0 hit is
reported on its dot and overflow comes from `nes_2c02_sprite_eval`, which since
2026-12-15 passes every `sprite_hit_tests` and `sprite_overflow_tests` ROM.

**All 91 pass** (Verilator 5.052, 2026-12-18, and again 2026-12-19 after the v register and renderer changes; `gate_x_known_failures.tsv` is empty). The
last four:

- `dmc_dma_during_read4/dma_2007_write` and `read_write_2007` read their results back
  from CHR RAM at `$0000`. In the run's `NES_SYNC_CHR` build the CPU got CHR port B only
  outside the NES window, which with `NES_FRAME_BUFFER` covers every visible scanline
  whatever `$2001` says, so a `$2007` read there returned the renderer's prefetch byte.
  It looked like corrupted writes. Port B is now the CPU's whenever the background is off.
- `ppu_read_buffer`: its CHR ROM read as zeros. The planes load with `$readmemh` from
  `nes_chr_lo.hex`/`nes_chr_hi.hex`, which only the ZedBoard flow wrote; with
  `--absolute-paths` `nes_ines_to_cart.py` now writes them and names them by path. That
  fixed its CHR reads and its sprite 0 hit cases (no opaque pixel had been drawn), and the
  BRK after its code run through the PPU registers. Then: CNROM switches all 8 KB (the
  bank had been taken as 4 KB, without PPU A12), `$3000`-`$3EFF` mirrors the nametables,
  and `$2000` and the second `$2005` write load t, which a lone second `$2006` write copies
  to v.
- `dmc_dma_during_read4/dma_4016_read` never left its DMC sync loop: our DMA always took 3
  or 4 cycles by the free-running CPU parity, so the loop's period matched the DMC's
  exactly. `nes_dmc_dma` now follows the 2A03: a load tries to halt on a get cycle
  (3 cycles), a reload on a put (4), the halt takes only on a read, and the halted read
  repeats in the no-op cycles (the controller sees one clock per run of `$4016` reads,
  so a DMC fetch deletes a bit, as on hardware).

On 2026-12-09 six PPU ROMs started passing (power-up palette, `sprite_ram`,
`vram_access`, `ppu_open_bus`, `test_cpu_exec_space_ppuio`, `cpu_dummy_writes_ppumem`): the
power-up palette values, OAM DMA visible to `$2004` reads, the palette read's nametable
underlay, the PPU decay register, attribute bytes reading with bits 2-4 clear, `$2006`'s
first write held in t, one write toggle for `$2005` and `$2006`, and OAM DMA reads of
`$2000`-`$3FFF` with their side effects. `nes_ines_to_cart.py` takes a 16 KB PRG on a
banking mapper, so `ppu_read_buffer` runs. `instr_misc/03-dummy_reads` passes since
2026-12-08 (`BUG-064`, the 6502's read-modify-write data).

## Gate Y: Reproducible CI and Coverage

**Scope.** Every check runs from a clean checkout, and every hardware-visible behaviour
is accounted for.

**Check.**

- [`.github/workflows/nes_ci_gate.yml`](../../../../../.github/workflows/nes_ci_gate.yml)
  runs the unit benches and `make nes_sim_all` on `ubuntu-latest` with Verilator 5.052
  built from its tag, fails if a tracked file changed, and uploads the logs. Its
  `nes-gate-x` job fetches the Gate X ROMs and runs `run_gate_x.py` in four shards.
- [`NES_QUIRK_COVERAGE.md`](NES_QUIRK_COVERAGE.md) maps each hardware-visible behaviour
  to its RTL owner, directed check, public ROM and Gate W golden, with a status:
  Covered, Partial, Golden only, Blocked, Not covered or Unsupported.

**Closes when** a clean checkout runs every prior gate with no machine-specific steps,
the `nes-gate-x` job passes, and every row of the coverage matrix is Covered, Blocked
or Unsupported.

**Status (2026-12-19).** Directed checks now cover the rows that only public ROMs (or
nothing) covered: instruction cycle counts, the pushed B flag and interrupt polling
(`mos_6502` `timing_test`), three PPU dots per CPU cycle (a monitor in every
`nes_fpga_rom_tb` run), `$2002` suppression and t (`nes_ppu_regs_check`), DMC DMA's halt
rules and repeated reads (`nes_dmc_dma_check`), 8x16 sprites (`nes_sprite_check`),
`$4016`/`$4017` open bus (`nes_joypad_check`), MMC1's consecutive-write ignore
(`nes_mapper1_check`, with the RTL) and the A12 schedule the MMC3 counts
(`nes_2c02_timing_tb`). Since 2026-12-19 no row is Partial: `nes_ppu_regs` holds the
2C02's v, which the dots step and copy from t, and `$2007` accesses while rendering step
as the 2C02 does. The rendering-time OAMDATA row is Blocked.

**Closed 2026-12-19**, with Gate X, by [run 50532691645](https://github.com/kyle135/IADTM-public/actions/runs/50532691645)
of the workflow on `d8cd5a69`: the unit benches, all 26 `nes_sim_all` targets with no tracked
file changed, and the four Gate X shards (21 + 22 + 24 + 24 = 91 ROMs, no known failures). The
workflow is started by hand, so run it again after a change to the NES or the 6502.

## Gate Z: Qualification

**Scope.** The NES on real hardware.

**Check.** Synthesis, fit and timing reports for each supported board, and captures of
the hardware's video, audio and controller behaviour.

**Closes when** Gates W-Y are closed, supported ROMs run reproducibly in simulation and
on hardware, timing closes on each supported board, and every remaining deviation is
written down as a compatibility limit. The NES runs on the ZedBoard (2026-12-09), the
consoles' sign-off board; a QMTECH EP4CGX150 wrapper is not required.

**Status (2026-12-20): closed.** Gates W-Y are closed, and pass again in `nes_ci_gate` with the
2026-12-20 renderer fix (CHANGELOG 5.98). The image built from it meets timing (setup slack
0.256 ns, hold 0.059 ns). The user ran it on the ZedBoard, loaded over JTAG with each game built in,
and reported `Punch-Out!!` (MMC2), `Mega Man 2`, `Metroid` and `The Legend of Zelda` (MMC1), `Contra` (UxROM) and `Super Mario Bros. 3` (MMC3) working, with picture, sound and a USB controller;
`Castlevania III` (MMC5) was loaded last, after its 2026-12-09 run. The user called the NES
complete on that evidence. This check was by eye and ear: no video, audio or controller captures
were recorded, and how far into each game the user played is not recorded either. Games from the
SD card were not run on this image (the board ran `Super Mario Bros. 3` from a card on
2026-12-16). The deviations are listed in [NES_HARDWARE.md](NES_HARDWARE.md) (Known Limits) and
as the Blocked and Unsupported rows of the coverage matrix.

