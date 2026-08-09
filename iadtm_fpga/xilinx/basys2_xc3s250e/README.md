# Basys 2 XC3S250E Console Targets

This directory contains the Xilinx Basys 2 implementations of the Sega Master System, Nintendo Entertainment System, and TurboGrafx-16 targets.

## Hardware

- Board: Digilent Basys 2
- FPGA: Spartan-3E `XC3S250E-4CPG132`
- Input clock: 50 MHz
- Video: onboard VGA, 3-bit red, 3-bit green, 2-bit blue, HSync, and VSync
- Reset: `BTN3`
- Common controller inputs: `BTN0` and `BTN1`
- Switches and LEDs retain target-specific debug functions.

All three targets use the same physical pin contract in `basys2.ucf` and expose the same `basys2_top` ports.

## Toolchain

The source of truth remains SystemVerilog. The build converts each complete target closure to generated Verilog-2005 with pinned `sv2v` v0.0.13, then runs the native Xilinx ISE 14.7 flow:

```text
sv2v -> XST -> NGDBuild -> MAP -> PAR -> TRCE -> BitGen
```

Default tool locations:

```text
/NAS/tools/sv2v/0.0.13/bin/sv2v
/NAS/tools/xilinx/14.7/ISE_DS/ISE
```

## Build

Run commands from this directory:

```bash
make TARGET=sms bit
make TARGET=nes bit
make TARGET=tg16 bit
```

Generated bitstreams are written to `<target>/build/basys2.bit`. Use `make TARGET=<target> timing` to rerun static timing analysis and `make TARGET=<target> clean` to remove generated files.

All three targets currently complete synthesis, place-and-route, timing, and bit generation for the XC3S250E.

## Hardware Reductions

The XC3S250E has 4,896 four-input LUTs and twelve RAMB16 blocks, so hardware-only reductions are selected with `XILINX_ISE` while the full behavioral implementations remain available to simulation.

- SMS uses native VRAM and WRAM primitives plus a reduced two-color VGA renderer. Audio is omitted because this board target exposes no audio output.
- NES uses a sparse bootstrap PRG lookup, native CPU RAM, and a reduced VGA test renderer. The full tile and sprite renderer remains in the simulation path.
- TG16 uses native clock and palette-memory primitives. Audio is omitted from the board image.
