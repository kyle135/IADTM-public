# EP4CE6 SMS Software and Toolchain Setup

This directory hosts software-side helpers for the SMS FPGA target.

## Purpose

- Document toolchain requirements for ROM build/conversion and simulation.
- Keep software utilities (ROM converters, manifests, helper scripts) local to the SMS target.

## Quick Start

1. Install dependencies (Ubuntu/Debian):

```bash
sudo apt-get update && sudo apt-get install -y \
  build-essential make git python3 python3-pip python3-venv \
  verilator clang lld ccache
```

2. Run map-level simulation smoke test:

```bash
cd iadtm_fpga/altera/RZRD_Altera_Cyclone_IV/cyclone_iv_ep4ce6_sms
make verilator_sim_map
```

3. Run full Quartus build:

```bash
cd iadtm_fpga/altera/RZRD_Altera_Cyclone_IV/cyclone_iv_ep4ce6_sms
make bit
```

If Quartus is installed in a non-default location:

```bash
make QUARTUS=/path/to/quartus/bin bit
```

## Required Tools

### Core build tools

Install these first on Ubuntu/Debian:

```bash
sudo apt-get update
sudo apt-get install -y \
    build-essential \
    make \
    git \
    python3 \
    python3-pip \
    python3-venv
```

### Verilator simulation toolchain

```bash
sudo apt-get install -y verilator clang lld ccache
```

Notes:

- This target uses clang/C++20 for Verilator-generated C++ compilation.
- The project Makefile already wraps Verilator with `CXX=clang++` and `-std=c++20`.

### Quartus (Intel FPGA)

Install Quartus externally (project default path):

- `/NAS/tools/altera/18.0/quartus/bin`

If Quartus is elsewhere, override at invocation time:

```bash
make QUARTUS=/path/to/quartus/bin bit
```

## Optional Cross Compilers for Z80 Homebrew

Pick one if you want to generate custom SMS ROM binaries.

### Option A: SDCC (easy package install)

```bash
sudo apt-get install -y sdcc
```

### Option B: z88dk (broader retro tooling)

```bash
git clone https://github.com/z88dk/z88dk.git
cd z88dk
chmod +x build.sh
./build.sh -j"$(nproc)"
```

Then add z88dk binaries to PATH in your shell init.

## Next Planned SMS Software Utilities

- `sms_tools/sms_rom_to_svh.py`
  - Converts `.sms` ROM images into `hdl/sms_prg_rom_data.svh` include data.
  - Emits a manifest in `sw/out` for mapper/vector metadata.

## Quick Validation

From `iadtm_fpga/altera/RZRD_Altera_Cyclone_IV/cyclone_iv_ep4ce6_sms`:

```bash
make verilator_sim_map
```

This should pass the directed `sms_cpu_map_tb` checks.

## Simulate With .sms ROM

From `iadtm_fpga/altera/RZRD_Altera_Cyclone_IV/cyclone_iv_ep4ce6_sms`:

```bash
make verilator_sim_top_sms SMS_ROM=/path/to/rom.sms
```

What this does:

- Converts the `.sms` binary into `sw/out/sms_rom.hex` using `sw/sms_tools/sms_rom_to_hex.py`.
- Runs `sms_fpga_top_tb` with `+rom_hex=sw/out/sms_rom.hex` so `sms_cpu_map` preloads ROM bytes via `$readmemh`.

You can also run conversion only:

```bash
make sms_rom_hex SMS_ROM=/path/to/rom.sms
```
