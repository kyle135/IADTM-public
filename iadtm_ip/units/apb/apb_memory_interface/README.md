# apb_memory_interface

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../ISSUES.md).

## Overview

APB slave memory interface with proper APB FSM (IDLE → SETUP → ACCESS) per the
ARM AMBA APB specification. Provides byte-strobe write masking via a
read-modify-write merge and connects to a `SimpleMemory` back-end with
combinational reads and synchronous writes.

| Item | Value |
|------|-------|
| **License** | Creative Commons Attribution 4.0 International |
| **Author** | Kyle D. Gilsdorf |
| **Language** | SystemVerilog |
| **Bus Protocol** | AMBA APB (Advanced Peripheral Bus) |

---

## Parameters

| Parameter | Default | Description |
|-----------|---------|-------------|
| `D` | 32 | Data path width in bits |
| `N` | 1024 | Memory depth (number of locations) |
| `A` | `$clog2(N)` | Address width in bits |
| `B` | `D / 8` | Number of byte lanes |
| `O` | 4 | Slave Select bus width in bits |
| `I` | 0 | Slave index (bit position in `pselx`) |
| `MEMINIT_FILE` | `""` | Optional hex file for `SimpleMemory` init |

---

## Port Map

### Global Signals

| Port | Dir | Width | Description |
|------|-----|-------|-------------|
| `pclk` | I | 1 | Clock |
| `presetn` | I | 1 | Active-low asynchronous reset |

### APB Interface

| Port | Dir | Width | Description |
|------|-----|-------|-------------|
| `paddr` | I | A | Address |
| `pprot` | I | 3 | Protection type (unused) |
| `pselx` | I | O | Slave select (one-hot) |
| `penable` | I | 1 | Enable |
| `pwrite` | I | 1 | Direction (1 = write, 0 = read) |
| `pwdata` | I | D | Write data |
| `pstrb` | I | B | Byte-lane write strobes |
| `pready` | O | 1 | Ready |
| `prdata` | O | D | Read data |
| `pslverr` | O | 1 | Slave error |

### Memory Interface

| Port | Dir | Width | Description |
|------|-----|-------|-------------|
| `mem_wena` | O | 1 | Memory write enable |
| `mem_addr` | O | A | Memory address |
| `mem_wdat` | O | D | Memory write data (byte-strobe merged) |
| `mem_rena` | O | 1 | Memory read enable |
| `mem_rdat` | I | D | Memory read data |

---

## Block Diagram

```mermaid
block-beta
    columns 5

    block:APB_MASTER["APB Master"]:2
        paddr["paddr[A-1:0]"]
        pselx["pselx[O-1:0]"]
        penable["penable"]
        pwrite["pwrite"]
        pwdata["pwdata[D-1:0]"]
        pstrb["pstrb[B-1:0]"]
    end

    block:DUT["apb_memory_interface"]:1
        FSM["APB FSM<br/>IDLE→SETUP→ACCESS"]
        SEL["Slave Select<br/>pselx[I]"]
        MUX["Byte-Strobe Mux<br/>(read-modify-write)"]
    end

    block:MEM["SimpleMemory"]:2
        MEM_ARR["mem[0:N-1]<br/>(D bits wide)"]
    end

    paddr --> SEL
    pselx --> SEL
    SEL --> FSM
    FSM --> MUX
    MUX --> MEM_ARR

    block:RESP["APB Response"]:5
        pready_out["pready"]
        prdata_out["prdata[D-1:0]"]
        pslverr_out["pslverr"]
    end
```

---

## APB Protocol State Machine

```mermaid
stateDiagram-v2
    [*] --> IDLE : Reset

    IDLE --> SETUP : pselx[I] & ~penable<br/>(setup_phase)
    IDLE --> IDLE : No selection

    SETUP --> ACCESS : Unconditional<br/>(pre-read issued: mem_rena=1)

    ACCESS --> IDLE : pselx[I] & penable & pready<br/>(transfer complete)
    ACCESS --> IDLE : ~access_phase<br/>(pselx dropped)

    note right of IDLE
        pready = 0
        mem_wena = 0
        mem_rena = 0
    end note

    note right of SETUP
        pready = 0
        mem_rena = 1 (pre-read for RMW)
        state_next = ACCESS
    end note

    note right of ACCESS
        pready = 1
        Write: mem_wena = 1
        Read: mem_rena = 1
    end note
```

