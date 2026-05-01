# VGA

**Unit path:** `iadtm_ip/units/display/vga`

## Overview

VGA display controller. Contains a VGA sync counter module and a pixel RAM, plus a UVM
testbench package with a BMP sequence item. The core `vga_controller` and `vga_syn_counters`
modules are skeleton/incomplete; `vga_pixel_ram` has a port list but no body.

---

## HDL Files

| File | Module | Status | Notes |
|------|--------|--------|-------|
| `hdl/vga_controller.sv` | `vga_controller` | **Empty skeleton** | Empty parameter/port lists and no body |
| `hdl/vga_syn_counters.sv` | — | **Incomplete** | Declares `HCount`/`VCount` registers but has no module wrapper or sync logic |
| `hdl/vga_pixel_ram.sv` | `vga_pixel_ram` | **Skeleton** | Port list present (640×480 default), empty body |

---

## Module: `vga_pixel_ram` (partial)

| Parameter | Default | Description |
|-----------|---------|-------------|
| `MAX_WIDTH` | 640 | Frame width in pixels |
| `MAX_HEIGHT` | 480 | Frame height in pixels |

Ports: `clk`, `rstn` (global); read/write address, data, enable signals (not yet declared).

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

## Known Issues / TODO

- [ ] **`vga_controller.sv`**: Implement parameter list, port list, and instantiate `vga_syn_counters` + `vga_pixel_ram`.
- [ ] **`vga_syn_counters.sv`**: Wrap in a proper module declaration; implement H/V counter logic with sync pulse generation.
- [ ] **`vga_pixel_ram.sv`**: Complete port list and implement dual-port RAM body.
- [ ] Verify `bit_map_sequence_item.svh` integrates correctly with the rest of the UVM environment.
- [ ] Decide on pixel clock source: PLL or direct? Add documentation.
