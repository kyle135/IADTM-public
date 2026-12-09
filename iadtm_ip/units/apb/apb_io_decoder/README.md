# apb_io_decoder

**Unit path:** `iadtm_ip/units/apb/apb_io_decoder`

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../ISSUES.md).

APB address decoder / response mux for the board I/O peripheral set: 7-segment
display, PS/2 controller, and VGA. Sits between a single upstream APB master
port and three named slave ports — decodes the master address into a
per-slave select, forwards a locally-based (base-subtracted) address plus the
rest of the control/write-data phase to whichever slave is selected, and muxes
the selected slave's `PRDATA`/`PREADY`/`PSLVERR` back to the master. Purely
combinational (APB's address and data phases coincide, so no data-phase latch
is needed, unlike an AHB decoder).

## HDL Files

| File | Module | Notes |
|------|--------|-------|
| `hdl/apb_io_decoder.sv` | `apb_io_decoder` | Combinational address decode + response mux |

## Default Memory Map

| Region | Base | Mask | Window | Slave |
|--------|------|------|--------|-------|
| `SEG` | `$2000` | `$FF00` | 256 B | [`apb_seven_segment`](../apb_seven_segment/README.md) |
| `PS2` | `$2100` | `$FF00` | 256 B | [`apb_ps2_controller`](../apb_ps2_controller/README.md) |
| `VGA` | `$2200` | `$FF00` | 256 B | [`apb_vga`](../apb_vga/README.md) (only `ID`/`STATUS`/`CONTROL`/`BGCOLOR`; the framebuffer window is unreachable from this compact map) |

All three are configurable via the `*_BASE`/`*_MASK` parameters. Defaults are
sized for a 16-bit CPU address bus (e.g. a 6502) sharing this decoder with
RAM/ROM elsewhere in the map.

## Parameters

| Name | Default | Description |
|------|---------|--------------|
| `A` | 16 | Shared APB address bus width (bits) |
| `D` | 32 | Shared APB data bus width (bits) |
| `SEG_BASE` / `SEG_MASK` | `$2000` / `$FF00` | seven_segment decode |
| `PS2_BASE` / `PS2_MASK` | `$2100` / `$FF00` | ps2_controller decode |
| `VGA_BASE` / `VGA_MASK` | `$2200` / `$FF00` | vga decode |

## Port Map

| Port | Dir | Width | Description |
|------|-----|-------|--------------|
| `i_psel`/`i_penable`/`i_pwrite`/`i_paddr`/`i_pprot`/`i_pwdata`/`i_pstrb` | in | — | Master-facing APB port |
| `o_pready`/`o_prdata`/`o_pslverr` | out | — | Master-facing response, muxed from the selected slave |
| `o_paddr` | out | — | Base-subtracted local address for whichever slave is selected |
| `o_pprot`/`o_penable`/`o_pwrite`/`o_pwdata`/`o_pstrb` | out | — | Forwarded identically to all three slaves |
| `s0_psel` / `s0_prdata` / `s0_pready` / `s0_pslverr` | — | — | seven_segment slave port |
| `s1_psel` / `s1_prdata` / `s1_pready` / `s1_pslverr` | — | — | ps2_controller slave port |
| `s2_psel` / `s2_prdata` / `s2_pready` / `s2_pslverr` | — | — | vga slave port |

Each downstream peripheral is instantiated with `O=1`/`I=0` and receives its
`s*_psel` output directly as `i_pselx`.

## Verification

`hvl/apb_io_decoder_tb.sv` checks the decode of each window, unmapped accesses (PREADY high, PSLVERR only while selected), the response mux and the forwarded signals with the region base removed (`make verilator_all`, passes in Verilator 5.48).


## Revision History

| Date | Commit | Author | Notes |
|------|--------|--------|-------|
| 2026-09-06 | `34bb436b` | Kyle D. Gilsdorf | Initial 3-slave APB decoder for the basys2 `io_demo` peripheral set |
| 2026-12-08 | _pending_ | Kyle D. Gilsdorf | Bench passes in Questa 2021.1 (`VER-061`): `randomize_slaves` used `3'($urandom())`, which Questa with `+acc` gives X/Z bits for inside an automatic task (fatal "zero action code" at time 0); it now uses `$urandom_range(0, 7)`, and T5's address casts a wrapper, `urand()`. `make questa_all` and `make verilator_all` pass. |
