# NES on FPGA: An Undergraduate Lesson

## Course Context

This lesson is written for an undergraduate digital design / computer architecture audience.
It uses the EP4CE6 NES bring-up path in this repository as the concrete example.

Audience assumptions:

1. You can read basic Verilog/SystemVerilog.
2. You know synchronous design fundamentals (clocked `always_ff`, combinational `always_comb`).
3. You know the difference between memory-mapped I/O and regular RAM.

Learning outcomes:

1. Explain how a 6502 CPU talks to NES graphics hardware through registers.
2. Explain how tile graphics are fetched and turned into pixels.
3. Connect module-level RTL signals to system-level behavior.
4. Identify what is “functional” versus what is “faithful” emulation.

---

## 1. Big Picture: What You Are Building

A faithful NES is not just “a 6502 + VGA output.” It is a timed interaction of:

1. CPU (2A03-style behavior)
2. PPU (graphics)
3. APU (audio)
4. Cartridge mapper logic
5. Controller I/O

Current repository status is a staged implementation where the CPU path and PPU register path are already connected, and a progressively more realistic background renderer is being built.

Key files in this stage:

1. `hdl/nes_fpga_top.sv`
2. `hdl/nes_cpu_map.sv`
3. `hdl/nes_ppu_regs.sv`
4. `hdl/nes_vga_bg_test.sv`
5. `hdl/nes_joypad.sv`

---

## 2. System Architecture in This Repo

### 2.1 Top-level integration (`nes_fpga_top`)

`nes_fpga_top` is the integration shell.

Responsibilities:

1. Derive a CPU/pixel clock from the board clock.
2. Instantiate `mos_6502`.
3. Route CPU bus to `nes_cpu_map`.
4. Route PPU-visible signals from `nes_cpu_map` to the VGA-side renderer.
5. Feed generated vblank back into CPU-visible PPU status/NMI path.

Interpretation:

- `nes_fpga_top` is your "wiring harness" where architectural contracts are enforced.

### 2.2 CPU memory map (`nes_cpu_map`)

`nes_cpu_map` is the address decoder and peripheral interconnect for the NES CPU space.

Address regions (current):

1. `$0000-$1FFF`: internal RAM (2 KB mirrored)
2. `$2000-$3FFF`: PPU register window (mirrored)
3. `$4016/$4017`: joypads
4. `$8000-$FFFF`: PRG ROM (mapper-0 style)

Interpretation:

- This module is where "software view" meets "hardware implementation." If game code writes `$2006/$2007`, this module routes those writes to the PPU register block.

### 2.3 PPU register interface (`nes_ppu_regs`)

`nes_ppu_regs` is a CPU-facing register model for key PPU registers.

It tracks state such as:

1. `PPUCTRL` (`$2000`)
2. `PPUMASK` (`$2001`)
3. `PPUSCROLL` latch behavior (`$2005`)
4. `PPUADDR` latch behavior (`$2006`)
5. `PPUDATA` write strobe (`$2007`)
6. `PPUSTATUS` vblank bit and side effects on read (`$2002`)

Interpretation:

- This is the control-plane model of the PPU: register semantics and CPU side effects.

### 2.4 Background renderer bridge (`nes_vga_bg_test`)

Despite the historical name, this module is now a bridge toward true PPU background fetch behavior.

Current behavior:

1. Generates VGA timing (`640x480@60`).
2. Embeds a 2x-scaled NES viewport (`256x240 -> 512x480`) centered in VGA.
3. Reconstructs background pixels through name/attribute/pattern/palette lookup.
4. Accepts PPUDATA writes into CHR/nametable/palette backing stores.

Interpretation:

- It is still not cycle-accurate NES PPU timing, but the data path shape now resembles a real background pipeline.

---

## 3. CPU-to-Pixel Data Path (End-to-End)

This is the most important mental model in this stage.

Step 1: CPU writes PPU registers

1. CPU writes `$2006` high byte, then low byte (address latch).
2. CPU writes `$2007` (PPUDATA).

Step 2: Register outputs are exported

`nes_ppu_regs` updates:

1. `o_ppu_addr_hi/o_ppu_addr_lo`
2. `o_ppu_data_out`
3. `o_ppu_data_wr`
4. control fields (`o_ppu_ctrl`, `o_ppu_mask`, scroll fields)

Step 3: Renderer captures memory writes

`nes_vga_bg_test` decodes PPU address and writes data into:

1. CHR backing memory for `$0000-$1FFF`
2. Nametable backing memory for `$2000-$2FFF`
3. Palette backing memory for `$3F00-$3F1F`

