# MOS 6502 CPU Core

A behavioural, synthesisable MOS 6502-compatible CPU core written in SystemVerilog.

This document is written for engineers who want to understand not just *what* this
design does but *why* it is built the way it is, and how the original MOS 6502
hardware concepts map into RTL.  Start at §1 for background, jump to §4 if you
already know the 6502 and just want the RTL details.

---

## Table of Contents

1. [Background — What is the MOS 6502?](#1-background)
2. [Programmer's Model](#2-programmers-model)
3. [Memory Map and Bus Protocol](#3-memory-map-and-bus-protocol)
4. [Addressing Modes](#4-addressing-modes)
5. [Instruction Set Overview](#5-instruction-set-overview)
6. [Processor Status Register in Depth](#6-processor-status-register-in-depth)
7. [Instruction Execution — Fetch/Decode/Execute](#7-instruction-execution)
8. [RTL Architecture](#8-rtl-architecture)
9. [Module Reference](#9-module-reference)
10. [Signal Reference](#10-signal-reference)
11. [Instruction Set Coverage](#11-instruction-set-coverage)
12. [Simulation and Verification](#12-simulation-and-verification)

---

## 1. Background

The MOS 6502, introduced in 1975, was one of the most influential 8-bit
microprocessors ever made. It powered the Apple II, the Commodore 64, the BBC
Micro, the Nintendo Entertainment System, and many others. Its success came from
two things: an extremely low price, and a clean, learnable instruction set.

Key characteristics of the original chip:
- 8-bit data bus, 16-bit address bus → 64 KB addressable memory
- 8-bit accumulator (A), two 8-bit index registers (X, Y), 8-bit stack pointer
- 8-bit processor status register (flags)
- Variable-length instructions: 1, 2, or 3 bytes
- NMOS technology, ~1 MHz typical clock
- Minimal internal registers — almost everything goes through memory or the accumulator

The 6502 uses a **memory-mapped architecture**: there is no separate I/O address
space. Peripheral devices, ROM, and RAM all sit in the same 64 KB address space.

---

## 2. Programmer's Model

The 6502 has six programmer-visible registers.

### Accumulator (A)
The primary arithmetic register. Almost all ALU operations use A as one input
and leave their result in A. 8 bits wide.

### Index Registers (X, Y)
Used to add offsets to base addresses. Also used as loop counters. Neither X
nor Y can be used directly as an arithmetic source the way A can — you must
transfer to/from A first. Each is 8 bits wide.

### Stack Pointer (SP)
Points to the current top of the hardware stack. The stack lives in page 1
(`$0100–$01FF`). SP holds only the low byte; the high byte is always `$01`.
The stack grows **downward**: pushing decrements SP, pulling increments it.
Resets to `$FD`.

### Program Counter (PC)
16-bit register holding the address of the next instruction byte to fetch.
Auto-incremented during fetch; explicitly loaded by jumps, branches, calls, and
interrupt vectors.

### Processor Status (P)
Eight flag bits recording the outcome of the last operation and CPU control
state. See §6 for full details.

---

## 3. Memory Map and Bus Protocol

```
$0000–$00FF   Page 0 — Zero Page (fast 1-byte addressing)
$0100–$01FF   Page 1 — Hardware Stack
$0200–$BFFF   General-purpose RAM / ROM / MMIO
$FFFA–$FFFB   NMI vector  (low, high)
$FFFC–$FFFD   RESET vector (low, high)
$FFFE–$FFFF   IRQ/BRK vector (low, high)
```

### Bus Signals

| Signal | Direction | Description |
|--------|-----------|-------------|
| `o_adr[15:0]` | Output | 16-bit address bus |
| `i_dat[7:0]`  | Input  | 8-bit read data bus |
| `o_dat[7:0]`  | Output | 8-bit write data bus |
| `o_rd_wr_n`   | Output | Low = write, High = read |
| `o_sync`      | Output | High during opcode fetch cycle |
| `i_irq_n`     | Input  | Active-low maskable interrupt request |
| `i_nmi_n`     | Input  | Active-low non-maskable interrupt |
| `i_ready_n`   | Input  | Wait-state insert (not yet implemented) |
| `i_so_n`      | Input  | Set overflow (not yet implemented) |
| `i_m2_ext`    | Input  | External M2 gate — equivalent to original phi2 |

### Reset Behaviour
On power-up or reset (`i_rstn` low), the PC register initialises directly to
`$FFFC`. This is the location of the **reset vector**. Program bytes are expected
to start at `$FFFC` in test ROMs (wrapping through `$0000` as needed).

In real hardware the CPU reads the two bytes at `$FFFC`/`$FFFD` as a vector
address and then jumps there. That vector-read fetch is skipped here; the program
starts executing from `$FFFC` directly.

---

## 4. Addressing Modes

An addressing mode determines **how the CPU finds the operand** for an
instruction. The 6502 has one of the richest addressing mode sets among 8-bit
CPUs.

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

### Why Zero-Page is special
Instructions that use zero-page addressing are **one byte shorter** than their
absolute equivalents and **one cycle faster** because only one address byte needs
to be fetched. Page-zero RAM (`$0000–$00FF`) is effectively a fast register
file for the 6502 programmer.

### How the address unit works in RTL
`mos_6502_address_unit` is purely combinational. It takes the current PC, register
values, and the two latched operand bytes, and outputs the effective address:

```
AM_IMP / AM_IMM  →  o_addr = i_pc            (operand comes from instruction stream)
AM_ZP            →  o_addr = {$00, op_lo}
AM_ZPX           →  o_addr = {$00, op_lo + X}
AM_ZPY           →  o_addr = {$00, op_lo + Y}
AM_IZX           →  o_addr = {$00, op_lo + X} (pointer-fetch location; full IZX not yet wired)
AM_IZY           →  o_addr = {$00, op_lo}      (pointer-fetch base; full IZY not yet wired)
AM_ABS           →  o_addr = {op_hi, op_lo}
```

---

## 5. Instruction Set Overview

The 6502 has 56 official mnemonics. Opcodes are 8 bits giving 256 possible
encodings; many are unofficial "illegal" opcodes not covered here.

### Load / Store
Transfer data between registers and memory.

| Mnemonic | Operation | Flags |
|----------|-----------|-------|
| `LDA` | A ← mem | N, Z |
| `LDX` | X ← mem | N, Z |
| `LDY` | Y ← mem | N, Z |
| `STA` | mem ← A | — |
| `STX` | mem ← X | — |
| `STY` | mem ← Y | — |

### Register Transfers
Copy between CPU registers. Single-cycle, no memory access.

| Mnemonic | Operation | Flags |
|----------|-----------|-------|
| `TAX` | X ← A | N, Z |
| `TXA` | A ← X | N, Z |
| `TAY` | Y ← A | N, Z |
| `TYA` | A ← Y | N, Z |
| `TSX` | X ← SP | N, Z |
| `TXS` | SP ← X | — |

`TXS` does **not** update flags. The stack pointer is just loaded.

### Stack Operations
The stack is at `$0100 + SP`. Push writes then decrements SP. Pull increments
SP then reads.

| Mnemonic | Operation | Flags |
|----------|-----------|-------|
| `PHA` | Push A | — |
| `PLA` | Pull A | N, Z |
| `PHP` | Push P (B=1, unused=1) | — |
| `PLP` | Pull P | all |

`PHP` always pushes P with bits 4 (B) and 5 (unused) set to 1, regardless of
their actual state. This is a hardware quirk of the original chip. `PLP` restores
all eight bits of P — it is the only instruction that can atomically change all
flags.

### Arithmetic
The 6502 has no multiply or divide.

| Mnemonic | Operation | Flags |
|----------|-----------|-------|
| `ADC` | A ← A + mem + C | N, V, Z, C |
| `SBC` | A ← A − mem − ~C | N, V, Z, C |

**Important**: ADC and SBC use the carry flag as an input. Before addition,
clear carry with `CLC`. Before subtraction, set carry with `SEC`. Forgetting
this is a very common 6502 programming bug.

The **overflow flag V** is set when the result is out of the signed 8-bit range
(−128…+127). The carry flag C is the unsigned overflow/borrow indicator.

### Increment / Decrement

| Mnemonic | Operation | Flags |
|----------|-----------|-------|
| `INX` | X ← X + 1 | N, Z |
| `INY` | Y ← Y + 1 | N, Z |
| `DEX` | X ← X − 1 | N, Z |
| `DEY` | Y ← Y − 1 | N, Z |
| `INC mem` | mem ← mem + 1 | N, Z |
| `DEC mem` | mem ← mem − 1 | N, Z |

### Logic

| Mnemonic | Operation | Flags |
|----------|-----------|-------|
| `AND` | A ← A & mem | N, Z |
| `ORA` | A ← A \| mem | N, Z |
| `EOR` | A ← A ^ mem | N, Z |
| `BIT` | tests A & mem | N (mem bit 7), V (mem bit 6), Z (A & mem == 0) |

`BIT` is unusual: it does not write the result anywhere. Bits 7 and 6 of the
**memory byte** (not the AND result) are copied directly into N and V. Z is set
if `A & mem == 0`.

### Shift and Rotate

All shift/rotate instructions target either the accumulator (implied, 1 byte) or
a memory location (adds extra cycles).

| Mnemonic | Operation | Flags |
|----------|-----------|-------|
| `ASL` | C ← [7..0] ← 0 (shift left, 0 fills bit 0) | N, Z, C |
| `LSR` | 0 → [7..0] → C (shift right, 0 fills bit 7) | N, Z, C |
| `ROL` | C ← [7..0] ← old-C (rotate left through carry) | N, Z, C |
| `ROR` | old-C → [7..0] → C (rotate right through carry) | N, Z, C |

Rotations are especially useful for multi-byte arithmetic: shifting a 16-bit
value left is done with `ASL low_byte` then `ROL high_byte` (the carry from the
low byte rolls into the high byte).

### Compare
Compare instructions perform a subtraction for flag purposes but discard the
result. Carry behaves inverted versus SBC (no need for SEC first).

| Mnemonic | Operation | Flags |
|----------|-----------|-------|
| `CMP` | A − mem (no store) | N, Z, C |
| `CPX` | X − mem (no store) | N, Z, C |
| `CPY` | Y − mem (no store) | N, Z, C |

After a compare: Z=1 means equal; C=1 means register ≥ operand (unsigned); N=1
means result bit 7 is set (register < operand for unsigned comparisons).

### Branch Instructions
Branch instructions are all 2 bytes: opcode + signed 8-bit offset. The offset is
relative to the address of the instruction **after** the branch (i.e., PC+2 from
the branch opcode). Range: −128 to +127 bytes from that point.

| Mnemonic | Condition | Opcode |
|----------|-----------|--------|
| `BPL` | N = 0 (positive) | $10 |
| `BMI` | N = 1 (negative) | $30 |
| `BVC` | V = 0 (no overflow) | $50 |
| `BVS` | V = 1 (overflow) | $70 |
| `BCC` | C = 0 (carry clear) | $90 |
| `BCS` | C = 1 (carry set) | $B0 |
| `BNE` | Z = 0 (not equal) | $D0 |
| `BEQ` | Z = 1 (equal) | $F0 |

The encoding is elegant: bits [7:6] of the opcode select which flag (N/V/C/Z),
and bit [5] selects polarity (0 = test for clear, 1 = test for set). The
`mos_6502_branch_resolver` exploits this directly rather than decoding each opcode
individually, making the branch logic compact and easy to verify.

### Jump and Subroutine

| Mnemonic | Operation |
|----------|-----------|
| `JMP abs` | PC ← address |
| `JMP (abs)` | PC ← mem[address] (indirect) |
| `JSR abs` | Push PC+2 high, push PC+2 low, PC ← address |
| `RTS` | Pull PC low, pull PC high, PC ← PC+1 |

`JSR` pushes the address of the *last byte* of the JSR instruction (not the next
instruction). `RTS` pulls it back and adds 1, landing at the instruction after
JSR. This +1 asymmetry is intentional and must be replicated exactly.

### Interrupt Instructions

| Mnemonic | Operation |
|----------|-----------|
| `BRK` | Push PC+2, push P (B=1), PC ← mem[$FFFE/$FFFF], I=1 |
| `RTI` | Pull P, pull PC low, pull PC high |

`BRK` is a software interrupt. It always sets B when pushing P, and sets I to
mask further IRQs during the handler. `RTI` restores all flags including I.

### Processor Status Control

| Mnemonic | Operation |
|----------|-----------|
| `CLC` | C ← 0 |
| `SEC` | C ← 1 |
| `CLV` | V ← 0 |
| `CLI` | I ← 0 (enable IRQs) |
| `SEI` | I ← 1 (disable IRQs) |
| `CLD` | D ← 0 |
| `SED` | D ← 1 |

None of these instructions affect N or Z.

---

## 6. Processor Status Register in Depth

```
Bit:  7   6   5   4   3   2   1   0
      N   V   1   B   D   I   Z   C
```

### C — Carry (bit 0)
Set by unsigned arithmetic overflow, borrow, and shifts. Also a *carry-in* for
ADC/SBC, so you must explicitly clear or set it before an arithmetic chain. C=1
after a subtraction means **no** borrow (i.e., A ≥ operand) — the opposite of
most other CPUs.

### Z — Zero (bit 1)
Set when a result is `$00`. Also set by CMP/CPX/CPY when operands are equal.
Used by BEQ/BNE.

### I — IRQ Disable (bit 2)
When set, external IRQ is ignored. NMI is never maskable. BRK sets I after
pushing the return address, so the interrupt handler starts with IRQs masked. RTI
restores I from the stacked P, so re-enabling IRQs is automatic when the handler
returns.

### D — Decimal (bit 3)
Puts ADC and SBC into Binary-Coded Decimal (BCD) mode — two nibbles per byte
represent decimal digits 0–9. **Not implemented** in this core; the flag is
stored and visible, but ADC/SBC still do binary arithmetic.

### B — Break (bit 4)
Not a real flag in the register file — it only exists in the copy of P that PHP
and BRK push to the stack. PHP and BRK always push B=1. Hardware IRQ pushes B=0.
This lets the interrupt handler distinguish a BRK from a hardware IRQ when both
use the same vector. PLP and RTI restore whatever bit-4 was in the stacked byte.

### Bit 5 — Always 1
Hardwired high in the hardware. This implementation ensures bit 5 is always 1 in
the `w_p_next_carry` logic.

### V — Overflow (bit 6)
Set by ADC/SBC when the *signed* result overflows. The rule: if two positive
numbers add to a negative result, or two negative numbers add to a positive
result, V is set.

In RTL:
```systemverilog
o_v = (~(i_a[7] ^ i_b[7])) & (i_a[7] ^ result[7]);
```
Read as: "inputs had the same sign, but output has a different sign."

BIT copies bit 6 of the memory operand directly into V. CLV clears it. No other
instructions set V.

### N — Negative (bit 7)
Set when the result bit 7 is 1 (i.e., the value is negative in two's-complement).
BIT copies bit 7 of the memory operand directly into N. Used by BMI/BPL.

---

## 7. Instruction Execution

The 6502 uses a **multi-cycle microcoded** approach. Each clock cycle the CPU
performs exactly one bus transaction. This is quite different from pipelined
processors where multiple instructions overlap.

### Clock and Phase
The original 6502 used a two-phase clock (φ1, φ2). Memory reads were synchronised
to φ2. This implementation uses a single rising-edge clock (`i_clk`) and an
`i_m2_ext` gate signal which qualifies cycle-sensitive operations (memory reads
and writes, counter increments). Hold `i_m2_ext` high for normal single-cycle
operation.

### The FSM States

Every instruction steps through a subset of 23 states.

| State | ID | What happens on this clock cycle |
|-------|----|----------------------------------|
| S_RESET | 0 | All outputs inactive; wait for reset release |
| S_FETCH | 1 | Drive PC onto address bus, read opcode byte, PC++ |
| S_DECODE | 2 | IR is stable; all decoder outputs valid; FSM chooses next state |
| S_OP_LO | 3 | Drive PC onto bus, read low operand byte into `op_lo`, PC++ |
| S_OP_HI | 4 | Drive PC onto bus, read high operand byte into `op_hi`, PC++ |
| S_EXECUTE_0 | 5 | ALU operates; memory read or write issued; simple ops write registers |
| S_WRITEBACK | 6 | Write mem-read result to register, or load PC for branches |
| S_JSR_PUSH_HI | 7 | Push return-address high byte to stack, SP-- |
| S_JSR_PUSH_LO | 8 | Push return-address low byte, SP-- |
| S_JSR_LOAD | 9 | PC ← {op_hi, op_lo} |
| S_RTS_POP_LO | 10 | Pull return-address low from stack, SP++ |
| S_RTS_POP_HI | 11 | Pull return-address high from stack, SP++ |
| S_RTS_LOAD | 12 | PC ← {op_hi, op_lo} + 1 |
| S_BRK_PUSH_HI | 13 | Push PC high to stack, SP-- |
| S_BRK_PUSH_LO | 14 | Push PC low to stack, SP-- |
| S_BRK_PUSH_P | 15 | Push P\|$30 to stack, SP--, I←1 |
| S_BRK_VEC_LO | 16 | Read mem[$FFFE] → op_lo |
| S_BRK_VEC_HI | 17 | Read mem[$FFFF] → op_hi |
| S_BRK_LOAD | 18 | PC ← {op_hi, op_lo} |
| S_RTI_POP_P | 19 | Pull P from stack, SP++ |
| S_RTI_POP_LO | 20 | Pull PC low from stack, SP++ |
| S_RTI_POP_HI | 21 | Pull PC high from stack, SP++ |
| S_RTI_LOAD | 22 | PC ← {op_hi, op_lo} |

### Typical Instruction Latencies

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

### Why S_WRITEBACK is needed for memory-read instructions
The memory bus has a one-cycle read latency: the address is presented in
S_EXECUTE_0, but `i_dat` only holds valid data on the **next** clock edge (during
S_WRITEBACK). That is when `we_a` (or `we_x`, `we_y`) is asserted and the data
is captured into the register file.

Immediate-mode instructions do not need S_WRITEBACK because the operand is already
in `op_lo` (latched in S_OP_LO) and is available to the ALU without an extra
memory cycle.

Implied-mode instructions also skip S_WRITEBACK because their source data (a
register or the accumulator) is available combinationally — no extra cycle needed.

### JSR sequence annotated
```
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

---

## 8. RTL Architecture

### Design Philosophy
This implementation is **behavioural** and **synthesisable**. It prioritises
correctness and readability over minimum gate count or cycle-accuracy. Each
architectural unit is a separate module connected by named wires in the top-level
`mos_6502.sv`. No black-box IP is used.

### Tool Compatibility
- Language: SystemVerilog (IEEE 1800-2012), compiled with `iverilog -g2012`
- `always_comb` with certain sensitivity list patterns causes hangs in Icarus
  Verilog; `always @*` is used instead throughout
- Synthesisable in standard FPGA flows (Quartus, Vivado): no latches, no
  simulation-only constructs

### Top-Level Datapath (`mos_6502.sv`)

The top level wires all sub-modules together and contains combinational glue that
spans multiple modules.

```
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

### Key Combinational Logic in `mos_6502.sv`

**ALU A input selection** — The ALU normally receives the accumulator as input A.
For register-transfer and inc/dec instructions the source register is muxed in:

```systemverilog
// w_alu_a selects source for ALU input A
assign w_alu_a = (TAX|TAY|TXA|TYA|TSX|INX|INY|DEX|DEY) ? source_reg : r_reg_a_q;
```

**ALU B input (w_alu_rhs)** — During S_WRITEBACK the bus data is fed as the B
input so a single `PASS_B` ALU op can write it to the destination register:

```systemverilog
assign w_alu_rhs =
    (WRITEBACK && !branch) ? w_bus_rdata  // memory-read writeback path
  : (TAX | TAY)            ? r_reg_a_q   // transfer from A
  : (TXA | TXS | INX | DEX) ? w_reg_x_q  // from X
  : (TYA | INY | DEY)      ? w_reg_y_q   // from Y
  : (TSX)                  ? w_reg_sp_q  // from SP
  : r_op_lo_q;                            // normal operand
```

**Status register next-value (`w_p_next`)** — assembled each cycle from the
current P with priority-ordered overrides:

1. Start from current P (`w_reg_p_q`)
2. N ← result bit 7; Z ← (result == 0); bit 5 always 1
3. V: default = preserve; ADC/SBC → `w_alu_v`; BIT → mem bit 6; CLV → 0
4. C: default = preserve; ADC/SBC/shifts → `w_alu_c`; CLC → 0; SEC → 1
5. I: CLI → 0; SEI → 1
6. D: CLD → 0; SED → 1
7. Status-control instructions (CLC/SEC/…) freeze N and Z (no result to commit)
8. PLP and RTI: entire P replaced by the byte from stack

**PC mux (`w_pc_next`)** — selects among: increment (default), JMP/JSR target,
branch target or current PC, RTS return address, BRK/RTI vector.

---

## 9. Module Reference

### `mos_6502_program_counter`
16-bit synchronous register. Asynchronous reset to `$FFFC`. Load has priority
over increment; only one should be asserted per cycle.

### `mos_6502_instruction_register`
8-bit flip-flop latch. `ir_valid` is 0 after reset and becomes 1 after the first
opcode is loaded. The control unit checks `ir_valid` before acting on the opcode
to prevent spurious execution on the first reset cycle.

### `mos_6502_decoder_full`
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

The decoder is the **specification** of the instruction set. Adding a new
instruction means adding one line here, then wiring its result in the control unit.

### `mos_6502_control_unit`
The heart of the CPU. A Moore-style FSM with two `always @*` blocks:
- `NEXT_STATE_DECODE` — computes the state register's next value
- `OUTPUT_DECODE` — computes all control outputs for the *current* state

The FSM has 23 states. The control unit also receives `i_reg_dest` from the
decoder so S_WRITEBACK can assert the correct register write-enable without
duplicating decode logic.

State-transition rules for S_EXECUTE_0:
- Special opcodes (JSR/RTS/BRK/RTI) → their own state sequences
- Store instructions → S_FETCH (no writeback)
- Immediate-mode → S_FETCH (operand already available)
- Implied-mode → S_FETCH (result computed and written within S_EXECUTE_0)
- Everything else (memory read) → S_WRITEBACK

### `mos_6502_register_file`
Five synchronous 8-bit registers (A, X, Y, SP, P) each with an independent write
enable. Asynchronous reset values:

| Register | Reset value | Notes |
|----------|------------|-------|
| A | `$00` | |
| X | `$00` | |
| Y | `$00` | |
| SP | `$FD` | Conventional power-on value |
| P | `$24` | I=1 (interrupts disabled), unused=1 |

### `mos_6502_alu`
Combinational 8-bit ALU.

- Input A (`i_a`): accumulator or source register (muxed in top-level as `w_alu_a`)
- Input B (`i_b`): operand, memory data, or source register (`w_alu_rhs`)
- Carry-in (`i_carry`): current P[0]; used by ADC, SBC, ROL, ROR

The overflow (V) computation for OP_ADD:
```systemverilog
c_add_ext = {1'b0, i_a} + {1'b0, i_b} + carry; // 9-bit result
o_c = c_add_ext[8];                              // bit 8 = unsigned overflow
o_v = (~(i_a[7] ^ i_b[7])) & (i_a[7] ^ c_add_ext[7]); // signed overflow
```

### `mos_6502_address_unit`
Combinational effective-address generator. Takes the current PC, all four
registers, and the two latched operand bytes; outputs the 16-bit bus address.
The control unit drives `o_addr_mode` to switch modes each cycle independently
from the decoder's mode (needed to use implied-mode during fetch cycles).

### `mos_6502_branch_resolver`
Combinational module that:
1. Computes branch target: `PC + sign_extend(op_lo)`.
   PC is already past the branch instruction at evaluation time, so no +2 is added.
2. Evaluates branch condition by decoding the opcode directly:
   - `opcode[7:6]` → flag selector (N=00, V=01, C=10, Z=11)
   - `opcode[5]`   → polarity (0 = test for clear, 1 = test for set)
3. Outputs `o_is_branch_taken` and `o_target_pc`.

This encoding-aware approach means adding a new branch instruction requires zero
changes here — only the decoder case statement needs a new line.

### `mos_6502_interrupt_unit`
Detects IRQ (level-sensitive, maskable via `i_irq_enable` = `~P[2]`) and NMI
(falling-edge, unmaskable). NMI is edge-detected using a one-cycle delay flip-flop
(`r_nmi_q`). Both generate pending flags consumed by the control unit; the actual
BRK sequencing is triggered in S_EXECUTE_0.

### `mos_6502_bus_interface`
Simple pass-through mux: routes external read data to `w_bus_rdata`, and routes
`w_bus_wdata` + control signals to the output pins.

---

## 10. Signal Reference

### Top-Level Ports

| Port | Dir | Width | Description |
|------|-----|-------|-------------|
| `i_clk` | In | 1 | System clock, rising-edge active |
| `i_rstn` | In | 1 | Async active-low reset |
| `i_phi1` | In | 1 | Phase-1 clock input (unused; tie low) |
| `i_m2_ext` | In | 1 | M2 gate — tie high for normal single-cycle operation |
| `i_irq_n` | In | 1 | Active-low maskable interrupt |
| `i_nmi_n` | In | 1 | Active-low non-maskable interrupt |
| `i_ready_n` | In | 1 | Wait-state (not implemented; tie high) |
| `i_so_n` | In | 1 | Set Overflow pin (not implemented; tie high) |
| `i_dat` | In | 8 | Read data from memory/peripheral |
| `o_dat` | Out | 8 | Write data to memory/peripheral |
| `o_adr` | Out | 16 | Address bus |
| `o_rd_wr_n` | Out | 1 | 0 = write, 1 = read |
| `o_sync` | Out | 1 | High during opcode fetch (= `ir_load`) |
| `o_phi2_stopped` | Out | 1 | Clock-stopped signal (always 0 currently) |

### Key Internal Wires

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

## 11. Instruction Set Coverage

### Implemented and Regression-Tested (54 tests passing)

| Category | Instructions |
|----------|-------------|
| Load immediate | `LDA #`, `LDX #`, `LDY #` |
| Load zero-page | `LDA zp`, `LDX zp` |
| Load absolute | `LDA abs` |
| Store | `STA zp/abs`, `STX zp`, `STY zp` |
| Arithmetic immediate | `ADC #`, `SBC #` |
| Arithmetic memory | `ADC abs` |
| Logic immediate | `AND #`, `ORA #`, `EOR #` |
| Compare | `CMP #` |
| Accumulator shifts | `ASL A`, `LSR A`, `ROL A`, `ROR A` |
| Branches | All 8 — BCC/BCS/BEQ/BMI/BNE/BPL/BVC/BVS (taken + not-taken + backward + page-cross) |
| Jumps | `JMP abs`, `JSR`, `RTS` |
| Stack | `PHA`, `PLA`, `PHP`, `PLP` |
| Register transfer | `TAX`, `TXA`, `TAY`, `TYA`, `TSX`, `TXS` |
| Inc/Dec registers | `INX`, `INY`, `DEX`, `DEY` |
| Status control | `CLC`, `SEC`, `CLV`, `CLI`, `SEI`, `CLD`, `SED` |
| Interrupt | `BRK`, `RTI` |
| Misc | `NOP` |

### Decoded but Untested
| Instruction | Status |
|-------------|--------|
| `BIT zp/abs` | Wired; flag path exists; no dedicated test |
| `CPX`, `CPY` | Decode present; control wiring pending |

See [Open Items](#open-items) for the full list of incomplete work.

---

## 12. Simulation and Verification

### Prerequisites

- [Icarus Verilog](https://github.com/steveicarus/iverilog) ≥ 11 (`iverilog`, `vvp`)
- Python ≥ 3.9

### Quick Start

```bash
cd sw/
python3 run_regression.py                  # compile RTL then run all 54 tests
python3 run_regression.py --no-compile     # skip compile; reuse existing /tmp binary
python3 run_regression.py lda_imm adc_abs  # run specific tests by name
python3 run_regression.py --verbose        # print full simulator output per test
python3 run_regression.py --dump           # write a VCD waveform per test
```

### How the Harness Works

1. **Python runner** (`run_regression.py`) calls `make regression_compile` to
   rebuild `/tmp/mos6502_regression_tb.out` from all RTL sources.
2. For each `TestCase` in `test_defs.py` it writes a sparse hex ROM image to a
   temp directory.
3. It launches `vvp` with four required plusargs:
   - `+ROM_HEX=<path>` — the sparse hex image
   - `+CHECK_ADDR=<HHHH>` — address to inspect after the run
   - `+CHECK_VAL=<HH>` — expected byte value
   - `+CYCLES=<N>` — cycle budget (default 200)
4. The testbench (`mos_6502_regression_tb.sv`) fills 64 KB with `$EA` (NOP),
   loads the hex, holds reset for 4 clocks, runs for the budget, then prints
   `[PASS]` or `[FAIL]`.

### Trace Mode

Add `+TRACE` to get a cycle-by-cycle dump showing PC, FSM state, opcode, flags,
ALU inputs/outputs, and bus signals:

```bash
vvp /tmp/mos6502_regression_tb.out \
    +ROM_HEX=/tmp/test.hex \
    +CHECK_ADDR=0200 +CHECK_VAL=42 +CYCLES=100 \
    +TRACE
```

The trace format is:
```
TRACE t=<ns> st=<state> pc=<hex> ir=<hex> am=<mode> alu=<op>
      we_a=<b> we_p=<b> mrd=<b> mwr=<b>
      a=<hex> p=<hex> p_next=<hex>
      op_lo=<hex> op_hi=<hex> adr=<hex> rd_wr_n=<b>
```

### Adding a Test

Edit `sw/test_defs.py` and append a `TestCase` to the `TESTS` list:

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

**Tips:**
- Keep programs short and use a tight `cycle_budget` to catch infinite loops.
- Use `check_addr=0x01FB` to inspect the P byte pushed by BRK (stack address for
  SP reset = `$FD`; BRK pushes PChi at `$01FD`, PClo at `$01FC`, P at `$01FB`).
- Tests that verify a store was **not** executed can use `check_val=0xEA` (the
  NOP fill byte present at unwritten addresses).
- Programs that branch/loop to test a not-taken path should use a low cycle
  budget so the test completes quickly.

### Verification Strategy

1. **One test per instruction variant** — covers the primary observable behaviour.
2. **Flag interaction tests** — branch taken/not-taken pairs for every flag path,
   including arithmetic overflow (V), carry propagation (C), and status-control
   instruction isolation (e.g., CLI must not change N or Z).
3. **Edge-case branch tests** — backward relative offsets, page-boundary
   crossings, address-space wrap at `$FFFF → $0000`.
4. **Stack round-trips** — PHA/PLA, PHP/PLP, BRK/RTI verify push/pop byte
   fidelity and full flag restoration.
5. **Memory-operand tests** — LDA zp/abs and ADC abs verify the S_WRITEBACK
   path for non-immediate addressing modes.
6. **Compatibility ROM** *(planned)* — Klaus Dormann's 6502 functional test ROM
   as a long-form ISA coverage check.

---

## Open Items

All known gaps, pending features, and planned verification work are tracked here.
Items are removed when closed and recorded in [Revision History](#revision-history).

### RTL — Instructions Not Yet Implemented

| # | Item | Notes |
|---|------|-------|
| OI-1 | `CPX`, `CPY` | Decoder entries exist; control unit wiring pending |
| OI-2 | Memory-operand shifts — `ASL/LSR/ROL/ROR zp/abs` | Accumulator variants done; memory RMW cycle not wired |
| OI-3 | Memory inc/dec — `INC/DEC zp/abs` | Same RMW gap as OI-2 |
| OI-4 | Indexed addressing writeback — `zp+X`, `abs+X`, `abs+Y` etc. | Address calc exists; S_WRITEBACK path not extended for these modes |
| OI-5 | Indexed indirect `(zp,X)` | Two-cycle pointer fetch not wired |
| OI-6 | Indirect indexed `(zp),Y` | Two-cycle pointer fetch not wired |
| OI-7 | `JMP (abs)` indirect | Jump-target path exists; indirect memory read not wired |
| OI-8 | Decimal-mode ADC/SBC | D flag is stored and pushed/pulled correctly; BCD arithmetic not implemented |
| OI-9 | Undocumented opcodes | Out of scope unless a specific use-case requires them |

### Verification — Tests Not Yet Written

| # | Item | Notes |
|---|------|-------|
| OI-V1 | `BIT zp/abs` directed test | Instruction wired; N, V, Z flag path needs a regression test |
| OI-V2 | `CPX`, `CPY` tests | Blocked on OI-1 |
| OI-V3 | LDX/LDY abs, LDA/ADC with indexed modes | Writeback path blocked on OI-4 |
| OI-V4 | Klaus Dormann 6502 functional test ROM | Long-form ISA compatibility check; requires most OI-1 through OI-8 to be closed first |

### Design Quality

| # | Item | Notes |
|---|------|-------|
| OI-D1 | `i_ready_n` wait-state support | Pin exists; no stall logic implemented |
| OI-D2 | `i_so_n` Set-Overflow pin | Pin exists; not wired into V flag |
| OI-D3 | Cycle-accurate bus timing | Currently one cycle per state; real 6502 has specific read/write overlap timing |

---

## Revision History

| Date | Commit | Description |
|------|--------|-------------|
| 2026-06-11 | `99b495` | Added branch edge-case tests (backward offset, page-cross, wrap-adjacent) |
| 2026-06-11 | `42af37` | Added CLV, CLI/SEI, CLD/SED; auto-compile regression runner; 33 tests |
| 2026-06-11 | `db069a` | Implemented CLI/SEI/CLD/SED with BRK-stack regression coverage; 37 tests |
| 2026-06-11 | `0f09c8` | Added PHP/PLP, TAX/TXA/TAY/TYA/TSX/TXS, INX/INY/DEX/DEY; ALU OP_INC/OP_DEC; 47 tests |
| 2026-06-11 | `ac0e9a` | Fixed memory load writeback (S_WRITEBACK path); added ASL/LSR/ROL/ROR A; created README; 54 tests |
| 2026-06-11 | `e38b4c` | Expanded README into full architecture and learning guide (1057 lines) |


```
mos_6502/
├── hdl/          RTL source
├── hvl/          Verification — testbenches and regression harness
└── sw/           Host-side test tooling (Python regression runner + test suite)
```

---

## Architecture Overview

### Pipeline / Sequencing

The core uses a **microcycle FSM** with a 5-bit state register.  Each instruction steps through a subset of the following states:

| State        | ID | Purpose |
|--------------|----|---------|
| S_RESET      |  0 | Hold all outputs inactive until release |
| S_FETCH      |  1 | Read opcode from PC, increment PC |
| S_DECODE     |  2 | Latch instruction register; decode outputs become valid |
| S_OP_LO      |  3 | Read low byte of operand/address, increment PC |
| S_OP_HI      |  4 | Read high byte of absolute address, increment PC |
| S_EXECUTE_0  |  5 | Compute ALU result or issue memory access |
| S_WRITEBACK  |  6 | Write result to register / load PC for branches |
| S_JSR_*      | 7–9 | JSR push-PC / load-vector sequence |
| S_RTS_*      |10–12 | RTS pop-PC sequence |
| S_BRK_*      |13–18 | BRK push-PC/P + vector load |
| S_RTI_*      |19–22 | RTI pop-P/PC sequence |

Typical instruction latencies (clock cycles):
- **Implied** (NOP, CLC, TAX, INX …): 2
- **Immediate** (LDA #, ADC # …): 3
- **Zero-page** (LDA zp, STA zp …): 4
- **Absolute** (LDA abs, JMP abs …): 5
- **Branches** (BNE, BEQ …): 3 (not-taken) / 4 (taken)
- **JSR/RTS**: 6 / 6
- **BRK/RTI**: 7 / 6

---

### Module Hierarchy

```
mos_6502                        Top-level wiring and datapath glue
├── mos_6502_program_counter    16-bit PC with increment / load
├── mos_6502_instruction_register  Opcode latch + ir_valid flag
├── mos_6502_decoder_full       Combinational 256-entry opcode decoder
├── mos_6502_control_unit       Microcycle FSM — produces all write-enables
├── mos_6502_register_file      A / X / Y / SP / P registers (synchronous)
├── mos_6502_alu                8-bit ALU (add, sub, logic, shift/rotate, inc/dec)
├── mos_6502_address_unit       Effective-address calculation for all modes
├── mos_6502_branch_resolver    Branch-target + taken/not-taken evaluation
├── mos_6502_interrupt_unit     IRQ / NMI edge-detect and pending flags
└── mos_6502_bus_interface      Read/write bus mux
```

---

### Decoder (`mos_6502_decoder_full`)

Pure combinational; decodes all 256 opcodes and emits:

| Signal | Width | Description |
|--------|-------|-------------|
| `o_alu_op` | 4 | ALU operation code |
| `o_addr_mode` | 3 | Addressing mode (0 = implied … 7 = absolute) |
| `o_instr_class` | 4 | Instruction family (LDA=0, LDX=1, … ADC=6, SBC=7 …) |
| `o_reg_dest` | 3 | Destination register (A=0, X=1, Y=2, SP=3, P=4, none=7) |
| `o_is_write` | 1 | Instruction performs a memory write |
| `o_is_branch` | 1 | Branch instruction |
| `o_is_jump` | 1 | JMP / JSR |

---

### ALU (`mos_6502_alu`)

| Op code | Mnemonic | Description |
|---------|----------|-------------|
| 0x0 | PASS_A | Pass A unchanged |
| 0x1 | ADD | A + B + Cin |
| 0x2 | SUB | A − B − ~Cin |
| 0x3 | AND | A & B |
| 0x4 | OR | A \| B |
| 0x5 | XOR | A ^ B |
| 0x6 | PASS_B | Pass B unchanged (loads) |
| 0x7 | CMP | A − B (flags only) |
| 0x8 | ASL | A << 1 |
| 0x9 | LSR | A >> 1 |
| 0xA | ROL | Rotate left through C |
| 0xB | ROR | Rotate right through C |
| 0xC | INC | A + 1 |
| 0xD | DEC | A − 1 |
| 0xE | BIT | Bit-test (flags from A & B) |
| 0xF | NOP | No operation |

Outputs: `o_y` (result), `o_n` (bit 7 of result), `o_z` (result == 0), `o_c` (carry/borrow), `o_v` (signed overflow).

---

### Processor Status Register (P)

```
 7   6   5   4   3   2   1   0
 N   V   1   B   D   I   Z   C
```

| Bit | Name | Set by |
|-----|------|--------|
| 7 | N Negative | Any ALU result; loads |
| 6 | V Overflow | ADC / SBC overflow; BIT bit-6; CLV clears |
| 5 | — (always 1) | Hardware fixed |
| 4 | B Break | BRK pushes 1; RTI/PLP restores |
| 3 | D Decimal | SED / CLD |
| 2 | I IRQ Disable | SEI / CLI; BRK sets; RTI restores |
| 1 | Z Zero | Any ALU result; loads |
| 0 | C Carry | ADD/SUB/shifts; SEC / CLC |

---

### Instruction Set Coverage

#### Implemented and Regression-Tested

| Category | Instructions |
|----------|-------------|
| Load | LDA imm/zp/abs, LDX imm/zp, LDY imm/zp |
| Store | STA zp/abs, STX zp, STY zp |
| Arithmetic | ADC imm/abs, SBC imm |
| Logic | AND imm, ORA imm, EOR imm |
| Compare | CMP imm |
| Shifts (A) | ASL A, LSR A, ROL A, ROR A |
| Branches | BCC, BCS, BEQ, BMI, BNE, BPL, BVC, BVS (taken + not-taken + backward + page-cross) |
| Jumps | JMP abs, JSR/RTS |
| Stack | PHA, PLA, PHP, PLP |
| Register | TAX, TXA, TAY, TYA, TSX, TXS |
| Inc/Dec | INX, INY, DEX, DEY |
| Status | CLC, SEC, CLV, CLI, SEI, CLD, SED |
| Interrupt | BRK / RTI |
| Misc | NOP |

#### Not Yet Implemented

| Category | Notes |
|----------|-------|
| Memory-operand loads (all modes) | LDA/LDX/LDY/ADC/etc. fully wired; zp/abs tested, other modes pending |
| Memory shifts/RMW | ASL/LSR/ROL/ROR on memory targets; INC/DEC mem |
| CPX / CPY | Decode present; control wiring pending |
| Decimal-mode ADC/SBC | D flag set; BCD arithmetic not implemented |
| Undocumented opcodes | Out of scope |

---

## Simulation

### Prerequisites

- [Icarus Verilog](https://github.com/steveicarus/iverilog) ≥ 11
- Python ≥ 3.9

### Running the Regression Suite

```bash
cd sw/
python3 run_regression.py          # compile + run all tests
python3 run_regression.py --no-compile  # reuse existing binary
python3 run_regression.py lda_imm adc_abs  # run named tests only
python3 run_regression.py --verbose      # print full sim output
```

The runner compiles `mos_6502_regression_tb` via `make regression_compile` on every invocation unless `--no-compile` is passed.

### Adding a Test

Edit `sw/test_defs.py` and append a `TestCase` to the `TESTS` list:

```python
TestCase(
    name="my_test",
    description="What this test checks",
    blocks=[
        MemBlock(0xFFFC, bytes([
            0xA9, 0x42,        # LDA #$42
            0x8D, 0x00, 0x02,  # STA $0200
        ])),
    ],
    check_addr=0x0200, check_val=0x42,
    cycle_budget=100,   # optional; default 200
)
```

Program bytes placed at `0xFFFC` wrap through `0x0000`.  The testbench fills
unwritten memory with `0xEA` (NOP), so absent bytes at `check_addr` read as
`0xEA`.

---

## Verification Strategy

1. **Directed unit tests** — one test per instruction (or instruction variant) covering the observable output in isolation.
2. **Flag interaction tests** — branch taken/not-taken pairs for every flag, verifying condition evaluation after arithmetic and status-control instructions.
3. **Edge-case tests** — backward branches, page-boundary crossings, address wrap, infinite-loop non-execution.
4. **Stack round-trips** — PHA/PLA, PHP/PLP, BRK/RTI to verify push/pop byte fidelity.
5. **Compatibility ROM** *(planned)* — Klaus Dormann 6502 functional test ROM as a long-form smoke test.
