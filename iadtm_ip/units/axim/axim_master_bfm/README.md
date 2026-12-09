# axim_master_bfm

**Unit path:** `iadtm_ip/units/axim/axim_master_bfm`

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../ISSUES.md).

## Overview

AXI4-Lite Master Bus Functional Model (BFM). Provides a SystemVerilog interface with a
clocking block and task-based methods for driving AXI4-Lite transactions (and AXI4 INCR
bursts) in testbenches. Every task reports its transaction as PASS or FAIL. This is a
verification component, not synthesisable RTL.

---

## HVL Files

| File | Type | Status |
|------|------|--------|
| `hvl/axim_master_bfm.sv` | SystemVerilog interface | **Present** |
| `hvl/axim_master_bfm_tb.sv` | Self-test bench (not in the reusable source list) | **Present** |

The `NO_HDL.md` marker records that this is intentionally a verification-only
unit. `inc/axim_master_bfm_filelist.mk` is the reusable source manifest, and the
unit `Makefile` provides a tool-independent manifest check:

```bash
make -C iadtm_ip/units/axim/axim_master_bfm check-sources
make -C iadtm_ip/units/axim/axim_master_bfm verilator_all   # self-test (Verilator 5)
```

---

## Interface: `axi4_lite_memory_mapped_if`

An interface with localparams defining the standard AXI4-Lite bus widths:

| Localparam | Value | Description |
|------------|-------|-------------|
| `AXI` | 1 | User ID width |
| `AXA` | 32 | Address width |
| `AXL` | 8 | Burst length width |
| `AXS` | 3 | Burst size width |
| `AXT` | 2 | Burst type width |
| `AXP` | 3 | Protection flags width |
| `AXC` | 3 | Cache flags width |
| `AXD` | 32 | Data width |
| `AXB` | 4 | Byte strobe width (`AXD/8`) |
| `AXR` | 2 | Response width |

Ports: `axim_clk`, `axim_rst` (inputs via interface declaration).

---

## Design State

| Layer | Status |
|-------|--------|
| Interface definition | ✅ Complete — all 5 AXI4 channels present |
| Task-based BFM methods | ✅ Complete — 4 tasks implemented (see below) |
| Reporting | ✅ Per-transaction PASS / FAIL log, counters, handshake timeout |
| Self-test | ✅ `hvl/axim_master_bfm_tb.sv`, `make verilator_all` |
| Testbench integration | Listed in `axim_uart`'s filelist; no bench instantiates it yet |

---

## Timing

The transaction tasks drive and sample through the clocking block `cb` (also exported by
`driver_mp`): inputs are sampled just before the rising edge (`#1step`) and outputs change
just after it (`#1`). Each task first aligns to a rising edge, and a handshake completes on
the edge at which VALID and READY are both high, with the response fields taken from that
same edge. This keeps the BFM and the slave in agreement under any simulator; sampling
right after `@(posedge clk)` sees a slave's post-edge values under Verilator and its
pre-edge values under Icarus, which loses one-clock READY pulses.

---

## Reporting

| Variable / task | Default | Description |
|---|---|---|
| `bfm_timeout_cycles` | 10000 | Clocks a handshake may wait; on expiry the transaction fails and its VALID is released |
| `bfm_verbose` | 1 | 1 logs every transaction, 0 only failures |
| `bfm_expect_resp` | `OKAY` | Response a transaction must return (set `SLVERR` to test an error path; it stays set) |
| `bfm_pass_count` / `bfm_fail_count` | 0 | Transactions that passed / failed |
| `bfm_last_resp` | — | Response of the last transaction (worst beat for a burst read) |
| `bfm_report()` | — | Prints the totals |

A transaction fails on a handshake timeout, on a response other than `bfm_expect_resp`, on
RLAST missing or early in a burst read, or on invalid burst arguments. Each log line reads

```text
[AXI_BFM][PASS] REG.WRITE   CTRL                     addr=0x00000010 data=0xcafe0001 BRESP=OKAY @...
```

---

## Tasks

All tasks use a `semaphore token` (initialized to 1) to serialize concurrent callers.

### `initialize_interface`

Resets all interface signals to their idle/default state and waits one clock edge.
Must be called once at the start of each test before any read/write tasks.

| Signal group | Initial value |
|---|---|
| AW channel | `awvalid=0`, `awaddr=0`, `awprot=0`, `awlen=0`, `awsize=3'b010` (4 B), `awburst=INCR`, `awlock=0`, `awcache=0`, `awid=0` |
| W channel | `wvalid=0`, `wdata=0`, `wstrb=0`, `wlast=0` |
| B channel | `bready=0` |
| AR channel | `arvalid=0`, `araddr=0`, `arprot=0`, `arlen=0`, `arsize=3'b010`, `arburst=INCR`, `arlock=0`, `arcache=0`, `arid=0` |
| R channel | `rready=0` |

---

### `axi4_lite_single_register_write(waddr, rname, wdata)`

Performs a single-beat AXI4-Lite register write (address phase → data phase → response phase).

| Argument | Direction | Type | Description |
|---|---|---|---|
| `waddr` | input | `logic [AXA-1:0]` | Target write address |
| `rname` | input | `bit [80*8-1:0]` | Register name string (for display/logging) |
| `wdata` | input | `logic [AXD-1:0]` | Data to write |

