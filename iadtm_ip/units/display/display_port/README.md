# display_port

**Unit path:** `iadtm_ip/units/display/display_port`

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../ISSUES.md).

## Overview

Behavioral DisplayPort link prototype with HPD synchronization, a simplified
training-state sequence, approximate 8b/10b symbol generation, lane mapping,
and an AUX-channel idle stub. It is not a compliant DisplayPort transmitter.

**Maturity:** **Behavioral**

---

## HDL Files

| File | Module | Status | Notes |
|------|--------|--------|-------|
| `hdl/display_port.sv` | `display_port` | Behavioral prototype | Simplified link-training and symbol-generation model |

---

## HVL Files

| File | Status |
|------|--------|
| `hvl/display_port_hvl_pkg.sv` | Skeleton package |
| `hvl/display_port_tb.sv` | Skeleton testbench |

---

## Current Interface

A DisplayPort (DP) link-layer or physical-layer controller producing the differential
signal pairs required by the DisplayPort standard. Expected interface:

| Port | Direction | Description |
|------|-----------|-------------|
| `clk` | input | System/pixel clock |
| `rst_n` | input | Active-low reset |
| `pixel_data[23:0]` | input | RGB pixel data |
| `hsync`, `vsync` | input | Sync signals |
| `dp_lane_p/n[3:0]` | output | DisplayPort differential lanes |
| `dp_aux_p/n` | inout | AUX channel |
| `dp_hpd` | input | Hot-plug detect |

---

## Known Issues / TODO

- Replace the approximate encoder with compliant DisplayPort 8b/10b coding.
- Implement AUX transactions, DPCD capability exchange, and sink-driven training feedback.
- Replace pseudo-serial lane outputs with a physical transceiver interface.
- Implement `display_port_tb.sv` and `display_port_hvl_pkg.sv`.
- Scope: decide whether to target DP 1.1/1.2/2.0 and whether to implement the link training state machine.
