# z80 — Z80-Compatible CPU

![Z80-Compatible CPU — Top-Level Block Diagram](doc/z80_top_level.svg)

*Top-level block diagram of the `z80` core: the control FSM sequences the decode, ALU, PC,
writeback, and register-file datapath blocks, while the bus interface masters the external
Z80 bus. Source: [`doc/z80_top_level.svg`](doc/z80_top_level.svg).*

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../ISSUES.md).

**Company:** It's All Digital To Me
**Engineer:** Kyle D. Gilsdorf
**License:** [CERN-OHL-P-2.0](../../../../LICENSE)

---

The `z80` core is a synthesizable Z80-compatible 8-bit CPU written in
SystemVerilog, organized as a modular top-level integration plus focused helper blocks
(decode, control, bus interface, ALU, PC control, register file, writeback). It is a
multi-cycle FSM microarchitecture that masters a classic Z80 external bus (M1/MREQ/IORQ/
RD/WR/RFSH strobes over a parameterized address/data bus). The implemented ISA covers the
base set and the CB-prefix (rotate/shift/bit), DD/FD-prefix (IX/IY register ops,
`(IX+d)`/`(IY+d)` indexed addressing), and ED-prefix (NEG, LD I/R/A, ADC/SBC HL,
16-bit memory loads/stores, block moves, search and I/O, IM). The interrupt model
(EI/DI/RETI/RETN, IFF management, INT/NMI dispatch, IM 0/1/2), M-cycle T-state timing
(per-state timing, WAIT insertion, RFSH strobes) and bus arbitration (BUSRQ/BUSAK) are
implemented
(see [§3.3 T-State Bus Timing](#33-t-state-bus-timing), [§10 Open Items](#10-open-items), and [§11 Revision History](#11-revision-history)).

---

## Table of Contents

- [z80 — Z80-Compatible CPU](#z80--z80-compatible-cpu)
  - [Table of Contents](#table-of-contents)
  - [1. Overview](#1-overview)
  - [2. Programmer's Model](#2-programmers-model)
    - [2.1 Architectural Registers](#21-architectural-registers)
    - [2.2 Status / Flags Register](#22-status--flags-register)
    - [2.3 Memory Model \& Address Space](#23-memory-model--address-space)
  - [3. Architecture](#3-architecture)
    - [3.1 Pipeline / Datapath](#31-pipeline--datapath)
    - [3.2 Submodule Hierarchy](#32-submodule-hierarchy)
    - [3.3 T-State Bus Timing](#33-t-state-bus-timing)
      - [T-State Counts Per FSM State](#t-state-counts-per-fsm-state)
      - [WAIT Signal Insertion](#wait-signal-insertion)
      - [Bus Request (BUSRQ/BUSAK)](#bus-request-busrqbusak)
      - [Refresh (RFSH) Strobe and R-Register Increment](#refresh-rfsh-strobe-and-r-register-increment)
      - [Interrupt Interception and Timing](#interrupt-interception-and-timing)
      - [Control/Writeback Data Muxing](#controlwriteback-data-muxing)
  - [4. Module / File Reference](#4-module--file-reference)
      - [`z80.sv`](#z80sv)
      - [`z80_instruction_decode.sv`](#z80_instruction_decodesv)
      - [`z80_alu.sv`](#z80_alusv)
      - [`z80_pc_control.sv`](#z80_pc_controlsv)
      - [`z80_register_file.sv`](#z80_register_filesv)
      - [`z80_writeback_unit.sv`](#z80_writeback_unitsv)
  - [5. Parameters](#5-parameters)
  - [6. External Interface](#6-external-interface)
    - [6.1 Clocks and Resets](#61-clocks-and-resets)
    - [6.2 Z80 Bus and Control](#62-z80-bus-and-control)
  - [7. Instruction Set Coverage](#7-instruction-set-coverage)
    - [7.1 Instruction Families](#71-instruction-families)
    - [7.2 Per-Mnemonic Detail](#72-per-mnemonic-detail)
      - [Control](#control)
      - [Load / Store](#load--store)
      - [8-bit Arithmetic and Logic](#8-bit-arithmetic-and-logic)
      - [16-bit Arithmetic](#16-bit-arithmetic)
      - [Jumps and Branches](#jumps-and-branches)
      - [Stack and Subroutine](#stack-and-subroutine)
      - [CB Prefix — Rotate and Shift](#cb-prefix--rotate-and-shift)
      - [CB Prefix — Bit Operations](#cb-prefix--bit-operations)
    - [7.3 Decoded But Not Tested](#73-decoded-but-not-tested)
    - [7.4 Notes](#74-notes)
  - [8. Verification](#8-verification)
    - [8.1 Files / Components](#81-files--components)
    - [8.2 Test Cases / Workloads](#82-test-cases--workloads)
    - [8.3 How to Run](#83-how-to-run)
      - [Software Tools Installation](#software-tools-installation)
  - [9. Synthesis Results](#9-synthesis-results)
    - [9.1 Flow](#91-flow)
    - [9.2 Mapped Synthesis (sky130hd)](#92-mapped-synthesis-sky130hd)
    - [9.3 Pre-layout Register-to-Register Timing](#93-pre-layout-register-to-register-timing)
    - [9.4 Die Layout Visualization (Place \& Route)](#94-die-layout-visualization-place--route)
    - [9.5 Routed Layout on Nangate45](#95-routed-layout-on-nangate45)
  - [10. Open Items](#10-open-items)
  - [Design Gates](#design-gates)
    - [Staged Design Gates](#staged-design-gates)
    - [Completed Gates](#completed-gates)
    - [Roadmap Ladder](#roadmap-ladder)
  - [11. Revision History](#11-revision-history)
- [Design Gates](#design-gates)

---

## 1. Overview

`z80` is a Z80-compatible 8-bit CPU core. It implements a multi-cycle finite-state-machine
microarchitecture (one bus transaction per FSM state), not a pipeline: instructions are
fetched, decoded, executed, and written back across a sequence of states driven by the
control unit. The core masters a classic Z80 external bus — a parameterized address bus
(`o_adr`), bidirectional data path (`i_dat`/`o_dat`), and the standard active-low control
strobes (`o_m1_n`, `o_mreq_n`, `o_iorq_n`, `o_rd_n`, `o_wr_n`, `o_rfsh_n`, `o_halt_n`,
`o_busak_n`). Address and data widths are parameterized (`A`, `D`; see [§5](#5-parameters)),
defaulting to the canonical 16-bit address / 8-bit data Z80 shape.

The implemented ISA now covers the base 8-bit load/store, 8- and 16-bit arithmetic/logic,
jumps/branches, stack/subroutine, the full CB-prefix rotate/shift/bit families, the
DD/FD-prefix IX/IY register and indexed-displacement families, and the ED-prefix extended
family (NEG, special loads, 16-bit ADC/SBC, block moves, block search and block I/O), the
shadow register set, interrupt modes 0, 1 and 2, and the undocumented `IXH`/`IXL`/`IYH`/`IYL`
and `SLL` forms that ZEXDOC exercises, the `DD CB` register-copy forms, and flag bits 5
and 3 as ZEXALL checks them, and the MEMPTR register that `BIT n,(HL)` shows, for every
instruction that sets it. IM 0 runs any instruction the device puts on the bus, prefixed
ones included (see [§7.4](#74-notes); how a Z80 reads a prefix's opcode byte there is
assumed, not measured). Bus timing follows the Z80 CPU User Manual T-state by T-state:
every instruction has its total, and every bus cycle starts on the T-state a Z80 starts it on
(see [Instruction T-State Totals](#instruction-t-state-totals)). The software-visible
state, ISA coverage, and external interface are detailed in [§2](#2-programmers-model),
[§7](#7-instruction-set-coverage), and [§6](#6-external-interface) respectively.

`hvl/z80_isa_tb.sv` checks every documented family against the Z80 CPU User Manual, and the
per-mnemonic evidence below points to it.

The core is verified by the instruction-set bench (`hvl/z80_isa_tb.sv`), the directed HVL
testbench (`hvl/z80_tb.sv`), a CP/M exerciser harness for ZEXDOC (`hvl/z80_zex_tb.sv`) and
a bare-metal C software-image regression, all run under Verilator.

**Last verification result (2026-12-13, Verilator 5.052):** `isa_check` PASS (297 of 297 cases at CE_DIV 1
and 6, with no wait states and with up to 6 random wait states a bus cycle); `tstate_check` PASS (110 of 110
at CE_DIV 1 and 6, each bus cycle's start T-state and each refresh checked); `z80_tb` PASS (21 of 21);
`md_tb` and `md_gate3_tb` in `consoles/md` PASS; ZEXALL PASS (all 67 groups, flag bits 5 and 3 included,
one group per image, rerun on rev 1.12); ZEXDOC PASS (all 67 groups, rerun on rev 1.12); `sw_regression`
PASS (4 of 4, SDCC 4.6.0, rebuilt on the host 2026-12-13); `verilator_all` in `consoles/sms` and `ng` PASS
(`ng_gate3_tb` included).

---

## 2. Programmer's Model

### 2.1 Architectural Registers

The architectural register/state storage lives in `hdl/z80_register_file.sv`. All state
resets to `$0000` (the top-level FSM and PC reset to `'0`; see
[§6 Reset Behaviour](#6-external-interface)).

| Register | Width | Reset | Role |
|----------|-------|-------|------|
| `A`    | 8  | `$00`   | Accumulator — primary ALU operand/result. |
| `F`    | 8  | `$00`   | Flag register (see [§2.2](#22-status--flags-register)). |
| `B`    | 8  | `$00`   | General-purpose register; high byte of `BC` pair. |
| `C`    | 8  | `$00`   | General-purpose register; low byte of `BC` pair. |
| `D`    | 8  | `$00`   | General-purpose register; high byte of `DE` pair. |
| `E`    | 8  | `$00`   | General-purpose register; low byte of `DE` pair. |
| `H`    | 8  | `$00`   | General-purpose register; high byte of `HL` pair. |
| `L`    | 8  | `$00`   | General-purpose register; low byte of `HL` pair. |
| `I`    | 8  | `$00`   | Interrupt vector register. |
| `R`    | 8  | `$00`   | Memory-refresh register; incremented by the writeback unit. |
| `SP`   | 16 | `$0000` | Stack pointer. |
| `PC`   | 16 | `$0000` | Program counter; reset/boot vector is `$0000`. |
| `IFF1` | 1  | `0`     | Interrupt-enable flip-flop 1 (interrupt state). |
| `IFF2` | 1  | `0`     | Interrupt-enable flip-flop 2 (interrupt state). |
| `IM`   | 2  | `0`     | Interrupt mode register (interrupt state). |

The 8-bit registers `A F B C D E H L` form the four register pairs `AF`, `BC`, `DE`, `HL`;
`I` and `R` are the interrupt-vector and refresh registers. The interrupt state (`IFF1`,
`IFF2`, `IM`) is implemented together with the interrupt timing described under
[Interrupt Interception and Timing](#interrupt-interception-and-timing).

### 2.2 Status / Flags Register

The Z80 flag register `F` carries six architectural flags exposed per-mnemonic in
[§7](#7-instruction-set-coverage): `S` (sign), `Z` (zero), `H` (half-carry), `P/V`
(parity/overflow), `N` (add/subtract), and `C` (carry).

```text
Bit:  7   6   5   4   3   2   1   0
      S   Z   x   H   x   P/V N   C
```

Bits 5 and 3 (`x`) are the undocumented "XF"/"YF" copy bits; the documented flag semantics
are `S, Z, H, P/V, N, C` as listed per-mnemonic in [§7.2](#72-per-mnemonic-detail). Bits 5 and
3 follow the Z80 where ZEXALL checks them: copies of the result for most instructions, bits
13 and 11 of the result for `ADD HL/IX/IY` and `ADC`/`SBC HL`; for `BIT n,(IX+d)` bits 13 and
11 of the address, for `BIT n,(HL)` of the internal MEMPTR (WZ) register; for `CPI`/`CPD`
bits 1 and 3 of A − (HL) − H, and for `LDI`/`LDD` of A + the byte moved. MEMPTR follows
`memptr_eng.txt` (boo_boo and Vladimir Kladov) for every instruction that sets it: 16-bit
`ADD`/`ADC`/`SBC`, `JR`/`DJNZ`, indexed accesses, `(nn)` and `(BC)`/`(DE)` loads and stores,
`JP`, `CALL`, returns, `RST`, interrupts, `EX (SP)`, `RLD`/`RRD`, I/O (the port address ± 1;
`OUT (n),A` gives `{A, n + 1}`), `CPI`/`CPD` (± 1) and a repeating `LDIR`/`LDDR`/`CPIR`/`CPDR`
(the instruction's address + 1). `INIR`/`INDR`/`OTIR`/`OTDR` set it as `INI`/`IND`/`OUTI`/`OUTD`
each pass, as that document says.

### 2.3 Memory Model & Address Space

The core presents a flat, byte-addressable memory space over the external Z80 bus. The
address bus `o_adr` is `A` bits wide (`A = 16` by default → a `$0000`–`$FFFF` 64 KiB space)
and the data bus is `D` bits wide (`D = 8` by default). Memory and I/O are distinguished by
the `o_mreq_n` and `o_iorq_n` strobes. There is no MMU or address translation. The reset /
boot vector is `$0000`: on reset the program counter `r_pc_q` and the FSM state load `'0`,
so the first instruction fetch is from address `$0000`.

---

## 3. Architecture

`z80` is a multi-cycle, FSM-controlled microarchitecture: there is no instruction pipeline.
The control unit advances a state machine that issues exactly one external bus transaction
per state (fetch → operand fetch → execute → memory/writeback), so each instruction takes a
sequence of cycles rather than one cycle per stage. The datapath is split across focused
helper modules integrated by the top-level `z80.sv`.

### 3.1 Pipeline / Datapath

The top-level `z80.sv` connects the decode, control, bus, ALU, PC, register file, and
writeback helpers into one core. The control FSM (in
`hdl/z80_control_unit.sv`, sequenced by the `r_state_q` register in `z80.sv`) walks states
such as fetch, operand fetch, execute, and memory access. Each FSM state encompasses
multiple T-states (clock cycles), with per-state timing rules for M1 (instruction fetch),
memory/stack access, I/O access, and internal operations. Each state has its Z80 length: M1 fetch cycles are 4 T-states; memory/stack cycles are 3 T-states;
I/O cycles are 4 T-states. WAIT insertion at T2 prolongs memory/I/O access. The refresh cycle
(RFSH strobe) is issued in T3-T4 of every M1 (opcode and prefix fetches, interrupt
acknowledges and the NMI's fetch), with `{I, R}` on the address bus. Every instruction takes its Z80 User Manual (UM0080) T-state total from M1 to M1, and each of its bus cycles starts on the T-state a Z80 starts it on: a timing governor holds a bus cycle back while the Z80 would still be running internal T-states (see [Instruction T-State Totals](#instruction-t-state-totals)); `make tstate_check` measures 110 instructions and interrupt responses bus cycle by bus cycle. Interrupt handling (INT/NMI dispatch via state intercepts) and R-register
increment gating are synchronized to T-state timing. Details are in [§3.3](#33-t-state-bus-timing).

The principal datapath blocks are:

- **Instruction decode** (`hdl/z80_instruction_decode.sv`) — decode of the base, CB, DD/FD, ED and DD/FD CB opcode spaces.
- **ALU** (`hdl/z80_alu.sv`) — produces the result byte, updated flags, and writeback intent
  bits (`o_write_a`, `o_write_flags`) for 8-bit arithmetic/logic, rotates and shifts.
- **PC control** (`hdl/z80_pc_control.sv`) — PC update helper for control-flow instructions.
- **Register file** (`hdl/z80_register_file.sv`) — architectural register/state storage (see
  [§2.1](#21-architectural-registers)).
- **Writeback unit** (`hdl/z80_writeback_unit.sv`) — centralized writeback policy; applies
  execute/memory-read outcomes to register-file write ports and keeps `R`-increment behavior
  in one place.
- **Bus interface** (`hdl/z80_bus_interface.sv`) — drives the external Z80 bus strobes.

### 3.2 Submodule Hierarchy

```mermaid
graph TD
  TOP["z80 (z80.sv)"]
  TOP --> DEC["z80_instruction_decode"]
  TOP --> CTRL["z80_control_unit"]
  TOP --> BUS["z80_bus_interface"]
  TOP --> ALU["z80_alu"]
  TOP --> PC["z80_pc_control"]
  TOP --> RF["z80_register_file"]
  TOP --> WB["z80_writeback_unit"]
  TOP --> PKG["z80_pkg (shared defs)"]
```

### 3.3 T-State Bus Timing

**OI-D1+ Implementation:** The Z80 is a cycle-accurate T-state implementation. Each FSM
state spans a configurable number of T-states (clock cycles), and bus strobes / data latches
are timed to specific T-states within each state. The `r_tstate_q[1:0]` counter in
`z80.sv` tracks the current T-state (0=T1, 1=T2, 2=T3, 3=T4), and the
`z80_bus_interface` module drives strobes conditionally per T-state.

#### T-State Counts Per FSM State

| FSM State | Machine Cycle Type | T-States | M1 | MREQ | IORQ | RD | WR | RFSH | Notes |
|-----------|-------------------|----------|----|----|------|----|----|------|-------|
| S_FETCH, S_PREFIX | Instruction fetch (M1), T1–T2 | 2 (T1–T2) | T1–T2 | T2 | — | T2 | — | — | The opcode is read in T2. The fetch's T3 is `S_DECODE` and its T4 the state after it, which repeats T3's outputs; a prefix byte's T3–T4 is `S_RFSH`. |
| S_DECODE | Fetch T3 (refresh) | 1 | — | T3 | — | — | — | T3 | Address bus shows `{I, R}`. After the final opcode byte of `DD CB d op`, a memory read, it drives no strobe. |
| S_RFSH | Prefix fetch T3–T4 | 2 | — | T3–T4 | — | — | — | T3–T4 | Refresh with `{I, R}`, then the next opcode byte's M1 (`S_PREFIX`) or the `DD CB` displacement (`S_IDX_D`) |
| S_OP_FETCH1, S_OP_FETCH2 | Operand fetch (M2/M3) | 3 (T1–T3); 2 (T1–T2) when `S_EXEC` follows | — | T2–T3 | — | T2–T3 | — | — | Address bus shows i_pc. When `S_EXEC` follows, the byte is read in T2 (as an opcode is) and `S_EXEC` is T3, repeating T2's outputs. |
| S_IDX_D, S_IDX_OP | `DD CB`/`FD CB` displacement and final opcode | 3 (T1–T3) | — | T2–T3 | — | T2–T3 | — | — | Read as memory reads, not M1 cycles |
| S_INT_ACK | Maskable interrupt acknowledge, after the fetch's T1 | 3 (T2, TW, TW) | T2–TW | — | TW–TW | — | — | — | Two automatic wait states, IORQ low in both; the device drives its vector, read as the second ends, and `/WAIT` extends the second. With the fetch's T1 and the T3–T4 that follow, 6 T-states, as on a Z80. |
| S_INT_RFSH | Interrupt acknowledge or NMI fetch T3–T4 | 2 | — | T3–T4 | — | — | — | T3–T4 | Refresh with `{I, R}`; IM 1, IM 2 and NMI then push the PC, and IM 0 with a prefix byte goes on to `S_PREFIX`. IM 0 with an unprefixed instruction goes to `S_DECODE` instead, as a fetch does. |
| S_MEM_RD | Memory read | 3 (T1–T3) | — | T2–T3 | — | T2–T3 | — | — | Address bus shows memory address (HL, IX+d, IY+d, nn); data latched at T3 |
| S_MEM_WR | Memory write | 3 (T1–T3); 2 for `INI`/`IND`/`INIR`/`INDR` | — | T2–T3 | — | — | T2–T3 | — | Address bus shows memory address; data driven T2–T3. For the block inputs `S_LDI_WB` is T3. |
| S_STACK_RD1, S_STACK_RD2 | Stack pop | 3 (T1–T3) | — | T2–T3 | — | T2–T3 | — | — | Address bus shows SP; data latched at T3 |
| S_STACK_WR1, S_STACK_WR2 | Stack push | 3 (T1–T3) | — | T2–T3 | — | — | T2–T3 | — | Address bus shows SP; data driven T2–T3 |
| S_IO_RD | I/O read | 4 (T1–T4) | — | — | T2–T4 | T2–T4 | — | — | Address bus shows port address (BC); data latched at T4 |
| S_IO_WR | I/O write | 4 (T1–T4); 3 for `OUTI`/`OUTD`/`OTIR`/`OTDR` | — | — | T2–T4 | — | T2–T4 | — | Address bus shows port address (BC); data driven T2–T4. For the block outputs `S_LDI_WB` is T4. |
| S_EXEC | Internal operations | 1 (atomic) | — | — | — | — | — | — | No bus transaction of its own: T4 of the M1 before it, or the last T-state of the operand read before it |
| S_LDI_WB | Block-move cleanup | 1 (atomic) | — | — | — | — | — | — | No bus transaction of its own: the last T-state of a block input's memory write or a block output's port write |
| S_PAD | Timing governor | 1 each | — | — | — | — | — | — | Internal T-states: a Z80's, before the next bus cycle or the next fetch. The first after `S_DECODE` is the M1's T4 (refresh). |

#### Instruction T-State Totals

The bus cycles alone are shorter than a Z80 instruction: the Z80's internal cycles (the
5 T-states of a taken `JR`, the 7 of `ADD HL,rr`, the address arithmetic of `(IX+d)`) are
not modelled as states. Since rev 1.6 a governor in `z80.sv` makes each instruction's total
exact instead. `r_tcnt_q` counts the T-states since the instruction's first M1 cycle (wait
states excluded); at `S_DECODE`, `f_t_insn` looks up the UM0080 total from the prefix and
opcode (`f_t_main`, `f_t_ed`, and the `CB`, `DD`/`FD` and `DD CB`/`FD CB` rules), and a taken
`JR cc`/`DJNZ` (+5), a true `CALL cc` (+7) or `RET cc` (+6) and a repeating block instruction
(+5) add their extra T-states. When the instruction would start the next fetch early,
`S_PAD` holds it until the total is reached. Interrupt responses are counted from T1 of the
fetch they replace: NMI 11, IM 1 13, IM 2 19, and in IM 0 the instruction's own total plus
2 (the acknowledge's M1 is 6 T-states, not 4), so 13 for an `RST` and 19 for `CALL nn`. Each extra
`DD`/`FD` prefix in a chain counts as a 4-T-state instruction. `HALT` is not padded.

**Bus-cycle placement (rev 1.12).** A Z80 runs its internal T-states at fixed points: the
M1 of `PUSH`, `RST`, `RET cc` and `DJNZ` is 5 T-states, `CALL nn` waits 1 T-state after its
high operand byte, `INC (HL)` 1 between its read and write, `LD A,(IX+d)` 5 after the
displacement, `DD CB d op` 2 after the opcode byte and 1 after the operand read. The UM0080
breakdown lists them with the machine cycle before them: `PUSH` is 5, 3, 3 and
`LD A,(IX+d)` 4, 4, 3, 5, 3. The governor places each bus cycle the same way. `r_cs_q` holds
the T-state the current bus cycle started on, `r_base_q` its length on the bus (an M1 4, a
memory cycle 3, an I/O cycle 4, an interrupt acknowledge 6), and `r_k_q` its number in the
instruction. `f_ext` gives the internal T-states a Z80 runs after bus cycle k (taken at
`S_DECODE`, from the same prefix and opcode as `f_t_insn`; an NMI's M1 and an IM 1/IM 2
acknowledge add 1). A bus cycle that would start before `r_cs_q + r_base_q + ext` goes
through `S_PAD` first and then on (`r_resume_q`). Internal T-states after the last bus cycle
(`INC rr`, `ADD HL,rr`, a taken `JR`, a repeat) are the `S_PAD` before the next fetch, as
before.

The datapath's own extra states would make some instructions late once every M1 has its
T4: `S_EXEC` after an operand read (`LD A,n`, `LD BC,nn`, `JP nn`, `IN A,(n)`) and
`S_LDI_WB` after the write of `INI` or `OUTI`. Those bus cycles end a T-state early and
the state after them repeats their last T-state's bus outputs (`r_tail_q` in `z80.sv`), so
the read, the write or the M1's refresh lasts as long as on a Z80. An operand read
followed by `S_EXEC` therefore takes its byte in T2, as an opcode fetch does: a memory
must have the byte by then or hold `/WAIT` low.

The address bus during internal T-states is the PC here; a Z80 shows other addresses (often
the last one it used), which matters only to hardware that decodes the address without
`MREQ` or `IORQ`, such as ZX Spectrum memory contention. `hvl/z80_tstate_tb.sv`
(`make tstate_check`) checks 110 cases: each instruction's total and the T-state each of
its bus cycles starts on, written as the UM0080 breakdown, plus the interrupt responses and
five prefixed IM 0 instructions; every refresh must last two T-states. `z80_isa_tb` flags
any instruction whose datapath runs past its total (the governor can only lengthen one).

#### WAIT Signal Insertion

When `i_wait_n` is asserted (active low), the state machine remains in T2 until WAIT is
deasserted. This prolongs every bus cycle: opcode fetches (M1), memory, stack and I/O
reads and writes. An interrupt acknowledge is the exception: IORQ falls only in T3, so a
device cannot ask for wait states earlier, and WAIT holds T3 instead (since 2026-12-06;
before, the acknowledge could not be extended). Formally,
`w_ctrl_wait_stall = !w_tstate_last | (r_tstate_q == w_wait_tstate & w_wait_stall)`, where
`w_wait_stall = ~i_wait_n` and `w_wait_tstate` is T3 in `S_INT_ACK` and T2 otherwise. The
state advance is gated by `!w_ctrl_wait_stall`. No bus cycle ends at a clock enable that
sees WAIT low: an interrupt cannot cut a held fetch short (see below). `isa_check` runs
every case with random wait states.

#### Bus Request (BUSRQ/BUSAK)

`/BUSRQ` is sampled at each clock enable. BUSAK is granted only at a clock enable that
ends a bus cycle (`!w_ctrl_wait_stall`: the last T-state of the state, with no WAIT hold)
or between states, never in the middle of one. Formally,
`w_busak_next = w_busrq_request & (r_busak_q | !w_ctrl_wait_stall)`, registered into
`r_busak_q` on `i_ce`. While `r_busak_q` is set, the core's clock enable
(`w_ce_core = i_ce & !r_busak_q`) is withheld from the top-level state, the T-state counter
and the register file, so the CPU resumes exactly where it stopped; the bus interface sees
`r_busak_q` and drives no strobes. Since 2026-12-06 (rev 1.4): before, a request arriving
mid-cycle aborted the cycle, and the cycle's strobes were issued again after the release,
so a write-sensitive device saw the access twice (the Mega Drive's bank register shifted
twice). `z80_tb`'s mid-cycle test asserts `/BUSRQ` at every clock offset across a program
of fetches, operand reads and writes, and fails if any access is strobed twice. The
Mega Drive (`consoles/md`) is the first system to drive `/BUSRQ`; `sms` and `ng` tie it
high.

#### Refresh (RFSH) Strobe and R-Register Increment

Every M1 (instruction fetch) cycle, the Z80 issues a refresh (RFSH) strobe to keep DRAM
refreshed. The strobe occurs in T3 of the fetch, the decode state, when the address bus shows
`{I, R}`, as on a Z80 (I in the high byte, R in the low):

- **T1–T2 of M1:** Address bus = `i_pc`, `M1_N=0`, `MREQ_N=0` (T2), `RD_N=0` (T2) → opcode fetch
- **T3 of M1 (`S_DECODE`):** Address bus = `{I, R}`, `M1_N=1`, `MREQ_N=0`, `RFSH_N=0`. T4 is
  the state after it (`S_EXEC` or `S_PAD`), which repeats T3's outputs.
- **T3–T4 of a prefix M1 (`S_RFSH`), of an interrupt acknowledge and of the NMI's fetch
  (`S_INT_RFSH`):** the same refresh, for both T-states.

The R-register increments at the end of every M1 (and prefix) cycle. The increment is gated
to the last T-state of S_FETCH/S_PREFIX, so R does not increment during operand fetch,
memory access, or internal-operation states.

R has already counted the M1 (at T2) when the refresh runs, so the bus shows R minus one
in bits 6:0, the value a Z80 shows before its increment. Before rev 1.12 a prefix byte's
fetch ended in T2 with no refresh, and every other refresh lasted one T-state. `make
tstate_check` checks every refresh address against a count of M1 cycles, and that it lasts
two T-states.

#### Interrupt Interception and Timing

During S_FETCH at T1, if INT is pending, the state machine is rerouted to S_INT_ACK
instead of proceeding to S_DECODE. This prevents MREQ and RD from being asserted;
the opcode fetch becomes the acknowledge. An NMI seen at T1 (`r_nmi_take_q`) lets the fetch
complete as the NMI's M1, as on a Z80: the byte is read and ignored, the PC is not
advanced, R counts it, `S_INT_RFSH` refreshes, and after one more T-state (the M1 is 5)
the PC is pushed and `$0066` fetched, 11 T-states in all. Before rev 1.12 the NMI took the
fetch at T1 with no read or refresh. T1 is the only place a fetch takes an interrupt (`w_irq_window` in
`z80.sv`): a request that arrives in T2-T4 waits for the next instruction's T1, so a
fetch on the bus always completes. Before 2026-12-06 such a request forced the fetch's
last T-state and cut it short even while a device held WAIT low; with no wait states
that only re-fetched the opcode after the handler, but a memory still serving the read
saw its cycle vanish.

**Priority:**
1. NMI (non-maskable interrupt) takes precedence over INT (maskable)
2. INT is gated by `IFF1 && !r_ei_delay_q` (one-instruction grace period after EI)
3. Interrupts are accepted only at S_FETCH T1 (or to wake HALT), so WAIT is never cut short

#### Control/Writeback Data Muxing

During T3–T4 of M1, the address bus shows RFSH data (not opcode). To prevent the
`z80_control_unit` from decoding stale data as a new instruction, a placeholder mux
`w_ctrl_dat = i_dat` is provided (infrastructure for future opcode-hold via r_ir_latch_q
latching at T2). Currently, control_unit has already captured the opcode at T2 and stored
it in `r_ir_q`, so T3–T4 data arrival is benign.

---

## 4. Module / File Reference

```text
hdl/
  z80_pkg.sv
  z80.sv
  z80_instruction_decode.sv
  z80_control_unit.sv
  z80_bus_interface.sv
  z80_alu.sv
  z80_pc_control.sv
  z80_register_file.sv
  z80_writeback_unit.sv
hvl/
  z80_tb.sv
  z80_isa_tb.sv
  z80_zex_tb.sv
sw/
  Makefile
  os_monitor.asm
  startup/, tools/
  src/*.c   (workloads; see §8.1)
```

| File | Module | Role | Status |
|------|--------|------|--------|
| `hdl/z80.sv`                     | `z80`                     | Top-level CPU integration — connects decode, control, bus, ALU, PC, register file, and writeback helpers into one core. | **Complete** |
| `hdl/z80_pkg.sv`                 | —                         | Shared opcode/field/type definitions.                                  | **Complete** |
| `hdl/z80_instruction_decode.sv`  | `z80_instruction_decode`  | Decode of the base, CB, DD/FD, ED and DD/FD CB opcode spaces.       | **Complete** |
| `hdl/z80_control_unit.sv`        | `z80_control_unit`        | Control FSM sequencing fetch/execute/memory states.                   | **Complete** |
| `hdl/z80_bus_interface.sv`       | `z80_bus_interface`       | External Z80 bus strobe generation and bus transactions.             | **Complete** |
| `hdl/z80_alu.sv`                 | `z80_alu`                 | ALU and flag helper for 8- and 16-bit arithmetic/logic; produces result byte, updated flags, and writeback intent bits (`o_write_a`, `o_write_flags`). | **Complete** |
| `hdl/z80_pc_control.sv`          | `z80_pc_control`          | PC update helper for control-flow instructions.                      | **Complete** |
| `hdl/z80_register_file.sv`       | `z80_register_file`       | Architectural register/state storage: 8-bit `A F B C D E H L I R`, the shadow set `AF' BC' DE' HL'`, `IX`/`IY`; 16-bit `SP`; interrupt state `IFF1 IFF2 IM`. | **Complete** |
| `hdl/z80_writeback_unit.sv`      | `z80_writeback_unit`      | Centralized writeback policy; applies execute/memory-read outcomes to register-file write ports and keeps `R`-increment behavior in one place. | **Complete** |
| `hvl/z80_tb.sv`                  | `z80_tb`                  | Directed HVL testbench (smoke + multi-program directed regression, SW-image runner). | **Complete** |
| `hvl/z80_tstate_tb.sv`           | `z80_tstate_tb`           | T-state totals and bus-cycle start T-states of 101 instructions, the four interrupt responses and five prefixed instructions run in IM 0 (their total + 2), against the UM0080 machine-cycle breakdown, and every refresh's address and length, at CE_DIV 1 and 6 (`make tstate_check`). | Passing |
| `hvl/z80_isa_tb.sv`              | `z80_isa_tb`              | Self-checking test of every documented instruction family, 297 cases (with NMIs and IM 1 interrupts at random bus phases, and IM 0 running instructions from the bus, and MEMPTR after each instruction that sets it), at CE_DIV 1 and 6, each with no wait states and with 0-6 random wait states a bus cycle from a slow memory (`make isa_check`). | Passing |
| `hvl/z80_zex_tb.sv`              | `z80_zex_tb`              | CP/M harness for ZEXDOC and similar `.COM` exercisers, with a heartbeat (`make zex_check ZEX_IMAGE=<path>`). | ZEXDOC PASS, 67 of 67 (2026-11-08) |

#### `z80.sv`

Top-level CPU integration. Connects the decode, control, bus, ALU, PC, register file, and
writeback helpers into one core.

#### `z80_instruction_decode.sv`

Decode and classification of every documented opcode in the base, CB, DD/FD, ED and
DD/FD CB spaces, plus the undocumented `IXH`/`IXL`/`IYH`/`IYL` and `SLL` forms.

#### `z80_alu.sv`

ALU and flag helper for 8-bit arithmetic/logic, rotates and shifts. Produces:

- result byte
- updated flags
- writeback intent bits (`o_write_a`, `o_write_flags`)

#### `z80_pc_control.sv`

PC update helper for control-flow instructions.

#### `z80_register_file.sv`

Architectural register/state storage:

- 8-bit: `A F B C D E H L I R`
- 16-bit: `SP`
- interrupt state: `IFF1 IFF2 IM`

#### `z80_writeback_unit.sv`

Centralized writeback policy. Applies execute/memory-read outcomes to register file write
ports and keeps `R` increment behavior in one place.

---

## 5. Parameters

One row per `parameter` in the top module `z80` (`hdl/z80.sv`); defaults match the SV source.

| Parameter | Default | Description |
|-----------|---------|-------------|
| `A` | `16` | Address bus width in bits. |
| `D` | `8`  | Data bus width in bits. |

---

## 6. External Interface

The top-level interface of `z80` (`hdl/z80.sv`). Port names carry the `i_`/`o_`/`t_` prefix
exactly as declared, per [`../../../doc/CODING_STANDARDS.md` §3.2](../../../doc/CODING_STANDARDS.md).
All control strobes are active-low (the `_n` suffix). `Width` uses the parameter range
expressions from the SV source.

### 6.1 Clocks and Resets

| Port      | Dir | Width | Description |
|-----------|-----|-------|-------------|
| `i_clk`   | in  | 1     | System clock, rising-edge. |
| `i_rst_n`  | in  | 1     | Active-low asynchronous reset. |
| `i_ce`    | in  | 1     | Clock enable. State changes only on an `i_clk` edge with `i_ce` high, so the core can run at a fraction of `i_clk` in one clock domain (the Neo Geo runs it at master / 6). Tie high to run at `i_clk`. |

### 6.2 Z80 Bus and Control

| Port        | Dir | Width     | Description |
|-------------|-----|-----------|-------------|
| `i_wait_n`  | in  | 1         | Active-low wait request. |
| `i_int_n`   | in  | 1         | Active-low maskable interrupt request. |
| `i_nmi_n`   | in  | 1         | Active-low non-maskable interrupt request. |
| `i_busrq_n` | in  | 1         | Active-low bus request, granted at the end of the current bus cycle (see [§3.3](#bus-request-busrqbusak)). |
| `i_dat`     | in  | `[D-1:0]` | Read data bus. |
| `o_dat`     | out | `[D-1:0]` | Write data bus. |
| `o_adr`     | out | `[A-1:0]` | Address bus. |
| `o_m1_n`    | out | 1         | Machine cycle 1 status (active-low). |
| `o_mreq_n`  | out | 1         | Memory request (active-low). |
| `o_iorq_n`  | out | 1         | I/O request (active-low). |
| `o_rd_n`    | out | 1         | Read strobe (active-low). |
| `o_wr_n`    | out | 1         | Write strobe (active-low). |
| `o_rfsh_n`  | out | 1         | Refresh strobe (active-low). |
| `o_halt_n`  | out | 1         | HALT status (active-low). |
| `o_busak_n` | out | 1         | Bus acknowledge (active-low). |

**Reset Behaviour.** Reset is active-low and asynchronous (`i_rst_n`). The top-level state
register is clocked `always_ff @(posedge i_clk, negedge i_rst_n)`, matching the coding
standard's reset sensitivity. On the falling edge of `i_rst_n`, the FSM enters its fetch
state and the program counter `r_pc_q` loads `'0`, so execution begins from the reset/boot
vector `$0000` (see [§2.3](#23-memory-model--address-space)).

---

## 7. Instruction Set Coverage

This section separates:
- **Implemented**: opcode is decoded in `hdl/z80_instruction_decode.sv` and has
  execute/writeback plumbing.
- **Tested**: exercised by automated tests that currently pass in this workspace.

Validation run summary (2026-11-08, Verilator 5.052):
- `make tstate_check`: **PASS**, 110 of 110 at CE_DIV 1 and 6 (2026-12-12), each bus cycle's start T-state included. With the governor disabled, 81 fail on their totals; on rev 1.11 (totals only), 90 fail on bus-cycle placement.
- `make isa_check`: **PASS**, 297 of 297 cases (2026-12-11) in `hvl/z80_isa_tb.sv` at CE_DIV 1 and 6, with
  no wait states and with `WAIT_MAX` = 6 (2026-12-06): each bus cycle, opcode fetches and
  interrupt acknowledges included, holds `/WAIT` low for 0-6 enabled clocks from its start,
  reads give a garbage byte until then, writes wait for the end, the address and write
  data must hold, and no cycle may end at an enable that saw `/WAIT` low (18,653 cycles
  waited at CE_DIV 1). Two cases fire 40 NMIs and 40 IM 1 interrupts at random master
  clocks into a loop of fetch, memory and I/O cycles and check the handler's count, the
  loop's two counters and the stack. At CE_DIV 1 and `WAIT_MAX` = 6 it fails all 230
  cases with `/WAIT` ignored and with opcode fetches not waiting, and the two interrupt
  cases with interrupts accepted mid-fetch (which pass without wait states, where
  cutting a fetch short was harmless).
  Before `aeed58af` (`BUG-033`), 112 of 227 cases failed. Flags are checked except the
  undocumented bits 5 and 3; T-state counts are not checked.
- `make verilator_all`: **PASS** (`hvl/z80_tb.sv`).
- ZEXDOC: **PASS**, all 67 groups. The full image takes about 11 hours in one process, so
  each group ran from its own copy of `zexdoc.com` whose test table at `$013A` holds that
  one entry; four processes ran them in parallel on one build. `make zex_check` runs the
  unmodified image. ZEXDOC masks flag bits 5 and 3; ZEXALL checks them. Rerun on rev 1.12
  (2026-12-12, GitHub `anotherlin/z80emu`'s `zexdoc.com`, sha256 `34923a7e…af2ae8f`):
  **PASS, 67 of 67 groups**; `alu8r` took about 6¼ hours.
- ZEXALL (2026-12-10, from GitHub `anotherlin/z80emu`'s `zexall.com`, split into one image
  per group the same way): **PASS, 67 of 67 groups**, flag bits 5 and 3 included.
  The longest, `alu8r`, simulates about 2 × 10¹⁰ clocks (several hours). ZEXALL found flag bits 5 and
  3 wrong for `BIT`, `CPI`/`CPD`, `LDI`/`LDD`, `ADD HL/IX/IY` and `CP`, and the missing
  MEMPTR and `DD CB` register-copy forms. Rerun on rev 1.12 (2026-12-12, same image,
  sha256 `6e2da551…8537e8`): **PASS, 67 of 67 groups**; `alu8r` took about 6 hours.
- `make sw_regression`: **PASS** (4 of 4) with SDCC 4.6.0 from `/NAS/tools/sdcc/4.6.0` (2026-11-08;
  rerun on rev 1.12, 2026-12-13).

Evidence in §7.1 is case names in `hvl/z80_isa_tb.sv`. The §7.2 tables still cite the
`hvl/z80_tb.sv` programs and `sw/` workloads used before `BUG-033`. Those passed while many
of these instructions were wrong, so they are not evidence of correctness on their own;
every instruction in §7.2 also has a `z80_isa_tb` case.

### 7.1 Instruction Families

| Family | What it does | Implemented | Tested | Evidence |
|--------|--------------|-------------|--------|----------|
| Control | No-op, halt, and the flag and accumulator operations. | Yes | Yes | `HALT` ends every case; `DAA after ADD`, `DAA after SUB`, `CPL`, `NEG`, `SCF`, `CCF` |
| Load / Store | 8-bit register, immediate and memory loads and stores; 16-bit loads, including `(BC)`, `(DE)` and `(nn)` forms. | Yes | Yes | `LD r,n and LD r,r`, `LD r,(HL)`, `LD A,(BC)`, `LD (nn),HL and LD HL,(nn)`, `LD (nn),BC and LD DE,(nn)` |
| Exchange | `EX DE,HL`, `EX AF,AF'`, `EXX`, `EX (SP),HL`, with the shadow register set. | Yes | Yes | Cases of the same names |
| 8-bit Arithmetic and Logic | `ADD`, `ADC`, `SUB`, `SBC`, `AND`, `OR`, `XOR`, `CP` on a register, immediate or `(HL)`; `INC`/`DEC`. | Yes | Yes | `ADC A,r`, `SBC A,(HL)`, `CP (HL)`, `INC (HL)`, ... |
| 16-bit Arithmetic | `ADD HL,rr`, `ADC HL,rr`, `SBC HL,rr`, `INC rr`, `DEC rr`. | Yes | Yes | Cases of the same names |
| Rotates and Digit Rotates | `RLCA`, `RRCA`, `RLA`, `RRA`, `RLD`, `RRD`. | Yes | Yes | Cases of the same names |
| Jumps and Branches | `JP`, `JR` and `CALL`/`RET` unconditional and on every condition; `JP (HL)`; `DJNZ`; `RST`. | Yes | Yes | `JP cc taken=0/1`, `JR cc taken=0/1`, `CALL cc taken=0/1`, `RET cc taken=0/1` for every condition; `DJNZ`, `RST` |
| Stack | `PUSH`/`POP` of every pair, including `AF`. | Yes | Yes | `PUSH and POP`, `PUSH AF and POP BC` |
| CB Prefix | Rotates, shifts, `BIT`, `SET`, `RES` on a register, `(HL)`, `(IX+d)` and `(IY+d)`. | Yes | Yes | `RLC`, `RRC`, `RL`, `RR`, `SLA`, `SRA`, `SRL`, `BIT 7`, `BIT 0`, `SET 0`, `RES 7`, each in four addressing forms |
| DD/FD Prefix | IX and IY loads, stores, arithmetic and `(IX+d)`/`(IY+d)` addressing. | Yes | Yes | `index_cases` for IX and IY |
| ED Prefix — Block Moves and Search | `LDI`, `LDD`, `LDIR`, `LDDR`, `CPI`, `CPD`, `CPIR`, `CPDR`. | Yes | Yes | Cases of the same names |
| I/O | `IN A,(n)`, `OUT (n),A`, `IN r,(C)`, `OUT (C),r`, and the block forms `INI` to `OTDR`. | Yes | Yes | Cases of the same names, checking the bus cycles |
| Interrupts | `EI`, `DI`, `IM 0/1/2`, maskable interrupt dispatch, NMI, `RETI`, `RETN`. | Yes | Yes | `INT in IM 1, waking HALT`, `INT masked by DI`, `INT in IM 2`, `INT in IM 0 with RST on the bus`, `INT in IM 0 with CALL nn on the bus`, `NMI and RETN` |
| Undocumented | `IXH`/`IXL`/`IYH`/`IYL` in `LD`, `INC`/`DEC` and 8-bit ALU forms; `SLL` (`CB 30`-`37`, `DD`/`FD CB d 36`). | Yes | Yes | ZEXDOC groups 6, 28-31, 48, 50, 59, 60 |
| Undocumented | `DD CB d op` / `FD CB d op` with a register field other than 6: the result is written to memory and copied to the register (`H`/`L`, not `IXH`/`IXL`); flag bits 5 and 3. | Yes | Yes | `(IX+d) copied to B`, `(IY+d) copied to H` for every CB operation; ZEXALL groups (§8) |

### 7.2 Per-Mnemonic Detail

#### Control

| Mnemonic | Operation | Flags | What it does | Impl | Tested | Evidence |
|----------|-----------|-------|--------------|------|--------|----------|
| `NOP` | — | — | Does nothing for one cycle. | Yes | Yes | `hvl/z80_tb.sv` smoke path |
| `HALT` | halts CPU until interrupt | — | Stops the CPU until an interrupt occurs. | Yes | Yes | `hvl/z80_tb.sv` smoke path |
| `EI` | IFF1←1, IFF2←1 | — | Enable maskable interrupts (takes effect after next instruction). | Yes | Yes | DI_EI test |
| `DI` | IFF1←0, IFF2←0 | — | Disable maskable interrupts immediately. | Yes | Yes | DI_EI test |
| `RETI` | PC←stack; IFF1←IFF2 | — | Return from maskable interrupt service routine; restore interrupt state. | Yes | Yes | INT_RETI test |
| `RETN` | PC←stack; IFF1←IFF2 | — | Return from NMI service routine; restore pre-NMI interrupt state. | Yes | Yes | NMI_RETN test |
| `IM 0` | mode←0 | — | Set interrupt mode 0; the interrupting device puts an instruction on the bus, which runs with the PC unchanged; after a prefix byte the rest of the opcode comes in M1 cycles (§7.4). | Yes | Yes | `INT in IM 0 with RST on the bus`, `INT in IM 0 with CALL nn on the bus`, `INT in IM 0 with INC A on the bus`, `INT in IM 0 with ED 44 (NEG) on the bus` and four more prefixed forms |
| `IM 1` | mode←1 | — | Set interrupt mode 1; vectors to fixed address `$0038`. | Yes | Yes | `IM 1`, `INT in IM 1, waking HALT` |
| `IM 2` | mode←2 | — | Set interrupt mode 2; the vector is read from the table at `{I, vector}`. | Yes | Yes | `IM 2`, `INT in IM 2` |

#### Load / Store

| Mnemonic | Operation | Flags | What it does | Impl | Tested | Evidence |
|----------|-----------|-------|--------------|------|--------|----------|
| `LD r,r'` | r ← r' | — | Copies one 8-bit register into another. | Yes | Yes | `hvl/z80_tb.sv` LD matrix program |
| `LD r,n` | r ← n | — | Loads an 8-bit immediate value into a register. | Yes | Yes | `hvl/z80_tb.sv` directed program |
| `LD r,(HL)` | r ← mem[HL] | — | Loads the memory byte at (HL) into a register. | Yes | Yes | `hvl/z80_tb.sv` directed program |
| `LD (HL),r` | mem[HL] ← r | — | Stores a register into the memory byte at (HL). | Yes | Yes | `hvl/z80_tb.sv` directed program |
| `LD (HL),n` | mem[HL] ← n | — | Stores an immediate into the memory byte at (HL). | Yes | Yes | `hvl/z80_tb.sv` directed program |
| `LD A,(nn)` | A ← mem[nn] | — | Loads A from a 16-bit absolute address. | Yes | Yes | `hvl/z80_tb.sv` absolute-address program |
| `LD (nn),A` | mem[nn] ← A | — | Stores A to a 16-bit absolute address. | Yes | Yes | `hvl/z80_tb.sv` absolute-address program |
| `LD rr,nn` | rr ← nn | — | Loads a 16-bit immediate into a register pair. | Yes | Yes | `hvl/z80_tb.sv` stack setup |
| `LD SP,HL` | SP ← HL | — | Copies HL into the stack pointer. | Yes | Yes | `hvl/z80_tb.sv` stack setup |
| `LD (nn),HL` | mem[nn] ← HL | — | Stores HL at a 16-bit absolute address. | Yes | Yes | `sw/src/ld_nn_hl_roundtrip.c` |
| `LD HL,(nn)` | HL ← mem[nn] | — | Loads HL from a 16-bit absolute address. | Yes | Yes | `sw/src/ld_nn_hl_roundtrip.c` |

#### 8-bit Arithmetic and Logic

| Mnemonic | Operation | Flags | What it does | Impl | Tested | Evidence |
|----------|-----------|-------|--------------|------|--------|----------|
| `ADD A,r/n/(HL)` | A ← A + r | S,Z,H,P/V,N,C | Adds a register, immediate, or memory byte to A. | Yes | Yes | `hvl/z80_tb.sv` directed ALU program |
| `SUB r/n/(HL)` | A ← A − r | S,Z,H,P/V,N,C | Subtracts a register, immediate, or memory byte from A. | Yes | Yes | `hvl/z80_tb.sv` directed ALU program |
| `AND r/n/(HL)` | A ← A & r | S,Z,H,P,N | ANDs A with a register, immediate, or memory byte. | Yes | Yes | `sw/src/branch_flags.c` |
| `XOR r/n/(HL)` | A ← A ^ r | S,Z,H,P,N | XORs A with a register, immediate, or memory byte. | Yes | Yes | `hvl/z80_tb.sv` directed ALU program |
| `OR r/n/(HL)` | A ← A \| r | S,Z,H,P,N | ORs A with a register, immediate, or memory byte. | Yes | Yes | `hvl/z80_tb.sv` directed ALU program |
| `CP r/n/(HL)` | A − r (no store) | S,Z,H,P/V,N,C | Compares A against a register, immediate, or memory byte. | Yes | Yes | `sw/src/branch_flags.c` |
| `INC r` | r ← r + 1 | S,Z,H,P/V,N | Increments an 8-bit register by one. | Yes | Yes | `hvl/z80_tb.sv` directed program |
| `DEC r` | r ← r − 1 | S,Z,H,P/V,N | Decrements an 8-bit register by one. | Yes | Yes | `sw/src/branch_corner_cases.c` |
| `INC (HL)` | mem[HL] ← mem[HL] + 1 | S,Z,H,P/V,N | Increments the memory byte at (HL) by one. | Yes | Yes | `hvl/z80_tb.sv` directed program |
| `DEC (HL)` | mem[HL] ← mem[HL] − 1 | S,Z,H,P/V,N | Decrements the memory byte at (HL) by one. | Yes | Yes | `hvl/z80_tb.sv` directed program |

#### 16-bit Arithmetic

| Mnemonic | Operation | Flags | What it does | Impl | Tested | Evidence |
|----------|-----------|-------|--------------|------|--------|----------|
| `INC rr` | rr ← rr + 1 | — | Increments a 16-bit register pair by one. | Yes | Yes | `sw/src/alu_16bit.c` |
| `DEC rr` | rr ← rr − 1 | — | Decrements a 16-bit register pair by one. | Yes | Yes | `sw/src/alu_16bit.c` |
| `ADD HL,rr` | HL ← HL + rr | H,N,C | Adds a 16-bit register pair into HL. | Yes | Yes | `sw/src/alu_16bit.c` |

#### Jumps and Branches

| Mnemonic | Operation | Flags | What it does | Impl | Tested | Evidence |
|----------|-----------|-------|--------------|------|--------|----------|
| `JP nn` | PC ← nn | — | Jumps to a 16-bit absolute address unconditionally. | Yes | Yes | `hvl/z80_tb.sv` |
| `JP (HL)` | PC ← HL | — | Jumps to the address held in HL. | Yes | Yes | `hvl/z80_tb.sv` JP_HL test |
| `JP cc,nn` | if cc, PC ← nn | — | Jumps to nn if the specified flag condition is met. | Yes | Yes | `hvl/z80_tb.sv` conditional branch tests |
| `JR e` | PC ← PC + e | — | Jumps to a signed 8-bit relative offset unconditionally. | Yes | Yes | `sw/src/branch_*.c` |
| `JR cc,e` | if cc (NZ/Z/C/NC), PC ← PC + e | — | Jumps relative if the flag condition is met. | Yes | Yes | `hvl/z80_tb.sv` conditional branch tests; `sw/src/branch_*.c` |
| `DJNZ e` | B ← B − 1; if B≠0, PC ← PC + e | — | Decrements B and branches if non-zero. | Yes | Yes | `hvl/z80_tb.sv` DJNZ test |

#### Stack and Subroutine

| Mnemonic | Operation | Flags | What it does | Impl | Tested | Evidence |
|----------|-----------|-------|--------------|------|--------|----------|
| `PUSH rr` | SP ← SP−2; mem[SP] ← rr | — | Pushes a 16-bit register pair onto the stack. | Yes | Yes | `hvl/z80_tb.sv` stack test; `sw/src/stack_ops.c` |
| `POP rr` | rr ← mem[SP]; SP ← SP+2 | — | Pops a 16-bit value from the stack into a register pair. | Yes | Yes | `hvl/z80_tb.sv` stack test; `sw/src/stack_ops.c` |
| `CALL nn` | Push PC; PC ← nn | — | Saves the return address and calls a subroutine. | Yes | Yes | `sw/src/subroutines.c` |
| `RET` | PC ← Pop | — | Returns from a subroutine by restoring the saved address. | Yes | Yes | `sw/src/subroutines.c` |

#### CB Prefix — Rotate and Shift

| Mnemonic | Operation | Flags | What it does | Impl | Tested | Evidence |
|----------|-----------|-------|--------------|------|--------|----------|
| `RLC r/(HL)` | C ← [7..0] ← old-bit7 | S,Z,H,P,N,C | Rotates a byte left; old bit 7 goes to carry and bit 0. | Yes | Yes | `sw/src/cb_rotates_shifts.c` |
| `RRC r/(HL)` | old-bit0 → [7..0] → C | S,Z,H,P,N,C | Rotates a byte right; old bit 0 goes to carry and bit 7. | Yes | Yes | `sw/src/cb_rotates_shifts.c` |
| `RL r/(HL)` | C ← [7..0] ← old-C | S,Z,H,P,N,C | Rotates a byte left through carry. | Yes | Yes | `sw/src/cb_rotates_shifts.c` |
| `RR r/(HL)` | old-C → [7..0] → C | S,Z,H,P,N,C | Rotates a byte right through carry. | Yes | Yes | `sw/src/cb_rotates_shifts.c` |
| `SLA r/(HL)` | C ← [7..0] ← 0 | S,Z,H,P,N,C | Shifts a byte left; zero fills bit 0. | Yes | Yes | `sw/src/cb_rotates_shifts.c` |
| `SRA r/(HL)` | bit7 → [7..0] → C | S,Z,H,P,N,C | Shifts a byte right; sign bit preserved in bit 7. | Yes | Yes | `sw/src/cb_rotates_shifts.c` |
| `SRL r/(HL)` | 0 → [7..0] → C | S,Z,H,P,N,C | Shifts a byte right; zero fills bit 7. | Yes | Yes | `sw/src/cb_rotates_shifts.c` |

#### CB Prefix — Bit Operations

| Mnemonic | Operation | Flags | What it does | Impl | Tested | Evidence |
|----------|-----------|-------|--------------|------|--------|----------|
| `BIT b,r/(HL)` | Z ← ~bit b | Z,H,N | Tests whether bit b of a register or memory byte is zero. | Yes | Yes | `sw/src/cb_bit_ops.c` |
| `RES b,r/(HL)` | bit b ← 0 | — | Clears bit b in a register or memory byte. | Yes | Yes | `sw/src/cb_bit_ops.c` |
| `SET b,r/(HL)` | bit b ← 1 | — | Sets bit b in a register or memory byte. | Yes | Yes | `sw/src/cb_bit_ops.c` |

### 7.3 Decoded But Not Tested

None of the documented instructions. All of them have a case in `hvl/z80_isa_tb.sv`
([§7.1](#71-instruction-families)). Of the undocumented opcodes, the `IXH`/`IXL`/`IYH`/`IYL`
and `SLL` forms are implemented and checked by ZEXDOC only.

### 7.4 Notes

- The shadow register set (`AF'`, `BC'`, `DE'`, `HL'`) is modeled; `EX AF,AF'` and `EXX`
  swap it.
- IM 2 reads its vector from the table at `{I, vector}`, using the whole vector byte.
- IM 0 runs the instruction the device puts on the bus: the acknowledge's byte is the first
  opcode byte, and the device answers the cycles that follow for the rest; the PC is not
  advanced, so `RST` and `CALL nn` push the interrupted address. After a prefix byte (`CB`,
  `DD`, `ED`, `FD`) the acknowledge refreshes, then the core reads the next opcode byte in a
  normal M1 cycle (MREQ, with a refresh) at the interrupted address, and any displacement and
  operands in memory reads, as for a fetch. The total is the instruction's + 2. The Z80 User
  Manual says only that later bytes come by "a normal memory read sequence"; an M1 cycle for
  a prefix's opcode byte is an assumption, not measured on a Z80.
- `hvl/z80_isa_tb.sv` runs every case at full rate and with `i_ce` high one clock in six,
  as the Neo Geo runs the core. Both must give the same result.
- The software suite currently includes the workloads listed in `sw/src/` (see
  [§8.2](#82-test-cases--workloads)).
- See [§10 Open Items](#10-open-items) for tracked incomplete work.

---


## 8. Verification

The Z80 verification flow has four parts, all under Verilator: the instruction-set bench
(`hvl/z80_isa_tb.sv`, `make isa_check`), the directed HVL regression (`hvl/z80_tb.sv`,
`make verilator_all`), the CP/M exerciser harness for ZEXDOC (`hvl/z80_zex_tb.sv`,
`make zex_check`), and a bare-metal C software-image regression run through `z80_tb`
(`make sw_regression`, `make sw_ci_gate`). There is no UVM environment.

There is no `NO_HVL.md` for `z80` (the stale note was removed in `62e9b6d3`): the unit has an
HVL smoke testbench at `hvl/z80_tb.sv`, and the unit-contract checker
(`../../../tools/check_unit_contract.sh`) is the record of HVL coverage.

### 8.1 Files / Components

| File | Status | Description |
|------|--------|-------------|
| `hvl/z80_tb.sv`            | Passing (21 of 21) | Directed HVL testbench: smoke path, LD matrix, directed ALU/branch/stack programs, and the `+USE_SW_IMAGE`/`+SW_MEM_INIT` software-image runner. Fixed memory loading with robust `$sscanf` parsing (OI-I1). |
| `hvl/z80_isa_tb.sv`        | Passing  | Every documented instruction family, 297 cases, checked against the Z80 CPU User Manual at CE_DIV 1 and 6; 39 check MEMPTR against `memptr_eng.txt`. Flags exclude bits 5 and 3; T-states are checked by `z80_tstate_tb`. |
| `hvl/z80_zex_tb.sv`        | ZEXDOC PASS, 67 of 67 (2026-12-12, rev 1.12); ZEXALL PASS, 67 of 67 (2026-12-12, rev 1.12) | Loads a CP/M `.COM` image at `$0100` and services BDOS calls 2 and 9, printing to the log, for ZEXDOC. |
| `sw/Makefile`              | Working | Bare-metal Z80 C build flow (`sdcc`/`sdasz80`/`makebin`) producing `.ihx`/`.bin`/`_mem_init.svh`. |
| `sw/src/halt_test.c`       | Workload | Minimal test: immediate HALT instruction. Verifies HALT opcode execution (halt_n goes low). |
| `sw/src/main.c`            | Workload | Basic sanity check (NOP, HALT). |
| `sw/src/os_simple.c`       | Workload | Simplified OS: GPIO I/O operations, memory read/write, explicit HALT. Demonstrates peripheral access. |
| `sw/src/os_monitor.c`      | Workload | Full-featured OS: memory management, task scheduler skeleton, GPIO I/O with multiple test sequences. Comprehensive peripheral demo. |
| `sw/src/branch_load_store.c` | Workload | 8/16-bit load/store operations. |
| `sw/src/branch_flags.c`    | Workload | Flag update semantics (S, Z, P/V, C). |
| `sw/src/branch_corner_cases.c` | Workload | Boundary conditions and edge cases. |
| `sw/src/alu_16bit.c`       | Workload | 16-bit arithmetic (ADD HL, INC/DEC rr). |
| `sw/src/stack_ops.c`       | Workload | Stack operations (PUSH/POP on all register pairs). |
| `sw/src/cb_rotates_shifts.c` | Workload | CB-prefix rotate/shift (RLC/RRC/RL/RR/SLA/SRA/SRL) on all registers and `(HL)`. |
| `sw/src/cb_bit_ops.c`      | Workload | CB-prefix bit manipulation (BIT/RES/SET) on all bit positions. |
| `sw/src/subroutines.c`     | Workload | CALL/RET/RST subroutine execution with nested calls. |

**Toolchain / prerequisites.** [Verilator](https://verilator.org) 5.x with `--timing`
(the flow uses 5.052 from `/NAS/tools` when present); Python ≥ 3.9. The software harness additionally requires `sdcc`,
`sdasz80`, `makebin`, and `python3`.

The `sw/` folder provides a bare-metal Z80 C build flow to generate software images that
exercise the implemented ISA in simulation. Build outputs are placed in `sw/out/`
(`z80_<program>.ihx` Intel HEX, `z80_<program>.bin` raw binary, and
`z80_<program>_mem_init.svh` memory-assignment include). `sw/out/` is generated collateral
and is intentionally git-ignored. The generated `*_mem_init.svh` file contains lines like
`mem[16'h0000] = 8'hXX;` for easy inclusion in HVL memory-preload blocks.

### 8.2 Test Cases / Workloads

One row per software-image workload run through `hvl/z80_tb.sv` (the directed HVL programs
inside the testbench are listed by name in the [§7.2](#72-per-mnemonic-detail) Evidence
columns).

| Test | Description | Status |
|------|-------------|--------|
| `halt_test`         | Minimal test: immediate HALT instruction. | PASS |
| `main`              | Basic sanity check (NOP, HALT). | PASS |
| `branch_load_store` | 8/16-bit load/store operations. | PASS |
| `branch_flags`      | Flag update semantics (S, Z, P/V, C). | PASS |
| `branch_corner_cases` | Boundary conditions and edge cases. | PASS |
| `alu_16bit`         | 16-bit arithmetic (ADD HL, INC/DEC rr). | PASS |
| `stack_ops`         | Stack operations (PUSH/POP on all register pairs). | PASS |
| `cb_rotates_shifts` | CB-prefix rotate/shift (RLC/RRC/RL/RR/SLA/SRA/SRL) on all registers and `(HL)`. | PASS |
| `cb_bit_ops`        | CB-prefix bit manipulation (BIT/RES/SET) on all bit positions. | PASS |
| `subroutines`       | CALL/RET/RST subroutine execution with nested calls. | PASS |
| `ld_nn_hl_roundtrip` | `LD (nn),HL` / `LD HL,(nn)` absolute-address roundtrip (CI gate). | PASS |

**Current Harness Status.**

- Directed HVL regression: 21 of 21 (19 directed programs, the BUSRQ/BUSAK test and the
  BUSRQ mid-cycle no-duplicate test).
- `make sw_ci_gate` runs `cb_rotates_shifts`, `alu_16bit` and `ld_nn_hl_roundtrip`;
  `make sw_regression` passes 4 of 4 with SDCC 4.6.0.
- `os_simple.c`, `os_monitor.c`, `test_halt.c` and `test_simple.c` build but are
  demonstrations, not checked workloads.

### 8.3 How to Run

#### Software Tools Installation

Install the Z80 software compiler/simulation chain used by this flow.

```bash
# Ubuntu / Debian
sudo apt-get update
sudo apt-get install -y make python3 verilator sdcc   # needs Verilator 5.x for --timing
```

Software build scripts for this CPU are in `sw/`:

```bash
cd iadtm_ip/units/cpu/zil_z80/sw
make toolcheck
make all
```

Check tool availability:

```bash
make --version
python3 --version
verilator --version
sdcc --version
sdasz80 --help
makebin --help
```

```bash
cd iadtm_ip/units/cpu/zil_z80
make verilator_all    # Verilator directed HVL regression
make isa_check        # every documented instruction family, at CE_DIV 1 and 6, with and without wait states
make zex_check ZEX_IMAGE=/path/to/zexdoc.com   # CP/M exerciser; the image is not in the repo
make sw_all           # build C software images
make sw_ci_gate       # software CI gate (cb_rotates_shifts, alu_16bit, ld_nn_hl_roundtrip)
make sw_regression    # software-image regression (sw/tools/run_sw_regression.sh)
make clean
```

The software-image regression matrix (`bash sw/tools/run_sw_regression.sh`) builds and runs
the testbench against all configured software programs: `main`, `branch_load_store`,
`branch_flags`, `branch_corner_cases`, `alu_16bit`, `stack_ops`, `cb_rotates_shifts`,
`cb_bit_ops`, `subroutines`.

Build targets in detail (from `iadtm_ip/units/cpu/zil_z80`):

```bash
make sw_all           # build software images (or: make -C sw all)
make sw_all_images    # build all software images
```

To run the testbench directly against a software image with plusargs (after `make sw_all`):

```bash
verilator --binary --timing -sv -Wno-fatal --top-module z80_tb --Mdir obj_dir_z80_sw -o Vz80_tb \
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

obj_dir_z80_sw/Vz80_tb +USE_SW_IMAGE +SW_MEM_INIT=sw/out/z80_main_mem_init.svh
```

Expected pass marker:

- `[z80_tb] SW IMAGE TEST PASS`

---

## 9. Synthesis Results

### 9.1 Flow

The `z80` core is synthesized with LibreLane for the `sky130hd` platform. The results below
are from the run generated on **2026-10-17**. The synthesis report and final metrics are under
`runs/z80_native/06-yosys-synthesis/` and `runs/z80_native/final/`.

### 9.2 Mapped Synthesis (sky130hd)

From the final LibreLane synthesis statistics and metrics. `z80_pnr.log` is from an older
placement run (2026-07-22), so its placement instance and area figures do not describe this
synthesis run.

| Metric | Value | Source |
|--------|-------|--------|
| `Platform` | `sky130hd` | `runs/z80_native/06-yosys-synthesis/config.json` |
| `Liberty corner` | `sky130_fd_sc_hd__tt_025C_1v80.lib` (`tt_025C_1v80`) | `runs/z80_native/06-yosys-synthesis/config.json` |
| `Total cells` | 4550 | `runs/z80_native/final/metrics.csv`, `runs/z80_native/06-yosys-synthesis/reports/stat.rpt` |
| `Chip / cell area (µm²)` | `45427.3184` (mapped synthesis area) | `runs/z80_native/final/metrics.csv`, `runs/z80_native/06-yosys-synthesis/reports/stat.rpt` |
| `Sequential area (µm² / %)` | `6332.3232` (`13.94%`) | `runs/z80_native/06-yosys-synthesis/reports/stat.rpt` |
| `sky130_fd_sc_hd__dfrtp_*` (async-reset posedge DFF) | 223 (`dfrtp_2`) | `runs/z80_native/06-yosys-synthesis/reports/stat.rpt` |
| `sky130_fd_sc_hd__dfxtp_*` (plain posedge DFF) | 0 | `runs/z80_native/06-yosys-synthesis/reports/stat.rpt` |
| `sky130_fd_sc_hd__dfstp_*` (async-set posedge DFF) | 18 (`dfstp_2`) | `runs/z80_native/06-yosys-synthesis/reports/stat.rpt` |
| `Total FFs` | 241 (sum of the three cell counts above) | `runs/z80_native/06-yosys-synthesis/reports/stat.rpt` |

### 9.3 Pre-layout Register-to-Register Timing

The post-run hook runs OpenSTA after `make librelane_synth` or `make librelane`. Results below
are from the mapped synthesis netlist, using the clock period and exact Liberty path from the
LibreLane run configuration. Re-run manually with `make z80_sta`; the Tcl is
[tools/z80_sta.tcl](tools/z80_sta.tcl), and it writes
`doc/z80_sta.rpt` (generated, not committed).

This is a pre-layout register-to-register estimate only: it has no placement or routing
parasitics, clock uncertainty, or input/output delay constraints, and is not signoff timing.

| Metric | Value | Source |
|--------|-------|--------|
| Configured clock period | 10.0 ns | `runs/z80_native/resolved.json` |
| Worst setup slack @ 10 ns | +1.7941 ns (MET) | `z80_sta.rpt` |
| Worst hold slack | +0.4593 ns (MET) | `z80_sta.rpt` |
| Minimum clock period (ideal-clock estimate) | 8.21 ns | `z80_sta.rpt` |
| Maximum frequency estimate | 121.86 MHz | `z80_sta.rpt` |
| Setup TNS | 0.0000 ns | `z80_sta.rpt` |

### 9.4 Die Layout Visualization (Place & Route)

This section now uses a generated image from the physical DEF rather than an ASCII diagram.

- Flow entry point: [Makefile](Makefile) (`make librelane`)
- Renderer: [tools/render_layout_from_def.py](tools/render_layout_from_def.py)
- Output image: [doc/z80_layout_panel.png](doc/z80_layout_panel.png)

The full `make librelane` target runs the renderer automatically after a flow attempt when a
placed DEF is available, consuming it and refreshing the checked-in PNG. This includes cases
where a later physical-design stage fails after placement. Synthesis-only runs do not produce a
placed DEF and do not regenerate the visualization.

![z80 layout panel](doc/z80_layout_panel.png)

### 9.5 Routed Layout on Nangate45

![z80 routed on Nangate45: the whole die and a close-up](doc/z80_layout_nangate45.png)

The core placed and routed on 2026-12-22 with OpenROAD-flow-scripts (commit `2f6e9c9bd`) and
the Nangate45 open cell library. Left, the whole die; right, a 12 x 12 µm close-up near its
centre, with the transistors under the wiring. Nangate45 is a 45 nm teaching library: it can't
be manufactured, and only its typical corner was timed.

| Metric | Value |
|--------|-------|
| Die | 206 x 206 µm |
| Cells, without fill and tap cells | 10,488 (388 sequential) |
| Cell area, without fill and tap cells | 14,080 µm² |
| Clock | 10 ns; inputs and outputs each given 2 ns outside the core |
| Worst setup slack | +5.02 ns |
| Worst hold slack | +0.043 ns (0.05 ns uncertainty) |
| Routing rule violations (the router's own check) | 0 |
| Electrical limits exceeded | 2 over maximum capacitance |

Timing uses the wiring's extracted resistance and capacitance. No sign-off design-rule or
layout-versus-schematic check was run. The picture is not refreshed by `make librelane`.

---

## 10. Open Items

All known gaps are tracked here. Items are removed when closed and recorded in
[§11 Revision History](#11-revision-history).

None are open. New gaps are tracked in [`ISSUES.md`](../../../../ISSUES.md); the last, `FEAT-052`,
closed in rev 1.12.


References:
- https://goliath32.com/blog/z80.html
- https://github.com/sbelectronics/nostos?tab=readme-ov-file

---

## Design Gates

The staged build ladder below records how this core was brought up, gate by
gate — the same framework used across the `iadtm_ip` CPU family. Every gate that
has been passed stays listed and is marked **Complete**; remaining refinements
are collected in the Roadmap Ladder and cross-referenced to
[§10 Open Items](#10-open-items).

### Staged Design Gates

- Gate 0 — external interface and top-level skeleton ([§6](#6-external-interface)). **Complete.**
- Gate 1 — architectural state (register file + interrupt state; [§2.1](#21-architectural-registers)). **Complete.**
- Gate 2 — fetch/decode front end (base + CB/DD/FD/ED prefix decode; [§4](#4-module--file-reference)). **Complete.**
- Gate 3 — baseline execution (multi-cycle control FSM, base 8-bit load/store/ALU; [§3](#3-architecture)). **Complete.**
- Gate 4 — 16-bit arithmetic, stack/subroutine, and jumps/branches ([§7.1](#71-instruction-families)). **Complete.**
- Gate 5 — CB-prefix rotate/shift/bit family ([§7.1](#71-instruction-families)). **Complete.**
- Gate 6 — DD/FD-prefix IX/IY register and `(IX+d)`/`(IY+d)` indexed families ([§7.1](#71-instruction-families)). **Complete.**
- Gate 7 — ED-prefix extended family (NEG, special loads, 16-bit ADC/SBC, block moves, I/O, IM) ([§7.1](#71-instruction-families)). **Complete.**
- Gate 8 — interrupt/exception model (EI/DI/RETI/RETN, INT/NMI dispatch, IFF1/IFF2; [§3.3](#33-t-state-bus-timing)). **Complete.**
- Gate 9 — cycle-accurate T-state bus timing (per-state T-counts, WAIT insertion, RFSH; [§3.3](#33-t-state-bus-timing)). **Complete.**
- Gate 10 — bus arbitration (BUSRQ/BUSAK DMA hand-off; rev 0.6). **Complete.**
- Gate 11 — verification baseline (21/21 directed HVL, 230-case `isa_check`, ZEXDOC, software-image regression; [§8](#8-verification)). **Complete.**
- Gate 12 — synthesis closure (sky130hd mapped synthesis + OpenSTA + die layout; [§9](#9-synthesis-results)). **Complete.**

### Completed Gates

Gates 0–12 are all **Complete** — see the per-gate cross-references above and
[§11 Revision History](#11-revision-history). Gates 0-12 were marked complete before
`BUG-033` found that much of the documented instruction set was missing; Gate 14a records
that fix. See [§10 Open Items](#10-open-items) for what remains.

### Roadmap Ladder

Remaining refinements (enhancements beyond the passing baseline, not tracked
defects):

- Gate 13 — shadow-register set. **Complete** in `aeed58af` (`BUG-033`).
- Gate 14 — IM 2 vector-table dispatch and an IORQ+M1 interrupt-acknowledge cycle. **Complete** in `aeed58af`; the acknowledge has its 6 T-states since rev 1.7.
- Gate 14a — full documented instruction set, checked by `make isa_check` (233 cases), and a clock enable (`i_ce`). **Complete** in `aeed58af`; ZEXDOC passes after the fixes in rev 1.2.
- Gate 15 — RFSH driving `{I, R}` ([§3.3](#33-t-state-bus-timing)). **Complete** in rev 1.7. The rest of [§10](#10-open-items) closed with `FEAT-052` in rev 1.12.

---

## 11. Revision History

Newest entries on top. Update each _pending_ / _TBD_ row with the real date and commit
hash after `git commit`.

| Rev | Date | Commit | Summary | Resolved Issues |
|-----|------|--------|---------|------------------|
| 1.17 | 2026-12-22 | `23f4d8d6b` | **Routed layout picture on Nangate45.** New section with the picture and the layout's size and timing at 10 ns (typical corner). No RTL change. | |
| 1.16 | 2026-12-14 | `90b296d3` | Questa 2021.1 compiles the core again: `f_ext`'s `{f_ext_main(op)[14:0], 3'b0}` (a part-select of a function call) crashed vopt's code generator; it is now `f_ext_main(op) << 3`, the same value. `questa_all` passes here and in `consoles/sms`, `md` and `ng`; Verilator `verilator_all` and `sw_regression` (4 of 4) pass. | `VER-061` |
| 1.15 | 2026-12-13 | `4a6f2aa6` | `sw_regression` (4 of 4) and `verilator_all` in `consoles/sms` and `ng` pass on rev 1.12, with SDCC 4.6.0 rebuilt on the host; every check rev 1.12 left unrun has now run. | |
| 1.14 | 2026-12-12 | `2003f83e` | ZEXDOC passes on rev 1.12, 67 of 67 groups (one group per image, four processes in parallel). | |
| 1.13 | 2026-12-12 | `505167ba` | ZEXALL passes on rev 1.12, 67 of 67 groups, flag bits 5 and 3 included (one group per image, four processes in parallel). | |
| 1.12 | 2026-12-12 | `9cf2311d` | **`FEAT-052` closed: bus cycles start where a Z80 starts them.** The governor placed internal T-states only at the end of an instruction; now `f_ext` gives a Z80's internal T-states after each bus cycle (`PUSH`'s 5-T M1, 1 after `CALL`'s high byte, 5 after an `(IX+d)` displacement ...), and `S_PAD` holds each bus cycle back to its start (`r_cs_q`, `r_base_q`, `r_k_q`, `r_resume_q`). Every M1 has its T4: a prefix byte refreshes in the new `S_RFSH`, and the state after `S_DECODE` repeats the refresh. An operand read followed by `S_EXEC` takes its byte in T2 and `S_EXEC` is its T3; the memory write of `INI`/`IND` and the port write of `OUTI`/`OUTD` end a T-state early and `S_LDI_WB` is their last (`r_tail_q` repeats the bus outputs). The NMI's M1 is now a full fetch with a refresh (5 T-states), not 1. `S_DECODE` after `DD CB d op`'s opcode read no longer drives a refresh. `z80_tstate_tb` checks every case's bus-cycle start T-states against the UM0080 breakdown ("4,3,5,3") and that every refresh is two T-states; on rev 1.11, 90 of its 110 cases fail on placement and 269 of 276 refreshes last one T-state. `tstate_check` 110 of 110 at CE_DIV 1 and 6, `isa_check` 297 of 297 in four configurations, `z80_tb` 21 of 21, `md_gate3_tb` and `md_tb` pass; ZEXALL, `sw_regression`, `sms` and `ng` not run (no SDCC on this host). | `FEAT-052` |
| 1.11 | 2026-12-11 | `79ddf0f4` | **`FEAT-052` part: IM 0 runs prefixed instructions.** A `CB`, `DD`, `ED` or `FD` on the bus in IM 0 was taken as `RST 38h`. Now the acknowledge sets `r_prefix_q` and `r_im0_q`, refreshes in `S_INT_RFSH`, and goes to `S_PREFIX`: the next opcode byte comes in a normal M1 cycle, and any displacement and operands in memory reads, all with the PC held at the interrupted address, which the device answers. The M1 cycle for that byte is an assumption (the Z80 User Manual says only "a normal memory read sequence"). `X_INT_IM0` no longer pushes the PC. `z80_isa_tb` replaces its `RST 38h` case with five (`ED 44`, `CB 07`, `DD 21 nn`, `DD CB d C6`, `ED 4B nn`; 297 cases), and its IM 0 device now answers M1 reads and is disarmed at reset (a case could be answered by the last case's device). `z80_tstate_tb` gains the same five, at their total + 2: 110 of 110 at CE_DIV 1 and 6, refresh addresses included. All ten fail on rev 1.10. `isa_check` in four configurations, `z80_tb`, `md_gate3_tb` and `md_tb` pass; `sw_regression`, `sms` and `ng` not run (no SDCC on this host). | `FEAT-052` (part) |
| 1.10 | 2026-12-11 | `c4d7abd0` | **`FEAT-052` part: MEMPTR for every instruction that sets it.** Following `memptr_eng.txt` (boo_boo, Vladimir Kladov): returns, `RST` and interrupts (IM 0 with a prefix, IM 1, IM 2, NMI) set it to the address they jump to; `EX (SP),HL/IX/IY` to the value from the stack; `LD A,(BC)/(DE)` to rr + 1 and `LD (BC)/(DE),A` to `{A, rr + 1}` low byte; I/O to the port address + 1 (`IND`, `OUTD`: − 1; `OUT (n),A`: `{A, n + 1}`), taken from the bus, where `INI` drives BC before B counts down and `OUTI` after; `CPI`/`CPD` to MEMPTR ± 1; a repeating `LDIR`/`LDDR`/`CPIR`/`CPDR` to the instruction's address + 1. `z80_isa_tb` reads MEMPTR (`dut.r_wz_q`) after 38 programs and through `BIT 0,(HL)`'s flag bits 5 and 3 in one more: 294 cases; 35 of the new ones fail on rev 1.9 (the other 4 check that MEMPTR is left alone). `isa_check` 294 of 294 in four configurations, `tstate_check` 105 of 105 at CE_DIV 1 and 6, `z80_tb` 21 of 21, and `md_gate3_tb` and `md_tb` in `consoles/md` pass (Verilator 5.052). `sw_regression` and the `sms` and `ng` benches were not run: SDCC is not installed on this host. | `FEAT-052` (part) |
| 1.9 | 2026-12-10 | `19c2b5b8` | ZEXALL passes, 67 of 67 groups. | |
| 1.8 | 2026-12-10 | `309f81f3` | **`FEAT-052` part: the `DD CB` register-copy forms, flag bits 5 and 3, and MEMPTR, checked by ZEXALL.** `DD CB d op`/`FD CB d op` with a register field other than 6 write the result to memory and copy it to the register (two new `isa_check` cases per CB operation: 255 cases). Flag bits 5 and 3: `ADD HL/IX/IY` from bits 13 and 11 of the result (they were kept), `CP` from the operand, `CPI`/`CPD` from A − (HL) − H, `LDI`/`LDD` from A + the byte moved, `BIT n,(IX+d)` from the address and `BIT n,(HL)` from a new MEMPTR (WZ) register, which 16-bit `ADD`/`ADC`/`SBC`, `JR`/`DJNZ`, indexed accesses, `(nn)` loads and stores, `JP`, `CALL` and `RLD`/`RRD` set. ZEXALL: 19 of 67 groups run, all pass. `isa_check` 255 of 255 in four configurations, `tstate_check`, `sw_regression` and `verilator_all` in `consoles/sms`, `md` and `ng` pass (Verilator 5.052). | |
| 1.7 | 2026-12-09 | `2d592174` | **`FEAT-052` part: IM 0 runs the instruction on the bus, a 6-T-state acknowledge, the `{I, R}` refresh address, and the full IM 2 vector.** IM 0 takes the acknowledge's byte as the opcode and decodes it (`r_im0_q`), with the PC left at the interrupted address for the opcode and its operand reads, which the device answers; its total is the instruction's plus 2. A prefix byte on the bus is taken as `RST 38h`. `IFF1`/`IFF2` now clear as the acknowledge ends, not at the stack write, since an IM 0 instruction need not push. The acknowledge is T1 (the fetch's), T2 and two automatic wait states with IORQ low in both (the vector read as the second ends; `/WAIT` extends it), then T3–T4 refresh in new state `S_INT_RFSH` (20): 6 T-states, as on a Z80. Refresh cycles drive `{I, R}`, with R before its M1 increment, instead of the PC. IM 2 reads its table at `{I, vector}` with the whole vector byte (bit 0 was forced low). `z80_isa_tb` gains three IM 0 cases (`CALL nn` with device-supplied operands, `INC A`, a prefix byte; the first two fail on rev 1.6): 233 of 233 in all four configurations. `z80_tstate_tb` checks every refresh address (220 cycles) and two IORQ T-states in each acknowledge: 105 of 105 at CE_DIV 1 and 6. `sw_regression` and `verilator_all` in `consoles/sms`, `md` and `ng` pass. | `FEAT-052` (part) |
| 1.6 | 2026-12-09 | `94a05f1a` | **UM0080 T-state totals.** Measured against the Z80 User Manual, 74 of 82 instructions had wrong T-state counts at any clock enable: separate decode and execute states added 1–2 T-states after each 4-T-state fetch, and internal cycles were missing. The opcode fetch now ends in T2, `S_DECODE` is its T3 (refresh) and the first execute state its T4, so the bus cycles never run past the Z80's; a governor (`r_tcnt_q`, `f_t_insn`, new state `S_PAD` = 19) then holds the next fetch until the instruction reaches its UM0080 total, including taken branches, true `CALL cc`/`RET cc`, block repeats, chained prefixes and the NMI, IM 0, IM 1 and IM 2 responses. The T-state counter now gives `/WAIT` priority over the end of an M-cycle (the fetch ends in T2, the T-state `/WAIT` extends). New `hvl/z80_tstate_tb.sv` (`make tstate_check`): 105 of 105 at CE_DIV 1 and 6; 81 fail with the governor disabled. `z80_isa_tb` counts instructions that run past their total (none; a lowered table entry is caught). `isa_check` (230 cases, 4 configurations), `sw_regression` (4 of 4) and `verilator_all` in `consoles/sms`, `md` and `ng` pass. Bus-cycle placement inside an instruction still differs from a Z80. | `FEAT-038` (Z80 part) |
| 1.5 | 2026-12-07 | `6cb6f4d9` | **Documentation accuracy pass.** The "phase-1"/"phase-2" and Scaffold labels are gone (every block is complete); decode covers every documented opcode space; the file tree lists the ISA and ZEXDOC benches; isa_check is 230 cases throughout; RFSH drives the PC, not R, as §10 says; the harness notes drop the OI-V2 history; §10 is tracked as `FEAT-052`. | |
| 1.4 | 2026-12-06 | `732d38d2` | **BUSRQ no longer aborts a bus cycle.** The Mega Drive's Gate 3 found that `/BUSRQ` arriving mid-cycle cut the cycle short and, after the release, issued its strobes again: the Mega Drive's write-only bank register shifted twice and its Z80 ran off into the window. BUSAK is now granted only at a clock enable that ends a bus cycle (`w_busak_next`), and while it is held the core's clock enable (`w_ce_core`) is withheld from the top-level state and the register file, so the CPU resumes exactly where it stopped. `w_busak_assert` and `w_busak_hold` are gone. `z80_tb` gains a mid-cycle test: `/BUSRQ` at each of 48 clock offsets, held 1 or 5 clocks, across fetches, operand reads and writes; every byte must be read once and every write strobed once. It fails with the grant ungated by the cycle end. `isa_check` (230 cases, with and without wait states) and `z80_tb` (21 of 21) pass. `sms` and `ng` tie `/BUSRQ` high and are unchanged. Needed by the Mega Drive (`FEAT-047`). | — |
| 1.3 | 2026-12-06 | `4248c380` | **`/WAIT` verified, and the interrupt acknowledge made extendable.** `z80_isa_tb` gains `WAIT_MAX`: a slow memory holds `/WAIT` low for 0 to `WAIT_MAX` enabled clocks from the start of every bus cycle, returns a garbage byte until then, does writes only at the end, and checks that the address and write data hold. `isa_check` now also runs all 228 cases at CE_DIV 1 and 6 with `WAIT_MAX` = 6, and they pass: opcode fetches, memory, stack and I/O cycles all wait (the README's note that M1 cycles were never extended was stale). The interrupt acknowledge could not be extended, since WAIT was sampled in T2 and IORQ falls in T3; WAIT now holds T3 there (`w_wait_tstate` in `z80.sv`), which fixed IM 0 with `RST` under wait states. The bench fails with `/WAIT` ignored and with opcode fetches not waiting. The Neo Geo's M ROM port then found a second fault: an NMI or INT arriving in T2-T4 of a fetch forced its last T-state and cut it short, even with `/WAIT` low. Interrupts are now accepted only at T1 of a fetch (`w_irq_window`); the bench's slow memory became race-free (nonblocking state) and flags any cycle that ends while `/WAIT` is low, and two cases fire NMIs and IM 1 interrupts at random bus phases (230 cases), which fail with interrupts accepted mid-fetch. `z80_tb` and `sw_ci_gate` pass. Needed by the Neo Geo's M ROM port (`FEAT-038`). | — |
| 1.2 | 2026-11-08 | `23524f15` | **BUG-033 closed: ZEXDOC passes, 67 of 67 groups.** ZEXDOC found three faults. (1) After `CB` or `ED`, a byte with a prefix value was taken as another prefix, so `CB CB`/`DD`/`ED`/`FD` (SET 1,E; SET 3,L; SET 5,L; SET 7,L) ran wrong; now only `DD` and `FD` chain (`z80_control_unit.sv`, `z80_instruction_decode.sv`). (2) `SLL` (`CB 30`-`37`) decoded as a no-op; added `X_SLL_R`. (3) `DD`/`FD` before an opcode with no index form ran as a no-op; it now runs unprefixed, with `H`/`L` meaning `IXH`/`IXL` or `IYH`/`IYL` in register-only forms (`w_hl_idx` in `z80.sv`, `i_hl_idx` in `z80_register_file.sv`). `isa_check` (228 cases at CE_DIV 1 and 6), `sw_regression` and the `sms` `verilator_check_all` pass. | `BUG-033` |
| 1.1 | 2026-11-08 | `f4c5a2c8` | README brought in line with `aeed58af`: `i_ce` in the port list, the new FSM states, instruction tables pointing at `z80_isa_tb`, and the open items listed in §10. | `BUG-033` (README part) |
| 1.0 | 2026-11-07 | `aeed58af` | **BUG-033: documented instruction set and clock enable.** Many documented opcodes decoded as no-ops or had no effect: 112 of 227 cases in the new `hvl/z80_isa_tb.sv` failed. Added conditional `CALL`/`RET`, `ADC`/`SBC A`, `DAA`, the shadow registers, `RST`, block search and block I/O, `IN A,(n)`/`OUT (n),A`, `(HL)` and `DD`/`FD CB` bit operations, IM 0 and IM 2 dispatch, and the `i_ce` clock enable. All 228 cases pass at CE_DIV 1 and 6; `z80_tb` and the `sms` benches pass. Added the ZEXDOC harness `hvl/z80_zex_tb.sv`. | `BUG-033` (RTL part) |
| 0.9 | 2026-07-02 | `9119c327` | **OI-I1: Testbench memory loading infrastructure overhaul.** Fixed critical bug in `hvl/z80_tb.sv` `load_mem_init_file` task: `$sscanf` was unable to parse memory initialization lines due to Verilator's limited format-specifier support. Problem: `$fgets` returns lines with trailing newline; strict format `"mem[16'h%h] = 8'h%h;"` failed to match. Solution: Implement multi-strategy parsing with fallback hex extraction. First attempt strict format; if parse fails, fall back to loose hex pattern matching `"%h%*s %h"` to handle newlines. Result: **All 65536 memory lines now load correctly** (verified for both Verilator and iverilog). Added three new Z80 software programs: `halt_test.c` (minimal HALT verification—reaches halt in 5-6 cycles), `os_simple.c` (simplified OS with GPIO and memory ops), `os_monitor.c` (full OS skeleton with I/O peripheral demo). Updated §8.1, §8.2, §8.3 documentation. | OI-I1 |
| 0.8 | 2026-07-02 | `449f08a2` | **OI-D2: Mapped cell inventory investigation complete.** Root cause identified: synthesis flow uses `synth -flatten`, producing combinational-only netlist with zero cell instances. All FFs and logic cells optimized away during `opt` → `abc` → `opt_clean` phases. Post-ABC stat output confirms `num_cells: 0` with empty `num_cells_by_type`. Area metrics (9096.224 µm² total, 3479.5872 µm² sequential) from prior characterization run; cell counts cannot be extracted from current flattened form. Documented three resolution options: (1) remove `-flatten` to preserve hierarchy, (2) add `(* keep *)` constraints on key blocks, (3) accept flattened form and note limitation. Recommended pragmatic approach: Option 3 (document behavior); existing area metrics sufficient for current use case. Updated §9.2 synthesis table and OI-D2 item with investigation findings. | OI-D2 |
| 0.7 | 2026-07-02 | `449f08a2` | **OI-V2: Software regression (`main.c`) now reaches HALT.** Fixed two root causes: (1) Memory loading failure in testbench — `$fgets` was padding lines with whitespace, breaking `$sscanf` parsing; fixed by using simple format string `"mem[16'h%h] = 8'h%h;"` compatible with both Verilator and iverilog. All 65536 memory lines now load correctly. (2) Function ordering in main.c — `accumulate()` helper was defined before `main()`, placing it at 0x0000 (CPU reset entry) instead of main(); fixed by reordering functions with forward declaration. CPU now correctly executes main() and reaches HALT. All 20 directed tests pass; sw_ci_gate passes all 3 workloads; `make main` now reaches HALT (verified with Verilator and iverilog). | OI-V2 |
| 0.6 | 2026-07-02 | `9936d066` | **OI-R3: Bus Request/Acknowledge (BUSRQ/BUSAK) protocol.** Implemented DMA bus arbitration: r_busak_q registers BUSAK state; w_busak_assert pulses at cycle-end when BUSRQ active; w_busak_hold sustains BUSAK until BUSRQ released; control_unit gates state advancement during BUSRQ hold; bus_interface zeros address during BUSAK; clean M-cycle completion before external mastership handoff; added directed test (BUSRQ BUSAK TEST) with BUSAK assertion/release verification and CPU resumption; 20/20 tests passing (19 original + 1 new BUSRQ/BUSAK test). Future: full tri-state control for synthesis. | OI-R3 |
| 0.5 | 2026-07-02 | `878dadde` | **OI-D1+: Cycle-accurate T-state bus timing documented and i_r infrastructure added.** Implemented 2-bit T-state counter (r_tstate_q) with per-state timing (M1: 4T, M2/M3/memory/stack: 3T, I/O: 4T); WAIT insertion at T2; RFSH strobe at T3–T4; R-register increment gating; interrupt interception at S_FETCH T1; T-state table and priority rules documented in §3.3; added i_r (R-register) port to z80_bus_interface for future RFSH address enhancement {0,R}; all 19 tests passing. | OI-D1 |
| 0.4 | 2026-07-02 | `c8f54744` | **OI-R2: Interrupt and exception model.** EI/DI with IFF1/IFF2 writeback and one-instruction EI delay; NMI falling-edge latch; maskable INT dispatch (S_FETCH intercept → push PC → 0x0038); NMI dispatch (push PC → 0x0066, IFF2←IFF1); RETI/RETN (pop PC, IFF1←IFF2); 6 new exec classes (X_EI/DI/RETI/RETN/INT_IM1/INT_NMI); 3 new directed tests (DI_EI, INT_RETI, NMI_RETN); 19/19 tests passing. IM0/IM2 simplified to 0x0038; IORQ+M1 ack cycle not yet cycle-accurate. | OI-R2 |
| 0.3 | 2026-07-02 | `74019241` | **OI-V1: Directed regression coverage — DD/FD/ED prefix families verified.** Implemented S_LDI_WB state for block-op cleanup; fixed INC/DEC (IX+d)/(IY+d) ALU path; fixed LD rr,(nn) byte sequencing with low-byte latching; added 9 new directed test programs covering IX/IY register ops, (IX+d)/(IY+d) indexed addressing, ED block moves, ED 16-bit ops, and ED I/O; 16/16 tests passing (7 original + 9 new). | OI-V1 |
| 0.2 | 2026-07-02 | `3ec42b1d` | **OI-R1: ED/DD/FD prefix families plumbed.** `z80_exec_t` widened to 7 bits; IX and IY registers added to register file; `z80_instruction_decode` gains full DD/FD (IX/IY register ops, (IX/IY+d) displacement, ALU-indexed) and ED (NEG, LD I/R/A, ADC/SBC HL, LD (nn)/rr, LDI/LDD/LDIR/LDDR, IN r,(C), OUT (C),r, IM) decode; all seven HDL submodules updated; PINMISSING/WIDTHTRUNC/CMPCONST/LATCH Verilator warnings eliminated; existing regression passes. | OI-R1 |
| 0.1 | 2026-06-15 | `690452d7` | **Phase-1 Z80 scaffold.** Synthesizable phase-1 Z80-compatible CPU: modular top-level (`hdl/z80.sv`) plus decode, control, bus-interface, ALU, PC-control, register-file, and writeback helpers; directed HVL testbench (`hvl/z80_tb.sv`) and bare-metal C software-image regression (`sw/`); CB-prefix rotate/shift/bit, `CALL`/`RET`/`RST`, `PUSH`/`POP`, and absolute 16-bit `HL` load/store via `(nn)` implemented and tested; sky130hd synthesis + OpenSTA characterization. README reformatted to the CPU README standard. | _n/a_ |

---

It's All Digital To Me © 2026 Kyle D. Gilsdorf — [CERN-OHL-P-2.0](../../../../LICENSE)
