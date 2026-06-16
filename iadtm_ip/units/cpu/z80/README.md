# z80

Synthesizable phase-1 Z80-compatible CPU scaffold in SystemVerilog, organized as a modular top-level plus focused helper blocks.

## Status

- RTL: present and compiling
- HVL: present (`hvl/z80_tb.sv`)
- Verification: smoke + multi-program directed regression (Icarus) + software workloads
- Maturity: phase-1 subset including CB-prefix (rotate/shift/bit), CALL/RET/RST, PUSH/POP, and absolute 16-bit HL load/store via `(nn)`; not full Z80 ISA/timing coverage yet

## Directory Layout

- `hdl/`
  - `z80_pkg.sv`
  - `z80.sv`
  - `z80_instruction_decode.sv`
  - `z80_control_unit.sv`
  - `z80_bus_interface.sv`
  - `z80_alu.sv`
  - `z80_pc_control.sv`
  - `z80_register_file.sv`
  - `z80_writeback_unit.sv`
- `hvl/`
  - `z80_tb.sv`
- `sw/`
  - `Makefile`
  - `src/main.c`
  - `src/branch_load_store.c`
  - `src/branch_flags.c`
  - `src/branch_corner_cases.c`
  - `src/alu_16bit.c`
  - `src/stack_ops.c`
  - `src/cb_rotates_shifts.c` — CB-prefix rotate/shift test workload
  - `src/cb_bit_ops.c` — CB-prefix bit manipulation test workload
  - `src/subroutines.c` — CALL/RET/RST subroutine test workload
  - `startup/crt0.s`
  - `tools/run_sw_regression.sh`
  - `tools/bin_to_meminit.py`

## Module Reference

### `z80_pkg.sv`
Shared constants and typedefs for control state and execution classes.

### `z80.sv`
Top-level integration shell.

Responsibilities:
- Exposes Z80-style external bus/control pins
- Instantiates decode, control, bus, ALU, PC, register file, and writeback units
- Owns architectural control/context registers (state, PC, IR, prefix, operand latches)

### `z80_instruction_decode.sv`
Phase-1 decode/classification.

Outputs:
- execution class (`o_exec`)
- register selectors (`o_dst_sel`, `o_src_sel`)
- operand byte count (`o_op_bytes`)
- decode next state (`o_next_state`)

### `z80_control_unit.sv`
Phase-1 sequencing state machine.

Handles:
- fetch/prefix/decode/execute flow
- operand-byte fetch states
- memory/io state transitions
- HALT exit on interrupt request

### `z80_bus_interface.sv`
Maps internal state/exec context to external pins:
- `o_m1_n`, `o_mreq_n`, `o_iorq_n`, `o_rd_n`, `o_wr_n`, `o_rfsh_n`, `o_halt_n`, `o_busak_n`
- address/data bus source selection by state

### `z80_alu.sv`
ALU and flag helper for phase-1 arithmetic/logic operations.

Produces:
- result byte
- updated flags
- writeback intent bits (`o_write_a`, `o_write_flags`)

### `z80_pc_control.sv`
PC update helper for control-flow instructions.

Current scope:
- `JP nn`
- `JR e`

### `z80_register_file.sv`
Architectural register/state storage:
- 8-bit: `A F B C D E H L I R`
- 16-bit: `SP`
- interrupt state: `IFF1 IFF2 IM`

### `z80_writeback_unit.sv`
Centralized writeback policy.

Applies execute/memory-read outcomes to register file write ports and keeps `R` increment behavior in one place.

### `z80_tb.sv`
HVL smoke + directed testbench.

---

## Instruction Set

Phase-1 subset of the Z80 ISA implemented in this scaffold. Opcodes are in hexadecimal.

### Notation

| Symbol | Meaning |
|--------|---------|
| `r` | Any 8-bit register: B, C, D, E, H, L, or A |
| `rr` | Any 16-bit register pair: BC, DE, HL, or SP |
| `n` | Immediate 8-bit value (one byte follows the opcode) |
| `nn` | Immediate 16-bit address (two bytes follow the opcode, little-endian) |
| `e` | Signed 8-bit offset (one byte follows the opcode) |
| `(HL)` | Memory byte at the address held in register pair HL |
| `(nn)` | Memory byte at absolute 16-bit address nn |
| **S Z H P/V N C** | Flag columns: Sign, Zero, Half-carry, Parity/Overflow, Subtract, Carry |

