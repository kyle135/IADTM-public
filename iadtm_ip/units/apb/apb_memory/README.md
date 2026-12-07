# apb_memory

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../ISSUES.md).

A parameterizable AMBA APB slave memory module with legacy UVM collateral and a direct Verilator smoke test.

## Overview

`apb_memory` wraps a `SimpleMemory` instance behind an AMBA APB slave interface, providing:

- **Zero-wait-state** APB slave operation (`PREADY` always asserted)
- **Configurable** data width, memory depth, address width, and byte lanes
- **Byte-strobe partial writes** via read-modify-write merging
- **Parameterized slave ID** matching on the select bus

## Block Diagram

```mermaid
block-beta
    columns 3

    pclk["pclk"] --> apb_memory
    presetn["presetn"] --> apb_memory

    block:apb_memory:3
        columns 2
        A["APB Slave\nDecode Logic"]
        B["Byte-Strobe\nMux"]
        C["SimpleMemory\n(N x D-bit)"]
    end

    paddr["paddr[A-1:0]"]   --> apb_memory
    pselx["pselx[O-1:0]"]   --> apb_memory
    penable["penable"]       --> apb_memory
    pwrite["pwrite"]         --> apb_memory
    pwdata["pwdata[D-1:0]"]  --> apb_memory
    pstrb["pstrb[B-1:0]"]   --> apb_memory
    apb_memory --> pready["pready"]
    apb_memory --> prdata["prdata[D-1:0]"]
    apb_memory --> pslverr["pslverr"]
```

## Parameters

| Parameter      | Default      | Description                                      |
|:---------------|:-------------|:-------------------------------------------------|
| `D`            | 32           | Data bus width in bits                           |
| `N`            | 1024         | Memory depth in words                            |
| `A`            | `$clog2(N)`  | Address bus width in bits                        |
| `B`            | `D / 8`     | Number of byte lanes                              |
| `O`            | 4            | Width of slave select bus in bits                |
| `I`            | 1            | Bit of `pselx` that selects this slave           |
| `MEMINIT_FILE` | `""`         | Optional hex file for memory initialization      |

## Port Interface

| Port       | Direction | Width    | Description                              |
|:-----------|:---------:|:---------|:-----------------------------------------|
| `pclk`     | Input     | 1        | Clock                                    |
| `presetn`  | Input     | 1        | Reset (active LOW)                       |
| `paddr`    | Input     | `A`      | Word address                             |
| `pprot`    | Input     | 3        | Protection type (unused)                 |
| `pselx`    | Input     | `O`      | Slave selects; bit `I` selects this slave |
| `penable`  | Input     | 1        | Enable (high during access phase)        |
| `pwrite`   | Input     | 1        | Direction (1=write, 0=read)              |
| `pwdata`   | Input     | `D`      | Write data                               |
| `pstrb`    | Input     | `B`      | Byte-lane write strobes                  |
| `pready`   | Output    | 1        | Ready (always 1, zero wait states)       |
| `prdata`   | Output    | `D`      | Read data (combinational from memory)    |
| `pslverr`  | Output    | 1        | Slave error (always 0)                   |

## APB Protocol Timing

```mermaid
sequenceDiagram
    participant M as APB Master
    participant S as apb_memory

    note over M,S: Write Transaction (zero wait states)
    M->>S: Setup: PSEL=I, PADDR, PWRITE=1, PWDATA, PSTRB, PENABLE=0
    M->>S: Access: PENABLE=1
    S-->>M: PREADY=1 (immediate)
    note over S: mem[PADDR] <= merge(PWDATA, mem[PADDR], PSTRB)

    note over M,S: Read Transaction (zero wait states)
    M->>S: Setup: PSEL=I, PADDR, PWRITE=0, PENABLE=0
    M->>S: Access: PENABLE=1
    S-->>M: PREADY=1, PRDATA=mem[PADDR]
```

## Byte-Strobe Write Logic

Partial writes are supported via a read-modify-write approach. `SimpleMemory` provides combinational reads, so the current word value is always available for merging:

```mermaid
flowchart LR
    A[pwdata] --> MUX
    B[mem addr - prdata] --> MUX
    C[pstrb] --> MUX
    MUX --> D[mem_wdat]
    D --> E[SimpleMemory Write Port]

    style MUX fill:#f9f,stroke:#333
```

For each byte lane `i`:
- If `pstrb[i] == 1`: use `pwdata[i*8 +: 8]` (new data)
- If `pstrb[i] == 0`: use `prdata[i*8 +: 8]` (existing data)

## Slave Selection

