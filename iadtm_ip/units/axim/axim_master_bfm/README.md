# axim_master_bfm

**Unit path:** `iadtm_ip/units/axim/axim_master_bfm`

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../ISSUES.md).

## Overview

AXI4-Lite Master Bus Functional Model (BFM). Provides a SystemVerilog interface with
clocking blocks and task-based methods for driving AXI4-Lite transactions in testbenches.
This is a verification component, not synthesisable RTL.

---

## HVL Files

| File | Type | Status |
|------|------|--------|
| `hvl/axim_master_bfm.sv` | SystemVerilog interface | **Present** |

The `NO_HDL.md` marker records that this is intentionally a verification-only
unit. `inc/axim_master_bfm_filelist.mk` is the reusable source manifest, and the
unit `Makefile` provides a tool-independent manifest check:

```bash
make -C iadtm_ip/units/axim/axim_master_bfm check-sources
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
| `AXD` | — | Data width (set at instantiation) |
| `AXB` | `AXD/8` | Byte strobe width |
| `AXR` | 2 | Response width |

Ports: `axim_clk`, `axim_rst` (inputs via interface declaration).

---

## Design State

| Layer | Status |
|-------|--------|
| Interface definition | ✅ Complete — all 5 AXI4 channels present |
| Task-based BFM methods | ✅ Complete — 4 tasks implemented (see below) |
| Testbench integration | Used by axim sub-unit testbenches |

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
1. **Address phase** — drives `awvalid=1`, `awaddr`, `awprot`; polls `awready`.
2. **Data phase** — deasserts `awvalid`; drives `wvalid=1`, `wdata`, `wstrb=all-1s`; polls `wready`.
3. **Response phase** — drives `bready=1`; polls `bvalid`.

---

### `axi4_lite_single_register_read(raddr, rname, rdata)`

Performs a single-beat AXI4-Lite register read (address phase → data phase).

| Argument | Direction | Type | Description |
|---|---|---|---|
| `raddr` | input  | `logic [AXA-1:0]`  | Target read address |
| `rname` | input  | `bit [80*8-1:0]`   | Register name string |
| `rdata` | output | `logic [AXD-1:0]`  | Data read back from the slave |

**Protocol sequence:**
1. **Address phase** — drives `arvalid=1`, `araddr`, `arprot`; polls `arready`.
2. **Data/response phase** — deasserts `arvalid`; drives `rready=1`; polls `rvalid`; captures `rdata <= axim_rdata`.

---

### `axi4_burst_read(raddr, rlen, rname, rdata[])`

Performs a multi-beat AXI4 incremental burst read.

| Argument | Direction | Type | Description |
|---|---|---|---|
| `raddr`    | input  | `reg [AXA-1:0]`   | Starting read address |
| `rlen`     | input  | `reg [AXL-1:0]`   | Burst length (number of beats; ARLEN field) |
| `rname`    | input  | `reg [80*8-1:0]`  | Name string for logging |
| `rdata[]`  | output | `reg [AXD-1:0][]` | Dynamic array; caller must size to `rlen` |

**Protocol sequence:**
1. **Address phase** — drives `arvalid`, `araddr`, `arlen`; polls `arready`.
2. **Data phase loop** — for each beat: asserts `rready`, polls `rvalid`, captures `rdata[i]`. Exits early on `rlast`.

---

### `axi4_burst_write(waddr, wlen, wname, wdata[])`

Performs a multi-beat AXI4 incremental burst write.

| Argument | Direction | Type | Description |
|---|---|---|---|
| `waddr`    | input | `reg [AXA-1:0]`   | Starting write address |
| `wlen`     | input | `reg [AXL-1:0]`   | Burst length (number of beats; AWLEN field) |
| `wname`    | input | `reg [80*8-1:0]`  | Name string for logging |
| `wdata[]`  | input | `reg [AXD-1:0][]` | Data array to write; must be sized to `wlen` |

**Protocol sequence:**
1. **Address phase** — drives `awvalid`, `awaddr`, `awlen`; polls `awready`.
2. **Data phase loop** — for each beat: drives `wvalid`, `wdata[i]`, `wstrb=all-1s`, `wlast` on last beat; polls `wready`.
3. **Response phase** — drives `bready=1`; polls `bvalid`.

---

## Known Issues / TODO

- Add `$display` / UVM `uvm_info` calls to each task for pass/fail reporting.
