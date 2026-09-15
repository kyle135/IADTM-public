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
- [ ] Constrain remaining board resources as needed. The modular ML505 UCF
      collection in the [hdl/constraints ML505 board directory](https://github.com/hdl/constraints/tree/main/board/ML505)
      provides reusable constraints for GPIO, clocks, UART, IIC, Ethernet, and
      DVI; DDR2, SysACE, PCIe, and generated-core timing constraints still need
      to come from the applicable MIG or EDK design.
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

## FPGA Gates

These gates define the acceptance path for exercising every FPGA-accessible
ML505 board resource. A gate is complete only when the design builds and the
listed hardware behavior is demonstrated on the board.

- [ ] **Gate 0 - Toolchain and configuration:** Verify ISE 14.7, `sv2v`,
      `make bit`, and `make program` with the `XC5VLX50T-1FFG1136` part.
- [ ] **Gate 1 - Board shell and GPIO:** Implement clock buffering, reset
      synchronization, button debounce, and a diagnostic shell covering the
      8 DIP switches, 8 user LEDs, 5 push-buttons, reset button, and 5-LED
      "LED Positions" bank.
- [ ] **Gate 2 - Serial and control peripherals:** Bring up both RS232 UARTs
      and the IIC EEPROM, including read/write or loopback diagnostics exposed
      through the board shell.
- [ ] **Gate 3 - ZBT SRAM:** Implement and verify the 32-bit ZBT SRAM
      controller, including byte enables, read/write timing, clock feedback,
      walking-address tests, and data-pattern tests.
- [ ] **Gate 4 - Ethernet:** Connect the MII PHY, implement PHY reset and MDIO
      management, and demonstrate packet transmit/receive using the Ethernet
      MAC with link and error status reporting.
- [ ] **Gate 5 - SysACE CompactFlash:** Implement the SysACE interface and
      demonstrate device detection, status reporting, and a verified media
      read/write path.
- [ ] **Gate 6 - DDR2 memory:** Integrate the Virtex-5 MIG-generated DDR2
      controller, close timing, complete calibration, and pass memory walking-
      pattern and sustained read/write tests.
- [ ] **Gate 7 - DVI video:** Add the ML505 DVI constraints, implement video
      timing, TMDS encoding, and Virtex-5 serialization, then display a known
      test pattern with verified clock and data lanes.
- [ ] **Gate 8 - PCI Express:** Integrate the Virtex-5 PCIe endpoint, verify
      link training and enumeration by a host, and demonstrate BAR access plus
      a controlled FPGA-to-host or host-to-FPGA data path.
- [ ] **Gate 9 - Full-board regression:** Run all peripheral diagnostics in one
      image, record pass/fail results, and retain the final UCF, generated-core
      constraints, bitstream identity, and hardware test procedure.

The JTAG cable and Platform Flash are configuration paths rather than ordinary
user-I/O peripherals; they are covered by Gate 0 and are not separate user IP.

### Constraint Sources

Use the upstream modular UCFs as the pin-level source when adding ports to this
design. Relevant files include:

- `Default.ucf`, `Clock.SystemClock.ucf`, `Clock.UserClock.ucf`
- `GPIO.Button.Cursor.ucf`, `GPIO.Button.Special.ucf`, `GPIO.LED.ucf`,
  `GPIO.LED.Cursor.ucf`, `GPIO.LED.Error.ucf`, `GPIO.Switch.ucf`,
  `GPIO.Rotary.ucf`
- `UART.ucf`, `Bus.IIC.Main.ucf`, `EthernetPHY.ucf`,
  `EthernetPHY.GMII.ucf`, `Monitor.DVI.Output.ucf`
- `Bus.LCDisplay.ucf`, `Bus.PS2.Keyboard.ucf`, `Bus.PS2.Mouse.ucf`,
  `Transceiver.SFP.ucf`, `Transceiver.SMA.ucf`,
  `Transceiver.SMA_RefClock.ucf`

These files use board-level net names, so copy the relevant `NET` constraints
into the project UCF or adapt the names at the top-level wrapper. Preserve the
electrical standards, timing exceptions, and any jumper or PHY configuration
notes from the source file.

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
