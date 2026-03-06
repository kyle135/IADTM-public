# Intel 4004 (MCS-4) CPU — Verilog Implementation

## Overview

Verilog RTL implementation of the Intel 4004, the world's first commercial single-chip microprocessor (1971). The design targets the full MCS-4 microcomputer set: the 4004 CPU, 4001 ROM, 4002 RAM, and 4003 shift register.

| Parameter           | Value                                   |
|---------------------|-----------------------------------------|
| Data Width          | 4 bits                                  |
| Address Width       | 12 bits (4096 × 8-bit ROM addresses)    |
| Instruction Width   | 8 bits (two 4-bit nibbles: OPR + OPA)   |
| Index Registers     | 16 × 4-bit (8 pairs)                    |
| Stack Depth         | 4 levels × 12 bits                      |
| Instruction Cycle   | 8 phases: A1→A2→A3→M1→M2→X1→X2→X3      |
| Clock               | Single-edge (active `posedge clk_i`)    |
| Reset               | Active-low (`reset_b_i`)                |

## Directory Structure

```
Intel4004/
├── README.md                    ← This file
├── cpu_top.v                    ← Legacy wrapper (incomplete, not used)
├── doc/
│   ├── MCS-4_UsersManual_Feb73.pdf
│   ├── MCS 4-BIT PARALLEL MICROCOMPUTER SET.pdf
│   ├── MCS-4 Assembly Language Programming Manua 1973.pdf
│   ├── MCS4 [Datasheet].pdf
│   ├── MCS4_Data_Sheet_Nov71.pdf
│   ├── 4004-masks-composite.jpg
│   └── pinout_204004.jpg
└── hdl/
    └── verilog/
        ├── commons.vh               Shared opcode parameter definitions
        ├── I4004_Top.v              CPU top-level integration
        ├── I4004_TmgCtrl_beh.v      Timing & control FSM
        ├── I4004_InstrReg.v         Instruction register (OPR/OPA latch)
        ├── I4004_InstrDec.v         Instruction decoder (combinational)
        ├── I4004_Accum.v            Accumulator & ALU
        ├── I4004_CtrlAddrReg.v      Address/index register control & PC
        ├── I4004_IoBuffCtrl.v       I/O buffer control (mux)
        ├── I4004_IoBuff.v           Bidirectional tri-state buffer
        ├── I4004_StackMultiplexer.v 4-level × 12-bit LIFO stack
        ├── I4004_ProgramCounter.v   Standalone PC (alternative, not used)
        ├── I4001_Top.v              4001 ROM chip (incomplete)
        ├── I4001_ROM256x8.v         256×8 ROM array (stub)
        ├── I4001_InputPort.v        4001 I/O port (stub)
        ├── I4001_TmgCtrl.v          4001 timing control
        ├── I4003_Top.v              4003 shift register (stub)
        └── RAM.v                    4002 RAM chip
```

## Architecture

### Block Diagram

```mermaid
graph TD
    subgraph I4004_Top
        TC["I4004_TmgCtrl<br/>(8-phase FSM)"]
        IR["I4004_InstrReg<br/>(OPR/OPA latch)"]
        ID["I4004_InstrDec<br/>(46 control wires)"]
        CAR["I4004_CtrlAddrReg<br/>(PC + 16×4 regs + sequencing)"]
        STK["I4004_StackMultiplexer<br/>(4-level × 12-bit LIFO)"]
        AAC["I4004_Accum<br/>(4-bit ALU + carry)"]
        IB["I4004_IoBuffCtrl<br/>(address/data mux)"]
        D0["I4004_IoBuff<br/>(tri-state buffer)"]
    end

    clk_i --> TC
    reset_b_i --> TC
    TC -- "A1,A2,A3,M1,M2,X1,X2,X3" --> IR
    TC -- "A1..X3" --> CAR
    TC -- "A1..X3" --> IB

    D0 -- "DataFromPins[3:0]" --> IR
    IR -- "opr, opa, opr_d, opa_d" --> ID
    IR -- "opr, opa" --> CAR
    ID -- "nop,jcn,fim,jun,jms,isz,jin,inc,bbl,xch,src,fin,ld,add,sub" --> CAR
    ID -- "add,sub,ld,xch,clb,clc,cma,ral,rar,..." --> AAC

    CAR -- "ProgramCounter[11:0]" --> IB
    CAR -- "index_reg[3:0]" --> AAC
    CAR -- "acc_imm[3:0]" --> AAC
    CAR -- "stack_push, stack_data[11:0]" --> STK
    STK -- "stack_data_out[11:0]" --> CAR
    CAR -- "stack_pop" --> STK

    AAC -- "acc[3:0], carry" --> CAR

    IB -- "DataToPins[3:0]" --> D0
    IB -- "OutputToPins" --> D0
    D0 <-- "D[3:0]" --> ext["External Bus"]
```

