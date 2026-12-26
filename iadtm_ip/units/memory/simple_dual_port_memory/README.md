# simple_dual_port_memory

**Unit path:** `iadtm_ip/units/memory/simple_dual_port_memory`

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../ISSUES.md).

Single-clock simple dual-port RAM. One write-only port and one read-only
port share the same clock (`i_clk`). Supports per-byte write strobes
(`i_wstrb`), registered or combinational read output (`REGISTERED`),
optional synchronous reset of the read register (`RESET_RDAT` + `i_rst_n`),
`$readmemh`-based memory pre-loading (`MEM_INIT_FILE`), asymmetric write and
read widths (`DW` / `DR`), read byte enables (`READ_STRB` + `i_rstrb`) and a
production error-injection mask on the read data (`INJECT_PORT` + `i_einj_mask`). The memory
array is inferred as Block RAM (BRAM) on Xilinx / Intel FPGAs and as a
single `$mem_v2` cell in both the generic Yosys and legacy mapped synthesis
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
   - 6.5 [Asymmetric Port Widths (`DW` / `DR`)](#65-asymmetric-port-widths-dw--dr)
   - 6.6 [Read Byte Enables (`READ_STRB`)](#66-read-byte-enables-read_strb)
   - 6.7 [Error Injection (`INJECT_PORT`)](#67-error-injection-inject_port)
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

`simple_dual_port_memory` exposes one write port (`i_wadr`, `i_wena`,
`i_wstrb`, `i_wdat`) and one read port (`i_radr`, `i_rena`, `o_rdat`)
sharing a single clock. The internal array is declared as
`reg [D-1:0] mem [0:N-1]` and is expected to map onto a vendor BRAM
primitive — Xilinx `RAMB18E1`/`RAMB36E1` in simple-dual-port mode,
Intel M20K/M10K, or an OpenRAM-generated macro for ASIC flows.

For Sky130 LibreLane builds, the unit Makefile sets the `SKY130_SRAM` define, which makes
`IMPLEMENTATION = "SKY130_SRAM"` the default. The default `D=32`, `N=1024`,
`REGISTERED=1`, `RESET_RDAT=0`, `MEM_INIT_FILE=""` geometry is then implemented with four
`sky130_sram_1kbyte_1rw1r_32x256_8` hard macros. The build requires all
four cells to survive synthesis and fails otherwise. [syn/librelane.json](syn/librelane.json)
places the macros, and the clock period is 18 ns: they read on the falling edge, so the
read data has half a period. The layout uses a copy of the macro's timing model, made
by the Makefile, whose 0.04 ns input transition limit is relaxed to the model's default of
0.5 ns: the tool cannot buffer the read address that fast. The PDK has only a typical
timing model for the macro, so the slow-corner check uses slow logic but typical macro
timing. Without the define the default is
`"RTL"` (portable inferred memory), and a macro-incompatible parameterization that
selects `"SKY130_SRAM"` is an elaboration `$error`.

Key features:

- **Per-byte write strobes** (`i_wstrb[WB-1:0]`, one per `B`-bit byte) let a caller merge
  a byte-level update without a read-modify-write. Tie all-ones for a
  whole-word write (no behavioural change vs. the strobe-less form).
- **`REGISTERED` parameter** picks between registered (1-cycle latency,
  default) and combinational read.
- **`RESET_RDAT` + `i_rst_n`** optionally clears the `o_rdat` hold
  register on a synchronous reset. Default off (no extra mux, BRAM-style
  read port). Only effective when `REGISTERED = 1`.
- **`MEM_INIT_FILE`** runs `$readmemh` at elaboration when set,
  preloading the array from a hex file. Default empty (sim-only
  zero-init under `// synthesis translate_off`).
- **`DW` / `DR`** make the write and read ports different widths (default
  both `D`); see [§6.5](#65-asymmetric-port-widths-dw--dr).
- **`READ_STRB` + `i_rstrb`** read byte enables; see
  [§6.6](#66-read-byte-enables-read_strb).
- **`INJECT_PORT` + `i_einj_mask`** error injection on the read data; see
  [§6.7](#67-error-injection-inject_port).

```mermaid
flowchart LR
    subgraph "Write Port"
        WD["i_wdat[D-1:0]"] --> WP["Write\nLogic"]
        WA["i_wadr[A-1:0]"] --> WP
        WE["i_wena"] --> WP
        WS["i_wstrb[WB-1:0]"] --> WP
    end
    subgraph Storage
        WP -->|"mem[i_wadr][b*B+:B] ← i_wdat[b*B+:B]\n(for each strobed byte b)"| MEM["mem[0:N-1]\n(D bits wide)"]
    end
    subgraph "Read Port"
        MEM -->|"o_rdat ← mem[i_radr]"| RP["Read\nRegister\n(optional reset via i_rst_n)"]
        RA["i_radr[A-1:0]"] --> RP
        RE["i_rena"] --> RP
        RST["i_rst_n"] -.-> RP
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
| `D`               | `int`     | 32      | Data bus width in bits (default for both `DW` and `DR`). Must be a multiple of `B` when any bit of `i_wstrb` is ever de-asserted (i.e. sub-word writes are used). |
| `B`               | `int`     | 8       | Bits per byte: the lane width of `i_wstrb` and `i_rstrb`. The `"ALTERA"` path passes it to the `altsyncram` `byte_size` (8 or 9 on Cyclone IV); `"SKY130_SRAM"` needs 8 |
| `N`               | `int`     | 1024    | Number of write words in the RAM |
| `A`               | `int`     | 10      | Write address width (`i_wadr`); 10 matches the default `N = 1024` |
| `REGISTERED`      | `bit`     | `1`     | `1` = registered read (1-cycle latency); `0` = combinational read |
| `RESET_RDAT`      | `bit`     | `0`     | `1` = `i_rst_n` synchronously clears `o_rdat` to 0 (`REGISTERED = 1` only). `0` = no read-port reset (BRAM-style — `i_rst_n` ignored) |
| `MEM_INIT_FILE`   | untyped   | `""`    | Non-empty string ⇒ `$readmemh(MEM_INIT_FILE, mem)` runs at elaboration. Empty ⇒ array is zero-initialised in simulation only (uninitialised on real silicon, matching vendor BRAM behaviour). With asymmetric widths the hex words are the narrow storage words. |
| `DW`              | `int`     | `D`     | Write data width in bits |
| `DR`              | `int`     | `D`     | Read data width in bits. `DW` and `DR` must be integer multiples of one another |
| `AR`              | `int`     | `A` (`DW = DR`), otherwise `$clog2(N*DW/DR)` | Read address width (`i_radr`) |
| `READ_STRB`       | `bit`     | `0`     | `1` = `i_rstrb` read byte enables are applied to `o_rdat` |
| `INJECT_PORT`     | `bit`     | `0`     | `1` = `i_einj_mask` is XORed into the data read from the array |
| `IMPLEMENTATION`  | untyped   | `"RTL"`, or `"SKY130_SRAM"` when the `SKY130_SRAM` define is set | `"RTL"` = inferred memory; Quartus 18 builds it as a dual-clock RAM whose same-address read during write is undefined (warning 276027), because the read register has the `i_rena` clock enable, even when the parent ties `i_rena` high. `"ALTERA"` = single-clock `altsyncram` `DUAL_PORT` (needs `DW = DR = D`, `D` a multiple of 8; byte strobes map to `byteena_a`). `"XILINX"` = `RAMB16_S9_S9` with port A writing and port B reading (needs `DW = DR = 9`, `A <= 11`; only `i_wstrb[0]` is used). Both vendor paths need `REGISTERED = 1`, `RESET_RDAT = 0`, empty `MEM_INIT_FILE`, `READ_STRB = 0`, `INJECT_PORT = 0`, and return the old word on a same-address read during write. `"SKY130_SRAM"` = four `sky130_sram_1kbyte_1rw1r_32x256_8` OpenRAM macros; requires `DW = DR = 32`, `N = 1024`, `A = 10`, `REGISTERED = 1`, `RESET_RDAT = 0`, empty `MEM_INIT_FILE`, `READ_STRB = 0`, `INJECT_PORT = 0`. Any other value or configuration is an elaboration `$error` |

Derived constants:

| Constant | Formula     | Description                                    |
|----------|-------------|------------------------------------------------|
| `WB`     | `ceil(DW / B)`| Write byte-enable width (`i_wstrb` width)     |
| `RB`     | `ceil(DR / B)`| Read byte-enable width (`i_rstrb` width)      |
| `DM`     | `min(DW, DR)`| Storage word width (the narrower port)         |
| `NM`     | `N * DW / DM`| Storage words in the array                     |

---

## 4. Port Map

All ports follow the IADTM coding-standard direction prefix convention
(`i_` = input, `o_` = output). See
[`iadtm_ip/doc/CODING_STANDARDS.md`](../../../doc/CODING_STANDARDS.md).

### 4.1 Clocks and Resets

| Port     | Dir | Width | Description |
|----------|-----|-------|-------------|
| `i_clk`  | in  | 1     | Clock — both write and read ports |
| `i_rst_n` | in  | 1     | Active-low synchronous reset. Only effective when `RESET_RDAT = 1` && `SYNC_READ = 1`; tie high if unused. Memory contents are *not* cleared regardless. |

### 4.2 Write Interface

| Port      | Dir | Width             | Description    |
|-----------|-----|-------------------|----------------|
| `i_wadr`  | in  | `[A-1:0]`         | Write address  |
| `i_wena`  | in  | 1                 | Write enable (master gate over the whole-word write) |
| `i_wstrb` | in  | `[WB-1:0]`        | Per-byte write strobes. Bit `b` set ⇒ `mem[i_wadr][b*B +: B]` updates from `i_wdat[b*B +: B]`. Tie all-ones for a whole-word write. |
| `i_wdat`  | in  | `[DW-1:0]`        | Write data bus |

### 4.3 Read Interface

| Port     | Dir | Width             | Description                                                        |
|----------|-----|-------------------|--------------------------------------------------------------------|
| `i_radr` | in  | `[AR-1:0]`        | Read address                                                       |
| `i_rena` | in  | 1                 | Read enable (gates output register update when `REGISTERED=1`)     |
| `i_rstrb`| in  | `[RB-1:0]`        | Per-byte read enables (`READ_STRB = 1`): a byte whose bit is low reads as zero. Ignored (tie high) when `READ_STRB = 0` |
| `i_einj_mask` | in | `[DR-1:0]`     | Error-injection mask (`INJECT_PORT = 1`): XORed into the data read from the array. Ignored (tie low) when `INJECT_PORT = 0` |
| `o_rdat` | out | `[DR-1:0]`        | Read data (`REGISTERED=1`: registered 1-cycle; `REGISTERED=0`: comb) |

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

    Note over W,R: RESET_RDAT=1, i_rst_n=0
    R->>MEM: i_rst_n=0
    Note over MEM: posedge i_clk: o_rdat ← 0
```

### 6.1 Write Protocol

| `i_clk` edge | `i_wena` | `i_wstrb` | `i_wadr` | `i_wdat` | Action                                                   |
|--------------|----------|-----------|----------|----------|----------------------------------------------------------|
| posedge      | 1        | all-ones  | addr     | data     | `mem[addr] ← data` (whole-word write)                    |
| posedge      | 1        | partial   | addr     | data     | For each `b` where `i_wstrb[b]=1`: `mem[addr][b*B +: B] ← data[b*B +: B]` |
| posedge      | 1        | all-zeros | addr     | —        | No bytes update (functionally a no-op write — prefer `i_wena = 0`) |
| posedge      | 0        | x         | —        | —        | No write                                                 |

**Write latency:** 1 clock cycle. Write data is visible on `o_rdat` one
`i_clk` cycle after the write edge commits it. If `i_wena=1` and
`i_rena=1` target the **same address** on the same clock edge, the read
captures the *old* value (read-before-write behaviour).

### 6.2 Read Protocol

| `i_clk` edge | `i_rst_n` | `i_rena` | `i_radr` | `o_rdat` (after edge) | Action                            |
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
vendor BRAM primitive behaviour. `i_rst_n` is ignored; tie it high.

When `RESET_RDAT = 1`, `i_rst_n = 0` synchronously clears `o_rdat` to zero
on the next `i_clk` rising edge. Memory contents are still not reset.
Setting `RESET_RDAT = 1` adds a 2-to-1 mux ahead of the read-port flop —
on most FPGAs this is the BRAM primitive's `SSR`/`SRVAL` input, so BRAM
inference is preserved; on ASIC flows the mux costs a few cells.

### 6.4 Memory Pre-Load (`MEM_INIT_FILE`)

When `MEM_INIT_FILE` is non-empty, the module runs `$readmemh` at
elaboration, populating the array from the hex file. The path is
resolved relative to the simulator's current working directory; pass an
absolute path or a directory-prefixed relative path (e.g.
`"hvl/init.hex"`) for portability across `verilator`, `xsim`, and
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

### 6.5 Asymmetric Port Widths (`DW` / `DR`)

The write port is `DW` bits wide and the read port `DR` bits wide (both default to `D`, so an
existing instantiation is unchanged). `DW` and `DR` must be integer multiples of one another.
The array is stored in words of the narrower width `DM = min(DW, DR)`; the wider port covers
`DW / DM` (or `DR / DM`) consecutive storage words, the **lowest storage word in the least
significant bits** (the Xilinx BRAM layout). Equivalently the memory is one bit string with the
write word `wadr` at bit `wadr * DW` and the read word `radr` at bit `radr * DR`.

`N` counts write words, so the read side has `N * DW / DR` words and `i_radr` is `AR` bits wide
(`AR = $clog2(N * DW / DR)` unless overridden):

| `DW` | `DR` | Write words | Read words | `AR` (for `N = 1024`) | Example |
|------|------|-------------|------------|-----------------------|---------|
| 32   | 8    | 1024        | 4096       | 12                    | writing `0x44332211` to word 3 reads back `0x11`, `0x22`, `0x33`, `0x44` at read addresses 12 to 15 |
| 8    | 32   | 1024        | 256        | 8                     | bytes written to words 8, 9, 10, 11 read back as one word at read address 2: `{b11, b10, b9, b8}` |
| 16   | 64   | 1024        | 256        | 8                     | four 16-bit words per 64-bit read |

Byte strobes: when the storage word `DM` is a multiple of 8, `i_wstrb` has one bit per byte of the
write word and a write updates only the strobed bytes; for other widths (for example 9 and 36
bit words) the strobe is whole-word and only `i_wstrb[0]` is used. A write and a read of
overlapping words in the same clock returns the old data (read-before-write), as for equal widths.
The `IMPLEMENTATION = "SKY130_SRAM"` hard-macro mapping applies to the default 32-bit geometry only.

### 6.6 Read Byte Enables (`READ_STRB`)

With `READ_STRB = 1` the `i_rstrb` bits select which bytes of the read word are returned: byte
`b` of `o_rdat` (bits `b*B +: B`) is the array data when `i_rstrb[b] = 1` and **zero** when it is
0, for both registered and combinational read. With `READ_STRB = 0` the port is ignored (tie it
high) and the full word is returned. The array is never modified by a read. A partial last byte
(`DR` not a multiple of 8) follows its own enable bit.

### 6.7 Error Injection (`INJECT_PORT`)

With `INJECT_PORT = 1` the mask `i_einj_mask` is XORed into the data read from the array, ahead
of the byte enables and the output register: `o_rdat <= (mem ^ i_einj_mask)`, then masked by
`i_rstrb`. A bit set in the mask flips that bit of this read only; the stored data is unchanged,
so the next read with the mask at zero is clean. Because the byte enables apply last, a disabled
byte reads zero even when the mask hits it. Use it for self-test of ECC and error-handling logic
(the unit has no ECC of its own; see [`ecc_memory`](../ecc_memory/README.md), whose
`INJECT_PORT` flips codeword bits the same way). With `INJECT_PORT = 0` the port is ignored (tie
it low) and the XOR is optimised away.

---

## 7. Verification

### 7.1 Files

| File | Status | Description |
|------|--------|-------------|
| `hvl/simple_dual_port_memory_tb.sv` | **Complete** | Directed self-checking testbench; four DUT instances exercising all parameter combinations, plus `sdp_env` (eight configurations of the optional features against a flat-bit reference model) |
| `hvl/simple_dual_port_memory_init.hex` | **Complete** | 4-line preload file used by T9 (`MEM_INIT_FILE` verification) |

### 7.2 Test Cases

| Test  | DUT                                               | Description |
|-------|---------------------------------------------------|-------------|
| T1    | `REGISTERED=1`                                     | Write 8 entries; read each back; verify value |
| T2    | `REGISTERED=1`                                     | Overwrite 3 entries; verify new values |
| T3    | `REGISTERED=1`                                     | Assert `i_rena=0`; verify `o_rdat` holds previous value |
| T4    | `REGISTERED=1`                                     | Single write at `0x100`, single read back |
| T5    | `REGISTERED=0`                                     | Write then read combinationally — `o_rdat` valid without a clock edge |
| T6    | `REGISTERED=0`                                     | Switch `i_radr` between two written addresses; verify output changes immediately |
| T7    | `REGISTERED=1`                                     | Pre-load `0xAABB_CCDD` at `0x300`; merge `0x0011_2233` with `i_wstrb=4'b0101`; verify final value `0xAA11_CC33` (bytes 1 and 3 untouched) |
| T8    | `REGISTERED=1, RESET_RDAT=1`                       | Load `0xCAFE_F00D`; pulse `i_rst_n=0` for one cycle; verify `o_rdat` → `0x0` |
| T9    | `REGISTERED=1, MEM_INIT_FILE="hvl/...init.hex"`     | Read addresses 0..3; verify each returns the value from the hex file (`0x11111111`, `0x22222222`, `0x33333333`, `0x44444444`) |

Test summary on the last run: **48305 PASS, 0 FAIL** (T1–T9 plus `sdp_env`).

`sdp_env` runs random read/write traffic (write enable 50%, read enable 70%, random byte
strobes, read enables and injection masks, random `i_rst_n` pulses where `RESET_RDAT = 1`)
against a reference model that stores the array as one flat bit string, and compares `o_rdat`
every clock (registered: read-before-write on a same-address read and write; combinational:
after every write). Each environment also runs directed layout checks (lowest storage word in
the LSBs, masked and injected reads leave the array unchanged).

| Env | `DW` / `DR` | `REGISTERED` | `RESET_RDAT` | `READ_STRB` | `INJECT_PORT` |
|-----|-------------|--------------|--------------|-------------|---------------|
| e0  | 32 / 32     | 1            | 0            | 1           | 1             |
| e1  | 32 / 32     | 0            | 0            | 1           | 1             |
| e2  | 32 / 8      | 1            | 0            | 1           | 1             |
| e3  | 8 / 32      | 1            | 0            | 1           | 1             |
| e4  | 32 / 16     | 0            | 0            | 0           | 1             |
| e5  | 16 / 64     | 1            | 1            | 1           | 0             |
| e6  | 9 / 36 (non-byte) | 1      | 0            | 1           | 1             |
| e7  | 64 / 8      | 0            | 0            | 1           | 0             |

Fifteen single-line RTL mutants (injection removed, read strobes ignored, inverted or removed,
wide read or write assembled MSB first, asymmetric strobes ignored, read or write address not
scaled, non-byte strobe ignored, reset ignored, read enable ignored, symmetric byte write
reversed, read address one bit short, injection dropped on the combinational read) are all caught.

### 7.3 How to Run

```bash
cd iadtm_ip/units/memory/simple_dual_port_memory
make verilator_all     # Verilator
make xilinx_all        # xvlog + xelab + xsim
make questa_all        # vlib + vlog + vsim
```

---

## 9. Synthesis Results (Yosys)

This unit's storage is the inferred memory; the only non-storage cells
are the per-byte write-enable AND gates that gate `i_wena` with each
`i_wstrb[b]`. With `i_wstrb` tied all-ones, those gates collapse away.

### 9.1 Flow

This section records the legacy mapped sky130hd synthesis baseline for this
unit. This unit sets
`ORFS_PRESERVE_MEMORIES := 1` and uses a `synth -run :fine` pipeline in
[`syn/synth.ys`](syn/synth.ys) so both flows preserve the SDPRAM as a
`$mem_v2` cell — without that, `synth`'s `memory_map` pass would expand
the array into `N × D = 1024 × 32 = 32,768` discrete flip-flops.

`hdl/simple_dual_port_memory.sv` is converted to plain Verilog with
[`sv2v`](https://github.com/zachjs/sv2v), then driven through Yosys with
the script in [`syn/synth.ys`](syn/synth.ys). Reproduce locally:

```bash
source /NAS/tools/openroad/env.sh && make librelane_synth
                      # ORFS: yosys + abc -liberty (sky130hd),
                      # log → simple_dual_port_memory_orfs_synth.log
```

Whole-tree ORFS sweep: `make -C iadtm_ip orfs-survey` → `orfs_survey.csv`.

Tool versions used for the numbers below: ORFS-bundled yosys 0.64 + sky130hd
`tt_025C_1v80` corner.
Default parameters: `D=32`, `N=1024`, `SYNC_READ=1`, `RESET_RDAT=0`,
`MEM_INIT_FILE=""`.

### 9.2 Legacy Mapped Synthesis (sky130hd)

Same RTL driven through ORFS-bundled Yosys with sky130hd liberty mapping.
Numbers come from the final `=== simple_dual_port_memory ===` stat block of the
generated `simple_dual_port_memory_orfs_synth.log`; RAM-block parameters come
from the generated `simple_dual_port_memory_orfs.json`.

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

The 4× `sky130_fd_sc_hd__and2_0` cells are the per-byte `i_wena & i_wstrb[b]`
gates mapped to standard-cell AND logic.
Sky130hd has no native SRAM macro, so the ORFS flow reports the array's
liberty area as "unknown" — in a real ASIC flow this `$mem_v2` would be
replaced by an OpenRAM-generated macro of the requested geometry.

---

## 10. Known Issues / TODO

No known functional issues. Optional enhancements parked for later:

- **Vendor mapping of asymmetric widths.** The inferred array maps onto the BRAM
      primitives' asymmetric modes in common FPGA tools; the `SKY130_SRAM` hard-macro
      mapping covers only the default symmetric 32-bit geometry, and
      `READ_STRB` / `INJECT_PORT` builds use the inferred array.

---

## 11. Revision History

| Date       | Author         | Summary | Resolved Issues |
|------------|----------------|---------|-----------------|
| 2025-07-24 | Kyle Gilsdorf  | Initial design. | — |
| 2026-02-25 | GitHub Copilot | Fix-up pass on the HDL: 8 bugs cleared. | • Wrong `$clog2` argument<br>• Port-name mismatch with TB<br>• `negedge` read clock<br>• Unused `rena` signal<br>• Blocking assign in clocked block<br>• Dead reset port<br>• `synthesis translate_off` pragma typo<br>• Misleading WRITE_FIRST description |
| 2026-05-08 | GitHub Copilot | README aligned to actual HDL: single-clock design (`i_clk`), correct port names, added `SYNC_READ` parameter; removed incorrect dual-clock/CDC description. | • Stale port names in README<br>• Missing `SYNC_READ` description<br>• Stale dual-clock prose |
| 2026-05-08 | GitHub Copilot | Testbench extended with `u_dut_comb` (`SYNC_READ=0`) instance and tests T5/T6 (combinational read, immediate address switch). | • Coverage gap on `SYNC_READ=0` |
| 2026-05-18 | Kyle Gilsdorf  | README restructured to README_STANDARD §1–§11 form; added §9.1/§9.2/§9.2 ORFS-preserve-memories synthesis flow and memory-block accounting. | • Non-conforming doc layout<br>• Missing ORFS / Yosys synthesis results |
| 2026-05-18 | Kyle Gilsdorf  | Closed all three §10 enhancements: added per-byte write strobes (`i_wstrb`), optional synchronous reset of `o_rdat` (`RESET_RDAT` + `i_rst_n`), and `$readmemh` preload (`MEM_INIT_FILE`). Extended testbench from 6 → 24 directed PASS cases (T7 byte-enable, T8 RESET_RDAT, T9 MEM_INIT_FILE). axim_bram lane instantiations updated to pass the new ports; foundry-realistic FF / area unchanged because byte-strobe is tied all-ones inside the per-lane wrapper. | • [closed] Byte-enable write port — `i_wstrb`<br>• [closed] Optional reset on `o_rdat` — `RESET_RDAT` + `i_rst_n`<br>• [closed] Initial-contents support — `MEM_INIT_FILE` |
| 2026-10-09 | Kyle D. Gilsdorf | Added asymmetric port widths (`DW` / `DR`, `AR`: lowest storage word in the LSBs, byte strobes per byte or whole-word for non-byte widths), read byte enables (`READ_STRB` + `i_rstrb`: a disabled byte reads zero) and a production error-injection mask on the read data (`INJECT_PORT` + `i_einj_mask`: XOR on the read only, before the byte enables and the output register). Defaults leave an existing instantiation unchanged; every instantiation in the repository now ties the two new inputs. `SYNC_READ` in this README and the IP-XACT is now `REGISTERED` (the HDL name). `fifo_synchronous` now connects the write strobe, the reset and the address width it had left open (writes were silently dropped). New `sdp_env` bench (eight configurations, flat-bit reference model) and 15 mutants. | • FEAT-029: read byte enables, asymmetric port widths and a production error-injection port |
| 2026-10-31 | Kyle D. Gilsdorf | The `"ALTERA"` path builds in Quartus Prime 18.0, which had never compiled it: the `"SKY130_SRAM"` bank loop declared its genvar in the `for` header, which Quartus 18 rejects (error 10170) whatever the `IMPLEMENTATION`, and the `altsyncram` left `rdcontrol_reg_b` at its `"CLOCK1"` default, so `rden_b` needed a `clock1` the single-clock RAM does not have (error 272006). `rdcontrol_reg_b` is now `"CLOCK0"`. Found with `axim_bram` (HW-010), whose Quartus lanes use this path: 16 M9K with `OLD_DATA` on the Cyclone IV GX. The README notes that Quartus builds the `"RTL"` path as a dual-clock RAM with undefined same-address read during write. | • Quartus 18 could not parse the module<br>• `"ALTERA"` path did not elaborate in Quartus |
| 2026-10-31 | Kyle D. Gilsdorf | The module elaborates again. `b41fdce3` added the `B` (bits per byte) parameter but kept the derived `localparam int B = (DW + 7) / B` for the write-strobe width, a duplicate declaration that Verilator 5.052 rejects, so no Verilator build that includes this memory compiled (`axim_bram`, `axim_fifo`, `apb_memory`, `fifo_synchronous`, `tg16` and the other users). The strobe widths are now `WB = ceil(DW / B)` and `RB = ceil(DR / B)`, the byte lanes and the asymmetric-width strobes use `B` instead of 8, the `altsyncram` gets `byte_size = B`, and the `"SKY130_SRAM"` path requires `B = 8`. With `B = 8` every port keeps its width. The `sdp_env` bench passes 48,305 checks and `axim_bram` 30 of 30 under Verilator 5.052. | • Duplicate declaration of `B`: the module did not elaborate |
