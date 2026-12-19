# Sega 32X

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../ISSUES.md).

The Sega 32X: the [Mega Drive core](../md/README.md) with two SH-2s
([`hit_sh2`](../../cpu/hit_sh2/README.md)), a second video processor and PWM sound. It is
being built gate by gate. So far there is the Mega Drive's side of the adapter; there are no SH-2s,
no 32X video and no sound yet.

**Documents:** [doc/S32X_SCOPE.md](doc/S32X_SCOPE.md) holds what the machine contains, what is
reused, the decisions, the memory plan, the fit and the risks;
[doc/S32X_GATES.md](doc/S32X_GATES.md) the gates, what each one built and its checks.

## Status

| | |
| --- | --- |
| **Works** | In simulation: the address map the 32X gives the 68000, the Z80 and the Mega Drive VDP's DMA (Gate 1) |
| **Fit** | Gate 0's trial (2026-12-19): the Mega Drive, two SH-2s and the frame buffers fit the XC7Z020 together (43,662 of 53,200 LUTs, 131.5 of 140 block RAM tiles) and meet timing |
| **Missing** | Both SH-2s, the registers, SDRAM and boot ROMs (Gate 2), the shared cartridge and FIFO (3), the VDP (4), mixing and PWM (5), the board (7) |
| **Boards** | ZedBoard planned |
| **Open issues** | `FEAT-095` |

## Quick Start

From this directory:

```bash
make verilator_all   # the benches
make questa_all      # the same in Questa
```

The fit trial needs Vivado 2024.2:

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
| `hdl/` | `s32x_md_map.sv`: the adapter's 68000-side map, vector ROM and cartridge windows |
| `hvl/` | A bench for it, the Gate 1 system bench, and `s32x_map_ref.svh`, their reference map |
| `sw/` | The test cartridges |
| `doc/` | The scope and the gates |
| `inc/` | File lists |
| `syn/` | The fit trial: `s32x_fit.sv` and its constraints. Not part of the console |
