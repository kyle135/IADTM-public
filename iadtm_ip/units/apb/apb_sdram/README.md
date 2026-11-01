# APB SDRAM

**Unit path:** `iadtm_ip/units/apb/apb_sdram`

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../ISSUES.md).

## Overview

APB-connected SDRAM controller: an APB register front-end wrapping one of the
[`peripheral/sdram`](../../peripheral/sdram/README.md) SDR SDRAM controller engines,
chosen by parameter: `sdram_hy57v641620_controller` (default), `sdram_256m16_controller`
(`SD_256M16`) or `sdram_512m16_controller` (`SD_512M16`). The RTL is complete with a
full register map and has a synthesis-ready Makefile (`LIBRELANE_TOP := apb_sdram`,
pulling in the `peripheral/sdram` filelist, with `LIBRELANE_SLANG_OPTS :=
--best-effort-hierarchy` because yosys-slang cannot inline the `io_sd_dq` inout
connection) plus a unit-level APB testbench.

With `SD_256M16` or `SD_512M16` (the Cyclone IV GX150 board's engines), `BURST_LEN` = 2, 4
or 8 moves up to that many words per command in one SDRAM burst; `BURST_LEN = 1`, the
default and the only value the single-word HY57V641620 engine takes, is the single-word
register file exactly.

`MEM_PORT = 1` adds a halfword command port for a CPU main-memory path that shares the engine
with the registers (the GX150 board maps SDRAM #2 into the CPU address space with it); see
Memory Port below. `MEM_PORT = 0`, the default, is the register file alone.

## Register Map

Byte offsets in the APB address window (`D` = 32):

| Off | Name | Bits | Description |
|-----|------|------|-------------|
| 0x00 | ID | [31:0] RO | Fixed `0x5344_524D` ("SDRM") identification value. |
| 0x04 | STATUS | [0] init_done, [1] busy, [2] rsp_valid, [3] cmd_pending; `BURST_LEN` > 1: [4] WBUF_FULL, [5] RBUF_EMPTY, [11:8] WCOUNT, [15:12] RLEFT | Read-only. `init_done`/`busy` are the controller's live status, synchronized into the APB clock domain when `SD_ASYNC=1`. `rsp_valid` latches on command completion and self-clears on the next read of `STATUS` or `RDATA`; a completion in the same cycle as that read stays set. WCOUNT is the number of words written to `WDATA` since the last start (WBUF_FULL when it reaches `BURST_LEN`); RLEFT is the number of words of the last read burst not yet read from `RDATA` (RBUF_EMPTY at 0). |
| 0x08 | CTRL | [0] start (W1, self-clear via `cmd_pending`), [1] write(1)/read(0); `BURST_LEN` > 1: [3:2] LEN_LOG2 | Writing bit 0 launches a transaction using the current `ADDR`/`WDATA`/`WSTRB` contents; ignored while a command is already pending. Bit 1 selects the transaction direction and LEN_LOG2 the length, 2^LEN_LOG2 words (stored clamped to `log2(BURST_LEN)`); both are latched on the same write as the start pulse. |
| 0x0C | ADDR | [24:0] R/W | SDRAM halfword address (24-bit used by the 32 MB parts; full 25 bits used by the 64 MB dual-die part). Any nonzero byte strobe updates it. |
| 0x10 | WDATA | [15:0] R/W | Write data. Each write pushes a word into a buffer of the last `BURST_LEN` words; a write command of L words writes the last L pushed, oldest first, to `ADDR`, `ADDR`+1, ... Reads back the newest word. With L = 1 this is the single write-data register. |
| 0x14 | WSTRB | [1:0] R/W | Byte enables for the next write command (every word of a burst); update is gated on `i_pstrb[0]`. |
| 0x18 | RDATA | [15:0] RO | Data of the last completed read: each read returns the next word of the burst, and the last word repeats once all are read. With L = 1 it is the single read-data register. |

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

A burst (`BURST_LEN` > 1): write `ADDR`, `WSTRB` and the L words to `WDATA`, then `CTRL`
= `LEN_LOG2 << 2 | 3`; or write `ADDR` and `CTRL` = `LEN_LOG2 << 2 | 1`, wait for completion
and read `RDATA` L times. The SDRAM burst covers the `BURST_LEN`-aligned block of words that
holds `ADDR`, starting at `ADDR` and wrapping within the block, so keep `ADDR` a multiple of
L for L consecutive words.

### Clock-Domain Modes (`SD_ASYNC`)

- `SD_ASYNC=0` (default): the controller shares `i_pclk` with the APB register file;
  `i_sdclk` is unused.
- `SD_ASYNC=1`: the controller runs on `i_sdclk` (its own clock domain, e.g. a slower
  board-level SDRAM clock). A toggle-handshake crossing carries the start request into
  the controller domain and the completion/read-data back into the APB domain. `ADDR`,
  the `WDATA` buffer, `WSTRB` and `CTRL` are multi-cycle-path payloads: the controller
  reads write beats from the APB-domain buffer, and read beats collect in the controller
  domain and are copied into `RDATA`'s buffer on completion. They must stay stable from
  the start to the completion, so do not write `ADDR`, `WDATA`, `WSTRB` or `CTRL` while
  `cmd_pending` is set (the register writes themselves are not blocked).

In the single-clock mode the command is not reissued in its completion cycle (when
`cmd_pending` has not cleared yet): the HY57V641620 engine is ready again in that cycle and
used to take every command twice, and the second completion could retire the next
command before it ran.

### Memory Port (`MEM_PORT = 1`)

A second requester for the same engine, in the `i_pclk` domain, with the engine's own
command/response shape. One command is one halfword (burst length 1) with byte strobes:

| Pin | Dir | Description |
|-----|-----|-------------|
| `i_mem_valid` | in | Command strobe; taken in a cycle where `o_mem_ready` is high. |
| `o_mem_ready` | out | The port holds no command (it is high again in the cycle of the done pulse). |
| `i_mem_write` | in | 1 = write, 0 = read. |
| `i_mem_addr[24:0]` | in | Halfword address (24 bits used by the 32 MB parts). |
| `i_mem_wdata[15:0]`, `i_mem_wstrb[1:0]` | in | Write data and byte enables. |
| `o_mem_done` | out | One-cycle pulse when the command is complete. |
| `o_mem_rdata[15:0]` | out | The word a read returned, valid at `o_mem_done` and held after it. |

The port latches the command when it takes it, so the inputs need not be held. With
`SD_ASYNC = 1` it crosses to the controller clock on the same toggle handshake as a register
command (latency of a few clocks of each domain on top of the SDRAM access).

The engine runs one command at a time, so a small arbiter in the `i_pclk` domain decides who is
next whenever it is idle: a `CTRL.start` that was accepted but has not run goes first, else the
memory command. A `CTRL.start` accepted while a memory command is in the engine sets
`cmd_pending` as always and runs when that command ends; a memory command waits for an APB
command that is in the engine or accepted. A memory command never touches `RDATA`, the burst
buffers or `STATUS.rsp_valid`, and `cmd_pending` stays clear for it, so firmware can poll the
registers while the CPU runs from this memory; the one visible effect is the wait before an
accepted start runs. The payload select changes a clock before a command is handed to the
engine, so the payload that crosses the CDC is stable from the launch to the completion.

With `MEM_PORT = 0` the memory inputs are ignored and `o_mem_ready`, `o_mem_done` and
`o_mem_rdata` are 0 (tie the inputs low).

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
- Engine regression: one more single-clock DUT per burst-capable engine (`SD_256M16`,
  `SD_512M16`), on the same APB bus at slave indices `I`+1 and `I`+2, repeats the
  WRITE/READ round trip. The DQ model also records the address on the bus, which checks
  that `ADDR` bit 24 reaches the 512m16 engine and not the 256m16 one.
- Fast local sim: `cd iadtm_ip/units/apb/apb_sdram && make verilator_all` (24 checks).
- Bursts are verified with the `peripheral/sdram` engines in the Cyclone IV GX150 board benches
  (`hvl/apb_sdram_cdc_tb.sv`, `make hvl_check` in
  [`qmtech_ep4cgx150`](../../../../iadtm_fpga/altera/cyclone_iv/qmtech_ep4cgx150/README.md)),
  against a behavioral SDRAM with protocol and timing checks: the asynchronous 20/50 MHz
  configuration at `BURST_LEN` 8 and 1, the single-clock one at 8, and the 256m16 engine
  at 4. The memory port runs there too, in the asynchronous configuration at 8 and 1 and the
  single-clock one at 8: a write and read, byte strobes, the register file reading what the
  port wrote, no change to `RDATA` words pending from a register read or to `STATUS`,
  random memory commands, and memory commands beside register commands issued at random
  relative times from two threads in separate address ranges (neither lost, all data right).
  The `apb_sdram_tb` instances here leave `MEM_PORT` at 0 and still pass their 24 checks.

## Lint

- Included in the APB Verilator gate:
	`cd iadtm_ip && make apb-lint`
- Wrapper-focused command used by the gate:
	`verilator --lint-only -Wall -Wno-DECLFILENAME --top-module apb_sdram ...`
- The gate also lints `SD_256M16` (`BURST_LEN` 4) and `SD_512M16` (`BURST_LEN` 8,
  `SD_ASYNC=1`) with `-Wno-SYNCASYNCNET`: those engines reset synchronously from the
  wrapper's reset, which the APB register file and the `SD_ASYNC` reset synchronizer
  flop asynchronously.

## Known Issues / TODO

- None open. The `SD_256M16`/`SD_512M16` engines moved from the GX150 board into
  `peripheral/sdram/hdl/` (`FEAT-034`), so all three configurations build in this unit.
