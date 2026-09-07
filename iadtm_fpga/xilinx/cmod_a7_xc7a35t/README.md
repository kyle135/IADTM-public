# Digilent Cmod A7-35T Platform

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../ISSUES.md).

Vivado board support for moving the larger console builds off the resource-
constrained Basys2 XC3S250E.

## Platform Summary

| Field | Value |
| --- | --- |
| **Project path** | `iadtm_fpga/xilinx/cmod_a7_xc7a35t/` |
| **Board** | Digilent Cmod A7-35T |
| **FPGA** | Xilinx Artix-7 `XC7A35T-1CPG236C` |
| **Clock** | 12 MHz onboard oscillator |
| **Toolchain** | Vivado |
| **Current target** | TG16 |
| **Video output** | External 8-bit resistor-ladder VGA on Pmod JA |
| **User I/O** | Two buttons, two LEDs, two external controller inputs, VGA Pmod |

## Migration Status

The Basys2 XC3S250E cannot support the current SMS, NES, and TG16 images with
useful board peripherals. The supported migration path is this Cmod A7 target.

| Console | Cmod status |
| --- | --- |
| TG16 / PC Engine | Vivado wrapper and constraints present in `tg16/` |
| NES | Wrapper and Cmod pin contract not yet ported |
| SMS | Wrapper and Cmod pin contract not yet ported |

The current repository therefore does not yet provide `make TARGET=nes bit` or
`make TARGET=sms bit` from this directory. Those targets should be added only
when their Cmod wrappers, pin assignments, and Vivado timing reports exist.

## Build

```bash
cd iadtm_fpga/xilinx/cmod_a7_xc7a35t
make tool-check
make TARGET=tg16 bit
```

The generated bitstream is:

```text
tg16/build/cmod_a7.bit
```

The shared console RTL remains authoritative under `iadtm_ip/units/`; this
board directory supplies the board wrapper, constraints, and Vivado scripts.