### Instruction Cycle Timing

```mermaid
sequenceDiagram
    participant CPU as I4004 CPU
    participant ROM as ROM/RAM Bus

    Note over CPU,ROM: Instruction Cycle (8 clock periods)

    rect rgb(200,220,255)
        Note over CPU: Address Phase
        CPU->>ROM: A1 — PC[3:0] (low nibble)
        CPU->>ROM: A2 — PC[7:4] (mid nibble)
        CPU->>ROM: A3 — PC[11:8] (high nibble / chip select)
    end

    rect rgb(220,255,220)
        Note over CPU: Instruction Fetch
        ROM->>CPU: M1 — OPR (opcode nibble)
        ROM->>CPU: M2 — OPA (operand nibble)
    end

    rect rgb(255,220,200)
        Note over CPU: Execution Phase
        Note over CPU: X1 — Decode & execute
        CPU->>ROM: X2 — Data/addr to RAM/ROM (SRC/IO)
        CPU->>ROM: X3 — Address to RAMs (SRC)
    end
```

### Timing FSM State Machine

```mermaid
stateDiagram-v2
    [*] --> A1 : reset_b_i deasserted
    A1 --> A2 : posedge clk_i
    A2 --> A3 : posedge clk_i
    A3 --> M1 : posedge clk_i
    M1 --> M2 : posedge clk_i
    M2 --> X1 : posedge clk_i
    X1 --> X2 : posedge clk_i
    X2 --> X3 : posedge clk_i
    X3 --> A1 : posedge clk_i<br/>SYNC_B asserted

    note right of A1 : Send PC[3:0]
    note right of A2 : Send PC[7:4]
    note right of A3 : Send PC[11:8]
    note right of M1 : Latch OPR
    note right of M2 : Latch OPA
    note right of X1 : Execute instruction
    note right of X2 : RAM/ROM data xfer
    note right of X3 : Address to RAMs
```

### Instruction Decoder Map

```mermaid
graph LR
    subgraph "OPR decode (upper nibble)"
        O0["0000 → NOP"]
        O1["0001 → JCN"]
        O2["0010 → FIM/SRC<br/>(OPA[0] selects)"]
        O3["0011 → FIN/JIN<br/>(OPA[0] selects)"]
        O4["0100 → JUN"]
        O5["0101 → JMS"]
        O6["0110 → INC"]
        O7["0111 → ISZ"]
        O8["1000 → ADD"]
        O9["1001 → SUB"]
        OA["1010 → LD"]
        OB["1011 → XCH"]
        OC["1100 → BBL"]
        OD["1101 → LDM"]
        OE["1110 → I/O group<br/>(WRM,RDM,WRR,...)"]
        OF["1111 → ACC group<br/>(CLB,CLC,IAC,...)"]
    end
```

### Stack Operation (JMS / BBL)

```mermaid
sequenceDiagram
    participant PC as Program Counter
    participant STK as Stack (4×12)
    participant CAR as CtrlAddrReg

    Note over PC,CAR: JMS — Jump to Subroutine (2-cycle)
    CAR->>STK: push(PC + 2) — save return address
    CAR->>PC: PC ← {OPA₁, OPR₂, OPA₂}

    Note over PC,CAR: BBL — Branch Back and Load (1-cycle)
    STK->>CAR: pop() → return address
    CAR->>PC: PC ← stack top
    Note over CAR: acc_imm ← OPA (data to accumulator)
```

