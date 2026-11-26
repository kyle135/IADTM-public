# Xilinx ML505 Virtex-5 XC5VLX50T Platform

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../ISSUES.md).

Xilinx ISE board support for the ML505 evaluation board.

## Platform Summary

| Field | Value |
| --- | --- |
| **Status** | On hardware (2026-11-25), system clock 25 MHz with timing closed: JTAG programming, ZBT SRAM, `mips32_1x1` running boot-ROM firmware, character LCD, VGA output through the CH7301C, and a CPU-drawn 320 x 240 framebuffer (Mandelbrot with palette cycling). UARTs (the DB9 needs a null modem), PS/2 and IIC are wired but untested on the board; DDR2, Ethernet and PCIe are not implemented. Open items: `HW-029`. |
| **Maturity** | **Stub** |
| **Project path** | `iadtm_fpga/xilinx/ml505_xc5vlx50t/` |
| **Board** | Xilinx/AMD ML505 evaluation board |
| **FPGA** | Virtex-5 `XC5VLX50T-1FFG1136` (confirmed via [fpgadeveloper.com](https://www.fpgadeveloper.com/2011/06/how-to-convert-an-ml505-edk-project-for-the-xupv5.html)) |
| **Toolchain** | Xilinx ISE 14.7 (last ISE release with Virtex-5 support) plus pinned `sv2v` 0.0.13 |
| **Clock source** | 100 MHz single-ended oscillator, pin `AH15` (from the stock ML505 EDK base-system UCF); the design runs on 25 MHz system and pixel clocks from two DCMs (see [Clocks and timing](#clocks-and-timing)) |
| **Configuration storage** | On-board Platform Flash / System ACE, plus JTAG (Xilinx cable via iMPACT, or Digilent JTAG-HS2 via OpenOCD) |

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
- [x] Program through a Digilent JTAG-HS2 with OpenOCD: `make program-hs2`
      (see [Programming](#programming)). Tested on the board.

## FPGA Gates

These gates define the acceptance path for exercising every FPGA-accessible
ML505 board resource. A gate is complete only when the design builds and the
listed hardware behavior is demonstrated on the board.

- [ ] **Gate 0 - Toolchain and configuration:** Verify ISE 14.7, `sv2v`,
      `make bit`, and `make program` with the `XC5VLX50T-1FFG1136` part.
      `make bit` now completes cleanly with the CPU integrated (0 XST errors,
      0 NGDBUILD/MAP/PAR errors, PAR Timing Score 0 - all constraints met (that result analyzed no paths: see [Clocks and timing](#clocks-and-timing))
      including the 100 MHz `i_clk` domain, all signals routed; 81% LUT
      utilization). `make program-hs2` has loaded the bitstream on the
      board through a Digilent JTAG-HS2 (2026-11-25; status register
      `0x01D07DFC`, DONE set, no CRC or ID error). Gate stays open pending
      `make program` with a Xilinx cable. Until 2026-11-25 every build's boot
      ROM was all zeros (see [Firmware](#firmware)), so the CPU had never
      run code here.
- [ ] **Gate 1 - Board shell and GPIO:** Implement clock buffering, reset
      synchronization, button debounce, and a diagnostic shell covering the
      8 DIP switches, 8 user LEDs, 5 push-buttons, reset button, and 5-LED
      "LED Positions" bank.
      RTL present in `hdl/fpga_top.sv`: reset sync + `debounce` on all 5
      buttons, heartbeat + switch-mirror 8-LED bank, and the 5-LED
      "LED Positions" bank now wired as a direct debounced-button diagnostic
      (`led_pos[n]` lit while `btn[n]` is held) - pin constraints
      uncommented in `ml505.ucf` (already-real data transcribed from the
      stock ML505 EDK base-system UCF, just inactive until now). This is
      part of the same `fpga_top.sv` that's been building clean since
      Gate 0, so (contrary to this gate's earlier status here) it has been
      run through `sv2v`/XST all along - `make bit` completes cleanly with
      it (0 XST/NGDBUILD/MAP/PAR errors, PAR Timing Score 0 on an untimed clock, DRC 0 errors).
      Gate stays open pending `make program` and hardware bring-up.
- [ ] **Gate 2 - Serial and control peripherals:** Bring up both RS232 UARTs
      and the IIC EEPROM, including read/write or loopback diagnostics exposed
      through the board shell.
      RTL present: `hdl/ml505_apb_peripherals.sv` wraps two `apb_uart` plus
      one `apb_i2c` (from `iadtm_ip`), reached via `ahb_to_apb_bridge` off the
      CPU's data bus (see the CPU integration note below - the earlier
      `apb_bist_sequencer` hardware-BIST master has been retired; this
      coverage now needs CPU-driven test software instead). UART0 loopback
      needs a TXD->RXD jumper on the UART1 DB9 pins (and likewise for UART1)
      to pass; the EEPROM test needs a real I2C EEPROM at 0x50 on the IIC bus.
      Synthesizes/builds cleanly (see Gate 0); not yet tested on hardware.
- [ ] **Gate 3 - ZBT SRAM:** Implement and verify the 32-bit ZBT SRAM
      controller, including byte enables, read/write timing, clock feedback,
      walking-address tests, and data-pattern tests.
      RTL present: `iadtm_ip/units/memory/zbt_sram_controller` (generic
      controller, random-access mode, no burst) plus `sram_walking_bist`
      (data-pattern phase + a 64-point walking-address phase spread across
      the full 24-bit word-address space). The SRAM command port is now
      time-shared with the CPU's `ml505_ahb_sram_arb` (see the CPU
      integration note below) via `sw[7]`: 0 = `sram_walking_bist` owns the
      SRAM (this gate's original standalone hardware BIST), 1 = CPU owns it
      as main memory. **Clock-feedback compensation is explicitly not
      implemented** (`sram_zbt_clk_fb` is wired to a pin but only sunk) - see
      the unit's README for why that's deferred to board-specific I/O
      primitives. **On hardware (2026-11-25):** the BIST and the firmware's
      960 KB CPU test pass at 10 MHz with timing configuration `0x05`; see
      [ZBT SRAM timing](#zbt-sram-timing). The BIST now owns the SRAM from
      reset until it finishes and then hands it to the CPU, so `sw[7]` no
      longer selects the owner.

### CPU integration

A single-core `mips32_1x1` (5-stage pipelined MIPS32, `iadtm_ip/units/cpu`)
is now the board's sole bus master, replacing `apb_bist_sequencer`. Memory
map: `0x0000_0000..` SRAM (both instruction and data ports, arbitrated by
the new `hdl/ml505_ahb_sram_arb.sv`), `0x1000_0000..0x1000_FFFF` peripherals
(data port only, via `ahb_to_apb_bridge`), `0x1FC0_0000..0x1FC0_FFFF` boot
ROM (instruction port only, 64 KB, currently an all-NOP placeholder at
`iadtm_ip/units/cpu/mips32_1x1/hdl/boot_rom.hex` - no real firmware written
yet). `sw[7]` selects whether the CPU or `sram_walking_bist` owns the SRAM
(see Gate 3).

This was the first time `mips32_1` was taken through the `sv2v` -> XST 14.7
flow (its only other integration, `qmtech_ep4cgx150`, uses Quartus's native
SystemVerilog support), which surfaced several XST-only incompatibilities in
the shared `iadtm_ip` math/CPU library - all now fixed there (not just
worked around for this board), with comments at each fix site:
- `$clog2()` is entirely unsupported by XST 14.7 (confirmed with an isolated
  minimal test) - replaced with `math_common_pkg::clog2()`
  (`iadtm_ip/units/math/hdl/math_common_pkg.sv`), a portable Verilog-2001
  equivalent, across 25 files.
- `count_leading_ones`/`count_leading_zeros` used a genvar generate-for with
  an indexed part-select (XST rejects sv2v's lowering of this pattern) *and*
  had a real, tool-independent correctness bug: their final combining stage
  was hardcoded for exactly 2 elements, silently wrong for any D other than
  32 (including D=48, used by `floating_point_multiply`'s normalization).
  Replaced with a direct definitional bit-scan function - correct for any D.
- Four of `divide.sv`'s six named architectures (`digit_recurrence`,
  `radix4_srt`, `newton_raphson`, `goldschmidt`) were "correctness-first"
  placeholders using the raw `/`/`%` operators directly rather than
  implementing the named algorithm, relying on the synthesis tool's own
  divider inference - XST cannot synthesize a variable/variable divide
  operator at all. `fixed_point_divide.sv`'s default architecture changed
  from `"digit_recurrence"` to `"restoring"`, the only genuinely
  synthesizable, portable implementation; the four placeholder files are
  now guarded to return a fixed zero under `SYNTHESIS` rather than fail
  the build or (worse) silently synthesize to the wrong thing.
- `always @(*)`/`always_comb` blocks that read a memory array (`fpr` in
  `coprocessor_1`, `tlb_d`/`tlb_valid` in `memory_management_unit`) hit
  "Unexpected \<array\> event in always block sensitivity list" - fixed via
  a continuous `assign` where possible, or an explicit sensitivity list
  (excluding the array signals) guarded under `` `ifdef XILINX_ISE `` where
  the block has multi-statement/for-loop structure.
- A `for` loop nested inside an `if` inside an always block tripped "For
  loop stop condition should depend on loop variable or be static" in
  `memory_management_unit`'s TLBP logic, even though the bound is a static
  parameter - fixed by moving the `if` condition inside the loop body.

Also fixed while getting `make verilog`/`make synth` running (pre-existing,
unrelated to the CPU work, but blocking any build of this file): four stale
port-name mismatches in `fpga_top.sv`'s `zbt_sram_controller`/
`sram_walking_bist`/`sysace_mpu_controller`/`sysace_bist` instantiations from
a repo-wide port rename that was never propagated here, and ~116 lines of
uncommented `ddr2_*` UCF constraints in `ml505.ucf` (referencing nets that
don't exist in this design - now commented out, matching the file's
convention for not-yet-wired resources).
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
      `sysace_clk` 30 ns period constraint already in `ml505.ucf`. This is
      part of the same `fpga_top.sv` that's been building clean since
      Gate 0, so (contrary to this gate's earlier status here) it has been
      run through `sv2v`/XST all along.
      **`sysace_bist`'s register map was originally written from memory,
      without the DS080/UG080 datasheet in hand, and was wrong** (several
      offsets and bit positions didn't match the real map, and the
      sector-read sequence was missing the SECCNTCMDREG command write real
      hardware needs before `DATABUFRDY` will ever assert). Since DS080/
      UG080 itself was unreachable, the register map has now been
      cross-derived instead from two real, locally-installed Xilinx EDK
      14.7 sources (`sysace_v2_00_a`'s low-level driver header plus
      `xps_sysace_v1_01_a`/`sysace_common_v1_01_a`'s reference VHDL, which
      together give real byte offsets/bit masks and prove the MPU address
      bus is a direct byte address) - see that unit's README and
      `sysace_bist.sv`'s file header for the full derivation and what's
      still unverified. `make bit` completes cleanly with the corrected
      register map (0 XST/NGDBUILD/MAP/PAR errors, PAR Timing Score 0 on an untimed clock, DRC
      0 errors). There is still no golden data to check the sector-read
      path against, so `led[4]`/`led[2]` (device detect / CF present) and
      `o_read_pass` can only confirm the bus sequenced without locking up,
      not that the data read back is correct - and none of this is tested
      against real hardware yet, so the gate stays open.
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
      timing and drive the on-board DVI transmitter, then display a known
      test pattern with verified clock and data lanes.
      **ML505's on-board DVI connector is driven by a Chrontel CH7301C DVI
      transmitter chip over a 12-bit DDR RGB666 parallel bus plus I2C
      (register configuration, not raw TMDS from the FPGA)** - confirmed via
      Xilinx's own `xps_tft_v2_01_a` EDK reference core, so the
      general-purpose raw-TMDS `iadtm_ip/units/display/dvi` unit built
      earlier does not apply to this board; see
      `ip/ch7301c`'s README for that distinction and the new `ch7301c`
      driver (I2C init sequencer + RGB666/DDR video interface, both
      simulation-verified) built for it instead. It lives under this
      board's own `ip/` (not `iadtm_ip`) since it drives a chip specific
      to ML505's board, not reusable IP.
      RTL present: `ch7301c_dvi_tx` (video timing via `display/vga`'s
      `vga_syn_counters` + `ch7301c_video_if` + `ch7301c_init`) is
      instantiated in `hdl/fpga_top.sv` with `TECHNOLOGY="VIRTEX5"` (real
      `ODDR` primitives for the DDR data/clock lanes, manually unrolled -
      XST 14.7 rejects a genvar generate-for with an indexed part-select
      here, the same issue hit and fixed the same way in
      `count_leading_ones`/`zeros` during the CPU integration). Pixel clock
      is generated on-chip via a `DCM_ADV` (`CLKFX_MULTIPLY`/`CLKFX_DIVIDE`
      from the 100 MHz board oscillator) plus `BUFG` feedback. An 8-band
      color-bar test pattern generator drives `red_i`/`green_i`/`blue_i`
      from `h_count`, and the CH7301C's one-shot I2C power-up register
      sequence (5 writes, from Xilinx's own `iic_init.v`) runs automatically
      after reset. UCF pin constraints (12 data + `clk_p`/`clk_n` +
      `hsync`/`vsync`/`de`/`reset_n` at `LVCMOS33`; I2C `scl`/`sda` at
      `LVCMOS18` with `PULLUP`) are sourced from the
      [hdl/constraints ML505 board directory](https://github.com/hdl/constraints/tree/main/board/ML505)
      and `partgen`'s per-pin bank data, not guessed.
      `make bit` completes cleanly with Gate 7 integrated (0 XST errors, 0
      NGDBUILD/MAP/PAR errors, PAR Timing Score 0 - all constraints met (that result analyzed no paths: see [Clocks and timing](#clocks-and-timing)),
      including the DCM_ADV pixel-clock domain; reproduced across two
      independent clean `make clean && make bit` runs). Gate stays open
      pending `make program` and hardware bring-up (verifying the color bars
      actually appear on a real DVI monitor, and that the CH7301C I2C init
      completes without a bus error on real silicon).
      **On hardware (2026-11-25):** the colour bars appear on a VGA monitor
      through a passive DVI-to-VGA adapter on the DVI-I connector, so the I2C
      init, the pixel clock, the data lanes and the CH7301C's DACs work. The
      Xilinx init sequence already enables VGA bypass (`0x21 = 0x09`: DACBP and
      SYNCO; `0x49 = 0xC0` leaves the DACs on), per the CH7301C datasheet rev
      2.1. The digital DVI output has not been seen yet.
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

## Programming

With a Digilent JTAG-HS2 (FT232H, USB `0403:6014`) on the board's JTAG
header:

```bash
make program-hs2
```

This runs OpenOCD with `ml505_openocd.cfg` and loads `build/ml505.bit` into
the FPGA over JTAG (volatile; the Platform Flash and System ACE are not
touched). The board's chain, from the device nearest TDO:

| # | Device | IDCODE | IR length |
| --- | --- | --- | --- |
| 0 | XC5VLX50T FPGA | `0x22A96093` | 10 |
| 1 | System ACE CF controller | `0x0A001093` | 8 |
| 2 | XC95144XL CPLD | `0x59608093` | 8 |
| 3 | XCF32P Platform Flash | `0xF5059093` | 16 |
| 4 | XCF32P Platform Flash | `0xF5059093` | 16 |

To check that configuration finished, read the status register (bit 14 is
DONE):

```bash
openocd -f ml505_openocd.cfg -c 'init; puts [capture {virtex2 read_stat xc5v.pld}]; shutdown'
```

An empty scan means the cable has no target power on VREF: check that the
board is on and the cable's pin 1 (VREF) matches the header. With a Xilinx
Platform Cable USB, `make program` uses iMPACT instead.

A button near the System ACE controller makes it reconfigure the FPGA from the
CompactFlash card (all LEDs go dark while DONE stays set); `make program-hs2`
loads this design again.

## JTAG debug register

`hdl/ml505_jtag_debug.sv` puts a 2065-bit register on the FPGA's USER1
instruction (IR `0x3C2`). Read it with
`irscan xc5v.tap 0x3C2; drscan xc5v.tap 2065 0` (one hex number):

| Bits | Contents |
| --- | --- |
| 383:0 | `ml505_sram_probe` DQ samples (sample 0 in 31:0) |
| 390:384 | probe done, BIST done, pattern pass, pattern fail, walk pass, walk fail, CPU owns the SRAM |
| 422:391 | last instruction-port address |
| 455:423 | last data-port address, and whether it was a write |
| 471:456 | data-port transfers (wraps) |
| 479:472 | reset-vector fetches (saturates) |
| 487:480 | CPU reset released, data-port HSEL, HTRANS[1], HREADY, instruction-port HREADY, data-phase selects |
| 495:488 | SRAM timing configuration |
| 511:496 | `0x5A3C` |
| 1023:512 | firmware mailbox words 0-15 (APB slot 3) |
| 2047:1024 | data-port trace: the last 16 accepted transfers, entry k (0 newest) at 1024 + 64k as {data-port address, instruction-port address} |
| 2063:2048 | the trace entries' write flags |
| 2064 | the trace froze on a write to mailbox word 11 (the firmware's clear loop also writes it, so the trigger fires at start-up) |

A scan that shifts in `0xA5` (drscan value `...A5`) reruns the SRAM probe, the
BIST and then the CPU; `0xCCA6` also sets the SRAM timing configuration to
`0xCC`. The register is read without synchronizers, so live fields are a snapshot.

## ZBT SRAM timing

The SRAM (1 MB, 256K x 32, pipelined ZBT) was measured on the board with
`hdl/ml505_sram_probe.sv`, which clocks it at 12.5 MHz after reset: write data
is taken two SRAM clocks after the address, read data comes one SRAM clock after
it, and the byte enables go with the address. The address bus follows the EDK
board file's IBM-style numbering (`sram_a[30]` is board line A0, and word-address
bit k drives line A(k+1)); the data bus is reversed the same way, which a RAM
does not notice, and the byte enables match the data lanes.

Every SRAM pin is registered in its I/O cell: address and control in OLOGIC
flip-flops, DQ output and tristate in OLOGIC (no reset, so MAP packs them;
`equivalent_register_removal = "no"` keeps all 32 tristate flip-flops; the
map report's register column shows only the IDDR for DQ, so check with
`xdl -ncd2xdl`), and DQ captured by an IDDR. The forwarded SRAM clock comes from
an ODDR. The JTAG configuration byte (`0xA6`) selects the clock phase and the
read sample, so one bitstream can try them all. At 10 MHz and at 25 MHz
the inverted SRAM clock with the rising-edge sample two cycles after the
address (`0x05`, the reset value, controller `READ_LATENCY` 4) passes; at
10 MHz the n+3 sample (`0x07`) also passes. The earlier sweep at 100 MHz, where only `0x07` passed and results
changed from build to build, ran on an untimed clock.

## Clocks and timing

Until 2026-11-25 the UCF's `TIMESPEC TS_i_clk = PERIOD "i_clk" ...` named a
timing group no net belonged to, so TRCE analyzed no paths on the system clock
and every "Timing Score 0" above was empty. With `TNM_NET` added the design
needed 256 ns per cycle: the CP1 floating-point datapath is about 250 ns of
logic. `coprocessor_1` holds an FP op in EX for `FPU_LATENCY` = 25 cycles, so
`TS_fpu_multicycle` gives every path through the FPU's arithmetic (its internal
nets and its result and exception-flag outputs) 25 system clocks, as the
`qmtech_ep4cgx150` SDC does with `set_multicycle_path -setup 25`.

Two DCMs divide the 100 MHz oscillator (`i_clk_100`) by 4 on CLKDV: `u_sys_dcm`
for the 25 MHz system clock `i_clk` and `u_dvi_dcm` for the 25 MHz pixel clock
(the earlier CLKFX output was below the DCM's 32 MHz CLKFX minimum). They are
separate clocks, crossed in the framebuffer by its dual-clock RAMs. Reset waits
for the system DCM to lock. The FPU's result and exception-flag nets carry
`KEEP` in `coprocessor_1`, so the `TPTHRU` group catches every path through the
arithmetic, and `TS_fpu_multicycle` allows them 1 us (25 cycles). At 10 MHz the
worst single-cycle path was such an FPU path into the FPRs (87 ns); with it
constrained and the boot ROM in block RAM, timing closes at 25 MHz: worst path
35.8 ns of 40 ns, pixel clock 15.1 ns. `CLK_FREQ` (UART baud, LCD timing, IIC
rate) and the firmware's `DELAY_LOOPS_PER_US` follow the 25 MHz clock.

## Firmware

`sw/` builds the boot-ROM image for `mips32_1x1` (`make firmware`, run by
`make bit`): `startup/crt0.S`, `linker.ld` (code in the 16 KB boot ROM at
`0xBFC0_0000`, `hdl/ml505_boot_rom.sv`, one block-RAM copy per CPU port; `.data`, `.bss` and the stack in the top
64 KB of the SRAM), `src/ml505.h` (peripheral map) and `src/main.c`. XST reads
`sw/boot_rom.hex` while synthesizing, so a firmware change needs a rebuild; the
image is padded to the full 4K words, because XST ignores a `$readmemh` file
that does not fill the array.

APB peripherals at physical `0x1000_0000` (kseg1 `0xB000_0000`), 0x40 bytes per
slot: UART 0 and 1 (`0x000`, `0x040`), IIC (`0x080`), mailbox (`0x0C0`, sixteen
words, also on the JTAG register), character LCD (`0x100`, `hdl/ml505_apb_lcd.sv`,
4-bit ST7066U interface through the XC95144XL level shifter) and the PS/2
keyboard port (`0x140`, `apb_ps2_controller`).

The framebuffer (`hdl/ml505_ahb_framebuffer.sv`) is an AHB slave on the data
port at physical `0x1100_0000` (kseg1 `0xB100_0000`): 320 x 240 bytes of palette
indices (`0x0_0000`), 256 RGB666 palette entries (`0x2_0000`) and a control word
(`0x3_0000`: write [0] to show it instead of the colour bars; reads return [1]
vertical blank and [31:16] a frame count). Pixels and palette are write-only.
It is shown pixel-doubled at 640 x 480; the pixel memory is four byte-lane block
RAMs (32 RAMB36), because XST 14.7 never finished analyzing one 32-bit array
written a byte at a time.

`src/main.c` reports through the mailbox (word 0 `0x600DC0DE`, word 1 the stage
reached, words 2-3 and 9-14 the SRAM results), runs a 960 KB SRAM test from the
CPU, writes a banner to the LCD, sends one on both UARTs at 115200 8N1, echoes
UART 0, shows PS/2 bytes on the LCD, draws a Q4.12 fixed-point Mandelbrot set in
the framebuffer (mailbox word 15 counts rows), and then rotates its palette once
per frame during vertical blank (word 15 counts on). On the board it passes the SRAM test
with 0 errors and reaches its main loop. The UART banners are sent, but the
board's DB9 is wired DCE (UG347 §12), so a straight USB-RS232 cable needs a
null-modem adapter before they can be seen.

## Gate 6 - DDR2 MIG pin reference

MIG's wizard (`mig_v3_61`) has no ML505 board preset, so its per-pin
assignment screen must be filled in by hand. `mig` is also an old Qt GUI
binary with no headless/batch mode (it requires a live X display even via
its `-cg_exc_inp`/`-cg_exc_out` exchange-file flags), so it can't be driven
by script - this table is meant to be typed into the wizard directly.

Pulled from Xilinx's own ML505 EDK board file (real data, not guessed):
`$(XILINX_ISE_HOME)/../EDK/board/Xilinx/boards/Xilinx_ML505/data/Xilinx_ML505_v2_2_0.xbd`
(`# DDR2` section). Match by signal name/bit index, not by the internal
`ddr2_ddr_*_N` net alias in that file - that's an EDK-internal naming
artifact, unrelated to bit order. Only rank 0 is used (the single-rank
`MT4HTF3264HY-53EB4` module - see Gate 6 above); rank 1's `CKE1`/`CS#1`
exist on the board but aren't wired here.

**Address / Bank / Control** (all `SSTL18_II`):

| Signal | LOC | | Signal | LOC |
| --- | --- | --- | --- | --- |
| A0 | T31 | | A7 | P30 |
| A1 | R29 | | A8 | K31 |
| A2 | J31 | | A9 | P29 |
| A3 | R28 | | A10 | N29 |
| A4 | M31 | | A11 | M30 |
| A5 | P31 | | A12 | L30 |
| A6 | L31 | | | |
| BA0 | J30 | | BA1 | G31 |
| CAS# | E31 | | RAS# | H30 |
| WE# | K29 | | | |
| CKE0 | T28 | | CS#0 | L29 |
| ODT0 | F31 | | ODT1 | F30 |

**Clock** (`DIFF_SSTL18_II`): CK0 = AK29, CK#0 = AJ29. (Ignore the
commented-out `SSTL18_I` CLK0/1 entries later in that file section of the
`.xbd` - stale/superseded duplicates.)

**Data mask** (`SSTL18_II`): DM0=AJ31, DM1=AE28, DM2=Y24, DM3=Y31, DM4=V25,
DM5=P24, DM6=F26, DM7=J25

**DQS/DQS#** (`DIFF_SSTL18_II`): DQS0=AA29/AA30, DQS1=AK28/AK27,
DQS2=AK26/AJ27, DQS3=AB31/AA31, DQS4=Y28/Y29, DQS5=E26/E27, DQS6=H28/G28,
DQS7=G27/H27

**DQ[63:0]** (`SSTL18_II`):

| DQ | LOC | DQ | LOC | DQ | LOC | DQ | LOC |
| --- | --- | --- | --- | --- | --- | --- | --- |
| 0 | AF30 | 16 | AC28 | 32 | V29 | 48 | M28 |
| 1 | AK31 | 17 | AB25 | 33 | Y27 | 49 | L28 |
| 2 | AF31 | 18 | AC27 | 34 | Y26 | 50 | F25 |
| 3 | AD30 | 19 | AA26 | 35 | W24 | 51 | H25 |
| 4 | AJ30 | 20 | AB26 | 36 | V28 | 52 | K27 |
| 5 | AF29 | 21 | AA24 | 37 | W25 | 53 | K28 |
| 6 | AD29 | 22 | AB27 | 38 | W26 | 54 | H24 |
| 7 | AE29 | 23 | AA25 | 39 | V24 | 55 | G26 |
| 8 | AH27 | 24 | AC29 | 40 | R24 | 56 | G25 |
| 9 | AF28 | 25 | AB30 | 41 | P25 | 57 | M26 |
| 10 | AH28 | 26 | W31 | 42 | N24 | 58 | J24 |
| 11 | AA28 | 27 | V30 | 43 | P26 | 59 | L26 |
| 12 | AG25 | 28 | AC30 | 44 | T24 | 60 | J27 |
| 13 | AJ26 | 29 | W29 | 45 | N25 | 61 | M25 |
| 14 | AG28 | 30 | V27 | 46 | P27 | 62 | L25 |
| 15 | AB28 | 31 | W27 | 47 | N28 | 63 | L24 |
