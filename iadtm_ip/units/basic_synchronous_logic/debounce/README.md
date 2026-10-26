# debounce

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../ISSUES.md).

Synchronizer + saturating-counter debounce filter for a single asynchronous board
input (push-button, switch, etc.).

- Core: `hdl/debounce.sv`

## Interface

- `i_raw` : asynchronous input pin
- `o_clean` : synchronized, debounced output (changes only after `DEBOUNCE_TICKS`
  consecutive clocks agree with the new level)

## Known Issues / TODO

- No HVL testbench yet (see `NO_HVL.md`).