## Module Descriptions

### I4004_Top — CPU Top Level
**File:** `I4004_Top.v` · **Module:** `I4004_Top`

Top-level integration wiring all CPU sub-modules together. Exposes the external interface: single clock, active-low reset, ROM/RAM control signals (`CM_ROM`, `CM_RAM[3:0]`), sync output, and 4-bit bidirectional data bus `D[3:0]`.

**External Ports:**

| Port          | Dir   | Width | Description                          |
|---------------|-------|-------|--------------------------------------|
| `clk_i`       | input | 1     | System clock                         |
| `reset_b_i`   | input | 1     | Active-low reset                     |
| `CM_ROM`      | output| 1     | ROM chip select                      |
| `CM_RAM`      | output| 4     | RAM bank select (up to 4 banks)      |
| `SYNC`        | output| 1     | Instruction cycle sync               |
| `D`           | inout | 4     | Multiplexed address/data bus         |

**Internal Instantiations:**

| Instance | Module                    | Role                               |
|----------|---------------------------|-------------------------------------|
| `TC`     | `I4004_TmgCtrl`           | 8-phase timing FSM                  |
| `IR`     | `I4004_InstrReg`          | Instruction register                |
| `ID`     | `I4004_InstrDec`          | Combinational instruction decoder   |
| `CAR`    | `I4004_CtrlAddrReg`       | PC, index registers, sequencing     |
| `STK`    | `I4004_StackMultiplexer`  | 4-level × 12-bit subroutine stack   |
| `AAC`    | `I4004_Accum`             | Accumulator and ALU                 |
| `IB`     | `I4004_IoBuffCtrl`        | Output data multiplexer             |
| `D0`     | `I4004_IoBuff`            | Bidirectional tri-state buffer      |

---

### I4004_TmgCtrl — Timing and Control
**File:** `I4004_TmgCtrl_beh.v` · **Module:** `I4004_TmgCtrl`

8-state FSM generating the instruction cycle timing signals. Each instruction cycle consists of 8 clock periods:

| Phase | Signal | Purpose                                        |
|-------|--------|------------------------------------------------|
| 0     | A1     | Send lower 4-bit address nibble to ROM         |
| 1     | A2     | Send middle 4-bit address nibble to ROM        |
| 2     | A3     | Send upper 4-bit address nibble (chip select)  |
| 3     | M1     | Receive OPR nibble from ROM                    |
| 4     | M2     | Receive OPA nibble from ROM                    |
| 5     | X1     | Execute phase 1                                |
| 6     | X2     | Data/address transfer to RAM/ROM               |
| 7     | X3     | Address to RAMs; SYNC_B asserted low           |

---

### I4004_InstrReg — Instruction Register
**File:** `I4004_InstrReg.v` · **Module:** `I4004_InstrReg`

Captures the 8-bit instruction word as two 4-bit nibbles from the data bus:
- **OPR** (opcode) latched during M1
- **OPA** (operand) latched during M2

Also provides delayed copies (`opr_d`, `opa_d`) for multi-cycle instruction handling.

---

### I4004_InstrDec — Instruction Decoder
**File:** `I4004_InstrDec.v` · **Module:** `I4004_InstrDec`

Pure combinational logic decoding the 8-bit instruction word (OPR:OPA) into 46 individual instruction signals. Covers the full Intel 4004 instruction set:

| Category                | Instructions                                                     |
|-------------------------|------------------------------------------------------------------|
| Machine Instructions    | NOP, JCN, FIM, SRC, FIN, JIN, JUN, JMS, INC, ISZ, ADD, SUB, LD, XCH, BBL, LDM |
| Accumulator Group (F_h) | CLB, CLC, IAC, CMC, CMA, RAL, RAR, TCC, DAC, TCS, STC, DAA, KBP, DCL |
| I/O and RAM (E_h)       | WRM, WMP, WRR, WR0–WR3, SBM, RDM, RDR, ADM, RD0–RD3            |

