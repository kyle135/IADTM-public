# Xilinx ML505 Virtex-5 XC5VLX50T Platform

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../ISSUES.md).

Xilinx ISE board support for the ML505 evaluation board.

## Platform Summary

| Field | Value |
| --- | --- |
| **Status** | Gate 1/2/3/5 RTL written (board shell, UART/I2C BIST, ZBT SRAM BIST, SysACE BIST with unverified register map); pins for reset/UART/IIC/SRAM/SysACE constrained; no build attempted yet |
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
      RTL present in `hdl/fpga_top.sv` (reset sync + `debounce` on all 5
      buttons, heartbeat + switch-mirror LEDs); the 5-LED "LED Positions"
      bank is not wired yet. Elaborates cleanly under iverilog/Verilator;
      **not yet run through `sv2v`/ISE or built on hardware**, so the gate
      stays open.
- [ ] **Gate 2 - Serial and control peripherals:** Bring up both RS232 UARTs
      and the IIC EEPROM, including read/write or loopback diagnostics exposed
      through the board shell.
      RTL present: `hdl/ml505_apb_peripherals.sv` wraps two `apb_uart` plus
      one `apb_i2c` (from `iadtm_ip`); `apb_bist_sequencer` (new
      `iadtm_ip/units/apb/apb_bist_sequencer`) is the APB bus master since
      this board has no CPU, and drives a UART0/UART1 loopback test plus an
      EEPROM write+read-back test, with pass/fail folded into `led[6]`/`led[4]`
      (see Gate 3 note below for the full LED map). UART0 loopback needs a
      TXD->RXD jumper on the UART1 DB9 pins (and likewise for UART1) to pass;
      the EEPROM test needs a real I2C EEPROM at 0x50 on the IIC bus.
      **Not yet run through `sv2v`/ISE or built on hardware.**
- [ ] **Gate 3 - ZBT SRAM:** Implement and verify the 32-bit ZBT SRAM
      controller, including byte enables, read/write timing, clock feedback,
      walking-address tests, and data-pattern tests.
      RTL present: `iadtm_ip/units/memory/zbt_sram_controller` (generic
      controller, random-access mode, no burst) plus `sram_walking_bist`
      (data-pattern phase + a 64-point walking-address phase spread across
      the full 24-bit word-address space), instantiated directly in
      `hdl/fpga_top.sv` (no bus fabric needed - it's the only master on that
      bus). **Clock-feedback compensation is explicitly not implemented**
      (`sram_zbt_clk_fb` is wired to a pin but only sunk) - see the unit's
      README for why that's deferred to board-specific I/O primitives.
      **Not yet run through `sv2v`/ISE or built on hardware.**
- [ ] **Gate 4 - Ethernet:** Connect the MII PHY, implement PHY reset and MDIO
      management, and demonstrate packet transmit/receive using the Ethernet
      MAC with link and error status reporting.
- [ ] **Gate 5 - SysACE CompactFlash:** Implement the SysACE interface and
      demonstrate device detection, status reporting, and a verified media
      read/write path.
      RTL present: `iadtm_ip/units/peripheral/sysace` provides a generic
      async MPU bus master (`sysace_mpu_controller`, timing-only, no
      SysACE-specific knowledge) plus `sysace_bist` (device detection, CF
      presence, best-effort sector-read sequence), instantiated in
      `hdl/fpga_top.sv` on a divide-by-4 (25 MHz) clock domain to respect the
      `sysace_clk` 30 ns period constraint already in `ml505.ucf`.
      **`sysace_bist`'s register map (CONTROLREG/STATUSREG/MPULBA/
      DATABUFFER/VERSIONREG offsets and the MPULOCKREQ/MPULOCK/CFDETECT/
      DATABUFRDY bit positions) is written from memory, not the DS080/UG080
      datasheet, and is explicitly flagged `UNVERIFIED` in the source** -
      see that unit's README before trusting `led[4]`/`led[2]` (device
      detect / CF present) against real hardware. There is also no golden
      data to check the sector-read path against, so it can only confirm the
      bus sequenced without locking up, not that the data read back is
      correct. **Not yet run through `sv2v`/ISE or built on hardware.**
- [ ] **Gate 6 - DDR2 memory:** Integrate the Virtex-5 MIG-generated DDR2
      controller, close timing, complete calibration, and pass memory walking-
      pattern and sustained read/write tests.
      **Memory part (confirmed by Kyle from the physical SODIMM):**
      `MT4HTF3264HY-53EB4` - Micron 256MB, single-rank, 64-bit (no ECC),
      DDR2-533 CL4. This matches MIG's own catalog entry exactly:
      `$(XILINX_ISE_HOME)/coregen/ip/xilinx/other/com/xilinx/ip/mig_v3_61/data/mem_tlib/ddr2_sdram/sodimms/mt4htf3264hy-53e.xml`
      (`SINGLE_RANK=1`, `DATA_WIDTH=64`, `ROW_ADDRESS=13`, `BANK_ADDRESS=2`,
      `CAS_LATENCY=4`, speed grade `53E`).
      **MIG tool version:** must use `mig_v3_61`, not the newer `mig_v3_91`
      that ships as the catalog default for this ISE 14.7 install -
      `mig_v3_91` has no Virtex-5 template data (`fpga_tlib`/`dlib` only go
      down to Spartan-6/Virtex-6); `mig_v3_61` still has the full
      `fpga_tlib/virtex5` and `dlib/virtex5/ddr2_sdram` template set.
      **Pin/electrical constraints (real, from Xilinx's own ML505 EDK board
      file, not guessed):**
      `$(XILINX_ISE_HOME)/../EDK/board/Xilinx/boards/Xilinx_ML505/data/Xilinx_ML505_v2_2_0.xbd`
      (`UCF_NET_STRING` entries, `# DDR2` section) gives the full per-pin
      `LOC`/`IOSTANDARD` map: 64-bit `DQ` + 8x `DQS`/`DQS#` pairs
      (`SSTL18_II` / `DIFF_SSTL18_II`), 13-bit address, 2-bit bank address,
      `CAS#`/`RAS#`/`WE#`, 8x `DM`, dual `CKE`/`CS#`/`ODT` (rank 0 used by
      the single-rank module actually populated; rank-1 signals exist on
      the board/schematic but are unused), and 2 differential `CLK` pairs.
      The companion `DDR2_SDRAM_mpmc.ucf` in the same EDK directory has
      calibration/placement timing constraints for the older MPMC-based
      controller, not a MIG-generated core, so it's reference-only for
      timing intent, not something to copy into this project's UCF.
      **Status:** core generation not yet attempted on hardware-verified
      output; `mig`'s batch interface (`-cg_exc_inp`/`-cg_exc_out`) is an
      undocumented internal exchange format normally written by the
      interactive wizard GUI, not meant for hand-authoring, so any
      scripted attempt at it must be treated as **UNVERIFIED** until
      checked against a real interactive MIG run or the actual generated
      RTL/UCF is reviewed line-by-line.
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
