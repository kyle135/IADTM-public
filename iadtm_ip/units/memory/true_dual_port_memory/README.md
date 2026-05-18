# true_dual_port_memory

**Unit path:** `iadtm_ip/units/memory/true_dual_port_memory`

Symmetric true dual-port memory. Two independent ports — A and B — each
with its own clock, sync reset, address, chip-enable, write-enable,
byte-strobes, write-data, and read-data. **Either port can read OR
write any address** on its own clock edge; the two ports operate in
parallel and can target the same or different addresses. Read-during-
write semantics are **READ_FIRST** (the read register receives the
PREVIOUS value of `mem[adr]` when a write commits on the same edge).
Concurrent same-address writes from both ports are a hardware collision
and the resulting stored value is undefined — the integrator must
prevent this.

The coding style infers Xilinx BRAM (`RAMB18E1`/`RAMB36E1`) and Intel
M20K/M10K primitives in true-dual-port mode; in the open-source flows
(§9) the array is preserved as a single `$mem_v2` cell whose two
ports attach to `i_aclk` and `i_bclk`.

---

## Table of Contents

1. [Overview](#1-overview)
2. [HDL Files](#2-hdl-files)
3. [Parameters](#3-parameters)
4. [Port Map](#4-port-map)
   - 4.1 [Port A](#41-port-a)
   - 4.2 [Port B](#42-port-b)
6. [Protocol Behavior](#6-protocol-behavior)
   - 6.1 [Read / Write Truth Table (per port)](#61-read--write-truth-table-per-port)
   - 6.2 [READ_FIRST Semantics](#62-read_first-semantics)
   - 6.3 [Simultaneous A / B Access Rules](#63-simultaneous-a--b-access-rules)
   - 6.4 [Reset](#64-reset)
   - 6.5 [Memory Pre-Load (`MEM_INIT_FILE`)](#65-memory-pre-load-mem_init_file)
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

`true_dual_port_memory` exposes two symmetric R/W ports — Port A
(`i_aclk` domain) and Port B (`i_bclk` domain). Each port presents the
same shape: a clock, an active-low sync reset (only effective when
`RESET_RDAT = 1`), an address, a chip-enable, a write-enable, per-byte
write strobes, a write-data bus, and a read-data output. On a rising
edge of `i_xclk` with `i_xena = 1`:

- the read register `o_xrdat` is updated with the OLD `mem[i_xadr]`
  (READ_FIRST), then
- if `i_xwena = 1`, for each byte `b` where `i_xwstrb[b] = 1`,
  `mem[i_xadr][b*8 +: 8]` is updated with `i_xwdat[b*8 +: 8]`.

The two ports operate independently on their own clocks, allowing a
typical async-FIFO use case (Port A is the write side, Port B is the
read side) or a true symmetric usage where both ports can read and
write at will. The companion `fifo_asynchronous` module wires this RAM
as write-A / read-B; integrators with a different topology drive both
ports' write-enables directly.

```mermaid
flowchart LR
    subgraph "Port A (i_aclk)"
        AWD["i_awdat[D-1:0]"] --> PA["Port A\nRead/Write"]
        AWS["i_awstrb[B-1:0]"] --> PA
        AAD["i_aadr"] --> PA
        AEN["i_aena"] --> PA
        AWE["i_awena"] --> PA
        ARST["i_arstn"] -.-> PA
        ACLK["i_aclk"] -.-> PA
        PA --> ARD["o_ardat[D-1:0]"]
    end
    subgraph Storage
        PA <-->|"READ_FIRST"| MEM["mem[0:N-1]\n(D bits wide)"]
        MEM <-->|"READ_FIRST"| PB
    end
    subgraph "Port B (i_bclk)"
        BWD["i_bwdat[D-1:0]"] --> PB["Port B\nRead/Write"]
        BWS["i_bwstrb[B-1:0]"] --> PB
        BAD["i_badr"] --> PB
        BEN["i_bena"] --> PB
        BWE["i_bwena"] --> PB
        BRST["i_brstn"] -.-> PB
        BCLK["i_bclk"] -.-> PB
        PB --> BRD["o_brdat[D-1:0]"]
    end
```

```
   Port A                                              Port B
  .-------------------.     .---------------------.   .-------------------.
  | i_aclk  o_ardat[D]|<----|                     |-->| o_brdat[D] i_bclk |
  | i_aadr            |     |   mem[0:N-1]        |   |          i_badr   |
  | i_aena            |---->|   (D bits wide)     |<--| i_bena            |
  | i_awena           |     |                     |   |          i_bwena  |
  | i_awstrb[B]       |---->'---------------------'<--| i_bwstrb[B]       |
  | i_awdat[D]        |                               |          i_bwdat[D]|
  | i_arstn           |                               |          i_brstn  |
  '-------------------'                               '-------------------'
```

---

## 2. HDL Files

| File | Module | Status |
|------|--------|--------|
| `hdl/true_dual_port_memory.sv` | `true_dual_port_memory` | **Complete** — symmetric Port A / Port B with READ_FIRST, byte-strobes, optional sync reset, optional `$readmemh` preload |

---

## 3. Parameters

| Parameter         | Type      | Default | Description |
|-------------------|-----------|---------|-------------|
| `D`               | `int`     | 32      | Data bus width in bits. Must be a multiple of 8 when any bit of `i_awstrb` / `i_bwstrb` is ever de-asserted. |
| `N`               | `int`     | 1024    | Number of words in the RAM |
| `RESET_RDAT`      | `bit`     | `0`     | `1` = `i_arstn` / `i_brstn` synchronously clear `o_ardat` / `o_brdat`. `0` = no reset-port effect; both `i_arstn` and `i_brstn` ignored |
| `MEM_INIT_FILE`   | untyped   | `""`    | Non-empty string ⇒ `$readmemh(MEM_INIT_FILE, mem)` runs at elaboration. Empty ⇒ zero-init in simulation only |

Derived constants:

| Constant | Formula     | Description                              |
|----------|-------------|------------------------------------------|
| `B`      | `(D + 7)/8` | Byte-enable width (`i_awstrb` / `i_bwstrb` width) |

---

## 4. Port Map

All ports follow the IADTM coding-standard direction prefix convention.
See [`iadtm_ip/doc/CODING_STANDARDS.md`](../../../doc/CODING_STANDARDS.md).

### 4.1 Port A

| Port       | Dir | Width             | Description    |
|------------|-----|-------------------|----------------|
| `i_aclk`   | in  | 1                 | Port A clock   |
| `i_arstn`  | in  | 1                 | Port A active-low synchronous reset of `o_ardat`. Only effective when `RESET_RDAT = 1`; tie high if unused. Memory contents are *not* cleared. |
| `i_aadr`   | in  | `[$clog2(N)-1:0]` | Port A address |
| `i_aena`   | in  | 1                 | Port A chip-enable. Gates both read and write — when low, `o_ardat` holds and no write commits. |
| `i_awena`  | in  | 1                 | Port A write-enable (effective only when `i_aena = 1`). |
| `i_awstrb` | in  | `[B-1:0]`         | Port A per-byte write strobes. Bit `b` set ⇒ `mem[i_aadr][b*8 +: 8]` updates from `i_awdat[b*8 +: 8]`. Tie all-ones for a whole-word write. |
| `i_awdat`  | in  | `[D-1:0]`         | Port A write data bus |
| `o_ardat`  | out | `[D-1:0]`         | Port A read data bus (registered; **READ_FIRST** — returns the OLD value of `mem[i_aadr]` even when written on the same edge) |

### 4.2 Port B

| Port       | Dir | Width             | Description    |
|------------|-----|-------------------|----------------|
| `i_bclk`   | in  | 1                 | Port B clock   |
| `i_brstn`  | in  | 1                 | Port B active-low synchronous reset of `o_brdat`. Only effective when `RESET_RDAT = 1`; tie high if unused. |
| `i_badr`   | in  | `[$clog2(N)-1:0]` | Port B address |
| `i_bena`   | in  | 1                 | Port B chip-enable. Gates both read and write. |
| `i_bwena`  | in  | 1                 | Port B write-enable (effective only when `i_bena = 1`). |
| `i_bwstrb` | in  | `[B-1:0]`         | Port B per-byte write strobes. |
| `i_bwdat`  | in  | `[D-1:0]`         | Port B write data bus |
| `o_brdat`  | out | `[D-1:0]`         | Port B read data bus (registered; **READ_FIRST**) |

---

## 6. Protocol Behavior

### 6.1 Read / Write Truth Table (per port)

The two ports have identical behaviour; the table below uses Port A
(read Port B by substituting `b` for `a`).

| `i_arstn` | `i_aena` | `i_awena` | `i_awstrb` | Action (one `i_aclk` posedge) |
|-----------|----------|-----------|------------|-------------------------------|
| 0         | x        | x         | x          | If `RESET_RDAT = 1`: `o_ardat ← 0`. Memory untouched. Otherwise: ignored. |
| 1         | 0        | x         | x          | Idle. `o_ardat` holds. Memory untouched. |
| 1         | 1        | 0         | x          | Read-only. `o_ardat ← mem[i_aadr]`. Memory untouched. |
| 1         | 1        | 1         | 0          | Write-disabled (degenerate). `o_ardat ← mem[i_aadr]`. Memory untouched. |
| 1         | 1        | 1         | partial    | Mixed. `o_ardat ← mem[i_aadr]` (READ_FIRST: old value). For each strobed byte `b`: `mem[i_aadr][b*8 +: 8] ← i_awdat[b*8 +: 8]`. |
| 1         | 1        | 1         | all-ones   | Whole-word write. `o_ardat ← mem[i_aadr]` (old). `mem[i_aadr] ← i_awdat`. |

### 6.2 READ_FIRST Semantics

When the same port reads and writes the same address on the same
`i_xclk` edge, the read register captures the *previous* `mem[adr]`
contents, *then* the write commits. This is the BRAM
`READ_FIRST` mode in Xilinx terminology and is what the SV
`always @(posedge clk) begin o_rdat <= mem[adr]; mem[adr] <= wdat; end`
construct produces naturally (both updates are NBAs scheduled at the
end of the time slot; the right-hand sides are sampled in the active
region).

```mermaid
sequenceDiagram
    participant W as Port A driver
    participant MEM as mem[A]
    participant RD as o_ardat

    Note over W,RD: t=0 — mem[A] holds 0xDEAD_BEEF
    W->>MEM: i_aena=1, i_awena=1, i_awstrb=all-ones, i_awdat=0x0000_1111
    Note over MEM,RD: posedge i_aclk:<br/>o_ardat <= 0xDEAD_BEEF (old)<br/>mem[A] <= 0x0000_1111 (new)
    MEM-->>RD: o_ardat = 0xDEAD_BEEF
    Note over W,RD: Next cycle's read of A returns 0x0000_1111
```

### 6.3 Simultaneous A / B Access Rules

| Port A         | Port B         | Result                                                                       |
|----------------|----------------|------------------------------------------------------------------------------|
| Read addr X    | Read addr Y    | Both ports read independently                                                |
| Read addr X    | Read addr X    | Both ports see the same value                                                |
| Write addr X   | Read addr Y    | Both succeed independently                                                   |
| Write addr X   | Read addr X    | Port B sees old or new depending on relative edge ordering (cross-clock race)|
| Write addr X   | Write addr Y   | Both writes succeed independently                                            |
| Write addr X   | Write addr X   | **UNDEFINED** — hardware collision. The stored value is unpredictable.       |

The integrator must prevent simultaneous same-address writes from both
ports.

### 6.4 Reset

With `RESET_RDAT = 0` (default), the unit has no effective reset.
`i_arstn` and `i_brstn` are ignored; tie them high. Memory contents and
both read registers are uninitialised at power-up, matching vendor BRAM
behaviour.

With `RESET_RDAT = 1`, asserting `i_arstn = 0` (resp. `i_brstn = 0`)
synchronously clears `o_ardat` (resp. `o_brdat`) on the next rising
edge of the corresponding clock. Memory contents are **not** reset by
either signal. Setting `RESET_RDAT = 1` adds a 2-to-1 mux ahead of each
read flop — on Xilinx BRAMs this maps to the `SSR`/`SRVAL` input, so
BRAM inference is preserved.

### 6.5 Memory Pre-Load (`MEM_INIT_FILE`)

When `MEM_INIT_FILE` is non-empty, the module runs `$readmemh` at
elaboration. Both ports see the preloaded contents — the preload happens
on the shared `mem` array before any clock edge. Path is resolved
relative to the simulator's CWD; pass `"hvl/init.hex"` etc. for
portability.

---

## 7. Verification

### 7.1 Files

| File | Status | Description |
|------|--------|-------------|
| `hvl/true_dual_port_memory_tb.sv` | **Complete** | Directed self-checking testbench; three DUT instances, exercises both ports together |
| `hvl/true_dual_port_memory_init.hex` | **Complete** | 4-line preload file used by T9 |

### 7.2 Test Cases

| Test  | Scenario                                                                                                                            |
|-------|-------------------------------------------------------------------------------------------------------------------------------------|
| T1    | Port A writes 8 entries; Port B reads each back (cross-port round-trip)                                                              |
| T2    | Port B writes 3 entries; Port A reads each back (symmetric round-trip — Port B can write)                                            |
| T3    | `i_aena = 0` holds `o_ardat` across multiple `i_aclk` edges                                                                          |
| T4    | `i_bena = 0` holds `o_brdat` across multiple `i_bclk` edges                                                                          |
| T5    | READ_FIRST proof on Port A: same-cycle write + read of one address returns the OLD `mem[]` value                                     |
| T6    | Port A byte-strobe write: `i_awstrb = 4'b0101` merges only bytes 0 and 2                                                             |
| T7    | Port B byte-strobe write: `i_bwstrb = 4'b1010` merges only bytes 1 and 3 (symmetric)                                                 |
| T8    | `RESET_RDAT = 1` — pulse `i_arstn = 0` then `i_brstn = 0`; verify both read registers clear to zero while memory contents are intact |
| T9    | `MEM_INIT_FILE` — read addresses 0..3 on Port A and Port B; verify both see `0xAAAAAAAA` / `0xBBBBBBBB` / `0xCCCCCCCC` / `0xDDDDDDDD` |

Test summary on the last run: **33 PASS, 0 FAIL**.

### 7.3 How to Run

```bash
cd iadtm_ip/units/memory/true_dual_port_memory
make iverilog_all      # icarus + vvp
make xilinx_all        # xvlog + xelab + xsim
make questa_all        # vlib + vlog + vsim
```

---

## 9. Synthesis Results (Yosys)

This unit's storage is the inferred memory; the only non-storage cells
are the per-byte write-enable AND gates — one per byte per port that
gate `i_xena & i_xwena & i_xwstrb[b]`. With strobes tied all-ones and
`i_xwena = 1` permanently the gates can collapse; the standalone
synth keeps them since none of those inputs are constant.

### 9.1 Flow

Two synth paths feed the tables below. The **generic** path (§9.2) is
technology-independent; the **ORFS** path (§9.3) maps the same RTL
against the sky130hd PDK liberty. This unit sets
`ORFS_PRESERVE_MEMORIES := 1` and uses a `synth -run :fine` pipeline in
[`syn/synth.ys`](syn/synth.ys) so both flows preserve the storage as a
`$mem_v2` cell.

`hdl/true_dual_port_memory.sv` is converted to plain Verilog with
[`sv2v`](https://github.com/zachjs/sv2v), then driven through Yosys with
the script in [`syn/synth.ys`](syn/synth.ys). Reproduce locally:

```bash
make yosys-synth      # generic: sv2v + yosys, log → syn/synth.log
make yosys-clean      # remove generated artifacts
source /NAS/tools/openroad/env.sh && make orfs_synth
                      # ORFS: yosys + abc -liberty (sky130hd),
                      # log → true_dual_port_memory_orfs_synth.log
```

Whole-tree ORFS sweep: `make -C iadtm_ip orfs-survey` → `orfs_survey.csv`.

Tool versions used for the numbers below: `sv2v v0.0.13`, `yosys 0.9`
(generic); ORFS-bundled yosys 0.64 + sky130hd `tt_025C_1v80` corner.
Default parameters: `D=32`, `N=1024`, `RESET_RDAT=0`, `MEM_INIT_FILE=""`.

### 9.2 Generic Mapping

Technology-independent cell counts from the modified `synth` pass:

| Metric                          | Value |
|---------------------------------|-------|
| Total cells                     | ~9 (1 `$mem_v2` + 8 byte-strobe AND gates) |
| Flip-flops (`$_DFF_PN0_`)       | 0     |
| Flip-flops (`$_DFF_PN1_`)       | 0     |
| Multiplexers (`$_MUX_`)         | 0     |
| Combinational gates             | 8 (4 per port: `i_xena & i_xwena & i_xwstrb[b]` per byte) |
| Latches                         | **0** |
| Inferred memories (`$mem_v2`)   | **1** *(intended — see prose)* |
| `check` problems reported       | **0** |

The single `$mem_v2` cell has two synchronous write ports (one per
clock) and two synchronous read ports — visible in the JSON output's
`parameters` block on the cell. With strobes tied all-ones in the
caller, the 8 AND gates collapse during the parent's optimisation pass.

### 9.3 ORFS-Mapped Synthesis (sky130hd)

Same RTL driven through ORFS-bundled Yosys with sky130hd liberty
mapping. Numbers come from the final `=== true_dual_port_memory ===`
stat block of
[`true_dual_port_memory_orfs_synth.log`](true_dual_port_memory_orfs_synth.log);
RAM-block parameters come from
[`true_dual_port_memory_orfs.json`](true_dual_port_memory_orfs.json).

| Metric                                   | Value |
|------------------------------------------|-------|
| Platform                                 | `sky130hd` |
| Liberty corner                           | `tt_025C_1v80` |
| Total cells                              | 9 |
| Chip area (µm²)                          | 50.048 *(combinational AND gates only; `$mem_v2` area unknown)* |
| Sequential area (µm² / %)                | 0.00 (0.00%) |
| **Total FFs**                            | **0** |
| Inferred RAM blocks (`$mem_v2`)          | 1 |
| RAM bits stored                          | 32,768 (4 KiB) |

The 8× `sky130_fd_sc_hd__and3_1` cells are the per-port per-byte
`i_xena & i_xwena & i_xwstrb[b]` gates (4 per port × 2 ports = 8).
Doubling vs. the simple-dual-port version reflects the symmetric Port
A + Port B byte-write path. Sky130hd has no native SRAM macro, so the
`$mem_v2` stays unmapped.

---

## 10. Known Issues / TODO

No known functional issues. Optional enhancements parked for later:

- [ ] **CDC FIFO companion module.** `fifo_asynchronous` already uses
      this RAM as write-A / read-B; a thinner standalone wrapper
      (gray-coded pointers + two-flop synchronisers) for callers that
      want the FIFO behaviour without the rest of the
      `fifo_asynchronous` plumbing is a natural follow-up.
- [ ] **Asymmetric port widths.** Xilinx BRAMs support narrow-write /
      wide-read or vice versa per port (`WRITE_WIDTH_A` /
      `READ_WIDTH_B` etc.). A pair of parameters per port would let the
      synthesiser pick that mode.
- [ ] **WRITE_FIRST / NO_CHANGE alternative read modes.** READ_FIRST is
      a single deterministic choice today. A `READ_MODE_A` /
      `READ_MODE_B` parameter per port could expose the other two
      Xilinx-style modes for callers that want them.

---

## 11. Revision History

| Date       | Author         | Summary | Resolved Issues |
|------------|----------------|---------|-----------------|
| 2025-07-24 | Kyle Gilsdorf  | Initial design (was simple dual-port mislabeled as true dual-port). | — |
| 2026-02-25 | GitHub Copilot | Complete rewrite as true dual-port with two symmetric R/W ports + `WRITE_FIRST`; cleared 8 bugs. | • Asymmetric port behaviour<br>• Missing collision rules<br>• Stale BRAM-inference style |
| 2026-05-08 | GitHub Copilot | README aligned to actual HDL (write-only write port + read-only read port, dual-clock); fixed port names, added `SYNC_READ`. | • Stale dual-R/W prose<br>• Wrong port names<br>• Missing `SYNC_READ` |
| 2026-05-08 | GitHub Copilot | Testbench extended with `u_dut_comb` (`SYNC_READ=0`) instance and tests T5/T6. | • Coverage gap on `SYNC_READ=0` |
| 2026-05-18 | Kyle Gilsdorf  | README restructured to README_STANDARD §1–§11 form; added §9.1/§9.2/§9.3 ORFS-preserve-memories synthesis flow. | • Non-conforming doc layout<br>• Missing ORFS / Yosys synthesis results |
| 2026-05-18 | Kyle Gilsdorf  | First feature pass: added `i_wstrb`, `RESET_RDAT` + `i_rrstn`, `MEM_INIT_FILE`. Trimmed Port A/B prose to match the then-dual-clock simple-dual-port HDL. | • [closed] Byte-enable write port<br>• [closed] Initial-contents support<br>• [closed] Reconcile architectural prose vs HDL (partial — see next entry) |
| 2026-05-18 | Kyle Gilsdorf  | **Upgrade to a real symmetric true dual-port.** Port A and Port B are now independent R/W ports — each with its own clock, sync reset, address, chip-enable, write-enable, byte-strobes, write-data, and read-data. READ_FIRST read-during-write semantics. Dropped `SYNC_READ` (true dual-port is always registered). Updated [`fifo_asynchronous`](../../fifo/fifo_asynchronous/hdl/fifo_asynchronous.sv) to wire its write-side onto Port A and its read-side onto Port B (`o_ardat` left unused, `i_bwena` tied 0); the FIFO TB was updated to drop the now-removed `SYNC_READ` parameter. TB rewritten end-to-end (33 PASS) — every test exercises both ports concurrently, including a direct READ_FIRST proof on Port A and symmetric byte-strobe coverage on both ports. | • [closed] **True symmetric dual-port upgrade** — the module name now matches the behaviour |
