# Sipeed TANG SDRAM V1.1

**Unit path:** `iadtm_ip/units/peripheral/tang_sdram`

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../ISSUES.md).

## Overview

`hdl/tang_sdram.sv` drives the Sipeed TANG SDRAM V1.1, a 64 MB SDR SDRAM module on a
2x20 header. It wraps the shared
[`sdram_512m16_controller`](../sdram/README.md) and names each SDRAM-side port after a
pin on the module's header P1, so a board top connects the header one port per pin.
The header map is in [`doc/tang_sdram_pinout.md`](doc/tang_sdram_pinout.md).

The module holds two 256 Mbit x16 dies on one data bus, with one chip select and no CKE
pin. The controller addresses it as one 512 Mbit x16 part, with column bit A9 selecting
the die, and the wrapper leaves the controller's CKE output unconnected.

The module is **not** compatible with the MiSTer SDRAM V3.0 board, although the footprint
is the same: pins 29 and 30 are LDQM and UDQM on the TANG module, but not connected and
GND on the MiSTer board. See the pinout notes.

## Interface

| Group | Ports | Notes |
|-------|-------|-------|
| Clock, reset | `i_clk`, `i_rst_n` | One clock. Reset is synchronous and active low. |
| Command | `i_cmd_valid`, `i_cmd_write`, `i_cmd_addr[24:0]`, `i_cmd_wdata`, `i_cmd_wstrb`, `i_cmd_len`, `o_cmd_ready`, `o_wr_beat` | A command is taken when `i_cmd_valid` and `o_cmd_ready` are both high. The address counts halfwords: bank `[24:23]`, row `[22:10]`, column `[9:0]`. |
| Response | `o_rsp_valid`, `o_rsp_rdata`, `o_rd_valid`, `o_rd_beat`, `o_rd_data`, `o_init_done`, `o_busy` | `o_rsp_valid` pulses once when a read or write finishes. |
| Header P1 | `o_sdram_clk`, `o_sdram_cs0_n`, `o_sdram_ras_n`, `o_sdram_cas_n`, `o_sdram_we_n`, `o_sdram_ldm`, `o_sdram_udm`, `o_sdram_ba[1:0]`, `o_sdram_a[12:0]`, `io_sdram_d[15:0]` | See the pinout notes for pin numbers. |

The parameters are `CLK_HZ` (default 50 MHz, a whole number of MHz), `CAS_LAT` (2 or 3),
`BURST_LEN` (1, 2, 4 or 8) and `READ_BURSTS` (1, 2 or 4). Bursts and chained reads work as
described in the header of `sdram_256m16_controller.sv`.

`o_sdram_clk` is the controller clock inverted. Above about 50 MHz, forward a
phase-shifted PLL clock or a DDR output register instead, and constrain it.

## Files

| Path | Contents |
|------|----------|
| `hdl/tang_sdram.sv` | The wrapper |
| `hvl/tang_sdram_tb.sv` | Directed bench |
| `inc/tang_sdram_filelist.mk` | RTL file list. It includes `peripheral/sdram/inc/sdram_filelist.mk` for the controller. |
| `doc/tang_sdram_pinout.md` | Header P1 pin table, port mapping and MiSTer notes |
| `doc/media/tang_sdram_vs_mister_sdram.jpg` | Sipeed's drawing comparing the TANG and MiSTer headers |

## Verification

`make verilator_all` runs `hvl/tang_sdram_tb.sv` against `sdram_model`, the behavioral
SDRAM with protocol and timing checks from the
[GX150 board benches](../../../../iadtm_fpga/altera/cyclone_iv/qmtech_ep4cgx150/README.md),
at 50 MHz, CAS 2 and `BURST_LEN` 1. It checks 14 things: initialization; the first and last
halfword; one word in each bank; that two addresses differing only in A9 hold separate
data and drive A9 on the column command, with auto-precharge set; that byte-masked writes
change only their byte and drive LDM/UDM; that data survives 40 us of refresh; and that the
model saw no protocol or timing violation. On 2026-11-27 all 14 passed with Verilator 5.052,
and `verilator --lint-only -Wall` on the wrapper and controller gave no warnings.

The bench covers the wrapper's wiring and BL1 accesses only. Burst lengths, CAS 3 and
chained reads are covered by the GX150 benches (`make hvl_check`), which test
`sdram_512m16_controller` directly.

## Known Issues / TODO

- The A9 die select has not run on hardware (`BUG-023`).
- The pinout is taken from Sipeed's drawing and has not been checked with a meter
  (`HW-033`).
- No board in the repository instantiates `tang_sdram` yet. The QMTECH EP4CGX150 drives
  the same module through `apb_sdram` with `SD_512M16`.

## Revision History

| Rev | Date | Change |
|-----|------|--------|
| 1.00 | 2026-11-27 | New unit: `tang_sdram` wrapper over `sdram_512m16_controller`, directed bench, header pinout. The comparison drawing moved here from `iadtm_fpga/doc/PMOD/TANG_SDRAM_diff.jpg`. (`KYLE_001`) |
