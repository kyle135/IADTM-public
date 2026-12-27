# asic_top, four cores with real caches, mapped to sky130_fd_sc_hd (2026-12-23)

RTL: main at b40f35f, unmodified (before the SRAM macros of 1548b33). 32 KB of cache is flip-flops here.
Tools: LibreLane 3.0.17, pyosys 0.71.post40, front end Yosys 0.72 `read_slang`, `sta` from OpenROAD 26Q4,
open_pdks.sky130a 1.0.471 (conda litex-hub). These differ from syn/tools.lock; check-tools was skipped.
Settings: SYNTH_STRATEGY AREA 3, SYNTH_HIERARCHY_MODE=deferred_flatten, RUN_LINTER=false, ERROR_ON_SYNTH_CHECKS=false.

| | Whole chip | Logic only (../logic-only, mapped flat) |
| --- | --- | --- |
| Cells | 2,160,260 | 383,542 |
| Cell area | 21.199 mm2 | 3.606 mm2 |
| Flip-flops | 340,613 | 34,829 |
| Shortest period, typical (tt 25C 1.80 V) | 19.50 ns | 27.33 ns |
| Shortest period, slow (ss 100C 1.60 V) | 39.54 ns | 55.79 ns |
| Worst hold slack, typical | +0.10 ns | +0.10 ns |

Periods leave out resets and the registers that feed the FPU, and come before placement: no wires, no clock tree.
With the FPU counted as one cycle: 83.17 ns typical, 164.87 ns slow.
Both runs' slowest path ends in the HI register, through the one-cycle multiply. That holds with no FPU exception.
The two runs differ in mapping mode as well as in caches, so compare a change only with a run in the same mode.
Black boxes with no area: ddr2_controller, pcie_endpoint. Yosys check on the mapped netlist: 0 problems.

Not complete: the make command did not exit cleanly. Mapping, check, area report and the mapped netlist were done;
LibreLane's last step (re-reading and flattening that netlist) was stopped when the machine ran out of memory and disk.
The default `make synthesize_design` (flat) did not finish: ABC reached 21 GB after 75 minutes and was still growing.
Yosys 0.72 as the mapper crashes in FSM extraction (kernel/consteval.h:136). LibreLane 3.0.5 passes `abc -fast`,
which Yosys 0.68 and later reject.
