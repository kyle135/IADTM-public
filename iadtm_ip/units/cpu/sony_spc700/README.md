# sony_spc700 — Sony SPC700 (SNES S-SMP CPU)

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../ISSUES.md).

The 8-bit processor of the SNES audio unit: all 256 opcodes, with the direct page, bit,
word, multiply, divide and decimal instructions. The APU around it (RAM, timers, ports, boot
ROM) is `snes_apu` in [`consoles/snes`](../../consoles/snes/README.md).

**Target device:** Intel Cyclone IV GX `EP4CGX150DF31I7` for the standalone fit (Quartus 18.0); the
QMTECH board that runs the SNES carries the `EP4CGX150DF27I7`.

## Interface

| Port | Direction | Description |
| --- | --- | --- |
| `i_clk`, `i_rst_n` | in | Clock, active-low synchronous reset |
| `i_ce` | in | One pulse per CPU cycle (1.024 MHz in `snes_apu`) |
| `i_dat` | in | Read data, sampled on the `i_ce` edge that ends a read |
| `o_adr`, `o_dat`, `o_rd`, `o_wr` | out | Bus; held for the whole cycle, so a device acts when `o_wr` or `o_rd` is high on an `i_ce` edge |

## Behaviour and limits

- One bus access per cycle. Each instruction takes its documented cycle count (taken
  branches add 2): the core does its real reads and writes first and idles for the rest.
- **Not modelled:** dummy reads and the real bus order within an instruction. A dummy read of
  a timer counter therefore does not clear it, as it can on real hardware.
- SLEEP and STOP halt until reset. The APU has no interrupts, so SLEEP has no wake-up.
- There is no interrupt input; I and B are plain flags, as on the SNES.

## Verification

| Check | Scope | Result |
| --- | --- | --- |
| `make check` | `-Wall` lint and `make cycles_check` | Zero warnings; 712 checks pass |
| `make cycles_check` | Every opcode's cycles (both ways for branches) and length against the table on the [SNESdev instruction set page](https://snes.nesdev.org/wiki/SPC-700_instruction_set); SLEEP and STOP halt | 712 checks pass |
| `make prog_check SPC_PROG=<path> [SPC_LAST=<hex>]` | One test program from `spctest.sfc` alone on the core, about 1M cycles per second | All three programs pass |
| `make rom_check SNES_ROM=spctest.sfc` in `consoles/snes` | The full [gilyon/snes-tests](https://github.com/gilyon/snes-tests) v1.4 `spctest` ROM, uploaded by the real 5A22 | 1,368 tests, no failures |

The table has one override: `$DA` (`MOVW d,YA`) is 5 cycles. The wiki says 4, but
[ares](https://github.com/ares-emulator/ares) performs five accesses (opcode, operand, read,
two writes). No hardware check was made. The `spctest` ROM tests behaviour and flags, not cycle
counts, dummy reads, or SLEEP and STOP. A deliberate half-carry fault fails on test 0.

The ROMs are third-party and not stored here, so `make check` covers cycles and length only;
the unit bench in `consoles/snes` (`make apu_check`) runs a short program on this core.

## Synthesis

Standalone Quartus 18.0 fit (virtual pins, 20 ns clock):

| Module | LEs | Registers | Memory bits | Multipliers | Fmax (slow 100C) |
| --- | --- | --- | --- | --- | --- |
| `sony_spc700` | 1,968 | 162 | 0 | 1 9-bit | 57.60 MHz |

### Routed layout on Nangate45

![sony_spc700 routed on Nangate45: the whole die and a close-up](doc/sony_spc700_layout_nangate45.png)

The core placed and routed on 2026-12-22 with OpenROAD-flow-scripts (commit `2f6e9c9bd`) and
the Nangate45 open cell library. Left, the whole die; right, a 12 x 12 µm close-up near its
centre, with the transistors under the wiring. Nangate45 is a 45 nm teaching library: it can't
be manufactured, and only its typical corner was timed.

| Metric | Value |
|--------|-------|
| Die | 135 x 135 µm |
| Cells, without fill and tap cells | 4,098 (161 sequential) |
| Cell area, without fill and tap cells | 5,763 µm² |
| Clock | 10 ns; inputs and outputs each given 2 ns outside the core |
| Worst setup slack | +3.95 ns |
| Worst hold slack | +0.050 ns (0.05 ns uncertainty) |
| Routing rule violations (the router's own check) | 0 |
| Electrical limits exceeded | 1 over maximum fanout |

Timing uses the wiring's extracted resistance and capacitance. No sign-off design-rule or
layout-versus-schematic check was run. The picture is not refreshed by `make librelane`.