A dash (`—`) in the Flags column means the instruction leaves all flags unchanged.

---

### Misc / Control

| Mnemonic | Opcode | Operation | Flags |
|----------|--------|-----------|-------|
| `NOP` | `00` | No operation; PC advances to the next instruction. | — |
| `HALT` | `76` | Suspend execution. The CPU repeatedly executes NOPs until an interrupt or reset occurs. | — |

---

### 8-bit Loads

| Mnemonic | Opcode | Operation | Flags |
|----------|--------|-----------|-------|
| `LD r, r'` | `40`–`7F` (excl. `76`) | Copy the value of source register `r'` into destination register `r`. Encoding: bits [5:3] select destination, bits [2:0] select source. | — |
| `LD r, n` | `06` `0E` `16` `1E` `26` `2E` `3E` | Load register `r` with the following immediate byte `n`. | — |
| `LD r, (HL)` | `46` `4E` `56` `5E` `66` `6E` `7E` | Load register `r` from the memory byte at the address held in HL. | — |
| `LD (HL), r` | `70`–`75`, `77` | Write register `r` to the memory byte at the address held in HL. | — |
| `LD (HL), n` | `36` | Write immediate byte `n` to the memory byte at the address held in HL. | — |
| `LD A, (nn)` | `3A` | Load accumulator A from the memory byte at absolute 16-bit address `nn`. | — |
| `LD (nn), A` | `32` | Write accumulator A to the memory byte at absolute 16-bit address `nn`. | — |

---

### 16-bit Loads

| Mnemonic | Opcode | Operation | Flags |
|----------|--------|-----------|-------|
| `LD rr, nn` | `01` `11` `21` `31` | Load register pair `rr` (BC, DE, HL, or SP) with the following immediate 16-bit value `nn`. | — |
| `LD (nn), HL` | `22` | Store HL to absolute 16-bit address `nn` in little-endian order: low byte to `(nn)`, high byte to `(nn+1)`. | — |
| `LD HL, (nn)` | `2A` | Load HL from absolute 16-bit address `nn` in little-endian order: low byte from `(nn)`, high byte from `(nn+1)`. | — |
| `LD SP, HL` | `F9` | Copy the value of HL directly into the Stack Pointer. | — |

---

### 8-bit Arithmetic

| Mnemonic | Opcode | Operation | Flags affected |
|----------|--------|-----------|----------------|
| `ADD A, r` | `80`–`87` (excl. `86`) | Add register `r` to A; result in A. | S Z H P/V N=0 C |
| `ADD A, (HL)` | `86` | Add the memory byte at (HL) to A; result in A. | S Z H P/V N=0 C |
| `ADD A, n` | `C6` | Add immediate byte `n` to A; result in A. | S Z H P/V N=0 C |
| `SUB r` | `90`–`97` (excl. `96`) | Subtract register `r` from A; result in A. | S Z H P/V N=1 C |
| `SUB (HL)` | `96` | Subtract the memory byte at (HL) from A; result in A. | S Z H P/V N=1 C |
| `SUB n` | `D6` | Subtract immediate byte `n` from A; result in A. | S Z H P/V N=1 C |
| `INC r` | `04` `0C` `14` `1C` `24` `2C` `3C` | Increment register `r` by 1. Carry flag is preserved. | S Z H P/V N=0 |
| `INC (HL)` | `34` | Increment the memory byte at (HL) by 1. Carry flag is preserved. | S Z H P/V N=0 |
| `DEC r` | `05` `0D` `15` `1D` `25` `2D` `3D` | Decrement register `r` by 1. Carry flag is preserved. | S Z H P/V N=1 |
| `DEC (HL)` | `35` | Decrement the memory byte at (HL) by 1. Carry flag is preserved. | S Z H P/V N=1 |

---

### 8-bit Logic

