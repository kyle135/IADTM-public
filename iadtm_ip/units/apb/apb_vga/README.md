# apb_vga

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../ISSUES.md).

APB memory-mapped VGA wrapper that reuses the shared display core in
`units/display/vga`.

## Overview

- Protocol wrapper: `hdl/apb_vga.sv`
- Shared VGA core: `units/display/vga/hdl/vga_controller.sv`
- Framebuffer write model: APB writes into address window starting at `0x1000`

## Register map

- `0x0000`: ID register (`0x56474150`, ASCII "VGAP")
- `0x0004`: STATUS register (`{last_fb_wr_addr, bg_force_en, fb_write_en}`)
- `0x0008`: CONTROL register (`bit0=fb_write_en`, `bit1=bg_force_en`)
- `0x000C`: BG_COLOR register (`{2'b0, R[9:0], G[9:0], B[9:0]}`)
- `0x1000+`: framebuffer window (`word address = (addr - 0x1000) >> 2`)

The `0x1000+` aperture is write-only: the unit keeps no copy of the pixels, so reads
return 0. A framebuffer write is dropped while `fb_write_en` is 0. Reads of unmapped
addresses, and writes to unmapped addresses or the ID register, answer with PSLVERR.

## Verification

Run:

```bash
make verilator_all
```

`hvl/apb_vga_tb.sv` checks the ID register, CONTROL and BG_COLOR readback, a
framebuffer read returning 0, STATUS's last framebuffer write word, a framebuffer
write dropped while `fb_write_en` is 0, and PSLVERR at an unmapped address (14
checks, all passing under Verilator 5.052).
