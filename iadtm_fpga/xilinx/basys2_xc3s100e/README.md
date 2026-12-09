# Digilent Basys 2 XC3S100E Platform

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../ISSUES.md).

Xilinx ISE board support for the Basys 2. The attached board's FPGA is an
`XC3S100E` (`djtgcfg` reads JTAG IDCODE `0x01c10093`; an XC3S250E reads
`0x01c1a093`), so the supported images are the `blink` bring-up design and the
`seg7` seven-segment display test.

## Platform Summary

| Field | Value |
| --- | --- |
| **Status** | `blink` completes synthesis, place-and-route, timing, and bitstream generation, and runs on the board (2026-11-23) |
| **Maturity** | **Hardware Validated** for `blink`; the console images and `io_demo` do not fit this device |
| **Project path** | `iadtm_fpga/xilinx/basys2_xc3s100e/` |
| **Board** | Digilent Basys 2 |
| **FPGA** | Xilinx Spartan-3E `XC3S100E-4CPG132` |
| **Package / speed** | 132-pin CPBGA, speed grade -4 |
| **Toolchain** | Xilinx ISE 14.7 plus pinned `sv2v` 0.0.13 |
| **Clock source** | Board-selectable 25, 50, or 100 MHz; current UCFs constrain 50 MHz |
| **On-board memory** | No external working memory |
| **Configuration storage** | Xilinx Platform Flash (`XCF02S`, scan-chain index 1) |
| **Power** | USB or the board's external power input |
| **User I/O** | Eight switches, eight LEDs, four buttons, and four-digit seven-segment display |
| **Interfaces** | 8-bit VGA, PS/2, USB programming/data, and four six-pin expansion headers |
| **Expansion** | Four 6-pin connectors |
| **Programming** | `make program`: Digilent `djtgcfg` over the on-board USB/JTAG interface; image is `<target>/build/basys2.bit` |
| **Images** | `blink`: free-running counter on the LEDs, `btn[3]` reset. `seg7`: switches and a counter in hex on the seven-segment display |

## FPGA Resources

These are XC3S100E device capacities.

| Resource | Capacity |
| --- | ---: |
| Equivalent logic cells | 2,160 |
| Slices | 960 |
| Four-input LUTs | 1,920 |
| Slice flip-flops | 1,920 |
| RAMB16 blocks | 4 (72 Kbit total) |
| 18×18 multipliers | 4 |
| Digital clock managers | 2 |
| Bonded user I/O in CP132 package | 83 |

## Board Hardware

| Category | Hardware |
| --- | --- |
| Clock | User-selectable 25, 50, or 100 MHz oscillator plus a secondary oscillator socket |
| Configuration | Xilinx Platform Flash and on-board USB programming controller |
| Inputs | Eight slide switches and four push-buttons |
| Indicators | Eight LEDs and a four-digit seven-segment display |
| Video | VGA with 3 red, 3 green, and 2 blue bits plus HSync/VSync |
| Human interface | PS/2 keyboard/mouse port |
| Expansion | Four 6-pin headers |
| Power | USB or external supply |

## Project Status

The Makefile builds `blink` and `seg7`. The SMS, NES, TG16, and `io_demo` targets
were sized for an XC3S250E and are left commented out in the
[`Makefile`](Makefile) in case an XC3S250E board is used later. The consoles run
on the ZedBoard and the ML505 instead.

### Project Images

| Target | Top | Board result | Constraints |
| --- | --- | --- | --- |
| `blink` | `blink_top` | Bitstream and timing pass; runs on the board (LEDs count) | [`basys2_blink.ucf`](basys2_blink.ucf) |
| `seg7` | `seg7_top` | Bitstream and timing pass; runs on the board | [`basys2_seg7.ucf`](basys2_seg7.ucf) |
| `io_demo` (disabled) | `fpga_top` | Does not fit: its retained XC3S250E result is 1,950 slices; this device has 960 | [`basys2.ucf`](basys2.ucf) |

## Implementation Results

Re-run on 2026-11-23 from `04201436` with `make TARGET=blink program`; the result
matches the 2026-10-31 run from `6bfedc5a`.

### On the board

On 2026-11-23 `make TARGET=blink program` loaded the image into the FPGA (not the
Platform Flash). `djtgcfg` found the board as `Digilent Basys2-100` with
the XC3S100E at scan-chain index 0 and the XCF02S at index 1, and reported
"Programming succeeded". The LEDs count.

`seg7` ([`hdl/seg7_top.sv`](hdl/seg7_top.sv)) tests the
[`seven_segment`](../../../iadtm_ip/units/display/seven_segment/README.md) unit. On
2026-11-23, loaded with `make TARGET=seg7 program`, it showed:

- digits 1:0 (right): `sw[7:0]` in hex; the LEDs echo the switches;
- digits 3:2 (left): an 8-bit counter stepping 4 times a second;
- decimal point `i`: lit while `btn[i]` is held (`btn[0]` and digit 0 are the
  rightmost); `btn[3]` also clears the counter.

The first build showed only one digit: XST had made the digit select constant. That
was a fault in `seven_segment`, now fixed (see its README).

| Target | Occupied slices | LUTs | Flip-flops | RAMB16 | Bonded I/O | Timing result |
| --- | ---: | ---: | ---: | ---: | ---: | --- |
| `blink` | 13 / 960 (1%) | 26 / 1,920 (1%) | 26 / 1,920 (1%) | 0 / 4 | 13 / 83 (15%) | 4.551 ns (219.7 MHz) against 20 ns; all constraints met |
| `seg7` | 62 / 960 (6%) | 117 / 1,920 (6%) | 68 / 1,920 (3%) | 0 / 4 | 33 / 83 (39%) | 7.387 ns (135.4 MHz) against 20 ns; all constraints met |

`seg7` was built on 2026-11-23 with `make TARGET=seg7 bit`.

### Console images on ISE 14.7 (`VER-003`)

The Makefile no longer has the console targets, and the target directories
moved to the Cmod A7 tree in `77b5ced3` (the NES and SMS directories now live under
`iadtm_fpga/altera/cyclone_iv/qmtech_ep4cgx150`). To refresh the retained results, the
console flow was rebuilt outside the repository from a `git archive` of
`6bfedc5a` and run on both parts:

- Flow: `sv2v` 0.0.13 (`-D SYNTHESIS -D XILINX_ISE`, plus
  `-D XILINX_DUAL_PORT_RAM` for TG16), XST with the
  [`basys2.xst`](basys2.xst) options, then NGDBuild, MAP, PAR, and TRCE.
- Constraints: the console UCF from `34bb436b^` (the `clk_50mhz` pin set, 50 MHz
  period), without its `CONFIG PART` line.
- Wrappers: [`sms/hdl/basys2_top.sv`](sms/hdl/basys2_top.sv) and
  [`nes/hdl/basys2_top.sv`](nes/hdl/basys2_top.sv) (in the QMTECH tree until
  2026-12-08; the commented-out console targets in the Makefile read them from here); the
  TG16 wrapper, deleted in `77b5ced3`, from `77b5ced3^`. The SMS ISE project files are in
  [`sms/syn`](sms/syn/README.md).
- Cores: the current `iadtm_ip/units/consoles/` sources and their CPU and
  memory units.

| Image | XC3S250E (part of the retained results) | XC3S100E (this board) |
| --- | --- | --- |
| SMS | Passes. 2,031 / 2,448 slices (82%), 3,711 / 4,896 LUTs (75%), 12 / 12 RAMB16, 31 / 92 I/O; 7.455 ns (134.1 MHz) against 20 ns, all constraints met. Matches the retained result. | MAP stops (`Pack:18`, `Pack:2310`): 1,906 / 960 slices (198%), 3,711 / 1,920 LUTs (193%), 12 / 4 RAMB16 (300%). |
| NES | XST stops before mapping. `nes_cart` reads its 8 KB `r_prg_ram` inside `always @(*)` (`Xst:902`). With that read moved to a continuous assign, `nes_ppu_regs` stops the same way on `r_oam_mem` and on a loop bound that is not static (`Xst:2634`). | Same. The retained result, 1,225 slices, already exceeds 960. |
| TG16 | XST stops before mapping. Its Spartan-3E Verilog parser rejects `$clog2` in parameter expressions and `localparam` inside generate loops, found in `simple_dual_port_memory` and `true_dual_port_memory` (since `81b60116`) and in `tg16_line_buffer`. | Same. The retained result, 2,083 slices, already exceeds 960. |

No console image can be built for this board. NES and TG16 would also need
these RTL changes before ISE 14.7 could build them for an XC3S250E. Neither
maintained ISE flow (`blink` here and the ML505) reads those modules, and the
memory units do not configure the unit-level `xilinx_ise_synth` target.

## Pin Constraints

- [`basys2_blink.ucf`](basys2_blink.ucf) (`blink`): 50 MHz clock `i_clk`, four
  buttons, and eight LEDs.
- [`basys2_seg7.ucf`](basys2_seg7.ucf) (`seg7`): clock, buttons, switches, LEDs
  and the seven-segment display, with the pins of `basys2.ucf`.