| Mnemonic | Opcode | Operation | Flags affected |
|----------|--------|-----------|----------------|
| `AND r` | `A0`–`A7` (excl. `A6`) | Bitwise AND of A and `r`; result in A. H is set, N and C are cleared. | S Z H=1 P/V N=0 C=0 |
| `AND (HL)` | `A6` | Bitwise AND of A and the memory byte at (HL); result in A. | S Z H=1 P/V N=0 C=0 |
| `AND n` | `E6` | Bitwise AND of A and immediate byte `n`; result in A. | S Z H=1 P/V N=0 C=0 |
| `XOR r` | `A8`–`AF` (excl. `AE`) | Bitwise XOR of A and `r`; result in A. H, N, and C are cleared. | S Z H=0 P/V N=0 C=0 |
| `XOR (HL)` | `AE` | Bitwise XOR of A and the memory byte at (HL); result in A. | S Z H=0 P/V N=0 C=0 |
| `XOR n` | `EE` | Bitwise XOR of A and immediate byte `n`; result in A. | S Z H=0 P/V N=0 C=0 |
| `OR r` | `B0`–`B7` (excl. `B6`) | Bitwise OR of A and `r`; result in A. H, N, and C are cleared. | S Z H=0 P/V N=0 C=0 |
| `OR (HL)` | `B6` | Bitwise OR of A and the memory byte at (HL); result in A. | S Z H=0 P/V N=0 C=0 |
| `OR n` | `F6` | Bitwise OR of A and immediate byte `n`; result in A. | S Z H=0 P/V N=0 C=0 |
| `CP r` | `B8`–`BF` (excl. `BE`) | Compare A with `r`: flags are set as if `A - r` were computed, but A is not modified. | S Z H P/V N=1 C |
| `CP (HL)` | `BE` | Compare A with the memory byte at (HL); flags set as for SUB, result discarded. | S Z H P/V N=1 C |
| `CP n` | `FE` | Compare A with immediate byte `n`; flags set as for SUB, result discarded. | S Z H P/V N=1 C |

---

### 16-bit Arithmetic

| Mnemonic | Opcode | Operation | Flags affected |
|----------|--------|-----------|----------------|
| `INC rr` | `03` `13` `23` `33` | Increment register pair `rr` (BC, DE, HL, or SP) by 1. No flags are affected. | — |
| `DEC rr` | `0B` `1B` `2B` `3B` | Decrement register pair `rr` (BC, DE, HL, or SP) by 1. No flags are affected. | — |
| `ADD HL, rr` | `09` `19` `29` `39` | Add register pair `rr` to HL; 16-bit result in HL. S and Z are preserved; H reflects half-carry at bit 11; N is cleared; C reflects carry out of bit 15. | H N=0 C |

---

### Jumps and Branches

| Mnemonic | Opcode | Operation | Flags |
|----------|--------|-----------|-------|
| `JP nn` | `C3` | Unconditional absolute jump: PC ← `nn`. | — |
| `JP (HL)` | `E9` | Jump to the address held in HL: PC ← HL. | — |
| `JR e` | `18` | Unconditional relative jump: PC ← PC + `e` (signed), effective range −126 to +129 from the instruction start. | — |
| `DJNZ e` | `10` | Decrement B; if B ≠ 0, relative jump by signed offset `e`. Commonly used for counted loops. | — |
| `JR NZ, e` | `20` | Relative jump by `e` if the Zero flag is **clear** (last result was non-zero). | — |
| `JR Z, e` | `28` | Relative jump by `e` if the Zero flag is **set** (last result was zero). | — |
| `JR NC, e` | `30` | Relative jump by `e` if the Carry flag is **clear** (no carry/borrow). | — |
| `JR C, e` | `38` | Relative jump by `e` if the Carry flag is **set** (carry/borrow occurred). | — |
| `JP NZ, nn` | `C2` | Absolute jump to `nn` if the Zero flag is clear. | — |
| `JP Z, nn` | `CA` | Absolute jump to `nn` if the Zero flag is set. | — |
| `JP NC, nn` | `D2` | Absolute jump to `nn` if the Carry flag is clear. | — |
| `JP C, nn` | `DA` | Absolute jump to `nn` if the Carry flag is set. | — |
| `JP PO, nn` | `E2` | Absolute jump to `nn` if P/V indicates odd parity (or no overflow). | — |
| `JP PE, nn` | `EA` | Absolute jump to `nn` if P/V indicates even parity (or overflow). | — |
| `JP P, nn` | `F2` | Absolute jump to `nn` if the Sign flag is clear (result was positive). | — |
| `JP M, nn` | `FA` | Absolute jump to `nn` if the Sign flag is set (result was negative / minus). | — |

