# QMTECH XC7K325T Development Board (Kintex-7) Platform

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../ISSUES.md).

Vivado board support for QMTECH's Kintex-7 development board. Three consoles moved here from the
[ZedBoard](../zedboard_xc7z020/README.md) on 2026-12-27: the [PS1](ps1/README.md), the
[Saturn](ss/README.md) and the [TurboDuo with the SuperGrafx](tg16/README.md). Before them come three
images to bring the board up with: a shell (LEDs and buttons), a test of the whole DDR3, and a latency
measurement of the [memory port](#the-memory-port) that the consoles use. Nothing has run on the
board yet.

## Platform Summary

| Field | Value |
| --- | --- |
| **Status** | New (2026-12-24), the consoles since 2026-12-27. Every image passes its benches; [trial builds](#trial-builds) for a smaller part in the same package check the constraints, the DDR3 controller and the timing. Nothing has been built for the XC7K325T itself or run on hardware. |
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

For scale: on the ZedBoard the PS1 (rev 1.30) took 49,104 LUTs and 90.5 block RAM tiles, and the
Saturn 49,457 and 135.5. Either is about a quarter of this part's LUTs.

## What is built

| Image | Top | What it shows |
| --- | --- | --- |
| `IMAGE=shell` (default) | [`hdl/fpga_top.sv`](hdl/fpga_top.sv) | D7 blinks at 1 Hz; D2 is on while SW2 is held, D3 while SW3 is held. No vendor IP but one MMCM. |
| `IMAGE=ddr3` | [`hdl/ddr3_test_top.sv`](hdl/ddr3_test_top.sv) | D7 blinks; D2 on: the DDR3 controller has calibrated; D3 on: at least one pass over all 256 MB and no error; D3 blinking fast: an error or a stall. SW2 starts again, SW3 injects one error. `make read IMAGE=ddr3` prints the results. |
| `IMAGE=probe` | [`hdl/hp_probe_top.sv`](hdl/hp_probe_top.sv) | The memory port with the Saturn's latency probe on each side. D7 blinks; D2 on: calibrated; D3 on: both probes finished without an error, blinking fast: an error. SW2 starts again. `make read IMAGE=probe` prints the latencies. |
| `IMAGE=ps1` | [`ps1/hdl/ps1_qk7_top.sv`](ps1/hdl/ps1_qk7_top.sv) | [The PS1](ps1/README.md) |
| `IMAGE=ss` | [`ss/hdl/ss_qk7_top.sv`](ss/hdl/ss_qk7_top.sv) | [The Saturn](ss/README.md) |
| `IMAGE=tg16`, `IMAGE=sgx` | [`tg16/hdl/tg16_qk7_top.sv`](tg16/hdl/tg16_qk7_top.sv) | [The TurboDuo and the SuperGrafx](tg16/README.md) |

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
| [`hdl/qk7_ddr3_hp.sv`](hdl/qk7_ddr3_hp.sv) | [The memory port](#the-memory-port), with `qk7_hp_bridge`, `qk7_hp_port`, `qk7_async_fifo`, `qk7_sync_fifo` and `qk7_jtag_mem` in it |
| [`qmtech_xc7k325t.xdc`](qmtech_xc7k325t.xdc) | Constraints that all images share; [`ddr3_test.xdc`](ddr3_test.xdc) and [`hp_probe.xdc`](hp_probe.xdc) are those images' own |
| [`ddr3_port.xdc`](ddr3_port.xdc) | Constraints for any image with the memory port |
| [`hdl/qk7_console_clk.sv`](hdl/qk7_console_clk.sv) | A console's clock from the 50 MHz oscillator |
| [`hdl/qk7_line_scaler.sv`](hdl/qk7_line_scaler.sv), [`hdl/qk7_dvi_out.sv`](hdl/qk7_dvi_out.sv) | [The picture](#the-picture) on DVI |
| [`hdl/qk7_axi_guard.sv`](hdl/qk7_axi_guard.sv) | Lets the Saturn be reset while its bursts on the memory port finish |
| [`hdl/qk7_axi_merge.sv`](hdl/qk7_axi_merge.sv) | A second master, which can wait, on one of the memory port's slaves (for the Saturn's sector buffer; not in an image yet) |
| [`console.xdc`](console.xdc), [`console_scaler.xdc`](console_scaler.xdc) | The consoles' modules on J11, J12, J13 and JP5; the scaler's clocks |
| [`qmtech_xc7k325t_master.xdc`](qmtech_xc7k325t_master.xdc) | Every usable pin, commented out, to copy from |
| [`tcl/`](tcl/) | Vivado scripts: elaborate, controller, synthesis, implementation, load, read-out |
| [`hvl/`](hvl/), [`sw/pin_check.py`](sw/pin_check.py) | Benches with models of the controller's user port and BSCANE2, stand-ins for the consoles' memory models ([`hvl/standin/`](hvl/standin/)); the pin check |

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

## The memory port

[`qk7_ddr3_hp`](hdl/qk7_ddr3_hp.sv) stands in for the ZedBoard's ARM side: the ports of
`ps1_zedboard_ps7`, name for name, plus the 200 MHz clock, the controller's reset, an error flag
and the DDR3's pins. With `HP2 = 1` it has a third port, for the Saturn's sound RAM; without it that
logic is not built. A console ties the ports it does not use off.

```text
 HP0 (AXI3, 64 bits) -> qk7_hp_port -+                                     DDR3
 HP1 (AXI3, 64 bits) -> qk7_hp_port -+-> round robin -> Vivado's controller <-> 256 MB
 HP2 (the same, HP2 = 1) -----------+   (qk7_hp_bridge)
 JTAG USER4 ---------> qk7_jtag_mem -+
 console clock, up to 100 MHz   |    100 MHz (ui_clk)
```

- **What it takes:** INCR bursts of 1 to 16 beats of 8 bytes, any byte strobes, and narrow single
  beats; reads answered in order. That is all the PS1, Saturn and TurboDuo ask for. Any other
  burst gets SLVERR, writes nothing and sets `o_err`. Address bits 31 to 28 are dropped.
- **Order:** a write is answered once the controller has taken its last command. The controller is
  set to `Normal` ordering, which keeps requests to the same bank in order (UG586), so what one
  port has been told is written, the other port reads.
- **No port can block another.** A read goes to the controller only when there is room for
  its data, a write only when all of it is here.
- **Reset:** `o_fclk_resetn` rises when the DDR3 has calibrated; hold the console in reset with it.
- **Size:** about 2,000 LUTs (780 of them small RAMs) and 1,940 flip-flops without the
  controller, no block RAM (Yosys 0.72).

To use it, add `$(PORT_SOURCES)` and `ddr3_port.xdc` to an image as `IMAGE=probe` does.

### Latency

The number that decides how fast the PS1 and the Saturn run is a read's first beat. The
ZedBoard's HP0 gave it in **247 ns** on average. In simulation at 57 MHz the port needs **about
300 ns, and that rests on an assumption**: 24 user clocks (240 ns) for the controller itself, for
which AMD's guide gives no figure. The bridge and both clock crossings add about 60 ns.

| The controller's own latency, assumed | First beat on the console's side |
| ---: | ---: |
| 16 clocks | 225 ns |
| **24 clocks** | **301 ns** |
| 32 clocks | 385 ns |

It would have to be 18 or 19 clocks to match the ZedBoard. The one published measurement found,
[ZipCPU's](https://zipcpu.com/zipcpu/2025/05/28/memtest.html) on another Kintex-7, has 26 to 28
for this controller through its AXI side, and about 11 for the open-source UberDDR3, which is the
thing to try if this one proves too slow. A single write's answer takes about 90 ns, against 140 on the
ZedBoard. Bandwidth is not the limit: both ports flat out at 57 MHz got 855 MB/s writing and 905
reading, of the 914 that the port's clock has.

`make read IMAGE=probe` measures it on the board: HP0 alone, HP1 alone and both at once, least,
most and mean of 2,560 accesses of each kind, in the units of the ZedBoard's measurement. Its last
line gives the value of `UI_LAT` for [`hvl/qk7_ui_model.sv`](hvl/qk7_ui_model.sv), which replaces
the assumption in every bench.

### Files over JTAG

In place of the ZedBoard's `xsdb`, for any running image with the memory port; hold the console in
reset meanwhile (each console's `make load` does). A load is read back and compared.

```bash
make load FILES="bios.bin@0x01200000 game.bin@0x02000000"
make dump ADR=0x01200000 BYTES=524288 FILE=dump.bin
make gpio VALUE=0x1             # write the 64 GPIO bits, read the 64 that come back
```

At the cable's 30 MHz the wire alone takes 0.3 s a megabyte each way; what Vivado and the cable
add is not known yet.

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

### Console wiring

Modules that already work on the ZedBoard, each plugged straight in, and a sound module on wires:

| Header | Module | Why there |
| --- | --- | --- |
| J11 | Sipeed PMOD DVI (HDMI socket) | Its four signal pairs land on J11's four FPGA pairs |
| J12 | iCESugar PMOD-USBHOST | Its USB data is on pins 1, 2, 7 and 8, and J13's pin 8 has the 1K to ground |
| J13 | Digilent PmodSD | Uses pins 1-4 for SPI; pin 8 is the card's DAT2, which SPI mode ignores |
| JP5 | An I2S DAC module | The board has no codec |

#### Sound: the I2S DAC on JP5

The images send 16-bit stereo I2S, 64 bits a frame, without a master clock. That suits a module that makes
its own, as those with a PCM5102A do. **This choice is a proposal:** no module has been bought or tried.

| JP5 pin | Module | FPGA |
| --- | --- | --- |
| 1 | GND | |
| 3 | VIN, once VCCO_12 is measured as 3.3 V | |
| 5 | SCK, held low by the FPGA (the module then uses BCK) | `AD21` |
| 7 | BCK | `AE22` |
| 9 | DIN | `AE23` |
| 11 | LCK | `V21` |

### The picture

DVI needs 25 MHz or more, and monitors want steady lines. The PS1's scan-out has its own 25.156 MHz clock and goes
straight out. The Saturn and the TurboDuo send lines at their own pace, so
[`qk7_line_scaler`](hdl/qk7_line_scaler.sv) stretches each doubled line over 640 pixels of a 25 MHz clock with four lines of
memory and no frame buffer. That works because all clocks come from the one oscillator and each console's is chosen so
that its line lasts a whole number of pixels: 795 for the Saturn, 794 for the TurboDuo.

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

### Trial builds

Vivado 2024.2 and its free licence cover the XC7K160T, which comes in the same FFG676 package with the same pins, speed
grade and kinds of cells. `TRIAL=1` builds any image for it, to check what does not depend on the size: the constraints, the
DDR3 controller's generation, the rules, the routing and the timing. The result does not fit the board, and
`make program` refuses it.

```bash
make bit TRIAL=1 IMAGE=ps1
```

All of them met timing on 2026-12-27, the worst setup slack 0.988 ns (`ss`: 0.870 ns):

| Image | Hold slack | LUTs | Registers | Block RAMs | DSPs |
| --- | --- | --- | --- | --- | --- |
| `ps1` | 0.029 ns | 56,179 | 40,152 | 90.5 | 167 |
| `ss` (with Gate 10's CD processor) | 0.052 ns | 74,286 | 38,570 | 283 | 42 |
| `tg16` | 0.044 ns | 16,952 | 13,415 | 60.5 | 28 |
| `sgx` | 0.014 ns | 16,576 | 13,671 | 66 | 23 |
| The XC7K325T has | | 203,800 | 407,600 | 445 | 840 |

## Build and programming

```bash
cd iadtm_fpga/xilinx/qmtech_xc7k325t
make sim_check                  # pins and every bench of this folder; no Vivado needed
make bit                        # the shell
make program
make bit     IMAGE=ddr3
make program IMAGE=ddr3
make read    IMAGE=ddr3
make bit     IMAGE=probe
make program IMAGE=probe
make read    IMAGE=probe        # the memory port's latency
make bit     IMAGE=ps1          # or ss, tg16, sgx: then each console's own README
```

`tcl/impl.tcl` writes no bitstream if setup or hold slack is negative. Connect the cable to J1 by
its labels, pin 1 first: 3V3 (the cable's VREF), GND, TCK, TDO, TDI, TMS. Loads are volatile.

| Target | Purpose |
| --- | --- |
| `make verilog`, `synth`, `bit`, `timing` | Elaborate, synthesise, implement, print the timing summary, for `IMAGE` |
| `make bit TRIAL=1` | A [trial build](#trial-builds) with Vivado 2024.2 |
| `make program` | Load the image over JTAG (`HW_SERVER=host:port` for a remote one) |
| `make read IMAGE=ddr3` | Print the memory test's results twice, a second apart |
| `make read IMAGE=probe` | Measure the memory port's latency (`RUNS=10`) |
| `make load`, `dump`, `gpio` | [Files over JTAG](#files-over-jtag) |
| `make sim_check` | `pin_check`, `verilator_smoke` (shell), `ddr3_check` (memory test), `port_check` (the bridge), `jtag_check` and `probe_check` (the board's Tcl scripts against the RTL; they need `tclsh`), `video_check` (the scaler and DVI) |
| `make tg16_check` | The TurboDuo's whole image. The other consoles' are in their folders |
| `make console_check` | The consoles' own memory benches on the port (about ten minutes) |
| `make verilator_lint` | Two benches and the probe image with `-Wall` |

## Gates

- [ ] **Gate 0 - Supplies and toolchain:** VCCO_12 measured; `make bit` completes with timing met;
      the cable sees `xc7k325t`; `make program` loads the shell.
- [ ] **Gate 1 - Shell:** D7 blinks at 1 Hz; SW2 lights D2 and SW3 lights D3, neither the other.
- [ ] **Gate 2 - DDR3:** D2 comes on; `make read` shows passes counting and no error for an hour,
      from cold and warm; SW3 then shows exactly one error.
- [ ] **Gate 3 - Modules:** a picture on J11, a controller on J12, the SD card on J13 and sound from JP5. The
      TurboDuo's image with a HuCard uses all four.
- [ ] **Gate 4 - Memory port:** its latency measured. Written and simulated 2026-12-24, three ports since
      2026-12-27; the probe's trial build meets timing. Still open: `make bit IMAGE=probe` for the
      XC7K325T; D3 comes on; `make read IMAGE=probe` gives the latency without an error; `make load` works on the cable.
- [ ] **Gate 5 - Flash:** the FPGA configures itself from the S25FL128L at power-up.

Each console then has its own board test, in its README.

## The consoles

What the ZedBoard gave the consoles, and what stands in for it here:

| On the ZedBoard | Here |
| --- | --- |
| PS DDR through `S_AXI_HP0` to `HP2` (AXI3, 64 bits, on the console's clock) | [`qk7_ddr3_hp`](#the-memory-port): a bridge from up to three such ports to the controller's user port, with the clock crossing the PS did inside |
| `ps7_init` and files written into the DDR over `xsdb` before the bitstream | The controller calibrates by itself. The files come from the SD card (`zedboard_sd_loader` with `zedboard_ddr_writer`, plain RTL), or [over JTAG](#files-over-jtag) (`qk7_jtag_mem`) |
| EMIO GPIO read-outs (`ps1_perf.tcl`, `ss_read.tcl`, `tg16_remote.tcl`), and the A9 reading the DDR | The same scripts over the JTAG module, `make gpio` and `make dump` |
| VGA port, 4 bits a colour | [DVI on J11](#the-picture), 8 bits |
| ADAU1761 codec | [The I2S DAC](#sound-the-i2s-dac-on-jp5) on JP5 |
| Eight switches, five buttons, eight LEDs, OLED | SW2 is the reset; with SW3 held the pad sets volume and scanlines; three LEDs |

The addresses fit: the PS1's and the Saturn's memories are below `0x0300_0000`, and the TurboDuo's
single block at `0x1000_0000` wraps to 0 when the bridge drops the bits above 256 MB.

Moved, in the order to try them on the board:

1. **[TurboDuo and SuperGrafx](tg16/README.md)**: small, and one memory port, so the picture, sound, SD card,
   controllers and the port are tried with the least else to go wrong.
2. **[PS1](ps1/README.md)**: two ports. How fast it runs depends on the memory port's latency: 247 ns on the ZedBoard, about
   300 ns here if the controller is as slow as assumed. The LUTs and block RAMs it lacked on the ZedBoard are here.
3. **[Saturn](ss/README.md)**: three ports. Its [discs](../../../iadtm_ip/units/consoles/ss/doc/SS_SCOPE.md#3-decisions) (Gates 8
   and 10) are to be built here: the CD block's firmware runs on `mips32_1` in the FPGA (8,912 LUTs, about 4% of this part),
   which the ZedBoard had no room for.

The 32X, Neo Geo, Mega Drive and SNES stay on the ZedBoard; they use the same HP0 port and could follow. So could the SMS, NES
and TG16 HuCard builds, which need no DDR.

## Verification

**The moved consoles**, 2026-12-27, Verilator 5.052, all in simulation:

| Check | Result |
| --- | --- |
| `port_check`, `video_check`, `jtag_check`, `probe_check`, `pin_check` | Pass |
| PS1 `make -C ps1 sim`, `sw2_sim`, `cd_sim`, `cd_sd_sim` | Pass: the demo, SW2 pressed while it runs, and a disc's picture and tune with the image in the DDR3 and on the modelled SD card. Run again on 2026-12-29 with the memory card in the image, with the new `card_sim` and `save_sim` |
| Saturn `make -C ss sim_check` (the core) | Pass: `dual`, `dual352`, `dualj`, `scu`, `pad`, `tone` |
| Saturn `make -C ss top_sim` (the whole image) | Pass: `dual`, 26 checks, SW2 pressed seven times (six fell inside a memory access); `vdp2`, 9 checks, the first picture's CRC-32 is the reference model's and every pixel at the DVI encoders is right |
| TurboDuo `make -C tg16 check` | Pass: `cart_check` 12, `sd_check` 795, `duo_sd_check` with every card |
| TurboDuo `make tg16_check` (the whole image) | Pass: 12 checks; the picture at the DVI encoders has all 307,200 pixels lit, in 9 colours |

Not run: the SuperGrafx image in simulation, `make -C tg16 duo_sys_check` in its new place, and everything on a board.

`make sim_check`, 2026-12-24, Verilator 5.020 (not the repository's 5.052, which that host lacked):

- `pin_check`: the 6 pins in the XDCs and the 47 in `ddr3_mig.prj` agree with the master XDC.
- `fpga_top_tb`: 8 checks (heartbeat period, each button and its own LED, a bounce).
- `ddr3_test_tb`: 28 checks on good memory (five passes, the read-out over the JTAG model, one
  injected error, a restart), then seven planted faults, all reported: a data line stuck, two data
  lines shorted, an address line stuck, DM ignored, one bad cell (its address and bit named), a
  port that stops answering, and no calibration. The model of the user port also checks the
  handshake rules of UG586.
- `port_check` (`qk7_hp_bridge_tb`): both ports and JTAG at once with random bursts and strobes,
  every byte checked; one port's answered write read by the other; a port that takes nothing while the
  other goes on; unsupported bursts; both ports flat out. At 33.87, 57.23, 74.25, 100 and 100.5 MHz,
  with the controller refusing up to half the commands, and each pointer bit crossing the clocks
  after a random delay. Six harmful planted faults were all caught (tried by hand). It found one
  real fault, fixed: a JTAG read could overtake the JTAG write before it.
- `jtag_check` and `probe_check`: the Tcl scripts that `make load`, `dump`, `gpio` and `read` run, against
  the RTL through a model of BSCANE2 and of Vivado's JTAG commands. The probe's numbers agree with the
  bench's own to 0.6 ns, and a flipped bit is reported.

**The consoles' own memory benches on the port** (2026-12-24, before the third port). The files in `hvl/standin/` have the names and ports of the consoles'
memory models but contain the port and the timed controller model, so the consoles' benches run on them
unchanged. Each ran alone, and with the other port busy and the controller refusing one command in five:

| Bench | Result on Verilator 5.020 |
| --- | --- |
| PS1 `ps1_ddr_tb`, `ps1_scanout_ddr_tb` (no line late); Saturn `ss_ddr_arb_tb`; TurboDuo `tg16_ddr_cart_tb` | Pass |
| PS1 `ps1_gpu_wait_tb`; Saturn `ss_ddr_tb` | Pass, with the benches patched for 5.020, which does not compile the first or time the second as 5.052 does |
| PS1 `ps1_vram_ddr_tb`, patched likewise | **Open:** seed 2 passes; seeds 1 and 3 have a few wrong pixels, as they do on the PS1's own memory model with this Verilator. The port reports no fault |
| Saturn `ss_vdp1_tb` | **Open:** stops the same way on the port and on the Saturn's own model with this Verilator |

`make console_check` runs all but the last; on 5.052 it should need no patches. Whole systems, once each,
with the models in their benches replaced by the stand-ins: the PS1's board with its demo, both ports on one DDR3
(no line late); the TurboDuo's board with the SD card loader (9 of 9); the Saturn's core in its
two-CPU test (22,302 clocks, against 22,044 on its own model).

`make verilator_lint` gives no width, latch or undriven warning. Yosys 0.72 maps the shell and the test image to
7-series cells (the test image without the controller: about 1,130 LUTs, 1,640 flip-flops).

**Not checked:** a build for the XC7K325T itself; the Tcl scripts ran only against stand-ins for Vivado's hardware
commands. The controller itself and the DDR3's signals are not simulated.

## Revision History

| Date | Change | Author |
| --- | --- | --- |
| 2026-12-24 | New platform: pins from the schematic, board shell, DDR3 controller settings and memory test, benches, Vivado scripts, the order for moving the consoles. Simulated only. | Kyle D. Gilsdorf |
| 2026-12-24 | The memory port for the consoles (`qk7_ddr3_hp`), files over JTAG, the latency image `IMAGE=probe`, constraints and benches. Simulated only. | Kyle D. Gilsdorf |
| 2026-12-27 | The PS1, the Saturn and the TurboDuo with the SuperGrafx moved here from the ZedBoard: a third memory port, the picture on DVI, sound over I2S, trial builds. Simulated, not run on the board. | Kyle D. Gilsdorf |
