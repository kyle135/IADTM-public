# Sega 32X

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../ISSUES.md).

The Sega 32X: the [Mega Drive core](../md/README.md) with two SH-2s
([`hit_sh2`](../../cpu/hit_sh2/README.md)), a second video processor and PWM sound. It has
been scoped, not built: there is no 32X RTL yet.

**Scope:** [doc/S32X_SCOPE.md](doc/S32X_SCOPE.md) holds what the machine contains, what is
reused, the decisions, the memory plan, the fit, the gates and the risks.

## Status

| | |
| --- | --- |
| **Maturity** | Scoped; Gate 0 done (2026-12-19): the Mega Drive, two SH-2s and the frame buffers fit the XC7Z020 together (43,662 of 53,200 LUTs, 131.5 of 140 block RAM tiles) and meet timing |
| **Missing** | Everything that is the 32X's own (Gates 1-8) |
| **Boards** | ZedBoard planned |
| **Open issues** | `FEAT-095` |

## Quick Start

The fit trial needs Vivado 2024.2. From this directory:

```bash
make s32x_fit        # md_zed_core, two hit_sh2 and the frame buffers, on the XC7Z020
make s32x_fit_clk    # with the SH-2s on their own clock
make s32x_fit_md     # the same flow with md_zed_core alone, to compare
make s32x_fit_lint   # Verilator lint of the trial
```

The SH-2 programs need the `sh-elf` toolchain, which `/NAS/tools/src/sh-elf/build.sh` builds
into `/NAS/tools/sh-elf`. Check it with `make sh2_trace` in [`../ss`](../ss/README.md).

## Layout

| Path | Contents |
| --- | --- |
| `doc/` | The scope |
| `inc/` | The fit trial's file list |
| `syn/` | The fit trial: `s32x_fit.sv` and its constraints. Not part of the console |
