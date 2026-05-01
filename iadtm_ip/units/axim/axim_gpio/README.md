# axim_gpio

**Unit path:** `iadtm_ip/units/axim/axim_gpio`

## Overview

AXI4-Lite to GPIO controller bridge. Provides memory-mapped register access to a set of
general-purpose I/O pins. The HDL file `gpio_controller.sv` exists but has an empty body
and no declared parameters or ports — this is a skeleton/placeholder.

---

## HDL Files

| File | Module | Status | Notes |
|------|--------|--------|-------|
| `hdl/gpio_controller.sv` | `gpio_controller` | **Empty skeleton** | Module header with empty parameter/port list and no body |

---

## Intended Design

An AXI4-Lite slave with GPIO output pins. Expected registers:

| Register | Offset | Description |
|----------|--------|-------------|
| `GPIO_DATA` | `0x00` | Read/write data register |
| `GPIO_DIR` | `0x04` | Direction register (1=output, 0=input) |
| `GPIO_STATUS` | `0x08` | Input pin read-back |

| Port | Direction | Description |
|------|-----------|-------------|
| `s_axi_aclk` | input | AXI clock |
| `s_axi_aresetn` | input | AXI reset (active-low) |
| AXI4-Lite slave channels | — | AW, W, B, AR, R |
| `gpio_out[N-1:0]` | output | GPIO output pins |
| `gpio_in[N-1:0]` | input | GPIO input pins |
| `gpio_dir[N-1:0]` | output | Direction control |

---

## Verification

No testbench found.

---

## Known Issues / TODO

- [ ] **`gpio_controller.sv`**: Implement parameter list, port list, and module body.
- [ ] Write testbench after HDL is implemented: verify register read/write, direction control, output pin drive, input pin read-back.
