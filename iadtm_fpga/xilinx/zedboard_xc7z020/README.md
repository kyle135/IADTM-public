# Avnet/Digilent ZedBoard Zynq-7000 XC7Z020 Platform

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../ISSUES.md).

Vivado board support for the ZedBoard. The first image is a PL-only board shell:
the Zynq processing system (PS) is not instantiated, so the design runs from the
board's 100 MHz PL oscillator and loads over JTAG without a first-stage boot loader.
It exercises the LEDs, switches, buttons and VGA port, following the bring-up
pattern of the [ML505](../ml505_xc5vlx50t/README.md) and
[Basys 2](../basys2_xc3s100e/README.md) shells. The console builds under this tree
already use the PS DDR3 from the PL through the HP0 port (`hdl/zedboard_ps7_hp0.sv`,
initialised by `ps7_init` over xsdb) and the ADAU1761 for sound. No further platform
bring-up (Gates 3-7) is planned: the consoles need none of it.

## Platform Summary

| Field | Value |
| --- | --- |
| **Status** | Gates 0-2 complete (2026-12-04): the PL board shell builds in Vivado 2024.2 with timing met, loads over JTAG, and runs on the board. No further platform gates are planned. |
| **Maturity** | **Hardware Verified** (PL board shell, Gates 0-2), timing closed |
| **Project path** | `iadtm_fpga/xilinx/zedboard_xc7z020/` |
| **Board** | Avnet/Digilent ZedBoard (revision of the board on hand: **TBD**) |
| **FPGA** | Zynq-7000 `XC7Z020-1CLG484C`; Vivado part `xc7z020clg484-1` (from the ZedBoard Hardware User's Guide v2.2; marking on the board on hand **unverified**) |
| **Package / speed** | 484-ball CSBGA, speed grade -1 |
| **Toolchain** | Vivado 2024.2 (`XILINX_VIVADO_HOME`, [`../../../iadtm_ip/inc/tools.mk`](../../../iadtm_ip/inc/tools.mk), which also accepts 2023.2); Verilator 5.052 for the bench |
| **Clock source** | 100 MHz oscillator on PL pin `Y9` (`GCLK`); the shell runs at 25 MHz from an MMCM (see [Clocks and reset](#clocks-and-reset)). The PS has its own 33.333 MHz oscillator, unused here. |
| **On-board memory** | 512 MB DDR3 on the PS memory controller (unused by a PL-only design); 256 Mb Quad-SPI flash |
| **Configuration storage** | Quad-SPI flash or SD card, read by the PS boot ROM; JTAG for volatile PL loads |
| **Power** | 12 V barrel jack |
| **User I/O** | Eight LEDs (LD0-LD7), eight slide switches (SW0-SW7), five push-buttons (BTNU/BTND/BTNL/BTNR/BTNC); PS-side LED LD9 and two PS buttons |
| **Interfaces** | 12-bit VGA (resistor ladder), HDMI through an ADV7511, 128 x 32 OLED, ADAU1761 audio codec, PS-side Gigabit Ethernet, USB-UART, USB OTG and SD card |
| **Expansion** | Five Pmod headers (JA-JD on the PL, JE on PS MIO), one FMC-LPC connector, XADC header |
| **Programming** | `make program`: Vivado hardware manager over the on-board Digilent USB-JTAG (micro-USB J17, "PROG"); image is `build/zedboard.bit` |
| **Image** | PL board shell (`hdl/fpga_top.sv`): heartbeat, switch/button LEDs, 640 x 480 VGA test patterns |
| **Sign-off** | The ZedBoard is the project's sign-off board for functionality: a console or unit counts as working on hardware when its ZedBoard image runs. Other boards are ports. Not for the PS1, the Saturn and the TurboDuo with the SuperGrafx, which moved to the [QMTECH XC7K325T](../qmtech_xc7k325t/README.md) on 2026-12-27 |
| **Other images** | [`ng/`](ng/README.md): the Neo Geo AES, its ROMs and system ROM in the PS DDR (written by `make program`) behind caches, line-doubled VGA, sound through the ADAU1761, buttons, switches and USB controllers (Hardware Verified with `Samurai Shodown IV` from the SD card, picture, pad and sound). [`md/`](md/README.md): the Mega Drive, cartridges of up to 4 MB in the PS DDR (written by `make program`), line-doubled VGA, sound through the ADAU1761, buttons, switches and USB controllers (Hardware Verified with `Streets of Rage 3` from the SD card, picture, pad and sound). [`s32x/`](s32x/README.md): the Sega 32X with its Mega Drive, the cartridge and the SDRAM in the PS DDR on a port each, otherwise as `md/` (Hardware Verified with our demo, and `After Burner Complete` from the DDR). [`greek/`](greek/README.md): Greek, our own console, its demo in block RAM on VGA (Hardware Verified for the demo). [`sms/`](sms/README.md): the Sega Master System, cartridge in block RAM, VGA, sound through the ADAU1761, buttons, switches and USB controllers (Hardware Verified with `Alex Kidd in Miracle World` from the SD card, picture, pad and sound). [`nes/`](nes/README.md): the NES, every mapper built and the game, up to 256 KB PRG and 128 KB CHR, loaded from the SD card into block RAM, VGA, sound through the ADAU1761, buttons, switches and USB controllers (Hardware Verified with `Super Mario Bros. 3` from the SD card, picture, pad and sound). [`snes/`](snes/README.md): the SNES, cartridges of up to 4 MB from the SD card into the PS DDR, VGA, sound through the ADAU1761, buttons, switches and USB controllers (Hardware Verified with `Super Mario World` from the SD card, picture, pad and sound). [`tg16/`](tg16/README.md): the TurboGrafx-16 with a HuCard of up to 384 KB in block RAM, loaded from the SD card in JA or built in (Hardware Verified with `Bonk's Adventure` from the SD card, picture, USB controller, sound and SW5 volume). |

## FPGA Resources

These are XC7Z020 programmable-logic capacities (Zynq-7000 product selection guide).

| Resource | Capacity |
| --- | ---: |
| Logic cells | 85,000 |
| Six-input LUTs | 53,200 |
| Flip-flops | 106,400 |
| Block RAM | 140 x 36 Kb (4.9 Mb) |
| DSP48E1 slices | 220 |
| Clock management tiles (MMCM + PLL) | 4 |
| XADC | 1 (dual 12-bit, 1 MSPS) |
| Processing system | Dual-core Arm Cortex-A9 MPCore, up to 667 MHz at speed grade -1 |

## Board Hardware

| Category | Hardware | PL bank / voltage |
| --- | --- | --- |
| Clock | 100 MHz oscillator (`GCLK`, `Y9`) | 13 / 3.3 V |
| LEDs | LD0-LD7 | 33 / 3.3 V |
| Buttons | BTNU, BTND, BTNL, BTNR, BTNC | 34 / VADJ |
| Switches | SW0-SW7 | 35 / VADJ |
| VGA | 4 bits a channel plus HS/VS, resistor ladder | 33 / 3.3 V |
| HDMI | ADV7511 transmitter (16-bit YCbCr, I2C configuration) | 33 / 3.3 V |
| OLED | 128 x 32 SSD1306-class panel, SPI | 13 / 3.3 V |
| Audio | ADAU1761 codec (I2S, I2C control) | 13 / 3.3 V |
| Pmods | JA, JB (single-ended), JC, JD (differential pairs) | 13 / 3.3 V |
| FMC-LPC | 68 single-ended / 34 differential user I/O | 34 and 35 / VADJ |

VADJ (banks 34 and 35) is set by jumper J18 to 1.8, 2.5 or 3.3 V. The master XDC
expects J18 at 1.8 V and so does [`zedboard.xdc`](zedboard.xdc); the J18 setting on the
board on hand is **unverified**. If it is not 1.8 V, change the `VADJ`
IOSTANDARD lines in the XDC to match before building.

## What is built

`hdl/fpga_top.sv` uses no PS, no AXI and no vendor IP beyond one MMCM and a BUFG.

```text
 100 MHz GCLK (Y9)
   |
   v
 zedboard_clk_rst: MMCME2_BASE (VCO 1000 MHz, /40) -> BUFG -> 25 MHz pixel/system clock
                   reset synchroniser: released 4 clocks after LOCKED and BTNC released
   |
   +--> debounce x 8 (SW0-SW7), debounce x 4 (BTNU/D/L/R), 10 ms
   |        |
   |        +--> LD6-LD0 = SW6-SW0, with BTNU/BTND/BTNL/BTNR inverting LD3/LD2/LD1/LD0
   |        +--> SW7-SW6 pattern select, SW5-SW0 solid colour
   |
   +--> heartbeat divider ------------------> LD7, 1 Hz
   |
   +--> vga_syn_counters (640 x 480, 800 x 525) --> zedboard_vga_pattern --> VGA R/G/B
                                            \--> HS/VS, registered -----> VGA HS/VS
```

| SW7-SW6 | VGA pattern |
| --- | --- |
| `00` | Eight colour bars, 80 pixels each: white, yellow, cyan, green, magenta, red, blue, black |
| `01` | 32 x 32 checkerboard with a one-pixel red border (shows whether the monitor crops) |
| `10` | Sixteen-step grey ramp, 40 pixels a step (shows a reversed or missing VGA bit) |
| `11` | Solid colour: SW1-SW0 red, SW3-SW2 green, SW5-SW4 blue, each 2 bits repeated to 4 |

Shared RTL comes from `iadtm_ip`: `basic_synchronous_logic/debounce` and
`display/vga/vga_syn_counters`. Board RTL is in `hdl/`:

| File | Module | Purpose |
| --- | --- | --- |
| [`hdl/fpga_top.sv`](hdl/fpga_top.sv) | `fpga_top` | Board shell top level |
| [`hdl/zedboard_clk_rst.sv`](hdl/zedboard_clk_rst.sv) | `zedboard_clk_rst` | MMCM, BUFG and reset synchroniser; a behavioural clock model outside Vivado |
| [`hdl/zedboard_vga_pattern.sv`](hdl/zedboard_vga_pattern.sv) | `zedboard_vga_pattern` | Registered test-pattern generator |
| [`hvl/fpga_top_tb.sv`](hvl/fpga_top_tb.sv) | `fpga_top_tb` | Verilator smoke bench |

## Clocks and reset

| Clock | Source | Frequency | Use |
| --- | --- | --- | --- |
| `gclk` | `Y9` oscillator, `create_clock` 10.000 ns | 100 MHz | MMCM input only |
| pixel/system | MMCM CLKOUT0 through a BUFG (derived by Vivado) | 25.000 MHz | Everything else |

25.000 MHz is 0.7 % below the VESA 25.175 MHz pixel clock for 640 x 480 at 60 Hz
(59.5 Hz refresh); the ML505 and RZRD images use the same rate, and monitors have
accepted it there. An MMCM setting closer to 25.175 MHz is possible if a monitor
objects.

BTNC is the reset. It, and MMCM lock, clear a four-stage synchroniser
asynchronously; the synchroniser releases on the pixel clock, and all other logic
uses that synchronous reset (the documented exception in
[`CODING_STANDARDS.md`](../../../iadtm_ip/doc/CODING_STANDARDS.md) section 11).
The shared `debounce` and `vga_syn_counters` units still use asynchronous resets
internally (legacy, migrated as touched).

The switches and buttons are false paths into their debouncers; the LEDs and VGA
outputs are false paths at the pins, and the VGA outputs are packed into IOB
flip-flops. `tcl/impl.tcl` stops before writing a bitstream if setup or hold slack
is negative.

## FPGA Gates

These gates define the acceptance path for the ZedBoard. A gate is complete only
when the design builds and the listed behavior is shown on the board. Gates 3-7 are
not planned: the console builds need only Gates 0-2, the PS DDR through HP0 and the
ADAU1761's output, all of which work.

- [x] **Gate 0 - Toolchain and configuration:** `make bit` completes in Vivado
      2024.2 for `xc7z020clg484-1` with timing met, and `make program` loads the
      bitstream over the on-board USB-JTAG. Set the boot-mode jumpers JP7-JP11 to
      JTAG (all to GND) so the PS boot ROM does not start an SD or QSPI image;
      **unverified** whether a PL load also holds with the jumpers in SD mode.
- [x] **Gate 1 - Board shell and GPIO:** LD7 blinks at 1 Hz, each of SW0-SW6
      lights its LED, each of BTNU/BTND/BTNL/BTNR inverts its LED while held, and
      BTNC clears all LEDs while held. *(2026-12-04: reported working along with
      the VGA check; the LED and button items were not checked one by one.)*
- [x] **Gate 2 - VGA:** A monitor locks to 640 x 480 and shows all four patterns
      correctly: bar order and colours, the red border on all four edges, sixteen
      evenly rising grey steps (confirms the VGA bit order), and the solid colours.
- [ ] **Gate 3 - OLED** (not planned): Initialise the 128 x 32 panel over SPI and display text.
- [ ] **Gate 4 - Processing system** (not planned): Add the PS7 (block design or a hand-written
      wrapper), bring up DDR3 and the USB-UART from a first-stage boot loader, and
      reach a PL register block from the Cortex-A9 over AXI GP0. Partly done: the PL
      reaches the DDR3 through HP0 after `ps7_init` over JTAG, on the board in the
      PS1 build (2026-12-06; since moved to the [XC7K325T](../qmtech_xc7k325t/README.md)); no boot loader, UART or GP0 yet.
- [ ] **Gate 5 - HDMI** (not planned): Configure the ADV7511 over I2C and drive 640 x 480 or
      720p video from the PL.
- [ ] **Gate 6 - Audio** (not planned): ADAU1761 I2S output and input through the PL. Output is
      done (the `adau1761` unit, heard on the board with the TG-16, 2026-12-05);
      input remains.
- [ ] **Gate 7 - Expansion** (not planned): Pmod JA-JD loopback; FMC-LPC as needed.

## Verification

```bash
cd iadtm_fpga/xilinx/zedboard_xc7z020
make verilator_lint
make verilator_smoke
```

`verilator_smoke` builds `hvl/fpga_top_tb.sv` with `--binary --timing` and runs it
against the whole shell, with the behavioural clock model (`XILINX_VIVADO` is not
defined) and a short debounce and heartbeat. It checks the HSYNC low width (96) and
period (800 pixel clocks), the VSYNC low width (2 lines) and period (525 lines),
pixels of all four patterns at known positions (including the first and last active
line and the bar boundary at x = 80), that the colour is black while HSYNC is
asserted, the LED switch mirror, BTNU and BTNR inverting their LEDs, the heartbeat,
and BTNC reset. It prints `PASS` or `FAIL`; the log is
`build/fpga_top_tb_verilator_sim.log`. The bench runs about 25 frames
(420 ms of simulated time).

**Not yet run:** Verilator is not installed on the build host (2026-12-04).

### Board results

2026-12-04, Vivado 2024.2, `make bit`: 264 LUTs (0.5%), 312 flip-flops, 36 I/O,
1 MMCM, 1 BUFG, no block RAM or DSP; worst setup slack 33.205 ns and worst hold
slack 0.131 ns at the 25 MHz pixel clock; 0 errors, 0 critical warnings. The
bitstream was loaded over the PROG USB-JTAG and the VGA test patterns display on a
monitor (Gate 2); the heartbeat, switch and button LEDs were reported working with
it (Gate 1).

## Pin Constraints

[`zedboard.xdc`](zedboard.xdc) takes every pin and bank voltage from the
ZedBoard master XDC (`zedboard_master_XDC_RevC_D_v3`, Avnet), as published in
[Digilent's `digilent-xdc` repository](https://github.com/Digilent/digilent-xdc/blob/master/Zedboard-Master.xdc).
Digilent notes that Avnet maintains that file and that it did not change for board
revision F.

| Port | Pins | Board net |
| --- | --- | --- |
| `i_clk_100` | `Y9` | GCLK |
| `o_led[7:0]` | `U14 U19 W22 V22 U21 U22 T21 T22` | LD7-LD0 |
| `i_btn_c` | `P16` | BTNC |
| `i_btn[3:0]` | `T18 R16 N15 R18` | BTNU, BTND, BTNL, BTNR |
| `i_sw[7:0]` | `M15 H17 H18 H19 F21 H22 G22 F22` | SW7-SW0 |
| `o_vga_r[3:0]` | `V18 V19 U20 V20` | VGA-R4-R1 |
| `o_vga_g[3:0]` | `AA21 AB21 AA22 AB22` | VGA-G4-G1 |
| `o_vga_b[3:0]` | `AB19 AB20 Y20 Y21` | VGA-B4-B1 |
| `o_vga_hs`, `o_vga_vs` | `AA19`, `Y19` | VGA-HS, VGA-VS |

Bit 3 of each VGA channel is the master XDC's "4" net, taken as the most significant
bit; the grey-ramp pattern checks this on the board.

## Build

```text
SystemVerilog -> Vivado synth_design -> opt / place / phys_opt / route -> timing gate -> write_bitstream
```

```bash
cd iadtm_fpga/xilinx/zedboard_xc7z020
make tool-check
make bit
```

The bitstream is `build/zedboard.bit`; reports (`post_synth_util.rpt`,
`post_route_timing.rpt`, `post_route_util.rpt`, `post_route_drc.rpt`) and Vivado
logs are in `build/`. Expect a `DRC ZPS7-1` warning ("PS7 block required") from
`write_bitstream`: Vivado flags any Zynq design without the PS7 cell. It is a
warning, not an error, and is expected until Gate 4 adds the PS.

### Build targets

| Target | Purpose |
| --- | --- |
| `make verilog` | Elaborate the RTL in Vivado (`synth_design -rtl`), no constraints |
| `make synth` | Synthesise; writes `build/post_synth.dcp` |
| `make bit` | Place, route, check timing and write `build/zedboard.bit` (default goal) |
| `make timing` | Print the timing summary of the routed design |
| `make program` | Build if needed, then load the PL over JTAG |
| `make verilator_lint` | Lint the shell and bench with Verilator `-Wall` |
| `make verilator_smoke` | Build and run the Verilator bench |
| `make clean` | Remove `build/` |

## Programming

1. Set the boot-mode jumpers JP7-JP11 to JTAG (all to GND); set J18 (VADJ) to
   match the XDC (1.8 V as written).
2. Connect the micro-USB cable to J17 ("PROG") and power the board.
3. `make program`

`tcl/program.tcl` connects to `hw_server` (default `localhost:3121`, which Vivado
starts if it is not running; set `HW_SERVER=host:port` for a remote one), finds the
`xc7z020` on the chain (the chain also holds the Cortex-A9 DAP), and programs it.
The load is volatile. The consoles that use the PS DDR can also start from a card in the
ZedBoard's own SD slot, with no PC: `make boot` in their directories makes the `BOOT.BIN`
(see [`boot/`](boot/README.md); the PS1 has started this way on the board).
A game can also go into the DDR over Ethernet, in about two seconds: [`net/`](net/README.md), `make send` in [`greek/`](greek/README.md).

## Revision History

| Date | Commit | Change | Author |
| --- | --- | --- | --- |
| 2026-12-04 | `0b5f93a8` | Gates 0-2: built with Vivado 2024.2 (timing met), loaded over JTAG, VGA patterns shown on a monitor; GPIO reported working. Maturity Stub -> Hardware Verified. | Kyle D. Gilsdorf |
| 2026-12-03 | `85035876` | New platform: PL-only board shell (heartbeat, switch/button LEDs, 640 x 480 VGA test patterns), XDC from the master XDC, Vivado non-project scripts with a timing gate, JTAG programming, and a Verilator smoke bench. Not yet built, simulated or run on the board. | Kyle D. Gilsdorf |
