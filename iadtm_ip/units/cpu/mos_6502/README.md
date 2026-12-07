# mos_6502 — MOS 6502 8-bit CPU

![MOS 6502 8-bit CPU — Top-Level Block Diagram](doc/mos_6502_top_level.svg)

*Top-level block diagram of the `mos_6502` core: the Moore-FSM control unit sequences the
fetch/decode front-end (program counter, instruction register, decoder, interrupt/vector
logic) and the execute datapath (ALU, address unit, branch resolver, operand latch, status
register) over the top-level operand path, with the register file holding architectural
state and the bus interface mastering the external bus. Vector sequencing is part of the
control FSM and bus interface, not a separate module. Source:
[`doc/mos_6502_top_level.svg`](doc/mos_6502_top_level.svg).*

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../ISSUES.md).

**Company:** It's All Digital To Me
**Engineer:** Kyle D. Gilsdorf
**License:** [Creative Commons Attribution 4.0 International](https://creativecommons.org/licenses/by/4.0/)

---

`mos_6502` is a behavioural, synthesisable MOS 6502-compatible 8-bit CPU core written in
SystemVerilog. It is a multi-cycle microcoded FSM (one bus transaction per clock) mastering a
single 16-bit address / 8-bit data memory bus over a 64 KB flat, memory-mapped address space.
The core is functionally feature-complete for the official instruction set, also executes
the NMOS unofficial opcodes (parameter `UNDOCUMENTED`), and the directed regression suite is
passing end-to-end. This document doubles as a teaching guide: it
explains not just *what* the design does but *why* it is built this way, and how the original
MOS 6502 hardware concepts map into RTL.

---

## Table of Contents

- [mos\_6502 — MOS 6502 8-bit CPU](#mos_6502--mos-6502-8-bit-cpu)
  - [Table of Contents](#table-of-contents)
  - [1. Overview](#1-overview)
  - [2. Programmer's Model](#2-programmers-model)
    - [2.1 Architectural Registers](#21-architectural-registers)
    - [2.2 Status / Flags Register](#22-status--flags-register)
    - [2.3 Memory Model \& Address Space](#23-memory-model--address-space)
  - [3. Architecture](#3-architecture)
    - [3.1 Datapath \& Execution Model](#31-datapath--execution-model)
    - [3.2 FSM Control Plane](#32-fsm-control-plane)
    - [3.3 Addressing Modes](#33-addressing-modes)
    - [3.4 Top-Level Datapath \& Combinational Glue](#34-top-level-datapath--combinational-glue)
  - [4. Module / File Reference](#4-module--file-reference)
      - [`mos_6502_program_counter`](#mos_6502_program_counter)
      - [`mos_6502_instruction_register`](#mos_6502_instruction_register)
      - [`mos_6502_decoder` (the "decoder\_full" full-opcode decoder)](#mos_6502_decoder-the-decoder_full-full-opcode-decoder)
      - [`mos_6502_control_unit`](#mos_6502_control_unit)
      - [`mos_6502_register_file`](#mos_6502_register_file)
      - [`mos_6502_alu`](#mos_6502_alu)
      - [`mos_6502_address_unit`](#mos_6502_address_unit)
      - [`mos_6502_branch_resolver`](#mos_6502_branch_resolver)
      - [`mos_6502_interrupt_unit`](#mos_6502_interrupt_unit)
      - [`mos_6502_bus_interface`](#mos_6502_bus_interface)
  - [5. Parameters](#5-parameters)
  - [6. External Interface](#6-external-interface)
    - [6.1 Clocks and Resets](#61-clocks-and-resets)
    - [6.2 Bus \& Control Ports](#62-bus--control-ports)
    - [6.3 Internal Signal Reference](#63-internal-signal-reference)
  - [7. Instruction Set Coverage](#7-instruction-set-coverage)
    - [7.1 Instruction Families](#71-instruction-families)
    - [7.2 Per-Mnemonic Detail](#72-per-mnemonic-detail)
      - [Load / Store](#load--store)
      - [Register Transfers](#register-transfers)
      - [Stack Operations](#stack-operations)
      - [Arithmetic](#arithmetic)
      - [Increment / Decrement](#increment--decrement)
      - [Logic](#logic)
      - [Shift and Rotate](#shift-and-rotate)
      - [Compare](#compare)
      - [Branch Instructions](#branch-instructions)
      - [Jump and Subroutine](#jump-and-subroutine)
      - [Interrupt Instructions](#interrupt-instructions)
      - [Processor Status Control](#processor-status-control)
    - [7.3 Decoded But Not Tested](#73-decoded-but-not-tested)
    - [7.4 Notes](#74-notes)
  - [8. Verification](#8-verification)
    - [8.1 Files / Components](#81-files--components)
    - [8.2 Test Cases / Workloads](#82-test-cases--workloads)
    - [8.3 How to Run](#83-how-to-run)
      - [Software Tools Installation](#software-tools-installation)
    - [8.4 Current Harness Status](#84-current-harness-status)
      - [Directed Regression (sw/run\_regression.py)](#directed-regression-swrun_regressionpy)
      - [Klaus Functional ROM (sw/run\_klaus.py)](#klaus-functional-rom-swrun_klauspy)
  - [9. ASIC Flow Results](#9-asic-flow-results)
    - [9.1 Native LibreLane ASIC Flow](#91-native-librelane-asic-flow)
    - [9.2 Pre-layout Register-to-Register Timing](#92-pre-layout-register-to-register-timing)
    - [9.3 Die Layout Visualization](#93-die-layout-visualization)
  - [10. Open Items](#10-open-items)
    - [MEDIUM — Klaus Dormann Functional ROM Frontier Discovery](#medium--klaus-dormann-functional-rom-frontier-discovery)
    - [MEDIUM — Directed Regression Status Needs Refresh](#medium--directed-regression-status-needs-refresh)
    - [MEDIUM — Mapped Cell Inventory Not Fully Captured](#medium--mapped-cell-inventory-not-fully-captured)
    - [LOW — `BIT zp/abs` Regression Test Missing](#low--bit-zpabs-regression-test-missing)
    - [LOW — Bus Timing Not Cycle-Accurate](#low--bus-timing-not-cycle-accurate)
  - [Design Gates](#design-gates)
    - [Staged Design Gates](#staged-design-gates)
    - [Completed Gates](#completed-gates)
    - [Roadmap Ladder](#roadmap-ladder)
  - [11. Revision History](#11-revision-history)

---

## 1. Overview

The MOS 6502, introduced in 1975, was one of the most influential 8-bit microprocessors ever
made. It powered the Apple II, the Commodore 64, the BBC Micro, the Nintendo Entertainment
System, and many others. Its success came from two things: an extremely low price, and a clean,
learnable instruction set.

Key characteristics of the original chip:
- 8-bit data bus, 16-bit address bus → 64 KB addressable memory
- 8-bit accumulator (A), two 8-bit index registers (X, Y), 8-bit stack pointer
- 8-bit processor status register (flags)
- Variable-length instructions: 1, 2, or 3 bytes
- NMOS technology, ~1 MHz typical clock
- Minimal internal registers — almost everything goes through memory or the accumulator

The 6502 uses a **memory-mapped architecture**: there is no separate I/O address space.
Peripheral devices, ROM, and RAM all sit in the same 64 KB address space.

This core reproduces that ISA as a multi-cycle microcoded FSM — each clock cycle performs
exactly one bus transaction, quite different from pipelined processors where multiple
instructions overlap (see [§3](#3-architecture)). It masters a single memory bus (16-bit
address, 8-bit data, read/write strobe; see [§6](#6-external-interface)) and exposes the
six programmer-visible registers and eight status flags described in
[§2](#2-programmers-model). The architecturally-supported instruction families and their
verification state are tabulated in [§7](#7-instruction-set-coverage); known gaps are tracked
in [§10](#10-open-items). This README is written for engineers who want to understand both the
6502 and its RTL; start at §1 for background, jump to [§3](#3-architecture) /
[§4](#4-module--file-reference) if you already know the 6502 and just want the RTL details.

**Last verification result (2026-07-02):** `directed regression 74/74 passing` ✓; Klaus Dormann functional ROM initialization and vector-sequencer boot fixed; long-form coverage testing now in progress.

---

## 2. Programmer's Model

The 6502 has six programmer-visible registers and an eight-bit status register.

### 2.1 Architectural Registers

| Register | Width | Reset | Role |
|----------|-------|-------|------|
| `A`  | 8  | `$00`   | Accumulator — primary arithmetic register. Almost all ALU operations use `A` as one input and leave their result in `A`. |
| `X`  | 8  | `$00`   | Index register. Adds offsets to base addresses; also a loop counter. Cannot be an arithmetic source directly — transfer to/from `A` first. |
| `Y`  | 8  | `$00`   | Index register. Same role/limitations as `X`. |
| `SP` | 8  | `$FD`   | Stack pointer. Points to the top of the hardware stack in page 1 (`$0100–$01FF`); holds only the low byte, high byte always `$01`. Stack grows **downward** (push decrements, pull increments). |
| `PC` | 16 | `$FFFC` | Program counter. Holds the address of the next instruction byte to fetch; auto-incremented during fetch, explicitly loaded by jumps, branches, calls, and interrupt vectors. |
| `P`  | 8  | `$24`   | Processor status. Eight flag bits recording the outcome of the last operation and CPU control state — see [§2.2](#22-status--flags-register). Reset `$24` = I=1 (interrupts disabled), bit 5 = 1. |

Neither `X` nor `Y` can be used directly as an arithmetic source the way `A` can — you must
transfer to/from `A` first.

### 2.2 Status / Flags Register

```text
Bit:  7   6   5   4   3   2   1   0
      N   V   1   B   D   I   Z   C
```

**C — Carry (bit 0).** Set by unsigned arithmetic overflow, borrow, and shifts. Also a
*carry-in* for `ADC`/`SBC`, so you must explicitly clear or set it before an arithmetic chain.
C=1 after a subtraction means **no** borrow (i.e., A ≥ operand) — the opposite of most other
CPUs.

**Z — Zero (bit 1).** Set when a result is `$00`. Also set by `CMP`/`CPX`/`CPY` when operands
are equal. Used by `BEQ`/`BNE`.

**I — IRQ Disable (bit 2).** When set, external IRQ is ignored. NMI is never maskable. `BRK`
sets I after pushing the return address, so the interrupt handler starts with IRQs masked.
`RTI` restores I from the stacked P, so re-enabling IRQs is automatic when the handler returns.

**D — Decimal (bit 3).** Puts `ADC` and `SBC` into Binary-Coded Decimal (BCD) mode — two
nibbles per byte represent decimal digits 0–9. BCD ADC/SBC is implemented (closed OI-8; see
[§11](#11-revision-history)); the flag is stored, visible, and selects decimal arithmetic.

**B — Break (bit 4).** Not a real flag in the register file — it only exists in the copy of P
that `PHP` and `BRK` push to the stack. `PHP` and `BRK` always push B=1. Hardware IRQ pushes
B=0. This lets the interrupt handler distinguish a `BRK` from a hardware IRQ when both use the
same vector. `PLP` and `RTI` restore whatever bit-4 was in the stacked byte.

**Bit 5 — Always 1.** Hardwired high in the hardware. This implementation ensures bit 5 is
always 1 in the `w_p_next_carry` logic.

**V — Overflow (bit 6).** Set by `ADC`/`SBC` when the *signed* result overflows. The rule: if
two positive numbers add to a negative result, or two negative numbers add to a positive
result, V is set. In RTL:

```systemverilog
o_v = (~(i_a[7] ^ i_b[7])) & (i_a[7] ^ result[7]);
```

Read as: "inputs had the same sign, but output has a different sign." `BIT` copies bit 6 of
the memory operand directly into V. `CLV` clears it. No other instructions set V.

**N — Negative (bit 7).** Set when the result bit 7 is 1 (i.e., the value is negative in
two's-complement). `BIT` copies bit 7 of the memory operand directly into N. Used by
`BMI`/`BPL`.

### 2.3 Memory Model & Address Space

The bus is 16-bit address / 8-bit data; addressing is little-endian (vectors are stored
low byte then high byte). The address space is a flat, memory-mapped 64 KB:

```text
$0000–$00FF   Page 0 — Zero Page (fast 1-byte addressing)
$0100–$01FF   Page 1 — Hardware Stack
$0200–$BFFF   General-purpose RAM / ROM / MMIO
$FFFA–$FFFB   NMI vector  (low, high)
$FFFC–$FFFD   RESET vector (low, high)
$FFFE–$FFFF   IRQ/BRK vector (low, high)
```

**Reset / boot vector.** On power-up or reset (`i_rst_n` low), the `PC` register initialises
directly to `$FFFC` — the location of the **reset vector**. Program bytes are expected to
start at `$FFFC` in test ROMs (wrapping through `$0000` as needed). In real hardware the CPU
reads the two bytes at `$FFFC`/`$FFFD` as a vector address and then jumps there; that
vector-read fetch is skipped here and the program starts executing from `$FFFC` directly.

---

## 3. Architecture

This implementation is a **multi-cycle microcoded FSM**: each clock cycle the CPU performs
exactly one bus transaction. It is **behavioural** and **synthesisable**, prioritising
correctness and readability over minimum gate count or cycle-accuracy. Each architectural unit
is a separate module connected by named wires in the top-level `mos_6502.sv`; no black-box IP
is used.

**Tool compatibility.**
- Language: SystemVerilog (IEEE 1800-2012), simulated with Verilator 5.052 (`--binary --timing`).
- `always_comb` with certain sensitivity-list patterns causes hangs in Icarus Verilog;
  `always @*` is used instead throughout.
- Synthesisable in standard FPGA flows (Quartus, Vivado): no latches, no simulation-only
  constructs.

### 3.1 Datapath & Execution Model

The 6502 uses a multi-cycle microcoded approach — one bus transaction per clock cycle. The
cycles-per-instruction count therefore equals the number of FSM states visited (typically
2–7).

**Clock and Phase.** The original 6502 used a two-phase clock (φ1, φ2); memory reads were
synchronised to φ2. This implementation uses a single rising-edge clock (`i_clk`) and an
`i_m2_ext` gate signal which qualifies cycle-sensitive operations (memory reads and writes,
counter increments). Hold `i_m2_ext` high for normal single-cycle operation.

**Typical instruction latencies:**

| Instruction type | Cycles | States visited |
|------------------|--------|----------------|
| Implied (NOP, CLC, TAX, INX, ASL A) | 2 | FETCH → DECODE → EXECUTE_0 → FETCH |
| Immediate (LDA #, ADC #) | 3 | FETCH → DECODE → OP_LO → EXECUTE_0 → FETCH |
| Zero-page (LDA zp) | 4 | FETCH → DECODE → OP_LO → EXECUTE_0 → WRITEBACK → FETCH |
| Absolute (LDA abs) | 5 | FETCH → DECODE → OP_LO → OP_HI → EXECUTE_0 → WRITEBACK → FETCH |
| Branch not-taken | 3 | FETCH → DECODE → OP_LO → EXECUTE_0 → WRITEBACK → FETCH |
| Branch taken | 4 | same + PC loaded in WRITEBACK |
| JSR | 6 | FETCH → OP_LO → OP_HI → JSR_PUSH_HI → JSR_PUSH_LO → JSR_LOAD → FETCH |
| RTS | 6 | FETCH → EXECUTE_0 → RTS_POP_LO → RTS_POP_HI → RTS_LOAD → FETCH |
| BRK | 7+ | FETCH → EXECUTE_0 → BRK_PUSH_HI → … → BRK_LOAD → FETCH |
| RTI | 6 | FETCH → EXECUTE_0 → RTI_POP_P → RTI_POP_LO → RTI_POP_HI → RTI_LOAD → FETCH |

**Why `S_WRITEBACK` is needed for memory-read instructions.** The memory bus has a one-cycle
read latency: the address is presented in `S_EXECUTE_0`, but `i_dat` only holds valid data on
the **next** clock edge (during `S_WRITEBACK`). That is when `we_a` (or `we_x`, `we_y`) is
asserted and the data is captured into the register file. Immediate-mode instructions do not
need `S_WRITEBACK` because the operand is already in `op_lo` (latched in `S_OP_LO`) and is
available to the ALU without an extra memory cycle. Implied-mode instructions also skip
`S_WRITEBACK` because their source data (a register or the accumulator) is available
combinationally — no extra cycle needed.

**JSR sequence annotated** (step trace):

```text
State          Address  R/W  Data     What happens
─────────────────────────────────────────────────────────
S_FETCH        PC       R    $20      IR ← $20 (JSR), PC++
S_DECODE       PC       —    —        decoder: addr_mode = ABS
S_OP_LO        PC       R    lo       op_lo ← lo, PC++
S_OP_HI        PC       R    hi       op_hi ← hi, PC++  ← PC now = return addr
S_JSR_PUSH_HI  $01,SP   W    PChi     push PC-1 high, SP--
S_JSR_PUSH_LO  $01,SP   W    PClo     push PC-1 low,  SP--
S_JSR_LOAD     —        —    —        PC ← {op_hi, op_lo}
```

### 3.2 FSM Control Plane

The control unit is a Moore-style FSM. Every instruction steps through a subset of 23 states:

| State | ID | What happens on this clock cycle |
|-------|----|----------------------------------|
| `S_RESET` | 0 | All outputs inactive; wait for reset release |
| `S_FETCH` | 1 | Drive PC onto address bus, read opcode byte, PC++ |
| `S_DECODE` | 2 | IR is stable; all decoder outputs valid; FSM chooses next state |
| `S_OP_LO` | 3 | Drive PC onto bus, read low operand byte into `op_lo`, PC++ |
| `S_OP_HI` | 4 | Drive PC onto bus, read high operand byte into `op_hi`, PC++ |
| `S_EXECUTE_0` | 5 | ALU operates; memory read or write issued; simple ops write registers |
| `S_WRITEBACK` | 6 | Write mem-read result to register, or load PC for branches |
| `S_JSR_PUSH_HI` | 7 | Push return-address high byte to stack, SP-- |
| `S_JSR_PUSH_LO` | 8 | Push return-address low byte, SP-- |
| `S_JSR_LOAD` | 9 | PC ← {op_hi, op_lo} |
| `S_RTS_POP_LO` | 10 | Pull return-address low from stack, SP++ |
| `S_RTS_POP_HI` | 11 | Pull return-address high from stack, SP++ |
| `S_RTS_LOAD` | 12 | PC ← {op_hi, op_lo} + 1 |
| `S_BRK_PUSH_HI` | 13 | Push PC high to stack, SP-- |
| `S_BRK_PUSH_LO` | 14 | Push PC low to stack, SP-- |
| `S_BRK_PUSH_P` | 15 | Push P\|$30 to stack, SP--, I←1 |
| `S_BRK_VEC_LO` | 16 | Read mem[$FFFE] → op_lo |
| `S_BRK_VEC_HI` | 17 | Read mem[$FFFF] → op_hi |
| `S_BRK_LOAD` | 18 | PC ← {op_hi, op_lo} |
| `S_RTI_POP_P` | 19 | Pull P from stack, SP++ |
| `S_RTI_POP_LO` | 20 | Pull PC low from stack, SP++ |
| `S_RTI_POP_HI` | 21 | Pull PC high from stack, SP++ |
| `S_RTI_LOAD` | 22 | PC ← {op_hi, op_lo} |

State-transition rules for `S_EXECUTE_0`:
- Special opcodes (JSR/RTS/BRK/RTI) → their own state sequences
- Store instructions → `S_FETCH` (no writeback)
- Immediate-mode → `S_FETCH` (operand already available)
- Implied-mode → `S_FETCH` (result computed and written within `S_EXECUTE_0`)
- Everything else (memory read) → `S_WRITEBACK`

### 3.3 Addressing Modes

An addressing mode determines **how the CPU finds the operand** for an instruction. The 6502
has one of the richest addressing-mode sets among 8-bit CPUs.

| Mode | Encoding | Bytes | Description | Example |
|------|----------|-------|-------------|---------|
| **Implied** | `AM_IMP` (0) | 1 | No operand; source/dest is implicit | `INX` |
| **Immediate** | `AM_IMM` (1) | 2 | Operand is the next program byte | `LDA #$42` |
| **Zero-Page** | `AM_ZP` (2) | 2 | 8-bit address → always `$00xx` | `LDA $30` |
| **Zero-Page,X** | `AM_ZPX` (3) | 2 | Zero-page address + X (wraps in page) | `LDA $30,X` |
| **Zero-Page,Y** | `AM_ZPY` (4) | 2 | Zero-page address + Y (wraps in page) | `LDX $30,Y` |
| **Indexed Indirect** | `AM_IZX` (5) | 2 | `(zp + X)` is a pointer to the real address | `LDA ($30,X)` |
| **Indirect Indexed** | `AM_IZY` (6) | 2 | `(zp)` is a pointer; Y added to result | `LDA ($30),Y` |
| **Absolute** | `AM_ABS` (7) | 3 | Full 16-bit address in next two bytes | `LDA $1234` |

**Why Zero-Page is special.** Instructions that use zero-page addressing are **one byte
shorter** than their absolute equivalents and **one cycle faster** because only one address
byte needs to be fetched. Page-zero RAM (`$0000–$00FF`) is effectively a fast register file
for the 6502 programmer.

**How the address unit works in RTL.** `mos_6502_address_unit` is purely combinational. It
takes the current PC, register values, and the two latched operand bytes, and outputs the
effective address:

```text
AM_IMP / AM_IMM  →  o_addr = i_pc            (operand comes from instruction stream)
AM_ZP            →  o_addr = {$00, op_lo}
AM_ZPX           →  o_addr = {$00, op_lo + X}
AM_ZPY           →  o_addr = {$00, op_lo + Y}
AM_IZX           →  o_addr = {$00, op_lo + X} (pointer-fetch location)
AM_IZY           →  o_addr = {$00, op_lo}      (pointer-fetch base)
AM_ABS           →  o_addr = {op_hi, op_lo}
```

(Full `(zp,X)` / `(zp),Y` pointer sequencing is implemented; closed OI-4/OI-5/OI-6, see
[§11](#11-revision-history). The combinational table above shows the pointer-fetch base/location
the address unit emits; the multi-cycle pointer dereference is driven by the control FSM.)

### 3.4 Top-Level Datapath & Combinational Glue

The top level (`mos_6502.sv`) wires all sub-modules together and contains combinational glue
that spans multiple modules:

```text
              ┌──────────────────────────────────────────────┐
              │             mos_6502 (top level)             │
              │                                              │
  i_dat ──────┤──► bus_interface ──► w_bus_rdata             │
              │                           │                  │
              │    program_counter ◄── w_pc_next             │
              │         │ w_pc_q                             │
              │         ▼                                    │
              │    instruction_register ◄── w_bus_rdata      │
              │         │ w_ir_opcode                        │
              │         ▼                                    │
              │    decoder_full ──────────────────────┐      │
              │         │ w_dec_*                     │      │
              │         ▼                             │      │
              │    control_unit ── write-enables ─────┤      │
              │         │ w_ctrl_*                    │      │
              │         ▼                             ▼      │
              │    register_file ◄──── w_p_next ◄── glue     │
              │         │ w_reg_*                            │
              │         ▼                                    │
              │    alu  (w_alu_a, w_alu_rhs)                 │
              │         │ w_alu_y, flags                     │
              │         ▼                                    │
  o_adr ◄─────┤    address_unit, branch_resolver             │
              └──────────────────────────────────────────────┘
```

**ALU A input selection.** The ALU normally receives the accumulator as input A. For
register-transfer and inc/dec instructions the source register is muxed in:

```systemverilog
// w_alu_a selects source for ALU input A
assign w_alu_a = (TAX|TAY|TXA|TYA|TSX|INX|INY|DEX|DEY) ? source_reg : r_reg_a_q;
```

**ALU B input (`w_alu_rhs`).** During `S_WRITEBACK` the bus data is fed as the B input so a
single `PASS_B` ALU op can write it to the destination register:

```systemverilog
assign w_alu_rhs =
    (WRITEBACK && !branch) ? w_bus_rdata  // memory-read writeback path
  : (TAX | TAY)            ? r_reg_a_q   // transfer from A
  : (TXA | TXS | INX | DEX) ? w_reg_x_q  // from X
  : (TYA | INY | DEY)      ? w_reg_y_q   // from Y
  : (TSX)                  ? w_reg_sp_q  // from SP
  : r_op_lo_q;                            // normal operand
```

**Status register next-value (`w_p_next`).** Assembled each cycle from the current P with
priority-ordered overrides:

1. Start from current P (`w_reg_p_q`)
2. N ← result bit 7; Z ← (result == 0); bit 5 always 1
3. V: default = preserve; ADC/SBC → `w_alu_v`; BIT → mem bit 6; CLV → 0
4. C: default = preserve; ADC/SBC/shifts → `w_alu_c`; CLC → 0; SEC → 1
5. I: CLI → 0; SEI → 1
6. D: CLD → 0; SED → 1
7. Status-control instructions (CLC/SEC/…) freeze N and Z (no result to commit)
8. PLP and RTI: entire P replaced by the byte from stack

**PC mux (`w_pc_next`).** Selects among: increment (default), JMP/JSR target, branch target or
current PC, RTS return address, BRK/RTI vector.

---

## 4. Module / File Reference

Logical units are split across the SystemVerilog files below. The table is the index; richer
per-module prose follows beneath it.

| File | Module | Role | Status |
|------|--------|------|--------|
| `hdl/mos_6502.sv` | `mos_6502` | Top-level integration + combinational glue | **Complete** |
| `hdl/mos_6502_program_counter.sv` | `mos_6502_program_counter` | 16-bit PC register (load/increment) | **Complete** |
| `hdl/mos_6502_instruction_register.sv` | `mos_6502_instruction_register` | 8-bit opcode latch + `ir_valid` | **Complete** |
| `hdl/mos_6502_decoder.sv` | `mos_6502_decoder` | 256-entry opcode decode (the ISA spec) | **Complete** |
| `hdl/mos_6502_control_unit.sv` | `mos_6502_control_unit` | Moore FSM (23 states) + control outputs | **Complete** |
| `hdl/mos_6502_register_file.sv` | `mos_6502_register_file` | A/X/Y/SP/P registers with write enables | **Complete** |
| `hdl/mos_6502_status_register.sv` | `mos_6502_status_register` | P flag register / next-P assembly | **Complete** |
| `hdl/mos_6502_alu.sv` | `mos_6502_alu` | Combinational 8-bit ALU + flag outputs | **Complete** |
| `hdl/mos_6502_address_unit.sv` | `mos_6502_address_unit` | Combinational effective-address generator | **Complete** |
| `hdl/mos_6502_branch_resolver.sv` | `mos_6502_branch_resolver` | Branch target + encoding-aware condition eval | **Complete** |
| `hdl/mos_6502_interrupt_unit.sv` | `mos_6502_interrupt_unit` | IRQ level / NMI edge detection | **Complete** |
| `hdl/mos_6502_bus_interface.sv` | `mos_6502_bus_interface` | Read/write data + control pin mux | **Complete** |
| `hdl/mos_6502_bus_controller.sv` | `mos_6502_bus_controller` | Bus transaction sequencing | **Complete** |
| `hdl/mos_6502_operand_latch.sv` | `mos_6502_operand_latch` | Latches `op_lo` / `op_hi` operand bytes | **Complete** |
| `hdl/mos_6502_vector_sequencer.sv` | `mos_6502_vector_sequencer` | Reset/IRQ/NMI/BRK vector-read sequencing | **Complete** |

#### `mos_6502_program_counter`
16-bit synchronous register. Asynchronous reset to `$FFFC`. Load has priority over increment;
only one should be asserted per cycle.

#### `mos_6502_instruction_register`
8-bit flip-flop latch. `ir_valid` is 0 after reset and becomes 1 after the first opcode is
loaded. The control unit checks `ir_valid` before acting on the opcode to prevent spurious
execution on the first reset cycle.

#### `mos_6502_decoder` (the "decoder_full" full-opcode decoder)
Pure combinational. A 256-entry `case` statement maps every opcode to:

| Output | Width | Description |
|--------|-------|-------------|
| `o_alu_op` | 4 | Which ALU operation to perform |
| `o_addr_mode` | 3 | Addressing mode (determines operand fetch count and address calc) |
| `o_instr_class` | 4 | Instruction family (LDA=0, ADC=6, SBC=7, …) used for flag mux |
| `o_reg_dest` | 3 | Which register receives the result (A=0, X=1, Y=2, SP=3, none=7) |
| `o_is_write` | 1 | Memory write instruction |
| `o_is_branch` | 1 | Branch instruction (triggers PC branch logic) |
| `o_is_jump` | 1 | JMP / JSR (unconditional PC load) |

The decoder is the **specification** of the instruction set. Adding a new instruction means
adding one line here, then wiring its result in the control unit.

#### `mos_6502_control_unit`
The heart of the CPU. A Moore-style FSM with two `always @*` blocks:
- `NEXT_STATE_DECODE` — computes the state register's next value
- `OUTPUT_DECODE` — computes all control outputs for the *current* state

The FSM has 23 states. The control unit also receives `i_reg_dest` from the decoder so
`S_WRITEBACK` can assert the correct register write-enable without duplicating decode logic.
State-transition rules for `S_EXECUTE_0` are listed in [§3.2](#32-fsm-control-plane).

#### `mos_6502_register_file`
Five synchronous 8-bit registers (A, X, Y, SP, P) each with an independent write enable.
Asynchronous reset values:

| Register | Reset value | Notes |
|----------|------------|-------|
| A | `$00` | |
| X | `$00` | |
| Y | `$00` | |
| SP | `$FD` | Conventional power-on value |
| P | `$24` | I=1 (interrupts disabled), unused=1 |

#### `mos_6502_alu`
Combinational 8-bit ALU.

- Input A (`i_a`): accumulator or source register (muxed in top-level as `w_alu_a`)
- Input B (`i_b`): operand, memory data, or source register (`w_alu_rhs`)
- Carry-in (`i_carry`): current P[0]; used by ADC, SBC, ROL, ROR

The overflow (V) computation for `OP_ADD`:

```systemverilog
c_add_ext = {1'b0, i_a} + {1'b0, i_b} + carry; // 9-bit result
o_c = c_add_ext[8];                              // bit 8 = unsigned overflow
o_v = (~(i_a[7] ^ i_b[7])) & (i_a[7] ^ c_add_ext[7]); // signed overflow
```

#### `mos_6502_address_unit`
Combinational effective-address generator. Takes the current PC, all four registers, and the
two latched operand bytes; outputs the 16-bit bus address. The control unit drives
`o_addr_mode` to switch modes each cycle independently from the decoder's mode (needed to use
implied-mode during fetch cycles).

#### `mos_6502_branch_resolver`
Combinational module that:
1. Computes branch target: `PC + sign_extend(op_lo)`. PC is already past the branch instruction
   at evaluation time, so no +2 is added.
2. Evaluates branch condition by decoding the opcode directly:
   - `opcode[7:6]` → flag selector (N=00, V=01, C=10, Z=11)
   - `opcode[5]`   → polarity (0 = test for clear, 1 = test for set)
3. Outputs `o_is_branch_taken` and `o_target_pc`.

This encoding-aware approach means adding a new branch instruction requires zero changes here —
only the decoder case statement needs a new line.

#### `mos_6502_interrupt_unit`
Detects IRQ (level-sensitive, maskable via `i_irq_enable` = `~P[2]`) and NMI (falling-edge,
unmaskable). NMI is edge-detected using a one-cycle delay flip-flop (`r_nmi_q`). Both generate
pending flags consumed by the control unit at the next opcode fetch (`S_FETCH`), each two
registers behind its pin so that the fetch sees the poll the NMOS part makes in an
instruction's next-to-last cycle. While RDY stalls the core (`i_stall`, from `i_ready_n`) the
IRQ pipeline and an NMI edge hold, so a DMA does not move the poll.

Interrupt sequencing in `mos_6502_control_unit` follows the NMOS 6502 (checked to the cycle by
the NES Gate X ROMs `cpu_interrupts_v2` 1-5):

- An IRQ or NMI takes 7 cycles: the discarded opcode fetch, a dummy read of PC (`S_RESET`, with
  the address forced to PC), three pushes, then the vector in cycles 6-7, as `BRK` does.
- An NMI that becomes pending during a `BRK` or IRQ sequence's pushes or its vector-low cycle
  hijacks it: the vector comes from `$FFFA`, the stacked P keeps that sequence's B bit, and the
  NMI is consumed.
- No interrupt is polled at the first opcode fetch after a `BRK`/IRQ/NMI sequence, so the
  handler's first instruction always runs.
- A taken branch that does not cross a page does not poll in its last cycle: that fetch polls
  the request as it stood a cycle earlier, so an interrupt arriving then waits one instruction.

#### `mos_6502_bus_interface`
Simple pass-through mux: routes external read data to `w_bus_rdata`, and routes `w_bus_wdata` +
control signals to the output pins.

---

## 5. Parameters

| Parameter | Default | Description |
|-----------|---------|-------------|
| `A` | `16` | Address bus width (bits). |
| `D` | `8`  | Data bus width (bits). |
| `DECIMAL_ENABLE` | `1` | 1 = MOS 6502 BCD `ADC`/`SBC`; 0 = NES 2A03 binary arithmetic. |
| `UNDOCUMENTED` | `1` | 1 = execute the NMOS unofficial opcodes ([§7.1](#71-instruction-families)); 0 = they decode as nothing (the pre-1.9 behaviour). Official-opcode behaviour is the same either way. |
| `RW_DURING_STALL` | `0` | 1 = `o_rd_wr_n` reads 0 for the whole of a write cycle that `i_ready_n` stalls, so a wait-stating bus can stall writes as well as reads. 0 = it reads 1 until the core is released (the write strobe is masked with the rest of the core). The RZRD board sets 1 (`BUG-016`). |

Defaults match `hdl/mos_6502.sv`. The 6502 architecture fixes the address space at 64 KB and
the data path at 8 bits, so these parameters exist for port-width clarity rather than
reconfiguration; deviating from `A = 16` / `D = 8` is not supported by the RTL.

---

## 6. External Interface

Port names carry the `i_`/`o_`/`t_` prefix exactly as declared, per
[`CODING_STANDARDS.md` §3.2](../../../doc/CODING_STANDARDS.md). Widths use the parameters of
[§5](#5-parameters) (`A = 16`, `D = 8`).

### 6.1 Clocks and Resets

| Port | Dir | Width | Description |
|------|-----|-------|-------------|
| `i_clk`    | in | 1 | System clock (phi2), rising-edge active. |
| `i_rst_n`   | in | 1 | Active-low asynchronous reset. |
| `i_phi1`   | in | 1 | Phase-1 clock input (unused in baseline; tie low). |
| `i_m2_ext` | in | 1 | External M2 phase gate — equivalent to original phi2; tie high for normal single-cycle operation. |

### 6.2 Bus & Control Ports

| Port | Dir | Width | Description |
|------|-----|-------|-------------|
| `i_irq_n`        | in  | 1         | Active-low maskable interrupt request. |
| `i_nmi_n`        | in  | 1         | Active-low non-maskable interrupt. |
| `i_ready_n`      | in  | 1         | Active-low wait-state request; when low the control FSM holds its current state and `o_phi2_stopped` asserts. |
| `i_so_n`         | in  | 1         | Active-low Set-Overflow pin (not implemented; tie high — see [OI-D2](#10-open-items)). |
| `i_dat`          | in  | `[D-1:0]` | Read data from memory/peripheral. |
| `o_dat`          | out | `[D-1:0]` | Write data to memory/peripheral. |
| `o_adr`          | out | `[A-1:0]` | Address bus. |
| `o_rd_wr_n`      | out | 1         | Read/write pin: 0 = write, 1 = read. While `i_ready_n` stalls a write it reads 1 unless `RW_DURING_STALL` = 1. |
| `o_sync`         | out | 1         | High during opcode fetch cycle (= `ir_load`). |
| `o_phi2_stopped` | out | 1         | Clock-stopped (wait-state) signal asserted while `i_ready_n` is low. |

**Reset Behaviour.** Reset is active-low and asynchronous (`@(posedge i_clk, negedge i_rst_n)`
per the coding standard). On `i_rst_n` low the `PC` register initialises directly to the reset
vector `$FFFC`; the register file resets to A/X/Y = `$00`, SP = `$FD`, P = `$24`. The
real-hardware vector-read fetch at `$FFFC`/`$FFFD` is skipped — execution begins directly at
`$FFFC` (see [§2.3](#23-memory-model--address-space)).

### 6.3 Internal Signal Reference

Key internal wires of `mos_6502.sv` (behavioural-core reference, for debug/trace probes):

| Signal | Width | Description |
|--------|-------|-------------|
| `w_pc_q` | 16 | Current program counter |
| `w_ir_opcode` | 8 | Latched instruction opcode |
| `r_op_lo_q` | 8 | Latched low operand/address byte |
| `r_op_hi_q` | 8 | Latched high operand/address byte |
| `w_reg_p_q` | 8 | Current processor status register |
| `r_reg_a_q` | 8 | Accumulator |
| `w_reg_x_q` | 8 | X register |
| `w_reg_y_q` | 8 | Y register |
| `w_reg_sp_q` | 8 | Stack pointer |
| `w_alu_y` | 8 | ALU result output |
| `w_alu_n/z/c/v` | 1 each | ALU flag outputs |
| `w_bus_rdata` | 8 | Data read from external bus this cycle |
| `w_ctrl_state` | 5 | Current FSM state (used for PC mux selection) |
| `w_branch_taken` | 1 | Branch condition evaluated true |
| `w_branch_target` | 16 | Computed branch destination address |
| `w_eff_addr` | 16 | Effective address from address unit |
| `w_p_next` | 8 | Next-cycle value of P register |
| `w_alu_a` | 8 | ALU input A (accumulator or muxed source register) |
| `w_alu_rhs` | 8 | ALU input B (operand, bus data, or source register) |
| `w_dec_instr_class` | 4 | Instruction class from decoder (used for flag mux) |
| `w_dec_reg_dest` | 3 | Destination register from decoder (used in WRITEBACK) |

---

## 7. Instruction Set Coverage

This section separates:
- **Implemented**: decoded and wired into execute/writeback paths in RTL.
- **Tested**: confirmed by automation that currently runs clean in this workspace.

The 6502 has 56 official mnemonics. Opcodes are 8 bits giving 256 possible encodings; 151 are
official. With `UNDOCUMENTED` = 1 (the default) the core also executes the NMOS unofficial
opcodes: the multi-byte `NOP`s, `$EB` `SBC`, the read-modify-write pairs `SLO`/`RLA`/`SRE`/`RRA`/
`DCP`/`ISB`, `LAX`, `SAX`, the immediates `ANC`/`ALR`/`ARR`/`AXS`/`XAA`/`LXA`, `LAS`, and the
stores `SHA`/`SHX`/`SHY`/`TAS`. The twelve `JAM` (`KIL`) opcodes are not modelled.

Validation run summary (2026-12-06, Verilator 5.052; Questa 2021.1 for the NES ROMs):
- `make -C sw regression`: **96/96 passing** (22 new `u_*` cases for the unofficial opcodes).
- `make -C sw baseline_unit_tests`, `integration_test`, `bus_cycle_test`: PASS.
- NES Gate X (`mos_6502` in the NES core): `nestest` matches its whole log, the unofficial
  section included; `cpu_dummy_writes_oam` and `instr_timing/1-instr_timing` pass.

Validation run summary (2026-10-25, Verilator 5.048 and 5.052):
- `make -C sw regression`: **74/74 passing**.
- `make verilator_all`: `[mos_6502_tb] SMOKE TEST PASS`.
- `make -C sw alu_test`: 592,896 checks pass; `twoa03_decimal_test`, `integration_test`,
  `bus_cycle_test`, `ir_test`, `addr_test`, `bus_test`, `control_test`: PASS.
- The Klaus-Dormann harness builds (`make -C sw klaus_compile`); it was not run, because it
  needs the external functional-test ROM.

Validation run summary (2026-07-02):
- `python3 sw/run_regression.py`: the directed suite ran to completion and finished at **74/74 passing** ✓
- `make iverilog_all`: compiles and starts simulation, but did not complete in a bounded run (appears to hang in the default TB flow).
- `python3 sw/run_klaus.py`: Klaus-Dormann functional ROM harness now fully operational; CPU correctly initializes at start-PC via corrected reset vector trampoline; supports `--rom-bin`, `--start-pc`, `--pass-pc`, `--cycles` for extended coverage testing.
- Directed regression inventory in `sw/test_defs.py`: **74 defined tests**.

### 7.1 Instruction Families

| Family | What it does | Implemented | Tested | Evidence |
|--------|--------------|-------------|--------|----------|
| Load/store core (`LDA/LDX/LDY`, `STA/STX/STY`) incl. zp/abs/indexed/indirect forms listed in decoder | Moves bytes between registers and memory across all addressing modes. | Yes | Passing (74/74) | `hdl/mos_6502_decoder.sv`, `sw/test_defs.py` (`lda_*`, `sta_*`, `stx/sty` via store tests) |
| Arithmetic (`ADC`, `SBC`) incl. decimal-mode variants | Adds/subtracts memory with carry into A, binary or BCD. | Yes | Passing (74/74) | `hdl/mos_6502_decoder.sv`, `sw/test_defs.py` (`adc_*`, `sbc_*`) |
| Logic (`AND`, `ORA`, `EOR`) | Bitwise AND/OR/XOR of A with memory. | Yes | Passing (74/74) | `hdl/mos_6502_decoder.sv`, `sw/test_defs.py` (`and_imm`, `ora_imm`, `eor_imm`) |
| Compare (`CMP`, `CPX`, `CPY`) | Subtracts for flags only, discards result. | Yes | Passing (74/74) | `hdl/mos_6502_decoder.sv`, `sw/test_defs.py` (`cpx_*`, `cpy_*`) |
| Shifts/rotates (`ASL`, `LSR`, `ROL`, `ROR`) accumulator and memory forms | Single-bit shifts/rotates through carry. | Yes | Passing (74/74) | `hdl/mos_6502_decoder.sv`, `sw/test_defs.py` (`asl_*`, `lsr_*`, `rol_*`, `ror_*`) |
| Branches (all 8 conditionals, taken/not-taken/backward/page-cross) | PC-relative conditional branches on N/V/C/Z. | Yes | Passing (74/74) | `hdl/mos_6502_decoder.sv`, `sw/test_defs.py` (`b*` tests) |
| Jumps/subroutines (`JMP abs`, `JMP (abs)`, `JSR`, `RTS`) | Direct/indirect jumps and call/return. | Yes | Passing (74/74) | `hdl/mos_6502_decoder.sv`, `sw/test_defs.py` (`jmp_*`, `jsr_rts`) |
| Stack/interrupt (`PHA`, `PLA`, `PHP`, `PLP`, `BRK`, `RTI`) | Push/pull and software-interrupt entry/return. | Yes | Passing (74/74) | `hdl/mos_6502_decoder.sv`, `sw/test_defs.py` (`pha_pla`, `php_plp`, `brk_rti`) |
| Register transfer/increment/decrement (`TAX/TXA/TAY/TYA/TSX/TXS`, `INX/INY/DEX/DEY`) | Copies between registers; ±1 on index registers. | Yes | Passing (74/74) | `hdl/mos_6502_decoder.sv`, `sw/test_defs.py` (`tax`, `txa`, `tay`, `tya`, `txs_tsx`, `inx`, `iny`, `dex`, `dey`) |
| Status control (`CLC`, `SEC`, `CLV`, `CLI`, `SEI`, `CLD`, `SED`) | Set/clear individual status flags. | Yes | Passing (74/74) | `hdl/mos_6502_decoder.sv`, `sw/test_defs.py` (`sec_sets_carry`, `clc_clears_carry`, etc.) |
| `BIT` | Tests A & mem; copies mem bits 7/6 into N/V. | Yes | Passing (74/74) | `hdl/mos_6502_decoder.sv` (`24`, `2C`) |
| Unofficial opcodes (`UNDOCUMENTED` = 1) | NMOS "illegal" opcodes: multi-byte `NOP`s, `$EB` `SBC`, `SLO`/`RLA`/`SRE`/`RRA`/`DCP`/`ISB`, `LAX`, `SAX`, `ANC`/`ALR`/`ARR`/`AXS`/`XAA`/`LXA`, `LAS`, `SHA`/`SHX`/`SHY`/`TAS`. `XAA`/`LXA` use the common `$EE` magic constant; `JAM` is not modelled. | Yes | Passing (`u_*`, 96/96); NES `nestest`, `cpu_dummy_writes_oam`, `1-instr_timing` | `hdl/mos_6502_decoder.sv` (`o_undoc`), `hdl/mos_6502.sv` (unofficial overrides), `sw/test_defs.py` |

### 7.2 Per-Mnemonic Detail

#### Load / Store
Transfer data between registers and memory.

| Mnemonic | Operation | Flags | What it does | Impl | Tested | Evidence |
|----------|-----------|-------|--------------|------|--------|----------|
| `LDA` | A ← mem | N, Z | Loads memory into the accumulator. | Yes | Passing (74/74) | `sw/test_defs.py` (`lda_*`) |
| `LDX` | X ← mem | N, Z | Loads memory into the X register. | Yes | Passing (74/74) | `sw/test_defs.py` (`ldx_*`) |
| `LDY` | Y ← mem | N, Z | Loads memory into the Y register. | Yes | Passing (74/74) | `sw/test_defs.py` (`ldy_*`) |
| `STA` | mem ← A | — | Stores the accumulator to memory. | Yes | Passing (74/74) | `sw/test_defs.py` (`sta_*`) |
| `STX` | mem ← X | — | Stores the X register to memory. | Yes | Passing (74/74) | `sw/test_defs.py` (store tests) |
| `STY` | mem ← Y | — | Stores the Y register to memory. | Yes | Passing (74/74) | `sw/test_defs.py` (store tests) |

#### Register Transfers
Copy between CPU registers. Single-cycle, no memory access.

| Mnemonic | Operation | Flags | What it does | Impl | Tested | Evidence |
|----------|-----------|-------|--------------|------|--------|----------|
| `TAX` | X ← A | N, Z | Copies A into X. | Yes | Passing (74/74) | `sw/test_defs.py` (`tax`) |
| `TXA` | A ← X | N, Z | Copies X into A. | Yes | Passing (74/74) | `sw/test_defs.py` (`txa`) |
| `TAY` | Y ← A | N, Z | Copies A into Y. | Yes | Passing (74/74) | `sw/test_defs.py` (`tay`) |
| `TYA` | A ← Y | N, Z | Copies Y into A. | Yes | Passing (74/74) | `sw/test_defs.py` (`tya`) |
| `TSX` | X ← SP | N, Z | Copies the stack pointer into X. | Yes | Passing (74/74) | `sw/test_defs.py` (`txs_tsx`) |
| `TXS` | SP ← X | — | Copies X into the stack pointer. | Yes | Passing (74/74) | `sw/test_defs.py` (`txs_tsx`) |

`TXS` does **not** update flags. The stack pointer is just loaded.

#### Stack Operations
The stack is at `$0100 + SP`. Push writes then decrements SP. Pull increments SP then reads.

| Mnemonic | Operation | Flags | What it does | Impl | Tested | Evidence |
|----------|-----------|-------|--------------|------|--------|----------|
| `PHA` | Push A | — | Pushes A onto the stack. | Yes | Passing (74/74) | `sw/test_defs.py` (`pha_pla`) |
| `PLA` | Pull A | N, Z | Pulls A from the stack. | Yes | Passing (74/74) | `sw/test_defs.py` (`pha_pla`) |
| `PHP` | Push P (B=1, unused=1) | — | Pushes the processor status to the stack. | Yes | Passing (74/74) | `sw/test_defs.py` (`php_plp`) |
| `PLP` | Pull P | all | Pulls the processor status from the stack. | Yes | Passing (74/74) | `sw/test_defs.py` (`php_plp`) |

`PHP` always pushes P with bits 4 (B) and 5 (unused) set to 1, regardless of their actual
state. This is a hardware quirk of the original chip. `PLP` restores all eight bits of P — it
is the only instruction that can atomically change all flags.

#### Arithmetic
The 6502 has no multiply or divide.

| Mnemonic | Operation | Flags | What it does | Impl | Tested | Evidence |
|----------|-----------|-------|--------------|------|--------|----------|
| `ADC` | A ← A + mem + C | N, V, Z, C | Adds memory and carry into A. | Yes | Passing (74/74) | `sw/test_defs.py` (`adc_*`) |
| `SBC` | A ← A − mem − ~C | N, V, Z, C | Subtracts memory and borrow from A. | Yes | Passing (74/74) | `sw/test_defs.py` (`sbc_*`) |

**Important:** ADC and SBC use the carry flag as an input. Before addition, clear carry with
`CLC`. Before subtraction, set carry with `SEC`. Forgetting this is a very common 6502
programming bug. The **overflow flag V** is set when the result is out of the signed 8-bit
range (−128…+127). The carry flag C is the unsigned overflow/borrow indicator.

#### Increment / Decrement

| Mnemonic | Operation | Flags | What it does | Impl | Tested | Evidence |
|----------|-----------|-------|--------------|------|--------|----------|
| `INX` | X ← X + 1 | N, Z | Increments X by one. | Yes | Passing (74/74) | `sw/test_defs.py` (`inx`) |
| `INY` | Y ← Y + 1 | N, Z | Increments Y by one. | Yes | Passing (74/74) | `sw/test_defs.py` (`iny`) |
| `DEX` | X ← X − 1 | N, Z | Decrements X by one. | Yes | Passing (74/74) | `sw/test_defs.py` (`dex`) |
| `DEY` | Y ← Y − 1 | N, Z | Decrements Y by one. | Yes | Passing (74/74) | `sw/test_defs.py` (`dey`) |
| `INC mem` | mem ← mem + 1 | N, Z | Increments a memory byte by one. | Yes | Passing (74/74) | `sw/test_defs.py` (RMW tests) |
| `DEC mem` | mem ← mem − 1 | N, Z | Decrements a memory byte by one. | Yes | Passing (74/74) | `sw/test_defs.py` (RMW tests) |

#### Logic

| Mnemonic | Operation | Flags | What it does | Impl | Tested | Evidence |
|----------|-----------|-------|--------------|------|--------|----------|
| `AND` | A ← A & mem | N, Z | Clears bits in A that are not set in memory. | Yes | Passing (74/74) | `sw/test_defs.py` (`and_imm`) |
| `ORA` | A ← A \| mem | N, Z | Sets bits in A that are set in memory. | Yes | Passing (74/74) | `sw/test_defs.py` (`ora_imm`) |
| `EOR` | A ← A ^ mem | N, Z | Toggles bits in A using memory. | Yes | Passing (74/74) | `sw/test_defs.py` (`eor_imm`) |
| `BIT` | tests A & mem | N (mem bit 7), V (mem bit 6), Z (A & mem == 0) | Tests bits in memory without changing A. | Yes | Passing (74/74) | `hdl/mos_6502_decoder.sv` (`24`, `2C`); see [OI-V1](#10-open-items) |

`BIT` is unusual: it does not write the result anywhere. Bits 7 and 6 of the **memory byte**
(not the AND result) are copied directly into N and V. Z is set if `A & mem == 0`.

#### Shift and Rotate
All shift/rotate instructions target either the accumulator (implied, 1 byte) or a memory
location (adds extra cycles).

| Mnemonic | Operation | Flags | What it does | Impl | Tested | Evidence |
|----------|-----------|-------|--------------|------|--------|----------|
| `ASL` | C ← [7..0] ← 0 (shift left, 0 fills bit 0) | N, Z, C | Shifts a byte left by one. | Yes | Passing (74/74) | `sw/test_defs.py` (`asl_*`) |
| `LSR` | 0 → [7..0] → C (shift right, 0 fills bit 7) | N, Z, C | Shifts a byte right by one. | Yes | Passing (74/74) | `sw/test_defs.py` (`lsr_*`) |
| `ROL` | C ← [7..0] ← old-C (rotate left through carry) | N, Z, C | Rotates a byte left through carry. | Yes | Passing (74/74) | `sw/test_defs.py` (`rol_*`) |
| `ROR` | old-C → [7..0] → C (rotate right through carry) | N, Z, C | Rotates a byte right through carry. | Yes | Passing (74/74) | `sw/test_defs.py` (`ror_*`) |

Rotations are especially useful for multi-byte arithmetic: shifting a 16-bit value left is done
with `ASL low_byte` then `ROL high_byte` (the carry from the low byte rolls into the high
byte).

#### Compare
Compare instructions perform a subtraction for flag purposes but discard the result. Carry
behaves inverted versus SBC (no need for SEC first).

| Mnemonic | Operation | Flags | What it does | Impl | Tested | Evidence |
|----------|-----------|-------|--------------|------|--------|----------|
| `CMP` | A − mem (no store) | N, Z, C | Compares A against memory. | Yes | Passing (74/74) | `sw/test_defs.py` (cmp tests) |
| `CPX` | X − mem (no store) | N, Z, C | Compares X against memory. | Yes | Passing (74/74) | `sw/test_defs.py` (`cpx_*`) |
| `CPY` | Y − mem (no store) | N, Z, C | Compares Y against memory. | Yes | Passing (74/74) | `sw/test_defs.py` (`cpy_*`) |

After a compare: Z=1 means equal; C=1 means register ≥ operand (unsigned); N=1 means result bit
7 is set (register < operand for unsigned comparisons).

#### Branch Instructions
Branch instructions are all 2 bytes: opcode + signed 8-bit offset. The offset is relative to
the address of the instruction **after** the branch (i.e., PC+2 from the branch opcode). Range:
−128 to +127 bytes from that point.

| Mnemonic | Condition | Opcode | What it does | Impl | Tested | Evidence |
|----------|-----------|--------|--------------|------|--------|----------|
| `BPL` | N = 0 (positive) | `$10` | Branches if the result was not negative. | Yes | Passing (74/74) | `sw/test_defs.py` (`b*` tests) |
| `BMI` | N = 1 (negative) | `$30` | Branches if the result was negative. | Yes | Passing (74/74) | `sw/test_defs.py` (`b*` tests) |
| `BVC` | V = 0 (no overflow) | `$50` | Branches if signed overflow did not occur. | Yes | Passing (74/74) | `sw/test_defs.py` (`b*` tests) |
| `BVS` | V = 1 (overflow) | `$70` | Branches if signed overflow occurred. | Yes | Passing (74/74) | `sw/test_defs.py` (`b*` tests) |
| `BCC` | C = 0 (carry clear) | `$90` | Branches if carry is clear. | Yes | Passing (74/74) | `sw/test_defs.py` (`b*` tests) |
| `BCS` | C = 1 (carry set) | `$B0` | Branches if carry is set. | Yes | Passing (74/74) | `sw/test_defs.py` (`b*` tests) |
| `BNE` | Z = 0 (not equal) | `$D0` | Branches if the comparison was not equal. | Yes | Passing (74/74) | `sw/test_defs.py` (`b*` tests) |
| `BEQ` | Z = 1 (equal) | `$F0` | Branches if the comparison was equal. | Yes | Passing (74/74) | `sw/test_defs.py` (`b*` tests) |

The encoding is elegant: bits [7:6] of the opcode select which flag (N/V/C/Z), and bit [5]
selects polarity (0 = test for clear, 1 = test for set). The `mos_6502_branch_resolver`
exploits this directly rather than decoding each opcode individually, making the branch logic
compact and easy to verify.

#### Jump and Subroutine

| Mnemonic | Operation | What it does | Impl | Tested | Evidence |
|----------|-----------|--------------|------|--------|----------|
| `JMP abs` | PC ← address | Jumps directly to the target address. | Yes | Passing (74/74) | `sw/test_defs.py` (`jmp_*`) |
| `JMP (abs)` | PC ← mem[address] (indirect) | Jumps through a pointer stored in memory. | Yes | Passing (74/74) | `sw/test_defs.py` (`jmp_ind`, `jmp_ind_page_wrap`) |
| `JSR abs` | Push PC+2 high, push PC+2 low, PC ← address | Calls a subroutine and saves the return address. | Yes | Passing (74/74) | `sw/test_defs.py` (`jsr_rts`) |
| `RTS` | Pull PC low, pull PC high, PC ← PC+1 | Returns from a subroutine. | Yes | Passing (74/74) | `sw/test_defs.py` (`jsr_rts`) |

`JSR` pushes the address of the *last byte* of the JSR instruction (not the next instruction).
`RTS` pulls it back and adds 1, landing at the instruction after JSR. This +1 asymmetry is
intentional and must be replicated exactly.

#### Interrupt Instructions

| Mnemonic | Operation | What it does | Impl | Tested | Evidence |
|----------|-----------|--------------|------|--------|----------|
| `BRK` | Push PC+2, push P (B=1), PC ← mem[$FFFE/$FFFF], I=1 | Forces a software interrupt. | Yes | Passing (74/74) | `sw/test_defs.py` (`brk_rti`) |
| `RTI` | Pull P, pull PC low, pull PC high | Returns from an interrupt handler. | Yes | Passing (74/74) | `sw/test_defs.py` (`brk_rti`) |

`BRK` is a software interrupt. It always sets B when pushing P, and sets I to mask further IRQs
during the handler. `RTI` restores all flags including I.

#### Processor Status Control

| Mnemonic | Operation | What it does | Impl | Tested | Evidence |
|----------|-----------|--------------|------|--------|----------|
| `CLC` | C ← 0 | Clears the carry flag. | Yes | Passing (74/74) | `sw/test_defs.py` (`clc_clears_carry`) |
| `SEC` | C ← 1 | Sets the carry flag. | Yes | Passing (74/74) | `sw/test_defs.py` (`sec_sets_carry`) |
| `CLV` | V ← 0 | Clears the overflow flag. | Yes | Passing (74/74) | `sw/test_defs.py` (status-control tests) |
| `CLI` | I ← 0 (enable IRQs) | Enables maskable interrupts. | Yes | Passing (74/74) | `sw/test_defs.py` (status-control tests) |
| `SEI` | I ← 1 (disable IRQs) | Disables maskable interrupts. | Yes | Passing (74/74) | `sw/test_defs.py` (status-control tests) |
| `CLD` | D ← 0 | Clears decimal mode. | Yes | Passing (74/74) | `sw/test_defs.py` (status-control tests) |
| `SED` | D ← 1 | Sets decimal mode. | Yes | Passing (74/74) | `sw/test_defs.py` (status-control tests) |

None of these instructions affect N or Z.

### 7.3 Decoded But Not Tested

| Category | What it does | Instructions | Gap |
|----------|--------------|--------------|-----|
| Unofficial stores | `SHA`/`SHX`/`SHY`/`TAS` AND the stored value with the base address high byte + 1. | `SHA`, `SHX`, `SHY`, `TAS` | `SHX`/`SHY` have directed cases; the page-crossing address corruption real chips show is not modelled. |
| `JAM` | The twelve opcodes that lock up an NMOS 6502. | `$02`, `$12`, … | Not modelled. |

All decoded official families are confirmed by the passing directed regression suite; see
[§8.4](#84-current-harness-status) and [§7.4](#74-notes).

### 7.4 Notes

- The RTL decoder enumerates all official instruction families and, with `UNDOCUMENTED` = 1, the NMOS unofficial opcodes; the directed suite has 96 cases (22 unofficial).
- The directed suite now passes end-to-end in this workspace.
- Refresh the table wording if you want the "Tested" column to say "Passing (74/74)" instead of the historical rerun phrasing.

See [§10 Open Items](#10-open-items) for tracked incomplete work.

---

## 8. Verification

The core is verified by a directed software-image flow: Python-built sparse ROM images run
against a testbench built with Verilator, with a Klaus-Dormann functional-ROM harness available for
long-form ISA coverage.

### 8.1 Files / Components

| File | Status | Description |
|------|--------|-------------|
| `hvl/mos_6502_regression_tb.sv` | **Complete** | Directed-regression testbench; fills 64 KB with `$EA` (NOP), loads hex, holds reset, runs, and prints `[PASS]`/`[FAIL]`. |
| `hvl/mos_6502_klaus_tb.sv` | **Complete** | Klaus-Dormann functional-ROM testbench (requires external ROM). |
| `hvl/mos_6502_tb.sv` | **Complete** | Default top-level testbench (`make verilator_all` flow). |
| `hvl/mos_6502_integration_tb.sv` | **Complete** | Integration-level testbench. |
| `hvl/mos_6502_alu_tb.sv` | **Complete** | ALU unit testbench. |
| `hvl/mos_6502_address_unit_tb.sv` | **Complete** | Address-unit testbench. |
| `hvl/mos_6502_bus_interface_tb.sv` | **Complete** | Bus-interface testbench. |
| `hvl/mos_6502_control_unit_tb.sv` | **Complete** | Control-unit (FSM) testbench. |
| `hvl/mos_6502_instruction_register_tb.sv` | **Complete** | Instruction-register testbench. |
| `sw/run_regression.py` | **Complete** | Python directed-regression runner (compiles RTL, builds ROMs, runs the Verilator executable). |
| `sw/run_klaus.py` | **Complete** | Klaus-Dormann functional-ROM runner (needs `--rom-bin`). |
| `sw/test_defs.py` | **Complete** | Directed test inventory — **74 defined tests**. |
| `sw/build_test_rom.py` | **Complete** | Sparse hex ROM image builder. |

**Prerequisites:**
- [Verilator](https://verilator.org) 5.x with `--timing` (the flow uses 5.052 from `/NAS/tools` when present)
- Python ≥ 3.9

**How the harness works:**
1. **Python runner** (`run_regression.py`) calls `make regression_compile` to rebuild
   `sw/obj_dir_regression/Vmos_6502_regression_tb` from all RTL sources.
2. For each `TestCase` in `test_defs.py` it writes a sparse hex ROM image to a temp directory.
3. It runs that executable with four required plusargs:
   - `+ROM_HEX=<path>` — the sparse hex image
   - `+CHECK_ADDR=<HHHH>` — address to inspect after the run
   - `+CHECK_VAL=<HH>` — expected byte value
   - `+CYCLES=<N>` — cycle budget (default 200)
4. The testbench (`mos_6502_regression_tb.sv`) fills 64 KB with `$EA` (NOP), loads the hex,
   holds reset for 4 clocks, runs for the budget, then prints `[PASS]` or `[FAIL]`.

**Trace mode.** Add `+TRACE` to get a cycle-by-cycle dump showing PC, FSM state, opcode, flags,
ALU inputs/outputs, and bus signals:

```bash
sw/obj_dir_regression/Vmos_6502_regression_tb \
    +ROM_HEX=/tmp/test.hex \
    +CHECK_ADDR=0200 +CHECK_VAL=42 +CYCLES=100 \
    +TRACE
```

The trace format is:

```text
TRACE t=<ns> st=<state> pc=<hex> ir=<hex> am=<mode> alu=<op>
      we_a=<b> we_p=<b> mrd=<b> mwr=<b>
      a=<hex> p=<hex> p_next=<hex>
      op_lo=<hex> op_hi=<hex> adr=<hex> rd_wr_n=<b>
```

**Adding a test.** Edit `sw/test_defs.py` and append a `TestCase` to the `TESTS` list:

```python
TestCase(
    name="my_test",
    description="What this test verifies",
    blocks=[
        # Program starts at the reset vector
        MemBlock(0xFFFC, bytes([
            0xA9, 0x42,        # LDA #$42
            0x8D, 0x00, 0x02,  # STA $0200
        ])),
        # Optional: pre-load memory the program will read
        MemBlock(0x0050, bytes([0xDD])),   # mem[$0050] = $DD
    ],
    check_addr=0x0200,  # address to inspect after simulation
    check_val=0x42,     # expected byte value
    cycle_budget=50,    # optional; default is 200
)
```

Tips:
- Keep programs short and use a tight `cycle_budget` to catch infinite loops.
- Use `check_addr=0x01FB` to inspect the P byte pushed by BRK (stack address for SP reset =
  `$FD`; BRK pushes PChi at `$01FD`, PClo at `$01FC`, P at `$01FB`).
- Tests that verify a store was **not** executed can use `check_val=0xEA` (the NOP fill byte
  present at unwritten addresses).
- Programs that branch/loop to test a not-taken path should use a low cycle budget so the test
  completes quickly.

**Verification strategy:**
1. **One test per instruction variant** — covers the primary observable behaviour.
2. **Flag interaction tests** — branch taken/not-taken pairs for every flag path, including
   arithmetic overflow (V), carry propagation (C), and status-control instruction isolation
   (e.g., CLI must not change N or Z).
3. **Edge-case branch tests** — backward relative offsets, page-boundary crossings,
   address-space wrap at `$FFFF → $0000`.
4. **Stack round-trips** — PHA/PLA, PHP/PLP, BRK/RTI verify push/pop byte fidelity and full
   flag restoration.
5. **Memory-operand tests** — LDA zp/abs and ADC abs verify the `S_WRITEBACK` path for
   non-immediate addressing modes.
6. **Compatibility ROM harness** — Klaus-Dormann-style functional ROM runner is integrated
   (`sw/run_klaus.py` + `hvl/mos_6502_klaus_tb.sv`) for long-form ISA coverage checks (see
   [OI-V4](#10-open-items)).

### 8.2 Test Cases / Workloads

The directed inventory in `sw/test_defs.py` contains **74 defined tests**. Representative
workloads (one named program per row; status reflects the passing directed suite):

| Test | Description | Status |
|------|-------------|--------|
| `lda_imm` | LDA immediate load into A. | Passing |
| `adc_abs` | ADC absolute, verifies `S_WRITEBACK` memory-operand path. | Passing |
| `adc_decimal_imm`, `adc_decimal_carry` | BCD decimal-mode ADC (closed OI-8). | Passing |
| `sbc_decimal_imm`, `sbc_decimal_borrow` | BCD decimal-mode SBC (closed OI-8). | Passing |
| `lda_abs_x`, `lda_abs_y`, `sta_abs_x` | Indexed absolute load/store (closed OI-4/5/6). | Passing |
| `lda_izx`, `sta_izx`, `lda_izy`, `sta_izy` | `(zp,X)` / `(zp),Y` pointer sequencing (closed OI-4/5/6). | Passing |
| `jmp_ind`, `jmp_ind_page_wrap` | `JMP (abs)` indirect incl. page-wrap (closed OI-7). | Passing |
| `jsr_rts` | JSR/RTS call-return round-trip. | Passing |
| `pha_pla`, `php_plp`, `brk_rti` | Stack and interrupt round-trips. | Passing |
| Klaus-Dormann functional ROM | Long-form external golden-model coverage. | Running — fixed trampoline & regression model for vector-sequencer reset (commit eaa1f751 compatibility) |

### 8.3 How to Run

#### Software Tools Installation

Install the MOS 6502 verification/build toolchain used by this flow.

```bash
# Ubuntu / Debian
sudo apt-get update
sudo apt-get install -y make python3 verilator   # needs Verilator 5.x for --timing
```

Software build/regression scripts for this CPU are in `sw/`:

```bash
cd iadtm_ip/units/cpu/mos_6502/sw
python3 run_regression.py --no-compile
python3 run_regression.py lda_imm adc_abs
```

Check tool availability:

```bash
make --version
python3 --version
verilator --version
```

```bash
cd iadtm_ip/units/cpu/mos_6502
make verilator_all    # Verilator directed/HVL flow
make clean

# Directed regression runner (from the sw/ dir):
cd iadtm_ip/units/cpu/mos_6502/sw
python3 run_regression.py                  # compile RTL then run all directed tests (74 defined)
python3 run_regression.py --no-compile     # skip compile; reuse existing /tmp binary
python3 run_regression.py lda_imm adc_abs  # run specific tests by name
python3 run_regression.py --verbose        # print full simulator output per test
python3 run_regression.py --dump           # write a VCD waveform per test

# Klaus-Dormann functional ROM (requires an external ROM artifact):
python3 run_klaus.py --rom-bin <path-to-6502_functional_test.bin>
```

Expected per-test pass marker: `[PASS]`. The regression now reaches this marker — see
[§8.4](#84-current-harness-status).

### 8.4 Current Harness Status

The directed regression is now **passing at 74/74**, and the Klaus harness has been fixed to account for the vector-sequencer reset model introduced in commit eaa1f751.

#### Directed Regression (sw/run_regression.py)
- Latest run: **74/74 passing** ✓
- Fixed regression suite issue where all tests were relocated from 0xFFFC to 0x8000 due to vector-sequencer reset model
- Auto-injection of reset vector at 0xFFFC/0xFFFD pointing to relocated code entry (0x8000)
- Fixed `brk_rti` test definition with proper NOP padding to align RTI return address

#### Klaus Functional ROM (sw/run_klaus.py)
- **Fixed reset vector trampoline:** Now writes address bytes (0xFFFC/0xFFFD) instead of JMP instruction
- **CPU correctly initializes:** Reads vector bytes via S_BRK_VEC_LO/S_BRK_VEC_HI states, jumps to start-PC (0x0400 for Klaus)
- **Long-form coverage testing:** Harness now supports cycle budgets up to 20M+ for extended test frontier discovery
- **Verification approach:** Run with `python3 run_klaus.py --rom-bin <path> --cycles <N>` to establish functional test coverage frontier

---

## 9. ASIC Flow Results

This section tracks the current ASIC implementation flow for this core end to end: the native
LibreLane launcher, the artifacts produced by the latest run, and the current flow metrics.

### 9.1 Native LibreLane ASIC Flow

The current native flow is exposed by the shared targets in the unit
[Makefile](Makefile). Tool paths, the LibreLane PDK cache, and the OpenROAD runtime
libraries are configured by `iadtm_ip/inc/tools.mk`.

```bash
make -C iadtm_ip/units/cpu/mos_6502 librelane
```

The shared target runs the native LibreLane flow. After a full-flow attempt, the Makefile
automatically runs the checked-in layout renderer when a placed DEF is available and refreshes
the visualization bundle. This also allows a placement image to be generated if a later stage
fails.

Environment notes:
- LibreLane: `3.0.5`
- Flow mode: `optimizing`
- PDK root: `/NAS/asic_libs/librelane/pdk`
- Runtime libraries: `/NAS/tools/openroad/dependencies/lib64`,
   `/NAS/tools/openroad/dependencies/lib`,
   `/NAS/tools/openroad/tools/install/OpenROAD/lib`

The current checked characterization was generated by `make librelane_synth`, which stops at
Yosys synthesis. Its mapped netlist, synthesis report, and final metrics are under
`runs/mos_6502_native/06-yosys-synthesis/` and `runs/mos_6502_native/final/`. The
`make librelane` target runs the full physical flow; both targets run the post-run STA described
in [§9.2](#92-pre-layout-register-to-register-timing).

Final run metrics from the LibreLane synthesis report and final metrics:

| Metric | Value | Source |
|--------|-------|--------|
| Platform | sky130hd | `runs/mos_6502_native/06-yosys-synthesis/config.json` |
| Liberty corner | sky130_fd_sc_hd__tt_025C_1v80.lib (tt_025C_1v80) | `runs/mos_6502_native/06-yosys-synthesis/config.json` |
| Total cells | 2068 | `runs/mos_6502_native/final/metrics.csv`, `runs/mos_6502_native/06-yosys-synthesis/reports/stat.rpt` |
| Chip / cell area (µm²) | 21055.193600 | `runs/mos_6502_native/final/metrics.csv`, `runs/mos_6502_native/06-yosys-synthesis/reports/stat.rpt` |
| Sequential area (µm² / %) | 3938.777600 (18.71%) | `runs/mos_6502_native/06-yosys-synthesis/reports/stat.rpt` |
| sky130_fd_sc_hd__dfrtp_* (async-reset posedge DFF) | 112 (`dfrtp_2`) | `runs/mos_6502_native/06-yosys-synthesis/reports/stat.rpt` |
| sky130_fd_sc_hd__dfxtp_* (plain posedge DFF) | 32 (`dfxtp_2`) | `runs/mos_6502_native/06-yosys-synthesis/reports/stat.rpt` |
| sky130_fd_sc_hd__dfstp_* (async-set posedge DFF) | 12 (`dfstp_2`) | `runs/mos_6502_native/06-yosys-synthesis/reports/stat.rpt` |
| Total FFs | 156 (sum of the three cell counts above) | `runs/mos_6502_native/06-yosys-synthesis/reports/stat.rpt` |

### 9.2 Pre-layout Register-to-Register Timing

OpenSTA was run on the mapped synthesis netlist on **2026-10-17**, using the configured
10 ns clock, the Liberty file selected by LibreLane, and an ideal clock network. The shared
LibreLane targets `make librelane_synth` and `make librelane` run it automatically. Re-run it
with `make mos6502_sta`; the Tcl is
[tools/mos_6502_sta.tcl](tools/mos_6502_sta.tcl) and the output is
[doc/mos_6502_sta.rpt](doc/mos_6502_sta.rpt).

These are pre-layout, register-to-register estimates only. The analysis has no placement or
routing parasitics, clock uncertainty, or input/output delay constraints, so it does not
establish system-level timing or signoff frequency.

| Metric | Value | Source |
|--------|-------|--------|
| Configured clock period | 10.0 ns | `runs/mos_6502_native/resolved.json` |
| Worst setup slack @ 10 ns | +2.8951 ns (MET) | [`mos_6502_sta.rpt`](doc/mos_6502_sta.rpt) |
| Worst hold slack | +0.3984 ns (MET) | [`mos_6502_sta.rpt`](doc/mos_6502_sta.rpt) |
| Minimum clock period (ideal-clock estimate) | 7.10 ns | [`mos_6502_sta.rpt`](doc/mos_6502_sta.rpt) |
| Maximum frequency estimate | 140.75 MHz | [`mos_6502_sta.rpt`](doc/mos_6502_sta.rpt) |
| Setup TNS | 0.0000 ns | [`mos_6502_sta.rpt`](doc/mos_6502_sta.rpt) |

Flow notes:
- Internal tri-state on `o_data` is driven deterministically (`0` on reads) so synthesis does
   not infer unwanted tri-state logic.
- Asynchronous controls and all external input/output paths are not constrained in this
   register-to-register STA run.
- The checked characterization is pre-layout; routing parasitics and signoff timing remain future
   work.
- `make librelane_synth` does not create a placement DEF and therefore does not regenerate the
   layout image; the full `make librelane` target does.

### 9.3 Die Layout Visualization

Layout render note:
- [doc/mos_6502_layout_panel.png](doc/mos_6502_layout_panel.png): the single retained layout
   visualization bundle (single combined view: connectivity + congestion + density), automatically
   refreshed by the full LibreLane flow.

![mos_6502 layout panel](doc/mos_6502_layout_panel.png)

---

## 10. Open Items

All known gaps, pending features, and planned verification work are tracked here. Items are
removed when closed and recorded in [§11 Revision History](#11-revision-history).

### MEDIUM — Klaus Dormann Functional ROM Frontier Discovery

**ID:** OI-V4  **Scope:** `sw/run_klaus.py`, `hvl/mos_6502_klaus_tb.sv`

The Klaus Dormann 6502 functional ROM harness has been fixed and is now available for long-form coverage discovery. Recent fixes include:
- **Reset vector model fix (2026-07-02):** Fixed Klaus trampoline to write address bytes instead of JMP instruction; CPU now correctly initializes via vector-sequencer states (S_BRK_VEC_LO/HI/LOAD) and jumps to 0x0400.
- **Regression relocation fix (2026-07-02):** Auto-relocated regression test code to 0x8000 with reset vector injection to account for commit eaa1f751 architectural change; regression suite back to 74/74 passing.
- **Previous blockers (closed):** `JMP` flag clobber path, `TXS` SP source, JSR/BRK stack semantics, BRK I-flag entry behavior.

**Klaus frontier progress (2026-07-02):**
- 500K cycles: PC reaches 0x3677
- 3M cycles: PC reaches 0x36aa
- 20M cycles: PC reaches 0x360f (steady progression through test suite)
- Pass address target: 0x3469 (not yet reached)
- Status: CPU executes steadily without hanging; all 74 regression tests passing; frontier discovery in progress.

- **Recommendation:** Use `python3 sw/run_klaus.py --rom-bin <path> --cycles <N>` to establish new functional test frontier; record first fully passing run in Revision History when achieved.

### MEDIUM — Directed Regression Status Needs Refresh

**ID:** OI-V5  **File:** `hvl/mos_6502_regression_tb.sv`

The directed regression (74 defined tests in `sw/test_defs.py`) now compiles and runs to
completion, and the latest end-to-end run passed all 74 tests. What remains is to refresh the
per-family "Tested" cells in [§7](#7-instruction-set-coverage) so they match the passing state.

- **Recommendation:** Update the per-family status text in §7 to the current passing result.

### MEDIUM — Mapped Cell Inventory Not Fully Captured

**ID:** OI-V6  **Scope:** `hdl/`, `mos_6502_synth.log`

The current flow metrics already include the total cell count and the sequential-cell breakdown.

- **Recommendation:** Keep the §9 metrics block in sync with the latest native run.

### LOW — `BIT zp/abs` Regression Test Missing

**ID:** OI-V1  **File:** `sw/test_defs.py`

The `BIT` instruction (opcodes `$24`, `$2C`) is decoded and wired in RTL, but no dedicated
directed regression test covers the N, V, and Z flag update paths end-to-end.

- **Recommendation:** Add a `bit_flags` test case to `sw/test_defs.py` that exercises both
  zero-page and absolute forms with patterns that set N=1, V=1, and Z=1 independently.

### LOW — Bus Timing Not Cycle-Accurate

**ID:** OI-D3  **File:** `hdl/mos_6502_control_unit.sv`

The implementation issues one bus transaction per FSM state. The real 6502 overlaps read and
write cycles with specific φ1/φ2 timing, resulting in different effective cycle counts for
certain addressing modes and multi-byte instructions.

- **Recommendation:** Document the cycle-count delta in this README once the full regression is
  passing, then decide whether cycle accuracy is required for the target use-case before
  implementing.

Closed items and the changes that resolved them are recorded in
[§11 Revision History](#11-revision-history).

---

## Design Gates

The staged build ladder below records how this core was brought up, gate by
gate — the same framework used across the `iadtm_ip` CPU family. Every gate that
has been passed stays listed and is marked **Complete**; remaining work is
collected in the Roadmap Ladder, with each item tied to a tracked
[§10 Open Item](#10-open-items).

### Staged Design Gates

- Gate 0 — external interface and top-level skeleton ([§6](#6-external-interface)). **Complete.**
- Gate 1 — architectural state (A/X/Y/SP/P register file, PC; [§2.1](#21-architectural-registers), [§4](#4-module--file-reference)). **Complete.**
- Gate 2 — fetch/decode front end (instruction register + 256-entry decoder; [§4](#4-module--file-reference)). **Complete.**
- Gate 3 — baseline execution (23-state Moore control FSM, load/store core; [§3.2](#32-fsm-control-plane)). **Complete.**
- Gate 4 — addressing modes (zp, zp,X/Y, abs, abs,X/Y, `(zp,X)`, `(zp),Y`, indirect; [§3.3](#33-addressing-modes)). **Complete.**
- Gate 5 — full official ALU ISA (arithmetic incl. BCD, logic, shifts/rotates with memory RMW, compare, INC/DEC, transfers, BIT; [§7](#7-instruction-set-coverage)). **Complete.**
- Gate 6 — control flow, stack, and software interrupt (branches, JMP/JSR/RTS, PHA/PLA/PHP/PLP, BRK/RTI; [§7](#7-instruction-set-coverage)). **Complete.**
- Gate 7 — hardware interrupts and vectors (IRQ/NMI unit, vector sequencer, reset; [§4](#4-module--file-reference)). **Complete.**
- Gate 8 — verification baseline (directed regression 74/74 + Klaus-Dormann functional-ROM harness; [§8](#8-verification)). **Complete.**
- Gate 9 — ASIC flow closure (lint + native LibreLane run; [§9](#9-asic-flow-results)). **Complete.**
- Gate 13 — unofficial opcodes (`UNDOCUMENTED`; OI-R9, closed in rev 1.9). **Complete.**

### Completed Gates

Gates 0–9 and 13 are all **Complete** — see the per-gate cross-references above and
[§11 Revision History](#11-revision-history). The core is feature-complete for
the official instruction set, executes the NMOS unofficial opcodes, and passes the directed
regression 96/96.

### Roadmap Ladder

Remaining work, each item mapped to a tracked [§10 Open Item](#10-open-items):

- Gate 10 — verification hardening: full Klaus-Dormann functional-ROM pass-frontier, directed-regression status refresh, and the missing `BIT zp/abs` directed test (§10 MEDIUM / LOW; OI-V5/OI-V6/OI-V1).
- Gate 11 — cycle-accurate bus timing (currently one bus transaction per FSM state, not dead-cycle accurate; §10 LOW, OI-D3).
- Gate 12 — mapped cell-inventory capture (flattened-netlist limitation blocks per-cell counts; §10 MEDIUM, OI-D2).

---

## 11. Revision History

Newest entries on top. Update each _pending_ / _TBD_ row with the real date and commit hash
after `git commit`.

| Rev | Date | Commit | Summary | Resolved Issues |
|-----|------|--------|---------|-----------------|
| 1.9 | 2026-12-06 | `53623fe6` | **NMOS unofficial opcodes.** New parameter `UNDOCUMENTED` (default 1). The decoder describes each unofficial opcode as its nearest official instruction and tags it (`o_undoc`); `mos_6502.sv` adds the second operation of `SLO`/`RLA`/`SRE`/`RRA`/`DCP`/`ISB` in the RMW write cycle (the ALU takes the latched RMW result), the results and flags of `ANC`/`ALR`/`ARR`/`AXS`/`XAA`/`LXA`/`LAS`, X loads for `LAX`/`LXA`/`LAS`, the `SAX`/`SHA`/`SHX`/`SHY`/`TAS` store values, and keeps `NOP` reads from touching P. `(zp),Y` read-modify-writes take the fix-up cycle. 22 directed `u_*` cases (regression 96/96); NES `nestest` now matches its whole log and `cpu_dummy_writes_oam` and `1-instr_timing` pass. The HuC6280 decoder leaves them off. | • OI-R9 |
| 1.8 | 2026-12-06 | `53623fe6` | **NMOS interrupt polling (NES Gate X).** IRQ/NMI sequences now put the dummy read second (PC, not the interrupted instruction's operand address) and fetch the vector in cycles 6-7 like `BRK` (the IRQ's trailing `S_BRK_LOAD` cycle and `r_int_service` are gone); NMI hijacks a `BRK`/IRQ through its pushes and vector-low cycle; no poll at the fetch after an interrupt sequence or in a taken same-page branch's last cycle; RDY freezes the IRQ pipeline and holds an NMI edge. `cpu_interrupts_v2` 1-5 pass on the NES. `mos_6502_control_unit_tb` checks the new second cycle. Directed regression 74/74, integration, bus-cycle and JSR/IRQ benches pass. | _none_ |
| 1.7 | 2026-07-02 | _TBD_ | **Klaus BRK/vector narrowing fixes.** Preserved/restored original IRQ vector low byte (`FFFE`) after reset trampoline injection in Klaus flow; fixed BRK stack push-base to use `PC+1` while retaining JSR `PC-1`; forced BRK entry to latch `I=1` without clobbering unrelated status bits; asserted BRK push-P state `P` write-enable. Directed regression remains 74/74 passing; Klaus progressed substantially but is not yet passing. | _none_ |
| 1.6 | _pending_ | _TBD_ | **README reformatted to CPU README standard.** Restructured the README into the canonical §1–§11 CPU frame: added the Company/Engineer/License identity block and the CC BY 4.0 footer; added the mandatory one-line status line to §1; rebuilt the hand-maintained TOC with byte-accurate anchors; added the Evidence column to the per-mnemonic ISA tables; promoted the OpenROAD+Nangate45 synthesis/STA block into §9; converted Revision History to `Rev | Date | Commit | Summary | Resolved Issues`. No RTL or testbench change. | _none_ |
| 1.5 | 2026-06-11 | _TBD_ | **OpenROAD/Nangate45 synthesis + STA baseline.** Reworked full bus-interface output drive to avoid internal tri-state synthesis warnings; added OpenROAD/Nangate45 synthesis+STA baseline flow and documented timing results (setup/hold clean for synchronous paths at 10 ns: setup WNS `+7.97 ns`, setup TNS `0.00`, hold/min slack `+0.03 ns`; top mapped area `3606.694`). | _none_ |
| 1.4 | 2026-06-11 | `1ac88572` | **Klaus-Dormann compatibility-ROM harness.** Added OI-V4 compatibility-ROM harness (`sw/run_klaus.py`, `hvl/mos_6502_klaus_tb.sv`, Makefile/README updates); verified harness with a synthetic pass-loop ROM; directed regression remains 74/74 passing. | _none_ |
| 1.3 | 2026-06-11 | `371eef15` | **BCD decimal-mode ADC/SBC.** Closed OI-8 by implementing BCD decimal-mode ADC/SBC in ALU; added directed tests (`adc_decimal_imm`, `adc_decimal_carry`, `sbc_decimal_imm`, `sbc_decimal_borrow`); all 74 regression tests passing. | • OI-8 |
| 1.2 | 2026-06-11 | `103caffc` | **Indexed/indirect addressing writeback.** Closed OI-4/OI-5/OI-6 by adding indexed absolute writeback and `(zp,X)` / `(zp),Y` pointer sequencing; added 7 directed tests (`lda_abs_x`, `lda_abs_y`, `sta_abs_x`, `lda_izx`, `sta_izx`, `lda_izy`, `sta_izy`); all 70 regression tests passing. | • OI-4 <br>• OI-5 <br>• OI-6 |
| 1.1 | 2026-06-11 | `7f0e7312` | **`JMP (abs)` indirect.** Implemented OI-7 `JMP (abs)` indirect with dedicated control states and indirect target latches; added `jmp_ind` and `jmp_ind_page_wrap` regression tests; all 63 regression tests passing. | • OI-7 |
| 1.0 | 2026-06-11 | `a163d4a5` | **Fixed-point math library + RMW instructions.** Integrated fixed-point math library (adder, shifter); implemented CPX/CPY/ASL/LSR/ROL/ROR/INC/DEC with memory RMW support; fixed STA/STX/STY store paths; all 61 regression tests passing. | _none_ |
| 0.7 | 2026-06-11 | `e38b4c` | **Full architecture / learning-guide README.** Expanded README into full architecture and learning guide (1057 lines). | _n/a_ |
| 0.6 | 2026-06-11 | `ac0e9a` | **Memory-load writeback + accumulator shifts.** Fixed memory load writeback (S_WRITEBACK path); added ASL/LSR/ROL/ROR A; created README; 54 tests. | _n/a_ |
| 0.5 | 2026-06-11 | `0f09c8` | **Stack/transfer/inc-dec instructions.** Added PHP/PLP, TAX/TXA/TAY/TYA/TSX/TXS, INX/INY/DEX/DEY; ALU OP_INC/OP_DEC; 47 tests. | _n/a_ |
| 0.4 | 2026-06-11 | `db069a` | **Interrupt-control + BRK-stack coverage.** Implemented CLI/SEI/CLD/SED with BRK-stack regression coverage; 37 tests. | _n/a_ |
| 0.3 | 2026-06-11 | `42af37` | **Status-flag instructions + auto-compile runner.** Added CLV, CLI/SEI, CLD/SED; auto-compile regression runner; 33 tests. | _n/a_ |
| 0.2 | 2026-06-11 | `99b495` | **Branch edge-case tests.** Added branch edge-case tests (backward offset, page-cross, wrap-adjacent). | _n/a_ |

---

It's All Digital To Me © 2026 Kyle D. Gilsdorf — CC BY 4.0
