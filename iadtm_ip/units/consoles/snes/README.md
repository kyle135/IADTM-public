# Super Nintendo Entertainment System

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../ISSUES.md) (`HW-028`).

SNES-specific hardware that surrounds the Ricoh 5A22 CPU core
([`cpu/ricoh_5a22`](../../cpu/ricoh_5a22/README.md), Gates 0-9). The core unit holds
only CPU-specific work; everything the real 5A22 chip adds beyond the 65C816, and
the system around it, is tracked here as Gates 10-14.

**Target device:** Intel Cyclone IV GX `EP4CGX150DF31I7` (Quartus 18.0).

## Current State

**Hardware Verified** on the ZedBoard (2026-12-04, [board README](../../../../iadtm_fpga/xilinx/zedboard_xc7z020/snes/README.md)): picture and pad 1 with the built-in demo and the PeterLemon `RotZoom`, `Rings`, `Mode7HDMA` and (loaded from an SD card) `Perspective` ROMs.

**`CART_LAT`** (parameter of `snes`, default 0): the clocks a cartridge takes to answer a new address. The CPU's read data is registered, so after a DMA burst the CPU is held for `CART_LAT` + 1 clocks before RDY can rise; with too small a value a CPU read ending as DMA lets go gets the last DMA byte. The default keeps the benches' combinational cartridge and their clock counts; `snes_board` uses 3 (block RAM answers in 1, its SDRAM in up to 3). On the ZedBoard, `Mode7HDMA` crashed with 0 and runs with 3; `snes_rom_tb` takes the core's value as `-GDUT_CART_LAT=` and the cartridge's as `+CART_LAT=`, and with both at 1, or with the core at 3 and the cartridge at 1 or 3, its picture matches the reference exactly, against 44% of pixels wrong with the core at 0 and the cartridge at 1.

Gates 10-14 are complete (`snes` top level, `$2180-$2183` WRAM port, smoke-ROM checks, `snes_ppu` with its renderer, `snes_apu`, third-party test ROMs).  The 5A22 core runs against `snes_cpu_io` (clocking, math, timers, joypad), and `snes_dma` adds general DMA and HDMA that stall the CPU while they own the buses.

| Module | Registers | Bench |
| --- | --- | --- |
| `snes_muldiv` | `$4202-$4206`, `$4214-$4217` | `make muldiv_check` (6,607 checks) |
| `snes_timing` | `$4200`, `$4207-$420A`, `$4210-$4212` | `make timing_check` (52 checks) |
| `snes_joypad` | `$4016/$4017`, `$4218-$421F` | `make joypad_check` (18 checks) |
| `snes_clkdiv` | `$420D` (via `snes_cpu_io`) | `make clkdiv_check` (21 checks) |
| `snes_dma` | `$420B`, `$420C`, `$4300-$437F` | `make dma_check` (227 checks) |
| `snes_bbus` | APU ports `$2140-$217F` (mirrored every 4), PPU H/V latch `$2137`, `$213C/$213D/$213F` | `make bbus_check` (39 checks) |
| `snes_ppu`, `snes_ppu_render` | PPU registers and memories `$2100-$2136`, `$2138-$213B`, `$213E`, and the picture | `make ppu_check` (82 checks); `make ppu_sys_check` (43 checks, system); `make ppu_render_check` (every dot against `sw/ppu_model.py`) |
| `snes_dsp` | S-DSP: eight voices, echo, DSP registers `$00-$7F` | `make dsp_check` (63 checks); `make dsp_ref_check` (sample by sample against `snes_spc`) |
| `snes_apu` | [`sony_spc700`](../../cpu/sony_spc700/README.md) + `snes_dsp` + 64 KB RAM + S-SMP registers + boot ROM | `make apu_check` (23 checks, including a note played by the SPC700) |
| HDMA with a running CPU | system | `make hdma_check` (7 checks) |
| `snes_vga_out`, `snes_audio_sdm` | line doubler to VGA at 31.49 kHz; 1-bit audio | `make output_check` (14 checks) |
| `snes_joy_pins` | controller pins: synchronised active-low data, pin clocks stretched from the core's strobes | The board's `make check` |
| `snes_cart_map` | cartridge decode, LoROM and HiROM: ROM byte (up to 4 MB) and SRAM byte (up to 128 KB) from the A-bus address, combinational | `make cart_map_check` (46 checks, answers written out from the two layouts) |
| `snes_cpu_io` | register decode, `$420D` MEMSEL | `make cpu_io_check` (10 checks, system) |
| `snes` (top) | core + `snes_cpu_io` + `snes_dma` + 128 KB WRAM + cart/B-bus ports (Gate 12) | `make snes_check` (58 checks: reset vector, pass PC, no cart writes, WRAM mirror/`$7E`/`$7F`, `$2180` port from CPU and DMA, APU port writes/reads, OPHCT/OPVCT latch and `$213F`, math, NMI, joypad, two-channel DMA with the CPU held) |

