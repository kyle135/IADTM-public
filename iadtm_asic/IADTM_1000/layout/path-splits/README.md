# IADTM_1000: data-address path and I-cache hit check split

Whole four-core chip, SKY130, mapped flat, before placement. FPU paths and resets are left out.

| Run | RTL | Typical | Slow | Cache read, typical |
|-----|-----|---------|------|---------------------|
| base | 096259e, before the splits | 20.94 ns | 39.25 ns | 18.48 ns |
| new1 | both splits | 17.41 ns | 34.06 ns | 12.41 ns |
| new2 | as pushed (26e87540): also without the link from the stall into forwarding | 15.71 ns | 32.22 ns | 12.46 ns |

- `timing/`: OpenSTA summaries (`.log`), worst paths (`.rpt`) and the worst path by register family (`_tt_groups.txt`).
- `*-stat.rpt`: cell counts and area. `scripts/`: the synthesis, timing and planted-fault scripts; their paths are the cloud container's.
- Tools were LibreLane 3.0.17, pyosys 0.71 and OpenROAD 26Q4, not the pinned versions.
