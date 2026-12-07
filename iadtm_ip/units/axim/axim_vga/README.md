# axim_vga

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../ISSUES.md).

AXI memory-mapped VGA wrapper that reuses the shared display core in
`units/display/vga`.

## Overview

- Protocol wrapper: `hdl/axim_vga.sv`
- Shared VGA core: `units/display/vga/hdl/vga_controller.sv`
- Framebuffer write model: AXI writes into address window starting at `0x1000`

## Register map

- `0x0000`: ID register (`0x56474158`, ASCII "VGAX")
- `0x0008`: STATUS register (`{last_fb_wr_addr, bg_force_en, fb_write_en}`)
- `0x0010`: CONTROL register (`bit0=fb_write_en`, `bit1=bg_force_en`)
- `0x0014`: BG_COLOR register (`{2'b0, R[9:0], G[9:0], B[9:0]}`)
- `0x1000+`: framebuffer window (`word address = (addr - 0x1000) >> 2`)

Framebuffer reads are supported from the `0x1000+` aperture.

## AXI behaviour

- AXI4 slave with bursts (no IDs): INCR and WRAP bursts both step the address (WRAP is
  not wrapped); a FIXED burst (or the reserved type) is carried out at one address and
  answered with `SLVERR`.
- One write and one read in flight; `AWREADY` is low while a write burst or its B is
  pending, `ARREADY` while a read burst is being returned.
- A framebuffer beat writes the whole 30-bit pixel when `WSTRB[0]` is set and
  `CONTROL.fb_write_en` is 1. With `WSTRB[0]` low or writes disabled the beat is not
  written and the burst ends with `SLVERR`, as do writes to `ID`, `STATUS` or an
  unmapped address.
- `BG_COLOR` honours every `WSTRB` bit; `CONTROL` takes byte 0.

## Verification

Run:

```bash
make verilator_all
```

Smoke test: `hvl/axim_vga_tb.sv`.

## Known Issues / TODO

- **Default memory size.** At the defaults (640x480, 30-bit pixels) the framebuffer in
  `vga_pixel_ram` and the AXI readback copy in `axim_vga` are 9.2 Mbit each, 600 RAMB36 in
  total. That is more than any installed 7-series part holds, so `make xilinx_synth` targets
  the `xcu50`; Quartus does not check memory capacity during synthesis, but the EP4CE6 has
  270 Kbit. Smaller `MAX_WIDTH` / `MAX_HEIGHT`, dropping the readback copy, or external memory
  would bring it within reach of the usual targets.
