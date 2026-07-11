# EP4CGX150 Local Software Build Flow

This directory owns the board-local CPU software compilation chain used by
`iadtm_fpga/altera/cyclone_iv_ep4cgx150`.

## What It Builds

- `out/<program>.elf` - linked MIPS32 bare-metal ELF
- `out/<program>.bin` - raw binary image
- `out/<program>.hex` - 32-bit word hex (big-endian words)
- `program.hex` - compatibility copy for legacy flows

## Toolchain Install

```bash
cd iadtm_fpga/altera/cyclone_iv_ep4cgx150/sw
./tools/install_toolchain.sh
```

To run install automatically on apt-based systems:

```bash
cd iadtm_fpga/altera/cyclone_iv_ep4cgx150/sw
make install_toolchain RUN=1
```

## Build

```bash
cd iadtm_fpga/altera/cyclone_iv_ep4cgx150/sw
make toolcheck
make all
```

Build a different C program from `src/<name>.c`:

```bash
cd iadtm_fpga/altera/cyclone_iv_ep4cgx150/sw
make PROGRAM=main all
```

Force a specific cross-prefix:

```bash
cd iadtm_fpga/altera/cyclone_iv_ep4cgx150/sw
make CROSS_PREFIX=mips-linux-gnu- all
```

## Top-Level Integration

From the board FPGA directory, `make bit` automatically syncs `sw/program.hex`
into the boot ROM image consumed by the FPGA build:

```bash
cd iadtm_fpga/altera/cyclone_iv_ep4cgx150
make bit
```

## Files

- `Makefile` - build entry point
- `tools/install_toolchain.sh` - install instructions
- `tools/check_toolchain.sh` - tool availability checks
- `tools/bin_to_word_hex.py` - binary-to-hex converter
- `startup/crt0.S` - reset/startup entry
- `linker.ld` - bare-metal linker script
- `src/main.c` - sample C program