- `snes_muldiv`: 8-cycle shift-add multiply and 16-cycle restoring divide; divide by
  zero gives quotient `$FFFF` and remainder equal to the dividend. Results publish at
  completion, so an early read returns the previous value (real hardware shows
  partial results).
- `snes_timing`: H/V dot/line counters (340 dots, 262 or 312 lines, overscan V-blank at
  line 240), NMI flag and `/NMI`, H/V/H+V IRQ timer, `$4212` status. IRQ/NMI latencies
  are approximations and the long dots 323/327 are not modelled.
- `snes_joypad`: `$4016/$4017` manual access and auto-read (`$4200` bit 0, start at dot 33
  of the first V-blank line, 17 steps of 60 dots, `$4212` busy, results in
  `$4218-$421F`).
- `snes_clkdiv`: 21.477 MHz master clock; per-address bus cycles of 6/8/12 master clocks
  (fast `$2000-$3FFF`/`$4200-$5FFF`, slow RAM/ROM, extra-slow `$4000-$41FF`, ROM fast in
  banks `$80-$FF` when `$420D` bit 0 is set), internal cycles at 6, and dots of 4 master
  clocks with the two 6-clock long dots (1364 clocks per line). Drives the CPU RDY.
  DRAM refresh is not modelled.
- `snes_cpu_io`: instantiates the four blocks above, decodes banks `$00-$3F/$80-$BF`
  registers, strobes reads/writes once per bus cycle, and drives `/NMI` and `/IRQ`.
  `$420B/$420C` belong to `snes_dma`. `cpu_io_check` runs a ROM on the
  real core: fast-ROM select, 7x6 multiply, 100/7 divide, NMI at line 225, joypad
  auto-read into `$4218-$421F`, plus the NMI timing and average CPU cycle length.
