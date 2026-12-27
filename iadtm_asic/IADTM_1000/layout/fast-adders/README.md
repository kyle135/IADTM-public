# IADTM_1000 with fast adders (FAST_ADD, commit d875cffb)

| Stage | Typical before | Typical now | Slow before | Slow now |
|---|---|---|---|---|
| Mapped, no wires | 15.7 ns | 13.2 ns | 32.2 ns | 27.8 ns |
| Placed, estimated wires | 13.6 ns | 11.8 ns | 25.9 ns | 22.6 ns |
| With a global route | 14.5 ns | 12.0 ns | 26.8 ns | 23.0 ns |

Target 10 ns. Global route overflows: 4 (1,464 before). Not done: clock tree, power grid, hold, detailed routing.
The `*_ss_groups.txt` files sort by slack per endpoint; the slow-corner worst case is a half-cycle cache read (23.0 ns, `route.log`).
`placement.png`: the picture. `scripts/`: flow, with the cloud container's paths; `prep.sh` flattens the kept adder modules before placement.
