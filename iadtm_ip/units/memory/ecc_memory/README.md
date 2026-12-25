# ecc_memory

**Unit path:** `iadtm_ip/units/memory/ecc_memory`

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../ISSUES.md).

Dual-clock, dual-port memory with error-correcting-code protection. Two
codes are selectable at elaboration time:

- **Hamming SECDED** (`CODE = 0`, default) — Single Error Correction,
  Double Error Detection with a parameterised Hamming code. Stores
  `N`-bit data words protected by `P` Hamming parity bits plus one overall
  parity bit, giving a total codeword width of `C = N + P + 1`. `P` is the
  smallest integer satisfying `2^P >= N + P + 1`.
- **Reed-Solomon symbol code** (`CODE = 1`) — the data word is split into
  `SYM`-bit symbols and `2 * RS_T` check symbols are appended, so up to
  `RS_T` (1 or 2) wrong symbols per word are corrected. A burst that stays
  inside one symbol (two symbols with `RS_T = 2`) is corrected, where SECDED
  would only detect it.

> Hamming: single-bit errors anywhere in the codeword are silently
> corrected; the decoder raises `sec=1` to flag that a correction happened.
> Double-bit errors are detected (`ded=1`) but cannot be corrected.
> Reed-Solomon: `sec=1` flags that at least one symbol was corrected,
> `ded=1` that the error pattern was detected as uncorrectable.

**Optional features (all default off — no extra logic when off):**

- **`SPLIT_STORAGE`** — keep the data part and the check part of each
  codeword in two separate arrays addressed in parallel, so the data
  array can map onto its own (narrower or vendor) RAM and the check bits
  onto another.
- **`SYNC_STATUS`** — register `rdata` / `sec` / `ded` on `rclk` for one
  extra cycle of latency in exchange for cleaner setup-time at the
  integrator.
- **`INJECT_PORT`** — wire `i_inject_mask` into the decoder path so an
  external controller can XOR an arbitrary bit pattern into the codeword
  between the memory and the decoder. Useful for self-test sequences
  that exercise the single- and double-bit error paths without
  hierarchical pokes at `mem[]`.
