# EP4CGX150 Local Software Build Flow

This directory owns the board-local CPU software compilation chain used by
`iadtm_fpga/altera/cyclone_iv/qmtech_ep4cgx150`. Its default program, `src/main.c`, is
the stage-0 image in the boot ROM.

## What It Builds

- `out/<program>.elf` - linked MIPS32 bare-metal ELF
- `out/<program>.bin` - raw binary image
- `out/<program>.hex` - 32-bit word hex, one word per line (little-endian words)
- `program.hex` - copy of the `main` hex that `make bootrom_sync` puts in the boot ROM

## Image Layout

`mips32_1` is little-endian, so the image is built `-EL` (any `mips*-linux-gnu-` prefix
works) and `tools/bin_to_word_hex.py --endian little` packs the binary into words. It
runs from the boot ROM with nothing setting `$gp`, so it is built
`-mno-abicalls -fno-pic -G0`.

| Region | Address | Contents |
|--------|---------|----------|
| Boot ROM (16 KB) | `0xBFC0_0000` | `.text` (reset entry first), `.rodata`, then the `.data` load image |
| SDRAM #1, top 64 KB | `0xA1FF_0000` | `.data`, `.bss`, stack (top at `0xA200_0000`) |

Both are kseg1 (unmapped, uncached). `fpga_top` decodes the boot ROM on the instruction and
data ports, so code reads `.rodata` in place. `linker.ld` discards `.note.gnu.build-id` and
the other non-image sections, and the link uses `--orphan-handling=error`, so a new section
cannot land at an SDRAM load address and stretch the binary.

`startup/crt0.S` is the reset entry. All four cores start there: it reads `EBase.CPUNum`,
parks cores 1-3 in a loop (`park`), and on core 0 sets the stack, copies `.data` from the
ROM, clears `.bss` and calls `main`. The BEV exception vectors at `0xBFC0_0200` (TLB
refill), `0xBFC0_0380` (general) and `0xBFC0_0400` (interrupt) are spin loops.

Peripherals are reached through kseg1: the APB window at physical `0x1000_0000` is
`0xB000_0000`, so the UART (slot 2) is `0xB000_0080`. A kuseg address such as
`0x1000_0080` reaches the same register only while Status.ERL is set (it is at reset);
once a kernel clears ERL, kuseg needs a TLB entry, so stage-0 uses kseg1 throughout.

## Toolchain Install

```bash
cd iadtm_fpga/altera/cyclone_iv/qmtech_ep4cgx150/sw
./tools/install_toolchain.sh
```

To run install automatically on apt-based systems:

```bash
cd iadtm_fpga/altera/cyclone_iv/qmtech_ep4cgx150/sw
make install_toolchain RUN=1
```

## Build

```bash
cd iadtm_fpga/altera/cyclone_iv/qmtech_ep4cgx150/sw
make toolcheck
make all
```

Build a different C program from `src/<name>.c` (`all` also copies it to `program.hex`;
`make PROGRAM=<name> out/<name>.hex` does not):

```bash
cd iadtm_fpga/altera/cyclone_iv/qmtech_ep4cgx150/sw
make PROGRAM=main all
```

Force a specific cross-prefix:

```bash
cd iadtm_fpga/altera/cyclone_iv/qmtech_ep4cgx150/sw
make CROSS_PREFIX=mips-linux-gnu- all
```

## Top-Level Integration

From the board FPGA directory, `make bit` runs `make bootrom_sync`, which rebuilds
`sw/program.hex` and copies it into the boot ROM image consumed by the FPGA build
(`iadtm_ip/units/cpu/mips32_1x4/hdl/boot_rom.hex`):

```bash
cd iadtm_fpga/altera/cyclone_iv/qmtech_ep4cgx150
make bit
```

`make stage0_boot_check` in the board directory simulates `fpga_top` with this image in the
boot ROM (see the board README).

## Files

- `Makefile` - build entry point
- `tools/install_toolchain.sh` - install instructions
- `tools/check_toolchain.sh` - tool availability checks
- `tools/bin_to_word_hex.py` - binary-to-hex converter
- `startup/crt0.S` - reset entry, core parking, `.data`/`.bss` setup, BEV vectors
- `linker.ld` - boot ROM / SDRAM layout
- `src/main.c` - stage-0 program (UART banner and echo)
- `src/bootrom_dport_test.c` - boot ROM data-port test for `hvl/stage0_boot_tb.sv`