---

### Stack and Subroutines

| Mnemonic | Opcode | Operation | Flags |
|----------|--------|-----------|-------|
| `PUSH rr` | `C5` `D5` `E5` `F5` | Push register pair `rr` (BC, DE, HL, or AF) onto the stack. SP is decremented by 2; the high byte is written to `(SP-1)`, the low byte to `(SP-2)`. | — |
| `POP rr` | `C1` `D1` `E1` `F1` | Pop a 16-bit value from the stack into register pair `rr` (BC, DE, HL, or AF). The low byte is read from `(SP)`, the high byte from `(SP+1)`; SP is incremented by 2. | — |
| `CALL nn` | `CD` | Call subroutine: push the return address (PC of the next instruction) onto the stack, then jump to absolute address `nn`. | — |
| `RET` | `C9` | Return from subroutine: pop the 16-bit return address from the stack into PC. | — |
| `RST p` | `C7` `CF` `D7` `DF` `E7` `EF` `F7` `FF` | Restart: push PC and jump to one of eight fixed page-0 addresses (`00h`, `08h`, `10h`, `18h`, `20h`, `28h`, `30h`, `38h`). The target address is encoded in bits [5:3] of the opcode. Used for interrupt vectors and compact system calls. | — |

---

### Rotates — Accumulator (No Prefix)

Single-byte instructions that act directly on A. They only update H, N, and C; S, Z, and P/V are never changed.

| Mnemonic | Opcode | Operation | Flags affected |
|----------|--------|-----------|----------------|
| `RLCA` | `07` | Rotate A left circular: bit 7 wraps to bit 0; bit 7 also goes to C. | H=0 N=0 C |
| `RRCA` | `0F` | Rotate A right circular: bit 0 wraps to bit 7; bit 0 also goes to C. | H=0 N=0 C |
| `RLA` | `17` | Rotate A left through Carry: bit 7 → C, old C → bit 0. | H=0 N=0 C |
| `RRA` | `1F` | Rotate A right through Carry: bit 0 → C, old C → bit 7. | H=0 N=0 C |

---

### CB-Prefix: Rotate, Shift, and Bit Operations

Two-byte instructions (prefix byte `CB` followed by the operation byte). They work on any 8-bit register or on `(HL)` (register encoding `110`).

#### Rotates and Shifts (CB `00`–`3F`)

| Mnemonic | CB opcode | Operation | Flags affected |
|----------|-----------|-----------|----------------|
| `RLC r` | `00`–`07` | Rotate `r` left circular: bit 7 → bit 0 and → C. | S Z H=0 P/V N=0 C |
| `RRC r` | `08`–`0F` | Rotate `r` right circular: bit 0 → bit 7 and → C. | S Z H=0 P/V N=0 C |
| `RL r` | `10`–`17` | Rotate `r` left through Carry: bit 7 → C, old C → bit 0. | S Z H=0 P/V N=0 C |
| `RR r` | `18`–`1F` | Rotate `r` right through Carry: bit 0 → C, old C → bit 7. | S Z H=0 P/V N=0 C |
| `SLA r` | `20`–`27` | Shift `r` left arithmetic: bit 7 → C, bit 0 ← 0. Equivalent to a signed multiply by 2. | S Z H=0 P/V N=0 C |
| `SRA r` | `28`–`2F` | Shift `r` right arithmetic: bit 0 → C, bit 7 preserved (sign-extends). Equivalent to a signed divide by 2. | S Z H=0 P/V N=0 C |
| `SRL r` | `38`–`3F` | Shift `r` right logical: bit 0 → C, bit 7 ← 0. Unsigned divide by 2. | S Z H=0 P/V N=0 C |

#### Bit Test / Set / Reset (CB `40`–`FF`)

Bits [5:3] of the CB opcode select the bit position (0–7); bits [2:0] select the register.

