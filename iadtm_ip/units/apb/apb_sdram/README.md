# APB SDRAM

**Unit path:** `iadtm_ip/units/apb/apb_sdram`

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../ISSUES.md).

## Overview

APB-connected SDRAM controller: an APB register front-end wrapping the
`peripheral/sdram` HY57V641620 SDR SDRAM controller core. The RTL is complete with a
full register map and now has a synthesis-ready Makefile (`LIBRELANE_TOP := apb_sdram`,
pulling in the `peripheral/sdram` filelist) plus a unit-level APB smoke testbench.

## Register Map

Byte offsets in the APB address window (`D` = 32):

| Off | Name | Bits | Description |
|-----|------|------|-------------|
| 0x00 | ID | [31:0] RO | Fixed `0x5344_524D` ("SDRM") identification value. |
| 0x04 | STATUS | [0] init_done, [1] busy, [2] rsp_valid, [3] cmd_pending | Read-only. `init_done`/`busy` are the controller's live status, synchronized into the APB clock domain when `SD_ASYNC=1`. `rsp_valid` latches on command completion and self-clears on the next read of `STATUS` or `RDATA`. |
| 0x08 | CTRL | [0] start (W1, self-clear via `cmd_pending`), [1] write(1)/read(0) | Writing bit 0 launches a transaction using the current `ADDR`/`WDATA`/`WSTRB` contents; ignored while a command is already pending. Bit 1 selects the transaction direction and is latched on the same write as the start pulse. |
| 0x0C | ADDR | [24:0] R/W | SDRAM halfword address (24-bit used by the 32 MB parts; full 25 bits used by the 64 MB dual-die part). Any nonzero byte strobe updates it. |
| 0x10 | WDATA | [15:0] R/W | Write data for the next write command. |
| 0x14 | WSTRB | [1:0] R/W | Byte enables for the next write command; update is gated on `i_pstrb[0]`. |
| 0x18 | RDATA | [15:0] RO | Data returned by the last completed read command. |

Any other address returns `PSLVERR` on access.

### Command Lifecycle

1. Firmware sets `ADDR` (and, for writes, `WDATA`/`WSTRB`), then writes `CTRL` with
   `start=1` and the desired `write` direction in the same access.
2. `STATUS.cmd_pending` goes high immediately; the command is latched and issued to the
   controller once it reaches its idle state (deferred automatically past power-up
   initialization or any in-flight refresh).
3. `STATUS.cmd_pending` clears and `STATUS.rsp_valid` sets when the controller reports
   completion; for reads, `RDATA` holds the returned word at that point.
4. A second `start` write is ignored while `cmd_pending` is still set.

### Clock-Domain Modes (`SD_ASYNC`)

- `SD_ASYNC=0` (default): the controller shares `i_pclk` with the APB register file;
  `i_sdclk` is unused.
- `SD_ASYNC=1`: the controller runs on `i_sdclk` (its own clock domain, e.g. a slower
  board-level SDRAM clock). A toggle-handshake crossing carries the start request into
  the controller domain and the completion/read-data back into the APB domain; `ADDR`/
  `WDATA`/`WSTRB` are multi-cycle-path payloads that must stay stable across the crossing
  (guaranteed here because they only change via APB writes gated by `cmd_pending`).

## Verification

- HVL regression: `hvl/apb_sdram_tb.sv`. Covers reset defaults, APB register read/write
  plumbing (including `pstrb` gating), `STATUS.cmd_pending` on an accepted start, and
  `PSLVERR` on an invalid register offset.
- Protocol-level regression: a minimal DQ-bus model (captures the word driven on a write
  command pulse, replays it on a subsequent read command pulse) closes the loop on a real
  APB WRITE then READ through the command interface, checking `STATUS.rsp_valid` and the
  `RDATA` readback end to end.
- CDC regression: a second DUT instance with `SD_ASYNC=1` runs its SDRAM controller on a
  separate, non-integer-ratio clock domain and repeats the WRITE/READ round trip,
  exercising the toggle-handshake crossing in both directions.
- Fast local sim: `cd iadtm_ip/units/apb/apb_sdram && make verilator_all`.

## Lint

- Included in the APB Verilator gate:
	`cd iadtm_ip && make apb-lint`
- Wrapper-focused command used by the gate:
	`verilator --lint-only -Wall -Wno-DECLFILENAME --top-module apb_sdram ...`

## Known Issues / TODO

- The `SD_256M16`/`SD_512M16` engine options instantiate `sdram_256m16_controller` /
  `sdram_512m16_controller`, which do not yet exist under `peripheral/sdram/hdl/`; only
  the default HY57V641620 engine is currently buildable.
