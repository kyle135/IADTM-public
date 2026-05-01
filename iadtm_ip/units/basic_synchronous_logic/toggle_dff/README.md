# Toggle DFF (T Flip-Flop)

**Unit path:** `iadtm_ip/units/basic_synchronous_logic/toggle_dff`

## Overview

This unit provides toggle flip-flop (T flip-flop) implementations. The behavioural variant
has a minor syntax bug; the structural variant has an empty body; and a third file is empty.

---

## HDL Files

| File | Module | Status | Notes |
|------|--------|--------|-------|
| `hdl/behavioral_toggle_dff.sv` | `behavioural_toggle_flip_flop` | **Syntax bug** | `end : : TOGGLE_FLIP_FLOP_BLOCK` — double colon in block-end label causes a parse error |
| `hdl/structural_toggle_flip_flop.sv` | `structural_toggle_flip_flop` | **Empty body** | Correct port list declared, but no logic implemented |
| `hdl/toggle_flip_flop.sv` | — | **Empty** | File contains no content |

---

## Module Descriptions

### `behavioural_toggle_flip_flop` (`hdl/behavioral_toggle_dff.sv`)

Active-HIGH synchronous reset. Toggles `dataOut` when `toggle` is asserted.

| Port | Direction | Width | Description |
|------|-----------|-------|-------------|
| `clock` | input | 1 | System clock (rising-edge triggered) |
| `reset` | input | 1 | Synchronous reset, active-HIGH; clears `dataOut` to 0 |
| `toggle` | input | 1 | Toggle enable — when asserted, `dataOut <= ~dataOut` |
| `dataOut` | output reg | 1 | Current flip-flop state |

Fix required: change `end : : TOGGLE_FLIP_FLOP_BLOCK` to `end : TOGGLE_FLIP_FLOP_BLOCK`
(remove the extra colon).

---

### `structural_toggle_flip_flop` (`hdl/structural_toggle_flip_flop.sv`)

Same port signature as the behavioural version. Module body is empty — no logic.

---

## Verification

| File | Status |
|------|--------|
| `hvl/` | **No testbench** |

---

## Known Issues / TODO

- [ ] **`behavioral_toggle_dff.sv` line with `end : : TOGGLE_FLIP_FLOP_BLOCK`**: Remove the extra colon → `end : TOGGLE_FLIP_FLOP_BLOCK`. After this one-character fix the module should compile correctly.
- [ ] **`structural_toggle_flip_flop.sv`**: Implement body using a DFF instantiation with feedback through XOR or inverter.
- [ ] **`toggle_flip_flop.sv`**: Determine intended purpose (top-level wrapper?) and implement or remove the file.
- [ ] Write a directed testbench once `behavioral_toggle_dff.sv` is fixed. Cover: reset clears to 0, toggle inverts on each asserted clock cycle, no toggle when `toggle=0`.
