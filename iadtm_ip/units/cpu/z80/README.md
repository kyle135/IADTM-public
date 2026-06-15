# z80

Synthesizable phase-1 Z80-compatible CPU scaffold in SystemVerilog, organized as a modular top-level plus focused helper blocks.

## Status

- RTL: present and compiling
- HVL: present (`hvl/z80_tb.sv`)
- Current verification: smoke + multi-program directed regression (Icarus)
- Maturity: phase-1 subset, not full Z80 ISA/timing coverage yet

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

### Memory via HL
- `LD r,(HL)` (`46`, `4E`, `56`, `5E`, `66`, `6E`, `7E`)
- `LD (HL),r` (`70`, `71`, `72`, `73`, `74`, `75`, `77`)
- `LD (HL),n` (`36`)

### Absolute memory (nn)
- `LD (nn),A` (`32`)
- `LD A,(nn)` (`3A`)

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

### Run software image regression matrix

```bash
bash sw/tools/run_sw_regression.sh
```

This builds and runs the testbench against all configured software programs:

- `main`
- `branch_load_store`
- `branch_flags`
- `branch_corner_cases`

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
- Extend branch/call/return/restart/condition-code instruction support.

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