Key decoding details:
- FIM (`0010 RRR0`) vs SRC (`0010 RRR1`) distinguished by `opa[0]`
- FIN (`0011 RRR0`) vs JIN (`0011 RRR1`) distinguished by `opa[0]`

---

### I4004_Accum — Accumulator and ALU
**File:** `I4004_Accum.v` · **Module:** `I4004_Accum`

4-bit accumulator with carry flag, updated on the rising edge of `clk_i` when `x2_i` is active. Implements all 4004 ALU operations:

| Operation | Description                        | Operation | Description                        |
|-----------|------------------------------------|-----------|------------------------------------|
| ADD       | acc += reg + carry                 | CMA       | acc = ~acc                         |
| SUB       | acc -= reg (with borrow)           | RAL       | {carry, acc} rotate left           |
| LD        | acc = reg                          | RAR       | {carry, acc} rotate right          |
| XCH       | acc ↔ reg (exchange)               | TCC       | acc = carry; carry = 0             |
| LDM       | acc = immediate                    | DAC       | {carry, acc} = acc − 1            |
| CLB       | acc = 0; carry = 0                 | TCS       | acc = carry ? 10 : 9; carry = 0   |
| CLC       | carry = 0                         | STC       | carry = 1                          |
| CMC       | carry = ~carry                     | DAA       | Decimal adjust (BCD correction)    |
| IAC       | {carry, acc} = acc + 1             | KBP       | Keyboard process (1-of-4 decode)   |

---

### I4004_CtrlAddrReg — Address and Index Register Control
**File:** `I4004_CtrlAddrReg.v` · **Module:** `I4004_CtrlAddrReg`

The most complex module — manages:
- **16 × 4-bit index register file** (8 register pairs)
- **12-bit program counter** with increment and jump logic
- **Multi-cycle instruction sequencing** using `double_cycle` flag
- **Subroutine stack control** via `stack_push_o` / `stack_pop_o` interface
- **Register writeback** for XCH (exchange accumulator ↔ register)

Instruction execution during the X1 phase:

| Instruction | Cycles | Action                                                    |
|-------------|--------|-----------------------------------------------------------|
| NOP         | 1      | PC += 1                                                   |
| INC         | 1      | reg[R] += 1; PC += 1                                     |
| LDM         | 1      | acc_imm = OPA; PC += 1                                   |
| JIN         | 1      | PC = {PC[11:8], reg_pair}                                 |
| JCN         | 2      | If condition met: PC = {PC[11:8], addr}; else PC += 1     |
| FIM         | 2      | reg_pair = {OPR₂, OPA₂}; PC += 1                         |
| JUN         | 2      | PC = {OPA₁, OPR₂, OPA₂}                                  |
| JMS         | 2      | Push PC+2 onto stack; PC = {OPA₁, OPR₂, OPA₂}            |
| ISZ         | 1–2    | reg[R] += 1; if ≠ 0: jump; else: PC += 2                 |
| BBL         | 1      | Pop stack → PC; acc_imm = OPA                             |
| XCH         | 1      | reg[R] = acc; index_reg output = old reg value; PC += 1   |
| LD          | 1      | index_reg output to accumulator; PC += 1                  |
| ADD/SUB     | 1      | index_reg output to accumulator; PC += 1                  |
| SRC         | 1      | Register pair sent via IoBuffCtrl during X2/X3; PC += 1   |
| FIN         | 2      | ROM data loaded into target register pair via reg pair 0   |

JCN condition evaluation (4-bit condition code C1C2C3C4):
- C1 (bit 3): Invert overall result
- C2 (bit 2): Jump if accumulator == 0
- C3 (bit 1): Jump if carry == 1
- C4 (bit 0): Jump if TEST pin == 0

---

### I4004_StackMultiplexer — Subroutine Stack
**File:** `I4004_StackMultiplexer.v` · **Module:** `I4004_StackMultiplexer`