- [`basys2.ucf`](basys2.ucf) (`io_demo`, disabled): adds the switches,
  seven-segment display, PS/2, four PMOD headers, and 3:3:2 VGA.

All three carry `CONFIG PART = XC3S100E-4CPG132`.

## Build

The SystemVerilog source remains authoritative. The build converts the complete
target closure to Verilog-2005, then runs the native ISE flow:

```text
SystemVerilog -> sv2v -> XST -> NGDBuild -> MAP -> PAR -> TRCE -> BitGen
```

Run from this directory:

```bash
cd iadtm_fpga/xilinx/basys2_xc3s100e
make tool-check
make TARGET=blink bit
```

The generated image is written to `blink/build/basys2.bit`.

### Build targets

| Target | Purpose |
| --- | --- |
| `make TARGET=<target> verilog` | Convert the selected SystemVerilog closure with `sv2v` |
| `make TARGET=<target> synth` | Run conversion and XST synthesis |
| `make TARGET=<target> bit` | Run the complete implementation and bitstream flow |
| `make TARGET=<target> timing` | Re-run TRCE on the routed design |
| `make TARGET=<target> program` | Build if needed, then program the FPGA over JTAG with `djtgcfg` |
| `make TARGET=<target> clean` | Remove the selected target's generated build directory |

Tool locations come from [`../../inc/tools.mk`](../../inc/tools.mk)
(`SV2V_HOME`, `XILINX_ISE_HOME`). The build requires `sv2v` version 0.0.13 for
reproducible Verilog conversion.

## Programming

`make program` downloads `<target>/build/basys2.bit` to scan-chain index 0 (the
FPGA) with Digilent's `djtgcfg` (Adept Runtime and Utilities, installed on the
host; Xilinx iMPACT cannot drive the Basys 2's Digilent USB/JTAG interface). It
runs `djtgcfg` with `LD_LIBRARY_PATH` unset, because ISE's `settings64.sh` puts
ISE's older `libstdc++` ahead of the one the Adept libraries need. BitGen uses
`-g StartupClk:JtagClk`, which JTAG programming requires.

[`program.cmd`](program.cmd) is a retained iMPACT batch template; its relative
`build/basys2.bit` path must be adjusted for the selected target before use.

## Revision History

| Date | Commit | Change | Author |
| --- | --- | --- | --- |
| 2026-12-08 | `0ec31b8b` | `basys2.ucf`: the CPU clock `r_cpu_clk_div` (25 MHz, a flop toggling on `i_clk`) gets its own `TS_cpu_clk` = `TS_clk_50mhz * 2`, so paths in that domain and to and from `i_clk` are timed. The net name is the RTL register's; an ISE run of `fpga_top` (sv2v, XST and NGDBuild on the `io_demo` sources, 2026-12-08) finds it with 0 errors and 0 warnings. The SMS and NES `basys2_top.sv` wrappers move here from the QMTECH tree (`sms/hdl`, `nes/hdl`, where the commented-out console targets look for them), with the SMS ISE project files in `sms/syn`. | Kyle D. Gilsdorf |
| 2026-12-08 | `f6b29baf` | `hdl/fpga_top.sv` (the 6502 + APB top, not one of the default `TARGET`s): `btn[3]` now asserts reset at once but releases it through a two-flop synchronizer on `i_clk`, instead of releasing every flop asynchronously. Not built or run since. The divided CPU clock (`r_cpu_clk_div`) had no PERIOD constraint of its own in `basys2.ucf` (added the same day, below). | Kyle D. Gilsdorf |
| 2026-12-02 | `95886789` | `make program` runs `djtgcfg` directly on the host instead of in the `adept-djtgcfg` Docker image (`adept-image` removed). | Kyle D. Gilsdorf |
| 2026-11-23 | `863f54e1` | New `seg7` target: the seven-segment display shows the switches and a counter, and the buttons light the decimal points; runs on the board. | Kyle D. Gilsdorf |
| 2026-11-23 | `ac7c2909` | First recorded run on the board: `make TARGET=blink program` loads `blink` over JTAG and the LEDs count. Build re-run from `04201436` matches the 2026-10-31 result. | Kyle D. Gilsdorf |
| 2026-10-31 | `3e0c9d19` | Closed `VER-003`. Re-ran the console images on ISE 14.7 for the XC3S250E and the XC3S100E: SMS reproduces its retained XC3S250E result and overfills the XC3S100E; NES and TG16 no longer pass XST. Re-ran `blink`. Updated this README to the XC3S100E and `blink`. | Kyle D. Gilsdorf |
