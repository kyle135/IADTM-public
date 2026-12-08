# mos_6502 Software Tree

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../../ISSUES.md).

This directory contains the small ROM build flow for the `mos_6502` smoke test.

## Contents

- `build_test_rom.py`
  - Generates a 64 KiB byte image for the current skeleton.
  - Places the smoke-test program across the end of the image so it starts at
    `0xFFFC` and wraps naturally to `0x0000`.
- `out/`
  - Generated artifacts:
    - `test_rom.hex` (sparse load file for `$readmemh`)
    - `test_rom.bin`

The testbench loads `out/test_rom.hex` automatically by default.

## Build

From this directory:

```bash
make
```

That produces `out/test_rom.hex` and `out/test_rom.bin`.

The testbench defaults to `iadtm_ip/units/cpu/mos_6502/sw/out/test_rom.hex`,
or you can override it with `+ROM_HEX=/path/to/file.hex`.

## Validation Targets

From this directory:

```bash
make alu_test
make baseline_unit_tests
make integration_test
make klaus_compile
```

- `alu_test` runs exhaustive ALU functional checks.
- `baseline_unit_tests` runs ALU + IR + address + bus + control unit tests.
- `integration_test` runs a focused top-level CPU integration sequence check
  for `LDA #$42` followed by `STA $00FF` across the `0xFFFF -> 0x0000` wrap.
- `klaus_compile` builds a long-run compatibility testbench binary for
  Klaus-style functional ROMs.

## Klaus Functional ROM (OI-V4)

Use `run_klaus.py` with a raw binary ROM image. The script writes `start_pc` into
the reset vector at `0xFFFC`/`0xFFFD` and watches for a stable pass-loop PC. The
default `6502_functional_test.bin` passes on this core (2026-12-07): it reaches
`0x3469` at cycle 96,241,549, so give `--cycles` well above that (the default,
2,000,000, ends in a timeout).

Example:

```bash
python3 run_klaus.py \
  --rom-bin /path/to/6502_functional_test.bin \
  --load-addr 0x0000 \
  --start-pc 0x0400 \
  --pass-pc 0x3469 \
  --cycles 150000000
```

Notes:
- `--pass-pc` defaults to `0x3469` (common Klaus success loop), but can be
  overridden for variant ROMs.
- `--fail-pc` can be provided if your ROM documents a specific fail-loop
  address.

## Notes

The current CPU skeleton does not yet use a real 6502 reset-vector fetch flow, so the ROM image is shaped to the current smoke-test expectations rather than a fully compliant 6502 cartridge layout.
