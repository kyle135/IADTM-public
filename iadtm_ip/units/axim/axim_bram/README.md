# axim_bram

**Unit path:** `iadtm_ip/units/axim/axim_bram`

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../ISSUES.md).

AXI4-Lite slave bridge to a linearly-addressed block-RAM window. Exposes a
`DEPTH × D`-bit memory region (default 4096 × 32 = 16 KiB) behind a standard
AXI4-Lite slave port with full per-byte-strobe support and SLVERR responses
on out-of-range accesses. The data path is built from one
`simple_dual_port_memory` per byte lane so partial-strobe writes only touch
the bytes the master selected.

---

## Table of Contents

1. [Overview](#1-overview)
2. [HDL Files](#2-hdl-files)
3. [Parameters](#3-parameters)
4. [Port Map](#4-port-map)
   - 4.1 [Clocks and Resets](#41-clocks-and-resets)
   - 4.2 [AXI4-Lite Write Address Channel](#42-axi4-lite-write-address-channel)
   - 4.3 [AXI4-Lite Write Data Channel](#43-axi4-lite-write-data-channel)
   - 4.4 [AXI4-Lite Write Response Channel](#44-axi4-lite-write-response-channel)
   - 4.5 [AXI4-Lite Read Address Channel](#45-axi4-lite-read-address-channel)
   - 4.6 [AXI4-Lite Read Data Channel](#46-axi4-lite-read-data-channel)
5. [Memory Map](#5-memory-map)
   - 5.1 [Address Decode](#51-address-decode)
   - 5.2 [BRAM Window](#52-bram-window)
6. [Protocol Behavior](#6-protocol-behavior)
   - 6.1 [Write Protocol](#61-write-protocol)
   - 6.2 [Read Protocol](#62-read-protocol)
   - 6.3 [Same-Word Read-While-Write](#63-same-word-read-while-write)
   - 6.4 [Reset](#64-reset)
7. [Verification](#7-verification)
   - 7.1 [Files](#71-files)
   - 7.2 [Test Cases](#72-test-cases)
   - 7.3 [How to Run](#73-how-to-run)
8. [Memory-Map Generation (PeakRDL)](#8-memory-map-generation-peakrdl)
9. [Synthesis Results (Yosys)](#9-synthesis-results-yosys)
   - 9.1 [Flow](#91-flow)
   - 9.2 [Legacy Mapped Synthesis (sky130hd)](#92-legacy-mapped-synthesis-sky130hd)
   - 9.3 [Vendor Place and Route](#93-vendor-place-and-route)
10. [Known Issues / TODO](#10-known-issues--todo)
11. [Revision History](#11-revision-history)
- [Appendix: Recommended VS Code Extensions for This README](#appendix-recommended-vs-code-extensions-for-this-readme)

---

## 1. Overview

`axim_bram` is an AXI4-Lite slave that owns a linearly-addressed memory
window. The window is `DEPTH` words deep and `D` bits wide; addresses inside
the window read/write the memory, addresses outside return `AXI_RESP_SLVERR`.

The write path captures the AW and W channels independently and commits the
access once both have been received. Byte strobes are honoured by
instantiating one `simple_dual_port_memory` per byte lane: lane `b` writes
only when `r_wstrb[b] = 1`, so partial-strobe writes leave the other bytes
untouched.

The read path registers the AR address, waits one cycle for the synchronous
BRAM read latency, and then drives `R` for one cycle. End-to-end AR → R
latency is two cycles back-to-back (one to capture, one for the BRAM).

---

## 2. HDL Files

| File | Module | Status |
|------|--------|--------|
| `hdl/axim_bram.sv` | `axim_bram` | **Complete** — AXI4-Lite slave wrapper + per-byte-lane BRAM array |

Depends on
[`iadtm_ip/units/memory/simple_dual_port_memory`](../../memory/simple_dual_port_memory)
(one instance per byte lane).

---

## 3. Parameters

| Parameter | Default | Description |
|-----------|---------|-------------|
| `A`       | `32`   | AXI address width in bits |
| `D`       | `32`   | AXI data width in bits |
| `DEPTH`   | `4096` | Number of words in the BRAM (each word is `D` bits) |
| `IMPLEMENTATION` | `"RTL"`, or `"ALTERA"` when the `ALTERA_DUAL_PORT_RAM` define is set | Byte-lane memory, passed to each `simple_dual_port_memory`: `"RTL"` = inferred array, `"ALTERA"` = `altsyncram` that returns the old word on a same-address read during write. Quartus builds need `"ALTERA"` to keep [§6.3](#63-same-word-read-while-write); see [§9.3](#93-vendor-place-and-route) |

Constraints:

- `D` must be a power-of-two multiple of 8 (byte lanes derived as `D/8`).
- `DEPTH` may be any positive integer; the address decode uses a full
  `>= DEPTH*(D/8)` compare so non-power-of-two depths are decoded exactly.
- Total memory-window size is `DEPTH * (D/8)` bytes (default = 16 KiB).

Derived locals (see `hdl/axim_bram.sv`):
`AW = $clog2(DEPTH)` (BRAM index width), `WB = $clog2(D/8)`
(word-byte-offset width), `BL = D/8` (byte-lane count),
`WINDOW_BYTES = DEPTH * BL`.

---

## 4. Port Map

All ports follow the IADTM coding standard direction prefix convention
(`i_` = input, `o_` = output). See
[`iadtm_ip/doc/CODING_STANDARDS.md`](../../../doc/CODING_STANDARDS.md).

### 4.1 Clocks and Resets

| Port     | Dir | Width | Description |
|----------|-----|-------|-------------|
| `i_clk`  | in  | 1     | System clock |
| `i_rst_n` | in  | 1     | Active-low asynchronous reset |

### 4.2 AXI4-Lite Write Address Channel

| Port              | Dir | Width     | Description |
|-------------------|-----|-----------|-------------|
| `i_s_axi_awvalid` | in  | 1         | Write address valid |
| `o_s_axi_awready` | out | 1         | Write address ready |
| `i_s_axi_awaddr`  | in  | `[A-1:0]` | Write address (full width decoded — see [§5.1](#51-address-decode)) |

### 4.3 AXI4-Lite Write Data Channel

| Port             | Dir | Width       | Description |
|------------------|-----|-------------|-------------|
| `i_s_axi_wvalid` | in  | 1           | Write data valid |
| `o_s_axi_wready` | out | 1           | Write data ready |
| `i_s_axi_wdata`  | in  | `[D-1:0]`   | Write data |
| `i_s_axi_wstrb`  | in  | `[D/8-1:0]` | Per-byte write strobes (honoured — per-lane BRAM enable) |

### 4.4 AXI4-Lite Write Response Channel

| Port             | Dir | Width | Description |
|------------------|-----|-------|-------------|
| `o_s_axi_bvalid` | out | 1     | Write response valid |
| `i_s_axi_bready` | in  | 1     | Write response ready |
| `o_s_axi_bresp`  | out | 2     | Write response (`2'b00` = OKAY, `2'b10` = SLVERR for out-of-range addresses) |

### 4.5 AXI4-Lite Read Address Channel

| Port              | Dir | Width     | Description |
|-------------------|-----|-----------|-------------|
| `i_s_axi_arvalid` | in  | 1         | Read address valid |
| `o_s_axi_arready` | out | 1         | Read address ready |
| `i_s_axi_araddr`  | in  | `[A-1:0]` | Read address (full width decoded — see [§5.1](#51-address-decode)) |

### 4.6 AXI4-Lite Read Data Channel

| Port             | Dir | Width     | Description |
|------------------|-----|-----------|-------------|
| `o_s_axi_rvalid` | out | 1         | Read data valid |
| `i_s_axi_rready` | in  | 1         | Read data ready |
| `o_s_axi_rdata`  | out | `[D-1:0]` | Read data |
| `o_s_axi_rresp`  | out | 2         | Read response (`2'b00` = OKAY, `2'b10` = SLVERR for out-of-range addresses) |

---

## 5. Memory Map

**Source of truth:** [`rdl/axim_bram.rdl`](rdl/axim_bram.rdl) (SystemRDL 2.0).
This README mirrors the RDL — regenerate the IP-XACT / C-header / HTML
artifacts via the `rdl-*` Makefile targets (see
[§8](#8-memory-map-generation-peakrdl)).

### 5.1 Address Decode

The decoder compares the full `A`-bit AXI address against
`WINDOW_BYTES = DEPTH * (D/8)`. Addresses `< WINDOW_BYTES` index the BRAM;
anything `>=` returns `2'b10` (SLVERR) on both read and write channels and
does **not** modify or sample memory.

| Range                              | Name   | Access | Description |
|------------------------------------|--------|--------|-------------|
| `0x0000_0000 .. WINDOW_BYTES − 1`  | `BRAM` | R/W    | BRAM window. Byte-strobe writes honoured. |
| `>= WINDOW_BYTES`                  | —      | —      | Reads return `0x0000_0000` with `rresp = SLVERR`; writes are dropped with `bresp = SLVERR`. |

For the default parameters (`DEPTH=4096`, `D=32`), `WINDOW_BYTES = 0x4000`
(16 KiB).

### 5.2 BRAM Window

Each `D/8`-byte word is independently writable; lanes are enabled by
`i_s_axi_wstrb`. The lower `WB = $clog2(D/8)` address bits select the byte
within the word but are not used for sub-word write enables — instead the
strobes drive per-lane write enables directly.

| Word stride | Word size (`D`) | Words (`DEPTH`) | Window (bytes) |
|-------------|-----------------|-----------------|----------------|
| `D/8` bytes | configurable    | configurable    | `DEPTH * D/8`  |
| 4 bytes     | 32 (default)    | 4096 (default)  | 16,384         |

---

## 6. Protocol Behavior

Timing diagrams below are [WaveDrom](https://wavedrom.com/) JSON. Paste the
fenced block into <https://wavedrom.com/editor.html> for a rendered waveform,
or use a WaveDrom-aware Markdown preview.

### 6.1 Write Protocol

The AW and W channels are accepted independently. `o_s_axi_awready` and
`o_s_axi_wready` are both asserted out of reset; each deasserts when its
handshake completes and the captured value is latched (into `r_aw_done` /
`r_w_done`). The write commits in the cycle after both have arrived: byte
lanes selected by `r_wstrb` write the addressed word; if the latched address
is out-of-range no lane writes and `o_s_axi_bresp = 2'b10` (SLVERR).
`o_s_axi_bvalid` then asserts and clears the cycle after the master accepts
the response; `o_s_axi_awready` and `o_s_axi_wready` rise again at that B
handshake, so one write is in flight at a time. (Until 2026-12-07 they rose at the
commit, and a second write that committed while the first B was pending lost one
of the two responses; `BUG-076`.)

```wavedrom
{ "signal": [
    { "name": "i_clk",            "wave": "p........" },
    { "name": "i_s_axi_awvalid",  "wave": "01...0..." },
    { "name": "o_s_axi_awready",  "wave": "10....1.." },
    { "name": "i_s_axi_awaddr",   "wave": "x3...x...", "data": ["ADDR"] },
    { "name": "i_s_axi_wvalid",   "wave": "0.1..0..." },
    { "name": "o_s_axi_wready",   "wave": "1.0...1.." },
    { "name": "i_s_axi_wdata",    "wave": "x.4..x...", "data": ["WDATA"] },
    { "name": "i_s_axi_wstrb",    "wave": "x.5..x...", "data": ["WSTRB"] },
    { "name": "o_s_axi_bvalid",   "wave": "0....10.." },
    { "name": "i_s_axi_bready",   "wave": "1........" },
    { "name": "o_s_axi_bresp",    "wave": "x....6x..", "data": ["OKAY/SLVERR"] },
    { "name": "bram_we_lane[*]",  "wave": "x....=...", "data": ["committed"] }
  ],
  "head": { "text": "AXI4-Lite write: AW + W → per-lane commit → B" },
  "config": { "hscale": 1 }
}
```

Commit semantics (cycle marked “commit”):

- In-range address, `r_wstrb[b] = 1`: byte lane `b` writes
  `r_wdata[b*8+:8]` into `mem[r_waddr[AW+WB-1:WB]]`. `bresp = OKAY`.
- In-range address, all-zero `r_wstrb`: no lane writes; `bresp = OKAY`.
- Out-of-range address: no lane writes (the commit signal is gated by the
  in-range check); `bresp = SLVERR`.

### 6.2 Read Protocol

`o_s_axi_arready` is asserted out of reset. On the AR handshake the slave
latches the BRAM index and the out-of-range flag, drops `arready`, and walks
through a two-stage shift (`r_rd_stage1` → `r_rd_stage2`) so that BRAM
`o_rdat` is sampled the cycle after it presents the requested word. `R`
asserts on the second cycle after the AR handshake.

```wavedrom
{ "signal": [
    { "name": "i_clk",            "wave": "p........" },
    { "name": "i_s_axi_arvalid",  "wave": "01.0....." },
    { "name": "o_s_axi_arready",  "wave": "10.....1." },
    { "name": "i_s_axi_araddr",   "wave": "x3.x.....", "data": ["ADDR"] },
    { "name": "r_rd_stage1",      "wave": "0.10....." },
    { "name": "r_rd_stage2",      "wave": "0..10...." },
    { "name": "o_s_axi_rvalid",   "wave": "0...10..." },
    { "name": "i_s_axi_rready",   "wave": "1........" },
    { "name": "o_s_axi_rdata",    "wave": "x...4x...", "data": ["RDATA"] },
    { "name": "o_s_axi_rresp",    "wave": "x...6x...", "data": ["OKAY/SLVERR"] }
  ],
  "head": { "text": "AXI4-Lite read: AR → stage1 → stage2 → R (2 cycles after AR)" },
  "config": { "hscale": 1 }
}
```

Semantics:

- In-range address: `o_s_axi_rdata = mem[r_rd_addr]`, `rresp = OKAY`.
- Out-of-range address: `o_s_axi_rdata = 0`, `rresp = SLVERR`.

### 6.3 Same-Word Read-While-Write

AXI4-Lite defines no ordering between the read and write channels, so a master that
needs to see a write must wait for its `B` response before issuing the read. When a
read and a write to the same word do overlap, the result is deterministic and
**read-first**. A write commits to the BRAM on the clock after the AW/W handshake
completes; a read samples the BRAM on the clock after its AR handshake.

| AR handshake relative to the AW/W handshake | Read returns |
|---------------------------------------------|--------------|
| 1 or more clocks before                     | old word |
| same clock                                  | old word (both land on the same BRAM clock edge) |
| 1 or more clocks after                      | new word |

With a partial strobe the read returns the whole old word and the merged word is
visible to later reads. A concurrent read of a different word is unaffected. Both
vendor block-RAM mappings keep this, Quartus only with the `altsyncram` lane; see
[§9.3](#93-vendor-place-and-route).

### 6.4 Reset

`i_rst_n` is **active-low asynchronous**. Sensitivity is
`@(posedge i_clk, negedge i_rst_n)` per
[§6 / §11 of the coding standard](../../../doc/CODING_STANDARDS.md). All
AXI handshake outputs, the AW/W capture flags, the AR pipeline stages, and
the captured read-address register clear to the values shown in
[§5](#5-memory-map). The BRAM contents themselves are **not** reset — block
RAM holds whatever the simulator or device powered up with. Software must
not assume any particular initial value.

---

## 7. Verification

### 7.1 Files

| File | Status | Description |
|------|--------|-------------|
| `hvl/axim_bram_tb.sv` | **Complete** | Directed self-checking AXI4-Lite testbench |

### 7.2 Test Cases

| Test | Description |
|------|-------------|
| **T1** | Reset — confirm `*ready` deasserted under reset, then asserted after release |
| **T2** | Single-word write at `0x0000`; read back; verify `bresp/rresp = OKAY` and round-trip data |
| **T3** | Two independent words at `0x0010`, `0x0014`; verify no aliasing |
| **T4** | Byte-strobe partial write (`wstrb = 4'b0001`) overwrites byte 0 only; bytes 1–3 unchanged |
| **T5** | Read out-of-range offset (`0x4000`); verify `rresp = SLVERR` and `rdata = 0` |
| **T6** | Write out-of-range offset (`0x4000`); verify `bresp = SLVERR` and an in-range location is untouched |
| **T7** | Boundary write at top-of-window (`(DEPTH-1) * (D/8)`); verify round-trip |
| **T8** | Sequential 4-word region at `0x0100`: write all, read all, verify all four match |
| **T9** | No aliasing: words 1024 apart (`0x0040`/`0x1040`) and `0x0FFC` vs the top word hold distinct data |
| **T10** | AR on the same clock as the AW/W handshake: read returns the old word, then the new word on a later read |
| **T11** | AR one clock after the AW/W handshake: read returns the new word |
| **T12** | AR one clock before the AW/W handshake: read returns the old word |
| **T13** | Same-clock collision with `wstrb = 4'b0001`: read returns the old word; a later read returns the merged word |
| **T14** | Concurrent read of a different word is unaffected by the write |
| **T15** | Two writes with `BREADY` held low: the second AW/W waits for the first B (`AWREADY` and `WREADY` low on every clock while it is pending), and both responses arrive (added 2026-12-07, `BUG-076`; passes; fails against a copy with the bug put back, 2026-12-09) |

### 7.3 How to Run

```bash
cd iadtm_ip/units/axim/axim_bram
make verilator_all    # Verilator
make xilinx_all       # Vivado xsim
make questa_all       # Questa / ModelSim
make clean
```

A successful run prints `=== SUMMARY: 33 PASS, 0 FAIL ===` followed by
`[TEST] PASSED`.

---

## 8. Memory-Map Generation (PeakRDL)

The memory window is defined once in
[`rdl/axim_bram.rdl`](rdl/axim_bram.rdl) and projected into other formats
via the Makefile (requires
`pip install peakrdl peakrdl-c peakrdl-html peakrdl-ipxact`):

| Target           | Output                                  | Purpose |
|------------------|-----------------------------------------|---------|
| `make rdl-header`   | `rdl/gen/axim_bram_regs.h`           | C header (base/limit constants) for embedded software |
| `make rdl-html`     | `rdl/gen/docs/`                      | Browsable HTML memory-region reference |
| `make rdl-ipxact`   | `ipxact/memoryMap.xml`               | IP-XACT memory-map for integration |
| `make rdl-all`      | all of the above                     | One-shot generation |
| `make rdl-clean`    | —                                    | Remove all generated artifacts |

`peakrdl regblock` is intentionally **not** wired in: the unit exposes a
memory window, not a register file, so the regblock generator has nothing to
generate. The IP-XACT `addressBlock` uses `usage="memory"` (see
[`ipxact/component.xml`](ipxact/component.xml)) so downstream tools render
the window as a RAM region rather than a register array.

---

## 9. Synthesis Results (Yosys)

Quick gate-level sanity check using the open-source
[Yosys](https://github.com/YosysHQ/yosys) flow. These are **not vendor
place-and-route results** — they are technology-independent cell counts
intended to catch unintended latches / inferred memories and to serve as a
regression baseline. Not a sign-off resource estimate.

### 9.1 Flow

This section records the legacy mapped sky130hd synthesis baseline for this
unit. This unit sets
`ORFS_PRESERVE_MEMORIES := 1` so the SDPRAM stays as `$mem_v2` cells in
§9.2 rather than exploding into 131,072 discrete flops.

`hdl/axim_bram.sv` and the dependency
`units/memory/simple_dual_port_memory/hdl/simple_dual_port_memory.sv` are
converted to plain Verilog with [`sv2v`](https://github.com/zachjs/sv2v),
then driven through Yosys with the script in
[`syn/synth.ys`](syn/synth.ys). Reproduce locally:

```bash
source /NAS/tools/openroad/env.sh && make librelane_synth
                      # ORFS: yosys + abc -liberty (sky130hd),
                      # log → axim_bram_orfs_synth.log
```

Whole-tree ORFS sweep: `make -C iadtm_ip orfs-survey` → `orfs_survey.csv`.

Tool versions used for the numbers below: ORFS-bundled yosys 0.64 + sky130hd
`tt_025C_1v80` corner.
Default parameters: `A=32`, `D=32`, `DEPTH=4096`.

### 9.2 Legacy Mapped Synthesis (sky130hd)

Same RTL driven through ORFS-bundled Yosys with sky130hd liberty mapping
(post-`abc -liberty`). Because the unit sets
`ORFS_PRESERVE_MEMORIES := 1`, the synth flow uses `synth -run :fine`
(stops after `memory -nomap` collects memories into `$mem_v2`) then
finishes the fine passes manually, skipping `memory_map`. Sky130hd ships
only standard cells — no native BRAM — so the four `$mem_v2` cells stay
unmapped and the chip-area total below does *not* include the array. A
real flow would replace them with OpenRAM-generated SRAM macros.

Numbers come from the final `=== axim_bram ===` stat block of the generated
`axim_bram_orfs_synth.log`; RAM-block parameters come from the generated
`axim_bram_orfs.json`. Refresh with `make librelane_synth`
after any HDL change.

| Metric                                                  | Value |
|---------------------------------------------------------|-------|
| Platform                                                | `sky130hd` |
| Liberty corner                                          | `tt_025C_1v80` |
| Total cells                                             | 349 |
| Chip area (µm²)                                         | 4,629.44 |
| Sequential area (µm² / %)                               | 3,106.73 (67.11%) |
| `sky130_fd_sc_hd__dfrtp_1` (posedge, async reset-low)   | 121 |
| `sky130_fd_sc_hd__dfstp_2` (posedge, async set-low)     | 3 |
| **Total FFs**                                           | **124** |
| Inferred RAM blocks (`$mem_v2`)                         | 4 |
| RAM bits stored                                         | 131,072 (16 KiB) |

The four `$mem_v2` cells are one per byte lane of the SDPRAM
(4 × 4,096 × 8 = 131,072 bits = 16 KiB), matching the unit's parameter
defaults. The 124 `df*` FFs are just the AXI handshake and control state.
The four `$mem_v2` cells preserve the SDPRAM storage without exploding it into
discrete flops.

### 9.3 Vendor Place and Route

Run with `make xilinx_impl` (Vivado) and `make altera_impl` (Quartus): the
shared `iadtm_ip/inc/tools.mk` targets synthesize, place and route the unit
with the single-clock constraints in `syn/axim_bram.xdc` and
`syn/axim_bram.sdc`, and write the timing and utilization reports with a
one-file summary to `.xilinx_impl/` and `.altera_impl/`. `make xilinx_synth`
and `make altera_synth` run synthesis only. Default parameters (`A = 32`,
`D = 32`, `DEPTH = 4096`); I/O are placed by the tools and not timed, so the
results cover the register-to-register paths. The top has 148 ports, more than
the 106 user I/O of the flow's default `xc7a35tcpg236-1`, so the Makefile
places the same die in its 324-ball package.

| | Vivado 2024.2 | Quartus Prime 18.0 Standard |
|-|---------------|-----------------------------|
| Device | Artix-7 `xc7a35tcsg324-1` | Cyclone IV GX `EP4CGX75CF23I7` |
| Byte-lane memory | Inferred (`IMPLEMENTATION = "RTL"`) | `altsyncram` (`IMPLEMENTATION = "ALTERA"`, from `ALTERA_DUAL_PORT_RAM`) |
| Block RAM per lane | 1 RAMB36E1 (4K × 9), write port A `READ_FIRST` | 4 M9K, single-clock simple dual port, mixed-port read-during-write `OLD_DATA` |
| Constraint | 200 MHz | 150 MHz |
| Result | All constraints met | All constraints met, every corner |
| Clock (`i_clk`) | WNS +0.691 ns (Fmax 232.1 MHz), WHS +0.057 ns | Fmax 198.7 MHz (slow, 100 °C), setup slack +1.634 ns; hold slack +0.120 ns (fast, −40 °C) |
| Resources | 40 LUTs, 122 registers, 4 RAMB36 | 132 LEs, 122 registers, 131,072 memory bits (16 M9K) |

Both mappings keep the read-first result of
[§6.3](#63-same-word-read-while-write). Vivado puts each lane's write port in
`READ_FIRST` on the same clock as its read port, where UG473 guarantees the
read port the old data. Quartus does not do this for the inferred lane: the
lane's read register has a clock enable (`i_rena`, tied high only in this
module), so Quartus builds a dual-clock RAM (warning 276027,
`ADDRESS_REG_B = CLOCK1`) with mixed-port read-during-write `DONT_CARE`, and
a same-address collision would read undefined data. With
`ALTERA_DUAL_PORT_RAM` defined, as in the shared `altera_synth` and
`altera_impl` targets and the Quartus board projects, the lanes are
`altsyncram` instances with `OLD_DATA` instead. `hvl/axim_bram_tb.sv` passes
all 30 checks, T10 and T13 included, with those lanes on Quartus's
`altsyncram` model (Vivado xsim, since Verilator rejects a combinational loop
in `altera_mf.v`):

```bash
xvlog /NAS/tools/altera/18.0lite/quartus/eda/sim_lib/altera_mf.v
xvlog -sv -d ALTERA_DUAL_PORT_RAM hdl/axim_bram.sv \
    ../../memory/simple_dual_port_memory/hdl/simple_dual_port_memory.sv hvl/axim_bram_tb.sv
xelab --timescale 1ns/1ps axim_bram_tb -s axim_bram_altera && xsim axim_bram_altera -R
```

On both devices the worst path runs from the latched write address
(`r_waddr`) through the out-of-range compare to a lane's write enable: 3.87 ns
on the Artix-7, three LUT levels and 79 % routing. Computing the out-of-range
flag at the AW handshake would take the 32-bit compare off that path.

iCE40 (`SB_RAM40_4K`) is not covered: the unit has no PCF for the shared
`make ice40_impl` target, and the repository has no iCE40 board.

---

## 10. Known Issues / TODO

No known functional issues.

Closed items and the changes that resolved them are recorded in
[§11 Revision History](#11-revision-history).

---

## 11. Revision History

Newest entries on top. Update each _pending_ row with the real commit hash
after `git commit`.

| Date       | Commit    | Summary | Resolved Issues |
|------------|-----------|---------|-----------------|
| 2026-12-07 | `ec54534e` | **One write in flight (`BUG-076`).** `AWREADY`/`WREADY` rise at the B handshake instead of at the commit, so a second write can no longer commit while the first B is pending and lose a response. Bench T15 added (33 checks). Not yet simulated (`VER-056`). | BUG-076 |
| 2026-10-31 | `2abf4b77` | **Vendor block RAM and place and route (HW-010).** New `syn/axim_bram.xdc` and `syn/axim_bram.sdc` (one clock) wire the unit into the shared `make xilinx_impl` / `altera_impl` targets, with place and route on the `xc7a35tcsg324-1` for its 148 ports; both tools meet timing (§9.3). Vivado maps each inferred lane to a `READ_FIRST` RAMB36E1. Quartus mapped it to a dual-clock RAM with undefined same-address read-during-write, so a new `IMPLEMENTATION` parameter, `"ALTERA"` by default under `ALTERA_DUAL_PORT_RAM`, selects the `simple_dual_port_memory` `altsyncram` lane with `OLD_DATA`. That lane had never been through Quartus: two fixes in `simple_dual_port_memory` (genvar declared outside the `for`, `rdcontrol_reg_b = "CLOCK0"`). The bench passes 30 of 30 under Verilator and, with the `altsyncram` model, under xsim. | • HW-010: no vendor block-RAM mapping or place-and-route timing <br>• Quartus lanes did not keep read-first on a same-address collision |
| 2026-10-09 | `d96258d7` | **Same-word read-while-write.** Specified the read-first behavior (README §6.3) and added tests T10–T14 covering a same-clock collision, AR one clock after and before the AW/W handshake, a partial-strobe collision, and a concurrent read of another word. Fixed the per-lane memories being instantiated with the default 10-bit address width, which truncated the 12-bit word index so words 1024 apart aliased; added `.A(AW)` and test T9. 30 checks. | • VER-007: read-while-write behavior unspecified and untested <br>• Words 1024 apart shared storage (window effectively 1,024 words) |
| _pending_  | _TBD_     | **Full axim_gpio/axim_spi parity rewrite.** Rewrote `hdl/axim_bram.sv` as an AXI4-Lite slave (dropped AXI4 burst signals — `awlen`/`awsize`/`awburst`/`wlast`/`rlast`) with coding-standard conformance per [`CODING_STANDARDS.md`](../../../doc/CODING_STANDARDS.md): `i_`/`o_` port prefixes, `r_`/`c_`/`w_` internal-signal prefixes, named `WRITE_PATH`/`READ_PATH`/`BRAM_WRITE_DECODE`/`GEN_BYTE_LANE` blocks, async-reset sensitivity, `always_ff`/`always_comb`. Byte-strobe support gained by replacing the single `simple_dual_port_memory` instance with `D/8` per-byte-lane instances. Full `A`-bit address decode with `AXI_RESP_SLVERR` on out-of-range reads/writes. Rewrote `hvl/axim_bram_tb.sv` as a directed self-checking AXI4-Lite TB (16 checks / 8 tests). Added `rdl/axim_bram.rdl` (SystemRDL `mem`), `syn/synth.ys` + `make yosys-synth` flow, `ipxact/component.xml` sketch with `usage="memory"`. Updated `Makefile` with `rdl-header`/`rdl-html`/`rdl-ipxact`/`yosys-synth` targets. Rewrote README to follow the axim_gpio template. | • Unit was AXI4-burst nominally but README claimed AXI4-Lite — interface contract was inconsistent <br>• Reset state machine used an 8-cycle hold counter that didn't actually gate handshake outputs per UG1037 <br>• Single-BRAM-instance design ignored partial byte strobes (any non-zero `wstrb` wrote the entire word) <br>• No SLVERR on out-of-range offsets — accesses past the window aliased silently <br>• Internal signal naming used `_r`/`_c` suffixes instead of `r_`/`c_` prefixes <br>• Port names lacked direction prefixes; clocks/resets named `s_axim_clk`/`s_axim_rst_n` instead of `i_clk`/`i_rst_n` <br>• No `rdl/`, `syn/`, `ipxact/` infrastructure; Makefile lacked PeakRDL / Yosys targets <br>• Testbench used AXI4-burst tasks (`awlen`, `wlast`) that no longer match the AXI4-Lite slave interface |
| 2025-07-15 | _initial_ | Initial `axim_bram.sv` AXI4-burst-to-BRAM bridge with a directed `axim_bram_tb.sv` testbench. | _n/a_ |

---

## Appendix: Recommended VS Code Extensions for This README

The WaveDrom JSON blocks in [§6 Protocol Behavior](#6-protocol-behavior)
only render when the markdown preview understands the `wavedrom` fenced
code language. Install one of:

| Extension | Marketplace ID | Notes |
|-----------|----------------|-------|
| **Markdown Preview Enhanced** (recommended) | `shd101wyy.markdown-preview-enhanced` | Renders `wavedrom`, `mermaid`, `plantuml`, `graphviz`, KaTeX, and more in a dedicated preview pane. Covers any future diagrams added to IADTM docs. |
| Markdown WaveDrom Preview | `nuko-yokohama.markdown-wavedrom` | Patches the built-in VS Code markdown preview to recognize `wavedrom` fences. Lighter weight; no other diagram tooling. |

Install from the Extensions sidebar (Ctrl+Shift+X). Without one of these the
WaveDrom blocks appear as raw JSON in the preview. As a no-install fallback,
paste the contents of any `wavedrom` fenced block into
<https://wavedrom.com/editor.html> to render it online.
