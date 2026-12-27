# IADTM_1000 with its tied slow paths shortened: 9.97 ns typical after a global route

Four-core chip, 4.3 × 4.3 mm die, memories where they were in `../clear-memory-gaps/`.

| After a global route from scratch | Typical | Slow | Cache reads, typical / slow | Overflows |
|---|---|---|---|---|
| Last layout (`61e89a5d`) | 10.39 ns | 22.86 ns | 7.3 / 13.2 ns | 0 |
| First run (`be4e9700`, CHANGELOG 7.56) | 10.03 ns | 20.58 ns | 8.4 / 15.0 ns | 0 |
| **Second run (`b42872f0`, CHANGELOG 7.57)** | **9.97 ns** | **20.06 ns** | **8.3 / 15.9 ns** | **0** |

The 10 ns target is set for the typical corner. It is met by 0.03 ns, in one run.

- **First run:** a load or store's op code and an FPU register read by MFC1, MFHC1 or SWC1 are handled a stage
  earlier; the directed roundings, an exception's return address and UART1's bit rate have shorter paths.
- **Second run:** CLZ and CLO count in a tree. They were the one path left over 10 ns.
- **Cost in clocks:** an MFC1 or MFHC1 right behind an instruction that writes the register it reads takes one
  clock more. `perf_report` counts the same clocks, but its programs use no floating point.
  A new UART1 rate starts one clock later. CLZ and CLO cost nothing.
- **Slow corner:** 2.8 ns better, still about twice the target.
- **Left out of the timing:** the FPU's 25-clock paths, reset, the clock tree (0.25 ns uncertainty stands in),
  hold, the power grid and detailed routing. The netlist after layout repair was not proven equal.

Files: `placement.png`, `placement.log`, `repair.log`, `route.log`, `routed_*` (slowest path and path groups;
the typical groups file is empty because nothing misses 10 ns), `placed.odb.gz`, `scripts/`, and `first-run/`.
