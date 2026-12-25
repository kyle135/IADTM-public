# Direct-Mapped Cache Controller

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../ISSUES.md).

## The RTL controller

`hdl/direct_mapped_cache_controller.sv` (behind `ahb_direct_mapped_cache`, and so `mips32_1x2`'s
shared caches) has its own parameters; the tables below describe the UVM bench's
`cache_controller` model.

| Parameter | Default | Meaning |
|-----------|---------|---------|
| `NUM_LINES` | 4 | Lines of four 32-bit words, a power of two and at least 2 |
| `WRITE_THROUGH` | 0 | 0: write-back with write allocate. 1: every write also goes to memory as one word (state `S_WTWRITE`), after a fill on a miss; no line is ever dirty |

`invalidate` (input): a one-clock pulse clears every line's valid and dirty bits. A write-back
cache loses its dirty lines; with `WRITE_THROUGH` there are none. Tested through
`ahb_direct_mapped_cache` (`make verilator_all` there runs `verilator_wt_check`) and
`hvl/direct_mapped_cache_controller_tb.sv`.

## Why Caches Exist

A modern CPU core executes an instruction in roughly 1–3 ns.  
A DRAM read takes 50–100 ns.

Without a cache, the CPU stalls waiting for memory on almost every instruction.
A cache is a small, fast SRAM buffer that holds recently used data close to the CPU.
The cache controller is the logic that decides what to keep, what to replace, and when to
flush stale data back to main memory.

---

## Architecture

### Configuration Parameters

| Parameter        | Value | Meaning                             |
|------------------|-------|-------------------------------------|
| `ADDR_WIDTH`     | 32    | CPU address bus width (bits)        |
| `DATA_WIDTH`     | 32    | Word size = CPU data bus width (bits)|
| `NUM_LINES`      | 16    | Number of cache sets                |
| `WORDS_PER_LINE` | 4     | Words (32-bit) stored per cache line|

Derived values (computed in the package):

| Derived field  | Bits | How                               | Value |
|----------------|------|-----------------------------------|-------|
| `BYTE_OFF_W`   | 2    | `$clog2(DATA_WIDTH/8)` = clog2(4) | 2     |
| `BLK_OFF_W`    | 2    | `$clog2(WORDS_PER_LINE)` = clog2(4)| 2    |
| `INDEX_W`      | 4    | `$clog2(NUM_LINES)` = clog2(16)   | 4     |
| `TAG_W`        | 24   | `ADDR_WIDTH - INDEX_W - BLK_OFF_W - BYTE_OFF_W` | 24 |

### Address Field Layout

Every 32-bit CPU address is sliced into three logical fields:

```
  31                           8   7         4   3    2   1  0
  ┌────────────────────────────┬─────────────┬───────┬──────┐
  │         TAG (24 bits)      │ INDEX (4 b) │BLK(2b)│BY(2b)│
  └────────────────────────────┴─────────────┴───────┴──────┘
```

- **BYTE [1:0]** — byte position within a 32-bit word. Always 0 (word-aligned accesses only).
- **BLK [3:2]** — which of the 4 words within the cache line this address refers to.
- **INDEX [7:4]** — selects which of the 16 cache lines to look in.
- **TAG [31:8]** — the identity of the 64-byte block from main memory stored in this line.
  Two addresses that share the same INDEX bits compete for the same cache line. This is the
  defining characteristic of a **direct-mapped** cache.

### Cache Line Structure

Each of the 16 cache lines is stored as:

```
  ┌───────┬───────┬────────────┬────────────────────────────────────────┐
  │ VALID │ DIRTY │  TAG (24b) │  DATA[3]   DATA[2]   DATA[1]   DATA[0] │
  │  1 b  │  1 b  │            │   32 b      32 b      32 b      32 b   │
  └───────┴───────┴────────────┴────────────────────────────────────────┘
```

- **VALID** — 0 after reset. Set to 1 the first time a line is loaded from memory.
- **DIRTY** — 1 when a CPU write has been stored in cache but NOT yet written to main memory.
  A dirty line must be flushed to memory before it can be evicted (replaced). This is the
  **write-back** policy.
