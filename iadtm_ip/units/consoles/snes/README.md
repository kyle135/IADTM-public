# Super Nintendo Entertainment System

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../ISSUES.md) (`FEAT-035`).

SNES-specific hardware that surrounds the Ricoh 5A22 CPU core
([`cpu/ricoh_5a22`](../../cpu/ricoh_5a22/README.md), Gates 0-9). The core unit holds
only CPU-specific work; everything the real 5A22 chip adds beyond the 65C816, and
the system around it, is tracked here as Gates 10-12.

**Target device:** Intel Cyclone IV GX `EP4CGX150DF31I7` (Quartus 18.0).

## Current State

Gates 10 and 11 are functionally complete and Gate 12 has started (`snes` top level, `$2180-$2183` WRAM port, smoke-ROM checks, `snes_ppu` register stub, `snes_apu`, third-party CPU test ROMs): the 5A22 core runs against `snes_cpu_io` (clocking, math, timers, joypad), and `snes_dma` adds general DMA and HDMA that stall the CPU while they own the buses.

| Module | Registers | Bench |
| --- | --- | --- |
| `snes_muldiv` | `$4202-$4206`, `$4214-$4217` | `make muldiv_check` (6,607 checks) |
| `snes_timing` | `$4200`, `$4207-$420A`, `$4210-$4212` | `make timing_check` (36 checks) |
| `snes_joypad` | `$4016/$4017`, `$4218-$421F` | `make joypad_check` (18 checks) |
| `snes_clkdiv` | `$420D` (via `snes_cpu_io`) | `make clkdiv_check` (21 checks) |
| `snes_dma` | `$420B`, `$420C`, `$4300-$437F` | `make dma_check` (227 checks) |
| `snes_bbus` | APU ports `$2140-$217F` (mirrored every 4), PPU H/V latch `$2137`, `$213C/$213D/$213F` | `make bbus_check` (38 checks) |
| `snes_ppu` | PPU registers and memories `$2100-$2136`, `$2138-$213B`, `$213E` (no renderer) | `make ppu_check` (82 checks); `make ppu_sys_check` (43 checks, system) |
| `snes_apu` | [`sony_spc700`](../../cpu/sony_spc700/README.md) + 64 KB RAM + S-SMP registers + boot ROM; DSP is register storage only | `make apu_check` (18 checks) |
| `snes_cpu_io` | register decode, `$420D` MEMSEL | `make cpu_io_check` (10 checks, system) |
| `snes` (top) | core + `snes_cpu_io` + `snes_dma` + 128 KB WRAM + cart/B-bus ports (Gate 12 start) | `make snes_check` (58 checks: reset vector, pass PC, no cart writes, WRAM mirror/`$7E`/`$7F`, `$2180` port from CPU and DMA, APU port writes/reads, OPHCT/OPVCT latch and `$213F`, math, NMI, joypad, two-channel DMA with the CPU held) |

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
- `snes_ppu`: register and memory stub with no renderer, attached outside `snes` to the external B-bus and its strobes. Every byte written to `$2100-$2133` is kept and exported on `o_regs`; forced blank is set out of reset (from memory, the reference does not state it). VRAM (32 K words): VMAIN step on low or high byte, steps of 1/32/128/128, three address remaps, and the prefetch latch, so the first two reads after setting VMADD return the same word. CGRAM (256 x 15 bits) and OAM (256 words plus a 32-byte high table): write and read sequencing, OAM address reload on entering V-blank. Mode 7 multiply `$2134-$2136` (signed M7A x last M7B byte, one clock after the write). VRAM and OAM writes land in V-blank or forced blank, CGRAM writes also in H-blank; a blocked write still moves the address. Not modelled: rendering and sprite flags (`$213E` bits 7:6 read 0), scroll write-twice registers (kept as last byte written), writes to the wrong CGRAM address in active display, OAM read blocking, garbage in the VRAM latch outside the windows (it holds its value), and PPU2 open bus (`$213B` high byte bit 7 reads 0). The OAM address reload on entering V-blank and reads of write-only registers returning the PPU1 open-bus latch are also from memory; the rest follows the [SNESdev PPU registers page](https://snes.nesdev.org/wiki/PPU_registers). `ppu_sys_check` runs a ROM on the real core: VRAM and OAM by DMA, VRAM back by DMA, CGRAM, multiply, the access windows, and one strobe per access.
- `snes_apu`: runs `sony_spc700` from a 1.024 MHz phase accumulator on the master clock, attached outside `snes` to `i_apu_from`, `o_apu_to` and `o_apu_wr`. `$F1` control (timer enables, port clears, boot ROM map), `$F4-$F7` ports with separate directions, three timers (`$FA-$FF`, 8 kHz and 64 kHz, 4-bit counters cleared by a read), and `$F2/$F3` DSP register storage. Not modelled: **the DSP (no audio, flags never change)**, `$F0` test register effects, and the exact 24.576 MHz APU oscillator. Register behaviour is from memory of the documentation, except what `spctest` exercises. The boot ROM is original code, not Nintendo's IPL ROM, and follows the same upload protocol; it does not match it byte for byte, so software that reads the boot ROM or depends on its exact register values could differ. Its 64 bytes:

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
- `snes` (Gate 12 so far): memory map of `snes.sv` (WRAM mirror and banks `$7E/$7F`,
  B-bus `$21xx`, on-chip I/O and DMA registers, cartridge elsewhere) plus the WRAM port
  `$2180-$2183` (17-bit address `$2181-$2183`, auto-increment on data access, usable by the
  CPU and as a DMA B-bus target/source, kept off the external B-bus). PPU (`$2100-$213F`) and
  APU (`$2140-$217F`) devices attach to the external B-bus ports; `o_bbus_rd_stb` and
  `o_bbus_wr_stb` pulse once per external access for devices with access side effects, and
  `o_apu_wr` pulses per port after a CPU write. `snes_ppu` and `snes_apu` attach there. `snes_check` runs a smoke ROM from a modelled cartridge and checks the
  reset-vector fetch, that the final loop PC is reached, and that nothing writes the cartridge.
- Except where `snes_ppu` says otherwise, register behavior and timings come from memory of
  the SNES documentation, not a checked reference.

`make check` runs the Verilator `-Wall` lint and all the benches.

`make rom_check SNES_ROM=<path>` runs a third-party LoROM image (not stored here) on `snes` plus `snes_ppu` and `snes_apu`, and reads the results from VRAM. It presses joypad A after each `cputest` failure so one run reports every failing test; `spctest` stops at its first. The layout it reads is that of the ROMs from [gilyon/snes-tests](https://github.com/gilyon/snes-tests) v1.4 (MIT), so other ROMs need their own result decoding; it stops with an error if a ROM hangs.

| ROM | Tests | Failures | Clocks |
| --- | --- | --- | --- |
| `cputest-basic.sfc` | 1,107 | 0 | 41.8 M |
| `cputest-full.sfc` | 1,610 | 0 | 60.3 M |
| `spctest.sfc` | 1,368 | 0 | 45.7 M |

These ROMs exercise the two CPU cores, WRAM, DMA, `$4210`, the VRAM port and, for `spctest`, the APU ports and boot ROM. They do not test cycle timing, interrupts, memory-mapped registers (including the S-SMP timers) or the DSP. A deliberate TRB fault in a scratch copy of the ALU failed exactly the eight TRB tests.
`make quartus_check` maps, fits and times each block alone (virtual pins, 20 ns clock):

| Module | LEs | Registers | Memory bits | Fmax (slow 100C) |
| --- | --- | --- | --- | --- |
| `snes_muldiv` | 229 | 110 | 0 | 139.47 MHz |
| `snes_timing` | 121 | 46 | 0 | 182.48 MHz |
| `snes_joypad` | 180 | 137 | 0 | 204.67 MHz |
| `snes_clkdiv` | 36 | 16 | 0 | 239.92 MHz |
| `snes_dma` | 2,649 | 840 | 0 | 65.97 MHz |
| `snes_bbus` | 116 | 57 | 0 | >1 GHz (trivial) |
| `snes_ppu` | 836 | 546 | 532,480 | 109.64 MHz (2 9-bit multipliers) |
| `snes_apu` (with `sony_spc700`) | 2,344 | 333 | 525,312 | 54.15 MHz (1 9-bit multiplier) |
| `snes_cpu_io` (all blocks) | 547 | 297 | 0 | 110.36 MHz |
| `snes` (core + I/O + DMA + 1 Mbit WRAM in M9K) | 7,072 | 1,533 | 1,048,576 | 41.43 MHz (excludes `snes_ppu` and `snes_apu`, which are outside this top; read data is registered one clock before RDY; the master clock is 21.477 MHz) |

Only `snes_ppu` and `sony_spc700` use embedded multipliers.

## Staged Design Gates

- Gate 10: 5A22 SNES integration (clocking, math, timers, joypad auto-read). **Complete** (RTL and benches).
- Gate 11: DMA/HDMA controller and bus arbitration. **Complete** (RTL and benches).
- Gate 12: system bring-up (SNES-style memory map, real test ROMs). **In progress:** memory map, WRAM port, smoke ROM, PPU register stub, APU without sound and third-party CPU test ROMs (`cputest`, `spctest`) done; the DSP and a PPU renderer remain.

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
following the staged FPGA bring-up pattern of
`iadtm_fpga/altera/cyclone_iv_ep4ce6_nes`. Success criteria: a smoke ROM
reaches its pass PC with reset-vector, PC-progress, and bus-side-effect checks
— the entry point for a future SNES board-level ladder.
