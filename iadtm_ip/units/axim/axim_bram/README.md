# axim_bram

**Unit path:** `iadtm_ip/units/axim/axim_bram`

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
   - 6.3 [Reset](#63-reset)
7. [Verification](#7-verification)
   - 7.1 [Files](#71-files)
   - 7.2 [Test Cases](#72-test-cases)
   - 7.3 [How to Run](#73-how-to-run)
8. [Memory-Map Generation (PeakRDL)](#8-memory-map-generation-peakrdl)
9. [Synthesis Results (Yosys)](#9-synthesis-results-yosys)
   - 9.1 [Flow](#91-flow)
   - 9.2 [Generic Mapping](#92-generic-mapping)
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
| `i_rstn` | in  | 1     | Active-low asynchronous reset |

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
the response.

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

### 6.3 Reset

`i_rstn` is **active-low asynchronous**. Sensitivity is
`@(posedge i_clk, negedge i_rstn)` per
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

### 7.3 How to Run

```bash
cd iadtm_ip/units/axim/axim_bram
make iverilog_all     # Icarus Verilog
make xilinx_all       # Vivado xsim
make questa_all       # Questa / ModelSim
make clean
```

A successful run prints `=== SUMMARY: 16 PASS, 0 FAIL ===` followed by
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

Two synth paths feed the tables below. The **generic** path (§9.2) is
technology-independent and catches inferred latches / memories; the **ORFS**
path (§9.3) maps the same RTL against the sky130hd PDK liberty for a
foundry-realistic FF / area baseline. This unit sets
`ORFS_PRESERVE_MEMORIES := 1` so the SDPRAM stays as `$mem_v2` cells in
§9.3 rather than exploding into 131,072 discrete flops.

`hdl/axim_bram.sv` and the dependency
`units/memory/simple_dual_port_memory/hdl/simple_dual_port_memory.sv` are
converted to plain Verilog with [`sv2v`](https://github.com/zachjs/sv2v),
then driven through Yosys with the script in
[`syn/synth.ys`](syn/synth.ys). Reproduce locally:

```bash
make yosys-synth      # generic: sv2v + yosys, log → syn/synth.log
make yosys-clean      # remove generated artifacts
source /NAS/tools/openroad/env.sh && make orfs_synth
                      # ORFS: yosys + abc -liberty (sky130hd),
                      # log → axim_bram_orfs_synth.log
```

Whole-tree ORFS sweep: `make -C iadtm_ip orfs-survey` → `orfs_survey.csv`.

Tool versions used for the numbers below: `sv2v v0.0.13`, `yosys 0.9`
(generic); ORFS-bundled yosys 0.64 + sky130hd `tt_025C_1v80` corner.
Default parameters: `A=32`, `D=32`, `DEPTH=4096`.

### 9.2 Generic Mapping

Technology-independent cell counts from the modified `synth` pass
(`syn/synth.ys` runs `synth -run :fine` to stop after `memory -nomap`, then
finishes the fine passes by hand — skipping `memory_map` so the storage
survives as `$mem_v2` cells instead of expanding into 131k discrete flops):

| Metric                                      | Top scope (`axim_bram`) |
|---------------------------------------------|-------------------------|
| Total cells (local, excluding submodules)   | 386 |
| Submodules (`$paramod\simple_dual_port_memory`) | 4 |
| Inferred memories (`$mem_v2`)               | 4 |
| Flip-flops (`$_DFFE_PN0P_`)                 | 119 |
| Flip-flops (`$_DFFE_PN1P_`)                 | 3 |
| Flip-flops (`$_DFF_PN0_`)                   | 2 |
| **Total FFs**                               | **124** |
| Multiplexers (`$_MUX_`)                     | 32 |
| Latches                                     | **0** |
| `check` problems reported                   | **0** |

The four `$mem_v2` cells are the SDPRAM byte-lane storage arrays
(4 × 4,096 × 8 = 131,072 bits = 16 KiB). They appear once at the
`axim_bram` top scope after the byte-lane submodules collapse during
synth. The four `$_DFFE_PN1P_` / `$_DFFE_PN0P_` flops are the clock-enabled
flavour yosys produces here (`*ready` lines are the reset-to-1 ones); the
total 124 control flops match §9.3's sky130 FF count exactly. On a real
FPGA the `$mem_v2` cells collapse into a handful of BRAM blocks (~4 ×
`RAMB36E` for a Xilinx 7-series flow); in an ASIC flow they become
OpenRAM-generated SRAM macros.

### 9.3 ORFS-Mapped Synthesis (sky130hd)

Same RTL driven through ORFS-bundled Yosys with sky130hd liberty mapping
(post-`abc -liberty`). Because the unit sets
`ORFS_PRESERVE_MEMORIES := 1`, the synth flow uses `synth -run :fine`
(stops after `memory -nomap` collects memories into `$mem_v2`) then
finishes the fine passes manually, skipping `memory_map`. Sky130hd ships
only standard cells — no native BRAM — so the four `$mem_v2` cells stay
unmapped and the chip-area total below does *not* include the array. A
real flow would replace them with OpenRAM-generated SRAM macros.

Numbers come from the final `=== axim_bram ===` stat block of
[`axim_bram_orfs_synth.log`](axim_bram_orfs_synth.log); RAM-block
parameters come from `axim_bram_orfs.json`. Refresh with `make orfs_synth`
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
Both §9.2 and §9.3 preserve the storage as `$mem_v2`, so their FF totals
(124 each) reconcile exactly. A future divergence — §9.3's FF count
spiking without §9.2 changing, or vice versa — would mean memory inference
broke in one flow but not the other.

---

## 10. Known Issues / TODO

No known functional issues. Optional enhancements parked for later:

- [ ] **Vendor BRAM mapping.** Generic Yosys synth flattens the storage to
      discrete flip-flops. Add a vendor-specific synth path that infers
      `RAMB36E1` (Xilinx) or `SB_RAM40_4K` (iCE40) so the area numbers in
      [§9.2](#92-generic-mapping) reflect realistic device usage.
- [ ] **Place-and-route timing in the flow.** Add a `make pnr-ice40`
      target that runs `nextpnr-ice40` + `icetime` after `yosys-synth`,
      and a `make pnr-xilinx` target that drives Vivado for an `xc7` STA
      report.
- [ ] **Read-while-write hazard documentation.** A read to the same word
      mid-write returns the *old* value (the BRAM is configured for
      "read-first" semantics by virtue of the read register being clocked
      from the cycle-before write address). Document the expected behavior
      and add a directed TB case.

Closed items and the changes that resolved them are recorded in
[§11 Revision History](#11-revision-history).

---

## 11. Revision History

Newest entries on top. Update each _pending_ row with the real commit hash
after `git commit`.

| Date       | Commit    | Summary | Resolved Issues |
|------------|-----------|---------|-----------------|
| _pending_  | _TBD_     | **Full axim_gpio/axim_spi parity rewrite.** Rewrote `hdl/axim_bram.sv` as an AXI4-Lite slave (dropped AXI4 burst signals — `awlen`/`awsize`/`awburst`/`wlast`/`rlast`) with coding-standard conformance per [`CODING_STANDARDS.md`](../../../doc/CODING_STANDARDS.md): `i_`/`o_` port prefixes, `r_`/`c_`/`w_` internal-signal prefixes, named `WRITE_PATH`/`READ_PATH`/`BRAM_WRITE_DECODE`/`GEN_BYTE_LANE` blocks, async-reset sensitivity, `always_ff`/`always_comb`. Byte-strobe support gained by replacing the single `simple_dual_port_memory` instance with `D/8` per-byte-lane instances. Full `A`-bit address decode with `AXI_RESP_SLVERR` on out-of-range reads/writes. Rewrote `hvl/axim_bram_tb.sv` as a directed self-checking AXI4-Lite TB (16 checks / 8 tests). Added `rdl/axim_bram.rdl` (SystemRDL `mem`), `syn/synth.ys` + `make yosys-synth` flow, `ipxact/component.xml` sketch with `usage="memory"`. Updated `Makefile` with `rdl-header`/`rdl-html`/`rdl-ipxact`/`yosys-synth` targets. Rewrote README to follow the axim_gpio template. | • Unit was AXI4-burst nominally but README claimed AXI4-Lite — interface contract was inconsistent <br>• Reset state machine used an 8-cycle hold counter that didn't actually gate handshake outputs per UG1037 <br>• Single-BRAM-instance design ignored partial byte strobes (any non-zero `wstrb` wrote the entire word) <br>• No SLVERR on out-of-range offsets — accesses past the window aliased silently <br>• Internal signal naming used `_r`/`_c` suffixes instead of `r_`/`c_` prefixes <br>• Port names lacked direction prefixes; clocks/resets named `s_axim_clk`/`s_axim_rstn` instead of `i_clk`/`i_rstn` <br>• No `rdl/`, `syn/`, `ipxact/` infrastructure; Makefile lacked PeakRDL / Yosys targets <br>• Testbench used AXI4-burst tasks (`awlen`, `wlast`) that no longer match the AXI4-Lite slave interface |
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
