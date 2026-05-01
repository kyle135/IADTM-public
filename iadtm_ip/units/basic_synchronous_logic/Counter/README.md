# Counter

**Unit path:** `iadtm_ip/units/basic_synchronous_logic/Counter`

## Overview

This unit contains several counter implementations at varying levels of completeness: a working
behavioural down-counter (`counter`), a working behavioural up/down pointer (`behaviouralPointer_xN`),
and three incomplete or empty structural implementations.

---

## HDL Files

| File | Module | Status | Notes |
|------|--------|--------|-------|
| `hdl/counter.sv` | `counter` | **Complete** | Active-low async reset; `inc=1` **decrements** cnt |
| `hdl/binary_behavioral_counter.sv` | `behaviouralPointer_xN` | **Complete** | Active-high sync reset; increment has priority over decrement |
| `hdl/binary_counter.sv` | — | **Empty (0 bytes)** | Placeholder, no content |
| `hdl/binary_structural_counter.sv` | `structural_counter` | **Empty skeleton** | Module header only, no port list, no body |
| `hdl/gray_code_counter.sv` | `gray_code_counter` | **Buggy** | Uses undefined `ADDR` parameter (should be `WIDTH`) and undefined `fifo_status` in port usage |

---

## Module Descriptions

### `counter` (`hdl/counter.sv`)

Parameterised down-counter with active-low asynchronous reset.

> **Warning:** The `inc` signal name implies incrementing, but the implementation decrements
> (`cnt <= cnt - 1`). This appears to be an intentional naming inconsistency.

| Parameter | Default | Description |
|-----------|---------|-------------|
| `C` | 10 | Counter width in bits |

| Port | Direction | Width | Description |
|------|-----------|-------|-------------|
| `clk` | input | 1 | System clock (rising-edge triggered) |
| `rstn` | input | 1 | Asynchronous reset, active-low |
| `inc` | input | 1 | Decrement enable (asserted → cnt decrements) |
| `cnt` | output | `C` | Current counter value |

---

### `behaviouralPointer_xN` (`hdl/binary_behavioral_counter.sv`)

Parameterised up/down pointer with active-high synchronous reset.
Increment has priority over decrement when both are asserted simultaneously.

| Parameter | Default | Description |
|-----------|---------|-------------|
| `addressWidth` | 5 | Pointer width (output is `addressWidth+1` bits) |

| Port | Direction | Width | Description |
|------|-----------|-------|-------------|
| `clock` | input | 1 | System clock |
| `reset` | input | 1 | Synchronous reset, active-high |
| `increment` | input | 1 | Increment pointer |
| `decrement` | input | 1 | Decrement pointer (lower priority than increment) |
| `pointer` | output | `addressWidth+1` | Current pointer value |

---

## Verification

| File | Status | Notes |
|------|--------|-------|
| `hvl/counter_tb.sv` | **Complete** | Directed testbench for `counter` and `behaviouralPointer_xN`; tests reset, increment/decrement, mid-run reset, simultaneous inc+dec priority, full wrap |

Testbench covers:
- Async reset clears count to 0
- `inc=0` holds count stable
- 8 decrement pulses wrap count correctly (0 → 248 for C=8)
- Mid-run async reset
- Full 2^C wrap-around
- `behaviouralPointer_xN` synchronous reset
- Increment and decrement operations
- Simultaneous `inc+dec` → increment wins

---

## Known Issues / TODO

- [ ] **`binary_counter.sv`**: File is empty. Implement a basic binary counter module.
- [ ] **`binary_structural_counter.sv`**: Module `structural_counter` has an empty port list and no body. Add ports and logic.
- [ ] **`gray_code_counter.sv`**: Parameter `ADDR` is undefined (should be `WIDTH` or a named parameter). Port `fifo_status` is used in body but absent from port list. Fix parameter name and add/remove the port.
- [ ] Add include filelist (`inc/counter.f`) covering all counter variants once HDL is complete.
- [ ] Add UVM-based testbench when structural implementations are complete.
