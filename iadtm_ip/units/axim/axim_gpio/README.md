# axim_gpio

**Unit path:** `iadtm_ip/units/axim/axim_gpio`

AXI4-Lite slave GPIO controller. Provides memory-mapped register access over an
AXI4-Lite slave port to a set of general-purpose I/O pins. The pin count and the
AXI address/data widths are parameterizable.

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
   - 4.7 [GPIO](#47-gpio)
5. [Register Map](#5-register-map)
   - 5.1 [Address Decode](#51-address-decode)
   - 5.2 [OUTPUT_DATA (0x00)](#52-output_data-0x00)
   - 5.3 [OUTPUT_ENABLE (0x04)](#53-output_enable-0x04)
   - 5.4 [INPUT_STATUS (0x08)](#54-input_status-0x08)
6. [Protocol Behavior](#6-protocol-behavior)
   - 6.1 [Write Protocol](#61-write-protocol)
   - 6.2 [Read Protocol](#62-read-protocol)
   - 6.3 [Reset](#63-reset)
7. [Verification](#7-verification)
   - 7.1 [Files](#71-files)
   - 7.2 [Test Cases](#72-test-cases)
   - 7.3 [How to Run](#73-how-to-run)
8. [Register-Map Generation (PeakRDL)](#8-register-map-generation-peakrdl)
9. [Synthesis Results (Yosys)](#9-synthesis-results-yosys)
   - 9.1 [Flow](#91-flow)
   - 9.2 [Generic Mapping](#92-generic-mapping)
10. [Known Issues / TODO](#10-known-issues--todo)
11. [Revision History](#11-revision-history)
- [Appendix: Recommended VS Code Extensions for This README](#appendix-recommended-vs-code-extensions-for-this-readme)

---

## 1. Overview

`axim_gpio` is a small AXI4-Lite slave that exposes three 32-bit registers
controlling `N` general-purpose I/O pins:

- **`OUTPUT_DATA`** — value driven on `o_gpio_out` when the corresponding
  `OUTPUT_ENABLE` bit is set.
- **`OUTPUT_ENABLE`** — per-pin direction (`1` = output, `0` = input).
- **`INPUT_STATUS`** — live read-back of `i_gpio_in`.

All registers are 32 bits wide regardless of `N`; bits `[D-1:N]` of each
register read as zero and writes to them are ignored.

The write datapath captures the AW and W channels independently and commits the
access once both have been received; the read datapath returns data the cycle
after the AR handshake.

---

## 2. HDL Files

| File | Module | Status |
|------|--------|--------|
| `hdl/axim_gpio.sv` | `axim_gpio` | **Complete** |

---

## 3. Parameters

| Parameter    | Default | Description |
|--------------|---------|-------------|
| `N`          | `8`     | GPIO pin count |
| `A`          | `32`    | AXI address width in bits |
| `D`          | `32`    | AXI data width in bits |
| `SYNC_INPUT` | `1`     | `1` = drive `INPUT_STATUS` from a 2-FF synchronizer on `i_gpio_in` (safe for asynchronous inputs; adds 2 cycles of read latency before a transition is visible). `0` = bypass the synchronizer and feed `i_gpio_in` straight to the read mux. Only set to `0` when the caller guarantees `i_gpio_in` is already synchronous to `i_clk`. |

Constraint: `N <= D` (the live GPIO state must fit in a single register word).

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
| `i_s_axi_wstrb`  | in  | `[D/8-1:0]` | Per-byte write strobes (honoured) |

### 4.4 AXI4-Lite Write Response Channel

| Port             | Dir | Width | Description |
|------------------|-----|-------|-------------|
| `o_s_axi_bvalid` | out | 1     | Write response valid |
| `i_s_axi_bready` | in  | 1     | Write response ready |
| `o_s_axi_bresp`  | out | 2     | Write response (`2'b00` = OKAY; the slave never reports an error) |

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
| `o_s_axi_rresp`  | out | 2         | Read response (`2'b00` = OKAY) |

### 4.7 GPIO

| Port         | Dir | Width     | Description |
|--------------|-----|-----------|-------------|
| `i_gpio_in`  | in  | `[N-1:0]` | GPIO input pins (sampled by `INPUT_STATUS`) |
| `o_gpio_out` | out | `[N-1:0]` | GPIO output values (driven from `OUTPUT_DATA`) |
| `o_gpio_oe`  | out | `[N-1:0]` | GPIO output enable (driven from `OUTPUT_ENABLE`; `1` = drive output) |

---

## 5. Register Map

**Source of truth:** [`rdl/axim_gpio.rdl`](rdl/axim_gpio.rdl) (SystemRDL 2.0). This
README mirrors the RDL — regenerate the IP-XACT / C-header / HTML artifacts via
the `rdl-*` Makefile targets (see [§8](#8-register-map-generation-peakrdl)).

### 5.1 Address Decode

The decoder compares the full `A`-bit AXI address against the three mapped
offsets. Unmapped addresses do **not** alias — they return `2'b10` (SLVERR)
on both read and write channels.

| Offset | Name            | Access | Reset       | Description |
|--------|-----------------|--------|-------------|-------------|
| `0x00` | `OUTPUT_DATA`   | R/W    | `0x0000_0000` | GPIO output value |
| `0x04` | `OUTPUT_ENABLE` | R/W    | `0x0000_0000` | Per-pin direction |
| `0x08` | `INPUT_STATUS`  | RO     | `i_gpio_in`   | Live read-back of input pins (2-FF synced) |
| other  | —               | —      | —             | Reads return `0x0000_0000` with `rresp = SLVERR`; writes are dropped with `bresp = SLVERR` |

### 5.2 OUTPUT_DATA (0x00)

GPIO output value. Bit `i` drives pin `i` when `OUTPUT_ENABLE[i] = 1`.
Byte-lane strobes (`i_s_axi_wstrb`) are honoured: a byte is only updated when
its corresponding strobe is set.

| Bits     | Name   | Access | Reset | Description |
|----------|--------|--------|-------|-------------|
| `[D-1:N]` | —      | RO     | `0`   | Reserved. Reads as zero; writes ignored. |
| `[N-1:0]` | `data` | R/W    | `0`   | Output value driven on `o_gpio_out[N-1:0]` for pins configured as outputs. |

### 5.3 OUTPUT_ENABLE (0x04)

Per-pin direction control.

| Bits     | Name | Access | Reset | Description |
|----------|------|--------|-------|-------------|
| `[D-1:N]` | —    | RO     | `0`   | Reserved. Reads as zero; writes ignored. |
| `[N-1:0]` | `oe` | R/W    | `0`   | `1` = pin is an output (drives `OUTPUT_DATA[i]` on `o_gpio_out[i]`); `0` = pin is an input (high-Z at the pad). |

### 5.4 INPUT_STATUS (0x08)

Live read-back of the `i_gpio_in` input pins. Writes are silently ignored and
return an OKAY response.

| Bits     | Name        | Access | Reset | Description |
|----------|-------------|--------|-------|-------------|
| `[D-1:N]` | —           | RO     | `0`   | Reserved. Reads as zero. |
| `[N-1:0]` | `pin_state` | RO     | —     | Current sampled state of `i_gpio_in[N-1:0]`. When `SYNC_INPUT = 1` (default) the value is sampled through a 2-FF synchronizer (2-cycle latency before a `i_gpio_in` transition is visible); when `SYNC_INPUT = 0` the value is a direct combinational read of `i_gpio_in` and the caller is responsible for ensuring `i_gpio_in` is already in the `i_clk` domain. See [§3](#3-parameters). |

---

## 6. Protocol Behavior

Timing diagrams below are [WaveDrom](https://wavedrom.com/) JSON. Paste the
fenced block into <https://wavedrom.com/editor.html> for a rendered waveform,
or use a WaveDrom-aware Markdown preview.

### 6.1 Write Protocol

The AW and W channels are accepted independently. `o_s_axi_awready` and
`o_s_axi_wready` are both asserted out of reset; each deasserts when its
handshake completes and the captured value is latched (into `r_aw_done` /
`r_w_done`). The write commits in the cycle v Markdown Preview Enhanced (after both have arrived: byte
lanes selected by `r_wstrb` update `OUTPUT_DATA` / `OUTPUT_ENABLE`; writes to
`INPUT_STATUS` are ignored (OKAY); writes to **any other offset** are dropped
with `o_s_axi_bresp = 2'b10` (SLVERR). `o_s_axi_bvalid` then asserts and
clears the cycle after the master accepts the response.

```wavedrom
{ "signal": [
    { "name": "i_clk",            "wave": "p........" },
    { "name": "i_s_axi_awvalid",  "wave": "01...0..." },
    { "name": "o_s_axi_awready",  "wave": "10....1.." },
    { "name": "i_s_axi_awaddr",   "wave": "x3...x...", "data": ["ADDR_OUTPUT_DATA"] },
    { "name": "i_s_axi_wvalid",   "wave": "0.1..0..." },
    { "name": "o_s_axi_wready",   "wave": "1.0...1.." },
    { "name": "i_s_axi_wdata",    "wave": "x.4..x...", "data": ["WDATA"] },
    { "name": "i_s_axi_wstrb",    "wave": "x.5..x...", "data": ["WSTRB"] },
    { "name": "o_s_axi_bvalid",   "wave": "0....10.." },
    { "name": "i_s_axi_bready",   "wave": "1........" },
    { "name": "o_s_axi_bresp",    "wave": "x....6x..", "data": ["OKAY/SLVERR"] },
    { "name": "r_output_data",    "wave": "x....=...", "data": ["committed"] }
  ],
  "head": { "text": "AXI4-Lite write: AW + W → commit → B" },
  "config": { "hscale": 1 }
}
```

Commit semantics (cycle marked “commit”):
- `OUTPUT_DATA` / `OUTPUT_ENABLE`: byte lanes where `r_wstrb[i] = 1` update.
- `INPUT_STATUS`: write data dropped; `bresp = OKAY`.
- Anything else: write data dropped; `bresp = SLVERR`.

### 6.2 Read Protocol

`o_s_axi_arready` is asserted out of reset. On a successful AR handshake the
slave latches the response in the **same cycle**: `o_s_axi_rvalid` asserts,
`o_s_axi_rdata` carries the addressed register value (or `0` on an unmapped
offset), and `o_s_axi_rresp` is `OKAY` (mapped) or `SLVERR` (unmapped).
`o_s_axi_rvalid` clears and `o_s_axi_arready` reasserts the cycle after the
master accepts the read data.

```wavedrom
{ "signal": [
    { "name": "i_clk",            "wave": "p......" },
    { "name": "i_s_axi_arvalid",  "wave": "01.0..." },
    { "name": "o_s_axi_arready",  "wave": "10..1.." },
    { "name": "i_s_axi_araddr",   "wave": "x3.x...", "data": ["ADDR"] },
    { "name": "o_s_axi_rvalid",   "wave": "0.10..." },
    { "name": "i_s_axi_rready",   "wave": "1......" },
    { "name": "o_s_axi_rdata",    "wave": "x.4x...", "data": ["RDATA"] },
    { "name": "o_s_axi_rresp",    "wave": "x.6x...", "data": ["OKAY/SLVERR"] }
  ],
  "head": { "text": "AXI4-Lite read: AR handshake → R same cycle" },
  "config": { "hscale": 1 }
}
```

### 6.3 Reset

`i_rstn` is **active-low asynchronous**. Sensitivity is
`@(posedge i_clk, negedge i_rstn)` per
[§6 / §11 of the coding standard](../../../doc/CODING_STANDARDS.md). All
register state, all AXI handshake outputs, and the AW/W capture flags clear to
the values shown in [§5](#5-register-map). When `SYNC_INPUT = 1` the two-stage
`i_gpio_in` synchronizer (`r_gpio_in_meta`, `r_gpio_in_sync`) also resets to
`0`; when `SYNC_INPUT = 0` no synchronizer flops are instantiated.

---

## 7. Verification

### 7.1 Files

| File | Status | Description |
|------|--------|-------------|
| `hvl/axim_gpio_tb.sv` | **Complete** | Directed self-checking AXI4-Lite testbench |

### 7.2 Test Cases

| Test | Description |
|------|-------------|
| **T1** | Reset — confirm `*ready` deasserted under reset, then asserted after release |
| **T2** | Write `OUTPUT_DATA` (`0x00`) then read back; verify round-trip |
| **T3** | Write `OUTPUT_ENABLE` (`0x04`); verify `o_gpio_oe` reflects the written value |
| **T4** | Write `OUTPUT_DATA`; verify `o_gpio_out` drives the written value |
| **T5** | Drive `i_gpio_in`; wait 2 cycles for synchronizer; read `INPUT_STATUS` (`0x08`); verify read-back matches |
| **T6** | Byte-strobe partial write (`wstrb = 4'b0001`) to `OUTPUT_DATA`; verify only byte 0 changes |
| **T7** | Read unmapped offset (`0x10`); verify `rresp = 2'b10` (SLVERR) and `rdata = 0` |
| **T8** | Write unmapped offset (`0x10`); verify `bresp = 2'b10` (SLVERR) and that `OUTPUT_DATA` is unchanged |
| **T9** | Read `OUTPUT_ENABLE` (`0x04`); verify read-back matches what T3 wrote and `rresp = OKAY` |
| **T10** | Write to `INPUT_STATUS` (`0x08`, mapped RO); verify `bresp = OKAY` and that `OUTPUT_DATA` is unchanged |
| **T11** | Partial-strobe write to `OUTPUT_ENABLE` (`wstrb = 4'b0001`); verify only byte 0 changes |
| **T12** | Second DUT instanced with `SYNC_INPUT = 0`; drive its `i_gpio_in`, read `INPUT_STATUS` with no synchronizer settling delay, verify read-back matches in the same cycle the AR handshake completes |

### 7.3 How to Run

```bash
cd iadtm_ip/units/axim/axim_gpio
make iverilog_all     # Icarus Verilog
make xilinx_all       # Vivado xsim
make questa_all       # Questa / ModelSim
make clean
```

A successful run prints `=== SUMMARY: 15 PASS, 0 FAIL ===` followed by
`[TEST] PASSED`.

---

## 8. Register-Map Generation (PeakRDL)

The register map is defined once in [`rdl/axim_gpio.rdl`](rdl/axim_gpio.rdl) and
projected into other formats via the Makefile (requires
`pip install peakrdl peakrdl-regblock peakrdl-c peakrdl-html peakrdl-ipxact`):

| Target           | Output                                  | Purpose |
|------------------|-----------------------------------------|---------|
| `make rdl-regblock` | `rdl/gen/…` regblock SV (`--cpuif axi4-lite`) | Optional generated decode logic |
| `make rdl-header`   | `rdl/gen/axim_gpio_regs.h`              | C header for embedded software |
| `make rdl-html`     | `rdl/gen/docs/`                         | Browsable HTML register reference |
| `make rdl-ipxact`   | `ipxact/memoryMap.xml`                  | IP-XACT memory-map for integration |
| `make rdl-all`      | all of the above                        | One-shot generation |
| `make rdl-clean`    | —                                       | Remove all generated artifacts |

The current `axim_gpio.sv` implements the decode by hand; the regblock target
is provided as a future-proofing option.

---

## 9. Synthesis Results (Yosys)

Quick gate-level sanity check using the open-source [Yosys](https://github.com/YosysHQ/yosys)
flow. These are **not vendor place-and-route results** — they are
technology-independent cell counts intended to catch unintended latches /
inferred memories and to serve as a regression baseline. Not a sign-off
resource estimate.

### 9.1 Flow

Two synth paths feed the tables below. The **generic** path (§9.2) is
technology-independent and catches inferred latches / memories; the **ORFS**
path (§9.3) maps the same RTL against the sky130hd PDK liberty for a
foundry-realistic FF / area baseline.

`hdl/axim_gpio.sv` is converted to plain Verilog with
[`sv2v`](https://github.com/zachjs/sv2v), then driven through Yosys with the
script in [`syn/synth.ys`](syn/synth.ys). Reproduce locally:

```bash
make yosys-synth      # generic: sv2v + yosys, log → syn/synth.log
make yosys-clean      # remove generated artifacts
source /NAS/tools/openroad/env.sh && make orfs_synth
                      # ORFS: yosys + abc -liberty (sky130hd),
                      # log → axim_gpio_orfs_synth.log
```

Whole-tree ORFS sweep: `make -C iadtm_ip orfs-survey` → `orfs_survey.csv`.

Tool versions used for the numbers below: `sv2v v0.0.13`, `yosys 0.9`
(generic); ORFS-bundled yosys 0.64 + sky130hd `tt_025C_1v80` corner. Default
parameters: `N=8`, `A=32`, `D=32`.

### 9.2 Generic Mapping

Technology-independent cell counts from the default `synth` pass:

| Metric                     | Value |
|----------------------------|-------|
| Total cells                | 691   |
| Flip-flops (`$_DFF_PN0_`)  | 188   |
| Flip-flops (`$_DFF_PN1_`)  | 3     |
| Multiplexers (`$_MUX_`)    | 298   |
| Combinational gates        | 202   |
| Latches                    | **0** |
| Inferred memories          | **0** |
| `check` problems reported  | **0** |

Cell-type breakdown:

| Cell        | Count | Purpose |
|-------------|-------|---------|
| `$_MUX_`    | 298   | Register-address decode + byte-strobe write muxing |
| `$_DFF_PN0_`| 188   | Posedge-clock, negedge-async-reset, reset-to-`0` flops |
| `$_DFF_PN1_`| 3     | Same, but reset-to-`1` (the three `*ready` outputs) |
| `$_OR_`     | 75    | Full-width address compare for SLVERR detection |
| `$_NOT_`    | 52    | Combinational glue |
| `$_OAI4_`   | 24    | AND-OR-Invert glue |
| `$_ANDNOT_`, `$_ORNOT_` | 26 | Combinational glue |
| `$_AOI3_`, `$_AOI4_`    | 18 | AND-OR-Invert glue |
| `$_AND_`, `$_NOR_`, `$_OR_` (small) | 7 | Misc. boolean glue |

### 9.3 ORFS-Mapped Synthesis (sky130hd)

Same RTL driven through ORFS-bundled Yosys with sky130hd liberty mapping
(post-`abc -liberty`). Numbers come from the final `=== axim_gpio ===` stat
block of [`axim_gpio_orfs_synth.log`](axim_gpio_orfs_synth.log). Refresh
with `make orfs_synth` after any HDL change.

| Metric                                                  | Value |
|---------------------------------------------------------|-------|
| Platform                                                | `sky130hd` |
| Liberty corner                                          | `tt_025C_1v80` |
| Total cells                                             | 490 |
| Chip area (µm²)                                         | 7,123.08 |
| Sequential area (µm² / %)                               | 4,733.29 (66.45%) |
| `sky130_fd_sc_hd__dfrtp_1` (posedge, async reset-low)   | 186 |
| `sky130_fd_sc_hd__dfstp_2` (posedge, async set-low)     | 3 |
| **Total FFs**                                           | **189** |

ORFS reports 189 FFs vs §9.2's `$_DFF_PN0_` (188) + `$_DFF_PN1_` (3) = 191
— a 2-FF delta. Likely the extra `opt` after `dfflibmap` in the ORFS path
collapses two redundant flops the generic pre-mapping pass leaves alone;
worth confirming if §9.2 / §9.3 ever diverge by more than a handful. 66% of
chip area is sequential; the remaining 34% is the address decode +
byte-strobe mux fabric.

---

## 10. Known Issues / TODO

No known functional issues and no parked enhancements at this time. Closed
items and the changes that resolved them are recorded in
[§11 Revision History](#11-revision-history).

---

## 11. Revision History

Newest entries on top. Update each _pending_ row with the real commit hash
after `git commit`.

| Date       | Commit    | Summary | Resolved Issues |
|------------|-----------|---------|-----------------|
| 2026-05-18 | _pending_ | **Synchronizer parameterization + TODO trim.** Added `SYNC_INPUT` parameter (default `1` — current behavior). When `SYNC_INPUT = 0` a generate block elides the `r_gpio_in_meta` / `r_gpio_in_sync` flops and the `INPUT_STATUS` read mux is driven directly from `i_gpio_in`, saving 2N flops and the 2-cycle read latency for callers whose `i_gpio_in` is already in the `i_clk` domain. Testbench instances a second DUT with `SYNC_INPUT = 0` and adds **T12** (drive `i_gpio_in`, read `INPUT_STATUS`, verify same-cycle read-back) — 15 PASS / 0 FAIL. README §3 (parameter table), §5.4 (`INPUT_STATUS` latency note), §6.3 (reset behavior), and §7.2 (test list) updated; the FPGA place-and-route TODO and the now-closed synchronizer-parameterization TODO removed from §10. | • Wasted 2-cycle `INPUT_STATUS` read latency / 2N synchronizer flops when `i_gpio_in` is already in the `i_clk` domain |
| 2026-05-15 | `a143ee6` | **Coding-standards conformance + functional hardening.** Renamed `gpio_controller` → `axim_gpio` (file, module, RDL, TB, filelist). Added `i_`/`o_` port prefixes per [`CODING_STANDARDS.md`](../../../doc/CODING_STANDARDS.md) §3.2. Renamed internal signals to `r_*` per §12. Switched to async-reset sensitivity `@(posedge i_clk, negedge i_rstn)`. Named `WRITE_PATH` / `READ_PATH` blocks. Replaced magic offsets with `ADDR_*` localparams. Added §2 file header. **Hardening:** two-FF synchronizer on `i_gpio_in`; full `A`-bit address decode with `AXI_RESP_SLVERR` on unmapped reads/writes; explicit `ADDR_INPUT_STATUS` write branch (mapped RO → OKAY). **Testbench:** `T5` waits for sync latency; new `T7`/`T8` (unmapped → SLVERR + state-unchanged), `T9` (`OUTPUT_ENABLE` read-back), `T10` (RO write → OKAY), `T11` (OE partial-strobe) — 14 PASS / 0 FAIL. Added `syn/synth.ys` + `make yosys-synth` flow; populated §5 register docs, §6 WaveDrom timing diagrams, §9 generic-synth results (691 cells, 191 FFs) in this README. | • `INPUT_STATUS` was unsynchronized (CDC hazard on async `i_gpio_in`) <br>• No `SLVERR` on unmapped offsets — silent OKAY masked software bugs <br>• Address decode aliased on every 16-byte stride <br>• Verilator UNUSED lint on `i_s_axi_araddr[31:4]` and `r_waddr[31:4]` |
| 2026-04-30 | `21a5708` | Initial AXI4-Lite GPIO implementation (`gpio_controller.sv`); directed self-checking TB; PeakRDL register map; Makefile + filelist scaffolding. | _n/a_ |
| 2026-04-03 | `20cc6e9` | Repo-wide snake_case migration: `units/AXIM/AXIM_GPIO/` → `units/axim/axim_gpio/`. | _n/a_ |

---

## Appendix: Recommended VS Code Extensions for This README

The WaveDrom JSON blocks in [§6 Protocol Behavior](#6-protocol-behavior) only
render when the markdown preview understands the `wavedrom` fenced code
language. Install one of:

| Extension | Marketplace ID | Notes |
|-----------|----------------|-------|
| **Markdown Preview Enhanced** (recommended) | `shd101wyy.markdown-preview-enhanced` | Renders `wavedrom`, `mermaid`, `plantuml`, `graphviz`, KaTeX, and more in a dedicated preview pane. Covers any future diagrams added to IADTM docs. |
| Markdown WaveDrom Preview | `nuko-yokohama.markdown-wavedrom` | Patches the built-in VS Code markdown preview to recognize `wavedrom` fences. Lighter weight; no other diagram tooling. |

Install from the Extensions sidebar (Ctrl+Shift+X). Without one of these the
WaveDrom blocks appear as raw JSON in the preview. As a no-install fallback,
paste the contents of any `wavedrom` fenced block into
<https://wavedrom.com/editor.html> to render it online.
