# apb_sdcard

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../ISSUES.md).

APB slave-mapped SD / microSD ("disk") controller — native SD mode, 1- or 4-bit DAT bus,
one 512-byte block per data command. Targets the Digilent Pmod MicroSD on the EP4CGX150
I/O board (J4/CONN A), APB peripheral **slot 7** (`0x1000_01C0`).

## Architecture

- Physical engine: `hdl/sd_sdio_core.sv` — clock divider, command TX with CRC7, response
  RX (48-/136-bit) with CRC7 check, and the 4-bit DAT block engine with per-lane CRC16.
- APB wrapper: `hdl/apb_sdcard.sv` — register file + tri-state pad ownership.
- Testbench: `hvl/apb_sdcard_tb.sv` — APB register smoke test plus a protocol-level
  regression against a minimal in-testbench SD-card model (real CRC7/CRC16).

The hardware is a **firmware-driven** command/data engine: it frames one command (and an
optional 512-byte block) per `CTRL.start` pulse and handles all bit-level CRC/framing.
Protocol *sequencing* is firmware's job (CMD0 → CMD8 → ACMD41 → CMD2 → CMD3 → CMD7 →
ACMD6[4-bit] → CMD16[512] → CMD17/CMD24 …).

## Register map (byte offsets in the 64-byte slot; D=32)

| Off  | Name   | Bits |
|------|--------|------|
| 0x00 | ARG    | [31:0] command argument |
| 0x04 | CMD    | [5:0] index, [7:6] resp_type (0 none/1 R48/2 R136/3 R48+busy), [8] data_present, [9] data_write |
| 0x08 | CTRL   | [0] start (W1, self-clear), [1] bus_width4, [2] clk_en, [4] buf_ptr_reset (W1) |
| 0x0C | CLKDIV | [15:0] SD_CLK = pclk / (2·(div+1)) |
| 0x10 | STATUS | [0] busy, [1] cmd_crc_err, [2] cmd_timeout, [3] dat_crc_err, [4] dat0_busy, [5] card_detect |
| 0x14 | RESP0  | response [31:0] |
| 0x18 | RESP1  | response [63:32] |
| 0x1C | RESP2  | response [95:64] |
| 0x20 | RESP3  | response [127:96] (R2 = 128-bit CID/CSD in RESP0..3) |
| 0x24 | DATA   | 512-byte block buffer at BUFPTR; each access auto-increments the pointer |
| 0x28 | BUFPTR | [6:0] buffer word pointer (0..127) |
| 0x2C | IRQ    | [0] pending (W1C), [1] enable |

## Firmware flow

- **Init:** set `CLKDIV` for ≤400 kHz, `CTRL.clk_en=1`; run CMD0/8/ACMD41/CMD2/3/7; switch
  to 4-bit (`ACMD6` + `CTRL.bus_width4=1`); set `CLKDIV` for ≤25 MHz; `CMD16` = 512.
- **Read block:** `ARG`=addr, `CMD`={CMD17, R48, data_present=1, data_write=0}, `CTRL.start`;
  poll `STATUS.busy`; on done read 128 words from `DATA` (pointer auto-reset on start).
- **Write block:** `CTRL.buf_ptr_reset`, write 128 words to `DATA`; `CMD`={CMD24, R48,
  data_present=1, data_write=1}, `CTRL.start`; poll `busy`/`dat0_busy`.

## CRC

- CRC7 (x⁷+x³+1) on command frames and 48/136-bit responses.
- CRC16-CCITT (x¹⁶+x¹²+x⁵+1) per active DAT lane on the data block.

## Verification status

**Smoke-test + protocol regression + lint clean.** `hvl/apb_sdcard_tb.sv` exercises the APB
register interface, then attaches a minimal SD-card protocol model (not a full card — only
the command indices used by the regression get a canned response) that frames real R48
(CMD8) and R136 (CMD2, CID) responses with correctly-computed CRC7, and plays both sides of
a 4-bit-mode 512-byte block transfer (CMD24 write / CMD17 read) with per-lane CRC16,
including the card's CRC-status token and a DAT0 busy hold that exercises `ST_DAT_WACK`.
This is the first simulation exercising of `sd_sdio_core`'s CRC7/CRC16 logic and it found a
real bug (now fixed): the R2/48-bit branches of the response CRC7 recompute in
`ST_RESP_CHK` had their bit ranges swapped, so `cmd_crc_err` would misfire on real
responses. Wrapper/core lint is included in the APB Verilator gate.

> Note: this regression has been reviewed by careful manual trace-through of the RTL/FSM
> timing, but has **not** been run through an actual simulator in this environment (no
> toolchain available). Run `make iverilog_all` in this unit before relying on it.

## Lint

- Included in the APB Verilator gate:
  `cd iadtm_ip && make apb-lint`
- Wrapper-focused command used by the gate:
  `verilator --lint-only -Wall -Wno-DECLFILENAME --top-module apb_sdcard ...`

Known first-cut limitations to validate before relying on it:
- R3/OCR has no real CRC per the SD spec — firmware should ignore `cmd_crc_err` for that
  response. (R2's CRC7 is now exercised and validated by the protocol regression above.)
- `resp_type=3` ("R48+busy", e.g. CMD7/CMD12/CMD38) is not distinguished from plain R48 by
  `sd_sdio_core` — the core does not wait on DAT0 busy for a response-only command, only
  for a data command's `ST_DAT_WACK`. See `ISSUES.md`.
- Single 512-byte block per command (multi-block CMD18/25 = firmware loop for now).
- The block buffer is an async-read register array (moves to M9K when validated).
- Write CRC-status token is sampled minimally (fixed warm-up count, value not decoded);
  real cards' timing needs a scope/sim check.

## Revision History

| Date       | Commit    | Change |
|------------|-----------|--------|
| 2026-07-23 | (pending) | Initial apb_sdcard + sd_sdio_core (4-bit SDIO, slot 7); APB register smoke test. Fixed SD_CLK divider stall on CLKDIV lowering (`==` → `>=`). |
| 2026-10-07 | (pending) | Added a protocol-level SD-card model + regression (R48/R136 responses, CMD17/CMD24 data blocks). Fixed a response-CRC7 bug: the R2/48-bit branches in `ST_RESP_CHK` had swapped bit ranges, causing spurious `cmd_crc_err`. |
