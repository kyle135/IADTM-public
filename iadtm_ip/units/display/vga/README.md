# VGA

**Unit path:** `iadtm_ip/units/display/vga`

## Overview

VGA display controller. Contains a VGA sync counter module and a pixel RAM, plus a UVM
testbench package with a BMP sequence item. Core RTL is now implemented for
`vga_controller`, `vga_syn_counters`, and `vga_pixel_ram`.

---

## HDL Files

| File | Module | Status | Notes |
|------|--------|--------|-------|
| `hdl/vga_controller.sv` | `vga_controller` | **Implemented** | Instantiates sync counters + framebuffer RAM, outputs timed VGA signals |
| `hdl/vga_syn_counters.sv` | `vga_syn_counters` | **Implemented** | H/V counters with sync, blanking, and active-video outputs |
| `hdl/vga_pixel_ram.sv` | `vga_pixel_ram` | **Implemented** | Dual-port pixel RAM with write port and registered read port |

---

## Module: `vga_pixel_ram`

| Parameter | Default | Description |
|-----------|---------|-------------|
| `MAX_WIDTH` | 640 | Frame width in pixels |
| `MAX_HEIGHT` | 480 | Frame height in pixels |

Ports: `clk`, `rstn`, `wr_en`, `wr_addr`, `wr_data`, `rd_addr`, `rd_data`.

---

## Intended VGA Timing (640×480 @ 60 Hz)

| Parameter | Value |
|-----------|-------|
| Pixel clock | 25.175 MHz |
| H total | 800 pixels |
| H sync pulse | 96 pixels |
| H back porch | 48 pixels |
| H active | 640 pixels |
| V total | 525 lines |
| V sync pulse | 2 lines |
| V back porch | 33 lines |
| V active | 480 lines |

---

## Verification

| File | Status | Notes |
|------|--------|-------|
| `hvl/sequence_items/bit_map_sequence_item.svh` | **Fixed** | UVM sequence item for BMP headers; rewritten with correct fields, `ifndef` guard, 8+ constraints, `do_copy`/`do_compare`/`convert2string` |
| `hvl/vga_hvl_pkg.sv` | Present | UVM package for VGA verification environment |
| `hvl/vga_tb.sv` | Present (state unknown) | Top-level VGA testbench |

---

## Pixel Clock Source Strategy

`vga_controller` accepts an external `clk` input — it does **not** instantiate a PLL.
The correct pixel clock must be generated upstream and routed in:

| Resolution | Refresh | Required pixel clock | FPGA strategy |
|------------|---------|----------------------|---------------|
| 640×480    | 60 Hz   | **25.175 MHz**       | Xilinx MMCM/PLL: use `CLKOUT0` with `CLKFBOUT_MULT=20`, `CLKOUT0_DIVIDE=40` off a 50 MHz ref (exact: 25.000 MHz; ≈0.7% error — within monitor tolerance) |
| 800×600    | 60 Hz   | **40.000 MHz**       | PLL divide of 100 MHz ref ÷ 2.5 — use MMCM fractional divider |
| 1024×768   | 60 Hz   | **65.000 MHz**       | PLL: 650 MHz VCO ÷ 10 off 100 MHz ref |

**Decision (IADTM boards):**
- **Xilinx XC7K70T** (Kintex-7): Use `MMCME2_BASE` or `PLLE2_BASE`; feed 200 MHz system clock, configure for 25.175 MHz pixel clock output. Connect `CLKOUT0` → `vga_controller.clk`.
- **Altera EP4CGX75** (Cyclone IV GX): Use Altera PLL (`altpll`); configure for 25.175 MHz output. Connect PLL `c0` → `vga_controller.clk`.

A PLL wrapper for each board target is to be instantiated at the top level, not inside `vga_controller`, so the controller stays board-agnostic.

---

## Known Issues / TODO

- [x] **`vga_controller.sv`**: Parameter/port list and submodule integration completed.
- [x] **`vga_syn_counters.sv`**: Module wrapper and H/V timing logic implemented.
- [x] **`vga_pixel_ram.sv`**: Dual-port RAM body implemented.
- [ ] Add dedicated controller-level testbench coverage for framebuffer path.
- [ ] Verify `bit_map_sequence_item.svh` integrates correctly with the rest of the UVM environment.
- [x] Pixel clock source strategy documented above.
