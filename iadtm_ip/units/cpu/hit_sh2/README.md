# hit_sh2 — Hitachi SH-2 (SH7604)

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../ISSUES.md).

The SH-2 is Hitachi's 32-bit RISC CPU with 16-bit instructions, delayed branches and a
32 × 32 → 64 multiply-accumulate unit. The SH7604 adds a 4 KB four-way cache (or 2 KB
cache and 2 KB RAM) and on-chip modules: DIVU, FRT, WDT, a two-channel DMAC, INTC, BSC,
SCI and UBC. The Sega Saturn has two, a master and a slave.

## Status

| | |
| --- | --- |
| **Maturity** | Port list only (Saturn Gate 0, 2026-12-11) |
| **Used by** | [Sega Saturn](../../consoles/ss/README.md) (`FEAT-082`) |
| **Next** | Saturn Gate 1 (instruction correctness), then Gate 2 (cache and on-chip modules) |

## Plan

- The external bus is the Saturn core's req/ready handshake, A26-A0, with a burst flag
  for cache line fills; the cache areas (A31-A27) are decoded inside.
- Interrupts: the IRL3-0 level and an external vector fetch (`o_iack` / `i_ivec`).
- Verification is a trace comparison against a reference interpreter (`sh2_ref.py`),
  the method the PS1 uses for `mips32_1`.
- Test programs are built with `sh-elf` GCC in `/NAS/tools/sh-elf` (build script
  `/NAS/tools/src/sh-elf/build.sh`).

## References

- Hitachi SH-1/SH-2 Programming Manual
- Hitachi SH7604 Hardware Manual