Step 4: Raster logic fetches current pixel

Per visible pixel:

1. Compute scrolled NES-space `(x,y)`.
2. Compute coarse/fine coordinates.
3. Fetch tile index from nametable.
4. Fetch palette quadrant from attribute table.
5. Fetch low/high pattern bits from CHR plane bytes.
6. Form palette address and output RGB bits.

Step 5: Vblank feedback

1. Renderer asserts `o_ppu_vblank` during vertical blank interval.
2. `nes_cpu_map` forwards this into `nes_ppu_regs`.
3. `nes_ppu_regs` updates status/NMI signaling to CPU.

---

## 4. Why This Is Better Than a Test Pattern

A pure test pattern proves only timing and pin toggling.

This stage proves something stronger:

1. CPU writes can alter display memory contents.
2. Register semantics influence visual output.
3. Background pixel color is a function of tile + attribute + pattern + palette data.

This is a real architectural milestone because graphics are now software-driven, not hard-coded.

---

## 5. Mathematical View (Undergraduate-Friendly)

Define NES-space coordinates after scaling and viewport offset:

$$
X_n = \left\lfloor \frac{X_{vga}-X_{off}}{2} \right\rfloor,
\quad
Y_n = \left\lfloor \frac{Y_{vga}}{2} \right\rfloor
$$

Add scroll:

$$
X_s = X_n + S_x,
\quad
Y_s = Y_n + S_y
$$

Split into coarse tile and fine pixel coordinates:

$$
C_x = X_s[8:3],\; C_y = Y_s[8:3],\; F_x = X_s[2:0],\; F_y = Y_s[2:0]
$$

Name table index:

$$
addr_{nt} = base_{nt} + (C_y \cdot 32) + C_x
$$

Attribute index:

$$
addr_{at} = base_{nt} + 0x3C0 + (\lfloor C_y/4 \rfloor \cdot 8) + \lfloor C_x/4 \rfloor
$$

Pattern fetch:

$$
addr_{chr,lo} = base_{chr} + (tile\_id \cdot 16) + F_y
$$

$$
addr_{chr,hi} = addr_{chr,lo} + 8
$$

Pixel bitpair:

$$
p = \{bit_{hi}, bit_{lo}\}
$$

Palette address:

$$
addr_{pal} =
\begin{cases}
0, & p=0 \\
(attr\_hi << 2) | p, & p\neq0
\end{cases}
$$

---

## 6. Fidelity vs Functionality

### Functionality achieved in this phase

1. Software can write background-relevant memories and observe changed pixels.
2. Scroll and palette effects are visible.
3. Vblank/NMI loop is connected.

### Fidelity still missing

1. Dot-accurate fetch/shifter pipeline timing.
2. Sprite rendering and priority logic.
3. Exact mirroring rules per mapper.
4. Palette emphasis/grayscale edge cases.
5. OAM DMA and bus contention side effects.

---

## 7. Suggested Lab Exercises

### Lab 1: Memory map tracing

Goal: Show exactly which address paths are taken for `$2006/$2007` writes.

Deliverable:

1. Signal trace table from CPU write to renderer memory update.

### Lab 2: Tile injection experiment

Goal: Write a checkerboard tile into CHR and map it in nametable memory.

Deliverable:

1. Screenshot + address/data sequence used.

### Lab 3: Attribute quadrant study

Goal: Demonstrate 4 sub-palettes in one attribute byte region.

Deliverable:

1. Annotated image showing each quadrant and the controlling bits.

### Lab 4: Scroll behavior

Goal: Verify horizontal and vertical scroll wrapping behavior.

Deliverable:

1. Plot or table of `(PPUSCROLL_X, PPUSCROLL_Y)` versus observed tile origin.

---

## 8. Practical Next Steps

To move from this educational bridge toward faithfulness:

1. Implement an 8-dot background fetch sequencer and shift registers.
2. Add OAM + sprite evaluation + sprite/background priority resolve.
3. Introduce mapper-controlled mirroring.
4. Validate against established NES test ROM suites with pass/fail logs.

---

## 9. Reading Strategy for This Codebase

Follow this order when studying:

1. `hdl/nes_fpga_top.sv` (integration and signal ownership)
2. `hdl/nes_cpu_map.sv` (address decode and CPU-visible behavior)
3. `hdl/nes_ppu_regs.sv` (register semantics)
4. `hdl/nes_vga_bg_test.sv` (pixel reconstruction)
5. `doc/NES_BACKGROUND_PIPELINE_ACADEMIC_NOTES.md` (formal derivations)

This gives a clean progression from architecture to implementation details.
