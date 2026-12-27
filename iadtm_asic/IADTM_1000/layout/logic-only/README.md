# asic_top, logic only (cache memories black-boxed), 2026-12-23

RTL: main at b40f35f plus `cache_memories_blackboxed.diff` (28 memories become `study_sram_1r1w`; study only).
Flow: LibreLane 3.0.17 (PyPI), pyosys 0.71.post40, front end Yosys 0.72 `read_slang`, AREA 3, SYNTH_HIERARCHY_MODE flatten.
Library: open_pdks.sky130a 1.0.471 from conda litex-hub, NOT the version pinned in syn/tools.lock. Timing: `sta` from OpenROAD 26Q4.

Result: 383,542 cells, 3.606 mm2, 34,829 flip-flops. Before placement: no wires, no clock tree.

| Corner | Shortest period, FPU and resets left out | FPU counted as one cycle |
| --- | --- | --- |
| tt_025C_1v80 | 27.33 ns | 92.80 ns |
| ss_100C_1v60 | 55.79 ns | 185.43 ns |

No separate SDC: the constraints are in `sta_asic_top.tcl`.
- 10 ns ideal clock on i_clk, 0.25 ns uncertainty, 0.15 ns input transition; no input or output delays.
- Resets: false path to async pins and through every net that drives one (5 nets, unbuffered here).
- FPU: false path from the 4,152 registers whose Q net matches the regexp from `mips32_1/syn/sta_fpu_held.tcl`.
  Any one-cycle path from those registers is hidden with them.
- The memories have no liberty view, so NO path into or out of a cache memory is timed. A run with macro
  timing will include paths these figures do not.

Run: LIB=<.lib> NETLIST=<asic_top.nl.v> OUT=<report prefix> sta -no_splash -exit sta_asic_top.tcl
