# Xilinx ML505 Virtex-5 XC5VLX50T Platform

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../ISSUES.md).

Xilinx ISE board support for the ML505 evaluation board.

## Platform Summary

| Field | Value |
| --- | --- |
| **Status** | Clock/LED/switch/button pins constrained; no build attempted yet |
| **Maturity** | **Stub** |
| **Project path** | `iadtm_fpga/xilinx/ml505_xc5vlx50t/` |
| **Board** | Xilinx/AMD ML505 evaluation board |
| **FPGA** | Virtex-5 `XC5VLX50T-1FFG1136` (confirmed via [fpgadeveloper.com](https://www.fpgadeveloper.com/2011/06/how-to-convert-an-ml505-edk-project-for-the-xupv5.html)) |
| **Toolchain** | Xilinx ISE 14.7 (last ISE release with Virtex-5 support) plus pinned `sv2v` 0.0.13 |
| **Clock source** | 100 MHz single-ended oscillator, pin `AH15` (from the stock ML505 EDK base-system UCF) |
| **Configuration storage** | On-board Platform Flash / System ACE, plus USB-JTAG (Parallel Cable IV compatible) |

## Status / TODO

This directory is a stub created when the board was acquired. The clock,
8 LEDs, 8 DIP switches, and 5 push-buttons are now constrained in
`ml505.ucf`, transcribed from the stock ML505 EDK "Base System Builder"
project's `data/system.ucf` (net prefix `fpga_0_*`). Nothing has been
synthesized or programmed yet.

- [x] Confirm exact part marking on the physical FPGA (`XC5VLX50T-1FFG1136`
      is confirmed as the ML505's device/package/speed grade).
- [x] Fill in `ml505.ucf` pin locations for clock/LEDs/switches/buttons from
      the stock ML505 EDK base-system UCF.
- [ ] Constrain remaining board resources as needed (reset button, 5-LED
      "LED Positions" bank, RS232 UARTs, IIC EEPROM, ZBT SRAM, Ethernet MAC,
      DDR2, SysACE, and PCIe all have commented reference pins in
      `ml505.ucf`; DVI is not transcribed — pull it from the source UCF).
- [x] Write an initial `hdl/fpga_top.sv` I/O demo (clock heartbeat + LEDs +
      DIP switches + push-buttons), following the pattern used in
      [`../basys2_xc3s100e/`](../basys2_xc3s100e/README.md).
- [ ] Verify the ISE 14.7 toolchain accepts the Virtex-5 device files
      installed at `$(XILINX_ISE_HOME)` (see `../../inc/tools.mk`).
- [x] Wire up JTAG programming: ML505 uses a standard Xilinx cable (Platform
      Cable USB / Parallel Cable IV), not Digilent's proprietary USB-JTAG
      chip, so `make program` runs iMPACT directly via `program.cmd` (unlike
      the Basys2 board here, which needs Digilent's `djtgcfg` in a
      container). Not yet tested against physical hardware.

## Build (once populated)

```bash
cd iadtm_fpga/xilinx/ml505_xc5vlx50t
make tool-check
make bit
```

Flow mirrors the other ISE-based boards in this repo:

```text
SystemVerilog -> sv2v -> XST -> NGDBuild -> MAP -> PAR -> TRCE -> BitGen
```
