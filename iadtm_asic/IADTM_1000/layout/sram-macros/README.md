# asic_top with SRAM macro caches (2026-12-23)

| Prefix | RTL | Mapping | Cells | Macros | Period tt / ss (no FPU, no resets) | Cache read / address paths, tt |
| --- | --- | --- | --- | --- | --- | --- |
| main | 43aa94d (macros and four-clock multiply) | flat | 3.69 mm2 | 6.85 mm2 | 20.9 / 39.3 ns | 18.5 / 15.6 ns |
| def | 1548b33 (macros only) | deferred_flatten | 4.35 mm2 | 6.85 mm2 | 20.0 / 40.2 ns | 12.8 / 13.7 ns |
| flat | 1548b33 (macros only) | flat | 3.60 mm2 | 6.85 mm2 | 27.1 / 55.9 ns | 19.2 / 17.8 ns |

Before placement. Compare rows only in the same mapping mode. Flip-flop caches, deferred_flatten: ../full-four-core (21.20 mm2, 19.5 / 39.5 ns).
Macros: github.com/VLSIDA/sky130_sram_macros at 965df15; their .lib is typical corner only (analytical model), used in both corners.
Tools as in ../full-four-core. stat.rpt does not include macro area; it is from the LEF sizes.
Script: LIBS="<cells .lib> <macro .libs>" NETLIST=<nl.v> TOP=asic_top CLK=i_clk RST=i_rst_n OUT=<prefix> sta -no_splash -exit sta_sram.tcl