4-entry × 12-bit LIFO stack for subroutine return addresses with 2-bit pointer. Integrated into `I4004_Top` as instance `STK` and controlled by `I4004_CtrlAddrReg`:
- **JMS** asserts `push_i` to save the return address (PC+2)
- **BBL** asserts `pop_i` to restore the return address

| Port          | Dir    | Width | Description                   |
|---------------|--------|-------|-------------------------------|
| `clk_i`       | input  | 1     | System clock                  |
| `reset_b_i`   | input  | 1     | Active-low reset              |
| `push_i`      | input  | 1     | Push `d_in_i` onto stack      |
| `pop_i`       | input  | 1     | Pop top of stack              |
| `d_in_i`      | input  | 12    | Data to push                  |
| `d_out_o`     | output | 12    | Current top of stack          |

---

### I4004_IoBuffCtrl — I/O Buffer Control
**File:** `I4004_IoBuffCtrl.v` · **Module:** `I4004_IoBuffCtrl`

Multiplexes data onto the output bus based on the current timing phase:
- **A1**: `ProgramCounter[3:0]` (low nibble)
- **A2**: `ProgramCounter[7:4]` (mid nibble)
- **A3**: `ProgramCounter[11:8]` (high nibble / chip select)
- **X2, X3**: `dataFromCPU_i`
- **Other phases**: `4'b0000` (bus idle)

Controls the tri-state output enable (`outputToPins_o`) — active during A1, A2, A3, X2, X3.

---

### I4004_IoBuff — Bidirectional I/O Buffer
**File:** `I4004_IoBuff.v` · **Module:** `I4004_IoBuff`

Behavioral tri-state bidirectional buffer for the 4-bit data bus:
- When `outputToPins_i = 1`: drives `dataToPins_i` onto `dataToAndFromPins_t`
- When `outputToPins_i = 0`: `dataToAndFromPins_t` is high-Z; `dataFromPins_o` reads from external bus

---

### I4004_ProgramCounter — Standalone Program Counter (Alternative)
**File:** `I4004_ProgramCounter.v` · **Module:** `I4004_programCounter`

Alternative standalone program counter with a 16-case JCN condition evaluator. **Not currently used** — program counter management is handled by `I4004_CtrlAddrReg`.

---

## Support Chips (MCS-4 Family)

### I4001 — ROM (256 × 8-bit)

| File                | Module            | Status       | Description                              |
|---------------------|-------------------|--------------|------------------------------------------|
| `I4001_Top.v`       | `I4001_Top`       | Incomplete   | Top-level 4001 with timing and I/O port  |
| `I4001_ROM256x8.v`  | `I4001_ROM256x8`  | **Stub**     | ROM array — empty, needs implementation  |
| `I4001_InputPort.v` | `I4001_InputPort` | **Stub**     | I/O port — empty, needs implementation   |
| `I4001_TmgCtrl.v`   | `I4001_TmgCtrl`   | Implemented  | Timing FSM synchronized to CPU SYNC      |

### I4002 — RAM

| File    | Module | Status      | Description                                    |
|---------|--------|-------------|------------------------------------------------|
| `RAM.v` | `RAM`  | Implemented | 8192×4-bit RAM with multiplexed address input   |

### I4003 — 10-bit Shift Register

| File          | Module   | Status   | Description                              |
|---------------|----------|----------|------------------------------------------|
| `I4003_Top.v` | `IC_4003`| **Stub** | Serial-in/parallel-out — needs implementation |

---

## Known Issues and TODO Items

### Resolved