- **TAG** — the upper 24 bits of the address whose block is currently stored here.
- **DATA[0..3]** — the four 32-bit words of the 16-byte cache line.

---

## Operation

### Read Hit (fastest path — 2 cycles)

The requested word is already in cache and the tag matches.

```
Cycle 0:  cpu_req=1, cpu_addr=A
Cycle 1:  TAG_CHECK — valid=1, tag matches → next: RESPOND
Cycle 2:  RESPOND — cpu_ack=1, cpu_rdata = cache[index].data[blk_off]
Cycle 3:  IDLE
```

### Read Miss, Clean Line (no dirty data to flush — 6 cycles + mem latency)

```
Cycle 0:  cpu_req=1
Cycle 1:  TAG_CHECK — miss (valid=0 or tag mismatch), not dirty → next: FILL
Cycles 2–5: FILL — 4 × memory reads, one word per cycle (assuming mem_ack each cycle)
Cycle 6:  RESPOND — cpu_ack=1, cpu_rdata = newly loaded word
```

### Read Miss, Dirty Line (must flush old data first — 10 cycles + mem latency)

```
Cycle 0:  cpu_req=1
Cycle 1:  TAG_CHECK — miss AND dirty → save dirty tag, next: WRITEBACK
Cycles 2–5: WRITEBACK — 4 × memory writes (flush dirty line to memory)
Cycles 6–9: FILL — 4 × memory reads (load new line)
Cycle 10: RESPOND — cpu_ack=1
```

### Write Hit (2 cycles)

Same as read hit, but in RESPOND the bytes of the target word that `cpu_be` enables are
overwritten and dirty is set to 1.

### Write Miss

Same as the corresponding read miss. The cache line is loaded first (write-allocate policy),
then the word is updated in cache (and dirty set to 1) in the RESPOND cycle.

---

## FSM Diagram

```mermaid
stateDiagram-v2
    [*] --> IDLE
    IDLE --> TAG_CHECK : cpu_req

    TAG_CHECK --> RESPOND   : hit\n(valid=1, tag match)
    TAG_CHECK --> WRITEBACK : miss AND dirty
    TAG_CHECK --> FILL      : miss AND clean

    WRITEBACK --> FILL : all 4 words written\nto memory

    FILL --> RESPOND : all 4 words read\nfrom memory

    RESPOND --> IDLE : cpu_ack=1\n(1 cycle)

    note right of RESPOND
        cpu_ack=1
        cpu_rdata = result
    end note
    note right of WRITEBACK
        4 × mem_req (write)\nmem_ack per word
    end note
    note right of FILL
        4 × mem_req (read)\nmem_ack per word
    end note
```

---

## Module Interface

### `cache_controller` ports

| Port        | Dir | Width | Description                                            |
|-------------|-----|-------|--------------------------------------------------------|
| `clk`       | in  | 1     | System clock                                           |
| `rst_n`      | in  | 1     | Active-low synchronous reset                           |
| `cpu_req`   | in  | 1     | Pulse high for one cycle to start a transaction        |
| `cpu_addr`  | in  | 32    | Request address (must be word-aligned, bits [1:0]=0)   |
| `cpu_we`    | in  | 1     | 1 = write, 0 = read                                    |
| `cpu_wdata` | in  | 32    | Data to write (ignored on reads)                       |
| `cpu_be`    | in  | 4     | Byte enables of a write (bit n: `cpu_wdata[8n+7:8n]`)  |
| `cpu_ack`   | out | 1     | Goes high for one cycle when the transaction completes |
| `cpu_rdata` | out | 32    | Read data, valid during the cycle cpu_ack is high      |
| `mem_req`   | out | 1     | Cache requests a memory transaction                    |
| `mem_addr`  | out | 32    | Memory address for the current word transfer           |
| `mem_we`    | out | 1     | 1 = write to memory (WRITEBACK), 0 = read (FILL)       |
| `mem_wdata` | out | 32    | Word being written to memory during WRITEBACK          |
| `mem_ack`   | in  | 1     | Memory has completed this word's transfer; rdata valid |
| `mem_rdata` | in  | 32    | Word read from memory during FILL (valid when mem_ack) |

---

## Verification Environment

The `hvl/` directory contains a complete UVM-1.2 verification environment.

