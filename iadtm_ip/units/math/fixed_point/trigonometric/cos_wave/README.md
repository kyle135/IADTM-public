# cos_wave

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../../../ISSUES.md).

16-point cose lookup: `phase[7:4]` picks one of 16 points around a full turn, and
`sample` is round(127 × cos(2π·k/16)) as a signed two's-complement byte
(peak `0x7F`, trough `0x81`). Only `WIDTH = 8` is supported; the low phase nibble
is ignored. Nothing in the repository instantiates it.

Until 2026-12-07 the table was not a cose (it used `0x80` = −128 as a peak and was
not symmetric) and the bench checked one point.

## Verification

`hvl/cos_wave_tb.sv` checks all 16 points and prints `PASS cos_wave`
(`make verilator_all`); it passes (Verilator 5.052, 2026-12-07).

## Files

- `hdl/cos_wave.sv`
- `hvl/cos_wave_tb.sv`
- `inc/cos_wave_filelist.mk`