| #  | Module                    | Issue                                                           | Resolution |
|----|---------------------------|-----------------------------------------------------------------|------------|
| 1  | `I4004_CtrlAddrReg`       | JMS did not push return address onto the stack.                 | **Fixed.** Stack interface added; JMS asserts `stack_push_o` with PC+2. |
| 2  | `I4004_Top`               | BBL had no execution path.                                     | **Fixed.** BBL pops return address via `stack_pop_o`, loads OPA to `acc_imm`. |
| 3  | `I4004_CtrlAddrReg`       | FIN (Fetch Indirect) not handled.                               | **Fixed.** FIN sends reg pair 0 as address, loads ROM data into target pair on second cycle. |
| 4  | `I4004_CtrlAddrReg`       | SRC (Send Register Control) not handled.                        | **Fixed.** SRC advances PC; register pair data routed via IoBuffCtrl during X2/X3. |
| 5  | `I4004_Top`               | XCH writeback to index register not implemented.                | **Fixed.** `I4004_CtrlAddrReg` now accepts `xch` and `acc` inputs; writes accumulator to register file. |
| 6  | `I4004_InstrReg`          | Ports PH1/PH2/RST_B mismatched with Top connections.           | **Fixed.** Ports renamed to `clk_i`/`reset_b_i`; unused PH1 removed. |
| 8  | `I4004_Top`               | SYNC polarity mismatch (SYNC_B is active-low).                 | **Fixed.** Added `wire SYNC_B; assign SYNC = ~SYNC_B;` inverter. |
| 9  | `I4004_Accum`             | Port `xhc_i` typo.                                             | **Fixed.** Renamed to `xch_i` in both module and Top instantiation. |
| 13 | `I4004_StackMultiplexer`  | Active-high RESET; 4-bit width; legacy module name.            | **Fixed.** Rewritten: active-low `reset_b_i`, 12-bit entries, module renamed to `I4004_StackMultiplexer`. |
| —  | `I4004_IoBuffCtrl`        | Address nibble ordering reversed (A1 sent high nibble).        | **Fixed.** A1→PC[3:0], A2→PC[7:4], A3→PC[11:8]. |

### Open

| # | Module              | Issue                                                                                       |
|---|---------------------|---------------------------------------------------------------------------------------------|
| 7 | `I4004_Top`         | `CM_ROM`, `CM_RAM[3:0]` outputs are declared but never driven (always high-Z). DCL instruction decoding exists but CM output logic is missing. |

### Incomplete Support Chips

| # | Module             | Issue                                                     |
|---|--------------------|-----------------------------------------------------------|
| 10| `I4001_ROM256x8`   | Empty stub — ROM array has no memory or read logic.       |
| 11| `I4001_InputPort`  | Empty stub — no ports or logic defined.                   |
| 12| `I4003_Top`        | Empty stub — shift register logic not implemented.        |

### Minor

| # | Module               | Issue                                                    |
|---|----------------------|----------------------------------------------------------|
| 14| `cpu_top.v`          | Root-level legacy wrapper that instantiates an undefined `DataBusBuffer`. Not used. Should be removed or replaced. |
| 15| `commons.vh`         | Only defines 4 opcodes (NOP, JCN, FIM, SRC). Not used by the current decoder. |

---

## Instruction Set Reference

The Intel 4004 has 46 instructions organized in three groups:

### Machine Instructions (OPR = 0x0–0xD)

| OPR  | OPA      | Mnemonic | Cycles | Description                                   |
|------|----------|----------|--------|-----------------------------------------------|
| 0000 | 0000     | NOP      | 1      | No operation                                  |
| 0001 | CCCC     | JCN      | 2      | Jump conditional                              |
| 0010 | RRR0     | FIM      | 2      | Fetch immediate to register pair              |
| 0010 | RRR1     | SRC      | 1      | Send register control (address RAM/ROM I/O)   |
| 0011 | RRR0     | FIN      | 1      | Fetch indirect from ROM via register pair 0   |
| 0011 | RRR1     | JIN      | 1      | Jump indirect via register pair               |
| 0100 | AAAA     | JUN      | 2      | Jump unconditional                            |
| 0101 | AAAA     | JMS      | 2      | Jump to subroutine (push return address)      |
| 0110 | RRRR     | INC      | 1      | Increment register                            |
| 0111 | RRRR     | ISZ      | 1–2    | Increment and skip if zero                    |
| 1000 | RRRR     | ADD      | 1      | Add register to accumulator with carry        |
| 1001 | RRRR     | SUB      | 1      | Subtract register from accumulator w/ borrow  |
| 1010 | RRRR     | LD       | 1      | Load register to accumulator                  |
| 1011 | RRRR     | XCH      | 1      | Exchange accumulator and register             |
| 1100 | DDDD     | BBL      | 1      | Branch back and load data to accumulator      |
| 1101 | DDDD     | LDM      | 1      | Load immediate data to accumulator            |

