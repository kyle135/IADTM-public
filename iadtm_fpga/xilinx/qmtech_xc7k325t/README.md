# QMTECH XC7K325T Development Board (Kintex-7) Platform

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../ISSUES.md).

Vivado board support for QMTECH's Kintex-7 development board, which is to take over from the
[ZedBoard](../zedboard_xc7z020/README.md) for the consoles that need external memory. Two
images so far: a board shell (LEDs and buttons) and a test of the whole DDR3. No console
runs here yet; the order for moving them is [below](#moving-the-consoles-over).

## Platform Summary

| Field | Value |
| --- | --- |
| **Status** | New (2026-12-24). The board is on order. Both images pass their benches; neither has been through Vivado, and nothing has run on hardware. |
| **Maturity** | **Simulation Verified** (our RTL; the DDR3 controller itself is Vivado's and is not simulated here) |
| **Project path** | `iadtm_fpga/xilinx/qmtech_xc7k325t/` |
| **Board** | QMTECH XC7K325T Development Board, schematic of 2023-11-20. QMTECH's XC7K325T *core* board is a different board with other pins. |
| **FPGA** | Kintex-7 `XC7K325T-1FFG676C`; Vivado part `xc7k325tffg676-1` |
| **Toolchain** | Vivado 2026.1 or later for the free licence (see [Vivado](#vivado)); Verilator for the benches |
| **Clock source** | 50 MHz oscillator on `F22` |
| **On-board memory** | 256 MB DDR3, Micron `MT41K128M16JT-125:K`, 16 bits, on the FPGA's own pins (bank 34) |
| **Configuration storage** | `S25FL128L`, 16 MB SPI flash on four data lines; the mode pins select it |
| **Power** | 6 V, 2 A, 5.5 x 2.1 mm barrel jack, switch SW4 |
| **User I/O** | Three LEDs (D2, D3, D7) and two buttons (SW2, SW3). SW1 is PROGRAM_B, D1 is DONE, D4 is the 3.3 V supply |
| **Expansion** | Three 12-pin Pmods (J11, J12, J13), a 50-pin header with 42 I/O (JP5) |
| **Programming** | A Xilinx JTAG cable on the 6-pin header J1; the board has no USB-JTAG |

**The HDMI, USB, Ethernet and microSD sockets are not the FPGA's.** On the schematic every one
of them goes to the connector for a Raspberry Pi CM4 and to nothing else, so without a CM4 they
do nothing, and a console cannot use them. Video, controllers, the SD card and sound have to
come in through the Pmods and JP5.

## FPGA Resources

| Resource | XC7K325T | XC7Z020 (ZedBoard) |
| --- | ---: | ---: |
| Six-input LUTs | 203,800 | 53,200 |
| Flip-flops | 407,600 | 106,400 |
| Block RAM (36 Kb) | 445 | 140 |
| DSP48E1 | 840 | 220 |
| Processing system | none | two Cortex-A9 |

For scale: the PS1 (rev 1.30) takes 49,104 LUTs and 90.5 block RAM tiles on the ZedBoard, and the
Saturn (CHANGELOG 7.02) 44,339 and 133. Either is about a quarter of this part's LUTs.

## What is built

| Image | Top | What it shows |
| --- | --- | --- |
| `IMAGE=shell` (default) | [`hdl/fpga_top.sv`](hdl/fpga_top.sv) | D7 blinks at 1 Hz; D2 is on while SW2 is held, D3 while SW3 is held. No vendor IP but one MMCM. |
| `IMAGE=ddr3` | [`hdl/ddr3_test_top.sv`](hdl/ddr3_test_top.sv) | D7 blinks; D2 on: the DDR3 controller has calibrated; D3 on: at least one pass over all 256 MB and no error; D3 blinking fast: an error or a stall. SW2 starts again, SW3 injects one error. `make read IMAGE=ddr3` prints the results. |

```text
 50 MHz (F22) -> qk7_clk_rst: MMCM (VCO 1000 MHz) -+-> 25 MHz: LEDs, buttons, resets
                                                    +-> 200 MHz -> ddr3_mig (Vivado's controller) <-> DDR3-800
                                                                     |  user port, 128 bits at 100 MHz
                                                                     v
                              JTAG USER1 <- qk7_jtag_status <- ddr3_mem_test
```

| File | Purpose |
| --- | --- |
| [`hdl/qk7_clk_rst.sv`](hdl/qk7_clk_rst.sv) | MMCM, buffers and reset; a behavioural model outside Vivado |
| [`hdl/ddr3_mem_test.sv`](hdl/ddr3_mem_test.sv) | The memory test, on the controller's user port |
| [`hdl/qk7_jtag_status.sv`](hdl/qk7_jtag_status.sv) | A read-only register on JTAG instruction USER1 |
| [`mig/ddr3_mig.prj`](mig/ddr3_mig.prj) | The controller's settings and pins; Vivado generates the controller from it into `build/` |
| [`qmtech_xc7k325t.xdc`](qmtech_xc7k325t.xdc), [`ddr3_test.xdc`](ddr3_test.xdc) | Constraints: shared, and the DDR3 image's own |
| [`qmtech_xc7k325t_master.xdc`](qmtech_xc7k325t_master.xdc) | Every usable pin, commented out, to copy from |
| [`tcl/`](tcl/) | Vivado scripts: elaborate, controller, synthesis, implementation, load, read-out |
| [`hvl/`](hvl/), [`sw/pin_check.py`](sw/pin_check.py) | Benches with models of the controller's user port and BSCANE2; the pin check |

### The memory test

Each pass has four steps over every address: write a pattern, read it back, write its inverse
with a byte mask that changes with the address, read the merge back. The pattern changes from
pass to pass: the address itself, every line toggling every beat, a hash, a walking one. A pass
moves 1.07 GB, so at DDR3-800's 1.6 GB/s it takes at least 0.67 s. The read-out has the number of
passes and wrong bursts, which data lines were ever wrong, and the first error's address, step
and bits.

## DDR3

| Setting | Value | Why |
| --- | --- | --- |
| Rate | 400 MHz clock, 800 MT/s | The most a -1 part allows with the internal VREF (DS182, table 18, note 2), and the board gives it no other: the VREF pins carry DDR3 signals (`W4`, `AD3`) |
| User port | 128 bits at 100 MHz (4:1) | As in QMTECH's example |
| Part in the generator | `MT41K128M16XX-15E` | As in QMTECH's example; its timing is slower than the -125 fitted |
| Read termination | `SSTL15_T_DCI` in the FPGA | **Not calibrated:** the board has no resistors on bank 34's VRN and VRP (`U4`, `T7` are unconnected), which DCI needs as its reference. QMTECH's example is built the same way and met timing in their files |

The missing DCI resistors are the first thing to suspect if calibration fails or reads show
errors. QMTECH's example also has `DCI_CASCADE {34}` on bank 34, a bank cascaded to itself; it
is left out here. If Vivado's DRC or the generator objects, add
`set_property DCI_CASCADE {34} [get_iobanks 34]` to `ddr3_test.xdc` and set `dci_cascade` to 1 in
`mig/ddr3_mig.prj`, as they have it.

The controller's settings are QMTECH's example (`Test04_DDR3`, built with Vivado 2018.3) with
the debug port off. Its 47 pins, taken from the schematic here, are the same as in their file.

## Pins and headers

Pins come from QMTECH's schematic (`hardware/` in
[their repository](https://github.com/ChinaQMTECH/QMTECH_Kintex-7_Development_Board)). All 400 I/O
balls on it carry the function that Vivado's own pin report gives them for this part.
`make pin_check` compares every pin used here with the master XDC.

| Header | Bank, voltage | Notes |
| --- | --- | --- |
| J11 | 15 and 14, 3.3 V | Pins 1/7, 2/8, 3/9 and 4/10 are four real P/N pairs (2/8 and 4/10 reversed) |
| J12 | 14, 3.3 V | Three pairs; 4 and 10 are from two different ones |
| J13 | 14, 3.3 V | Pin 8 (`B25`) is PUDC_B with 1K to ground: unusable for USB data or anything with a pull-up |
| JP5 | 12, VCCO_12 | 21 pairs; also VCCO_12 (3, 4), 5 V (49, 50), ground (1, 2, 47, 48) |

The Pmods are 22.9 mm apart as on Digilent's boards (measured on QMTECH's drawing), so a double
module such as a VGA Pmod fits J11 with J12, or J12 with J13. PUDC_B low means that every I/O has a
weak pull-up until the FPGA is configured.

**Measure VCCO_12 before the first load.** The schematic feeds it from 3.3 V through R31 and
R32; the manual's text agrees, but its button drawing and one of QMTECH's examples say 1.8 V. JP5
pin 3 against pin 1 settles it. At 1.8 V, SW2, SW3 and everything on JP5 become `LVCMOS18`.

### Proposed console wiring

Modules that already work on the ZedBoard, each plugged straight in:

| Header | Module | Why there |
| --- | --- | --- |
| J11 | Sipeed PMOD DVI (HDMI socket) | Its four signal pairs land on J11's four FPGA pairs |
| J12 | iCESugar PMOD-USBHOST | Its USB data is on pins 1, 2, 7 and 8, and J13's pin 8 has the 1K to ground |
| J13 | Digilent PmodSD | Uses pins 1-4 for SPI; pin 8 is the card's DAT2, which SPI mode ignores |
| JP5 | Sound: **to be chosen** | The board has no codec. An I2S DAC module needs three or four wires from JP5 |

The other way to do video is a VGA Pmod: it keeps the consoles' present 12-bit VGA output but takes
two headers, so the SD card or the controllers would move to JP5 on jumper wires.

## Vivado

The free Vivado licence covers this part only from 2026.1: its BASIC tier has every Kintex-7,
while the free edition up to 2025.2 stops at the XC7K160T. So 2024.2, which builds the
ZedBoard, cannot build this board without a paid licence. The two can be installed side by side,
and this folder's Makefile looks for 2026.1. BASIC is free but needs a licence file from AMD's
licensing site even so, renewed every year, and it allows one ILA with five probes. (AMD's
[licensing options](https://www.amd.com/en/products/software/adaptive-socs-and-fpgas/vivado/vivado-licensing-options.html)
and [FAQ](https://www.amd.com/en/products/software/adaptive-socs-and-fpgas/licensing-faq.html); the
part by part list is from [bard0's summary](https://bard0.com/insights/vivado-2026-1-licensing.html),
all read 2026-12-24. Confirm by building the shell.) If the installation is not where
[`tools.mk`](../../../iadtm_ip/inc/tools.mk) looks, give its path:

```bash
make bit XILINX_VIVADO_HOME=<path to>/2026.1/Vivado
```

## Build and programming

```bash
cd iadtm_fpga/xilinx/qmtech_xc7k325t
make sim_check                  # pins, both benches; no Vivado needed
make bit                        # the shell
make program
make bit     IMAGE=ddr3
make program IMAGE=ddr3
make read    IMAGE=ddr3
```

`tcl/impl.tcl` writes no bitstream if setup or hold slack is negative. Connect the cable to J1 by
its labels, pin 1 first: 3V3 (the cable's VREF), GND, TCK, TDO, TDI, TMS. Loads are volatile.

| Target | Purpose |
| --- | --- |
| `make verilog`, `synth`, `bit`, `timing` | Elaborate, synthesise, implement, print the timing summary, for `IMAGE` |
| `make program` | Load the image over JTAG (`HW_SERVER=host:port` for a remote one) |
| `make read IMAGE=ddr3` | Print the memory test's results twice, a second apart |
| `make sim_check` | `pin_check`, `verilator_smoke` (shell) and `ddr3_check` (memory test) |
| `make verilator_lint` | Both benches with `-Wall` |

## Gates

- [ ] **Gate 0 - Supplies and toolchain:** VCCO_12 measured; `make bit` completes with timing met;
      the cable sees `xc7k325t`; `make program` loads the shell.
- [ ] **Gate 1 - Shell:** D7 blinks at 1 Hz; SW2 lights D2 and SW3 lights D3, neither the other.
- [ ] **Gate 2 - DDR3:** D2 comes on; `make read` shows passes counting and no error for an hour,
      from cold and warm; SW3 then shows exactly one error.
- [ ] **Gate 3 - Modules:** the DVI test pattern on J11, a controller on J12, the SD card on J13, and
      a tone from whatever JP5 gets.
- [ ] **Gate 4 - Memory port:** the ZedBoard's HP ports replaced (step 1 below), its latency measured.
- [ ] **Gate 5 - Flash:** the FPGA configures itself from the S25FL128L at power-up.

## Moving the consoles over

What the ZedBoard gave the consoles, and what stands in for it here:

| On the ZedBoard | Here |
| --- | --- |
| PS DDR through `S_AXI_HP0` and `HP1` (AXI3, 64 bits, on the console's clock) | A bridge from two such ports to the controller's user port, with the clock crossing the PS did inside |
| `ps7_init` and files written into the DDR over `xsdb` before the bitstream | The controller calibrates by itself. The files come from the SD card (`zedboard_sd_loader` with `zedboard_ddr_writer`, plain RTL), or over JTAG through a small writer |
| EMIO GPIO read-outs (`ps1_perf.tcl`, `ss_read.tcl`), and the A9 reading the DDR | `qk7_jtag_status`, and the same JTAG writer for reading |
| VGA port | DVI on J11 (`display/dvi`, `SERIES7`), after the scan doubler or scan-out each console has |
| ADAU1761 codec | The JP5 module |
| Eight switches, five buttons, eight LEDs, OLED | Two buttons and three LEDs: volume, scanlines and the like move to the controller, or to JP5 |

The addresses fit: the PS1's and the Saturn's memories are below `0x0300_0000`, and the TurboDuo's
single block at `0x1000_0000` wraps to 0 when the bridge drops the bits above 256 MB.

1. **The memory port.** One module with the ports of `ps1_zedboard_ps7`, so the tops hardly
   change, tested against the same benches and models as the consoles use now, then its read
   latency measured as the Saturn's probe did. That number decides how fast the PS1 and the Saturn
   run: the ZedBoard's HP0 gave the first beat in 247 ns on average. The bandwidth is not the
   worry: 1.6 GB/s at most, against 0.54 GB/s for both of the PS1's ports flat out.
2. **TurboDuo**, first console. 7,517 LUTs and one memory port, so it tries the picture, sound, SD
   card, controllers and the port with the least else to go wrong.
3. **PS1.** Both ports, and the BIOS already loads from the SD card. The LUTs it lacked on the
   ZedBoard are here: main RAM or VRAM caches can grow with the 445 block RAMs.
4. **Saturn.** Last, because it is unfinished and its limits were the ZedBoard's. **Its decision D4
   (2026-12-24, the CD block's firmware on the Zynq's ARM) cannot carry over:** there is no
   ARM here. The reason for it, 8,861 LUTs left, is gone too, so the earlier decision, the firmware
   on `mips32_1` (8,912 LUTs), fits again. Worth settling before Gate 10 is started on the ARM.

The 32X, Neo Geo, Mega Drive and SNES use the same HP0 port and can follow in any order; the SMS,
NES and TG16 HuCard builds need no DDR and only the modules.

## Verification

`make sim_check`, 2026-12-24, Verilator 5.020 (not the repository's 5.052, which this host lacks):

- `pin_check`: the 6 pins in the XDCs and the 47 in `ddr3_mig.prj` agree with the master XDC.
- `fpga_top_tb`: 8 checks (heartbeat period, each button and its own LED, a bounce).
- `ddr3_test_tb`: 28 checks on good memory (five passes, the read-out over the JTAG model, one
  injected error, a restart), then seven planted faults, all reported: a data line stuck, two data
  lines shorted, an address line stuck, DM ignored, one bad cell (its address and bit named), a
  port that stops answering, and no calibration. The model of the user port also checks the
  handshake rules of UG586.

`make verilator_lint` gives no width, latch or undriven warning. Yosys 0.72 maps both images to
7-series cells (the test image without the controller: about 1,130 LUTs, 1,640 flip-flops).

**Not checked:** anything in Vivado, so the constraints' syntax, the controller's generation from
`mig/ddr3_mig.prj`, timing and the DRC are open; the Tcl scripts ran only against stand-ins for
Vivado's commands. The controller itself and the DDR3's signals are not simulated.

## Revision History

| Date | Change | Author |
| --- | --- | --- |
| 2026-12-24 | New platform: pins from the schematic, board shell, DDR3 controller settings and memory test, benches, Vivado scripts, the order for moving the consoles. Simulated only. | Kyle D. Gilsdorf |