- `snes_bbus`: APU ports `$2140-$217F` keep separate to-APU latches (`o_apu_to[31:0]`) and from-APU reads (`i_apu_from[31:0]`); a `$2137` read latches H/V, `$213C/$213D` read low/high byte via a toggle, `$213F` returns the latch flag and PPU version 3 and clears the toggles. The `snes` top exposes `i_apu_from`, `o_apu_to` and `o_apu_wr`.
- `snes_ppu`: registers and memories, attached outside `snes` to the external B-bus and its strobes. Every byte written to `$2100-$2133` is kept and exported on `o_regs`; forced blank is set out of reset (from memory, the reference does not state it). VRAM (32 K words): VMAIN step on low or high byte, steps of 1/32/128/128, three address remaps, and the prefetch latch, so the first two reads after setting VMADD return the same word. CGRAM (256 x 15 bits) and OAM (256 words plus a 32-byte high table): write and read sequencing, OAM address reload on entering V-blank. Mode 7 multiply `$2134-$2136`. VRAM and OAM writes land in V-blank or forced blank, CGRAM writes also from H-blank until the picture starts (H = 22); a blocked write still moves the address. `$213E` has the sprite flags. Not modelled: writes to the wrong CGRAM address in active display, OAM read blocking, garbage in the VRAM latch outside the windows (it holds its value), and PPU2 open bus (`$213B` high byte bit 7 reads 0).
- `snes_ppu_render`: modes 0-7 with EXTBG, 8x8 and 16x16 tiles, offset-per-tile, mosaic, 512-wide output (modes 5 and 6, and pseudo-hires), sprites with all sizes, the 32-sprite and 34-tile limits and priority rotation, windows, direct color, color math and brightness. Output is `o_pix_valid`, `o_x`, `o_y`, `o_main` and `o_sub` (the earlier half-pixel in 512-wide modes), with no sync or DAC; `snes_vga_out` makes VGA from it. Each line is drawn on the line it belongs to, from H = 8, and shown one line later. Registers are latched at H = 8 for the whole line and CGRAM writes wait out the column pass, so an H-blank write applies to the next whole line. Interlace: SETINI bit 0 gives modes 5 and 6 double vertical resolution, each field drawing every second background row, and bit 1 makes sprites half as tall on the same basis; `snes_timing` toggles the field each frame, adds a line to the frames of field 0, and `$213F` bit 7 reads the field. The core's first half-pixel of each line in 512-wide output is black, as in ares; some reference images show a color there, and nothing here settles which a real console does. Not modelled: writes in the middle of a line (they wait for the next one), and the chip's exact fetch order. If sprites are still drawing at H = 274 the rest are dropped so the line completes, and `o_overrun` sticks. Brightness 0 is black, following the SNESdev page; ares gives 1/16. Mode 4 offset-per-tile takes its vertical offset from the entry itself, following the SNESdev page; ares appears to read 0 there. The behaviour follows the SNESdev pages and the source of [ares](https://github.com/ares-emulator/ares).
- `snes_apu`: runs `sony_spc700` from a 1.024 MHz phase accumulator on the master clock, attached outside `snes` to `i_apu_from`, `o_apu_to` and `o_apu_wr`. `$F1` control (timer enables, port clears, boot ROM map), `$F4-$F7` ports with separate directions, three timers (`$FA-$FF`, 8 kHz and 64 kHz, 4-bit counters cleared by a read), and `$F2/$F3` access to `snes_dsp`, which has the RAM port for up to 17 master clocks at the start of each CPU cycle (20 or 21 clocks long), leaving the CPU's reads and writes undisturbed. `o_left`, `o_right` and `o_valid` carry the samples; there is no DAC or I2S output. Not modelled: `$F0` test register effects, and the exact 24.576 MHz APU oscillator. Register behaviour is from memory of the documentation, except what `spctest` exercises. The boot ROM is original code, not Nintendo's IPL ROM, and follows the same upload protocol; it does not match it byte for byte, so software that reads the boot ROM or depends on its exact register values could differ. Its 64 bytes:

  ```text
  $FFC0  CD EF     mov x,#$EF       ; stack
  $FFC2  BD        mov sp,x
  $FFC3  E8 00     mov a,#0         ; clear $00-$EF, leaves X = $F0
  $FFC5  5D        mov x,a
  $FFC6  AF        mov (x)+,a
  $FFC7  C8 F0     cmp x,#$F0
  $FFC9  D0 FB     bne $FFC6
  $FFCB  8F AA F4  mov $F4,#$AA     ; ready signature
  $FFCE  8F BB F5  mov $F5,#$BB
  $FFD1  78 CC F4  cmp $F4,#$CC     ; wait for the first kick
  $FFD4  D0 FB     bne $FFD1
  $FFD6  BA F6     movw ya,$F6      ; block: address from ports 2/3
  $FFD8  DA 00     movw $00,ya
  $FFDA  E4 F4     mov a,$F4
  $FFDC  EB F5     mov y,$F5        ; port 1: zero runs, nonzero loads
  $FFDE  C4 F4     mov $F4,a        ; echo the kick
  $FFE0  F0 19     beq $FFFB
  $FFE2  EB F4     mov y,$F4        ; wait for byte index 0
  $FFE4  D0 FC     bne $FFE2
  $FFE6  7E F4     cmp y,$F4        ; data loop
  $FFE8  D0 0D     bne $FFF7
  $FFEA  E4 F5     mov a,$F5
  $FFEC  CB F4     mov $F4,y        ; echo the index
  $FFEE  D7 00     mov [$00]+y,a
  $FFF0  FC        inc y
  $FFF1  D0 F3     bne $FFE6
  $FFF3  AB 01     inc $01
  $FFF5  2F EF     bra $FFE6
  $FFF7  10 ED     bpl $FFE6        ; Y - port 0 >= 0: keep waiting
  $FFF9  2F DB     bra $FFD6        ; otherwise a new block
  $FFFB  1F 10 FF  jmp [$FF10+x]    ; X = $F0, so the pointer at $0000
  $FFFE  C0 FF     reset vector
  ```
- `snes_dsp`: the chip's 32 phases in its order, one per CPU cycle, so a sample comes every 32 cycles (32 kHz). Each phase is a short micro-sequence with one multiplier; the longest measured is 16 clocks. Voices: BRR decode (all shifts and filters), Gaussian interpolation, pitch modulation, ADSR and GAIN envelopes, noise. Echo: buffer in RAM, 8-tap FIR, feedback. ENVX, OUTX and ENDX update at the chip's steps. The phase order and arithmetic follow the source of [snes_spc](https://github.com/blarggs-audio-libraries/snes_spc) 0.9.0 and [ares](https://github.com/ares-emulator/ares), and the 512-entry Gaussian table is the hardware's table as published in snes_spc. Registers, BRR buffers and echo history have no reset, so software must set them; FLG resets to `$E0`. Addresses past `$FFFF` wrap as in ares. Not modelled: the analog output path and the short pulse when muting. No hardware comparison was made.
- `snes_vga_out` and `snes_audio_sdm`: the board's outputs. Each SNES line of 1,364 clocks gives two VGA lines of 682 clocks on the master clock, with no frame buffer: 31.49 kHz, 60.10 Hz, 512 wide. The audio is a second-order delta-sigma bit stream for an RC filter, at 3/4 of full scale so the loop stays stable. The first board using them is [`qmtech_ep4cgx150/snes`](../../../../iadtm_fpga/altera/cyclone_iv/qmtech_ep4cgx150/snes/README.md); the [ZedBoard image](../../../../iadtm_fpga/xilinx/zedboard_xc7z020/snes/README.md) uses the same `snes_board` and is the first to run on hardware.
- `snes_dma`: eight channels (`$43x0-$43xA`, `$43xB/$43xF` share one byte, power-on `$FF`).
  General DMA (`$420B`, lowest channel first): transfer modes 0-7 (B-bus offsets
  `{0}`, `{0,1}`, `{0,0}`, `{0,0,1,1}`, `{0,1,2,3}`, `{0,1,0,1}`, modes 6/7 repeat 2/3),
  A->B or B->A, A-bus increment/decrement/fixed, count 0 = 65,536 bytes. HDMA (`$420C`):
  initialised at line 0, runs at the start of H-blank on every visible line, direct and
  indirect tables, repeat and non-repeat entries, `$00` ends the channel. One byte is an
  8-master-clock slot (read, latch, write); HDMA takes the bus between GP DMA bytes.
  While `o_busy` is high `snes` switches its A-bus/B-bus to the DMA address and holds the
  CPU: `snes_cpu_io` freezes the `snes_clkdiv` cycle counter and drives RDY low, so the
  CPU address stays put and the interrupted cycle restarts cleanly afterwards. Not
  modelled: the 8-clock start-up and per-channel overhead, DMA/refresh alignment,
  and A-bus accesses to the B-bus range or `$43xx`.
- `snes` (Gate 12): memory map of `snes.sv` (WRAM mirror and banks `$7E/$7F`,
  B-bus `$21xx`, on-chip I/O and DMA registers, cartridge elsewhere) plus the WRAM port
  `$2180-$2183` (17-bit address `$2181-$2183`, auto-increment on data access, usable by the
  CPU and as a DMA B-bus target/source, kept off the external B-bus). PPU (`$2100-$213F`) and
  APU (`$2140-$217F`) devices attach to the external B-bus ports; `o_bbus_rd_stb` and
  `o_bbus_wr_stb` pulse once per external access for devices with access side effects, and
  `o_apu_wr` pulses per port after a CPU write. `snes_ppu` and `snes_apu` attach there. `snes_check` runs a smoke ROM from a modelled cartridge and checks the
  reset-vector fetch, that the final loop PC is reached, and that nothing writes the cartridge.
- Except where `snes_ppu` says otherwise, register behavior and timings come from memory of
  the SNES documentation, not a checked reference.

`make check` runs the Verilator `-Wall` lint and all the benches. This unit's Makefile turns ccache off: with it on, `make rom_check` crashed at start-up, in the simulator's generated constructor, from an object built against an older class layout.

`make ppu_render_check` compares every dot of random scenes in each mode with `sw/ppu_model.py`, including crowded sprites (up to 1,291 of a line's 1,332 clocks) and a stress scene that reaches the deadline. The model is written from the same reading of the hardware as the RTL, so it finds design faults, not misunderstandings: of 54 injected faults it catches 53, and the other changes nothing observable. Third-party ROMs cover the rest.

With `+FRAME_OUT=<file> +FRAME_AT=<n>` (and optionally `+FRAME_EVERY=<k>`), `snes_rom_tb` dumps the picture and `sw/ppu_frame.py` writes a PNG and compares it with a reference image, allowing one 5-bit step per channel. Results against the images shipped with the 30 non-interlace [PeterLemon/SNES](https://github.com/PeterLemon/SNES) `PPU` ROMs that were run:

| Result | ROMs |
| --- | --- |
| 21 exact (0 of 57,344 pixels differ) | BGMAP 2BPP on each of BG1-4, 4BPP and 8BPP tile flip; `GreenSpace`, `Rings`; `HiColor` 3840, 575Myst, 1241DLair; `HiColor64PerTileRow`, its pseudo-hires version and `HiColor128PerTileRow`; `Mode7HDMA`, `Perspective`; three `RedSpace` ROMs; `WindowHDMA`; `MosaicMode3` with R held by `+JOY1` until the mosaic reaches the screenshot's size |
| 4 animated, so not comparable: `RotZoom`, `WaveHDMA` and `WindowMultiHDMA` looked right by eye; `StarWars` was only measured | `RotZoom`, `StarWars`, `WaveHDMA`, `WindowMultiHDMA` |
| 1 interlaced, so in the table below | `MosaicMode5` |
| 4 with no reference image: rendered, and the 64x64 one looked right by eye | BGMAP 8BPP 32x32, 32x64, 64x32, 64x64 |

The interlace ROMs were compared with both fields woven (`+WEAVE`), 448 lines of 512:

| Result | ROM |
| --- | --- |
| Exact (0 of 229,376 pixels differ) | `InterlaceMystHDMA` |
| Differs only in the first half-pixel of each line, the column noted above | `InterlaceRPG`, `InterlaceSimpsonsHDMA` |
| Animated; every third column of a sampled frame matches at a row offset that fits its 16-row repeat | `InterlaceScroll` |
| Not comparable: its reference is identical to the source artwork in the ROM's `GFX` folder, not a capture. Looks right by eye | `InterlaceMoogle` |
| Not comparable: the reference is a cropped, rescaled capture. Every lit line of it is one of this frame's lines, column for column, moved down 9 rows, with a line repeated about every 31 (at reference lines 31 and 62); those repeats are the 0.59% | `InterlaceFont` |
| Not comparable: the reference's mosaic blocks are 16 half-pixels wide and 16 field lines tall, with the fields differing inside a block. That needs size 16 counted in half-pixels and the field kept under mosaic, an emulator's older rule. fullsnes says mosaic is counted in full pixels in hires, as this renderer and ares do (and ares drops the field under mosaic). Size 16 under the older rule, applied to this frame unmosaicked, still differs by 4.5% | `MosaicMode5` |

Bugs these found outside the renderer: a read ending as DMA let go returned a DMA byte, which crashed the CPU under HDMA (now one more clock of hold, so `cputest-full` takes 61.8 M clocks, not 60.3 M), and an HDMA line count of `$80` was taken as repeat. `make hdma_check` guards both; with the first fix removed the CPU makes 150,570 stray fetches.

`make dsp_ref_check SNES_SPC=<dir>` compares `snes_dsp` with `SPC_DSP` from snes_spc 0.9.0 (LGPL, not stored here): every sample, ENDX/ENVX/OUTX snapshots and a final hash of the RAM, over random stimuli from `sw/dsp_stim_gen.py`. It compiles and runs that third-party source. Eight seeds of 16,000 samples and one of 40,000 (`DSP_SEEDS=9 DSP_SAMPLES=40000`, past the rate counter's wrap) match with no failures. Of 55 injected faults, this comparison catches 52 and `make dsp_check` one more; the other two change nothing observable. It avoids DIR `$FF` and an echo buffer at the top of RAM, where the reference reads out of bounds, so the wrap there is untested.

`make rom_check SNES_ROM=<path>` runs a third-party LoROM or HiROM image (not stored here) on `snes` plus `snes_ppu` and `snes_apu`, decoded by `snes_cart_map` (HiROM when the header at `$FFC0` is the valid one, or with `+HIROM`; SRAM as its header gives), and reads the results from VRAM. It presses joypad A after each `cputest` failure so one run reports every failing test; `spctest` stops at its first. The layout it reads is that of the ROMs from [gilyon/snes-tests](https://github.com/gilyon/snes-tests) v1.4 (MIT), so other ROMs need their own result decoding; it stops with an error if a ROM hangs.

| ROM | Tests | Failures | Clocks |
| --- | --- | --- | --- |
| `cputest-basic.sfc` | 1,107 | 0 | 43.2 M |
| `cputest-full.sfc` | 1,610 | 0 | 61.8 M |
| `spctest.sfc` | 1,368 | 0 | 45.7 M |

**Slow cartridge memory.** The core has no wait states, so a cartridge must have its byte ready within a fixed time of the address changing. With `+CART_LAT=<n>`, `snes_rom_tb` makes every ROM read wrong (`$EE`) until n clocks after each change, which is the board's SDRAM at its worst. At 3, all three ROMs above pass in exactly the same number of clocks as at 0. At 4, `cputest-basic` still passes its tests, but the font it copies with DMA comes out wrong in 336 pixels: DMA registers the byte on the 4th clock after the address changes, so 3 is the limit. The board's SDRAM engine meets it with half a clock to spare (see the [board README](../../../../iadtm_fpga/altera/cyclone_iv/qmtech_ep4cgx150/snes/README.md)). The board's demo built as 4 MB LoROM and 4 MB HiROM images (`snes_demo_rom.py --sfc`) runs at latencies 0 and 3 with the same picture; with `+FRAME_OUT +FRAME_AT +PROBES=3`, its reads of the last ROM bytes through `$FF` or `$80`, the middle, the `$40`-`$6F` low-half mirror (LoROM) or `$00`-`$3F` high halves (HiROM), and SRAM all come back right.

These ROMs exercise the two CPU cores, WRAM, DMA, `$4210`, the VRAM port and, for `spctest`, the APU ports and boot ROM; `rom_check` also reads their "Success" from the rendered picture, against the font's glyphs. They do not test cycle timing, interrupts, memory-mapped registers (including the S-SMP timers) or the DSP. A deliberate TRB fault in a scratch copy of the ALU failed exactly the eight TRB tests.
`make quartus_check` maps, fits and times each block alone (virtual pins, 20 ns clock):

| Module | LEs | Registers | Memory bits | Fmax (slow 100C) |
| --- | --- | --- | --- | --- |
| `snes_muldiv` | 229 | 110 | 0 | 139.47 MHz |
| `snes_timing` | 119 | 47 | 0 | 158.45 MHz |
| `snes_joypad` | 180 | 137 | 0 | 204.67 MHz |
| `snes_clkdiv` | 36 | 16 | 0 | 239.92 MHz |
| `snes_dma` | 2,645 | 840 | 0 | 73.61 MHz |
| `snes_bbus` | 116 | 57 | 0 | >1 GHz (trivial) |
| `snes_ppu` (with `snes_ppu_render`) | 5,922 | 2,029 | 632,288 | 52.90 MHz (10 9-bit multipliers) |
| `snes_dsp` | 3,534 | 1,338 | 8,576 | 52.55 MHz (2 9-bit multipliers) |
| `snes_apu` (with `sony_spc700` and `snes_dsp`) | 5,867 | 1,671 | 532,864 | 51.20 MHz (3 9-bit multipliers) |
| `snes_cpu_io` (all blocks) | 547 | 297 | 0 | 110.36 MHz |
| `snes` (core + I/O + DMA + 1 Mbit WRAM in M9K) | 7,062 | 1,535 | 1,048,576 | 41.16 MHz (excludes `snes_ppu` and `snes_apu`, which are outside this top; read data is registered one clock before RDY; the master clock is 21.477 MHz) |

Only `snes_ppu`, `snes_dsp` and `sony_spc700` use embedded multipliers.

## Staged Design Gates

- Gate 10: 5A22 SNES integration (clocking, math, timers, joypad auto-read). **Complete** (RTL and benches).
- Gate 11: DMA/HDMA controller and bus arbitration. **Complete** (RTL and benches).
- Gate 12: system bring-up (SNES-style memory map, real test ROMs). **Complete:** memory map, WRAM port, smoke ROM, PPU register stub, APU without sound and third-party CPU test ROMs (`cputest`, `spctest`).
- Gate 13: S-DSP (audio). **Complete:** `snes_dsp` is in `snes_apu`, passes its directed checks and matches `snes_spc` sample by sample. No hardware comparison was made, and there is no DAC or I2S output.
- Gate 14: PPU renderer. **Complete:** `snes_ppu_render` matches its model on every dot and third-party reference images exactly, and the result screens of the third-party test ROMs read correctly from rendered pixels. No hardware comparison was made.

Gate 10/11 approximations: partial multiply/divide results while busy, IRQ/NMI latencies,
DRAM refresh and DMA start-up overhead are not modelled, and timings are from memory of the documentation.

## Gate Definitions

Define Gate 10 as the SNES-integration gate: the blocks that make a 5A22 more
than a bare 65C816 — the 21.477 MHz master-clock divider with per-region
fast/slow (÷6/÷8/÷12) cycle timing and the $420D speed register, hardware
multiply/divide ($4202-$4206, $4214-$4217), H/V counters and IRQ timer
($4207-$420A, $4211-$4212), NMI generation ($4200/$4210), and joypad auto-read
($4016/$4017, $4218-$421F). Success criteria: register-level directed tests
for each block against documented SNES behavior.

Define Gate 11 as the DMA/HDMA gate: the 8-channel general-purpose DMA
controller ($43x0-$43xA, $420B) and H-blank DMA ($420C), including CPU stall
during DMA via the RDY/BE arbitration path defined at Gate 0 of the 5A22 core.
Success criteria: directed DMA transfer tests (all addressing modes/directions) and
HDMA table-walk tests pass; CPU provably pauses and resumes around transfers.

Define Gate 12 as the system bring-up gate: integrate the core into an
SNES-style memory map (the analog of `nes_cpu_map`) and run real test ROMs,
following the staged bring-up pattern of the NES board ladder (Levels A-Q in
`iadtm_fpga/altera/cyclone_iv/qmtech_ep4cgx150/nes`). This definition first cited
`iadtm_fpga/altera/cyclone_iv_ep4ce6_nes`; no such project exists. Success
criteria: a smoke ROM reaches its pass PC with reset-vector, PC-progress, and
bus-side-effect checks — the entry point for a future SNES board-level ladder.

Define Gate 13 as the S-DSP gate: replace the register storage in `snes_apu`
with the eight voices (BRR decode, pitch, ADSR and GAIN envelopes, noise, mixing)
and the echo unit, with samples at 32 kHz. Success criteria: directed tests for
each block against documented behavior, and DSP register flags that change as
the voices play.

Define Gate 14 as the PPU renderer gate: add background modes 0-7, sprites,
windows and color math to `snes_ppu`, with the sprite flags in `$213E` and a video
output. Success criteria: directed frame checks for each feature, and the result
screen of a third-party test ROM reads correctly from rendered pixels instead
of from VRAM.