### Accumulator Group (OPR = 1111)

| OPA  | Mnemonic | Description                                    |
|------|----------|------------------------------------------------|
| 0000 | CLB      | Clear both accumulator and carry               |
| 0001 | CLC      | Clear carry                                    |
| 0010 | IAC      | Increment accumulator                          |
| 0011 | CMC      | Complement carry                               |
| 0100 | CMA      | Complement accumulator                         |
| 0101 | RAL      | Rotate accumulator left through carry          |
| 0110 | RAR      | Rotate accumulator right through carry         |
| 0111 | TCC      | Transfer carry to acc and clear carry           |
| 1000 | DAC      | Decrement accumulator                          |
| 1001 | TCS      | Transfer carry subtract and clear carry         |
| 1010 | STC      | Set carry                                      |
| 1011 | DAA      | Decimal adjust accumulator                     |
| 1100 | KBP      | Keyboard process (one-hot to binary)           |
| 1101 | DCL      | Designate command line (select RAM bank)       |

### I/O and RAM Instructions (OPR = 1110)

| OPA  | Mnemonic | Description                                    |
|------|----------|------------------------------------------------|
| 0000 | WRM      | Write accumulator to RAM main memory           |
| 0001 | WMP      | Write accumulator to RAM output port           |
| 0010 | WRR      | Write accumulator to ROM I/O port              |
| 0100 | WR0      | Write accumulator to RAM status character 0    |
| 0101 | WR1      | Write accumulator to RAM status character 1    |
| 0110 | WR2      | Write accumulator to RAM status character 2    |
| 0111 | WR3      | Write accumulator to RAM status character 3    |
| 1000 | SBM      | Subtract RAM from accumulator with borrow      |
| 1001 | RDM      | Read RAM main memory to accumulator            |
| 1010 | RDR      | Read ROM I/O port to accumulator               |
| 1011 | ADM      | Add RAM to accumulator with carry              |
| 1100 | RD0      | Read RAM status character 0 to accumulator     |
| 1101 | RD1      | Read RAM status character 1 to accumulator     |
| 1110 | RD2      | Read RAM status character 2 to accumulator     |
| 1111 | RD3      | Read RAM status character 3 to accumulator     |

---

## Revision History

| Date       | Author              | Description                                           |
|------------|----------------------|-------------------------------------------------------|
| 2014-08-22 | Kyle D. Gilsdorf     | Initial module creation (I4004_Top, Accum, InstrDec)  |
| 2014-10-08 | Nishitha R. Vankeyreddy | Address/index register control, instruction register |
| 2014-10-24 | —                    | Timing control FSM                                    |
| 2014-11-01 | Kyle D. Gilsdorf     | Instruction decoder redesign                          |
| 2025-03-06 | Kyle D. Gilsdorf     | Consolidation: bug fixes, port normalization, deprecated file cleanup |
| 2025-07-16 | Kyle D. Gilsdorf     | Stack integration (JMS/BBL), BBL/XCH/SRC/FIN added to CtrlAddrReg, StackMultiplexer rewritten (12-bit, active-low reset), IoBuffCtrl address nibble fix, SYNC polarity fix, port name corrections |

---

## References

- *MCS-4 Micro Computer Set Users Manual* (Intel, February 1973) — `doc/MCS-4_UsersManual_Feb73.pdf`
- *MCS-4 Assembly Language Programming Manual* (Intel, 1973) — `doc/MCS-4 Assembly Language Programming Manua 1973.pdf`
- *MCS-4 Data Sheet* (Intel, November 1971) — `doc/MCS4_Data_Sheet_Nov71.pdf`
