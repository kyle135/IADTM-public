# display_port

**Unit path:** `iadtm_ip/units/display/display_port`

## Overview

DisplayPort output controller. The HDL and HVL files exist but are nearly empty skeletons —
this unit is at the very start of implementation.

---

## HDL Files

| File | Module | Status | Notes |
|------|--------|--------|-------|
| `hdl/display_port.sv` | `display_port` | **Empty skeleton** | Module header with empty parameter and port sections; no body |

---

## HVL Files

| File | Status |
|------|--------|
| `hvl/display_port_hvl_pkg.sv` | **Empty package** — `package display_port_hvl_pkg; endpackage` only |
| `hvl/display_port_tb.sv` | **Empty** |

---

## Intended Design

A DisplayPort (DP) link-layer or physical-layer controller producing the differential
signal pairs required by the DisplayPort standard. Expected interface:

| Port | Direction | Description |
|------|-----------|-------------|
| `clk` | input | System/pixel clock |
| `rstn` | input | Active-low reset |
| `pixel_data[23:0]` | input | RGB pixel data |
| `hsync`, `vsync` | input | Sync signals |
| `dp_lane_p/n[3:0]` | output | DisplayPort differential lanes |
| `dp_aux_p/n` | inout | AUX channel |
| `dp_hpd` | input | Hot-plug detect |

---

## Known Issues / TODO

- [ ] **`display_port.sv`**: Implement port list and module body.
- [ ] **`display_port_tb.sv`** and **`display_port_hvl_pkg.sv`**: Implement after HDL is ready.
- [ ] Scope: decide whether to target DP 1.1/1.2/2.0 and whether to implement the link training state machine.
