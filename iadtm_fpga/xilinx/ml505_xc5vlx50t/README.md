# Xilinx ML505 Virtex-5 XC5VLX50T Platform

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../ISSUES.md).

Xilinx ISE board support for the ML505 evaluation board.

## Platform Summary

| Field | Value |
| --- | --- |
| **Status** | On hardware (2026-11-25), system clock 25 MHz with timing closed: JTAG programming, ZBT SRAM, `mips32_1x1` running firmware from a block-RAM boot ROM, character LCD, VGA output through the CH7301C, and a CPU-drawn 320 x 240 framebuffer (Mandelbrot with palette cycling). The UARTs (no signal reaches the FPGA yet; see [Firmware](#firmware)) and PS/2 are wired but untested on the board. The IIC EEPROM reads correctly from the CPU's bus (2026-12-26, `ml505_eeprom_check.tcl`); writes are untested. DDR2 (2026-11-26): a hand-written controller at 150 MHz serves the CPU at `0xA800_0000` (the first 128 MB); the firmware's address-line, byte-lane and dense 1 MB tests pass with no errors, and since 2026-11-27 a continuous soak test of all 256 MB, reached through the TLB, runs with no errors. A PCIe x1 endpoint (BARs onto the peripherals, SRAM and DDR2) is built but not yet tried in a host. Ethernet is not implemented. The CPU's EJTAG TAP rides on the FPGA's JTAG port (USER3) for OpenOCD; it passes OpenOCD's checks in simulation and, since 2026-12-26, `ml505_ocd_check.tcl` on the board (23 of 23). Since 2026-12-17 Yosys synthesizes the CPU, without its FPU (XST 14.7 can no longer build it, `BUG-090`); the bitstream meets timing and runs on the board (2026-12-26). Open items: `HW-029`. |
| **Maturity** | **Stub** |
| **Project path** | `iadtm_fpga/xilinx/ml505_xc5vlx50t/` |
| **Board** | Xilinx/AMD ML505 evaluation board |
| **FPGA** | Virtex-5 `XC5VLX50T-1FFG1136` (confirmed via [fpgadeveloper.com](https://www.fpgadeveloper.com/2011/06/how-to-convert-an-ml505-edk-project-for-the-xupv5.html)) |
| **Toolchain** | Xilinx ISE 14.7 (last ISE release with Virtex-5 support) plus pinned `sv2v` 0.0.13 |
| **Clock source** | 100 MHz single-ended oscillator, pin `AH15` (from the stock ML505 EDK base-system UCF); the design runs on 25 MHz system and pixel clocks from two DCMs, and the DDR2 controller on 150 MHz from a PLL (see [Clocks and timing](#clocks-and-timing)) |
| **Configuration storage** | On-board Platform Flash / System ACE, plus JTAG (Xilinx cable via iMPACT, or Digilent JTAG-HS2 via OpenOCD) |

## Status / TODO

The design builds, programs and runs on the board; see [What is built](#what-is-built)
and the [FPGA Gates](#fpga-gates) for what has been shown on hardware. The early
items below are kept for the record.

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
- [x] Verify the ISE 14.7 toolchain accepts the Virtex-5 device files
      installed at `$(XILINX_ISE_HOME)` (see `../../inc/tools.mk`): the ML505
      images build with it and meet timing.
- [x] Wire up JTAG programming: ML505 uses a standard Xilinx cable (Platform
      Cable USB / Parallel Cable IV), not Digilent's proprietary USB-JTAG
      chip, so `make program` runs iMPACT directly via `program.cmd` (unlike
      the Basys2 board here, which needs Digilent's `djtgcfg` in a
      container). Not yet tested against physical hardware.
- [x] Program through a Digilent JTAG-HS2 with OpenOCD: `make program-hs2`
      (see [Programming](#programming)). Tested on the board.

## What is built

`hdl/fpga_top.sv` holds one `mips32_1x1` core as the only bus master, its
memories and peripherals, the video path, the DDR2 controller, two JTAG debug
registers, and the CPU's EJTAG TAP on a third user instruction (see
[CPU EJTAG over the FPGA's JTAG port](#cpu-ejtag-over-the-fpgas-jtag-port)). The DDR2 controller runs on its own clocks; the CPU reaches it through a
clock-crossing bridge on its data port.

```text
 100 MHz oscillator (AH15)
   |
   +--> u_sys_dcm  CLKDV /4 ----------> i_clk 25 MHz: CPU, buses, SRAM, peripherals
   |       |
   |       +-- CLK0 100 MHz --> u_ddr2_pll --> 150 MHz, 150 MHz at 270 deg, 200 MHz: DDR2
   |
   +--> u_dvi_dcm  CLKDV /4 ----------> pixel clock 25 MHz: video timing, framebuffer read port


                          +--------------------------------------+
                          | mips32_1x1                           |
                          | MIPS32 pipeline, CP0, CP1 FPU        |
                          +--------------------------------------+
                            instruction port         data port
                                  |                      |
        +-------------------------+                      +--------------+---------------+---------------+------------+
        |                         |                      |              |               |               |            |
        v                         v                      v              v               v               v            v
 +--------------+         +-----------------------------------+  +--------------+  +-------------+  +------------------+  +----------------+
 | boot ROM (I) |         | ml505_ahb_sram_arb                |  | boot ROM (D) |  | ahb_to_apb_ |  | ml505_ahb_       |  | ml505_ahb_ddr2 |
 | 16 KB BRAM   |         | (instruction and data ports)      |  | 16 KB BRAM   |  | bridge      |  | framebuffer      |  | (25 -> 150 MHz)|
 +--------------+         +-----------------------------------+  +--------------+  +------+------+  | 320 x 240 x 8,   |  +-------+--------+
                                          |                                               |         | 256-colour       |          |
                          +-----------------------------------+                           |         | palette          |  +-------+--------+
                          | zbt_sram_controller               |                           |         +--------+---------+  | ml505_ddr2_    |
                          | (sram_walking_bist owns it until  |                           |                  | pixel      | controller     |
                          |  it passes, then the CPU)         |                           |                  | clock      +-------+--------+
                          +-----------------------------------+                           |                  v                    v
                                          |                                               |         +------------------+   256 MB DDR2
                                          v                                               |         | ch7301c_dvi_tx   |   SODIMM
                     1 MB ZBT SRAM (ml505_sram_probe drives the                           |         | (or colour bars) |
                     pins directly after reset)                                           |         |                  |
                                                                                          |         +--------+---------+
                                                                                          |                  v
                     +--------------------------------------------------------------------+         CH7301C -> DVI-I
                     |                                                                               (VGA via adapter)
                     v
 +------------------------------------------------------------------------------+
 | ml505_apb_peripherals: UART0 | UART1 | IIC | mailbox | LCD | PS/2 | mailbox 2 |
 +------------------------------------------------------------------------------+
     RS232 #1  RS232 #2  EEPROM   (also on JTAG)   16 x 2 LCD   keyboard


 JTAG USER1 (IR 0x3C2) --> ml505_jtag_debug: SRAM probe, BIST, CPU bus state, mailboxes
 JTAG USER2 (IR 0x3C3) --> ml505_jtag_debug: DDR2 calibration, single accesses, mode registers

 Also in fpga_top: button debounce, LEDs and DIP switches, sysace_bist (System ACE MPU port).
```

## CPU memory map

The core runs unmapped, through kseg1 (uncached): kseg1 address
`0xA000_0000 + physical`. `fpga_top` decodes the physical address on each port;
whatever no other slave claims goes to the SRAM.

| Physical | kseg1 (firmware) | Size | Ports | Slave |
| --- | --- | --- | --- | --- |
| `0x0000_0000`-`0x000E_FFFF` | `0xA000_0000` | 960 KB | I, D | ZBT SRAM, free (the firmware tests it) |
| `0x000F_0000`-`0x000F_FFFF` | `0xA00F_0000` | 64 KB | I, D | ZBT SRAM: `.data`, `.bss`, stack |
| `0x1000_0000`-`0x1000_FFFF` | `0xB000_0000` | 64 KB | D | APB peripherals, 0x40 bytes per slot (table below) |
| `0x1100_0000`-`0x1101_2BFF` | `0xB100_0000` | 75 KB | D | Framebuffer pixels, byte (x, y) at y * 320 + x; byte, halfword and word stores |
| `0x1102_0000`-`0x1102_03FC` | `0xB102_0000` | 1 KB | D | Palette, entry n at 4n: [17:12] red, [11:6] green, [5:0] blue |
| `0x1103_0000` | `0xB103_0000` | word | D | Framebuffer control: write [0] = show the framebuffer; read [1] vertical blank, [31:16] frame count |
| `0x1FC0_0000`-`0x1FC0_3FFF` | `0xBFC0_0000` | 16 KB | I, D | Boot ROM (reset vector `0xBFC0_0000`); one block-RAM copy per port |
| `0x0800_0000`-`0x0FFF_FFFF` | `0xA800_0000` | 128 MB | D | DDR2, its first 128 MB (`ml505_ahb_ddr2`) |
| `0x2000_0000`-`0x2FFF_FFFF` | (TLB only) | 256 MB | D | DDR2, all of it; above kseg1's 512 MB reach |
| anything else | | | I, D | ZBT SRAM (the 1 MB repeats) |

The instruction port reaches only the boot ROM and the SRAM. The pixels and the
palette are write-only; other framebuffer reads return 0. A DDR2 access takes about
450 ns (one word, closed page, two clock crossings); there is no instruction
fetch from DDR2 yet.

APB peripherals (`hdl/ml505_apb_peripherals.sv`; the slot is address bits
[8:6], so the eight slots repeat every 0x200 bytes):

| Offset | kseg1 | Peripheral | Registers |
| --- | --- | --- | --- |
| `0x000` | `0xB000_0000` | UART 0 (`apb_uart`), RS232 #1 | +0x00 TX data, +0x04 baud, +0x08 control, +0x0C status ([0] RX valid, [3] TX ready), +0x10 RX data |
| `0x040` | `0xB000_0040` | UART 1 (`apb_uart`), RS232 #2 | as UART 0 |
| `0x080` | `0xB000_0080` | IIC (`apb_i2c`), EEPROM bus | +0x00 device address, +0x04 TX data, +0x08 RX data, +0x0C control ([0] start, [1] clear FIFOs, [2] bus recovery), +0x10 status ([0] busy, [1] address NACK, [28:24] RX count), +0x14 interrupt, +0x18 length ([7:0] TX, [15:8] RX), +0x1C address mode; see [`apb_i2c`](../../../iadtm_ip/units/apb/apb_i2c/README.md) |
| `0x0C0` | `0xB000_00C0` | Mailbox (`ml505_apb_mailbox`) | words 0-15 at +4n; also JTAG USER1 bits 1023:512 |
| `0x100` | `0xB000_0100` | Character LCD (`ml505_apb_lcd`) | +0x00 data ([7:0], [8] RS, [9] send the high nibble only), +0x04 status ([0] busy) |
| `0x140` | `0xB000_0140` | PS/2 (`apb_ps2_controller`) | +0x00 data, +0x04 status ([0] RX valid, [3:1] errors), +0x08 control ([1] clear errors) |
| `0x180` | `0xB000_0180` | Mailbox 2 (`ml505_apb_mailbox`) | words 0-15 at +4n (DDR2 test results); also JTAG USER1 bits 1535:1024 |
| `0x1C0` | | unused | read 0, PSLVERR |

`sw/src/ml505.h` has the same map as C macros.

## FPGA Gates

These gates define the acceptance path for exercising every FPGA-accessible
ML505 board resource. A gate is complete only when the design builds and the
listed hardware behavior is demonstrated on the board.

- [x] **Gate 0 - Toolchain and configuration:** Verify ISE 14.7, `sv2v`,
      `make bit`, and `make program` with the `XC5VLX50T-1FFG1136` part.
      **Done (2026-11-25):** `make bit` builds with timing closed at 25 MHz and
      `make program-hs2` configures the board through a Digilent JTAG-HS2. The
      iMPACT path (`make program`, Xilinx cable) is untested; no Xilinx cable
      is on hand. The history below predates timing closure.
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
      **On hardware (2026-11-25):** a boundary-scan sample read all eight DIP
      switches (all on, then position 7 off, `sw[6]` = 0) and the LEDs (the
      heartbeat toggling, the switch mirror following). Still to show: each
      push-button, the reset button and the `led_pos` bank; no button press has
      been sampled yet.
- [ ] **Gate 2 - Serial and control peripherals:** Bring up both RS232 UARTs
      and the IIC EEPROM, including read/write or loopback diagnostics exposed
      through the board shell.
      RTL present: `hdl/ml505_apb_peripherals.sv` wraps two `apb_uart` plus
      one `apb_i2c` (from `iadtm_ip`), reached via `ahb_to_apb_bridge` off the
      CPU's data bus (see the CPU integration note below - the earlier
      `apb_bist_sequencer` hardware-BIST master has been retired; this
      coverage now needs CPU-driven test software instead). UART0 loopback
      needs a TXD->RXD jumper on the UART1 DB9 pins (and likewise for UART1)
      to pass. The EEPROM reads on the board (2026-12-26,
      `host/ml505_eeprom_check.tcl`, see [IIC EEPROM](#iic-eeprom)). Still open:
      EEPROM writes and both UARTs.
- [x] **Gate 3 - ZBT SRAM:** Implement and verify the 32-bit ZBT SRAM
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
      960 KB CPU test pass at 10 MHz and at 25 MHz with timing configuration `0x05`; see
      [ZBT SRAM timing](#zbt-sram-timing). The BIST now owns the SRAM from
      reset until it finishes and then hands it to the CPU, so `sw[7]` no
      longer selects the owner. **Done:** the BIST, the CPU's 960 KB test and
      the byte lanes pass at 25 MHz. Clock feedback was not needed: with every
      pin in an IOB register and the clock constrained, the fixed timing
      configuration works.

### CPU integration

A single-core `mips32_1x1` (5-stage pipelined MIPS32, `iadtm_ip/units/cpu`)
is the board's sole bus master, replacing `apb_bist_sequencer`. Its address map
is in [CPU memory map](#cpu-memory-map); the boot ROM holds the firmware in
`sw/` (see [Firmware](#firmware)).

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
don't exist in this design - commented out at the time, and since replaced by
a corrected block for the DDR2 controller; see [DDR2](#ddr2)).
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
- [ ] **Gate 6 - DDR2 memory:** Bring up the 256 MB DDR2 SODIMM, find its
      read timing, then put a controller on the CPU bus and pass walking-pattern
      and sustained read/write tests.
      **Memory part (confirmed by Kyle from the physical SODIMM):**
      `MT4HTF3264HY-53EB4` - Micron 256MB, single-rank, 64-bit (no ECC),
      DDR2-533, four MT47H32M16 (512 Mb x16) parts.
      The controller is hand-written rather than MIG-generated:
      `hdl/ml505_ddr2_controller.sv`, with `hdl/ml505_ahb_ddr2.sv` bridging the
      CPU's data port to it; see [DDR2](#ddr2). **On hardware (2026-11-26):** at
      150 MHz the firmware's address-line test (offset 0 and every power of two
      to 64 MB), byte and halfword lanes, and a dense 1 MB test (two passes,
      262,144 words each) pass with no errors, also from a cold start
      (2026-11-27). Since 2026-11-27 the firmware also soaks all 256 MB through
      the TLB, continuously, with no errors. Open: instruction fetch from DDR2.
- [x] **Gate 7 - DVI video:** Add the ML505 DVI constraints, implement video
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
      2.1. The CPU-drawn framebuffer shows on the same path. **Done** for the
      analogue output; the digital DVI output has not been seen (only a VGA
      monitor is connected).
- [ ] **Gate 8 - PCI Express:** Integrate the Virtex-5 PCIe endpoint, verify
      link training and enumeration by a host, and demonstrate BAR access plus
      a controlled FPGA-to-host or host-to-FPGA data path.
      **Built (2026-11-27), not yet tried in a host:** an x1 endpoint (Xilinx's
      Endpoint Block Plus v1.12 around the hard PCIE_EP block) with three BARs onto
      the board's address map; see [PCI Express](#pci-express). The image meets
      timing and the rest of the board works with it; the link has not trained yet
      because the board has not been in a slot with this design.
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

## Build

Since 2026-11-27 the board's RTL follows `iadtm_ip/doc/CODING_STANDARDS.md`: `fpga_top`'s
ports carry direction prefixes (`i_`, `o_`, `t_`: `o_led`, `t_sram_dq`, `o_ddr2_a`,
`i_pcie_rxp`...), `ml505.ucf` uses the same names, the system clock net is `w_clk`, and
every register has a synchronous reset except the documented exceptions (reset
synchronizers, RAMs, IOB and capture registers, the JTAG shift registers, and the pixel
clock's video read path).

```bash
cd iadtm_fpga/xilinx/ml505_xc5vlx50t
make tool-check
make bit
```

Since 2026-12-17 the CPU is synthesized by Yosys, not XST (`BUG-090`):

```text
SystemVerilog -> sv2v -> build/ml505.v -> scripts/split_cpu.py
                                            |                    |
                       build/mips32_1x1.v (the CPU)    build/ml505_xst.v (the rest,
                                            |           mips32_1x1 a black box)
             Yosys synth_xilinx -family xc5v             |
                                            |            XST
                      build/mips32_1x1.edf  +---------+  |
                                                      v  v
                                    NGDBuild (-sd build) -> MAP -> PAR -> TRCE -> BitGen
```

XST 14.7 can no longer build `mips32_1`: it runs out of memory (past 20 GB) analysing
the MIPS16e expander inside the core, and with that removed it still rejects sv2v's code
for CP0 and the MMU. The Yosys-built CPU runs on the board since 2026-12-26 (see
[CPU EJTAG over the FPGA's JTAG port](#cpu-ejtag-over-the-fpgas-jtag-port)). Yosys (`YOSYS`, default the LibreLane install's
`/NAS/tools/openroad/tools/install/yosys/bin/yosys`, 0.62) builds the core in under two
minutes and 600 MB. `scripts/split_cpu.py` takes every module under `mips32_1x1` out of
sv2v's output, leaves XST a port-only black box, and writes the Yosys script
(`build/mips32_1x1.ys`) with the parameters that `fpga_top`'s instance sets. The netlist
is flattened, so the CPU's nets reach the UCF as `u_cpu/u_cpu.<path with dots>`.
Yosys's Virtex-5 support is marked experimental, and `-abc9` (LUT mapping for delay)
uses 7-series timing for it.

The netlist was checked in simulation: Yosys's `write_verilog` of the same synthesis,
with Yosys's Xilinx cell models and ISE's `DSP48E` model, in place of the RTL core in
`hvl/ml505_ejtag_tunnel_tb`. The first netlist never drove TDO: Yosys's FSM
extraction had re-encoded the EJTAG TAP's state machine (reset by TRST) into one that
never reached Shift-DR, while the RTL scans its IDCODE. The script now turns FSM
extraction off for the whole core (`fsm_encoding "none"`). With that, the netlist
passes OpenOCD's 18 checks, in about two hours.

`make netlist_check` is the quick form, a few minutes: it simulates the CPU's Verilog
(sv2v's output) and Yosys's netlist of it in `hvl/ml505_cpu_netlist_tb`, which enters
debug mode over the TAP and streams 64 words through FASTDATA. Every word must arrive
and the two bus logs must match cycle for cycle, at 16, 24 and 48 core clocks per TCK.
Run it after a change to the core, to `split_cpu.py` or to Yosys.

OpenOCD waits at most one second of real time for a processor access
(`wait_for_pracc_rw`). A netlist simulates so slowly (a third of a millisecond per
second) that a single missed poll can use that up, and OpenOCD then stops with "Fastdata
access Failed". That is the simulation's speed, not the core: the RTL behind a 0.3 s
delay per scan fails the same way, and the netlist passes once OpenOCD's clock is slowed.
A TCK too fast for the core gives "mini program did not return to start" instead.

The CPU is built without its FPU (`FPU_ENABLE = 0`): with it the design needs about
30,100 LUTs of the 28,800, and no firmware here uses CP1. With the FPU back, the
multicycle constraint at the top of `ml505.ucf` must be uncommented.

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

`hdl/ml505_jtag_debug.sv` puts a 1536-bit register on the FPGA's USER1
instruction (IR `0x3C2`). Read it with
`irscan xc5v.tap 0x3C2; drscan xc5v.tap 1536 0` (one hex number). Until
2026-11-27 it was 2577 bits, with a 16-entry data-port trace at 2064:1024 and
mailbox 2 at 2576:2065; the trace was removed to save 1,024 flip-flops.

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
| 1535:1024 | firmware mailbox 2 words 0-15 (APB slot 6, the DDR2 results) |

A scan that shifts in `0xA5` (drscan value `...A5`) reruns the SRAM probe, the
BIST and then the CPU; `0xCCA6` also sets the SRAM timing configuration to
`0xCC`. The register is read without synchronizers, so live fields are a snapshot.

A second instance on USER2 (IR `0x3C3`, 1536 bits, in the DDR2 controller's
150 MHz clock) belongs to the DDR2 controller; its layout is in [DDR2](#ddr2).

## CPU EJTAG over the FPGA's JTAG port

The CPU is built with `EJTAG = 1` (`FEAT-086`). Its EJTAG TAP has no pins of its own:
`hdl/ml505_ejtag_tunnel.sv` carries it over the FPGA's JTAG port, so a probe on
the board's JTAG header reaches the CPU with no extra wiring. OpenOCD's
`mips_m4k` target then halts the CPU, reads and writes memory and registers,
steps, sets hardware breakpoints and resets it.

```text
 OpenOCD (mips32_1.cfg, mips_m4k)
   |  remote_bitbang, TCP
   v
 host/ejtag_bridge.py          gathers TCK cycles into batches of up to 116
   |  "S <hex>" / "R <hex>" lines
   v
 host/ejtag_xsdb.tcl           xsdb + hw_server: IR USER3 (0x3E2), one DR scan of 256 bits
   |  board JTAG header
   v
 XC5VLX50T TAP -> BSCAN_VIRTEX5 (USER3) -> ml505_ejtag_tunnel
   |  plays each batch on i_clk: TCK = 25 MHz / 48, about 520 kHz;
   |  records TDO before each rising edge
   v
 mips32_1x1 ej_tck/ej_tms/ej_tdi/ej_trst_n -> ej_tdo
```

**The register (USER3, 256 bits).** Shifted in, bit 0 first: `[7:0]` = `0xE5`
runs a batch (anything else only reads the status), `[8]` TRST, `[9]` SRST,
`[23:16]` the number of cycles n, then TMS and TDI of cycle k at bits `24 + 2k`
and `25 + 2k`. Captured: `[7:0]` = `0x4A`, `[11:8]` version 1, `[13:12]` a
Gray-coded count of finished batches, `[14]` busy, `[15]` TDO now, `[23:16]` N
(116), and TDO of cycle k at bit `24 + k`. The bridge sends a batch, then polls
until the count steps and busy clears; that poll's capture holds the batch's TDO
samples. SRST from OpenOCD holds the CPU in reset (`w_cpu_rst_n`); the core's
ECR.PrRst and PerRst outputs are not used.

**TCK speed.** OpenOCD 0.12 sends a FASTDATA block transfer as back-to-back scans
without checking each word's SPrAcc bit. Between one scan's Update-DR and the next
one's Capture-DR the CPU has only two or three TCK periods to take the word, run
its loop, and ask for the next. In simulation 12 core clocks per TCK loses words,
16 works (OpenOCD then also prints a harmless "Failed to enter Debug Mode!", which
it does when it checks DM one scan too soon), and 20 and 24 work cleanly. Yosys's
netlist has the same limit, cycle for cycle (`make netlist_check`, see
[Build](#build)). The tunnel uses 48 (`HALF = 24`, TCK about 520 kHz), three times what
the core needs.

**In simulation.** `make ejtag_check` builds `hvl/ml505_ejtag_tunnel_tb` (the
tunnel and `mips32_1x1` at 25 MHz, a `BSCAN_VIRTEX5` model driven as the FPGA's
TAP would drive it at 6 MHz, and a small ROM and RAM). It then runs
`hvl/run_ejtag_check.sh`: the bench serves scans on a TCP port
(`hvl/scan_server.cpp`), `host/ejtag_bridge.py --sim` connects to it, and
OpenOCD runs the core's own checks (`mips32_1` `hvl/ocd/ocd_check.tcl`). 18 of
18 pass. `EJTAG_HALF=N` builds the bench with another TCK half period.

**On the board (2026-12-26).** `make bit` builds it (Yosys for the CPU, see
[Build](#build)). A bitstream of `df1e3e4f`, loaded with `djtgcfg` through a Digilent
JTAG-SMT2, passes `host/ml505_ocd_check.tcl` 23 of 23, twice, with the scans carried by
`host/ejtag_openocd.tcl`: halt, the boot ROM's contents, SRAM, a 256-word FASTDATA write
(157 ms), registers, step, a hardware breakpoint, and `reset halt`. Between the two runs the
firmware's DDR2 soak finished six passes of all 256 MB with no errors. The path through
`hw_server` below has not been tried on the board.

With a Xilinx cable, the ML505 is driven from a host with `hw_server` (Vivado 2024.2's xsdb and hw_server can scan the chain
but cannot configure a Virtex-5). With `HW_SERVER_URL` set (default
`TCP:localhost:3121`; the scripts attach to a running hw_server and never start
one):

```bash
# 1. Load the bitstream (volatile), by UG191's JTAG configuration sequence
xsdb host/ml505_xsdb_load.tcl build/ml505.bit TCP:<host>:3121
# 2. The bridge, then OpenOCD on its port
HW_SERVER_URL=TCP:<host>:3121 python3 host/ejtag_bridge.py --port 44853 --xsdb
OCD_PORT=44853 openocd -f ../../../iadtm_ip/units/cpu/mips32_1/hvl/ocd/mips32_1.cfg
```

With a Digilent FT232H cable (JTAG-HS2 or JTAG-SMT2) no `hw_server` is needed: an OpenOCD
built with the `ftdi` adapter carries the scans (`host/ejtag_openocd.tcl`). Load the bitstream
with `make program-hs2` or `djtgcfg prog -d JtagSmt2 -i 4 -f build/ml505.bit`, then start the
bridge from this directory, and OpenOCD as in step 2:

```bash
python3 host/ejtag_bridge.py --port 44853 \
    --server 'openocd -f ml505_openocd.cfg -f host/ejtag_openocd.tcl'
```

Then (`telnet localhost 4444`) `halt`, `reg`, `mdw 0xbfc00000 8` and so on. For a full
check, stop that OpenOCD, start the bridge again (it serves one connection), and add the
board's script:

```bash
OCD_PORT=44853 openocd -f ../../../iadtm_ip/units/cpu/mips32_1/hvl/ocd/mips32_1.cfg \
    -f host/ml505_ocd_check.tcl
```

`host/ml505_ocd_check.tcl` compares the boot ROM with `sw/boot_rom.hex`, waits for the
firmware's main loop, reads the firmware's own SRAM and DDR2 results (DDR2 also through
the TLB pairs), and checks halt, SRAM, FASTDATA, registers, step, a hardware breakpoint
and `reset halt`. It writes only SRAM that the firmware has finished with, and ends by
restarting the firmware. Let the firmware run for two minutes first: its DDR2 soak reads
nothing back before about 90 s (measured 2026-12-26), and until then the script leaves it unchecked. In
simulation (the CPU with the board's memory map and shortened firmware) every check
passes, and a wrong ROM word and a stuck DDR2 bit are reported. The core's own `ocd_check.tcl` is for the benches: it expects
their small ROM. The xsdb scripts tell hw_server
the IR lengths of the board's chain and select only the XC5VLX50T. `make
program-hs2` (OpenOCD with a JTAG-HS2) loads the bitstream as before.

### IIC EEPROM

`host/ml505_eeprom_check.tcl` reads the board's 8 Kbit EEPROM through `apb_i2c` over the same
EJTAG path. Start the bridge again, then:

```bash
OCD_PORT=44853 openocd -f ../../../iadtm_ip/units/cpu/mips32_1/hvl/ocd/mips32_1.cfg \
    -f host/ml505_eeprom_check.tcl
```

It is read-only: it sends the EEPROM nothing but its address pointer. The CPU is halted for
about a minute and the firmware then goes on where it was. On the board (2026-12-26) all 6
checks pass: the EEPROM answers at `0x50`-`0x53` and nothing does at `0x54`-`0x57`, all 1024
bytes read the same twice, a read from the middle of a block starts at the right byte, and the
contents name the board. `ML505_EEPROM_DUMP=1` prints the contents, which include the board's
serial number.

Bytes `0x000`-`0x1FF` hold factory data (board name, FPGA part, serial number, dates and a
test pattern); do not write them. Bytes `0x200`-`0x3FF` read `0xFF` on this board. Writes have
not been tried.

## ZBT SRAM timing

The SRAM (1 MB, 256K x 32, pipelined ZBT) was measured on the board with
`hdl/ml505_sram_probe.sv`, which clocks it at 12.5 MHz after reset: write data
is taken two SRAM clocks after the address, read data comes one SRAM clock after
it, and the byte enables go with the address. The address bus follows the EDK
board file's IBM-style numbering (`o_sram_a[30]` is board line A0, and word-address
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

## PCI Express

`hdl/ml505_pcie.sv` is an x1 endpoint on the edge connector (P21): GTP0 of
`GTP_DUAL_X0Y1`, the slot's 100 MHz reference clock on `MGTREFCLK_118` (AF4/AF3),
2.5 GT/s. The PCIe logic is Xilinx's Endpoint Block Plus v1.13
(`endpoint_blk_plus_v1_13x1`) from the ISE install's EDK `block_plus_v1_13_a` pcore
(Xilinx-licensed source, not copied into the repository). `scripts/pcie_blk_fix.py`
copies it to `build/pcie_blk` and fixes one line: the x1 top connects the GTP's TX
pre-driver swing (`TXBUFDIFFCTRL`) to `TXBUFFCTRL`, a net that is never declared, so
XST tied it to 0; it now gets the `TXBUFDIFFCTRL` parameter (3'b100). v1.12 is not
used: its TX credit-calibration ROMs have no reset, and on hardware its config
completions were queued but never sent. CoreGen's `pcie_blk_plus_v1_15` delivers only
its documentation in batch mode (no example design). The block RAM sites for the
core's buffers match Xilinx's example UCF for the XC5VLX50T-FF1136.

| BAR | Size | Maps to (physical) | Contents |
| --- | --- | --- | --- |
| 0 | 64 KB | `0x1000_0000` | APB peripherals, both mailboxes (CPU mailbox at +0xC0) |
| 1 | 1 MB | `0x0000_0000` | ZBT SRAM (the top 64 KB is the CPU's `.data`, `.bss` and stack) |
| 2/3 | 256 MB, 64-bit, prefetchable | `0x2000_0000` | All of the DDR2 |

IDs: vendor `10EE`, device `0007`, subsystem `10EE:0505`, class `0x058000` (memory
controller, other); 128-byte max payload; no interrupts.

`hdl/ml505_pcie_tlp.sv` serves the BARs on the core's 62.5 MHz TRN interface, one TLP
at a time: memory writes (byte enables split into word, halfword or byte
transfers), memory reads up to 32 DW answered with one CplD, a UR completion for
other non-posted requests, and messages and stray completions dropped. Its accesses
cross to the system clock with toggle handshakes and become the second master on
`hdl/ml505_ahb_arb2.sv`, which shares the data bus with the CPU: when the PCIe side
asks, it lets the CPU's current data phase finish, holds the CPU's next address
phase aside, runs the PCIe transfer and replays the held one once the PCIe data phase
has ended. A testbench with the core replaced by a TLP model (3,000 random TLPs per
seed, five seeds, against a CPU model making back-to-back pipelined transfers into
memory with random wait states) passes with no errors.

Until 2026-12-18 the held transfer was replayed during the PCIe data phase, which
AHB-Lite allows but the board's slaves do not expect: `ml505_ahb_sram_arb` has no
HREADY input and takes an address phase only while idle, so after a PCIe read of the
SRAM the replayed CPU transfer was taken by the bus but not by the SRAM arbiter, and
the CPU's load returned the PCIe read's data (a store was lost). The real CPU never
overlaps an address phase with a stalled data phase of its own, so only PCIe traffic
can cause it, and it had not been run on the board. The [board bench](#board-bench)
found it; the replay now costs one more cycle per PCIe access. The bitstream must be
rebuilt to carry the fix.

JTAG USER1 bits 1663:1536 hold the endpoint's status: [0] link up, [1] TRN out of
reset, [3:2] 0, [6:4] link power state, [7] bus master
enabled, [15:8] bus, [20:16] device, [23:21] function, [39:24] command register,
[55:40] link status, then counts of memory writes, memory reads, UR completions and
dropped TLPs, and the signature `0xE5` in [127:120]. Bits 1759:1664 hold the core's
`cfg_dstatus`, `cfg_status`, `cfg_dcommand`, `trn_tbuf_av` and TX handshake, a count
of TRN resets released and the measured `trn_clk` (signature `0xC2`). `host/ml505_debug.py`
reads and decodes the whole register through OpenOCD, and `host/ml505_host.py` reads
and writes the BARs through `/sys` once the card enumerates.

In a PC the board takes 5 V from J15 (the disk-drive connector); never connect the
power brick at the same time (UG347). PERST# goes to the CPLD, not the FPGA, so the
endpoint uses the board's own reset. The FPGA loses its configuration when the PC
reboots, so for the BIOS to see the card at power-up it must load from the Platform
Flash: `host/ml505_prom.sh` writes `build/ml505.bit` to both XCF32P PROMs, and SW3
must be set to Config Address 000 (positions 1-3 down; address 001 selects an empty
revision and the FPGA waits forever with no CRC error) and MODE 110, Slave SelectMAP
(4 up, 5 up, 6 down), with 7 and 8 down (ON is up). SW3 is the configuration DIP
switch, not SW8 next to the user buttons. A JTAG `JPROGRAM` (`irscan xc5v.tap 0x3CB`)
reloads the FPGA from the PROM, as the PROG button does.

**Status (2026-11-28): the card does not enumerate yet (`HW-031`).** In the test PC
(root port `00:1c.3`, a chipset x1 slot) the link trains at x1, 2.5 GT/s, and stays up
with no receive errors, but the hard block's data link layer never finishes flow-control
initialisation: `l0_dl_up_down` shows InitFC2, `l0_dll_vc_status` stays 0, and the core
advertises no receive credits. Only the two TLPs that arrive right after link-up are
received (and rejected as unsupported); the host's configuration reads never reach the
card and come back as all ones. Ruled out: the IDs and BARs (the core's defaults behave
the same), reference-clock termination, the BRAM sites (they match Xilinx's example UCF)
and the AR 25427 items (L0s replay, the Link Upconfigure TS2 bit). Next: try a
CPU-attached slot (`00:01.x` or `00:02.0`), then simulate the core (ISim with the
secureip PCIE_EP and GTP models) against a root-port model to see why InitFC2 does not
complete.

**2026-12-19:** [`pcie_only/`](pcie_only/README.md) is an image with only the endpoint, a
4 KB memory and a recorder of the link's packets in both directions, built and timed but not
yet run on the board. The `l0_dll_vc_status` = 0 above may mean nothing: in v1.13 that pin of
the hard block is not connected. The new image connects it.

**2026-12-25:** its `make link_check` now runs in Questa and passes: the core as built,
against a root port made from the same hard block with Xilinx's encrypted models, trains to
L0, completes flow-control initialisation and answers configuration and memory requests. The
stall is therefore not reproduced in simulation; the recording of that simulated link is a
reference for the board's ([`pcie_only/`](pcie_only/README.md)).

## Board bench

`make board_check` (also `make verilator_all`) runs `hvl/ml505_board_tb.sv` in Verilator
(VER-068): `fpga_top` built from the bitstream's own source list (`XILINX_ISE` defined;
`SYNTHESIS` not, so the CPU's simulation checks run), in about 20 s. It needs Verilator 5.052,
the repository's pinned version (`VERILATOR_HOME`): Ubuntu 24.04's 5.020 cannot build the
CPU's assertions, so the bench is not in the `unit_bench_gate` workflow. What is not RTL in
the repository is replaced by stand-ins of our own, and the board by models:

| File | Stands for |
| --- | --- |
| `hvl/virtex5_prims_model.sv` | `DCM_ADV`, `PLL_BASE`, `BUFG`, `IBUFDS`, `OBUFDS`, `IOBUF`, `IOBUFDS`, `ODDR`, `IDDR`, `IDELAYCTRL`, `IODELAY` (UG190 behaviour; unmodelled parameter values stop the run) |
| `hvl/bscan_virtex5_model.sv` | `BSCAN_VIRTEX5`; `bscan_sim_pkg::chain` picks USER1, 2 or 3 |
| `hvl/pcie_blk_plus_model.sv` | Endpoint Block Plus v1.13 (`endpoint_blk_plus_v1_13x1`) and the root port: configuration space from the core's parameters, BAR decode, TRN receive and transmit with framing checks, completion checks |
| `hvl/zbt_pipelined_sram_model.sv` | the 1 MB pipelined ZBT SRAM, at the pins, in the board's address-pin order |
| `../../hvl/ddr2_sodimm_model.sv` | the MT4HTF3264HY SODIMM: JEDEC initialization, bank state and timing checks, write DQ/DQS timing, DM |
| `iadtm_ip` `i2c_slave` | the CH7301C's I2C port |
| `hvl/ml505_bench_rom.hex` | the boot ROM (copied to `sw/boot_rom.hex` in the run directory): a CPU loop on the SRAM, the mailbox and DDR2 |

The DDR2 model's read round trip (FPGA CK edge to read data back at the FPGA, 4.6 ns)
was fitted to the tap sweep of 2026-11-26, so the calibration run captures at
`READ_SLOT` 4 with the reset tap 5, as on the board. The bench checks, in order: the
clocks lock; the SRAM probe and BIST; the CH7301C's five register writes and the
HSYNC period; the DDR2 initialization and calibration capture; enumeration (IDs,
class, BAR sizes; BAR2/3 placed above 4 GB, so 4-DW headers); BAR0 mailboxes; BAR1
(SRAM) and BAR2 (DDR2) with random lengths and byte enables, zero-length reads,
throttled TRN handshakes and a check of every written word in the memory models
(the BAR-to-physical map, the SRAM pin order and the DDR2 row/bank/column split);
UR completions for reads over 32 DW, of 1024 DW and locked reads, and dropped
messages and stray completions; a link down and re-enumeration; the JTAG USER1 PCIe
status word (link, bus master, bus/device, counts); and that the CPU's counter in the
SRAM and in mailbox word 1 only ever steps by one while the PCIe traffic runs.
`BOARD_TB_ARGS="+OPS=n +SEED=n"` sets the random operations per memory (default 120)
and the seed; `+TRACE` prints every PCIe access on the system bus and
`+BUS_FROM=<ns> +BUS_TO=<ns>` the data bus cycle by cycle. The bench also failed, as it
should, against four deliberately broken copies of the design: `ml505_ahb_arb2` as it
was before the fix described under [PCI Express](#pci-express), BAR1's window with address bit 2 dropped, completions with
a zero lower address, and DDR2 reads taking beat 0 from the wrong capture edge.

Not covered: the Xilinx core itself, the GTP and link training (so `HW-031` cannot be
reproduced here), Ethernet, SysACE (no device; its BIST times out as on a board without
a card), the UARTs and PS/2.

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
for the 25 MHz system clock `w_clk` (`i_clk` before 2026-11-27) and `u_dvi_dcm` for the 25 MHz pixel clock
(the earlier CLKFX output was below the DCM's 32 MHz CLKFX minimum). They are
separate clocks, crossed in the framebuffer by its dual-clock RAMs. Reset waits
for the system DCM to lock. The FPU's result and exception-flag nets carry
`KEEP` in `coprocessor_1`, so the `TPTHRU` group catches every path through the
arithmetic, and `TS_fpu_multicycle` allows them 1 us (25 cycles). At 10 MHz the
worst single-cycle path was such an FPU path into the FPRs (87 ns); with it
constrained and the boot ROM in block RAM, timing closes at 25 MHz: worst path
35.8 ns of 40 ns, pixel clock 15.1 ns. `CLK_FREQ` (UART baud, LCD timing, IIC
rate) and the firmware's `DELAY_LOOPS_PER_US` follow the 25 MHz clock.

Since 2026-11-27 the CPU's register files are LUT RAM on ISE builds: the GPRs
(`registers.sv`, four byte-lane arrays with three read ports) and the FPRs
(`coprocessor_1.sv`, one write port) had a reset loop that made XST build them as
3,072 flip-flops with 32:1 read multiplexers. Without the reset they start at zero
after configuration (their INIT value), not after a later reset. With the palette
in block RAM and the JTAG bus trace removed, LUT use fell from 25,751 (89%) to
21,009 (72%); 40 RAMB36 and 5 RAMB18 are used. The FPU's paths now start and end
at the FPR RAMs as well as flip-flops, so `TS_fpu_multicycle` runs FROM and TO the
group `fpu_sources` (`FFS RAMS`); with the old `FFS` group those paths were timed
as single cycles (224 ns). Timing closes at 39.1 ns of 40 on the system clock,
6.51 ns of 6.67 on the DDR2 clock, and 266.7 ns of 1 us on the FPU paths.

Since 2026-12-17 (`BUG-090`, see [Build](#build)) the CPU comes from Yosys without
its FPU, and `TS_fpu_multicycle` is commented out. With Yosys's default LUT mapping
the system clock missed by 21 ns (61.0 ns: 55 levels of logic from the TLB lookup
through forwarding into the ALU, two thirds of it routing at 92% of the LUTs);
`-abc9` maps for delay and uses 15% fewer LUTs. The build of 2026-12-19
uses 22,457 LUTs (77%) and 98% of the slices, and timing closes at 38.64 ns of 40 on
the system clock, 6.50 ns of 6.67 on the DDR2 clock and 4.00 ns of 4.00 on the PCIe
core's 250 MHz clock (its minimum period; the logic paths have 0.03 ns to spare).

The build of 2026-12-24 (RTL of `404e8b89` with the `split_cpu.py` of `2c529fbe`) still
meets every constraint, but with little left on the system clock: 39.85 ns of 40
(0.147 ns of slack, against 1.36 ns on 2026-12-19), 6.52 ns of 6.67 on the DDR2 clock and
4.00 ns of 4.00 on the 250 MHz clock. It uses 22,823 LUTs (79%), 17,503 registers (60%),
97% of the slices and 46 of 60 block RAMs. The longest path goes from the data address in
MEM through the TLB lookup and forwarding into the multiplier's DSP48 slices; 31.0 of its
39.9 ns are routing. `make netlist_check` passes on this netlist. It has not been on the
board.

The build of 2026-12-26 (`df1e3e4f`, `MAP_SEED = 2`) has: it meets every constraint at
39.67 ns of 40 on the system clock and 6.63 ns of 6.67 on the DDR2 clock, with 22,681 LUTs
(78%) and 97% of the slices, and `make netlist_check` passes on its netlist.

The placer's seed alone moves that period by 1 to 2 ns, so `MAP_SEED` in the `Makefile`
sets it (map's `-t`): 2 since 2026-12-24, the best of the seeds tried so far; map's own
default is 1. Shortest system clock period in ns, on the same logic outside the CPU:

| Seed | CPU of 2026-12-19 (`f5126984`) | `404e8b89` | `0398e999` (CHANGELOG 7.24) |
| --- | --- | --- | --- |
| 1 | 38.644 | 39.853 | 39.850 |
| 2 | 37.286 | 38.613 | 38.276 |
| 3 | 39.355 | 39.913 | 38.554 |
| 4 | 37.444 | 39.189 | 39.924 |
| Mean | 38.18 | 39.39 | 39.15 |

The slack lost between 2026-12-19 and 2026-12-24 could not be traced to a commit: 36 runs of map
and par on seven CPU netlists from those days (same logic outside the CPU) all met 40 ns, at 37.0
to 39.97 ns, and nothing in them separates a change in the core from placement:

| CPU at | Runs | Mean, ns | Standard deviation | Best to worst |
| --- | --- | --- | --- | --- |
| `f5126984`, 2026-12-19 | 8 | 38.56 | 0.90 | 37.29 to 39.96 |
| `12992561`, 2026-12-19 | 4 | 39.69 | 0.23 | 39.40 to 39.95 |
| `efe77d88`, 2026-12-19 | 4 | 38.14 | 0.74 | 37.60 to 39.19 |
| `28006fb7`, 2026-12-19 | 8 | 38.81 | 1.16 | 37.00 to 39.97 |
| `e1eb3c2e`, 2026-12-22 | 4 | 38.92 | 1.04 | 37.59 to 39.96 |
| `404e8b89`, 2026-12-24 | 4 | 39.39 | 0.61 | 38.61 to 39.91 |
| `0398e999`, 2026-12-24 | 4 | 39.15 | 0.86 | 38.28 to 39.92 |

A permutation test finds no difference among the seven (p = 0.23), nor between the first and
`404e8b89` (p = 0.13). A loss of some tenths of a ns would not show in so few runs. One run in four
came within 0.2 ns of 40 ns, so judge a change to the core by several seeds, not by one build.

`make netlist_check` passes on the CPU of `0398e999` as well.

A seed that suits one netlist need not suit the next: after a change that misses 40 ns,
try others with `make timing MAP_SEED=n` (delete `build/ml505_map.ncd` first).

The DDR2 controller has its own clocks from `u_ddr2_pll`, a PLL fed by the
system DCM's 100 MHz CLK0 (VCO 600 MHz): 150 MHz, the same at 270 degrees, and
200 MHz for IDELAYCTRL. Their PERIOD constraints are derived from
`TS_i_clk_100`; the 150 MHz domain closes at 6.5 ns of 6.67. The CPU reaches it
through `ml505_ahb_ddr2`, whose toggle handshakes cross between the clocks, and
the UCF ignores timing between `w_clk` and the DDR2 clock (`TS_sys_to_ddr2`,
`TS_ddr2_to_sys`).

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
4-bit ST7066U interface through the XC95144XL level shifter), the PS/2
keyboard port (`0x140`, `apb_ps2_controller`) and a second mailbox (`0x180`, the
DDR2 results).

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
CPU, then a DDR2 test (results in mailbox 2: word 0 `0xDD220002` when done, word 1
the failing address lines, words 2-3 the byte and halfword lanes, words 4-6 the
dense 1 MB test), shows `ML505 DDR2 ok` or `FAIL` on the LCD's first line, writes a banner on its second line, sends one on both UARTs at 115200 8N1, echoes
UART 0, shows PS/2 bytes on the LCD, draws a Q4.12 fixed-point Mandelbrot set in
the framebuffer (mailbox word 15 counts rows), and then rotates its palette once
per frame during vertical blank (word 15 counts on). On the board it passes the SRAM test
with 0 errors and reaches its main loop. The UART banners are sent, but none has
been seen on a PC yet. The board's DB9 is wired DCE (UG347 §12), so a straight
USB-RS232 cable needs a null-modem adapter. Even with one, a boundary-scan sample
showed `uart1_rx` never leaving idle while the PC transmitted, so the fault is
in the cable path. Parked; the next check is a pin 2-3 loopback on the cable
alone.

In its main loop the firmware also soaks the whole 256 MB of DDR2, one 4 KB page
per loop so the palette, PS/2 and UART keep running. Physical `0x2000_0000` is
above kseg1's reach, so it maps the DDR2 through the TLB. Since 2026-12-11 the core
has the 4KEc TLB (`FEAT-051` step 3): each of the 16 entries maps an even/odd pair of
4 KB pages (Index [3:0]; EntryHi VPN2 [31:13]; EntryLo0/EntryLo1 PFN [25:6], C [5:3]
= 2 uncached, D, V, G; PageMask 0). `tlb_map(index, va, pa_even, pa_odd)` writes one
pair, and the 16 pairs map a 128 KB window at kseg2 `0xC000_0000`, moved every 32
pages. Two adjacent pages must share one entry: two entries matching the same address
make the TLB write take a Machine Check. Before, with the R3000-layout TLB, the 16
single-page entries mapped a 64 KB window. The pair version compiles (2026-12-16, `mips-elf-gcc` 15.3.0 from
`/NAS/tools/mips-elf`, no warnings) and has run on the board since 2026-12-26. Each pass
writes every word, then reads every word back, so each word waits about 40 s on
refresh alone; the pattern depends on the address and the pass, and odd passes
write the complement. Mailbox 2 words 7-11 hold passes, errors, progress (the byte
offset, bit 31 set while reading), the first failing offset and the failing bits;
the LCD's first line shows `DDR2 ok pass N` or `DDR2 FAIL pass N`. The address-line
test also covers offset 2^27 (the upper 128 MB, through the TLB) and checks that a
word reads the same through kseg1 and through the TLB (word 1 bit 1). An exception
now records its vector (`0x200` or `0x380`), BadVAddr, Cause and EPC in mailbox 2
words 12-15 before the core stops.

## DDR2

The SODIMM (`MT4HTF3264HY-53EB4`, 256 MB, one rank) is four MT47H32M16 parts
(512 Mb x16, four banks, 13 row and 10 column bits). DDR2-533 parts allow tCK
3.75-8 ns; the controller runs at 150 MHz (6.67 ns), clear of the 8 ns limit.

**Pins.** `ml505.ucf`'s DDR2 block comes from the EDK board file
`$(XILINX_ISE_HOME)/../EDK/board/Xilinx/boards/Xilinx_ML505/data/Xilinx_ML505_v2_2_0.xbd`.
Its DDR2 address and bank ports use IBM bit numbering (bit 0 = MSB), as its SRAM
ports do: port `DDR2_DDR_ADDR0` is the DRAM's A12 and `DDR2_DDR_BANKADDR0` is BA1,
so `o_ddr2_a[k]` takes port `ADDR(12-k)` and `o_ddr2_ba[k]` takes `BANKADDR(1-k)`.
Taking the port names as A0/BA0 passed every read/write test at column 0, because
a permuted row address is harmless, but sent mode-register writes to the wrong
bits (MR `0x0432` arrived with reserved burst length and CAS latency and test mode
set) and dropped column bits. Three of the four chips then stored only two beats
per burst, and everything worked only after the board's CompactFlash design (a
MIG controller) had initialized the DRAM. DQ, DQS and DM keep the port numbering;
any order within their byte lanes is harmless, so which byte lane is which chip is
not established. I/O standards are the board file's: `SSTL18_II` /
`DIFF_SSTL18_II`, no DCI (U2's read window was narrower with DCI). Only rank 0's
CS#, CKE and ODT are used.

**Controller.** `hdl/ml505_ddr2_controller.sv` uses CAS latency 3, burst length
4, write recovery 3, DLL on, full drive strength and 75-ohm on-die termination.
It runs the JEDEC power-up sequence (CKE low for 218 us, precharge, EMR2, EMR3,
EMR, MR with DLL reset, precharge, two refreshes, MR, OCD default and exit) and
refreshes every 6 us. Each access is closed-page: ACTIVATE, one READ or WRITE
burst of four 64-bit beats, PRECHARGE. A CPU word is one beat; a write masks the
other beats and bytes with DM.

- Commands, address, CKE and ODT are registered in their IOBs on the falling
  clock edge, so they change half a cycle away from the CK edge that samples
  them. CK comes from an ODDR.
- DQS is an ODDR on the 150 MHz clock, edge-aligned with CK. DQ and DM are ODDRs
  on the 270-degree clock, so each bit is centred on its DQS edge. TRCE (OFFSET
  OUT) gives DQS 6.25-6.34 ns after the board clock, CK 6.43 ns, and DQ/DM edges
  2 ns either side of each DQS edge, the same on every lane.
- Reads ignore DQS. Each DQ goes through an IODELAY (0-63 taps of about 78 ps,
  set per byte lane) into an IDDR on the 150 MHz clock, and every lane is read
  at one capture slot. At 150 MHz every lane reads at that slot for taps 0-23
  and one half-cycle later from about tap 29, so all lanes use tap 5.

Byte address mapping: [2:0] byte in the beat, [12:3] column, [14:13] bank,
[27:15] row. `hdl/ml505_ahb_ddr2.sv` is the CPU's AHB slave: it holds HREADY low
and passes one transfer at a time to the controller with toggle handshakes
across the clocks. A CPU word access takes about 450 ns.

**JTAG (USER2, IR `0x3C3`, 1536 bits).** `drscan xc5v.tap 1536 0` reads the
status. Scans that start with:

- `0xA6` load the next 64 bits as the configuration and run a calibration (write
  one four-beat pattern to column 0 of the configured row, read it back, keep
  the raw capture); `0xA5` runs one with the current configuration. One also runs
  after initialization.
- `0xA7` run one access from the next 64 bits: [27:0] DDR2 byte address, [28]
  write, [63:32] data (a word write or read). With [29] it is a mode-register
  write instead (BA = [27:26], A = [12:0]); with [30] the controller reruns its
  whole initialization; with [31] the burst starts at column [12:3] exactly and a
  write sends the calibration pattern.

| Configuration bits | Contents |
| --- | --- |
| 47:0 | IODELAY tap per byte lane, six bits each (lane 0 in 5:0); 5 after reset |
| 60:48 | calibration row |
| 62:61 | calibration bank |

| Status bits | Contents |
| --- | --- |
| 767:0 | calibration capture: cycle c (0-5) at 128c, as {falling samples DQ 63:0, rising samples DQ 63:0} |
| 768 | initialization done |
| 769 | IDELAYCTRL ready |
| 770 | a calibration run has finished |
| 775:772 | state |
| 783:776 | calibration runs finished |
| 831:784 | taps in use |
| 846:832 | {bank, row} of the last calibration |
| 863:848 | refreshes issued |
| 879:864 | CPU accesses finished (wraps) |
| 1023:1008 | `0xD2D2` |
| 1279:1024 | the last read's whole burst (any source), beat k at 64k |
| 1311:1280 | the last JTAG read word |
| 1319:1312 | JTAG accesses finished (wraps) |

The burst at 1279:1024 is overwritten by every CPU read, so it is only meaningful
while the CPU is not using the DDR2. The firmware's soak test now uses the DDR2
continuously, so with the standard firmware the burst shows whatever the CPU read
last.

**On the board (2026-11-26).** The calibration reads all eight lanes with no bit
errors. The firmware's tests pass: the address-line test (offset 0 and every power
of two to 64 MB, all written before any is read), byte and halfword lanes
(`0x44332211`, `0xBEEF2211`), and a dense 1 MB test (two passes of 262,144 words,
the second complemented). They pass from a cold start too (2026-11-27). Since
2026-11-27 the firmware's soak test covers all 256 MB through the TLB (see
[Firmware](#firmware)); full passes complete with no errors. Not yet done:
instruction fetch from DDR2.

Two faults outside the DDR2 path were found on the way: the board file's IBM
numbering above, and the CPU's shifter, which on ISE builds could only shift by
0-7 (`fixed_point_shift_rotate` had a fixed 3-bit shift amount meant for an 8-bit
datapath), so the firmware's `1 << k` addresses aliased for k of 8 or more.
The soak test then found a third, in XST: on ISE builds every TLB-mapped data
access went to physical page 0 plus the page offset. The TLB found the entry, but
XST 14.7 synthesized `memory_management_unit`'s lookup with the physical page
number stuck at 0 (it reported all 320 PFN register bits of the data MMU as
unconnected); simulating XST's netlist of the module alone reproduced it, and the
lookup is now written differently under `XILINX_ISE` (`BUG-061`).
