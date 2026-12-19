# Peripheral SDRAM

**Unit path:** `iadtm_ip/units/peripheral/sdram`

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../ISSUES.md).

## Overview

SDR SDRAM controller engines (x16 parts). Each takes one command at a time on a
valid/ready command interface and pulses a response on completion, with JEDEC
initialization, periodic AUTO REFRESH, and READ/WRITE with auto-precharge.
[`apb_sdram`](../../apb/apb_sdram/README.md) selects one by parameter, and
`inc/sdram_filelist.mk` lists all three:

| Module | Part | Address | Bursts | Selected in `apb_sdram` by |
|--------|------|---------|--------|----------------------------|
| `hdl/sdram_hy57v641620_controller.sv` | HY57V641620, 64 Mbit (8 MB), A[11:0] | 22 of 24 bits | No | default |
| `hdl/sdram_256m16_controller.sv` | 256 Mbit (32 MB), A[12:0], 9 column bits | 24 bits | `BURST_LEN` 1, 2, 4, 8; `READ_BURSTS` 1, 2, 4 | `SD_256M16` |
| `hdl/sdram_512m16_controller.sv` | 512 Mbit (64 MB), A[12:0], 10 column bits (TANG SDRAM V1.1 dual-die, A9 = die select) | 25 bits | `BURST_LEN` 1, 2, 4, 8; `READ_BURSTS` 1, 2, 4 | `SD_512M16` |

`sdram_hy57v641620_controller` is a minimal engine with no burst ports. Its mode register
sets burst length 1 and `CAS_LATENCY` (2 or 3), and every command gap (tRP, tRC, tRCD,
tRAS, tWR + tRP, tMRD) is worked out from `CLK_HZ` and the `T_*_NS` / `T_WR_CYC`
parameters, whose defaults (20, 20, 70, 49 ns; 2 clocks) are conservative for the
HY57V641620 family. Read data is captured `CAS_LATENCY` clocks after the READ is on the
pins, plus `RD_CAP_CYC` (default 0) for boards whose clock forwarding or flight time
delays it; `o_sd_clk` is `i_clk`, so above about 50 MHz forward a phase-shifted clock and
set `RD_CAP_CYC`. The 256m16 and
512m16 engines share one FSM and differ only in `COL_BITS` and the address width, so
change them together. They add `i_cmd_len`, `o_wr_beat` and the `o_rd_valid` /
`o_rd_beat` / `o_rd_data` beat stream for bursts (see the `sdram_256m16_controller.sv`
header). `READ_BURSTS` (default 1, `FEAT-043`) lets one read chain that many bursts from
one ACTIVE: each later burst is a READ in the open row `BURST_LEN` clocks after the one
before, so the data runs on without a gap, and the last READ auto-precharges. A read of
up to `BURST_LEN x READ_BURSTS` halfwords starts on a `BURST_LEN`-aligned column and
wraps within its aligned block; writes are still one burst. The GX150 builds SDRAM #1
with `BURST_LEN = 2` and `READ_BURSTS = 4`, so a 16-byte cache line is one chained
read. Both came from the Cyclone IV GX150 board, which builds them from here
(`FEAT-034`). The GX150 board directory also keeps its own, different
`sdram_hy57v641620_controller.sv`.

[`tang_sdram`](../tang_sdram/README.md) wraps `sdram_512m16_controller` with ports named
after the TANG SDRAM V1.1 header pins.

## Verification

- `hvl/sdram_hy57v641620_controller_tb.sv`: the HY57V641620 engine in two configurations
  (CAS 2 with one-clock timings; CAS 3, `RD_CAP_CYC` 1 and multi-clock tRCD/tRP/tRC/tRAS),
  each against a strict SDRAM model that checks the mode word, writes every burst beat the
  mode asks for, drives read data for only the CAS-latency clock, and checks the command
  gaps. Tests: init, word write/read on two banks, byte mask, the next column left alone,
  ready/idle, and 400 random operations against a reference memory. `make verilator_all`
  (24 checks, 12 per configuration; all pass in Verilator and Questa, 2026-12-08).
- 256m16 and 512m16 engines: a WRITE/READ round trip through each in the `apb_sdram` unit
  bench (`make verilator_all` in `units/apb/apb_sdram`). The full checks run in the
  [GX150 board benches](../../../../iadtm_fpga/altera/cyclone_iv/qmtech_ep4cgx150/README.md)
  against a behavioral SDRAM with protocol and timing checks: `make hvl_check` covers
  BURST_LEN 1, 2, 4 and 8, CAS 3, chained reads (BURST_LEN 2 x READ_BURSTS 4 and
  BURST_LEN 1 x READ_BURSTS 2 and 4, both engines: in order, one ACTIVE, wrapping, random
  lengths), addressing and random
  traffic, and
  `make sdram_refresh_check` covers the refresh interval.
- Lint: `cd iadtm_ip && make apb-lint` lints both engines at BURST_LEN 1 and 8.

## Known Issues / TODO

- The 512m16 engine's dual-die A9 mapping follows the Sipeed reference and the module
  pinout; it has not run on hardware yet (`HW-033`).
