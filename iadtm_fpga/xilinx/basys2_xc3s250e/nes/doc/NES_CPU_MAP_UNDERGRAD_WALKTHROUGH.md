# NES CPU Map Walkthrough (Undergraduate Lesson)

## Why This Module Matters

`nes_cpu_map` is the translator between the CPU's 16-bit address bus and all NES-visible devices.
If you understand this file, you understand how software running on `mos_6502` reaches RAM,
PPU registers, controller ports, and cartridge PRG ROM.

Module under study:

1. `hdl/nes_cpu_map.sv`

---

## 1. Inputs and Outputs: Think in Contracts

The module contract can be interpreted as:

1. Inputs from CPU bus:
   - `i_cpu_addr` (`A[15:0]`): what address the CPU is touching
   - `i_cpu_rd_wr_n`: read (`1`) vs write (`0`)
   - `i_cpu_wdata`: byte being written on writes
2. Outputs to CPU bus:
   - `o_cpu_rdata`: byte returned on reads
3. Inputs from external world:
   - joypad button states
   - `i_ppu_vblank` from video side
4. Outputs to external world:
   - PPU register state and write strobes
   - NMI signal derived by PPU register model

Design lesson:

- This module is a bus fabric for a single CPU master. It centralizes decode logic,
  so the CPU itself does not need device-specific knowledge.

---

## 2. Region Decode Logic

Core decode equations:

1. `w_ppu_sel = (addr >= 0x2000 && addr <= 0x3FFF)`
2. `w_joy1_read_pulse = read && addr == 0x4016`
3. `w_joy2_read_pulse = read && addr == 0x4017`

Interpretation:

- `0x2000-0x3FFF` is the mirrored PPU register window.
- `0x4016/0x4017` are controller serial ports.
- `0x8000-0xFFFF` is treated as PRG ROM in current mapper-0 setup.

Why this matters:

- Every CPU cycle must hit exactly one data source in a deterministic order,
  otherwise software sees bus contention-like behavior.

---

## 3. Internal RAM Window (`$0000-$1FFF`)

Implementation details:

1. Physical RAM is only 2 KB: `r_ram[0:2047]`.
2. Addressing uses `i_cpu_addr[10:0]` to mirror 2 KB across `$0000-$1FFF`.
3. Writes occur on CPU write cycles in this range.
4. Reads return the mirrored byte.

Key concept:

- Mirroring is not extra memory; it is intentional aliasing by dropping upper address bits.

---

## 4. PPU Register Routing

`nes_cpu_map` does not implement PPU registers itself.
It delegates to `nes_ppu_regs`.

What it does:

1. Produces read/write enables for PPU register accesses.
2. Extracts register index `i_cpu_addr[2:0]` (because `$2000-$2007` repeat).
3. For reads, forwards `w_ppu_rdata` to CPU.
4. Exports register outputs for downstream render logic:
   - `o_ppu_ctrl`, `o_ppu_mask`
   - `o_ppu_scroll_x/y`
   - `o_ppu_addr_hi/lo`
   - `o_ppu_data_out`, `o_ppu_data_wr`

Systems insight:

- This creates a clean split: control-plane (`nes_ppu_regs`) vs data-plane renderer.

---

## 5. Controller Port Semantics

NES controller reads are serial, not parallel.

Behavior in this module:

1. Write to `$4016` bit0 sets strobe state (`w_joy_strobe`).
2. Read from `$4016` pulses controller 1 shift interface.
3. Read from `$4017` pulses controller 2 shift interface.
4. Return byte format `{7'b0, serial_bit}`.

Why this matters:

- Game software expects exactly this serial behavior when polling buttons.

---

## 6. PRG ROM Read Path

PRG ROM logic is represented by a function:

1. `f_prg_rom_byte(i_prg_addr)`
2. Uses generated include case items from `nes_prg_rom_data.svh`
3. Default byte is `0xEA` (NOP) when no explicit mapping exists

Engineering benefit:

- Keeping this as a pure combinational function makes synthesis and lint behavior predictable,
  and avoids reset-time initialization loops that some tools dislike.

---

## 7. Read Multiplexing Priority

Read return priority (`always_comb`) is effectively:

1. RAM window (`$0000-$1FFF`)
2. PPU register window (`$2000-$3FFF`)
3. Joypad 1 (`$4016`)
4. Joypad 2 (`$4017`)
5. PRG ROM (`$8000-$FFFF`)
6. default `0x00`

Why order matters:

- In overlapping decodes or future expansions, precedence defines behavior.
- This order currently maps to expected NES-like visibility in this staged architecture.

---

## 8. Vblank and NMI Path

Signal chain:

1. Video block computes vblank -> `i_ppu_vblank`.
2. `nes_ppu_regs` consumes vblank and `PPUCTRL` NMI-enable bit.
3. `nes_ppu_regs` outputs `o_nmi_n`.
4. `nes_cpu_map` forwards that as `o_cpu_nmi_n` to CPU top wrapper.

Learning point:

- This is a good example of cross-module temporal coupling: graphics timing influences CPU control flow.

---

## 9. What Is Faithful vs Approximate Here

Faithful aspects in `nes_cpu_map`:

1. Main region partitioning and mirrored PPU register access model.
2. Controller serial access shape.
3. PRG ROM high address region model for mapper-0 style flow.

Approximate/staged aspects:

1. Not all NES side effects are implemented.
2. No full mapper framework yet.
3. Open bus and nuanced CPU/PPU race semantics are not modeled.

---

## 10. Suggested Study Exercises

1. Exercise A: Trace one CPU write to `$2006` and one to `$2007` from top-level to renderer memory.
2. Exercise B: Modify one decode region and predict exactly how software-visible behavior changes.
3. Exercise C: Add a temporary debug output for `w_ppu_sel` and confirm pulse timing in simulation.
4. Exercise D: Explain why `o_cpu_rdata` is combinational while controller shift state is sequential.

---

## 11. Practical Reading Sequence

To learn fastest, read in this order:

1. `hdl/nes_fpga_top.sv`
2. `hdl/nes_cpu_map.sv`
3. `hdl/nes_ppu_regs.sv`
4. `hdl/nes_vga_bg_test.sv`
5. `doc/NES_BACKGROUND_PIPELINE_ACADEMIC_NOTES.md`
6. `doc/NES_UNDERGRAD_LESSON.md`

This sequence moves from wiring, to decode, to register semantics, to rendering.
