# EP4CE6 NES Board

FPGA implementation of a Nintendo Entertainment System (6502 CPU, custom PPU, game cartridge ROM) on a Cyclone IV EP4CE6 FPGA.

## Directory Structure

- `hdl/`
  - RTL sources: `fpga_top.sv`, `nes_cpu_map.sv`, `nes_ppu_regs.sv`, `nes_vga_bg_test.sv`, `nes_joypad.sv`
  - Boot ROM and platform glue logic
- `hvl/`
  - `nes_fpga_rom_tb.sv` — simulation testbench with direct pixel-capture BFM
- `sw/`
  - `nes_tools/` — ROM conversion and utility scripts
  - `nes_examples/` — hello-world and demo ROM sources (6502 ASM / C via cc65)
  - `out/` — generated ROM and build artifacts
- `syn/`
  - Quartus synthesis and place-and-route project

## NES ROM Compilation

The repository supports direct source compilation to iNES ROM via cc65.
Requires `cl65`, `ca65`, and `ld65` on `PATH`.

### Build from source

Compile a 6502 assembly program:

```bash
make nes_build NES_SRC=sw/nes_examples/color_tiles.s
```

Compile C source (with cc65 NES runtime):

```bash
make nes_build NES_SRC=sw/nes_examples/hello_nes.c
```

### Convert mapper-0 ROM to FPGA SVH

Inject any iNES mapper-0 ROM into the FPGA design:

```bash
make nes_rom NES_ROM=/path/to/rom.nes
```

Outputs:
- `hdl/nes_prg_rom_data.svh` — RTL-embedded PRG bank data
- `sw/out/nes_rom_manifest.txt` — ROM metadata (mapper, banks, SHA256, vectors)

### Full CI pipeline

Compile, convert ROM, and run Quartus map/fit/asm/sta with validation:

```bash
make nes_ci NES_ROM=/path/to/rom.nes
```

## FPGA Simulation & Video Capture

The testbench includes a **direct pixel-capture BFM** that writes VGA output to a PPM bitmap file during simulation.
No VCD dump is required; the frame buffer is captured in simulation memory and written as binary PPM at the end of the run.

### Run video simulation

Simulate the color_tiles demo ROM with VGA frame capture (default: 6M board clocks):

```bash
make nes_sim_video
```

Or with a custom ROM and cycle count:

```bash
make nes_sim_video NES_ROM=/path/to/rom.nes NES_VIDEO_CYCLES=20000000
```

The target:
1. Builds/converts the ROM
2. Compiles Verilator RTL (no `--trace` overhead)
3. Runs the simulation with the pixel-capture BFM
4. Writes `sw/out/nes_frame.ppm` (binary P6 format, 640×480 1-bit RGB)
5. Converts to `sw/out/nes_frame.png` using Python (stdlib only, no Pillow required)

Output location: `sw/out/nes_frame.png`

### Pixel-Capture BFM Details

Located in `hvl/nes_fpga_rom_tb.sv`, the BFM:
- Monitors `vga_hsync`, `vga_vsync`, `vga_r`, `vga_g`, `vga_b` directly
- Triggers frame capture on **n-th** `vsync` rising edge (configurable with `+capture_frame=N`)
- Samples pixel RGB on each pixel-clock rising edge within the visible area
- Writes framebuffer as P6 binary PPM at end of simulation

### PPM to PNG Conversion

The `sw/nes_tools/ppm_to_png.py` tool converts binary PPM frames to PNG using only Python stdlib (no external dependencies required):

```bash
python3 sw/nes_tools/ppm_to_png.py sw/out/nes_frame.ppm sw/out/nes_frame.png
```

The tool:
- Reads P6 binary PPM format (RGB triplets)
- Encodes PNG with IHDR chunk, deflate-compressed IDAT, and correct CRC32 checksums
- Uses only `struct`, `zlib`, and `pathlib` modules
- Produces standard-compliant PNG files verified by all image viewers

## PPU Status Flag Fix

Fixed a critical timing bug in `hdl/nes_ppu_regs.sv` where the vblank flag (`$2002` bit 7) was being cleared on the same clock cycle it was set, preventing software from observing the flag during the polling loop.

**Solution:** Implemented 1-cycle deferred clear with rising-edge detection:
- Vblank flag only sets on rising edge of `i_ppu_vblank` (not held high every cycle)
- When CPU reads the flag, clear is deferred to the next cycle
- This ensures the flag is visible for at least 2 consecutive clock cycles, allowing polling routines to detect state changes

**Impact:** ROM now successfully exits vblank polling loops and progresses to initialization code.

## Software Examples

- `sw/nes_examples/hello_nes.c` — minimal cc65 hello-world (draws text)
- `sw/nes_examples/color_tiles.s` — raw 6502 ASM demo that fills nametable with a checkerboard pattern (8 distinct colors)

Both compile and run on the FPGA simulation. The color_tiles ROM is used by default in `make nes_sim_video`.

## Legacy SDRAM Monitor

The original SDRAM boot OS layer (now secondary):

```bash
python3 sw/sdram_os/monitor_generator.py \
  --boot-rom-out hdl/boot_rom_ahb.sv \
  --out-dir sw/out
```

## Make Targets

| Target | Purpose |
|--------|---------|
| `make nes_build NES_SRC=...` | Compile ROM source (C or ASM) |
| `make nes_from_src NES_SRC=...` | Build + convert ROM to SVH |
| `make nes_hello` | Quick build of hello_nes.c example |
| `make nes_rom NES_ROM=...` | Convert existing iNES ROM to SVH |
| `make nes_ci NES_ROM=...` | ROM conversion + full Quartus compile + manifest validation |
| `make nes_sim` | Run RTL simulation (6502/PPU co-sim) with ROM |
| `make nes_sim_video` | Run simulation with **VGA frame capture to PNG** |
| `make clean` | Remove build artifacts, Verilator, and temp files |
