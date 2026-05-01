# Edge Detect

**Unit path:** `iadtm_ip/units/basic_synchronous_logic/edge_detect`

## Overview

This unit provides behavioural implementations of positive (rising) and negative (falling) edge
detectors. Two structural variants are present as empty placeholder files.

---

## HDL Files

| File | Module | Status | Notes |
|------|--------|--------|-------|
| `hdl/behavioral_positive_edge_detect_dff.sv` | `behavioural_positive_edge_detect` | **Complete** | Detects 0→1 transitions; outputs a 1-cycle pulse |
| `hdl/behavioral_negative_edge_detect_dff.sv` | `behv_negative_edge_detect` | **Complete** | Detects 1→0 transitions; outputs a 1-cycle pulse |
| `hdl/structural_positive_edge_detect_dff.sv` | — | **Empty** | Placeholder only |
| `hdl/structural_negative_edge_detect_dff.sv` | — | **Empty** | Placeholder only |

---

## Module Descriptions

Both behavioural modules share the same port signature:

| Port | Direction | Width | Description |
|------|-----------|-------|-------------|
| `clock` | input | 1 | System clock (rising-edge triggered) |
| `reset` | input | 1 | Synchronous reset, active-HIGH |
| `signal` | input | 1 | Monitored input signal |
| `pulse` | output wire | 1 | Single-cycle edge-detection pulse |

### `behavioural_positive_edge_detect` (rising-edge detector)

```
always_ff @(posedge clock) begin
    if (reset) q <= 1'b0;
    else        q <= signal;
end
assign pulse = signal & ~q;   // high for exactly 1 clock cycle on 0→1 transition
```

### `behv_negative_edge_detect` (falling-edge detector)

```
always_ff @(posedge clock) begin
    if (reset) q <= 1'b0;
    else        q <= signal;
end
assign pulse = ~signal & q;   // high for exactly 1 clock cycle on 1→0 transition
```

**Timing:** The pulse asserts on the clock cycle *after* the input transition is registered,
and de-asserts the following cycle.

---

## Verification

| File | Status | Notes |
|------|--------|-------|
| `hvl/edge_detect_tb.sv` | **Complete** | Directed testbench for both behavioural modules |

Testbench covers:
- No pulse during / after synchronous reset
- No spurious pulse when `signal` held stable low
- `pos_pulse` fires for exactly 1 cycle on 0→1 transition
- `neg_pulse` fires for exactly 1 cycle on 1→0 transition
- `pos_pulse` silent on 1→0 transition
- `neg_pulse` silent on 0→1 transition
- Mid-run synchronous reset clears pulse immediately

---

## Known Issues / TODO

- [ ] **`structural_positive_edge_detect_dff.sv`**: Empty file. Implement using gate-level DFF primitive.
- [ ] **`structural_negative_edge_detect_dff.sv`**: Empty file. Implement using gate-level DFF primitive.
- [ ] Write testbench for structural variants once implemented.
- [ ] Add include filelist (`inc/edge_detect.f`).