The slave is selected by bit `I` of `pselx` (one select line per slave, as the repository's APB interface and `apb_decoder` drive it); a write or read access only takes effect while `pselx[I]` is high. Until 2026-12-07 the RTL did not look at `pselx` at all, so a write access to any other slave on a shared bus also wrote this memory (`BUG-077`), and this section described a value comparison the RTL never made.

---

## UVM Verification Environment

### Architecture

```mermaid
graph TB
    subgraph UVM_Test["APBSlaveMemory_Test"]
        Config["APBSlaveMemory_Config"]
        subgraph Environment["APBSlaveMemory_Environment"]
            subgraph Agent["APBSlaveMemory_Agent (ACTIVE)"]
                Sequencer["APBSlaveMemory_Sequencer"]
                Driver["APBSlaveMemory_Driver"]
                Monitor["APBSlaveMemory_Monitor"]
            end
            Predictor["APBSlaveMemory_Predictor\n(Reference Memory Model)"]
            ScoreBoard["APBSlaveMemory_ScoreBoard"]
        end
    end

    Sequence["APBSlaveMemory_Sequence"] --> Sequencer
    Sequencer --> Driver
    Driver -->|apb_interface| DUT["apb_memory DUT"]
    DUT -->|apb_interface| Monitor

    Monitor -->|drv_ap\nstimulus| Predictor
    Predictor -->|expected_port\npredicted| ScoreBoard
    Monitor -->|mon_ap\nactual| ScoreBoard

    style DUT fill:#ffd,stroke:#333,stroke-width:2px
    style Predictor fill:#dfd,stroke:#333
    style ScoreBoard fill:#ddf,stroke:#333
```

### Data Flow

```mermaid
flowchart LR
    subgraph Stimulus
        SEQ[Sequence] -->|SequenceItem| SQR[Sequencer]
        SQR --> DRV[Driver]
    end

    DRV -->|APB write/read| IF[apb_interface]
    IF --> DUT[apb_memory]
    DUT --> IF

    subgraph Checking
        MON[Monitor] -->|drv_ap| PRE[Predictor]
        PRE -->|expected| SBD[ScoreBoard]
        MON -->|mon_ap| SBD
    end

    IF --> MON

    style DUT fill:#ffd,stroke:#333,stroke-width:2px
```

### Component Summary

| Component             | Description                                                        |
|:----------------------|:-------------------------------------------------------------------|
| `SequenceItem`        | APB transaction: addr, wdata, strb, write, rdata, error           |
| `Config`              | DUT parameters (D, N, A, B, O)                                    |
| `Sequence`            | 3-phase test: sequential W/R, byte-strobe, random                 |
| `Sequencer`           | Standard `uvm_sequencer` typedef                                  |
| `Driver`              | Drives apb_interface `write()`/`read()` tasks from sequence items  |
| `Monitor`             | Observes APB access phase completions, writes to `drv_ap`/`mon_ap`|
| `Predictor`           | Reference memory model with byte-strobe support                   |
| `ScoreBoard`          | Compares predicted vs actual read data, reports pass/fail stats    |
| `Agent`               | Contains Sequencer + Driver + Monitor, supports ACTIVE/PASSIVE    |
| `Environment`         | Wires Agent -> Predictor -> ScoreBoard                           |
| `Test`                | Creates config/env, launches sequence                             |

### Test Sequence Phases

```mermaid
flowchart TD
    P1["Phase 1: Sequential Write + Read-Back\n16 writes to addr 0-15\n16 reads to verify"]
    P2["Phase 2: Byte-Strobe Partial Writes\nFull write → partial overwrite → read-back\nVerifies read-modify-write merging"]
    P3["Phase 3: Random Transactions\n100 random write/read to addr 0-63\nExercises corner cases"]

    P1 --> P2 --> P3

    style P1 fill:#e8f5e9
    style P2 fill:#fff3e0
    style P3 fill:#e3f2fd
```

## Directory Structure

```
apb_memory/
├── hdl/apb_memory.sv
├── hvl/
│   agent/src/apb_mem_agent.svh
│   agent/src/apb_mem_agnet.svh
│   apb_memory_hvl_top.sv
│   apb_memory_tb.sv
│   c_model/apb_memory_c_model.c
│   driver/src/apb_mem_driver.svh
│   environment/src/apb_mem_env.sh
│   environment/src/apb_mem_env.svh
│   interface/src/apb_memory_interface_tb.sv
│   monitor/src/apb_mem_monitor.svh
│   score_board/src/apb_mem_scoreboard.svh
│   sequence/src/apb_mem_sequence.svh
│   sequence_item/src/apb_mem_seq_items.svh
│   sequencer/src/apb_mem_sequencer.svh
│   test/src/apb_mem_tests.svh
├── inc/apb_memory_filelist.mk
├── Makefile
└── README.md
```

`hvl/apb_memory_tb.sv` is the bench `make verilator_all` builds; the UVM component files
are not built by any target.

## Dependencies

- **simple_dual_port_memory** (`units/memory/simple_dual_port_memory`) -- Internal storage
- **apb_hdl_pkg** (`units/apb/hdl`) -- APB type definitions
- **apb_interface** (`units/apb/hvl/interface`) -- APB bus interface (UVM)
- **UVM 1.2+** -- Verification methodology library

## Verilator Smoke Test

Run the directed APB test with `make verilator_all`. It checks full-word write/read,
byte-strobe partial writes, read-modify-write merging, multiple addresses, that
reset clears the APB control state while retaining the backing RAM contents, and (test 6,
added 2026-12-07, not yet run, `VER-057`) that a write for another slave leaves the memory
unchanged. The UVM environment described above is not built by any make target; the
directed `hvl/apb_memory_tb.sv` is the bench that runs.
