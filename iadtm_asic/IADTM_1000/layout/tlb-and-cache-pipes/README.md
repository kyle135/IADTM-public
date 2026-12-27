# IADTM_1000 with the TLB and data cache checks registered (commit 0398e99)

`TLB_WRITE_PIPE` and `DCACHE_HIT_PIPE` on, against the run in `../fast-adders/` (d875cffb).

| Stage | Typical before | Typical now | Slow before | Slow now |
|---|---|---|---|---|
| Mapped, no wires | 13.2 ns | 12.9 ns | 27.8 ns | 27.0 ns |
| Placed, estimated wires | 11.8 ns | 11.7 ns | 22.6 ns | 22.8 ns |
| With a global route | 12.0 ns | 12.2 ns | 23.0 ns | 23.4 ns |
| Cache reads only, global route | 11.7 ns | 8.6 ns | 23.0 ns | 15.9 ns |

The cache reads are no longer critical, but the chip is no faster: target 10 ns still missed.
Slowest now, typical: a pending interrupt (12.2) and the TLB check's second clock (12.1), both through the
exception logic into the data memory stage; then the FPU condition into the fetch address (11.8).
Cost: 2 to 8% more clocks in `perf_report`. Global route overflows: 26 (4 before).
Not done: clock tree, power grid, hold, detailed routing.
`trace.log`: what feeds each gate of the slowest placed path. `scripts/`: the flow, with the cloud container's paths.
