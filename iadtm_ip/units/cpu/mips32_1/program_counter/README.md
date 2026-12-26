# program_counter

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../../ISSUES.md).

## Overview

The **program_counter** module holds the fetch PC and chooses the next one. It is
instantiated in `mips32_1` (`u_program_counter`). It also computes the target of the branch
or jump currently in the RD stage (`branch_target`); the top-level delay-slot FSM decides
when to take it and feeds it back as `redirect_target` with `redirect_fire`.

### Next PC

| Priority | Condition | Next PC |
|----------|-----------|---------|
| 1 | `exception_taken` | `exception_vector` (CP0: exception vector, EPC or ErrorEPC) |
| 2 | `redirect_fire` | `redirect_target` (a taken branch or jump) |
| 3 | `!stall` | `PC + 4` |
| — | `stall` | `PC` (held) |

Priorities 1 and 2 load the PC even while `stall` is high: the fetch in flight is for a
wrong-path address and its line simply finishes filling before the new PC is fetched.

Reset value: `0xBFC00000`, the MIPS boot vector in kseg1 (physical `0x1FC00000`).

### Branch and Jump Target

The PC runs ahead of the RD stage, so targets are relative to the fetch PC that travelled
with the instruction (`branch_pc`, its address + 4), not to the current PC:

| Instruction in RD | `branch_target` |
|-------------------|-----------------|
| Branch (`jump` = 0) | `branch_pc + (sign_extend(instruction[15:0]) << 2)` |
| J, JAL | `{branch_pc[31:28], instruction[25:0], 2'b00}` |
| JR, JALR | `jump_target` (the forwarded GPR[rs]) |

## Block Diagram

```mermaid
flowchart LR
    PC["program_counter\n(register)"]
    ADD4["+4"]
    MUX{"next PC"}
    TGT["branch target\n(branch_pc, instruction,\njump_target)"]

    PC --> ADD4 --> |"else"| MUX
    EXC["exception_vector"] --> |"exception_taken"| MUX
    RT["redirect_target"] --> |"redirect_fire"| MUX
    MUX --> |"!stall or redirect"| PC
    TGT --> BT["branch_target"]
```

## Parameters

| Parameter | Default | Description           |
|-----------|---------|-----------------------|
| `A`       | 32      | Address width in bits |

## Port Map

| Port               | Direction | Width | Description |
|--------------------|-----------|-------|-------------|
| `i_clk`            | Input     | 1     | Core clock |
| `i_rst_n`          | Input     | 1     | Active-low asynchronous reset |
| `instruction`      | Input     | A     | RD-stage instruction (branch offset, jump target field) |
| `branch_pc`        | Input     | A     | Fetch PC that accompanies the RD-stage instruction |
| `jump`             | Input     | 1     | RD-stage instruction is a jump |
| `redirect_fire`    | Input     | 1     | Load `redirect_target` (overrides `stall`) |
| `redirect_target`  | Input     | A     | Taken branch or jump target |
| `jump_target`      | Input     | A     | JR/JALR target (forwarded GPR[rs]) |
| `stall`            | Input     | 1     | Hold the PC (fetch in flight or downstream stall) |
| `half_step`        | Input     | 1     | Step by 2, not 4 (MIPS16e mode; `mips32_1` drives it with `MIPS16`, the UVM bench ties it to 0) |
| `exception_taken`  | Input     | 1     | CP0 redirects the PC this cycle |
| `exception_vector` | Input     | A     | Exception vector, EPC or ErrorEPC |
| `branch_target`    | Output    | A     | Target of the RD-stage branch or jump |
| `o_program_counter` | Output    | A     | Current PC (registered) |

## UVM Verification Environment

```mermaid
flowchart TD
    subgraph TB["program_counter_tb"]
        DUT_I["program_counter (DUT)"]
        INTF["program_counter_interface"]
    end
    subgraph UVM["UVM Environment"]
        SEQ["program_counter_sequence"]
        SQR["Sequencer"] --> DRV["Driver"]
        MON["Monitor"]
        PRE["program_counter_predictor"]
        SBD["program_counter_score_board"]
    end
    SEQ --> SQR
    DRV --> INTF --> DUT_I
    MON --> |"inputs"| PRE
    MON --> |"outputs"| SBD
    PRE --> |"expected"| SBD
```

The predictor applies the priority table above to each input transaction and computes
`branch_target` the same way, so the scoreboard checks both outputs every cycle.

| Sequence File | Description |
|---------------|-------------|
| `program_counter_sequence_sequential.svh` | PC + 4, the stall hold, redirects with and without a stall, and exceptions over redirects and stalls |
| `program_counter_sequence_branch.svh` | Branch targets: zero, forward, backward, extreme and wrapping offsets |
| `program_counter_sequence_jump.svh` | J/JAL targets and JR/JALR `jump_target` |
| `program_counter_sequence_random.svh` | Random stimulus |

## Directory Structure

```
program_counter/
├── hdl/
│   └── program_counter.sv
├── hvl/
│   ├── program_counter_hvl_pkg.sv
│   ├── program_counter_tb.sv
│   ├── agent/ config/ driver/ environment/ interface/ monitor/
│   ├── predictor/ score_board/ sequence/ sequence_items/ sequencer/ test/
├── inc/
│   └── program_counter_filelist.mk
└── README.md
```

## License

It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed under [CERN-OHL-P-2.0](../../../../../LICENSE).
