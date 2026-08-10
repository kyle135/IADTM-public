# SDRAM Monitor OS

This folder contains the source for the SDRAM monitor OS used by the EP4CE6 top.

## Components

- `monitor_generator.py`
  - Generates:
    - stage-2 monitor machine code (for SDRAM execution)
    - stage-1 boot loader machine code (for boot ROM execution)
    - `boot_rom_ahb.sv` with stage-1 image
- `host_tool.py`
  - UART utility for monitor commands from a host machine.

## Host Dependency

`host_tool.py` requires `pyserial`:

```bash
python3 -m pip install pyserial
```

## Typical Flow

1. Regenerate boot ROM and stage dumps:

```bash
cd ../
make -C sw gen
```

2. Program FPGA and reset.
3. Use host tool to load and jump test payloads, for example:

```bash
python3 host_tool.py --port /dev/ttyUSB0 load 0x00001000 ../out/stage2_words.txt
python3 host_tool.py --port /dev/ttyUSB0 jump 0x00001000
```