---

## APB Transfer Timing

### Write Transfer

```mermaid
sequenceDiagram
    participant M as APB Master
    participant S as apb_memory_interface
    participant Mem as SimpleMemory

    Note over M,Mem: SETUP Phase (T1)
    M->>S: PADDR, PSELx=1, PENABLE=0, PWRITE=1, PWDATA, PSTRB
    S->>S: FSM: IDLE → SETUP
    S->>Mem: mem_rena=1 (pre-read for byte-strobe merge)
    Mem-->>S: mem_rdat (current memory contents)

    Note over M,Mem: ACCESS Phase (T2)
    M->>S: PENABLE=1
    S->>S: FSM: SETUP → ACCESS
    S-->>M: PREADY=1
    S->>S: Byte-strobe mux: merge PWDATA ∧ PSTRB with mem_rdat
    S->>Mem: mem_wena=1, mem_wdat (merged data)

    Note over M,Mem: Commit Phase (T3)
    Mem->>Mem: mem[addr] ← mem_wdat (posedge write)
    S->>S: FSM: ACCESS → IDLE
    M->>S: PSELx=0, PENABLE=0 (IDLE)
```

### Read Transfer

```mermaid
sequenceDiagram
    participant M as APB Master
    participant S as apb_memory_interface
    participant Mem as SimpleMemory

    Note over M,Mem: SETUP Phase (T1)
    M->>S: PADDR, PSELx=1, PENABLE=0, PWRITE=0
    S->>S: FSM: IDLE → SETUP
    S->>Mem: mem_rena=1

    Note over M,Mem: ACCESS Phase (T2)
    M->>S: PENABLE=1
    S->>S: FSM: SETUP → ACCESS
    Mem-->>S: mem_rdat = mem[addr] (combinational)
    S-->>M: PREADY=1, PRDATA = mem_rdat
    S->>S: FSM: ACCESS → IDLE
```

---

## Byte-Strobe Write Logic

```mermaid
flowchart LR
    subgraph "Per Byte Lane i (0 to B-1)"
        STRB{"pstrb[i]?"}
        NEW["pwdata[i*8 +: 8]"]
        OLD["mem_rdat[i*8 +: 8]"]
        OUT["mem_wdat[i*8 +: 8]"]

        STRB -->|"1 (write)"| NEW --> OUT
        STRB -->|"0 (keep)"| OLD --> OUT
    end
```

---

## UVM Verification Architecture

```mermaid
flowchart TB
    subgraph TB["apb_memory_interface_tb"]
        CLK["Clock & Reset"]
        DUT["apb_memory_interface<br/>(DUT)"]
        MEM["SimpleMemory"]
        INTF["apb_memory_interface_interface"]
    end

    subgraph UVM["UVM Environment"]
        subgraph AGT["Agent"]
            SQR["Sequencer"]
            DRV["Driver"]
            MON["Monitor"]
        end

        PRE["Predictor<br/>(SV Memory Model)"]
        SBD["ScoreBoard"]

        subgraph SEQ["Sequences"]
            S1["WriteRead"]
            S2["ByteStrobe"]
            S3["Random"]
        end
    end

    SEQ --> SQR
    SQR --> DRV
    DRV -->|"APB Protocol"| INTF
    INTF <-->|"APB Signals"| DUT
    DUT <-->|"mem_*"| MEM

    MON -->|"drv_ap<br/>(inputs)"| PRE
    PRE -->|"expected_port"| SBD
    MON -->|"mon_ap<br/>(actual outputs)"| SBD
    INTF -.->|"observe"| MON

    style DUT fill:#4a9,stroke:#333,color:#fff
    style PRE fill:#49a,stroke:#333,color:#fff
    style SBD fill:#a94,stroke:#333,color:#fff
```

---

## UVM Component Hierarchy

