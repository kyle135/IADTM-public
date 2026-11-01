# PlayStation (PS1)

**Status:** CPU integration bring-up. Every sub-module (`ps1_cpu`,
`ps1_cpu_coprocessor_2` / GTE, `ps1_gpu`, `ps1_spu`, `ps1_ram`, `ps1_bios`,
`ps1_io`, `ps1_cdrom`) has a real, lint-clean top-level port list and is wired
together on a shared system bus in `ps1.sv`. `ps1_cpu` now wraps the repository's
vendored [`aoR3000`](../../cpu/aor3000/README.md) core, a BSD-licensed,
little-endian R3000A implementation. `make cpu_smoke` verifies BIOS fetch,
integer arithmetic and logic, fixed and variable shifts, HI/LO multiply, R0
immutability, taken and not-taken branches, direct and register jump delay
slots, signed/unsigned sub-word RAM accesses, and CPU bus wait-state handling.
The remaining peripherals still have no internal datapath/control logic — see
[Emulation Gates](#emulation-gates) below for the staged path forward.

`make memory_smoke` verifies the synchronous RAM and BIOS slave behavior:
RAM full-word and byte-lane writes round-trip with a one-cycle acknowledgement,
and a parameterized BIOS image returns known words. Board wrappers can provide
the BIOS image through the `ps1` module's `BIOS_FILE` parameter.

## Planned layout

Follows the same shape as the other consoles in this category (see
[`../CATEGORY.md`](../CATEGORY.md)):

- `hdl/` — board-independent core RTL; top-level module is `ps1`
  (`hdl/ps1.sv`)
- `hvl/` — testbenches
- `sw/` — ROM/BIOS tooling, test images
- `doc/` — design notes, block diagrams

## Reference specs (Sony PlayStation, SCPH-1000/1001)

| Sub-system | Specification |
|---|---|
| CPU | MIPS R3000A-compatible (LSI CoreWare CW33300) @ 33.8688 MHz |
| GPU | Custom 2D/3D rasterizer, 1 MB VRAM |
| SPU | 24-channel ADPCM, 512 KB sound RAM |
| Main RAM | 2 MB |
| BIOS | 512 KB mask ROM |
| CD-ROM | SD card disc image (SPI), in place of the Sony mechanism |
| I/O | 2x controller/memory-card ports, serial I/O |

Interface-level RTL exists for every sub-module under `hdl/`. CPU integer
execution currently comes from `aoR3000`, whose upstream project reports
instruction-by-instruction comparison against VMIPS. Its Avalon-MM master is
serialized onto the PS1 simple bus by `ps1_cpu`. Peripheral behavior (datapath
and control FSMs) has not been implemented yet. The CPU resets at virtual
`0xBFC00000`, which its MMU maps to the PS1 BIOS physical address `0x1FC00000`;
`ps1.sv` now names that MIPS reset-vector contract explicitly and binds BIOS
decode to the physical reset window.
Follow the `nes`/`sms`/`tg16` pattern for board integration: shared core
here, board-specific top wrappers and synthesis projects under
`iadtm_fpga/xilinx/<board>/ps1/`.

This has everything
https://psx.arthus.net/sdk/Psy-Q/DOCS/

## Emulation Gates

Perfection isn't reached in one jump. These are the sequential, checkable
gates from "the RTL compiles" to "plays commercial discs indistinguishably
from real hardware." Each gate lists its goal, exit criteria, and the
modules it exercises — don't skip ahead, since a gate that appears to pass
by luck (a game boots but audio is silently wrong, say) will resurface as a
regression at a later gate anyway.

### Gate 0 — Structural sketch (done)

Goal: every module in the system has a real port list, and the top level
wires them into one coherent, lint-clean design.

- [x] `ps1_cpu`, `ps1_cpu_coprocessor_2`, `ps1_gpu`, `ps1_spu`, `ps1_ram`,
      `ps1_bios`, `ps1_io`, `ps1_cdrom` each compile as standalone modules.
- [x] `ps1.sv` decodes the real PS1 address map and instantiates every
      sub-module.
- [x] `verilator --lint-only` reports zero errors (UNUSED/UNDRIVEN warnings
      are expected — module bodies are still empty).

Modules: all.

### Gate 1 — CPU instruction correctness

Goal: `ps1_cpu` executes the MIPS I integer instruction set correctly through
its cache and memory interface.

- [x] A directed `hvl/` ROM smoke verifies arithmetic, logic, fixed and
      variable shifts, HI/LO multiply, R0 immutability, taken and not-taken
      branches, and `J`/`JAL`/`JR`/`JALR` control flow through the PS1 adapter.
      It also verifies `SB`, `LB`, `LBU`, `SH`, and `LHU` byte-lane,
      sign-extension, and load-use behavior.
- [ ] Extend directed coverage to divide, remaining branch forms, remaining
      sub-word forms, and cache/load hazards.
- [x] R0 immutability and the `MULT`/`MFLO` HI/LO path are verified by
      `make cpu_smoke`; remaining HI/LO operations need directed coverage.
- [x] Taken and not-taken branch delay slots plus `J`/`JAL`/`JR`/`JALR` control
      flow are verified by `make cpu_smoke`.
- [ ] Extend delay-slot coverage to remaining branch forms.
- [ ] The instruction trace matches a reference MIPS interpreter (e.g.
      DuckStation's interpreter core in trace-dump mode) instruction-for-
      instruction.

Modules: `ps1_cpu`.

The prior `mips32_1` branch/flush blocker is retired by the aoR3000 pivot.
`ps1_cpu` serializes its Avalon-MM bursts into PS1 one-word bus accesses; the
current directed smoke validates the critical reset, branch-delay, and store
path but does not replace upstream instruction-level conformance testing.

### Gate 2 — System bus + memory-mapped boot

Goal: the CPU can fetch and execute real code out of `ps1_ram`/`ps1_bios`
over the shared system bus.

- [x] The wrapper explicitly adopts the MIPS reset-vector contract: the CPU
      fetches from virtual `0xBFC00000`, mapped to physical `0x1FC00000`, and
      BIOS decode is anchored at that physical reset window.
- [ ] `ps1_bios` holds a real BIOS image at the physical reset window.
- [ ] Load/store byte-enables (`LB`/`LH`/`LW`/`SB`/`SH`/`SW`) round-trip
      correctly through `ps1_ram`.
- [ ] Scratchpad reads/writes (internal to `ps1_cpu`) never appear on the
      external bus.
- [x] `o_bus_ack` wait-stating is honored — a slave holding ack low stalls
      the CPU correctly.

Modules: `ps1_cpu`, `ps1_ram`, `ps1_bios`.

Implemented slice: `ps1_ram` now provides 2 MB word-addressed storage with
byte-lane writes, and `ps1_bios` provides a 512 KB read-only image with optional
`$readmemh` preload. The top-level `BIOS_FILE` parameter forwards a board image
to the BIOS block. `ps1.sv` explicitly ties BIOS decode to the canonical MIPS
reset-vector physical address, and `make cpu_smoke` exercises that boot path
with a directed ROM. The CPU smoke now holds `o_bus_ack` low on each transfer
before completing it, covering the wrapper's wait-state path. A real BIOS image,
full CPU load path, and scratchpad isolation remain required to close this gate.

### Gate 3 — COP0 exceptions & interrupts

Goal: the exception/interrupt pipeline the BIOS relies on for nearly
everything (syscalls, IRQs, address errors) works.

- [ ] COP0 register set (SR, CAUSE, EPC, BadVAddr) implemented with correct
      field semantics.
- [ ] Hardware interrupts (the top-level `i_irq` OR) trap through the
      general exception vector and return correctly via `RFE`.
- [ ] `SYSCALL`/`BREAK`/reserved-instruction traps work — the BIOS uses
      `SYSCALL` for its A/B/C function tables.

Modules: `ps1_cpu`.

### Gate 4 — GTE (COP2) bit-exact

Goal: every GTE instruction produces bit-identical results to real
hardware, including its documented overflow/saturation quirks.

- [ ] All data/control registers (32 + 32) implemented per the COP2
      register map.
- [ ] RTPS/RTPT, NCLIP, AVSZ3/4, and the rest of the GTE opcode set
      implemented.
- [ ] Passes a GTE conformance test ROM (e.g. Amidog's PSX GTE test)
      bit-exact.

Modules: `ps1_cpu_coprocessor_2`.

### Gate 5 — First pixel out

Goal: `ps1_gpu` accepts GP0/GP1 commands and produces a stable video
signal.

- [ ] GP0 command decode for at least flat-shaded polygons/rectangles and
      VRAM fill.
- [ ] GPUSTAT reflects real timing (ready-for-command, ready-for-DMA,
      display-enable bits).
- [ ] `o_vga_hsync`/`vsync`/`r`/`g`/`b` produce a locked, correctly-timed
      picture on real VGA hardware.
- [ ] The BIOS boot logo renders correctly — the traditional first visual
      milestone for any PS1 reimplementation.

Modules: `ps1_gpu`.

### Gate 6 — First sound out

Goal: `ps1_spu` generates audio the BIOS itself exercises before any game
does.

- [ ] Voice ADSR envelope and ADPCM decode implemented for at least one
      channel.
- [ ] The private 512 KB sound RAM read/write path is correct.
- [ ] The BIOS startup chime plays correctly on `o_aud_l`/`o_aud_r`.

Modules: `ps1_spu`.

### Gate 7 — Controller I/O

Goal: a real or emulated digital pad enumerates through `ps1_io`.

- [ ] The SIO0 transfer protocol (attention, 8-bit shift, ack handshake)
      matches spec timing.
- [ ] The BIOS controller-scan routine reports the expected digital-pad ID.
- [ ] Memory-card presence/absence is reported correctly (card emulation
      itself can land in a later gate).

Modules: `ps1_io`.

### Gate 8 — CD-ROM via SD card

Goal: `ps1_cdrom` makes an SD-hosted disc image indistinguishable from a
real disc to BIOS/game code.

- [ ] The SD card SPI init sequence (CMD0/CMD8/ACMD41/CMD58) brings the
      card into data-transfer mode.
- [ ] Raw sector reads (2352-byte or 2048-byte, matching the image's sector
      size) are exposed through the INDEX-multiplexed register set exactly
      as real CD-ROM firmware expects.
- [ ] `GetTD`/`GetTN`/`SeekL`/`ReadN` behave correctly against a BIN/CUE
      image's table of contents.
- [ ] CD-DA sectors decode to PCM and reach `ps1_spu` via
      `o_cdda_l`/`o_cdda_r`.
- [ ] BIOS disc-detection screens ("no disc" / license check) behave
      correctly.

Modules: `ps1_cdrom`, `ps1_spu`.

### Gate 9 — DMA controller

Goal: the DMA channels real games depend on for performance exist. There is
no `ps1_dma` unit yet — every peripheral's DMA port is currently tied off
in `ps1.sv`.

- [ ] DMA2 (GPU), DMA3 (CDROM), DMA4 (SPU), and DMA6 (GPU ordering-table
      clear) implemented at minimum.
- [ ] Chopping, GPU linked-list mode, and IRQ-on-complete match spec.
- [ ] A game relying on DMA-fed VRAM uploads (nearly all of them) renders
      correctly.

Modules: new `ps1_dma` (does not exist yet), `ps1_gpu`, `ps1_spu`,
`ps1_cdrom`.

### Gate 10 — Boots to the BIOS shell / a real disc's title screen

Goal: everything above composes into a machine that boots like a real PS1.

- [ ] From cold reset, the BIOS reaches the memory-card/shell screen with
      no disc inserted.
- [ ] With a disc image on the SD card, boot reaches the publisher logo →
      title screen sequence.
- [ ] No manual intervention (register pokes, testbench forcing) is
      required after reset.

Modules: all.

### Gate 11 — Conformance test suites, bit-exact

Goal: pass the same automated test ROMs the wider PS1-reimplementation
community uses to catch subtle bugs.

- [ ] CPU, GTE, GPU, and SPU conformance test ROMs all report a 100% pass.
- [ ] A frame-by-frame trace comparison against a reference emulator (e.g.
      DuckStation) matches for a representative sample of homebrew test
      programs.

Modules: all.

### Gate 12 — Commercial compatibility & cycle accuracy ("perfection")

Goal: indistinguishable from real hardware across the commercial library.

- [ ] Correct NTSC (60 Hz) / PAL (50 Hz) video timing, including odd/even
      field interlace where used.
- [ ] GPU/GTE/CD-ROM busy-flag stall timing matches real hardware closely
      enough that timing-sensitive games (FMV sync, rhythm games) behave
      correctly.
- [ ] A broad sample of commercial titles boots and plays correctly, audio
      and video in sync, with no visible glitches attributable to the RTL
      rather than the disc image.
- [ ] A documented, closed list of any remaining known deviations from real
      hardware.

Modules: all.

---

## Revision History

Newest entries on top. Update each _pending_ / _TBD_ row with the real date and commit hash
after `git commit`.

| Rev | Date | Commit | Summary | Resolved Issues |
| --- | ---- | ------ | ------- | --------------- |
| 1.3 | 2026-11-01 | _pending_ | **ASIC preparation (VER-018).** `make librelane_prepare` now elaborates `ps1`: the Makefile sets `LIBRELANE_TOP := $(FPGA_SYNTH_TOP)`, adds `PS1_HDL_FILES` to the LibreLane source list (they stay out of `VERILOG_HDL_FILES`, which the smoke benches compile) and passes `--allow-use-before-declare` for the embedded aoR3000. Before, the target named the `ps1` top without its source and the repository aggregate counted the unit as passing with no top prepared. | `VER-018` (part) |
| 1.2 | 2026-10-25 | _pending_ | **File list in `inc/`.** The unit's file lists move from the Makefile to `inc/ps1_filelist.mk`, which includes the `aoR3000` core's list (its RTL now under `cpu/aor3000/hdl/`), so the unit meets the repository unit contract. `make sim` and `make top_lint` give the same results. | BUG-013 (part) |
| 1.1 | 2026-10-13 | `e235f1f6`, `37f72ad5`, `cdc4571e` | **FPGA synthesis; block-RAM main memory.** The Makefile gains the shared `xilinx_synth` / `altera_synth` targets with top `ps1`, built from the `aoR3000` sources and `hdl/*.sv`. `BIOS_FILE` is an untyped parameter in `ps1` and `ps1_bios`, because Quartus cannot pass a string-typed parameter to `$readmemh`. `ps1_ram` stores one byte-wide memory per lane and resets neither the memory nor its read register, so both tools map it to block RAM; `o_rdat` is no longer cleared by reset. Both tools complete synthesis: Vivado on the `xcku035`, which the Makefile selects because the main RAM needs 512 RAMB36 (520 of 540 block RAM tiles used), reporting the still-empty `ps1_gpu`, `ps1_spu`, `ps1_io` and `ps1_cdrom` as black boxes; Quartus with an empty netlist, since nothing reaches a top-level output yet. `make sim` passes. | _none_ |
| 1.0 | 2026-08-06 | `aoR3000` vendored | **Structural integration complete.** All PS1 sub-modules (`ps1_cpu`, `ps1_cpu_coprocessor_2`, `ps1_gpu`, `ps1_spu`, `ps1_ram`, `ps1_bios`, `ps1_io`, `ps1_cdrom`) wired together on shared system bus in `ps1.sv`. `ps1_cpu` wraps BSD-licensed aoR3000 R3000A core. Memory slaves (RAM/BIOS) provide read/write paths with parameterizable BIOS image load via `BIOS_FILE`. CPU smoke verifies BIOS fetch from reset vector, integer arithmetic/logic, shifts, multiply, R0 immutability, branches (taken/not-taken), JR/JALR delay slots, and signed/unsigned sub-word accesses. | Gate 0, Gate 1 (partial) |

---

It's All Digital To Me © 2018–2026 Kyle D. Gilsdorf — CC BY 4.0
