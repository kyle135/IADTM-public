# apb_ps2_controller

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../ISSUES.md).

APB slave PS/2 receive controller.

## Overview

`apb_ps2_controller` captures PS/2 frames from `i_ps2_clk` and `i_ps2_data`, validates
start/parity/stop bits, and exposes the received byte and status over APB.

The design is receive-focused and provides:

- single-cycle APB response (`PREADY=1`)
- odd-parity and framing checks
- sticky error and overflow flags
- optional interrupt on received byte

## Register Map

| Address | Name | Access | Description |
| ------- | ---- | ------ | ----------- |
| `0x00` | `DATA` | RO | `DATA[7:0]` = received byte. Reading pops byte (`rx_valid` clears). |
| `0x04` | `STATUS` | RO | `[0]rx_valid [1]parity_err [2]framing_err [3]overflow [4]irq_pending [5]rx_busy` |
| `0x08` | `CONTROL` | RW | `[0]irq_enable [1]clear_errors (W1) [2]soft_clear (W1)` |

## Interface Summary

| Group | Signals |
| ----- | ------- |
| APB clock/reset | `i_pclk`, `i_presetn` |
| APB request | `i_paddr`, `i_pprot`, `i_pselx`, `i_penable`, `i_pwrite`, `i_pwdata`, `i_pstrb` |
| APB response | `o_pready`, `o_prdata`, `o_pslverr` |
| PS/2 | `i_ps2_clk`, `i_ps2_data` |
| IRQ | `o_irq` |

## APB Notes

- Unsupported address accesses assert `PSLVERR` during ACCESS.
- `PPROT` and `PSTRB` are accepted but not consumed by this peripheral.

## Unit Layout

```text
apb_ps2_controller/
├── hdl/apb_ps2_controller.sv
├── hvl/apb_ps2_controller_tb.sv
├── inc/apb_ps2_controller_filelist.mk
└── Makefile
```

## Quick Run

From this directory:

```bash
make verilator_all
```