| Mnemonic | CB opcode | Operation | Flags affected |
|----------|-----------|-----------|----------------|
| `BIT b, r` | `40`–`7F` | Test bit `b` of `r`: Z is set if the bit is 0, cleared if the bit is 1. Register unchanged. | Z H=1 N=0 |
| `RES b, r` | `80`–`BF` | Reset (clear) bit `b` of `r`; result written back to `r`. | — |
| `SET b, r` | `C0`–`FF` | Set bit `b` of `r`; result written back to `r`. | — |

---

### Register Exchange

| Mnemonic | Opcode | Operation | Flags |
|----------|--------|-----------|-------|
| `EX DE, HL` | `EB` | Swap the contents of DE and HL. | — |
| `EXX` | `D9` | Exchange BC, DE, and HL with their respective shadow registers BC′, DE′, HL′. Useful for saving/restoring register state without using the stack. | — |

Covers:
- reset fetch behavior
- prefix chain handling
- HALT behavior
- directed phase-1 ALU/immediate/memory flow
- absolute-address `LD (nn),A` / `LD A,(nn)` flow
- indirect jump `JP (HL)` control-flow behavior
- counted branch `DJNZ e` behavior
- conditional JR/JP branch behavior
- LD transfer matrix with table-driven `LD r,r'` coverage plus `(HL)` read/write interactions

## Implemented Instruction Subset (Phase-1)

### Control
- `NOP` (`00`)
- `HALT` (`76`)

### 8-bit register transfer/load
- `LD r,r'` (register-to-register forms where both src/dst are CPU registers)
- `LD r,n` for `A/B/C/D/E/H/L`

### ALU register forms
- `ADD A,r`
- `SUB r`
- `AND r`
- `XOR r`
- `OR r`
- `CP r`
- `(HL)` source forms: `ADD A,(HL)` (`86`), `SUB (HL)` (`96`), `AND (HL)` (`A6`), `XOR (HL)` (`AE`), `OR (HL)` (`B6`), `CP (HL)` (`BE`)

### ALU immediate forms
- `ADD A,n` (`C6`)
- `SUB n` (`D6`)
- `AND n` (`E6`)
- `XOR n` (`EE`)
- `OR n` (`F6`)
- `CP n` (`FE`)

### INC/DEC
- `INC r` for `A/B/C/D/E/H/L`
- `DEC r` for `A/B/C/D/E/H/L`
- `INC (HL)` (`34`)
- `DEC (HL)` (`35`)

### Control-flow
- `JP nn` (`C3`)
- `JP (HL)` (`E9`)
- `JR e` (`18`)
- `DJNZ e` (`10`)
- `JP cc,nn` (`C2`, `CA`, `D2`, `DA`, `E2`, `EA`, `F2`, `FA`)
- `JR cc,e` (`20`, `28`, `30`, `38`)
- `CALL nn` (`CD`)
- `RET` (`C9`)
- `RST p` (`C7`, `CF`, `D7`, `DF`, `E7`, `EF`, `F7`, `FF`)

### Memory via HL
- `LD r,(HL)` (`46`, `4E`, `56`, `5E`, `66`, `6E`, `7E`)
- `LD (HL),r` (`70`, `71`, `72`, `73`, `74`, `75`, `77`)
- `LD (HL),n` (`36`)

### Stack operations
- `PUSH rr` for `BC`, `DE`, `HL`, `AF` (`C5`, `D5`, `E5`, `F5`)
- `POP rr` for `BC`, `DE`, `HL`, `AF` (`C1`, `D1`, `E1`, `F1`)

### CB-Prefix operations
- `RLC r`, `RRC r`, `RL r`, `RR r` (rotates: `00`–`1F`)
- `SLA r`, `SRA r`, `SRL r` (shifts: `20`–`3F`)
- `BIT b, r`, `RES b, r`, `SET b, r` (bit ops: `40`–`FF`)
- All operations work on registers `B`–`L` and `(HL)` (register encoding `110`)

### Absolute memory (nn)
- `LD (nn),A` (`32`)
- `LD A,(nn)` (`3A`)
- `LD (nn),HL` (`22`)
- `LD HL,(nn)` (`2A`)

### Prefix behavior
- Prefix bytes (`DD`, `FD`, `ED`, `CB`) chain in fetch/decode flow.
- For phase-1, most prefixed families default to NOP-equivalent decode behavior.

## External Interface Notes

