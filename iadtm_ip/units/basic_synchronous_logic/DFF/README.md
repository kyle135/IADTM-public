# DFF (D Flip-Flop)

**Unit path:** `iadtm_ip/units/basic_synchronous_logic/DFF`

## Overview

This unit is intended to contain D flip-flop implementations (behavioural and structural,
with optional reset modes). All three HDL files are currently incomplete or contain bugs.
There is no testbench.

---

## HDL Files

| File | Module | Status | Notes |
|------|--------|--------|-------|
| `hdl/DFF.sv` | — | **Empty** | File exists but contains no content |
| `hdl/behavioral_dff.sv` | `behavioral_dff` | **Buggy** | Generate block label mismatch: `ACTIVE_HIGH_SYNCHRONOUS_RESET_ENABLED_DFF_GENERATION` incorrectly closes the `SYNCHRONOUS_RESET_ENABLED_DFF_GENERATION` block; missing `end` statements cause parse errors |
| `hdl/structural_dff.sv` | — | **Empty skeleton** | No logic or port list found in file |

---

## Intended Design

A parameterised D flip-flop supporting multiple reset modes, selected via generate blocks:

| Parameter | Intended function |
|-----------|------------------|
| `SYNCHRONOUS_RESET_ENABLE` | When set, adds synchronous reset logic |
| `ACTIVE_HIGH_RESET` | Selects active-high vs. active-low reset polarity |

Standard DFF ports (expected):

| Port | Direction | Width | Description |
|------|-----------|-------|-------------|
| `clk` | input | 1 | Clock |
| `rst[n]` | input | 1 | Reset (active polarity determined by parameter) |
| `d` | input | N | Data input |
| `q` | output | N | Data output |

---

## Verification

| File | Status |
|------|--------|
| `hvl/` | **No testbench** — `NO_HVL.md` placeholder present |

---

## Known Issues / TODO

- [ ] **`DFF.sv`**: File is empty. Determine intended purpose (top-level wrapper? simple DFF?). Implement.
- [ ] **`behavioral_dff.sv`**: Fix generate block closing label mismatch. The block opened as `SYNCHRONOUS_RESET_ENABLED_DFF_GENERATION` is erroneously closed with `ACTIVE_HIGH_SYNCHRONOUS_RESET_ENABLED_DFF_GENERATION`. Add missing `end` statements.
- [ ] **`structural_dff.sv`**: Implement structural DFF using gate-level primitives.
- [ ] Write testbench once at least one HDL file is functional. Cover: normal operation, reset assertion/de-assertion, hold behaviour.
