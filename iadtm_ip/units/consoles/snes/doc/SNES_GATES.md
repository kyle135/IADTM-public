# Super Nintendo — Gate Definitions

The SNES CPU core, [`ricoh_5a22`](../../../cpu/ricoh_5a22/README.md), has its own Gates
0-9. This unit continues the numbering with Gates 10-14 for everything the real 5A22
chip adds around the 65C816 and for the system around it, then board bring-up. A gate
closes when its RTL and its checks are both complete. See the
[hardware description](SNES_HARDWARE.md) for the blocks.

All checks run from this unit; `make check` runs the Verilator lint and every bench.

| Gate | Scope | Status |
| --- | --- | --- |
| [10](#gate-10-5a22-integration) | 5A22 integration: clocking, math, timers, joypad | Done |
| [11](#gate-11-dma-and-hdma) | DMA and HDMA | Done |
| [12](#gate-12-system-bring-up) | System bring-up: memory map, test ROMs | Done |
| [13](#gate-13-s-dsp) | S-DSP sound | Done |
| [14](#gate-14-ppu-renderer) | PPU renderer | Done |
| [Board](#board-bring-up) | Running on hardware | ZedBoard: Hardware Verified. QMTECH EP4CGX150: not yet loaded (`HW-028`) |

---

## Gate 10: 5A22 Integration

**Scope.** The blocks that make a 5A22 more than a bare 65C816:

- The 21.477 MHz master clock divider with 6, 8 and 12-clock bus cycles by address, and
  the `$420D` FastROM bit
- Multiply and divide (`$4202-$4206`, `$4214-$4217`)
- H/V counters and the IRQ timer (`$4207-$420A`, `$4211-$4212`)
- NMI (`$4200`, `$4210`)
- Joypad manual reading and auto-read (`$4016/$4017`, `$4218-$421F`)

**Checks.**

| Command | Checks |
| --- | --- |
| `make clkdiv_check` | 21: cycle lengths by address, FastROM, internal cycles, the long dots |
| `make muldiv_check` | 6,607: products and quotients, divide by zero, early reads |
| `make timing_check` | 52: counters, NMI flag and edge, H, V and H+V IRQs, `$4212` |
| `make joypad_check` | 18: manual reads, auto-read timing and results, busy |
| `make cpu_io_check` | 10, on the real core: FastROM, 7 x 6, 100 / 7, NMI at line 225, auto-read, average cycle length |

**Closes when** each block passes directed checks against documented behaviour.

## Gate 11: DMA and HDMA

**Scope.** The eight-channel general DMA (`$420B`, `$43x0-$43xA`) and H-blank DMA
(`$420C`), with the CPU stalled through RDY while DMA owns the buses.

**Checks.**

| Command | Checks |
| --- | --- |
| `make dma_check` | 227: every transfer mode, both directions, A-bus step modes, count 0 = 65,536, HDMA direct and indirect tables, repeat and non-repeat entries, the CPU held and resumed |
| `make hdma_check` | 7: HDMA with a running CPU, including the read-at-release fix and the `$80` line count |

**Closes when** every transfer mode and direction and the HDMA table walk pass, and the
CPU provably pauses and resumes around transfers.

## Gate 12: System Bring-Up

**Scope.** The `snes` top: the memory map (WRAM and its mirrors, the B-bus, on-chip
registers, cartridge), the `$2180-$2183` WRAM port, the B-bus devices (`snes_bbus`), the
cartridge decode, and real test ROMs.

**Checks.**

| Command | Checks |
| --- | --- |
| `make snes_check` | 58: reset vector, pass PC, no cartridge writes, WRAM mirror and banks `$7E/$7F`, the `$2180` port from the CPU and DMA, APU port writes and reads, the H/V latch and `$213F`, math, NMI, joypad, two-channel DMA with the CPU held |
| `make bbus_check` | 39: APU ports and their mirrors, the H/V latch and toggles |
| `make cart_map_check` | 46: LoROM and HiROM ROM and SRAM bytes |
| `make rom_check SNES_ROM=<rom>` | A third-party ROM on `snes` + `snes_ppu` + `snes_apu`. `cputest-basic` (1,107 tests), `cputest-full` (1,610) and `spctest` (1,368) from gilyon/snes-tests pass with no failures, read from the rendered screen |

**Closes when** a smoke ROM reaches its pass PC with reset-vector, progress and
bus-side-effect checks, and the third-party CPU test ROMs pass.

## Gate 13: S-DSP

**Scope.** The eight voices (BRR decode, Gaussian interpolation, pitch and pitch
modulation, ADSR and GAIN envelopes, noise), the echo unit, and the 128 DSP registers,
at 32 kHz, inside `snes_apu`.

**Checks.**

| Command | Checks |
| --- | --- |
| `make dsp_check` | 63 directed checks |
| `make dsp_ref_check SNES_SPC=<dir>` | Every sample, the ENDX/ENVX/OUTX flags and a final RAM hash against `SPC_DSP` from snes_spc 0.9.0 (not stored here), over random stimuli; nine seeds match. It catches 52 of 55 injected faults; `dsp_check` catches one more, and the last two change nothing observable |
| `make apu_check` | 23: the S-SMP registers, timers, ports, boot ROM, and a note played by the SPC700 |

**Closes when** each block passes directed checks and the DSP flags change as the voices
play. (Matching `snes_spc` sample by sample goes beyond that.)

## Gate 14: PPU Renderer

**Scope.** Background modes 0-7, sprites, windows, colour math and brightness, the
`$213E` flags, and a video output.

**Checks.**

| Command | Checks |
| --- | --- |
| `make ppu_check` | 82: registers, the VRAM port with steps, remaps and prefetch, CGRAM, OAM, write windows, the Mode 7 multiply |
| `make ppu_sys_check` | 43, through the system |
| `make ppu_render_check` | Every dot of random scenes in each mode against `sw/ppu_model.py`, including crowded sprites and a scene that reaches the time limit. It catches 53 of 54 injected faults; the other changes nothing observable |
| `make output_check` | 14: the VGA line doubler and the audio modulator |
| `make rom_check` with `+FRAME_OUT` | Frames from 30 PeterLemon `PPU` ROMs against their reference images: 21 exact, the rest animated, interlaced or without a usable reference (the README lists each) |

**Closes when** each feature passes directed frame checks, and a third-party test ROM's
result screen reads correctly from rendered pixels.

## Board Bring-Up

| Board | Status |
| --- | --- |
| ZedBoard ([`zedboard_xc7z020/snes`](../../../../../iadtm_fpga/xilinx/zedboard_xc7z020/snes/README.md)) | Hardware Verified: the demo and third-party ROMs from block RAM; Super Mario World from an SD card through the PS DDR; pad 1; sound through the ADAU1761 |
| QMTECH EP4CGX150 ([`qmtech_ep4cgx150/snes`](../../../../../iadtm_fpga/altera/cyclone_iv/qmtech_ep4cgx150/snes/README.md)) | Builds and meets timing; not yet loaded (`HW-028`) |
