# sin_wave

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../../../ISSUES.md).

16-point sine lookup: `phase[7:4]` picks one of 16 points around a full turn, and
`sample` is round(127 × sin(2π·k/16)) as a signed two's-complement byte
(peak `0x7F`, trough `0x81`). Only `WIDTH = 8` is supported; the low phase nibble
is ignored. Nothing in the repository instantiates it.

Until 2026-12-07 the table was not a sine (it used `0x80` = −128 as a peak and was
not symmetric) and the bench checked one point.

## Verification

`hvl/sin_wave_tb.sv` checks all 16 points and prints `PASS sin_wave`
(`make verilator_all`); it passes (Verilator 5.052, 2026-12-07).

## Files

- `hdl/sin_wave.sv`
- `hvl/sin_wave_tb.sv`
- `inc/sin_wave_filelist.mk`
