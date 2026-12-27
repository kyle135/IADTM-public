# IADTM_1000 with faster adders: 9.6 ns typical, with a clock tree

Same 4.3 × 4.3 mm die, memory places and clock tree settings as `../clock-tree/`. Two changes to synthesis, none
to what the processor does or to its clocks per instruction:

1. **Fast adders made of library cells** (`fcb087a7`, CHANGELOG 7.61). Synthesis rebuilt each prefix adder for area,
   as a chain of about 36 gates. Written as sky130 cells it stays as designed: 2.2 to 1.2 ns for one 32-bit adder.
2. **No 3- and 4-input OR cells** (`b04fb6e6`, 7.62). They take 0.4 to 0.7 ns each and sat five deep on the slowest path.

| Step, typical / slow | Before (`847e8b45`) | Adders only | Both |
|---|---|---|---|
| Mapped, before placement | 11.12 / 21.71 ns | 10.99 / 23.45 ns | 10.05 / 19.54 ns |
| Placed, estimated wires, no timing repair | 11.37 / 23.30 ns | 11.01 / 22.95 ns * | 9.31 / 17.91 ns |
| Routed, on its own route | 9.70 ns, repaired twice | not run | **9.41 ns**, no setup repair needed |
| **Routed afresh** | 10.01 / 20.02 ns | not run | **9.60 / 18.34 ns** |

\* Made by swapping the new adders into the netlist of `847e8b45`, not from a synthesis of its own.

- **The margin is 0.4 ns on the fresh route,** more than the 0.3 ns by which two routes of one layout have differed.
- **Hold is met** at the typical, slow and fast corners, after 105 hold buffers. The memories have only a typical
  timing model, which stands in at all corners. No overflows.
- **Cache reads** take 8.5 ns typical and 15.5 slow (7.8 and 14.5 before): slower, still inside 10 ns typical.
- **Slowest path now:** a store-conditional's result, through the held stores, into another core's load data.
- **One run:** synthesis and placement differ from run to run, so some of the gain may be luck.
- **Not done:** power grid, detailed routing, reset tree, on-chip variation. The FPU's 25-clock paths and the resets
  are left out. The mapped and repaired netlists were not proven equal to the design; the adder was, on its own.

`placement.png` shows the clock tree in pink. `new12_*` are the timing logs with the adders only, `new13_*` with both.
`scripts/q32.sh` runs every step after synthesis; `adder/` has the trials on one adder.