- **`SCRUB_ENABLE`** — enable an idle-time background read-modify-write
  scrubber on the write clock. On cycles without a user write (`wena=0`)
  the scrubber walks `scrub_addr` through the memory, reads each codeword
  through the write-side port, and — when its own decoder flags a
  correctable error — writes the corrected codeword back. It never uses
  the read port, so `wclk` and `rclk` may be independent.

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
   - 4.5 [Scrubber Telemetry (`wclk` domain, `SCRUB_ENABLE=1` only)](#45-scrubber-telemetry-wclk-domain-scrub_enable1-only)
6. [Protocol Behavior](#6-protocol-behavior)
   - 6.1 [Hamming SECDED Code Layout](#61-hamming-secded-code-layout)
   - 6.2 [Write Protocol](#62-write-protocol)
   - 6.3 [Read Protocol](#63-read-protocol)
   - 6.4 [Reset](#64-reset)
   - 6.5 [Error Injection (`INJECT_PORT`)](#65-error-injection-inject_port)
   - 6.6 [Latched Status Outputs (`SYNC_STATUS`)](#66-latched-status-outputs-sync_status)
   - 6.7 [Background Scrubber (`SCRUB_ENABLE`)](#67-background-scrubber-scrub_enable)
   - 6.8 [Reed-Solomon Symbol Code (`CODE = 1`)](#68-reed-solomon-symbol-code-code--1)
   - 6.9 [Split Storage (`SPLIT_STORAGE`)](#69-split-storage-split_storage)
7. [Verification](#7-verification)
   - 7.1 [Files](#71-files)
   - 7.2 [Test Cases](#72-test-cases)
   - 7.3 [How to Run](#73-how-to-run)
   - 7.4 [Sky130 Macro Path (`SKY130_SRAM`)](#74-sky130-macro-path-sky130_sram)
9. [Synthesis Results (Yosys)](#9-synthesis-results-yosys)
   - 9.1 [Flow](#91-flow)
   - 9.2 [Legacy Mapped Synthesis (sky130hd)](#92-legacy-mapped-synthesis-sky130hd)
   - 9.3 [Code and Storage Options (generic Yosys)](#93-code-and-storage-options-generic-yosys)
   - 9.4 [FPGA Block RAM (Quartus, Vivado)](#94-fpga-block-ram-quartus-vivado)
   - 9.5 [Sky130 Layout with the SRAM Macros (LibreLane)](#95-sky130-layout-with-the-sram-macros-librelane)
10. [Known Issues / TODO](#10-known-issues--todo)
11. [Revision History](#11-revision-history)

§5 (Register Map) and §8 (PeakRDL) are intentionally omitted — this unit
has no memory-mapped registers and no `rdl/*.rdl` source.

---

## 1. Overview

`ecc_memory` is a primitive ECC-protected RAM (SECDED Hamming or
Reed-Solomon) with independent write and read clocks. The encoder runs
combinationally on `wdata` and stores the resulting `C`-bit codeword in
`mem[]` (or, with `SPLIT_STORAGE`, its data and check parts in two arrays)
on the rising edge of `wclk`. The read path registers the codeword on
`rclk`, then a combinational decoder produces `rdata` and the `sec` /
`ded` status outputs. The read register has no reset, so Quartus and
Vivado place it in block RAM (§9.4); `rrst` masks it instead (§6.4).

For Sky130 LibreLane builds, the default `N=8`, `D=1024` geometry stores
each 13-bit SECDED codeword across two
`sky130_sram_1kbyte_1rw1r_8x1024_8` hard macros; the upper three physical
bits are padding. The build requires both macro cells to survive synthesis
and fails otherwise. Other geometries retain the inferred-memory path.
The LibreLane build sets `SYNC_STATUS=1` (in the unit's Makefile), so there
`rdata` / `sec` / `ded` come one `rclk` cycle later than at the defaults: the
macro reads on the falling edge, and half a cycle is too short for the read,
the ECC decode and the output delay at 10 ns.
The macro drives a read's data only from the falling edge of the read's
clock cycle until just after the next rising edge, so on this path the
read data is valid half a cycle after the read edge (not at once, as from
the inferred register), and a 13-bit register on `rclk` keeps the last word
so `rdata` holds while `rena` is low (§7.4).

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
    subgraph "Optional: Idle Scrubber (SCRUB_ENABLE=1, wclk)"
        MEM -.scrub read, write-side port.-> SDEC["scrub decoder + re-encoder"]
        SDEC -.corrected codeword.-> SCRUB_WB["scrubber write-back"]
        SCRUB_WB -.muxes onto write port.-> MEM
    end
```

The codeword width depends on `N`:

| Constant | Formula                  | N=8 | N=16 | N=32 | N=64 | Description                                |
|----------|--------------------------|-----|------|------|------|--------------------------------------------|
| `P`      | smallest P: 2^P >= N+P+1 | 4   | 5    | 6    | 7    | Number of Hamming parity bits              |
| `C`      | N + P + 1                | 13  | 22   | 39   | 72   | Total codeword width (stored in RAM)       |
| `CW`     | 2^P                      | 16  | 32   | 64   | 128  | Padded width (safe syndrome indexing)      |

With `CODE = 1` the codeword is `C = (K + 2*RS_T) * SYM` bits with
`K = ceil(N / SYM)` data symbols; `K + 2*RS_T` must not exceed `2^SYM - 1`:

| `N` | `SYM` | `RS_T` | `K` | check symbols | `C` | Overhead vs. data |
|-----|-------|--------|-----|---------------|-----|-------------------|
| 16  | 4     | 1      | 4   | 2             | 24  | +50 %             |
| 16  | 4     | 2      | 4   | 4             | 32  | +100 %            |
| 32  | 8     | 1      | 4   | 2             | 48  | +50 %             |
| 32  | 8     | 2      | 4   | 4             | 64  | +100 %            |
| 8   | 3     | 2      | 3   | 4             | 21  | longest code of GF(8) (7 symbols) |

---

## 2. HDL Files

| File | Module | Status |
|------|--------|--------|
| `hdl/ecc_memory.sv` | `ecc_memory` | **Complete** — parameterised SECDED (Hamming) or Reed-Solomon encoder + dual-clock memory (joint or split data / check storage) + decoder, plus optional `SYNC_STATUS` flop stage, `INJECT_PORT` mask, and `SCRUB_ENABLE` background read-modify-write scrubber |

---

## 3. Parameters

| Parameter      | Type  | Default     | Description                                                                 |
|----------------|-------|-------------|-----------------------------------------------------------------------------|
| `N`            | `int` | 8           | Data width in bits                                                          |
| `D`            | `int` | 1024        | Memory depth (number of words)                                              |
| `A`            | `int` | `$clog2(D)` | Address width in bits (derived)                                             |
| `SYNC_STATUS`  | `bit` | `0`         | `1` ⇒ extra `rclk` flop stage on `rdata` / `sec` / `ded`                    |
| `INJECT_PORT`  | `bit` | `0`         | `1` ⇒ wire `i_inject_mask` XOR into the decoder path                        |
| `SCRUB_ENABLE` | `bit` | `0`         | `1` ⇒ idle-time read-modify-write scrubber active (`wclk` domain)          |
| `CODE`         | `int` | `0`         | `0` ⇒ Hamming SECDED; `1` ⇒ Reed-Solomon symbol code                       |
| `SYM`          | `int` | `4`         | `CODE=1`: symbol width in bits, 3 to 8 (field GF(2^`SYM`))                  |
| `RS_T`         | `int` | `1`         | `CODE=1`: wrong symbols corrected per word, 1 or 2 (`2*RS_T` check symbols) |
| `SPLIT_STORAGE`| `bit` | `0`         | `1` ⇒ data part and check part stored in two arrays (`mem_d`, `mem_c`)      |

Derived constants:

| Constant | `CODE = 0`        | `CODE = 1`                    | Description                          |
|----------|-------------------|-------------------------------|--------------------------------------|
| `C`      | `N + P + 1`       | `(K + 2*RS_T) * SYM`          | Codeword width (also the width of `i_inject_mask`) |
| `CD`     | `N`               | `K * SYM`                     | Data-part bits of the codeword       |
| `CC`     | `P + 1`           | `2 * RS_T * SYM`              | Check-part bits of the codeword      |
| `K`      | —                 | `ceil(N / SYM)`               | Data symbols                         |

Constraints:

- `N >= 1`. Default `N = 8` is the common byte-protected case.
- `D` must be a power of 2 for clean `$clog2` derivation of `A`.
- `SCRUB_ENABLE=1` needs `wrst` asserted once before use; it resets the
  scrubber (§6.7). `wclk` and `rclk` may be independent.
- `CODE = 1` requires `3 <= SYM <= 8`, `RS_T` of 1 or 2 and
  `ceil(N / SYM) + 2*RS_T <= 2^SYM - 1`; other values raise an
  elaboration `$error`. When `N` is not a multiple of `SYM` the unused top
  bits of the last data symbol are stored as zeros (shortened code).
- `SPLIT_STORAGE = 1` bypasses the Sky130 hard-macro path (`SKY130_SRAM`);
  the Sky130 macro is only used for `CODE = 0`, `N = 8`, `D = 1024`,
  joint storage.

---

## 4. Port Map

All ports follow the IADTM coding-standard direction prefix convention.
See [`iadtm_ip/doc/CODING_STANDARDS.md`](../../../doc/CODING_STANDARDS.md).

### 4.1 Write Interface (`wclk` domain)

| Port    | Dir | Width | Description                              |
|---------|-----|-------|------------------------------------------|
| `wclk`  | in  | 1     | Write clock                              |
| `wrst`  | in  | 1     | Write reset (active-high, gates writes, resets the scrubber) |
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
| `sec` | out | 1     | Single Error Corrected — `rdata` is valid (`CODE=1`: at least one symbol, up to `RS_T`, was corrected) |
| `ded` | out | 1     | Double Error Detected — `rdata` is corrupt (`CODE=1`: the error pattern was detected as uncorrectable) |

When `SYNC_STATUS=1` both `sec` and `ded` are registered along with `rdata`.

### 4.4 Inject Port (`rclk` domain, `INJECT_PORT=1` only)

| Port            | Dir | Width | Description                                                              |
|-----------------|-----|-------|--------------------------------------------------------------------------|
| `i_inject_mask` | in  | C     | XOR'd into the codeword between `read_cw` and the decoder. Tie to 0 when not in use; when `INJECT_PORT=0` the port is unused and yosys optimises the XOR away. |

### 4.5 Scrubber Telemetry (`wclk` domain, `SCRUB_ENABLE=1` only)

| Port              | Dir | Width | Description                                                       |
|-------------------|-----|-------|-------------------------------------------------------------------|
| `o_scrub_busy`    | out | 1     | High while the scrubber checks the word it has just read (CHECK state). |
| `o_scrub_addr`    | out | A     | Current scrub address.                                            |
| `o_scrub_correct` | out | 1     | Pulses high for one `wclk` cycle when the scrubber writes back a corrected codeword. Counts of this signal give a single-error-rate metric. |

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

When `SCRUB_ENABLE=1`, the scrubber also reads and writes through the
write-side port on cycles without a user write — see §6.7.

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

In FPGA block RAM, a read of the address that `wclk` is writing at the
same moment returns undefined data, as for any dual-clock block RAM.

### 6.4 Reset

`wrst` and `rrst` are independent active-high resets, each in its own
clock domain. `wrst` masks writes (memory contents are preserved across
reset). `rrst` clears the read path and (when `SYNC_STATUS=1`) the output
flops: from the `rclk` edge that samples it until the next read, the
codeword reads as zero (`rdata = 0`, `sec = ded = 0`). The read register
itself has no reset, because block RAM cannot clear its read register
synchronously; `rrst` sets a flag that masks it, and the next read clears
the flag. Memory contents are not reset by either signal.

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
read with `i_inject_mask = 0` will return clean data. With `CODE = 1` the
mask is applied per symbol (bits `[i*SYM +: SYM]` corrupt symbol `i`); see
§6.8.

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

The scrubber is a two-state FSM on `wclk` that walks `scrub_addr` through
every memory location. It reads through the write-side port of the
storage, decodes with its own decoder, and writes back through the same
port, so it never crosses into the `rclk` domain and never uses the read
port: `wclk` and `rclk` may be independent, and user reads are neither
delayed nor redirected (`rdata` holds while the user is idle). `wrst`
resets it.

1. **READ → CHECK** — on a `wclk` edge without a user write
   (`wena = 0`), the scrubber reads `mem[scrub_addr]` into its own
   codeword register.
2. **CHECK → READ** — the scrubber decodes that codeword:
   - clean, or uncorrectable (`ded`): `scrub_addr` advances and nothing
     is written;
   - correctable, no user write on the next edge: the re-encoded
     corrected codeword is written back to `mem[scrub_addr]` on that
     edge, `o_scrub_correct` pulses, and `scrub_addr` advances;
   - correctable, user write on the next edge: the user write takes the
     port, nothing is written back, and the scrubber reads the same
     address again.

The scrub read and the write-back are on consecutive edges and neither
shares an edge with a user write, so a correction is always computed from
the current contents and a user write is never lost or overwritten by a
stale correction. A faulty word whose every write-back edge carries a
user write (for example a write on every other cycle in step with the
scrubber) is repaired at the first gap.

**Reads during a write-back.** A write-back is an ordinary write on the
`wclk` port. A user read of the same address at the same moment is a
read-during-write collision, exactly as with a user write; on devices
whose dual-clock block RAM returns undefined data on a collision, that
one read can be wrong. Write-backs only happen for words that already
hold a correctable error.

**Reset.** Assert `wrst` once before use. It resets the state flop and
the address counter; a scrubber that powered up in CHECK could write back
an undefined codeword register.

```mermaid
stateDiagram-v2
    [*] --> READ
    READ --> READ : user write
    READ --> CHECK : no user write (read mem[scrub_addr])
    CHECK --> READ : clean or ded (scrub_addr++)
    CHECK --> READ : sec, no user write (write back, scrub_addr++)
    CHECK --> READ : sec, user write (retry scrub_addr)
```

### 6.8 Reed-Solomon Symbol Code (`CODE = 1`)

**Field and code.** Symbols are elements of GF(2^`SYM`) built on the primitive
polynomial below (`a` is a root of it). The code is the systematic Reed-Solomon
code with generator polynomial `g(x) = (x + a^1)(x + a^2) ... (x + a^R)`, `R = 2 * RS_T`
check symbols, codeword length `n = K + R` symbols and minimum distance `R + 1`.

| `SYM` | Primitive polynomial | `SYM` | Primitive polynomial |
|-------|----------------------|-------|----------------------|
| 3     | `x^3 + x + 1`        | 6     | `x^6 + x + 1`        |
| 4     | `x^4 + x + 1`        | 7     | `x^7 + x^3 + 1`      |
| 5     | `x^5 + x^2 + 1`      | 8     | `x^8 + x^4 + x^3 + x^2 + 1` |

**Codeword layout.** Symbol position `i` occupies codeword bits `[i*SYM +: SYM]`:

| Positions       | Contents |
|-----------------|----------|
| `0 .. R-1`      | Check symbols: the remainder of `d(x) * x^R` modulo `g(x)` |
| `R .. R+K-1`    | Data symbols; data symbol `j` is `wdata[j*SYM +: SYM]` (pad bits of the last symbol are zero) |

As a reference, `N = 16`, `SYM = 4`, `RS_T = 2` stores the data word `16'h0001`
(data symbol 0 = 1) with check symbols `{13, 12, 8, 7}` (`g(x) = x^4 + a^13 x^3 + a^6 x^2 + a^3 x + a^10`).

**Decoder.** The `R` syndromes `S_j = c(a^j)` are formed first. All zero means no error.

| `RS_T` | Correction |
|--------|------------|
| 1      | One wrong symbol at position `p` with value `e`: `S2 / S1 = a^p` and `e = S1 / a^p`. A quotient that is not a position inside the codeword is reported as `ded`. |
| 2      | The determinant `S1*S3 + S2^2` distinguishes the cases. Non-zero: two wrong symbols; the error locator `1 + L1*x + L2*x^2` is solved by Cramer's rule, its roots are found by Chien search over the `n` positions, and the two error values come from the 2x2 linear system in `S1`, `S2`. Zero: the single-error solution above. Whenever a correction is applied the corrected word must have all-zero syndromes, otherwise the word is reported as `ded`. |

`sec = 1` when at least one symbol was corrected, `ded = 1` when the pattern was detected as
uncorrectable; the two are never set together. When `N` is not a multiple of `SYM` the pad bits
are known zeros: a word whose corrected pad bits are non-zero cannot have been written by the
encoder and is also reported as `ded` (this makes the code a shortened code and raises the
detection rate).

| Wrong symbols in the word | Result |
|---------------------------|--------|
| 0                         | `sec = 0`, `ded = 0` |
| 1 to `RS_T`               | Corrected, `sec = 1`, `rdata` exact |
| more than `RS_T`          | Up to `R = 2*RS_T` wrong symbols never read back silently (minimum distance `R + 1`: such a pattern is never a codeword, so `sec` or `ded` is always set). Usually `ded`; a fraction aliases onto a neighbouring codeword and is miscorrected (`sec = 1`, wrong data). Beyond `R` wrong symbols the pattern may itself be a codeword and go unnoticed |

The measured behaviour for random patterns of `RS_T + 1` wrong symbols (testbench, see §7.2):

| `N` / `SYM` / `RS_T` | `n` symbols | Patterns | Detected (`ded`) | Miscorrected |
|----------------------|-------------|----------|------------------|--------------|
| 16 / 4 / 1           | 6           | 360      | 258 (72 %)       | 102          |
| 8 / 8 / 1            | 3           | 72       | 70 (97 %)        | 2            |
| 8 / 5 / 1            | 4 (shortened) | 144    | 144 (100 %)      | 0            |
| 16 / 4 / 2           | 8           | 192      | 183 (95 %)       | 9            |
| 8 / 3 / 2            | 7           | 192      | 174 (91 %)       | 18           |
| 32 / 8 / 2           | 8           | 192      | 192 (100 %)      | 0            |

The share of detected patterns grows as the codeword uses a smaller part of the field
(`n` much less than `2^SYM - 1`); use a wider `SYM` when detection of larger bursts matters.

**Bursts.** A burst of consecutive wrong bits touches at most `ceil((len - 1) / SYM) + 1`
symbols. `RS_T = 1` therefore corrects every burst inside one symbol (all of the `SYM`-bit
symbol-aligned bursts); `RS_T = 2` corrects every burst of up to `SYM + 1` bits at any bit
offset. The same patterns defeat Hamming SECDED, which only detects two flipped bits.

**Cost.** The decoder is a combinational network of `GF(2^SYM)` multipliers (shift-and-add)
and small tables for `a^k` and `1/x`; `RS_T = 2` is considerably larger and slower than
`RS_T = 1` and than Hamming. Set `SYNC_STATUS = 1` to register the decoder outputs when timing
requires it. The inject mask is symbol-aligned like any other codeword bit pattern: bits
`[i*SYM +: SYM]` of `i_inject_mask` corrupt symbol `i`.

### 6.9 Split Storage (`SPLIT_STORAGE`)

With `SPLIT_STORAGE = 0` each word is one `C`-bit entry in `mem[0:D-1]`. With
`SPLIT_STORAGE = 1` the codeword is divided into a **data part** (`CD` bits) and a **check
part** (`CC` bits) held in two arrays, `gen_split_storage.mem_d[0:D-1]` and
`gen_split_storage.mem_c[0:D-1]`, written and read with the same address in the same cycle.
Functionally nothing changes; the benefit is physical: the data array can be a plain
`N`-bit (or `K*SYM`-bit) RAM, the check array a much narrower one, and each can be mapped to
a different vendor primitive or macro.

| Code | Data part | Check part |
|------|-----------|------------|
| Hamming (`CODE = 0`) | The `N` data positions in order, i.e. `wdata` exactly | `{p_{P-1} ... p_1 p_0, overall parity}` (`P + 1` bits) |
| Reed-Solomon (`CODE = 1`) | The `K` data symbols (`wdata` plus zero pad bits) | The `2*RS_T` check symbols |

A read concatenates the two arrays back into the codeword before the (optional) inject XOR
and the decoder, so error injection, correction and the scrubber behave identically in both
modes. The Sky130 hard-macro path is not used when splitting.

---

## 7. Verification

### 7.1 Files

| File | Status | Description |
|------|--------|-------------|
| `hvl/ecc_memory_tb.sv` | **Complete** | Directed self-checking testbench with two clocks (100 MHz `wclk`, ~71 MHz `rclk`), four DUT instances (default, `INJECT_PORT=1`, `SYNC_STATUS=1`, `SCRUB_ENABLE=1` single-clock), a shadow memory model, and direct fault injection via hierarchical access; plus the `ecc_env` module instantiated for fourteen Hamming / Reed-Solomon / split-storage / scrubber configurations, all on independent clocks |
| `hvl/ecc_memory_sky130_tb.sv` | **Complete** | The Sky130 hard-macro path (`SKY130_SRAM`) with the macro's behavioural model, `SCRUB_ENABLE=1`, the default options and `SYNC_STATUS=1`, on independent clocks (§7.4) |
| `hvl/sky130_sram/` | Third-party | OpenRAM behavioural model of `sky130_sram_1kbyte_1rw1r_8x1024_8` from [efabless/sky130_sram_macros](https://github.com/efabless/sky130_sram_macros) at `ebfbf577` (Apache-2.0, `LICENSE` beside it); its only change is `VERBOSE = 0` |

### 7.2 Test Cases

| Test  | DUT                                | Scenario                                                                                                                            |
|-------|------------------------------------|-------------------------------------------------------------------------------------------------------------------------------------|
| T1    | default                            | Basic write / read-back, no injected errors — `sec = ded = 0`                                                                       |
| T2    | default                            | `rrst` after a read clears `rdata` / `sec` / `ded`; they stay clear with `rena` low after `rrst` falls, and the next read returns the word |
| T3    | default                            | Sequential writes followed by sequential read-back of the same addresses                                                            |
| T4    | default                            | Random write pattern, then full sweep read-back — verify byte-for-byte                                                              |
| T5    | default                            | Inject a single-bit error directly into `mem[]` — expect `sec=1`, `rdata` corrected                                                 |
| T6    | default                            | Inject a double-bit error — expect `ded=1`                                                                                          |
| T7    | default                            | Flip only the overall-parity bit — expect `sec=1`, `rdata` unaffected                                                               |
| T8    | default                            | Randomised stress sweep with no errors, verifying only the addresses T8 itself wrote (avoids cross-test residue from T1–T7)         |
| T9    | `INJECT_PORT=1`                    | Drive `i_inject_mask` with a one-hot bit pattern and verify `sec=1` + corrected data                                                |
| T10   | `SYNC_STATUS=1`                    | Verify `rdata` / `sec` / `ded` settle one extra `rclk` cycle later than the default DUT                                             |
| T11   | `SCRUB_ENABLE=1` (single-clock)    | Seed a clean word, hierarchically flip one bit in the stored codeword, hold the user idle for `4 × SD × 4` cycles, then verify the scrubber repaired the storage |
| T12   | `SCRUB_ENABLE=1` (single-clock)    | Scrubber against user traffic, each case aimed at the write-back cycle of a faulty word: a user write elsewhere holds the write-back off (`o_scrub_correct = 0`) and the scrubber retries the same address; a user write to the faulty word is not overwritten; reads on every cycle while the scrubber repairs another word see no change, and `rdata` holds while the user is idle; every word reads back clean afterwards |

Test summary on the last run (Verilator 5.052, 2026-10-31): **29660 PASS, 0 FAIL** (909 from
T1–T12 plus 28751 from the `ecc_env` configurations below). Before the `rrst` checks were added,
Icarus Verilog 11.0 ran 29638 checks with 0 FAIL; the random patterns differ between the two
simulators, so the beyond-T counts and the checks that depend on them differ by a few. Under Vivado
2024.2 xsim (`make xilinx_all`, 2026-11-01): **29679 PASS, 0 FAIL**, again with its own random
patterns. Until `VER-020` every Reed-Solomon configuration failed there (27528 checks), because
xsim miscompiled the syndrome loop (§10).

`ecc_env` runs one `ecc_memory` per configuration on its own clocks (`wclk` 100 MHz, `rclk` ~71 MHz,
the scrubber configurations included) with random data, `INJECT_PORT = 1` and a model of the stored
data. Every configuration checks:

- **Known answer** (Reed-Solomon, `SYM` of 3 to 8): the check symbols stored for the data
  word `1` equal the values of an independent reference implementation of the generator polynomial.
- **Storage layout**: the data part of the (joint or split) storage equals the written word, pad bits zero.
- Fill and full read-back without errors (`sec = ded = 0`).
- **Every single-bit error** (Hamming) or **every single-symbol error with every non-zero value at every
  position** (Reed-Solomon): `sec = 1`, `ded = 0`, `rdata` exact.
- **Every double-bit error** (Hamming): `ded = 1`, `sec = 0`.
- `RS_T = 2`: every pair of wrong symbols (all values for `SYM` of 3 or 4, random values otherwise) is
  corrected, and every burst of 2 to `SYM + 1` bits at every offset is corrected.
- More than `RS_T` wrong symbols (random positions and values): never silent (`sec` or `ded`), and when
  a correction is claimed the re-encoded result must be a codeword within `RS_T` symbols of the
  received word (the claimed data is written to a scratch address and its stored codeword compared).
- Faults placed in the stored arrays (not through the inject port) and removed again: corrected
  (`sec = 1`) or detected (`ded = 1`), and the word reads clean afterwards.
- `rrst` clears the read register (`rdata = 0`, `sec = ded = 0`), which stays clear after `rrst` falls
  until the next read, and that read returns the stored word.
- Scrubber configurations: every correctable fault is repaired by idle-time write-back, the number of
  `o_scrub_correct` pulses equals the number of faulty words, and an uncorrectable Hamming word is left
  untouched. Then `64 × D` random steps of user writes, checked reads (corrected data, never `ded`),
  idle gaps and fresh correctable faults while the scrubber runs, followed by an idle period after
  which every word must read back its model value with `sec = 0`; the phase fails unless at least one
  write-back was pre-empted by a user write.

| Env | Code | `N` | `SYM` | `RS_T` | `SPLIT_STORAGE` | `SYNC_STATUS` | Scrubber |
|-----|------|-----|-------|--------|-----------------|---------------|----------|
| e0  | Hamming | 8  | — | — | 1 | 0 | no |
| e1  | Hamming | 16 | — | — | 1 | 1 | no |
| e2  | RS | 16 | 4 | 1 | 0 | 0 | no |
| e3  | RS | 16 | 4 | 2 | 0 | 0 | no |
| e4  | RS | 32 | 8 | 2 | 1 | 0 | no |
| e5  | RS | 8  | 5 | 1 | 1 | 1 | no |
| e6  | RS | 8  | 3 | 2 | 0 | 0 | no (`n = 7`, the longest code of GF(8)) |
| e7  | RS | 24 | 6 | 2 | 1 | 0 | no |
| e8  | RS | 8  | 8 | 1 | 0 | 0 | no (`K = 1`) |
| e9  | RS | 10 | 4 | 2 | 0 | 1 | no (`N` not a multiple of `SYM`) |
| e10 | RS | 14 | 7 | 2 | 0 | 0 | no |
| s0  | RS | 8  | 4 | 1 | 0 | 0 | yes |
| s1  | RS | 8  | 5 | 2 | 1 | 0 | yes |
| s2  | Hamming | 8 | — | — | 1 | 0 | yes |

40 single-line RTL mutants (primitive polynomials, generator roots, encoder feedback and taps, field
multiply and inverse, syndrome and locator arithmetic, Chien search, error values, corrected-word and
shortened-code checks, status and data selection, split-storage mapping, scrubber write-back, Hamming
correction and parity, inject port) are all caught, as are three scrubber mutants: a write-back
that is not pre-empted by a user write (T12 and every scrubber configuration fail), a pre-empted
write-back that is dropped instead of retried (T12 fails), and a scrub read on a user-write cycle
(T12 and every scrubber configuration fail). Two read-reset mutants are caught too: `rrst` that
does not mask the read register (21 checks fail), and a mask that lifts on the first cycle after
`rrst` instead of at the next read (12 fail: T2 and every configuration without the scrubber).

### 7.3 How to Run

```bash
cd iadtm_ip/units/memory/ecc_memory
make verilator_all     # Verilator; C++ built at -O0 (see the Makefile)
make xilinx_all        # xvlog + xelab + xsim, from the Vivado that xilinx_synth uses
make questa_all        # vlib + vlog + vsim
make verilator_sky130  # Sky130 macro path with the OpenRAM model (§7.4); verilator_all runs it too
```

### 7.4 Sky130 Macro Path (`SKY130_SRAM`)

`make verilator_sky130` builds `hvl/ecc_memory_sky130_tb.sv` with `-DSKY130_SRAM` and the
OpenRAM behavioural model of `sky130_sram_1kbyte_1rw1r_8x1024_8` (`hvl/sky130_sram/`) in place
of the black box `hdl/*_bb.v`, which LibreLane uses. Three DUTs, `N = 8`, `D = 1024`: `u_scrub`
with `SCRUB_ENABLE = 1`, `u_plain` with the defaults and `u_sync` with `SYNC_STATUS = 1`, as
LibreLane builds it; `wclk` 10 ns, `rclk` 14 ns. The model
writes and reads on the falling edge after the edge that samples a request, gives read data
3 ns later and sets it to X 1 ns after the next rising edge. Faults go into the macros' own
arrays.

| Test | DUT | Scenario |
|------|-----|----------|
| S1 | `u_scrub`, `u_plain` | The `gen_sky130_sram` branch is elaborated (two macros each) |
| S2 | `u_scrub`, `u_plain` | Fill all 1024 words and read back: data exact, `sec = ded = 0`; padding bits 15:13 stored as 0; both DUTs store the same words; no write-back on clean data |
| S3 | `u_scrub` | `rdata` holds for five `rclk` cycles with `rena` low; `rrst` reads 0 until the next read |
| S4 | `u_scrub` | Idle scrubbing: single-bit faults in 64 words, every codeword bit in both macros; one `o_scrub_correct` pulse per fault, and every stored word equals the clean one bit for bit; a double-bit fault across both macros is not written and reads `ded = 1` |
| S5 | `u_scrub` | 6,000 random steps in 32 words: user writes, reads (written data, never `ded`), idle gaps and new faults while the scrubber runs; user writes pre-empt write-backs; once idle every stored word is clean |
| S6 | `u_plain` | Read-back; a single-bit fault reads `sec = 1` with the data corrected, a double-bit one `ded = 1` |
| S7 | `u_sync` | A read every clock over words with no, one and two faults: `rdata`, `sec` and `ded` come one `rclk` after `u_plain`'s, hold while `rena` is low, and `rrst` clears them |

Last run (Verilator 5.052, 2026-12-25): **4886 PASS, 0 FAIL**; S5 placed 758 faults, the
scrubber wrote back 102 (user writes replaced the rest first) and 18 write-backs were pre-empted.
Before this bench `rdata` on this path did not hold: it became X (0 in Verilator) one
nanosecond after the `rclk` edge after a read, and `rrst` cleared it only while high; S3
fails on that RTL. Five mutants of the macro wiring are caught: no scrub write-back
(`web0` from the user write alone), the user's codeword written back, the scrubber decoding
port 1, no scrub read (`csb0` from writes alone), and the hold register always selected. S7
also fails with `SYNC_STATUS` off (259 checks) and with output registers that ignore `rrst` (1).

---

## 9. Synthesis Results (Yosys)

This unit's storage is the inferred `mem[0:D-1]` array; the encoder and
decoder are combinational glue. §9.2 reports one `$mem_v2` cell of
width `C = N + P + 1 = 13` and depth `D = 1024`, plus the XOR / mux
fabric. All optional features default OFF for the standalone synth so
yosys strips the optional flop stages, the inject XOR, and the scrubber
FSM.

### 9.1 Flow

This section records the legacy mapped sky130hd synthesis baseline for this
unit. This unit sets
`ORFS_PRESERVE_MEMORIES := 1` so both flows preserve the codeword
storage as a `$mem_v2` cell.

`hdl/ecc_memory.sv` is converted to plain Verilog with
[`sv2v`](https://github.com/zachjs/sv2v), then driven through Yosys with
the script in [`syn/synth.ys`](syn/synth.ys). Reproduce locally:

```bash
source /NAS/tools/openroad/env.sh && make librelane_synth
                      # ORFS: yosys + abc -liberty (sky130hd),
                      # log → ecc_memory_orfs_synth.log
```

Whole-tree ORFS sweep: `make -C iadtm_ip orfs-survey` → `orfs_survey.csv`.

Tool versions used for the numbers below: ORFS-bundled yosys 0.64 + sky130hd
`tt_025C_1v80` corner.
Default parameters: `N=8`, `D=1024`, `SYNC_STATUS=0`, `INJECT_PORT=0`,
`SCRUB_ENABLE=0`.

### 9.2 Legacy Mapped Synthesis (sky130hd)

Numbers come from the final `=== ecc_memory ===` stat block of the generated
`ecc_memory_orfs_synth.log`; RAM-block parameters come from the generated
`ecc_memory_orfs.json`.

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
the output stage; `SCRUB_ENABLE=1` adds the scrubber's own decoder and
re-encoder, a C-bit codeword register on `wclk`, the state flop and an
A-bit address counter (§9.3).

Sky130hd has no native SRAM macro, so the `$mem_v2` stays unmapped;
an OpenRAM macro would supply the µm² area.

### 9.3 Code and Storage Options (generic Yosys)

The default configuration (`CODE = 0`, joint storage) is unchanged by the Reed-Solomon and
split-storage options: a generic Yosys run (`read_verilog -sv; synth -flatten; stat`, memory
mapped to flops) gives the same 28,941 cells for `N = 8`, `D = 1024` before and after this
change, so the sky130hd numbers above still describe it (the ORFS flow was not re-run). With
`SPLIT_STORAGE = 1` the same run gives 28,940 cells: the storage bits are the same, only the
arrays are separated.

To compare the code logic alone, the table below uses a two-word memory (`D = 2`), so the
storage contributes only a few dozen flops and the count is dominated by the encoder and
decoder. Same generic Yosys run.

| Configuration (`D = 2`)                          | Codeword `C` | Cells |
|--------------------------------------------------|--------------|-------|
| Hamming SECDED, `N = 16`                         | 22           | 422   |
| Hamming SECDED, `N = 16`, `SPLIT_STORAGE = 1`    | 22           | 422   |
| Hamming SECDED, `N = 32`                         | 39           | 821   |
| Reed-Solomon, `N = 16`, `SYM = 4`, `RS_T = 1`    | 24           | 511   |
| Reed-Solomon, `N = 16`, `SYM = 4`, `RS_T = 2`    | 32           | 2,583 |
| Reed-Solomon, `N = 16`, `SYM = 4`, `RS_T = 2`, `SPLIT_STORAGE = 1` | 32 | 2,583 |
| Reed-Solomon, `N = 32`, `SYM = 8`, `RS_T = 1`    | 48           | 1,132 |
| Reed-Solomon, `N = 32`, `SYM = 8`, `RS_T = 2`    | 64           | 7,778 |

`RS_T = 1` costs about as much as the Hamming decoder; `RS_T = 2` is five to seven times larger and
should normally be used with `SYNC_STATUS = 1`.

`SCRUB_ENABLE = 1` gives the scrubber its own decoder and re-encoder on the write clock, so its cost
grows with the decoder. Same generic run, `D = 2`, Yosys 0.30:

| Configuration (`D = 2`, `SCRUB_ENABLE = 1`)      | Before (shared read-path decoder) | Write-clock scrubber |
|--------------------------------------------------|-----------------------------------|----------------------|
| Hamming SECDED, `N = 16`                         | 530                               | 855                  |
| Reed-Solomon, `N = 16`, `SYM = 4`, `RS_T = 1`    | 599                               | 1,016                |
| Reed-Solomon, `N = 16`, `SYM = 4`, `RS_T = 2`    | 2,756                             | 5,139                |

With `SCRUB_ENABLE = 0` the scrubber logic is removed and the counts above are unchanged within one or
two cells (28,941 for the default `N = 8`, `D = 1024`; 28,940 before).

The `rrst` flag that lets the read register sit in block RAM (`HW-018`, §9.4) adds 15 cells to the
default configuration in the same Yosys 0.30 run: 28,955, against 28,940 before it.

### 9.4 FPGA Block RAM (Quartus, Vivado)

`make altera_synth` (Quartus 18.0, the shared EP4CGX75 default) and `make xilinx_synth`
(Vivado 2024.2, `xc7a35t`) at the default `N = 8`, `D = 1024`:

| Tool | Before `HW-018` | After |
|------|-----------------|-------|
| Quartus, Cyclone IV | 23,296 logic elements, 13,325 registers, no RAM | 60 logic elements, 1 register, one 1024 × 13 simple-dual-port RAM (13,312 bits) |
| Vivado, Artix-7 | 22 LUTs, 0 registers, 0.5 block RAM tile | 26 LUTs, 1 register, 0.5 block RAM tile |

Before `HW-018`, `rrst` cleared the read register itself. Block RAM has no synchronous clear on
its read register, so Quartus reported the memory as uninferred "due to asynchronous read logic"
and built it from registers, and the Makefile pointed `altera_synth` at the EP4CE115. Synthesis
for the EP4CE6 gives the same result (60 of its 6,272 logic elements). `SPLIT_STORAGE = 1`, the Reed-Solomon
code (`N = 16`, `SYM = 4`, `RS_T = 1`) and `SYNC_STATUS = 1` map to block RAM as well. With
`SCRUB_ENABLE = 1`, Quartus serves the scrubber's `wclk` read from a second copy of the RAM
(26,624 bits in all) rather than building one true-dual-port RAM.

### 9.5 Sky130 Layout with the SRAM Macros (LibreLane)

`make librelane` (LibreLane 3.0.5, OpenROAD 26Q2-1164, sky130A, `sky130_fd_sc_hd`; 2026-12-25), `N = 8`,
`D = 1024`, `SYNC_STATUS = 1`, both clocks 10 ns with 2 ns taken by the I/O delays. The macros' placement
and power hookup and the timing settings are in [`syn/librelane.json`](syn/librelane.json).

| Item | Result |
|------|--------|
| Die | 1100 x 640 um, two `sky130_sram_1kbyte_1rw1r_8x1024_8`, 3,654 standard cells (3,252 of them tap cells; fill not counted) |
| Worst setup slack | +2.30 ns typical (`tt_025C_1v80`), +0.31 ns slow (`ss_100C_1v60`) |
| Worst hold slack | +0.33 ns typical, +0.12 ns fast (`ff_n40C_1v95`) |
| Routing, antenna, power grid | 0 violations |
| DRC (Magic and KLayout), LVS | 0 errors; the netlists match |

With `SYNC_STATUS = 0` the same flow misses setup at the typical corner (-0.19 ns) and the slow one
(-2.42 ns): the macros read on the falling edge, which leaves half a clock for the read, the
decoder and the output delay.

---

## 10. Known Issues / TODO

No known functional issues. Optional enhancements parked for later:

- **Reed-Solomon scope.** `RS_T` is limited to 1 and 2, the decoder is combinational
      (large for `RS_T = 2`, set `SYNC_STATUS = 1` for timing), there is no erasure decoding and
      no interleaving; a pattern of more than `RS_T` wrong symbols may be miscorrected. A
      pipelined or iterative (Berlekamp-Massey) decoder would lift the `RS_T` limit.
- **Vendor-RAM mapping of the split arrays.** `SPLIT_STORAGE = 1` keeps `mem_d` / `mem_c` as
      inferred arrays; only the joint `N = 8`, `D = 1024` Hamming configuration maps onto the
      Sky130 hard macros (`SKY130_SRAM`).
- **Sky130 macro path: simulated and laid out, not made.** `make verilator_sky130` (§7.4) runs it on
      the OpenRAM behavioural model, and `make librelane` (3.0.5, 2026-12-25) lays it out with
      `SYNC_STATUS=1`: setup at 10 ns and hold are met at all nine corners (table in §9.5). Open:
      the PDK has the macro's timing for the typical corner only, so the slow and fast corners use
      that for the macro; 111 max-slew and 2 max-capacitance warnings remain at the worst corner
      (at the typical one most are the macro library's 0.04 ns input limit); Magic's DRC takes the
      macro as a black box, since the PDK's own SRAM layout gives millions of errors there. The
      hold register (§1) captures the macro's `dout1` on the `rclk` edge after a read (VERIFY:
      `dout1`'s hold time after `clk1` covers that capture). The layout has not been simulated.
- **Vivado xsim call-argument miscompile (tool, worked around).** Vivado 2024.2 xsim returns X
      for a function call whose arguments are a variable-index part-select and another function
      call, such as `gf_mul(cw[pos*SYM +: SYM], gf_alpha(e))`, in functions and `always` blocks
      alike; `automatic` does not help. With a constant index, or a plain variable in place of
      the inner call, the result is right. `rs_syn` therefore passes the symbol and the power
      of alpha through variables. Vivado synthesis is not affected: its netlist of the
      original loop matched a reference model on 4004 vectors. Keep new GF code out of this
      form.

---

## 11. Revision History

| Date       | Author         | Summary | Resolved Issues |
|------------|----------------|---------|-----------------|
| 2026-02-25 | GitHub Copilot | Complete rewrite of an earlier draft: converted pseudocode/notes into synthesisable parameterised RTL with a working SECDED encoder, dual-clock memory, decoder, and `sec` / `ded` status outputs. | • Declared module name didn't match `endmodule` line<br>• Body was uncompilable pseudocode<br>• No memory array instantiated<br>• Hardcoded for N=8<br>• `rdata` output was a wire and never driven<br>• No `sec` / `ded` outputs existed<br>• `bram_wdata` referenced without declaration |
| 2026-05-18 | Kyle Gilsdorf  | First standardisation pass. Added Makefile, `inc/ecc_memory_filelist.mk`, `syn/synth.ys`, `ipxact/component.xml`. Rewrote README to README_STANDARD §1–§11 form with §9.1/§9.2/§9.2 synthesis results (1× `$mem_v2`, 13,312 stored bits, 82 combinational cells in sky130hd). Reformulated `calc_parity_bits` in Verilog-2001 style so yosys's native frontend accepts it as a constant function (orfs_synth path); behaviour unchanged. | • Missing Makefile + filelist<br>• Missing `syn/synth.ys`<br>• Missing IP-XACT<br>• Non-conforming README layout<br>• SV `return` / empty-loop syntax rejected by yosys's constant-function evaluator |
| 2026-05-18 | Kyle Gilsdorf  | Closed all three §10 TODOs. Added the **`SYNC_STATUS`** parameter (extra `rclk` flop stage on `rdata` / `sec` / `ded`), the **`INJECT_PORT`** parameter + `i_inject_mask` port (XOR'd into the decoder path between memory and corrector), and the **`SCRUB_ENABLE`** parameter (single-clock idle-time read-modify-write scrubber with `o_scrub_busy` / `o_scrub_addr` / `o_scrub_correct` telemetry outputs). New tests T9 (inject), T10 (latched outputs), T11 (scrubber refresh) all PASS; fixed a pre-existing T8 stress-test bug where post-clear ref_mem checks tripped on residue from T1–T7 (now only addresses T8 actually wrote are verified). Total: **886 PASS, 0 FAIL**. Standalone synth: 89 cells (was 82), 0 FFs, 1 `$mem_v2` (13,312 bits) — all three optional features default off so the standalone numbers reflect only the new effective-port mux fabric. | • [closed] **Latched ECC-status outputs** — `SYNC_STATUS` parameter<br>• [closed] **Error-injection port for production diagnostics** — `INJECT_PORT` + `i_inject_mask`<br>• [closed] **Scrubbing counter** — `SCRUB_ENABLE` + `o_scrub_*` telemetry<br>• [closed] Pre-existing T8 stress-test ref/DUT-memory mismatch |
| 2026-10-09 | Kyle Gilsdorf  | **Reed-Solomon symbol code and split storage.** New parameters `CODE` (0 = Hamming SECDED, the default; 1 = Reed-Solomon), `SYM`, `RS_T` (one or two wrong symbols corrected per word, so a burst inside a symbol, or inside two symbols with `RS_T = 2`, is corrected) and `SPLIT_STORAGE` (data part and check part in separate arrays). The default configuration, the port list and the stored codeword layout are unchanged (28,941 cells in a generic Yosys run before and after). Reed-Solomon uses a systematic encoder over GF(2^`SYM`) and a combinational syndrome decoder (Cramer's rule, Chien search, corrected-word check, shortened-code pad check). Testbench extended with `ecc_env` (fourteen configurations: independent known-answer check symbols, every single-symbol / single-bit and every double-bit or symbol-pair error, bursts, more-than-`RS_T` errors with a re-encode check of claimed corrections, faults in the stored arrays, scrubber write-back; 40 RTL mutants caught), **29412 PASS, 0 FAIL**. | • [closed] **Multi-symbol codes**<br>• [closed] **Asymmetric data / codeword storage** |
| 2026-10-13 | Kyle Gilsdorf  | **Altera synthesis targets the EP4CE115.** The unit completes the shared `xilinx_synth` / `altera_synth` targets (`8f187ffc`). The codeword memory is read asynchronously, which Cyclone IV block RAM cannot do, so Quartus builds it from 13,325 registers (23,294 logic elements) at the default `N = 8`, `D = 1024`; the Makefile sets `ALTERA_SYNTH_DEVICE` to the EP4CE115 because the EP4CE6 has 6,272 logic elements. Vivado maps the same configuration to half a block RAM tile on the `xc7a35t`. No RTL change. | _none_ |
| 2026-10-24 | Kyle Gilsdorf  | **Scrubber moved to the write clock (`BUG-008`).** The scrubber now reads, decodes and writes back entirely on `wclk` through the write-side port, with its own decoder and re-encoder, so `SCRUB_ENABLE = 1` no longer requires `wclk == rclk` and never uses the read port; `o_scrub_*` are in the `wclk` domain and `wrst` resets the scrubber. The old single-clock scrubber also corrupted data whenever the user was active mid-iteration: a user write in the write-back cycle was dropped, a user read in the wait cycle made it write that word's corrected data into the scrubbed address, and a user write to the scrubbed address was overwritten by the stale correction. Now a user write always takes the port and a pre-empted write-back is retried. The Hamming encoder and decoder became functions shared by both paths. New T12 and a dual-clock traffic phase in the scrubber `ecc_env` configurations; three scrubber mutants caught. **29638 PASS, 0 FAIL** (Icarus). Generic Yosys: default 28,941 cells (28,940 before); the scrubber costs its own decoder (§9.3). | • [closed] **Scrubber CDC** (`BUG-008`)<br>• [closed] Scrubber lost or redirected user data when the user was active during a scrub iteration |
| 2026-10-27 | Kyle Gilsdorf  | **Moved from Icarus to Verilator 5.052** (`make verilator_all`): 29633 PASS, 0 FAIL. The Makefile builds without UVM and compiles the generated C++ at `-O0`: at the default `-Os`, g++ did not finish the file holding the Reed-Solomon decode in three hours. |
| 2026-10-31 | Kyle Gilsdorf  | **The codeword memory maps to block RAM on Cyclone IV (`HW-018`).** The read was already registered; `rrst` clearing that register was what kept Quartus from inferring M9K. The read register has no reset now, and `rrst` sets a flag that reads the codeword as zero until the next read, so `rrst` behaves as before. Quartus 18.0: 60 logic elements, 1 register and 13,312 RAM bits, against 23,296 logic elements and 13,325 registers; Vivado still uses half a block RAM tile (26 LUTs, 1 register; 22 and 0 before). The Makefile no longer overrides the Altera device. T2 now checks `rrst` instead of printing `rdata`, and every configuration without the scrubber checks that the cleared read holds until the next read: **29660 PASS, 0 FAIL** (Verilator 5.052). | • [closed] **Asynchronous read on Cyclone IV** (`HW-018`) |
| 2026-11-01 | Kyle Gilsdorf  | **Reed-Solomon configurations pass under Vivado xsim (`VER-020`).** xsim 2024.2 miscompiled the syndrome loop: a call whose arguments are a variable-index part-select and another function call, `gf_mul(cw[pos*SYM +: SYM], gf_alpha((j * pos) % NF))`, came back X, so the syndromes were wrong, injected errors read back with `sec = 0` and all 27528 Reed-Solomon checks failed. `rs_syn` now passes the symbol and the power of alpha through variables, with no change in behavior. The RTL was legal: Vivado synthesis of the original loop matched a reference model on 4004 vectors at gate level. `make xilinx_all` has a recipe now (xvlog, xelab and xsim beside the Vivado `xilinx_synth` uses, passing on the bench's summary line). xsim: 29679 PASS, 0 FAIL; Verilator 5.052: 29660 PASS, 0 FAIL. | `VER-020` |
| 2026-11-05 | Kyle Gilsdorf  | **`make xilinx_all` uses the shared recipe (`BUG-014`).** The unit's local xsim recipe moved to `iadtm_ip/inc/tools.mk`; the unit keeps its pass check through `XILINX_SIM_PASS_REGEX`. Vivado 2023.2 xsim: 29679 PASS, 0 FAIL. | `BUG-014` |
| 2026-12-21 | Kyle Gilsdorf  | **The Sky130 macro path is simulated, with the scrubber (`VER-044`).** New `hvl/sky130_sram/` (the OpenRAM behavioural model of `sky130_sram_1kbyte_1rw1r_8x1024_8`, Apache-2.0), `hvl/ecc_memory_sky130_tb.sv` and `make verilator_sky130`, which `verilator_all` now runs. The scrubber's read, check and write-back through port 0 work as on the inferred path. The bench found that `rdata` did not hold after a read on this path, as the macro drives `dout1` only until just after the next `rclk` edge: `gen_sky130_sram` now keeps the last word in a 13-bit register (`rd_hold`) and uses the `rd_clr` flag for `rrst`, as the other paths do. Verilator 5.052: 4621 PASS, 0 FAIL; `ecc_memory_tb` 29660 PASS, 0 FAIL, unchanged. LibreLane not run. | `VER-044` |
| 2026-12-25 | Kyle Gilsdorf  | **The functions are `automatic` (`BUG-098`).** As static functions, their shared arguments got one driver per call from the slang front end, so LibreLane's converted Verilog had nets driven by two gates (34 Yosys `check` problems at the defaults, now 0). No change in behaviour: `make verilator_all` passes, and the converted netlist matches the RTL on 100,000 random reads without injected errors. `make librelane` now gets as far as the power grid (§10). | `BUG-098` |
| 2026-12-25 | Kyle Gilsdorf  | **`make librelane` lays the Sky130 macro path out and meets 10 ns (§9.5).** New `syn/librelane.json` places the two SRAM macros and connects their power; the LibreLane build sets `SYNC_STATUS=1`, one more `rclk` cycle of read latency there. The RTL and the defaults are unchanged. `ecc_memory_sky130_tb` has a third DUT with `SYNC_STATUS=1` (S7). Verilator 5.052: 4886 PASS, 0 FAIL; `ecc_memory_tb` 29660 PASS, 0 FAIL. | • Two unplaced macros stopped the flow at the power grid<br>• Setup missed at 10 ns with combinational outputs |
