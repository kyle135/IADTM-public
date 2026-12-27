# IADTM_1000 with clear gaps between the memories and timing repair after the route

The netlist of `../shorter-asid-watch-paths/` (commit 61e89a5d), the same 4.3 × 4.3 mm die, memories in the
same places. Only the layout flow changed.

| After a global route from scratch | Typical | Slow | Cache reads, typical / slow | Overflows |
|---|---|---|---|---|
| Last layout | 11.46 ns | 21.54 ns | 8.6 / 15.6 ns | 2,214 |
| Last layout, new repair | 10.67 ns | 22.91 ns | 8.0 / 14.6 ns | 2,264 |
| **Clear gaps, new repair** | **10.39 ns** | **22.86 ns** | **7.3 / 13.2 ns** | **0** |

The 10 ns target, set for the typical corner, is still missed by 0.4 ns.

- **Crowding:** about 18,000 cells had been placed in the narrow gaps between the instruction-cache memories,
  and the overflows were at those memories' edges. With no cell allowed in the gaps (`cut_rows`, halo 35 by
  52 µm) there are none. A 200 µm gap in place of 60 was worse, 7,220 overflows: more cells moved in.
- **Repair:** it used to work on both corners at once and spent itself on the slow one, which is far from
  10 ns. It now works at the typical corner, before the route and again on the routed wires.
- **The cost is the slow corner,** 1.3 ns slower than the last layout.
- **What is left** is many paths close together, 10.2 to 10.4 ns: load or store op code to the ALU result,
  FP compare condition to the FP registers, the UART's oversampling mode into its bit timer, MFC1's register
  number to the fetch address. No single one gives 10 ns.
- One run each. The repair changes only buffers, sizes and pins; the repaired netlist was not proven equal.
- Not done: clock tree, power grid, hold, detailed routing.

`placement.log`, `repair.log`, `route.log`: the three steps (`pl3h.tcl`, `flow2b.tcl`, then `leg.tcl` and
`post2.tcl`). `repair_old_layout.log` and `old_layout_*`: the second row.
