# ecc_memory

**Unit path:** `iadtm_ip/units/memory/ecc_memory`

Dual-clock, dual-port memory with **SECDED** (Single Error Correction,
Double Error Detection) ECC using a parameterised Hamming code. Stores
`N`-bit data words protected by `P` Hamming parity bits plus one overall
parity bit, giving a total codeword width of `C = N + P + 1`. `P` is the
smallest integer satisfying `2^P >= N + P + 1`.

> Single-bit errors anywhere in the codeword are silently corrected; the
> decoder raises `sec=1` to flag that a correction happened. Double-bit
> errors are detected (`ded=1`) but cannot be corrected.

**Optional features (all default off — no extra logic when off):**

- **`SYNC_STATUS`** — register `rdata` / `sec` / `ded` on `rclk` for one
  extra cycle of latency in exchange for cleaner setup-time at the
  integrator.
- **`INJECT_PORT`** — wire `i_inject_mask` into the decoder path so an
  external controller can XOR an arbitrary bit pattern into the codeword
  between the memory and the decoder. Useful for self-test sequences
  that exercise the single- and double-bit error paths without
  hierarchical pokes at `mem[]`.
- **`SCRUB_ENABLE`** — enable a single-clock idle-time background
  read-modify-write scrubber. When the user is idle (`rena=0 && wena=0`)
  on any cycle, the scrubber walks `scrub_addr` through the memory,
  reads each codeword, and — when the decoder flags `sec` — writes the
  corrected codeword back. Requires `wclk == rclk`.

---

## Table of Contents