```
apb_memory_interface_tb.sv                    — Testbench top (DUT + SimpleMemory + Interface)
apb_memory_interface_hvl_pkg.sv               — HVL Package (includes all UVM components)
├── SequenceItems/src/
│   └── apb_memory_interface_sequence_item.svh — APB transaction item
├── Config/src/
│   └── apb_memory_interface_config.svh       — Configuration object
├── Sequence/src/
│   ├── apb_memory_interface_sequence.svh     — Master sequence
│   ├── apb_memory_interface_sequence_write_read.svh
│   ├── apb_memory_interface_sequence_byte_strobe.svh
│   └── apb_memory_interface_sequence_random.svh
├── Sequencer/src/
│   └── apb_memory_interface_sequencer.svh    — Sequencer typedef
├── Monitor/src/
│   └── apb_memory_interface_monitor.svh      — Transaction monitor
├── Driver/src/
│   └── apb_memory_interface_driver.svh       — APB master driver
├── Predictor/src/
│   └── apb_memory_interface_predictor.svh    — SV golden model
├── Agent/src/
│   └── apb_memory_interface_agent.svh        — UVM Agent
├── ScoreBoard/src/
│   └── apb_memory_interface_score_board.svh   — Result comparator
├── Environment/src/
│   └── apb_memory_interface_environment.svh  — UVM Environment
├── Test/src/
│   └── apb_memory_interface_test.svh         — UVM Test
└── Interface/src/
    └── apb_memory_interface_interface.sv     — Virtual interface
```

---

## Test Sequences

| Sequence | Description |
|----------|-------------|
| **WriteRead** | Full-word writes to sequential and boundary addresses, read-back verification, overwrite, all-ones/all-zeros patterns |
| **ByteStrobe** | Individual byte-lane writes (`pstrb` = 0001/0010/0100/1000), half-word writes, no-strobe writes, alternating strobe patterns |
| **Random** | Burst writes then reads, interleaved write-read to same address, random byte-strobe patterns, fully randomized transactions |

`make verilator_all` runs the interface regression; Verilator 5.052 reports zero UVM
errors and fatals.

---

## Design Notes

1. **Zero-wait-state**: `pready` is asserted in the first ACCESS cycle. To add wait
   states, deassert `pready` in ACCESS and count cycles before asserting it.

2. **Slave select**: Uses one-hot bit-indexing (`pselx[I]`), not equality comparison.
   Parameter `I` selects which bit position in the `pselx` bus addresses this slave.

3. **Read-modify-write**: The byte-strobe mux merges `pwdata` (new bytes) with
   `mem_rdat` (existing bytes) combinationally. Since `SimpleMemory` has async reads,
   `mem_rdat` is always valid when `mem_addr` is driven.

4. **`mem_rena` is decorative**: `SimpleMemory` ignores `rena` — the output always
   reflects `mem[addr]`. The DUT asserts `mem_rena` for protocol correctness and
   future compatibility with registered-output memories.

---

## Bug Fixes

| # | File | Bug | Fix |
|---|------|-----|-----|
| 1 | `apb_memory_interface.sv` | Slave select used `(pselx == I)` — equality comparison against slave ID. With `O=1, I=0`, `(1'b1 == 1'b0)` always false; slave was never selected. | Changed to one-hot bit-indexing: `pselx[I]`. Changed parameter `I` from `bit [O-1:0]` to `integer` with default `0`. |
| 2 | `apb_memory_interface.sv` | Dead back-to-back code in ACCESS: `if (setup_phase)` was unreachable because `setup_phase = selected & ~penable`, and `penable = 1` during ACCESS. | Removed dead `setup_phase` check; ACCESS always returns to IDLE. |
| 3 | `../hvl/interface/src/apb_interface.sv` | Shared APB test-master tasks changed `PENABLE` on clock edges and could race a zero-wait slave's write sampling. | Drive setup/access away from active sampling edges and sample completion on rising edges; `apb_memory` now passes its directed write/read tests. |

---

## Known Issues

| # | File | Issue | Status |
|---|------|-------|--------|
| 1 | `apb_interface.sv` | `PSTRB` is hardcoded to `[3:0]` instead of parameterized to `[B-1:0]`. Breaks for non-32-bit data widths. | **External** — shared APB infrastructure. |