Top-level signal groups in `z80.sv`:
- Clock/reset: `i_clk`, `i_rstn`
- Control inputs: `i_wait_n`, `i_int_n`, `i_nmi_n`, `i_busrq_n`
- Data/address bus: `i_dat`, `o_dat`, `o_adr`
- Control outputs: `o_m1_n`, `o_mreq_n`, `o_iorq_n`, `o_rd_n`, `o_wr_n`, `o_rfsh_n`, `o_halt_n`, `o_busak_n`

## Simulation Instructions

From repository root (`iadtm_ip`), run:

```bash
iverilog -g2012 -o /tmp/z80_tb.vvp \
  units/cpu/z80/hdl/z80_pkg.sv \
  units/cpu/z80/hdl/z80_instruction_decode.sv \
  units/cpu/z80/hdl/z80_control_unit.sv \
  units/cpu/z80/hdl/z80_bus_interface.sv \
  units/cpu/z80/hdl/z80_alu.sv \
  units/cpu/z80/hdl/z80_pc_control.sv \
  units/cpu/z80/hdl/z80_register_file.sv \
  units/cpu/z80/hdl/z80_writeback_unit.sv \
  units/cpu/z80/hdl/z80.sv \
  units/cpu/z80/hvl/z80_tb.sv

vvp /tmp/z80_tb.vvp
```

Expected terminal markers:
- `[z80_tb] prefix/halt smoke pass`
- `[z80_tb] ABSOLUTE LD TEST PASS`
- `[z80_tb] JP_HL TEST PASS`
- `[z80_tb] DJNZ TEST PASS`
- `[z80_tb] CONDITIONAL BRANCH TEST PASS`
- `[z80_tb] LD MATRIX TEST PASS`
- `[z80_tb] DIRECTED TEST PASS`

## Software Harness (C)

The `sw/` folder provides a bare-metal Z80 C build flow to generate software
images you can use to exercise implemented ISA in simulation.

### Toolchain

- `sdcc`
- `sdasz80`
- `makebin`
- `python3`

### Build

From `iadtm_ip/units/cpu/z80`:

```bash
make sw_all
```

Or directly:

```bash
make -C sw all
```

Build all software images:

```bash
make sw_all_images
```

Outputs are placed in `sw/out/`:

- `z80_<program>.ihx` (Intel HEX)
- `z80_<program>.bin` (raw binary)
- `z80_<program>_mem_init.svh` (memory assignment include)

`sw/out/` is generated collateral and is intentionally git-ignored.

The generated `*_mem_init.svh` file contains lines like
`mem[16'h0000] = 8'hXX;` for easy inclusion in HVL memory preload blocks.

### Run testbench with software image

After `make sw_all`, run Icarus directly with plusargs:

```bash
iverilog -g2012 -o z80_tb.vvp \
  hdl/z80_pkg.sv \
  hdl/z80_instruction_decode.sv \
  hdl/z80_control_unit.sv \
  hdl/z80_bus_interface.sv \
  hdl/z80_alu.sv \
  hdl/z80_pc_control.sv \
  hdl/z80_register_file.sv \
  hdl/z80_writeback_unit.sv \
  hdl/z80.sv \
  hvl/z80_tb.sv

vvp z80_tb.vvp +USE_SW_IMAGE +SW_MEM_INIT=sw/out/z80_main_mem_init.svh
```

Expected marker:

- `[z80_tb] SW IMAGE TEST PASS`

### Software Test Workloads

The `sw/src/` directory contains comprehensive test programs:

- **`main.c`** — Basic sanity check (NOP, HALT)
- **`branch_load_store.c`** — 8/16-bit load/store operations
- **`branch_flags.c`** — Flag update semantics (S, Z, P/V, C)
- **`branch_corner_cases.c`** — Boundary conditions and edge cases
- **`alu_16bit.c`** — 16-bit arithmetic (ADD HL, INC/DEC rr)
- **`stack_ops.c`** — Stack operations (PUSH/POP on all register pairs)
- **`cb_rotates_shifts.c`** — CB-prefix rotate/shift operations (RLC/RRC/RL/RR/SLA/SRA/SRL) on all registers and (HL)
- **`cb_bit_ops.c`** — CB-prefix bit manipulation (BIT/RES/SET) on all bit positions
- **`subroutines.c`** — CALL/RET/RST subroutine execution with nested calls

