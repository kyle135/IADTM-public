# true_dual_port_memory

**Unit path:** `iadtm_ip/units/memory/true_dual_port_memory`

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../ISSUES.md).

True dual-port memory. Two independent ports — A and B — each
with its own clock, sync reset, address, chip-enable, write-enable,
byte-strobes, write-data, and read-data. **Either port can read OR
write any address** on its own clock edge; the two ports operate in
parallel and can target the same or different addresses. The two ports can
be different widths (`DA` / `DB`), and each port's read-during-write
behaviour is selectable (`READ_MODE_A` / `READ_MODE_B`: **READ_FIRST** by
default — the read register receives the
PREVIOUS value of `mem[adr]` when a write commits on the same edge —
**WRITE_FIRST** or **NO_CHANGE**).
Concurrent same-address writes from both ports are a hardware collision
and the resulting stored value is undefined — the integrator must
prevent this. A companion CDC FIFO, `tdp_cdc_fifo`, builds an asynchronous
FIFO directly on this RAM.

The coding style infers Xilinx BRAM (`RAMB18E1`/`RAMB36E1`) and Intel
M20K/M10K primitives in true-dual-port mode. The installed Sky130 OpenRAM
macros provide one read/write port plus one read-only port, so they cannot
preserve this unit's two-write-port contract. `IMPLEMENTATION = "SKY130_SRAM"`
still maps the unit onto them with port B restricted to reads (see §3); the
default `"RTL"` keeps the full contract. LibreLane lays out the
`"SKY130_SRAM"` version (`make librelane` sets the define `SKY130_SRAM` and
`READ_MODE_A = 2`): sky130 has no flip-flop with two write clocks, so the
default cannot be built from standard cells. Its clock period is 18 ns: the macros
read on the falling edge, so the read data has half a period. The PDK has only a
typical timing model for the macro, so the slow-corner check uses slow logic but
typical macro timing.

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
   - 6.6 [Read-During-Write Modes (`READ_MODE_A` / `READ_MODE_B`)](#66-read-during-write-modes-read_mode_a--read_mode_b)
   - 6.7 [Asymmetric Port Widths (`DA` / `DB`)](#67-asymmetric-port-widths-da--db)
   - 6.8 [CDC FIFO Companion (`tdp_cdc_fifo`)](#68-cdc-fifo-companion-tdp_cdc_fifo)
7. [Verification](#7-verification)
   - 7.1 [Files](#71-files)
   - 7.2 [Test Cases](#72-test-cases)
   - 7.3 [How to Run](#73-how-to-run)
9. [Synthesis Results (Yosys)](#9-synthesis-results-yosys)
   - 9.1 [Flow](#91-flow)
   - 9.2 [Legacy Mapped Synthesis (sky130hd)](#92-legacy-mapped-synthesis-sky130hd)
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
        ARST["i_arst_n"] -.-> PA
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
        BRST["i_brst_n"] -.-> PB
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
  | i_arst_n           |                               |          i_brst_n  |
  '-------------------'                               '-------------------'
```

---

## 2. HDL Files

| File | Module | Status |
|------|--------|--------|
| `hdl/true_dual_port_memory.sv` | `true_dual_port_memory` | **Complete** — Port A / Port B with selectable read-during-write mode, optional asymmetric widths, byte-strobes, optional sync reset, optional `$readmemh` preload |
| `hdl/tdp_cdc_fifo.sv` | `tdp_cdc_fifo` | **Complete** — asynchronous FIFO (Gray pointers, two-flop synchronizers) on this RAM, with independent write and read widths |

---

## 3. Parameters

| Parameter         | Type      | Default | Description |
|-------------------|-----------|---------|-------------|
| `D`               | `int`     | 32      | Data bus width in bits (default for both `DA` and `DB`). Must be a multiple of 8 when any bit of `i_awstrb` / `i_bwstrb` is ever de-asserted. |
| `N`               | `int`     | 1024    | Number of port-A words in the RAM |
| `A`               | `int`     | 10      | Port A address width (`i_aadr`); 10 matches the default `N = 1024` |
| `REGISTERED`      | `bit`     | `1`     | `1` = registered (1-cycle) read; `0` = combinational read (behavioural model only; `READ_MODE_x` has no effect) |
| `RESET_RDAT`      | `bit`     | `0`     | `1` = `i_arst_n` / `i_brst_n` synchronously clear `o_ardat` / `o_brdat`. `0` = no reset-port effect; both `i_arst_n` and `i_brst_n` ignored |
| `MEM_INIT_FILE`   | untyped   | `""`    | Non-empty string ⇒ `$readmemh(MEM_INIT_FILE, mem)` runs at elaboration. Empty ⇒ zero-init in simulation only. With asymmetric widths the hex words are the narrow storage words |
| `DA`              | `int`     | `D`     | Port A data width in bits |
| `DB`              | `int`     | `D`     | Port B data width in bits. `DA` and `DB` must be integer multiples of one another |
| `AB`              | `int`     | `A` (`DA = DB`), otherwise `$clog2(N*DA/DB)` | Port B address width (`i_badr`) |
| `READ_MODE_A`     | `int`     | `0`     | Port A read-during-write: `0` READ_FIRST, `1` WRITE_FIRST, `2` NO_CHANGE |
| `READ_MODE_B`     | `int`     | `0`     | Port B read-during-write: `0` READ_FIRST, `1` WRITE_FIRST, `2` NO_CHANGE |
| `IMPLEMENTATION`  | untyped   | `"RTL"` | `"RTL"` = inferred memory. `"ALTERA"` = `altsyncram` `BIDIR_DUAL_PORT` (needs `DA = DB = D`, READ_FIRST). `"XILINX"` = `RAMB16_S9_S9` (needs `DA = DB = 9`, `A <= 11`, READ_FIRST). Both vendor paths ignore the byte strobes and `MEM_INIT_FILE`, and `ALTERA` also ignores `RESET_RDAT`. The legacy defines `ALTERA_DUAL_PORT_RAM` / `XILINX_DUAL_PORT_RAM` still change the default to `"ALTERA"` / `"XILINX"`, and the define `SKY130_SRAM` to `"SKY130_SRAM"`. `"SKY130_SRAM"` = four `sky130_sram_1kbyte_1rw1r_32x256_8` OpenRAM macros: port A on the macro RW port, port B on the read-only port, so **port B cannot write** and port A does not read on a write cycle. Requires `DA = DB = 32`, `N = 1024`, `A = 10`, `REGISTERED = 1`, `RESET_RDAT = 0`, empty `MEM_INIT_FILE`, `READ_MODE_A = 2`; any other value of `IMPLEMENTATION` or configuration is an elaboration `$error` |

Derived constants:

| Constant | Formula     | Description                              |
|----------|-------------|------------------------------------------|
| `B`      | `(DA + 7)/8`| Port A byte-enable width (`i_awstrb`); port B uses `(DB + 7)/8` |
| `DM`     | `min(DA, DB)`| Storage word width (the narrower port) |
| `NM`     | `N * DA / DM`| Storage words in the array |

---

## 4. Port Map

All ports follow the IADTM coding-standard direction prefix convention.
See [`iadtm_ip/doc/CODING_STANDARDS.md`](../../../doc/CODING_STANDARDS.md).

### 4.1 Port A

| Port       | Dir | Width             | Description    |
|------------|-----|-------------------|----------------|
| `i_aclk`   | in  | 1                 | Port A clock   |
| `i_arst_n`  | in  | 1                 | Port A active-low synchronous reset of `o_ardat`. Only effective when `RESET_RDAT = 1`; tie high if unused. Memory contents are *not* cleared. |
| `i_aadr`   | in  | `[$clog2(N)-1:0]` | Port A address |
| `i_aena`   | in  | 1                 | Port A chip-enable. Gates both read and write — when low, `o_ardat` holds and no write commits. |
| `i_awena`  | in  | 1                 | Port A write-enable (effective only when `i_aena = 1`). |
| `i_awstrb` | in  | `[(DA+7)/8-1:0]`  | Port A per-byte write strobes. Bit `b` set ⇒ `mem[i_aadr][b*8 +: 8]` updates from `i_awdat[b*8 +: 8]`. Tie all-ones for a whole-word write. |
| `i_awdat`  | in  | `[DA-1:0]`        | Port A write data bus |
| `o_ardat`  | out | `[DA-1:0]`        | Port A read data bus (registered; READ_FIRST by default — returns the OLD value of `mem[i_aadr]` even when written on the same edge; see `READ_MODE_A`) |

### 4.2 Port B

| Port       | Dir | Width             | Description    |
|------------|-----|-------------------|----------------|
| `i_bclk`   | in  | 1                 | Port B clock   |
| `i_brst_n`  | in  | 1                 | Port B active-low synchronous reset of `o_brdat`. Only effective when `RESET_RDAT = 1`; tie high if unused. |
| `i_badr`   | in  | `[AB-1:0]`        | Port B address |
| `i_bena`   | in  | 1                 | Port B chip-enable. Gates both read and write. |
| `i_bwena`  | in  | 1                 | Port B write-enable (effective only when `i_bena = 1`). |
| `i_bwstrb` | in  | `[(DB+7)/8-1:0]`  | Port B per-byte write strobes. |
| `i_bwdat`  | in  | `[DB-1:0]`        | Port B write data bus |
| `o_brdat`  | out | `[DB-1:0]`        | Port B read data bus (registered; READ_FIRST by default; see `READ_MODE_B`) |

---

## 6. Protocol Behavior

### 6.1 Read / Write Truth Table (per port)

The two ports have identical behaviour; the table below uses Port A
(read Port B by substituting `b` for `a`).

| `i_arst_n` | `i_aena` | `i_awena` | `i_awstrb` | Action (one `i_aclk` posedge) |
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
region). This is the default (`READ_MODE_A` / `READ_MODE_B = 0`); §6.6
describes WRITE_FIRST and NO_CHANGE.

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
`i_arst_n` and `i_brst_n` are ignored; tie them high. Memory contents and
both read registers are uninitialised at power-up, matching vendor BRAM
behaviour.

With `RESET_RDAT = 1`, asserting `i_arst_n = 0` (resp. `i_brst_n = 0`)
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

### 6.6 Read-During-Write Modes (`READ_MODE_A` / `READ_MODE_B`)

With a registered read (`REGISTERED = 1`) each port has its own read-during-write mode, selected
by `READ_MODE_A` / `READ_MODE_B`. It governs what the read register receives on an edge where
the **same port** writes (`i_xena = 1`, `i_xwena = 1` and at least one strobe set) while it
reads; a cycle with `i_xwena = 1` and all strobes low is a plain read.

| Value | Mode | Read register on a same-port write | Read register without a write |
|-------|------|-------------------------------------|-------------------------------|
| `0`   | READ_FIRST (default) | The OLD `mem[adr]` | `mem[adr]` |
| `1`   | WRITE_FIRST | The word as stored: strobed bytes show `i_xwdat`, the other bytes the old contents | `mem[adr]` |
| `2`   | NO_CHANGE | Unchanged (holds its previous value) | `mem[adr]` |

The write itself is identical in all modes. A reset (`RESET_RDAT = 1`, `i_xrst_n = 0`) clears the
read register and suppresses the write of that cycle in every mode. With `REGISTERED = 0` the read is
combinational and the mode has no effect. A write on one port and a read of the same address on
the other port is a cross-clock race in every mode (see §6.3). The vendor-primitive paths
(`IMPLEMENTATION = "ALTERA"` / `"XILINX"`) implement READ_FIRST only.

### 6.7 Asymmetric Port Widths (`DA` / `DB`)

Port A is `DA` bits wide and port B `DB` bits wide (both default to `D`, so existing
instantiations are unchanged). `DA` and `DB` must be integer multiples of one another. The array
is stored in words of the narrower width `DM`; the wider port covers `DA / DM` (or `DB / DM`)
consecutive storage words, the **lowest storage word in the least significant bits** (the Xilinx
BRAM layout). Equivalently the memory is one bit string with the port-A word `a` at bit `a * DA`
and the port-B word `b` at bit `b * DB`. `N` counts port-A words; port B has `N * DA / DB` words and
`i_badr` is `AB` bits wide.

| `DA` | `DB` | Port B words (`N = 1024`) | `AB` | Example |
|------|------|---------------------------|------|---------|
| 32   | 8    | 4096                      | 12   | A writes `0x44332211` to word 3; B reads `0x11`, `0x22`, `0x33`, `0x44` at addresses 12 to 15 |
| 8    | 32   | 256                       | 8    | A writes bytes to words 8 to 11; B reads one word at address 2 = `{b11, b10, b9, b8}` |
| 9    | 36   | 256                       | 8    | non-byte widths: one whole-word strobe (`i_xwstrb[0]`) per write |

When the storage word is a multiple of 8 bits `i_awstrb` / `i_bwstrb` have one bit per byte of the
port word; for other widths the strobe is whole-word and only bit 0 is used. The two ports must not
write overlapping bits in the same instant (§6.3 applies to the overlapping bit ranges). The
vendor-primitive paths implement the symmetric configuration only.

### 6.8 CDC FIFO Companion (`tdp_cdc_fifo`)

`hdl/tdp_cdc_fifo.sv` is an asynchronous FIFO built directly on this RAM: port A is the write side
(`i_wclk`), port B the read side (`i_rclk`). Around the RAM it holds only two Gray-coded pointers, a
two-flop synchronizer per direction and the full / empty comparison, so it needs no other unit
(`fifo_asynchronous` reaches the same behaviour through separate counter, Gray-code and synchronizer
units and adds watermark outputs). It also supports different write and read widths.

| Parameter | Default | Description |
|-----------|---------|-------------|
| `DW`      | 32      | Write data width in bits |
| `DR`      | `DW`    | Read data width in bits (an integer multiple or divisor of `DW`) |
| `N`       | 16      | Depth in write words (power of two, at least 2); capacity `N * DW` bits |

| Port | Dir | Width | Description |
|------|-----|-------|-------------|
| `i_wclk`, `i_wrst_n` | in | 1 | Write clock and asynchronous active-low reset of the write domain |
| `i_wena` | in | 1 | Write enable (ignored while `o_full`) |
| `i_wdat` | in | `[DW-1:0]` | Write data |
| `o_full` | out | 1 | Another write word does not fit |
| `i_rclk`, `i_rrst_n` | in | 1 | Read clock and asynchronous active-low reset of the read domain |
| `i_rena` | in | 1 | Read enable (ignored while `o_empty`) |
| `o_rdat` | out | `[DR-1:0]` | Read data, valid the clock after an accepted `i_rena` |
| `o_empty` | out | 1 | Fewer than one read word stored |

The FIFO is a bit stream: a write appends `DW` bits and a read takes the next `DR` bits, the lowest
storage word first (a 32-bit word written to a `DR = 8` FIFO reads back as its four bytes, least
significant byte first; four bytes written to a `DR = 32` FIFO read back as one word with the first byte
in the least significant bits). Each domain counts its own words (`N` write words, `N*DW/DR` read
words, one wrap bit); the pointers cross as Gray code through two flops, are decoded in the other
domain and scaled to storage-word units, and the occupancy is their difference modulo twice the
capacity. `o_full` = occupancy + one write word > capacity; `o_empty` = occupancy < one read word.
Each side sees the other side's pointer a few clocks late, so the flags are conservative: `o_full`
may stay high for a few clocks after a read frees space and `o_empty` for a few clocks after a write,
but data is never overwritten or read before it is written. With nothing read, exactly `N` write
words are accepted. Assert `i_wrst_n` and `i_rrst_n` together while both clocks run and release them
together; the FIFO is then empty.

---

## 7. Verification

### 7.1 Files

| File | Status | Description |
|------|--------|-------------|
| `hvl/true_dual_port_memory_tb.sv` | **Complete** | Directed self-checking testbench; three DUT instances, exercises both ports together, plus `tdp_env` (eight read-mode / width configurations against a flat-bit reference model) and `tdp_fifo_env` (six `tdp_cdc_fifo` configurations against a bit-stream scoreboard) |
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
| T8    | `RESET_RDAT = 1` — pulse `i_arst_n = 0` then `i_brst_n = 0`; verify both read registers clear to zero while memory contents are intact |
| T9    | `MEM_INIT_FILE` — read addresses 0..3 on Port A and Port B; verify both see `0xAAAAAAAA` / `0xBBBBBBBB` / `0xCCCCCCCC` / `0xDDDDDDDD` |

Test summary on the last run: **225832 PASS, 0 FAIL** (T1–T9 plus the environments below).

`tdp_env` drives random traffic on both ports (each port inside its own half of the bit space, so
no cross-port write collisions) and compares both read registers every clock against a reference
model that stores the array as one flat bit string: READ_FIRST, WRITE_FIRST (strobed bytes merged
over the old word) and NO_CHANGE (hold on a write), byte or whole-word strobes, `RESET_RDAT` pulses
(a reset cycle writes nothing) and the combinational read. Each environment also runs directed layout
checks (port A writes, port B reads the same bits through its own width, and the other way round).

| Env | `DA` / `DB` | `REGISTERED` | `RESET_RDAT` | `READ_MODE_A` / `_B` |
|-----|-------------|--------------|--------------|----------------------|
| t0  | 32 / 32     | 1            | 0            | 0 / 1 |
| t1  | 32 / 32     | 1            | 0            | 2 / 0 |
| t2  | 32 / 8      | 1            | 0            | 1 / 2 |
| t3  | 8 / 32      | 1            | 0            | 2 / 1 |
| t4  | 16 / 64     | 0            | 0            | 0 / 0 (no effect) |
| t5  | 9 / 36 (non-byte) | 1      | 1            | 1 / 1 |
| t6  | 8 / 8       | 1            | 1            | 1 / 2 |
| t7  | 64 / 16     | 1            | 0            | 1 / 0 |

`tdp_fifo_env` runs `tdp_cdc_fifo` on asynchronous clocks against a bit-stream scoreboard (the
expected words are rebuilt from the storage words written, lowest first). Per configuration:
empty and not full after reset; with no reads exactly `N` write words are accepted, `o_full` holds
and further writes are refused; the drain returns every word in order and ends empty and not full;
random traffic at 60/60, 90/25, 25/90, alternating bursts and 100/100 compares every word read,
never reads an empty FIFO, conserves the stored words, and checks that `o_rdat` does not change on a
read refused while the FIFO is empty; a reset in the middle of traffic leaves the
FIFO empty and later data exact.

| Env | `DW` / `DR` | `N` | Write / read clock |
|-----|-------------|-----|--------------------|
| f0  | 32 / 32     | 16  | 100 / 71 MHz |
| f1  | 32 / 32     | 16  | 71 / 100 MHz |
| f2  | 32 / 8      | 16  | 100 / 270 MHz |
| f3  | 8 / 32      | 32  | 270 / 100 MHz |
| f4  | 16 / 64     | 16  | 100 / 143 MHz |
| f5  | 64 / 16     | 8   | 100 / 97 MHz |

18 single-line RTL mutants of the memory and 14 of the FIFO (flag thresholds one word early or late,
flags never asserted, writes or reads ignoring full / empty, Gray decode, pointers never crossing,
pointer scaling, read address width, RAM enables, read-mode and width logic) are all caught.

### 7.3 How to Run

```bash
cd iadtm_ip/units/memory/true_dual_port_memory
make verilator_all     # Verilator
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

This section records the legacy mapped sky130hd synthesis baseline for this
unit. This unit sets
`ORFS_PRESERVE_MEMORIES := 1` and uses a `synth -run :fine` pipeline in
[`syn/synth.ys`](syn/synth.ys) so both flows preserve the storage as a
`$mem_v2` cell.

`hdl/true_dual_port_memory.sv` is converted to plain Verilog with
[`sv2v`](https://github.com/zachjs/sv2v), then driven through Yosys with
the script in [`syn/synth.ys`](syn/synth.ys). Reproduce locally:

```bash
source /NAS/tools/openroad/env.sh && make librelane_synth
                      # ORFS: yosys + abc -liberty (sky130hd),
                      # log → true_dual_port_memory_orfs_synth.log
```

Whole-tree ORFS sweep: `make -C iadtm_ip orfs-survey` → `orfs_survey.csv`.

Tool versions used for the numbers below: ORFS-bundled yosys 0.64 + sky130hd
`tt_025C_1v80` corner.
Default parameters: `D=32`, `N=1024`, `RESET_RDAT=0`, `MEM_INIT_FILE=""`.

### 9.2 Legacy Mapped Synthesis (sky130hd)

Same RTL driven through ORFS-bundled Yosys with sky130hd liberty mapping.
Numbers come from the final `=== true_dual_port_memory ===` stat block of the
generated `true_dual_port_memory_orfs_synth.log`; RAM-block parameters come
from the generated `true_dual_port_memory_orfs.json`.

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

- **Vendor-primitive paths.** `IMPLEMENTATION = "ALTERA"` and `"XILINX"` map the
      symmetric READ_FIRST configuration only; asymmetric widths and the other read modes
      belong to the inferred-memory model (an `altsyncram` mapping of `DA` / `DB` and of
      WRITE_FIRST would be a natural extension; NO_CHANGE has no `altsyncram` equivalent).
- **`tdp_cdc_fifo` extras.** No almost-full / almost-empty watermarks or occupancy outputs, and
      no first-word-fall-through read; use `fifo_asynchronous` when those are needed. The two
      domain resets must be applied together.

---

## 11. Revision History

| Date       | Author         | Summary | Resolved Issues |
|------------|----------------|---------|-----------------|
| 2025-07-24 | Kyle Gilsdorf  | Initial design (was simple dual-port mislabeled as true dual-port). | — |
| 2026-02-25 | GitHub Copilot | Complete rewrite as true dual-port with two symmetric R/W ports + `WRITE_FIRST`; cleared 8 bugs. | • Asymmetric port behaviour<br>• Missing collision rules<br>• Stale BRAM-inference style |
| 2026-05-08 | GitHub Copilot | README aligned to actual HDL (write-only write port + read-only read port, dual-clock); fixed port names, added `SYNC_READ`. | • Stale dual-R/W prose<br>• Wrong port names<br>• Missing `SYNC_READ` |
| 2026-05-08 | GitHub Copilot | Testbench extended with `u_dut_comb` (`SYNC_READ=0`) instance and tests T5/T6. | • Coverage gap on `SYNC_READ=0` |
| 2026-05-18 | Kyle Gilsdorf  | README restructured to README_STANDARD §1–§11 form; added §9.1/§9.2/§9.2 ORFS-preserve-memories synthesis flow. | • Non-conforming doc layout<br>• Missing ORFS / Yosys synthesis results |
| 2026-05-18 | Kyle Gilsdorf  | First feature pass: added `i_wstrb`, `RESET_RDAT` + `i_rrst_n`, `MEM_INIT_FILE`. Trimmed Port A/B prose to match the then-dual-clock simple-dual-port HDL. | • [closed] Byte-enable write port<br>• [closed] Initial-contents support<br>• [closed] Reconcile architectural prose vs HDL (partial — see next entry) |
| 2026-05-18 | Kyle Gilsdorf  | **Upgrade to a real symmetric true dual-port.** Port A and Port B are now independent R/W ports — each with its own clock, sync reset, address, chip-enable, write-enable, byte-strobes, write-data, and read-data. READ_FIRST read-during-write semantics. Dropped `SYNC_READ` (true dual-port is always registered). Updated [`fifo_asynchronous`](../../fifo/fifo_asynchronous/hdl/fifo_asynchronous.sv) to wire its write-side onto Port A and its read-side onto Port B (`o_ardat` left unused, `i_bwena` tied 0); the FIFO TB was updated to drop the now-removed `SYNC_READ` parameter. TB rewritten end-to-end (33 PASS) — every test exercises both ports concurrently, including a direct READ_FIRST proof on Port A and symmetric byte-strobe coverage on both ports. | • [closed] **True symmetric dual-port upgrade** — the module name now matches the behaviour |
| 2026-10-09 | Kyle Gilsdorf  | **Read modes, asymmetric widths and CDC FIFO companion.** New parameters `DA`, `DB`, `AB` (asymmetric port widths on the inferred memory, lowest storage word in the least significant bits) and `READ_MODE_A` / `READ_MODE_B` (READ_FIRST, WRITE_FIRST, NO_CHANGE); defaults leave existing instantiations unchanged. New [`tdp_cdc_fifo`](hdl/tdp_cdc_fifo.sv) asynchronous FIFO (Gray pointers, two-flop synchronizers, different write / read widths) built on this RAM. A reset cycle suppresses the write in the asymmetric path as it does in the symmetric one. Testbench extended with `tdp_env` and `tdp_fifo_env` (225832 PASS, 18 memory + 14 FIFO RTL mutants caught). | • [closed] **CDC-FIFO companion**<br>• [closed] **Asymmetric port widths**<br>• [closed] **WRITE_FIRST / NO_CHANGE modes** |
