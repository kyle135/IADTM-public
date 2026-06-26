# Coprocessor 1 (CP1) Design Guide for mips32_1

## 1. Purpose

CP1 is the floating-point coprocessor subsystem in MIPS32. In a full implementation it provides:

1. floating-point register state (FPR bank)
2. floating-point arithmetic/control behavior
3. floating-point exception and condition-code state
4. architectural interface for COP1 transfer and compute instructions

In the current project, CP1 is intentionally implemented as a register-file stub to enable clean MFC1/MTC1 datapath bring-up first.

## 2. Current RTL Status

Implemented in [iadtm_ip/units/cpu/mips32_1/coprocessor_1/hdl/coprocessor_1.sv](iadtm_ip/units/cpu/mips32_1/coprocessor_1/hdl/coprocessor_1.sv):

1. 32x32 FPR array (`fpr[0:31]`)
2. synchronous writes via `cp1_en && cp1_we`
3. combinational read mux via `cp1_addr`
4. fixed-ready interface (`cp1_ready=1`)
5. fixed-usable interface (`cp1_usable=1`)

This is architecturally sufficient for controlled MFC1/MTC1 register movement tests but not for IEEE-754 execution.

## 3. Architectural Context in mips32_1

```mermaid
flowchart LR
    RD[Decode/RD stage] -->|MTC1| CP1W[CP1 Write Path]
    CP1R[CP1 Read Path] -->|MFC1| WB[Writeback Mux]
    FPUOPS[Floating Op Decode] --> FPUEX[Future FPU Execute Path]
    FPUEX --> FCSR[Future FCSR Update]
    FCSR --> EXC[Future FPE exception hook to CP0]
```

Interpretation:

1. MTC1 writes GPR data into CP1 register state
2. MFC1 reads CP1 register state back to GPR writeback
3. floating execution and exception behavior are future stages

## 4. CP1 Register Model

### 4.1 FPR Bank

CP1 contains 32 architectural floating-point registers:

$$
\text{FPR}[0..31], \quad \text{width}=32
$$

For double-precision support, logical 64-bit values are represented as paired registers (implementation policy required):

1. even/odd pair policy (strict)
2. unrestricted pair policy (loose)

Recommendation: enforce even-indexed base register for 64-bit operations to match common MIPS toolchain assumptions.

### 4.2 FCSR (Future)

A complete CP1 implementation should add an FCSR control register containing:

1. rounding mode (RM)
2. exception flags (sticky)
3. exception enable/mask bits
4. cause bits
5. condition-code bits (FCC)

The package [iadtm_ip/units/cpu/mips32_1/coprocessor_1/hdl/coprocessor_1_hdl_pkg.sv](iadtm_ip/units/cpu/mips32_1/coprocessor_1/hdl/coprocessor_1_hdl_pkg.sv) now includes starter constants for FCSR field regions.

## 5. Instruction Taxonomy and Staged Enablement

### Stage A (already practical)

1. MFC1 (CP1 -> GPR)
2. MTC1 (GPR -> CP1)

### Stage B (minimal execution path)

1. ADD.S
2. SUB.S
3. MUL.S
4. MOV.S
5. C.EQ.S / C.LT.S (sets FCC)

### Stage C (control + conversion)

1. CVT.S.W
2. CVT.W.S
3. CFC1 / CTC1 (FCSR transfer)

### Stage D (expanded IEEE behavior)

1. DIV.S
2. denormal and NaN policy
3. masked/unmasked exception semantics

## 6. CP1-CP0 Interaction Model

Floating exceptions should not be silently dropped. CP1 should export a structured exception indication toward CP0.

Recommended minimal handshake:

1. `cp1_exc_valid`
2. `cp1_exc_code`
3. `cp1_exc_bd`
4. `cp1_exc_epc`

Then CP0 maps that into `Cause.ExcCode = FPE` and updates EPC/EXL policy.