1. [Overview](#1-overview)
2. [HDL Files](#2-hdl-files)
3. [Parameters](#3-parameters)
4. [Port Map](#4-port-map)
   - 4.1 [Write Interface (`wclk` domain)](#41-write-interface-wclk-domain)
   - 4.2 [Read Interface (`rclk` domain)](#42-read-interface-rclk-domain)
   - 4.3 [ECC Status (`rclk` domain)](#43-ecc-status-rclk-domain)
   - 4.4 [Inject Port (`rclk` domain, `INJECT_PORT=1` only)](#44-inject-port-rclk-domain-inject_port1-only)
   - 4.5 [Scrubber Telemetry (`rclk` domain, `SCRUB_ENABLE=1` only)](#45-scrubber-telemetry-rclk-domain-scrub_enable1-only)
6. [Protocol Behavior](#6-protocol-behavior)
   - 6.1 [Hamming SECDED Code Layout](#61-hamming-secded-code-layout)
   - 6.2 [Write Protocol](#62-write-protocol)
   - 6.3 [Read Protocol](#63-read-protocol)
   - 6.4 [Reset](#64-reset)
   - 6.5 [Error Injection (`INJECT_PORT`)](#65-error-injection-inject_port)
   - 6.6 [Latched Status Outputs (`SYNC_STATUS`)](#66-latched-status-outputs-sync_status)
   - 6.7 [Background Scrubber (`SCRUB_ENABLE`)](#67-background-scrubber-scrub_enable)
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

`ecc_memory` is a primitive SECDED-protected RAM with independent write
and read clocks. The encoder runs combinationally on `wdata` and stores
the resulting `C`-bit codeword in `mem[]` on the rising edge of `wclk`.
The read path registers the codeword on `rclk`, then a combinational
decoder produces `rdata` and the `sec` / `ded` status outputs.

```mermaid
flowchart LR
    subgraph "Write Path (wclk)"
        WD["wdata[N-1:0]"] --> ENC[ENCODER]
        ENC -->|"C-bit codeword"| MEM["mem[0:D-1]"]
    end
    subgraph "Read Path (rclk)"
        MEM -->|"C-bit codeword"| REG["read_cw\n(registered)"]
        REG -->|"+ optional i_inject_mask XOR"| DEC[DECODER]
        DEC --> RD["rdata / sec / ded\n(optional SYNC_STATUS flop)"]
    end
    subgraph "Optional: Idle Scrubber (SCRUB_ENABLE=1)"
        SCRUB["scrub_addr counter"] -.muxes onto.-> REG
        DEC -.corrected codeword.-> SCRUB_WB["scrubber writeback"]
        SCRUB_WB -.muxes onto.-> MEM
    end
```

The codeword width depends on `N`:

| Constant | Formula                  | N=8 | N=16 | N=32 | N=64 | Description                                |
|----------|--------------------------|-----|------|------|------|--------------------------------------------|
| `P`      | smallest P: 2^P >= N+P+1 | 4   | 5    | 6    | 7    | Number of Hamming parity bits              |
| `C`      | N + P + 1                | 13  | 22   | 39   | 72   | Total codeword width (stored in RAM)       |
| `CW`     | 2^P                      | 16  | 32   | 64   | 128  | Padded width (safe syndrome indexing)      |

---

## 2. HDL Files

| File | Module | Status |
|------|--------|--------|
| `hdl/ecc_memory.sv` | `ecc_memory` | **Complete** — parameterised SECDED encoder + dual-clock memory + decoder, plus optional `SYNC_STATUS` flop stage, `INJECT_PORT` mask, and `SCRUB_ENABLE` background read-modify-write scrubber |

---

## 3. Parameters

| Parameter      | Type  | Default     | Description                                                                 |
|----------------|-------|-------------|-----------------------------------------------------------------------------|
| `N`            | `int` | 8           | Data width in bits                                                          |
| `D`            | `int` | 1024        | Memory depth (number of words)                                              |
| `A`            | `int` | `$clog2(D)` | Address width in bits (derived)                                             |
| `SYNC_STATUS`  | `bit` | `0`         | `1` ⇒ extra `rclk` flop stage on `rdata` / `sec` / `ded`                    |
| `INJECT_PORT`  | `bit` | `0`         | `1` ⇒ wire `i_inject_mask` XOR into the decoder path                        |
| `SCRUB_ENABLE` | `bit` | `0`         | `1` ⇒ idle-time read-modify-write scrubber active (requires `wclk == rclk`) |

Constraints:

- `N >= 1`. Default `N = 8` is the common byte-protected case.
- `D` must be a power of 2 for clean `$clog2` derivation of `A`.
- `SCRUB_ENABLE=1` requires `wclk == rclk`; behaviour with independent
  clocks is undefined.

---

## 4. Port Map

All ports follow the IADTM coding-standard direction prefix convention.
See [`iadtm_ip/doc/CODING_STANDARDS.md`](../../../doc/CODING_STANDARDS.md).

### 4.1 Write Interface (`wclk` domain)

| Port    | Dir | Width | Description                              |
|---------|-----|-------|------------------------------------------|
| `wclk`  | in  | 1     | Write clock                              |
| `wrst`  | in  | 1     | Write reset (active-high, gates writes)  |
| `wadr`  | in  | A     | Write address                            |
| `wena`  | in  | 1     | Write enable                             |
| `wdata` | in  | N     | Write data (unprotected — encoder runs combinationally on this) |

### 4.2 Read Interface (`rclk` domain)

| Port    | Dir | Width | Description                                       |
|---------|-----|-------|---------------------------------------------------|
| `rclk`  | in  | 1     | Read clock                                        |
| `rrst`  | in  | 1     | Read reset (active-high, clears read register)    |
| `radr`  | in  | A     | Read address                                      |
| `rena`  | in  | 1     | Read enable                                       |
| `rdata` | out | N     | Read data (ECC-corrected; latched when `SYNC_STATUS=1`) |

### 4.3 ECC Status (`rclk` domain)

| Port  | Dir | Width | Description                                        |
|-------|-----|-------|----------------------------------------------------|
| `sec` | out | 1     | Single Error Corrected — `rdata` is valid          |
| `ded` | out | 1     | Double Error Detected — `rdata` is corrupt         |

When `SYNC_STATUS=1` both `sec` and `ded` are registered along with `rdata`.

### 4.4 Inject Port (`rclk` domain, `INJECT_PORT=1` only)

| Port            | Dir | Width | Description                                                              |
|-----------------|-----|-------|--------------------------------------------------------------------------|
| `i_inject_mask` | in  | C     | XOR'd into the codeword between `read_cw` and the decoder. Tie to 0 when not in use; when `INJECT_PORT=0` the port is unused and yosys optimises the XOR away. |

### 4.5 Scrubber Telemetry (`rclk` domain, `SCRUB_ENABLE=1` only)

| Port              | Dir | Width | Description                                                       |
|-------------------|-----|-------|-------------------------------------------------------------------|
| `o_scrub_busy`    | out | 1     | High while the scrubber FSM is mid-iteration (not user-idle).      |
| `o_scrub_addr`    | out | A     | Current scrub address.                                            |
| `o_scrub_correct` | out | 1     | Pulses high for one `rclk` cycle when the scrubber writes back a corrected codeword. Counts of this signal give a single-error-rate metric. |

When `SCRUB_ENABLE=0` these outputs read 0 and the FSM is removed by
yosys's dead-code elimination.

---

## 6. Protocol Behavior

### 6.1 Hamming SECDED Code Layout

Codeword positions are 1-indexed (the overall parity bit lives at
position 0):

| Position | Type                       | N=8 example                       |
|----------|----------------------------|-----------------------------------|
| 0        | Overall parity (SECDED)    | position 0                        |
| 1        | Hamming parity p₀          | covers positions 1,3,5,7,9,11     |
| 2        | Hamming parity p₁          | covers positions 2,3,6,7,10,11    |
| 3        | **Data bit d₀**            | `wdata[0]`                        |
| 4        | Hamming parity p₂          | covers positions 4,5,6,7,12       |
| 5        | **Data bit d₁**            | `wdata[1]`                        |
| 6        | **Data bit d₂**            | `wdata[2]`                        |
| 7        | **Data bit d₃**            | `wdata[3]`                        |
| 8        | Hamming parity p₃          | covers positions 8,9,10,11,12     |
| 9        | **Data bit d₄**            | `wdata[4]`                        |
| 10       | **Data bit d₅**            | `wdata[5]`                        |
| 11       | **Data bit d₆**            | `wdata[6]`                        |
| 12       | **Data bit d₇**            | `wdata[7]`                        |

Syndrome interpretation:

| Syndrome | Overall Parity | Meaning                                       | `sec` | `ded` |
|----------|----------------|-----------------------------------------------|-------|-------|
| 0        | 0              | No error                                      | 0     | 0     |
| ≠ 0      | 1              | Single-bit error at position = syndrome value | 1     | 0     |
| 0        | 1              | Overall parity bit flipped                    | 1     | 0     |
| ≠ 0      | 0              | Double-bit error — uncorrectable              | 0     | 1     |

### 6.2 Write Protocol

| `wclk` edge | `wrst` | `wena` | `wadr` | `wdata` | Action                                  |
|-------------|--------|--------|--------|---------|-----------------------------------------|
| posedge     | 0      | 1      | addr   | data    | Encode `data`; `mem[addr] ← enc_cw`     |
| posedge     | 0      | 0      | —      | —       | No write                                |
| posedge     | 1      | x      | x      | x       | Write gated off                         |

When `SCRUB_ENABLE=1` and the user is idle, the scrubber can also drive
the write port — see §6.7.

### 6.3 Read Protocol

Without `SYNC_STATUS` (default), `rdata` / `sec` / `ded` are
combinational from the registered codeword:

| `rclk` edge | `rrst` | `rena` | `radr` | After 1 cycle                                                          |
|-------------|--------|--------|--------|------------------------------------------------------------------------|
| posedge     | 0      | 1      | addr   | `rdata` / `sec` / `ded` reflect the decoded `mem[addr]` (with corrections) |
| posedge     | 0      | 0      | —      | Outputs hold                                                            |
| posedge     | 1      | x      | x      | Read register cleared; decoder outputs whatever the cleared codeword decodes to (all-zero ⇒ `sec=ded=0`) |

With `SYNC_STATUS=1`, add one extra `rclk` cycle of latency before
`rdata` / `sec` / `ded` settle.

### 6.4 Reset

`wrst` and `rrst` are independent active-high resets, each in its own
clock domain. `wrst` masks writes (memory contents are preserved across
reset). `rrst` clears the registered codeword and (when `SYNC_STATUS=1`)
the output flops. Memory contents are not reset by either signal.

### 6.5 Error Injection (`INJECT_PORT`)

When `INJECT_PORT=1`, the port `i_inject_mask[C-1:0]` is XOR'd into the
codeword between `read_cw` and the decoder. The user-side test
controller can:

- Drive `i_inject_mask = (1 << k)` to flip codeword bit `k` (single-bit
  ⇒ decoder reports `sec=1`, corrects).
- Drive a two-hot mask to flip two bits (double-bit ⇒ `ded=1`).
- Drive `i_inject_mask = (1 << 0)` to flip only the overall-parity bit
  ⇒ `sec=1`, no data impact.

The XOR is purely in the read path — `mem[]` is unchanged. A subsequent
read with `i_inject_mask = 0` will return clean data.

When `INJECT_PORT=0` the port is tied off internally and the XOR is
optimised away.

### 6.6 Latched Status Outputs (`SYNC_STATUS`)

By default `rdata` / `sec` / `ded` settle combinationally from
`read_cw`. The decoder path (XOR trees + correction mux + data
extraction) is the critical path of the unit. Setting `SYNC_STATUS=1`
adds one `rclk` flop stage on those three outputs, breaking that
combinational path into two shorter ones at the cost of one cycle of
read latency. The flop stage is dead code (and stripped by yosys) when
`SYNC_STATUS=0`.

### 6.7 Background Scrubber (`SCRUB_ENABLE`)

The scrubber is a 3-state FSM on `rclk` that walks `scrub_addr`
through every memory location. On each `rclk` edge where the user is
idle (`rena = 0` and `wena = 0`):

1. **IDLE → WAIT** — the scrubber sets `effective_rena = 1` and
   `effective_radr = scrub_addr`, capturing `mem[scrub_addr]` into
   `read_cw` on this edge.
2. **WAIT → WRITEBK** — the decoder produces `decoded_data` /
   `decoded_sec` combinationally from the captured codeword.
3. **WRITEBK → IDLE** — if `decoded_sec=1`, the scrubber re-encodes
   `decoded_data` and writes the corrected codeword back to
   `mem[scrub_addr]` via the write port (`effective_wena = 1`,
   `effective_wadr = scrub_addr`, `effective_wdat = scrub_enc_cw`).
   `o_scrub_correct` pulses high for this cycle. `scrub_addr` then
   advances.

If the user becomes active during a scrub iteration, the scrubber waits
for the next idle cycle to advance. Memory pressure is therefore lowest
when the user is active and highest during long idle periods.

**Single-clock requirement.** The scrubber drives both the read port
(in `rclk`) and the write port (in `wclk`). With `wclk ≠ rclk` the
write-back is across a clock-domain boundary without any synchronisers
— behaviour is undefined. Tie `wclk` and `rclk` together when
`SCRUB_ENABLE=1`.

```mermaid
stateDiagram-v2
    [*] --> IDLE
    IDLE --> WAIT : user_idle (drive scrub read)
    IDLE --> IDLE : user busy
    WAIT --> WRITEBK : (decoder settles)
    WRITEBK --> IDLE : if sec ⇒ writeback;\nscrub_addr++
```

---

## 7. Verification

### 7.1 Files

| File | Status | Description |
|------|--------|-------------|
| `hvl/ecc_memory_tb.sv` | **Complete** | Directed self-checking testbench with two clocks (100 MHz `wclk`, ~71 MHz `rclk`), four DUT instances (default, `INJECT_PORT=1`, `SYNC_STATUS=1`, `SCRUB_ENABLE=1` single-clock), a shadow memory model, and direct fault injection via hierarchical access |

### 7.2 Test Cases

| Test  | DUT                                | Scenario                                                                                                                            |
|-------|------------------------------------|-------------------------------------------------------------------------------------------------------------------------------------|
| T1    | default                            | Basic write / read-back, no injected errors — `sec = ded = 0`                                                                       |
| T2    | default                            | Assert `rrst` mid-read — read register clears                                                                                       |
| T3    | default                            | Sequential writes followed by sequential read-back of the same addresses                                                            |
| T4    | default                            | Random write pattern, then full sweep read-back — verify byte-for-byte                                                              |
| T5    | default                            | Inject a single-bit error directly into `mem[]` — expect `sec=1`, `rdata` corrected                                                 |
| T6    | default                            | Inject a double-bit error — expect `ded=1`                                                                                          |
| T7    | default                            | Flip only the overall-parity bit — expect `sec=1`, `rdata` unaffected                                                               |
| T8    | default                            | Randomised stress sweep with no errors, verifying only the addresses T8 itself wrote (avoids cross-test residue from T1–T7)         |
| T9    | `INJECT_PORT=1`                    | Drive `i_inject_mask` with a one-hot bit pattern and verify `sec=1` + corrected data                                                |
| T10   | `SYNC_STATUS=1`                    | Verify `rdata` / `sec` / `ded` settle one extra `rclk` cycle later than the default DUT                                             |
| T11   | `SCRUB_ENABLE=1` (single-clock)    | Seed a clean word, hierarchically flip one bit in the stored codeword, hold the user idle for `4 × SD × 4` cycles, then verify the scrubber repaired the storage |

Test summary on the last run: **886 PASS, 0 FAIL**.

### 7.3 How to Run

```bash
cd iadtm_ip/units/memory/ecc_memory
make iverilog_all      # icarus + vvp
make xilinx_all        # xvlog + xelab + xsim
make questa_all        # vlib + vlog + vsim
```

---

## 9. Synthesis Results (Yosys)

This unit's storage is the inferred `mem[0:D-1]` array; the encoder and
decoder are combinational glue. §9.3 reports one `$mem_v2` cell of
width `C = N + P + 1 = 13` and depth `D = 1024`, plus the XOR / mux
fabric. All optional features default OFF for the standalone synth so
yosys strips the optional flop stages, the inject XOR, and the scrubber
FSM.

### 9.1 Flow

Two synth paths feed the tables below. The **generic** path (§9.2) is
technology-independent; the **ORFS** path (§9.3) maps the same RTL
against the sky130hd PDK liberty. This unit sets
`ORFS_PRESERVE_MEMORIES := 1` so both flows preserve the codeword
storage as a `$mem_v2` cell.

`hdl/ecc_memory.sv` is converted to plain Verilog with
[`sv2v`](https://github.com/zachjs/sv2v), then driven through Yosys with
the script in [`syn/synth.ys`](syn/synth.ys). Reproduce locally:

```bash
make yosys-synth      # generic: sv2v + yosys, log → syn/synth.log
make yosys-clean      # remove generated artifacts
source /NAS/tools/openroad/env.sh && make orfs_synth
                      # ORFS: yosys + abc -liberty (sky130hd),
                      # log → ecc_memory_orfs_synth.log
```

Whole-tree ORFS sweep: `make -C iadtm_ip orfs-survey` → `orfs_survey.csv`.

Tool versions used for the numbers below: `sv2v v0.0.13`, `yosys 0.9`
(generic); ORFS-bundled yosys 0.64 + sky130hd `tt_025C_1v80` corner.
Default parameters: `N=8`, `D=1024`, `SYNC_STATUS=0`, `INJECT_PORT=0`,
`SCRUB_ENABLE=0`.

### 9.2 Generic Mapping

| Metric                          | Value |
|---------------------------------|-------|
| Total cells                     | ~85 (combinational only — all optional features off) |
| Flip-flops (`$_DFF_PN0_`)       | 0 *(read register absorbed into `$mem_v2` synchronous port)* |
| Multiplexers (`$_MUX_`)         | a handful — corrector position-select |
| Latches                         | **0** |
| Inferred memories (`$mem_v2`)   | **1** *(intended — the SECDED codeword array)* |
| `check` problems reported       | **0** |

### 9.3 ORFS-Mapped Synthesis (sky130hd)

Numbers come from the final `=== ecc_memory ===` stat block of
[`ecc_memory_orfs_synth.log`](ecc_memory_orfs_synth.log); RAM-block
parameters from [`ecc_memory_orfs.json`](ecc_memory_orfs.json).

| Metric                                   | Value |
|------------------------------------------|-------|
| Platform                                 | `sky130hd` |
| Liberty corner                           | `tt_025C_1v80` |
| Total cells                              | 89 |
| Chip area (µm²)                          | 715.69 *(combinational only — the $mem_v2 array has no liberty area)* |
| Sequential area (µm² / %)                | 0.00 (0.00%) |
| **Total FFs**                            | **0** |
| Inferred RAM blocks (`$mem_v2`)          | 1 |
| RAM bits stored                          | 13,312 (1.625 KiB of codewords for N=8, D=1024) |

The 13,312-bit storage = `D × C = 1024 × 13` reflects the SECDED
overhead: only 8,192 user-visible bits (`N × D`) are stored after
encoding, with 5,120 bits of Hamming + overall parity overhead (~39%
overhead — typical of small-N SECDED). The 89-cell combinational
fabric is dominated by XOR trees (encoder + syndrome compute), plus
mux logic for the corrector. The slight uplift from the 82-cell
pre-feature baseline reflects the always-present `effective_*` muxes
between user signals and the scrubber/inject paths — these collapse to
wires under optimisation when their gating parameters are 0, but yosys
keeps a few residual cells. Enabling `SYNC_STATUS=1` adds N+2 flops on
the output stage; `SCRUB_ENABLE=1` adds the scrub-state FF, an A-bit
scrub-address counter, a C-bit re-encoder, and the effective-port
muxes (~30–40 extra cells at `N=8 / D=1024`).

Sky130hd has no native SRAM macro, so the `$mem_v2` stays unmapped;
an OpenRAM macro would supply the µm² area.

---

## 10. Known Issues / TODO

No known functional issues. Optional enhancements parked for later:

- [ ] **Multi-symbol codes.** SECDED is single-bit correct, double-bit
      detect — fine for soft errors, weak against burst errors. A
      future variant could use a Reed-Solomon symbol code that
      corrects up to `t`-symbol errors at the cost of a much larger
      decoder.
- [ ] **Asymmetric data / codeword storage.** Today the entire
      codeword (data + parity) is stored side-by-side in one wide
      `$mem_v2`. Splitting data and parity into two narrower memories
      lets each map onto separate vendor BRAM primitives — sometimes
      cheaper depending on the target PDK.
- [ ] **Scrubber CDC.** Today `SCRUB_ENABLE=1` requires `wclk == rclk`.
      A dual-clock variant with proper write-back synchronisers
      (gray-coded scrub_addr, full-handshake commit) is a natural
      follow-up.

---

## 11. Revision History

| Date       | Author         | Summary | Resolved Issues |
|------------|----------------|---------|-----------------|
| 2026-02-25 | GitHub Copilot | Complete rewrite of an earlier draft: converted pseudocode/notes into synthesisable parameterised RTL with a working SECDED encoder, dual-clock memory, decoder, and `sec` / `ded` status outputs. | • Declared module name didn't match `endmodule` line<br>• Body was uncompilable pseudocode<br>• No memory array instantiated<br>• Hardcoded for N=8<br>• `rdata` output was a wire and never driven<br>• No `sec` / `ded` outputs existed<br>• `bram_wdata` referenced without declaration |
| 2026-05-18 | Kyle Gilsdorf  | First standardisation pass. Added Makefile, `inc/ecc_memory_filelist.mk`, `syn/synth.ys`, `ipxact/component.xml`. Rewrote README to README_STANDARD §1–§11 form with §9.1/§9.2/§9.3 synthesis results (1× `$mem_v2`, 13,312 stored bits, 82 combinational cells in sky130hd). Reformulated `calc_parity_bits` in Verilog-2001 style so yosys's native frontend accepts it as a constant function (orfs_synth path); behaviour unchanged. | • Missing Makefile + filelist<br>• Missing `syn/synth.ys`<br>• Missing IP-XACT<br>• Non-conforming README layout<br>• SV `return` / empty-loop syntax rejected by yosys's constant-function evaluator |
| 2026-05-18 | Kyle Gilsdorf  | Closed all three §10 TODOs. Added the **`SYNC_STATUS`** parameter (extra `rclk` flop stage on `rdata` / `sec` / `ded`), the **`INJECT_PORT`** parameter + `i_inject_mask` port (XOR'd into the decoder path between memory and corrector), and the **`SCRUB_ENABLE`** parameter (single-clock idle-time read-modify-write scrubber with `o_scrub_busy` / `o_scrub_addr` / `o_scrub_correct` telemetry outputs). New tests T9 (inject), T10 (latched outputs), T11 (scrubber refresh) all PASS; fixed a pre-existing T8 stress-test bug where post-clear ref_mem checks tripped on residue from T1–T7 (now only addresses T8 actually wrote are verified). Total: **886 PASS, 0 FAIL**. Standalone synth: 89 cells (was 82), 0 FFs, 1 `$mem_v2` (13,312 bits) — all three optional features default off so the standalone numbers reflect only the new effective-port mux fabric. | • [closed] **Latched ECC-status outputs** — `SYNC_STATUS` parameter<br>• [closed] **Error-injection port for production diagnostics** — `INJECT_PORT` + `i_inject_mask`<br>• [closed] **Scrubbing counter** — `SCRUB_ENABLE` + `o_scrub_*` telemetry<br>• [closed] Pre-existing T8 stress-test ref/DUT-memory mismatch |