### Component Hierarchy

```
tb_top  (SystemVerilog top module)
│
└── cache_env  (uvm_env)
    ├── cpu_agent  (uvm_agent, ACTIVE)
    │   ├── cpu_sequencer
    │   ├── cpu_driver     — drives cpu_req/addr/we/wdata, waits for cpu_ack
    │   └── cpu_monitor    — captures completed CPU transactions
    │
    ├── mem_agent  (uvm_agent, ACTIVE — acts as the fake DRAM)
    │   ├── mem_responder  — watches mem_req, drives mem_ack and mem_rdata
    │   └── mem_monitor    — captures completed memory word transfers
    │
    ├── cache_scoreboard   — SW model of cache + memory; self-checks every response
    └── cache_coverage     — functional coverage: hits, misses, dirty evictions, addresses
```

### Data Flow

```
  Test Sequence
       │
       │ cache_seq_item (addr, we, wdata)
       ▼
  cpu_driver ──drives──► DUT ◄──drives── mem_responder
                          │                  ▲
                          │ mem_req          │ mem_ack/rdata
                          └──────────────────┘
  cpu_monitor    mem_monitor
       │               │
       │               │ cache_mem_trans
       ▼               ▼
       └─────► cache_scoreboard ◄── shared cache_mem_model
                                         (same object used by mem_responder)
```

### Test Scenarios

| Test class              | What it exercises                                        |
|-------------------------|----------------------------------------------------------|
| `cache_read_test`       | Sequential reads: cold miss, warm hit, conflict miss     |
| `cache_write_test`      | Write miss (allocate), write hit (update dirty), readback|
| `cache_eviction_test`   | Alias two addresses to the same index to force dirty eviction |
| `cache_random_test`     | 500 randomized read/write transactions; scoreboard checks all |

### Test Sequences

| Sequence class              | Description                                           |
|-----------------------------|-------------------------------------------------------|
| `cache_cold_read_seq`       | Reads 16 unique lines (one per index) — all cold misses |
| `cache_warm_read_seq`       | Reads the same 16 lines again — all hits              |
| `cache_write_hit_seq`       | Writes a line already in cache — write hit            |
| `cache_dirty_evict_seq`     | Write line A, then access line B (same index) — eviction |
| `cache_random_seq`          | Randomized burst of N read/write transactions         |

---

## Running Simulations

All commands assume the tool is launched from the `cache_controller/` directory.

### Questa / ModelSim

```bash
# Compile
vlog -sv +incdir+hvl \
     packages/cache_controller_pkg.sv \
     hdl/cache_controller.sv \
     hvl/cache_if.sv \
     hvl/cache_tb_pkg.sv \
     hvl/tb_top.sv

# Run directed read test
vsim -sv_seed random tb_top \
     +UVM_TESTNAME=cache_read_test \
     +UVM_VERBOSITY=UVM_MEDIUM

# Run random regression
vsim -sv_seed random tb_top \
     +UVM_TESTNAME=cache_random_test \
     +UVM_VERBOSITY=UVM_LOW
```

### Synopsys VCS

```bash
vcs -sverilog -ntb_opts uvm-1.2 \
    +incdir+hvl \
    packages/cache_controller_pkg.sv \
    hdl/cache_controller.sv \
    hvl/cache_if.sv \
    hvl/cache_tb_pkg.sv \
    hvl/tb_top.sv

./simv +UVM_TESTNAME=cache_eviction_test +UVM_VERBOSITY=UVM_MEDIUM
```

---

## Key Learning Objectives

By working through this design and testbench you will practice:

1. **Address partitioning** — slicing a flat address into tag / index / block offset
2. **Direct-mapped conflict misses** — understanding why two addresses can fight for one slot
3. **Write-back with dirty bit** — when and why you must flush before evicting
4. **Mealy / Moore FSM in RTL** — encoding hardware state machines in SystemVerilog
5. **UVM component hierarchy** — how sequence → driver → DUT → monitor → scoreboard fits together
6. **TLM analysis ports** — decoupled, reusable communication between UVM components
7. **Self-checking testbench** — the scoreboard as a software reference model
8. **Functional coverage** — measuring what conditions the tests have actually exercised
