# simple_dual_port_memory

**Unit path:** `iadtm_ip/units/memory/simple_dual_port_memory`

Single-clock simple dual-port RAM. One write-only port and one read-only
port share the same clock (`i_clk`). Supports per-byte write strobes
(`i_wstrb`), registered or combinational read output (`SYNC_READ`),
optional synchronous reset of the read register (`RESET_RDAT` + `i_rstn`),
and `$readmemh`-based memory pre-loading (`MEM_INIT_FILE`). The memory
array is inferred as Block RAM (BRAM) on Xilinx / Intel FPGAs and as a
single `$mem_v2` cell in both the generic Yosys and ORFS-mapped synthesis
flows (see §9). This is **not** a true dual-port RAM — each port serves a
single function so there is no read-during-write hazard to manage.

---

## Table of Contents

1. [Overview](#1-overview)
2. [HDL Files](#2-hdl-files)
3. [Parameters](#3-parameters)
4. [Port Map](#4-port-map)
   - 4.1 [Clocks and Resets](#41-clocks-and-resets)
   - 4.2 [Write Interface](#42-write-interface)
   - 4.3 [Read Interface](#43-read-interface)
6. [Protocol Behavior](#6-protocol-behavior)
   - 6.1 [Write Protocol](#61-write-protocol)
   - 6.2 [Read Protocol](#62-read-protocol)
   - 6.3 [Reset](#63-reset)
   - 6.4 [Memory Pre-Load (`MEM_INIT_FILE`)](#64-memory-pre-load-mem_init_file)
7. [Verification](#7-verification)
   - 7.1 [Files](#71-files)
   - 7.2 [Test Cases](#72-test-cases)
   - 7.3 [How to Run](#73-how-to-run)
9. [Synthesis Results (Yosys)](#9-synthesis-results-yosys)
   - 9.1 [Flow](#91-flow)
   - 9.2 [Generic Mapping](#92-generic-mapping)
   - 9.3 [ORFS-Mapped Synthesis (sky130hd)](#93-orfs-mapped-synthesis-sky130hd)
10. [Known Issues / TODO](#10-known-issues--todo)
11. [Revision History](#11-revision-history)

§5 (Register Map) and §8 (PeakRDL) are intentionally omitted — this unit
has no memory-mapped registers and no `rdl/*.rdl` source.

---

## 1. Overview

`simple_dual_port_memory` exposes one write port (`i_wadr`, `i_wena`,
`i_wstrb`, `i_wdat`) and one read port (`i_radr`, `i_rena`, `o_rdat`)
sharing a single clock. The internal array is declared as
`reg [D-1:0] mem [0:N-1]` and is expected to map onto a vendor BRAM
primitive — Xilinx `RAMB18E1`/`RAMB36E1` in simple-dual-port mode,
Intel M20K/M10K, or an OpenRAM-generated macro for ASIC flows.

Key features:

- **Per-byte write strobes** (`i_wstrb[(D+7)/8-1:0]`) let a caller merge
  a byte-level update without a read-modify-write. Tie all-ones for a
  whole-word write (no behavioural change vs. the strobe-less form).
- **`SYNC_READ` parameter** picks between registered (1-cycle latency,
  default) and combinational read.
- **`RESET_RDAT` + `i_rstn`** optionally clears the `o_rdat` hold
  register on a synchronous reset. Default off (no extra mux, BRAM-style
  read port). Only effective when `SYNC_READ = 1`.
- **`MEM_INIT_FILE`** runs `$readmemh` at elaboration when set,
  preloading the array from a hex file. Default empty (sim-only
  zero-init under `// synthesis translate_off`).

```mermaid
flowchart LR
    subgraph "Write Port"
        WD["i_wdat[D-1:0]"] --> WP["Write\nLogic"]
        WA["i_wadr[A-1:0]"] --> WP
        WE["i_wena"] --> WP
        WS["i_wstrb[B-1:0]"] --> WP
    end
    subgraph Storage
        WP -->|"mem[i_wadr][b*8+:8] ← i_wdat[b*8+:8]\n(for each strobed byte b)"| MEM["mem[0:N-1]\n(D bits wide)"]
    end
    subgraph "Read Port"
        MEM -->|"o_rdat ← mem[i_radr]"| RP["Read\nRegister\n(optional reset via i_rstn)"]
        RA["i_radr[A-1:0]"] --> RP
        RE["i_rena"] --> RP
        RST["i_rstn"] -.-> RP
        RP --> RD["o_rdat[D-1:0]"]
    end
    CLK["i_clk"] -.-> WP
    CLK -.-> RP
```

---

## 2. HDL Files

| File | Module | Status |
|------|--------|--------|
| `hdl/simple_dual_port_memory.sv` | `simple_dual_port_memory` | **Complete** — single-clock dual-port array; per-byte strobes, optional read-port reset, optional `$readmemh` preload |

---

## 3. Parameters

| Parameter         | Type      | Default | Description |
|-------------------|-----------|---------|-------------|
| `D`               | `int`     | 32      | Data bus width in bits. Must be a multiple of 8 when any bit of `i_wstrb` is ever de-asserted (i.e. sub-word writes are used). |
| `N`               | `int`     | 1024    | Number of words in the RAM |
| `SYNC_READ`       | `bit`     | `1`     | `1` = registered read (1-cycle latency); `0` = combinational read |
| `RESET_RDAT`      | `bit`     | `0`     | `1` = `i_rstn` synchronously clears `o_rdat` to 0 (`SYNC_READ = 1` only). `0` = no read-port reset (BRAM-style — `i_rstn` ignored) |
| `MEM_INIT_FILE`   | untyped   | `""`    | Non-empty string ⇒ `$readmemh(MEM_INIT_FILE, mem)` runs at elaboration. Empty ⇒ array is zero-initialised in simulation only (uninitialised on real silicon, matching vendor BRAM behaviour). |

Derived constants:

| Constant | Formula     | Description                                    |
|----------|-------------|------------------------------------------------|
| `B`      | `(D + 7)/8` | Byte-enable width (`i_wstrb` width)            |

---

## 4. Port Map

All ports follow the IADTM coding-standard direction prefix convention
(`i_` = input, `o_` = output). See
[`iadtm_ip/doc/CODING_STANDARDS.md`](../../../doc/CODING_STANDARDS.md).

### 4.1 Clocks and Resets

| Port     | Dir | Width | Description |
|----------|-----|-------|-------------|
| `i_clk`  | in  | 1     | Clock — both write and read ports |
| `i_rstn` | in  | 1     | Active-low synchronous reset. Only effective when `RESET_RDAT = 1` && `SYNC_READ = 1`; tie high if unused. Memory contents are *not* cleared regardless. |

### 4.2 Write Interface

| Port      | Dir | Width             | Description    |
|-----------|-----|-------------------|----------------|
| `i_wadr`  | in  | `[$clog2(N)-1:0]` | Write address  |
| `i_wena`  | in  | 1                 | Write enable (master gate over the whole-word write) |
| `i_wstrb` | in  | `[B-1:0]`         | Per-byte write strobes. Bit `b` set ⇒ `mem[i_wadr][b*8 +: 8]` updates from `i_wdat[b*8 +: 8]`. Tie all-ones for a whole-word write. |
| `i_wdat`  | in  | `[D-1:0]`         | Write data bus |

### 4.3 Read Interface

| Port     | Dir | Width             | Description                                                        |
|----------|-----|-------------------|--------------------------------------------------------------------|
| `i_radr` | in  | `[$clog2(N)-1:0]` | Read address                                                       |
| `i_rena` | in  | 1                 | Read enable (gates output register update when `SYNC_READ=1`)      |
| `o_rdat` | out | `[D-1:0]`         | Read data (`SYNC_READ=1`: registered 1-cycle; `SYNC_READ=0`: comb) |

---

## 6. Protocol Behavior

```mermaid
sequenceDiagram
    participant W as Writer
    participant MEM as mem[]
    participant R as Reader

    Note over W,R: Whole-word write
    W->>MEM: i_wena=1, i_wstrb=all-ones, i_wadr=A, i_wdat=X
    Note over MEM: posedge i_clk: mem[A] ← X

    Note over W,R: Byte-enable merge (D=32, i_wstrb=4'b0101)
    W->>MEM: i_wena=1, i_wadr=A, i_wstrb=0101, i_wdat=Y
    Note over MEM: posedge i_clk: bytes 0,2 ← Y[7:0],Y[23:16]<br/>bytes 1,3 untouched

    Note over W,R: Read Operation (SYNC_READ=1)
    R->>MEM: i_rena=1, i_radr=A
    Note over MEM: posedge i_clk: o_rdat ← mem[A]
    MEM-->>R: o_rdat = merged value (1 cycle latency)

    Note over W,R: RESET_RDAT=1, i_rstn=0
    R->>MEM: i_rstn=0
    Note over MEM: posedge i_clk: o_rdat ← 0
```

### 6.1 Write Protocol

| `i_clk` edge | `i_wena` | `i_wstrb` | `i_wadr` | `i_wdat` | Action                                                   |
|--------------|----------|-----------|----------|----------|----------------------------------------------------------|
| posedge      | 1        | all-ones  | addr     | data     | `mem[addr] ← data` (whole-word write)                    |
| posedge      | 1        | partial   | addr     | data     | For each `b` where `i_wstrb[b]=1`: `mem[addr][b*8 +: 8] ← data[b*8 +: 8]` |
| posedge      | 1        | all-zeros | addr     | —        | No bytes update (functionally a no-op write — prefer `i_wena = 0`) |
| posedge      | 0        | x         | —        | —        | No write                                                 |

**Write latency:** 1 clock cycle. Write data is visible on `o_rdat` one
`i_clk` cycle after the write edge commits it. If `i_wena=1` and
`i_rena=1` target the **same address** on the same clock edge, the read
captures the *old* value (read-before-write behaviour).

### 6.2 Read Protocol

| `i_clk` edge | `i_rstn` | `i_rena` | `i_radr` | `o_rdat` (after edge) | Action                            |
|--------------|----------|----------|----------|------------------------|-----------------------------------|
| posedge      | 1        | 1        | addr     | `mem[addr]`            | Output register updates           |
| posedge      | 1        | 0        | —        | (held)                 | Output register retains old value |
| posedge      | 0        | x        | x        | 0                      | Reset (only when `RESET_RDAT = 1`)|

**Read latency:** 1 clock cycle when `SYNC_READ = 1`; 0 cycles when
`SYNC_READ = 0` (combinational read — `o_rdat` always equals
`mem[i_radr]`).

Cycle-accurate example (`SYNC_READ = 1`, `RESET_RDAT = 0`):

| Cycle | `i_wena` | `i_wstrb` | `i_wadr` | `i_wdat`   | `i_rena` | `i_radr` | `o_rdat`   |
|-------|----------|-----------|----------|------------|----------|----------|------------|
| 0     | 1        | 4'b1111   | 0x300    | 0xAABB_CCDD| 0        | —        | 0x0000_0000|
| 1     | 1        | 4'b0101   | 0x300    | 0x0011_2233| 1        | 0x300    | 0x0000_0000|
| 2     | 0        | —         | —        | —          | 1        | 0x300    | 0xAA11_CC33|
| 3     | 0        | —         | —        | —          | 1        | 0x300    | 0xAA11_CC33|

Bytes 0 and 2 (LSB and the third byte from LSB) were merged on cycle 1
because `i_wstrb = 4'b0101`; bytes 1 and 3 kept their original values.

### 6.3 Reset

When `RESET_RDAT = 0` (default), the unit has *no* effective reset — the
read register and memory contents are uninitialised at power-up, matching
vendor BRAM primitive behaviour. `i_rstn` is ignored; tie it high.

When `RESET_RDAT = 1`, `i_rstn = 0` synchronously clears `o_rdat` to zero
on the next `i_clk` rising edge. Memory contents are still not reset.
Setting `RESET_RDAT = 1` adds a 2-to-1 mux ahead of the read-port flop —
on most FPGAs this is the BRAM primitive's `SSR`/`SRVAL` input, so BRAM
inference is preserved; on ASIC flows the mux costs a few cells.

### 6.4 Memory Pre-Load (`MEM_INIT_FILE`)

When `MEM_INIT_FILE` is non-empty, the module runs `$readmemh` at
elaboration, populating the array from the hex file. The path is
resolved relative to the simulator's current working directory; pass an
absolute path or a directory-prefixed relative path (e.g.
`"hvl/init.hex"`) for portability across `iverilog`, `xsim`, and
`vsim`. The hex file must contain one word (D-bit value, MSB-first) per
line, addressed starting at index 0.

For synthesis: Xilinx and Intel back-ends both honour `$readmemh` and
embed the contents in the BRAM `INIT_xx` attributes. Yosys / ORFS see
the read as a regular SV construct and apply it to the `$mem_v2` cell
during elaboration; downstream tools that consume the JSON / netlist
can extract the initial state.

When `MEM_INIT_FILE = ""` (default), there is no `$readmemh` call. The
array is zero-initialised in simulation only (under `// synthesis
translate_off`); on real silicon it powers up to whatever the BRAM
primitive's default is.

---

## 7. Verification

### 7.1 Files

| File | Status | Description |
|------|--------|-------------|
| `hvl/simple_dual_port_memory_tb.sv` | **Complete** | Directed self-checking testbench; four DUT instances exercising all parameter combinations |
| `hvl/simple_dual_port_memory_init.hex` | **Complete** | 4-line preload file used by T9 (`MEM_INIT_FILE` verification) |

### 7.2 Test Cases

| Test  | DUT                                               | Description |
|-------|---------------------------------------------------|-------------|
| T1    | `SYNC_READ=1`                                     | Write 8 entries; read each back; verify value |
| T2    | `SYNC_READ=1`                                     | Overwrite 3 entries; verify new values |
| T3    | `SYNC_READ=1`                                     | Assert `i_rena=0`; verify `o_rdat` holds previous value |
| T4    | `SYNC_READ=1`                                     | Single write at `0x100`, single read back |
| T5    | `SYNC_READ=0`                                     | Write then read combinationally — `o_rdat` valid without a clock edge |
| T6    | `SYNC_READ=0`                                     | Switch `i_radr` between two written addresses; verify output changes immediately |
| T7    | `SYNC_READ=1`                                     | Pre-load `0xAABB_CCDD` at `0x300`; merge `0x0011_2233` with `i_wstrb=4'b0101`; verify final value `0xAA11_CC33` (bytes 1 and 3 untouched) |
| T8    | `SYNC_READ=1, RESET_RDAT=1`                       | Load `0xCAFE_F00D`; pulse `i_rstn=0` for one cycle; verify `o_rdat` → `0x0` |
| T9    | `SYNC_READ=1, MEM_INIT_FILE="hvl/...init.hex"`     | Read addresses 0..3; verify each returns the value from the hex file (`0x11111111`, `0x22222222`, `0x33333333`, `0x44444444`) |

Test summary on the last run: **24 PASS, 0 FAIL**.

### 7.3 How to Run

```bash
cd iadtm_ip/units/memory/simple_dual_port_memory
make iverilog_all      # icarus + vvp
make xilinx_all        # xvlog + xelab + xsim
make questa_all        # vlib + vlog + vsim
```

---

## 9. Synthesis Results (Yosys)

This unit's storage is the inferred memory; the only non-storage cells
are the per-byte write-enable AND gates that gate `i_wena` with each
`i_wstrb[b]`. With `i_wstrb` tied all-ones, those gates collapse away.

### 9.1 Flow

Two synth paths feed the tables below. The **generic** path (§9.2) is
technology-independent and catches inferred latches / memories; the **ORFS**
path (§9.3) maps the same RTL against the sky130hd PDK liberty for a
foundry-realistic FF / area baseline. This unit sets
`ORFS_PRESERVE_MEMORIES := 1` and uses a `synth -run :fine` pipeline in
[`syn/synth.ys`](syn/synth.ys) so both flows preserve the SDPRAM as a
`$mem_v2` cell — without that, `synth`'s `memory_map` pass would expand
the array into `N × D = 1024 × 32 = 32,768` discrete flip-flops.

`hdl/simple_dual_port_memory.sv` is converted to plain Verilog with
[`sv2v`](https://github.com/zachjs/sv2v), then driven through Yosys with
the script in [`syn/synth.ys`](syn/synth.ys). Reproduce locally:

```bash
make yosys-synth      # generic: sv2v + yosys, log → syn/synth.log
make yosys-clean      # remove generated artifacts
source /NAS/tools/openroad/env.sh && make orfs_synth
                      # ORFS: yosys + abc -liberty (sky130hd),
                      # log → simple_dual_port_memory_orfs_synth.log
```

Whole-tree ORFS sweep: `make -C iadtm_ip orfs-survey` → `orfs_survey.csv`.

Tool versions used for the numbers below: `sv2v v0.0.13`, `yosys 0.9`
(generic); ORFS-bundled yosys 0.64 + sky130hd `tt_025C_1v80` corner.
Default parameters: `D=32`, `N=1024`, `SYNC_READ=1`, `RESET_RDAT=0`,
`MEM_INIT_FILE=""`.

### 9.2 Generic Mapping

Technology-independent cell counts from the modified `synth` pass:

| Metric                          | Value |
|---------------------------------|-------|
| Total cells                     | 5     |
| Flip-flops (`$_DFF_PN0_`)       | 0     |
| Flip-flops (`$_DFF_PN1_`)       | 0     |
| Multiplexers (`$_MUX_`)         | 0     |
| Combinational gates (`$_AND_`)  | 4     |
| Latches                         | **0** |
| Inferred memories (`$mem_v2`)   | **1** *(intended — see prose)* |
| `check` problems reported       | **0** |

The 4 `$_AND_` cells are the per-byte write-enable demux:
`mem[i_wadr][b*8 +: 8]` only updates when both `i_wena = 1` and
`i_wstrb[b] = 1`. With `i_wstrb` tied to all-ones in a parent module,
those ANDs collapse to wires during optimisation in the parent's synth
context (visible in axim_bram's §9.3 where 4 SDPRAM lanes contribute 0
extra combinational cells). The single `$mem_v2` cell is the design
intent — the `reg [D-1:0] mem [0:N-1]` declaration in
[`hdl/simple_dual_port_memory.sv`](hdl/simple_dual_port_memory.sv). The
read-port hold register (`o_rdat`) is folded into the memory's
synchronous read port by Yosys's `memory_dff` pass — that is why no
discrete `$_DFF_*` cells appear.

### 9.3 ORFS-Mapped Synthesis (sky130hd)

Same RTL driven through ORFS-bundled Yosys with sky130hd liberty mapping.
Numbers come from the final `=== simple_dual_port_memory ===` stat block
of
[`simple_dual_port_memory_orfs_synth.log`](simple_dual_port_memory_orfs_synth.log);
RAM-block parameters come from
[`simple_dual_port_memory_orfs.json`](simple_dual_port_memory_orfs.json).

| Metric                                   | Value |
|------------------------------------------|-------|
| Platform                                 | `sky130hd` |
| Liberty corner                           | `tt_025C_1v80` |
| Total cells                              | 5 |
| Chip area (µm²)                          | 25.024 *(combinational AND gates only; `$mem_v2` area unknown)* |
| Sequential area (µm² / %)                | 0.00 (0.00%) |
| **Total FFs**                            | **0** |
| Inferred RAM blocks (`$mem_v2`)          | 1 |
| RAM bits stored                          | 32,768 (4 KiB) |

The 4× `sky130_fd_sc_hd__and2_0` cells are the per-byte
`i_wena & i_wstrb[b]` gates from §9.2 mapped to a standard-cell AND.
Sky130hd has no native SRAM macro, so the ORFS flow reports the array's
liberty area as "unknown" — in a real ASIC flow this `$mem_v2` would be
replaced by an OpenRAM-generated macro of the requested geometry.

---

## 10. Known Issues / TODO

No known functional issues. Optional enhancements parked for later:

- [ ] **Read-port byte enables.** Mirror `i_wstrb` on the read side as
      `i_rstrb` so a caller can pull only the bytes it needs (saves
      switching power on wide read ports). Today the read port always
      drives the full `D`-bit `o_rdat`.
- [ ] **Asymmetric port widths.** Today both ports are `D` bits wide;
      Xilinx BRAMs (and many ASIC SRAMs) support narrow-write / wide-read
      or vice-versa via the primitive's `WRITE_MODE`. A
      `WRITE_WIDTH` / `READ_WIDTH` pair of parameters would let the
      synthesiser pick that mode.
- [ ] **Error-injection port for production diagnostics.** Add a
      compile-time `INJECT_PORT` gate that XORs a one-hot mask into
      `o_rdat` between the memory and the output register — useful for
      self-test sequences without a wclk-side wrapper. Mirrors the
      similar TODO in [`ecc_memory`](../ecc_memory/README.md).

---

## 11. Revision History

| Date       | Author         | Summary | Resolved Issues |
|------------|----------------|---------|-----------------|
| 2025-07-24 | Kyle Gilsdorf  | Initial design. | — |
| 2026-02-25 | GitHub Copilot | Fix-up pass on the HDL: 8 bugs cleared. | • Wrong `$clog2` argument<br>• Port-name mismatch with TB<br>• `negedge` read clock<br>• Unused `rena` signal<br>• Blocking assign in clocked block<br>• Dead reset port<br>• `synthesis translate_off` pragma typo<br>• Misleading WRITE_FIRST description |
| 2026-05-08 | GitHub Copilot | README aligned to actual HDL: single-clock design (`i_clk`), correct port names, added `SYNC_READ` parameter; removed incorrect dual-clock/CDC description. | • Stale port names in README<br>• Missing `SYNC_READ` description<br>• Stale dual-clock prose |
| 2026-05-08 | GitHub Copilot | Testbench extended with `u_dut_comb` (`SYNC_READ=0`) instance and tests T5/T6 (combinational read, immediate address switch). | • Coverage gap on `SYNC_READ=0` |
| 2026-05-18 | Kyle Gilsdorf  | README restructured to README_STANDARD §1–§11 form; added §9.1/§9.2/§9.3 ORFS-preserve-memories synthesis flow and memory-block accounting. | • Non-conforming doc layout<br>• Missing ORFS / Yosys synthesis results |
| 2026-05-18 | Kyle Gilsdorf  | Closed all three §10 enhancements: added per-byte write strobes (`i_wstrb`), optional synchronous reset of `o_rdat` (`RESET_RDAT` + `i_rstn`), and `$readmemh` preload (`MEM_INIT_FILE`). Extended testbench from 6 → 24 directed PASS cases (T7 byte-enable, T8 RESET_RDAT, T9 MEM_INIT_FILE). axim_bram lane instantiations updated to pass the new ports; foundry-realistic FF / area unchanged because byte-strobe is tied all-ones inside the per-lane wrapper. | • [closed] Byte-enable write port — `i_wstrb`<br>• [closed] Optional reset on `o_rdat` — `RESET_RDAT` + `i_rstn`<br>• [closed] Initial-contents support — `MEM_INIT_FILE` |
