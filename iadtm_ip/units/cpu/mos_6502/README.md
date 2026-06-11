# MOS 6502 CPU Core

A behavioural, synthesisable MOS 6502-compatible CPU core written in SystemVerilog.

---

## Directory Layout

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