## 7. Microarchitecture Blueprint

```mermaid
flowchart TB
    DEC[COP1 Decode] --> XBAR[CP1 Control Xbar]
    XBAR --> RF[FPR Register File]
    XBAR --> FCSR[FCSR Register]
    XBAR --> EXEC[FPU Execution Pipe]
    EXEC --> WBSEL[CP1 WB Select]
    FCSR --> EXOUTHK[Exception Output Hook]
    EXOUTHK --> CP0[CP0 Exception Unit]
```

Partitioning recommendation:

1. state storage plane: FPR + FCSR
2. operation plane: execution datapath
3. architectural plane: decode, hazard, exception contract

This keeps verification modular and easier to debug.

## 8. Completion Requirements (Academic Checklist)

### 8.1 Functional

1. deterministic read-after-write behavior for FPR accesses
2. FCSR reads/writes (if CFC1/CTC1 enabled)
3. floating compare updates FCC bits
4. exception flag/cause update policy is deterministic

### 8.2 Timing/Interface

1. define whether CP1 reads are 0-cycle or 1-cycle visible
2. define whether CP1 compute ops are single-cycle or pipelined
3. provide stall/ready signaling to integer pipeline when FP op latency > 1

### 8.3 Privilege/Traps

1. CP1 usable gating from Status.CU1 (via CP0 integration)
2. trap generation when COP1 instruction executes while unusable

## 9. Verification Plan

### 9.1 Directed Tests

1. MTC1 -> MFC1 same register equivalence
2. back-to-back writes, last write wins
3. cross-register isolation (write F2 does not affect F3)
4. reset clears FPR state (or matches documented reset policy)
5. cp1_usable gating behavior once implemented

### 9.2 Randomized Tests

1. random MFC1/MTC1 sequences with scoreboard mirror model
2. constrained random addressing including boundary registers F0/F31
3. mixed integer and CP1 transfer instruction streams

### 9.3 Future FPU Math Tests

1. golden-model compare versus software IEEE reference
2. NaN/Inf/zero sign corner cases
3. exception flag transitions and sticky semantics

## 10. Known Gaps (Current Stub)

1. no FCSR state yet
2. no COP1 arithmetic execution path
3. no CP1 exception output path to CP0
4. no cp1_usable privilege gating policy
5. no 64-bit pair register view semantics

## 11. Implementation Roadmap

1. Add FCSR register and software transfer path (CFC1/CTC1)
2. Add minimal ADD.S/SUB.S execution pipeline
3. Add compare + FCC handling
4. Add CP1 unusable trap and CU1 privilege integration
5. Add floating exception pipeline and CP0 hook
6. Add double-precision register pair policy and tests

## 12. Mental Model

CP1 is not just a storage block; it is a three-layer subsystem:

1. state layer (FPR/FCSR)
2. arithmetic layer (FPU datapath)
3. architecture layer (instruction semantics, traps, exception contract)

Current work has completed the state-layer skeleton. The next milestone is to close the architecture layer before expanding arithmetic coverage.

## Software Tools Installation

Install the required host tools before running this flow.

```bash
# Ubuntu / Debian
sudo apt-get update
sudo apt-get install -y make python3 iverilog sdcc

# If this flow uses Xilinx simulators (xvlog/xelab/xsim), add Vivado 2023.2:
export PATH=/NAS/tools/xilinx/Vivado/2023.2/bin:$PATH
```

Check tool availability:

```bash
make --version
python3 --version
iverilog -V
sdcc --version
xvlog -version || true
xelab --version || true
xsim --version || true
```
# Ubuntu / Debian
sudo apt-get update
sudo apt-get install -y make

# Vivado 2023.2 is required for xvlog/xelab/xsim in this CPU family flow.
export PATH=/NAS/tools/xilinx/Vivado/2023.2/bin:$PATH
```

Check tool availability:

```bash
make --version
xvlog -version
xelab --version
xsim --version
```