**Protocol sequence:**
1. **Address phase** — drives `awvalid=1`, `awaddr`, `awprot`, `awlen=0`; waits for the `awready` handshake.
2. **Data phase** — deasserts `awvalid`; drives `wvalid=1`, `wdata`, `wstrb=all-1s`, `wlast=1`; waits for `wready`.
3. **Response phase** — drives `bready=1`; takes `bresp` on the `bvalid` handshake, then drops `bready`.

---

### `axi4_lite_single_register_read(raddr, rname, rdata)`

Performs a single-beat AXI4-Lite register read (address phase → data phase).

| Argument | Direction | Type | Description |
|---|---|---|---|
| `raddr` | input  | `logic [AXA-1:0]`  | Target read address |
| `rname` | input  | `bit [80*8-1:0]`   | Register name string |
| `rdata` | output | `logic [AXD-1:0]`  | Data read back from the slave |

**Protocol sequence:**
1. **Address phase** — drives `arvalid=1`, `araddr`, `arprot`, `arlen=0`; waits for the `arready` handshake.
2. **Data/response phase** — deasserts `arvalid`; drives `rready=1`; takes `rdata` and `rresp` on the `rvalid` handshake, then drops `rready`.

---

### `axi4_burst_read(raddr, rlen, rname, rdata[])`

Performs a multi-beat AXI4 incremental burst read.

| Argument | Direction | Type | Description |
|---|---|---|---|
| `raddr`    | input  | `reg [AXA-1:0]`   | Starting read address |
| `rlen`     | input  | `reg [AXL-1:0]`   | Number of beats, 1 to 255 (`ARLEN = rlen - 1`) |
| `rname`    | input  | `reg [80*8-1:0]`  | Name string for logging |
| `rdata[]`  | output | `reg [AXD-1:0][]` | Dynamic array, sized to `rlen` by the task |

**Protocol sequence:**
1. **Address phase** — drives `arvalid`, `araddr`, `arlen = rlen - 1`, `arburst = INCR`; waits for `arready`.
2. **Data phase** — holds `rready` high and takes `rdata[i]` on each `rvalid` handshake; RLAST must come with beat `rlen - 1` and not before (otherwise the transaction fails and the task stops reading).

---

### `axi4_burst_write(waddr, wlen, wname, wdata[])`

Performs a multi-beat AXI4 incremental burst write.

| Argument | Direction | Type | Description |
|---|---|---|---|
| `waddr`    | input | `reg [AXA-1:0]`   | Starting write address |
| `wlen`     | input | `reg [AXL-1:0]`   | Number of beats, 1 to 255 (`AWLEN = wlen - 1`) |
| `wname`    | input | `reg [80*8-1:0]`  | Name string for logging |
| `wdata[]`  | input | `reg [AXD-1:0][]` | Data array to write; must hold at least `wlen` entries |

**Protocol sequence:**
1. **Address phase** — drives `awvalid`, `awaddr`, `awlen = wlen - 1`, `awburst = INCR`; waits for `awready`.
2. **Data phase** — back-to-back beats: `wvalid`, `wdata[i]`, `wstrb=all-1s`, `wlast` on the last beat; each waits for `wready`.
3. **Response phase** — drives `bready=1`; takes `bresp` on the `bvalid` handshake, then drops `bready`.

---

## Verification

`hvl/axim_master_bfm_tb.sv` runs the BFM against an AXI4 slave model (word memory, INCR
bursts, random READY / VALID stalls, an `SLVERR` address window, a dead write-address
channel and an early-RLAST fault). It checks the data the BFM returns, what the slave saw
(AxLEN, WLAST, BREADY dropping after the response) and the BFM's own counts: 79 passing and
6 deliberately failing transactions, 28 bench checks.

| # | Scenario | Expected |
|---|----------|----------|
| B1 | Single writes and reads | Data read back; AxLEN 0; four passes |
| B2 | 32 writes and 32 reads with 60 % stalls on every slave channel | Data intact; 64 passes |
| B3 | `SLVERR` with `bfm_expect_resp = OKAY`, then with `SLVERR` | Two failures, then two passes |
| B4 | 8-beat burst write and read, without and with 50 % stalls | AWLEN = ARLEN = 7; data intact; WLAST only on the last beat |
| B5 | One-beat bursts | AxLEN 0; data intact |
| B6 | RLAST one beat early | One failure; the next transaction works |
| B7 | Write-address channel never ready, `bfm_timeout_cycles = 50` | One failure, AWVALID released, the next transactions work |
| B8 | Zero-length burst, data array shorter than the burst | Two failures, no bus activity |

Three mutants of the earlier behaviour fail the self-test: AxLEN set to the beat count,
BREADY left high after the response, and the response ignored.

---

## Known Issues / TODO

- The tasks run the write address and data phases one after the other; there is no option
  to present them together or in the other order.

---

## Revision History

| Version | Date | Commit | Author | Notes |
|---------|------|--------|--------|-------|
| v2.1 | 2026-12-08 | (pending) | KDG | `axi4_lite_memory_mapped_if` gets `` `timescale 1ns/1ps `` (the bench's): Questa stopped on `vsim-3009` with an interface that had none. |
| v2.0 | 2026-10-24 | (pending) | KDG | Per-transaction PASS / FAIL reporting (`bfm_*` counters, verbosity, expected response, `bfm_report`) and a handshake timeout; tasks drive and sample through a new clocking block; responses and read data taken on the handshake edge; BREADY / RREADY dropped after use; burst length is the beat count (`AxLEN = beats - 1`) with RLAST checked. New self-test bench and `verilator_all` target. FEAT-024. |
