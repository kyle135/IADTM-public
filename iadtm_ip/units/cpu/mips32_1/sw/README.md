# mips32_1 Software Build Flow

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../../ISSUES.md).

This directory owns the CPU software compilation chain for `mips32_1`.

## What It Builds

- `out/<program>.elf` - linked MIPS32 bare-metal ELF
- `out/<program>.bin` - raw binary image
- `out/<program>.hex` - 32-bit word hex, one instruction word per line (`tools/bin_to_word_hex.py --endian little`)
- `program.hex` - compatibility copy for legacy flows

Checked 2026-12-08 with Ubuntu's `mips-linux-gnu-gcc` 10.3: `_start` is at address 0 and every
word of `program.hex` matches `make disasm`.

## Toolchain Install

```bash
cd iadtm_ip/units/cpu/mips32_1/sw
./tools/install_toolchain.sh
```

To run install automatically on apt-based systems:

```bash
cd iadtm_ip/units/cpu/mips32_1/sw
make install_toolchain RUN=1
```

## Build

```bash
cd iadtm_ip/units/cpu/mips32_1/sw
make toolcheck
make all
```

Build a different C program from `src/<name>.c`:

```bash
cd iadtm_ip/units/cpu/mips32_1/sw
make PROGRAM=main all
```

Force a specific cross-prefix:

```bash
cd iadtm_ip/units/cpu/mips32_1/sw
make CROSS_PREFIX=mips-linux-gnu- all
```

## Top-Level Integration

From the CPU root directory, `make compile_c_code` delegates to this folder:

```bash
cd iadtm_ip/units/cpu/mips32_1
make compile_c_code
```

## Files

- `Makefile` - build entry point
- `tools/install_toolchain.sh` - install instructions
- `tools/check_toolchain.sh` - tool availability checks
- `tools/bin_to_word_hex.py` - binary-to-hex converter
- `startup/crt0.S` - reset/startup entry
- `linker.ld` - bare-metal linker script
- `src/main.c` - sample C program

## Build Flags

The flow builds `-EL -march=mips32 -mabi=32 -mno-abicalls -fno-pic -G0`, as the board
firmware flows (`qmtech_ep4cgx150/sw`, `ml505_xc5vlx50t/sw`) do: `mips32_1` is
little-endian and implements Release 1 only, so a Release 2 instruction (SEB, SEH, EXT,
INS, WSBH) would trap as Reserved Instruction. The hex writer reads each 4-byte group
little-endian, so every line is the instruction word itself.

The link passes `-Wl,--build-id=none` and `linker.ld` discards `.note.gnu.build-id`, as the
board flows do. Ubuntu's `mips-linux-gnu-gcc` adds a build-ID note by default, and an unplaced
note went to address 0 ahead of `.text`, so `_start` sat at `0x30` and an image booted from
word 0 ran the note's words first (`BUG-078`). Either measure alone keeps `_start` at 0.