### Run software image regression matrix

```bash
bash sw/tools/run_sw_regression.sh
```

This builds and runs the testbench against all configured software programs:

- `main`
- `branch_load_store`
- `branch_flags`
- `branch_corner_cases`
- `alu_16bit`
- `stack_ops`
- `cb_rotates_shifts`
- `cb_bit_ops`
- `subroutines`

## ORFS Size and Speed (sky130hd)

Measured on 2026-06-15 with ORFS tools rooted at `/NAS/tools/openroad`.

### Synthesis/STA flow used

From `iadtm_ip/units/cpu/z80`:

```bash
ORFS_ROOT=/NAS/tools/openroad
source "$ORFS_ROOT/env.sh"
LIB=$(ls "$ORFS_ROOT/flow/platforms/sky130hd/lib/"*tt_*.lib | head -1)
YOSYS_BIN="$ORFS_ROOT/tools/install/yosys/bin/yosys"
OPENSTA_BIN="$ORFS_ROOT/tools/install/OpenROAD/bin/sta"

"$YOSYS_BIN" -q \
  -p "plugin -i slang" \
  -p "read_slang --top z80 --single-unit -j $(nproc) hdl/z80_pkg.sv hdl/z80_instruction_decode.sv hdl/z80_control_unit.sv hdl/z80_bus_interface.sv hdl/z80_alu.sv hdl/z80_pc_control.sv hdl/z80_register_file.sv hdl/z80_writeback_unit.sv hdl/z80.sv" \
  -p "hierarchy -check -top z80" \
  -p "synth -top z80 -flatten" \
  -p "dfflibmap -liberty $LIB" \
  -p "opt" \
  -p "abc -fast -liberty $LIB" \
  -p "opt_clean" \
  -p "stat -liberty $LIB" \
  -p "write_verilog z80_orfs_netlist.v" \
  -l z80_orfs_synth.log

cat > z80_sta_openroad.tcl <<EOF
read_liberty $LIB
read_verilog z80_orfs_netlist.v
link_design z80
create_clock -name core_clk -period 10 [get_ports i_clk]
report_worst_slack -max
report_worst_slack -min
report_tns
report_checks -path_delay max -group_path_count 3 -fields {slew cap input_pins fanout} -digits 4
exit
EOF

"$OPENSTA_BIN" z80_sta_openroad.tcl > z80_sta_openroad.log 2>&1
```

### Results

- Library: `sky130_fd_sc_hd__tt_025C_1v80.lib`
- Synthesized cell area: `9096.224 um^2`
- Sequential area: `3479.5872 um^2` (`38.25%`)
- Setup worst slack at `10.0 ns` clock: `+6.5802 ns` (MET)
- Hold worst slack: `+0.44 ns` (MET)
- Estimated critical path delay: `3.4198 ns`
- Estimated max frequency from setup slack: `292.41 MHz`

Notes:
- This is synthesis + ideal-clock STA only (no placement/routing parasitics).
- Frequency above is an optimistic pre-layout estimate.

## Open Items

### ISA Coverage
- Expand remaining base opcode coverage (beyond current ALU, load/store, INC/DEC, and branch subset).
- Implement full prefixed instruction families (`CB`, `ED`, `DD`, `FD`) with non-NOP behavior.

### Interrupt/Exception Model
- Complete Z80 interrupt semantics (IM0/IM1/IM2 behavior details).
- Add proper `EI` delay semantics and `DI`/interrupt mask edge cases.
- Add `RETI`/`RETN` behavior and `IFF1`/`IFF2` transition coverage.

### Timing and Bus Accuracy
- Improve cycle accuracy versus real Z80 machine-cycle timing.
- Refine refresh and wait-state interactions under all state transitions.
- Expand bus request/acknowledge timing validation.

### Verification
- Add opcode-level directed regressions and randomized instruction streams.
- Add prefixed-op focused tests once decode/execute support lands.
- Add assertions for state machine legality and bus protocol invariants.

### Documentation
- Keep this README synchronized when opcode support grows.
- Add per-opcode status table (implemented/tested/pending) once coverage expands.
